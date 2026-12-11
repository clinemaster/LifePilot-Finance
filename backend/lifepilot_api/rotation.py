"""Re-encrypting what the old key wrote, so the old key can be dropped.

Phase 2 Stage 35, and the other half of a decision taken in Stage 2.

## What was already here

`fieldcrypt` was built for rotation from the first line: every ciphertext
records **which key encrypted it**, `LIFEPILOT_FIELD_KEYS` names several,
the newest encrypts and the rest only decrypt, and its docstring says why —

> *"A key that can never be replaced is a key that will eventually have to
> be, in a hurry, over rows nobody can read. … Dropping a key from the
> list is what makes the rows it encrypted unreadable, which is a thing to
> do deliberately after re-encrypting them and never by accident —
> `unreadable_with_current_keys` is how a sweep finds the rows that still
> need it."*

That sweep did not exist. `unreadable_with_current_keys` had one caller,
in a test, for thirty-three stages. So an operator could add a key and
never finish: every document number, every page of OCR text, every
transcript segment, every minutes item and every responsible name stayed
encrypted with the key they were trying to retire, and the only safe move
was to keep it for ever — which is the thing the design exists to avoid.

## What this adds

One walk over every encrypted column, re-encrypting each row whose bytes
the **current** key did not write. Two rules it will not break:

1. **Never write a row it could not read.** A row no configured key can
   open is reported and left exactly as it is. That row is the symptom of
   a key dropped too early, and overwriting it with an empty value would
   turn a recoverable mistake — put the old key back — into a permanent
   one.
2. **One row at a time, each in its own save.** A rotation that failed
   half way leaves the half it finished rotated and the rest readable;
   both halves are readable throughout, which is the property that makes
   it safe to run on a live server.

## Why the registry is a gate

`COLUMNS` names every encrypted column in the product. A column missing
from it would be a column the rotation silently skips — and the operator
would drop the old key believing they were done. So
`tests/test_rotation.py` reads the models and fails if a `*_cipher` field
exists that this list does not mention.
"""

from __future__ import annotations

from dataclasses import dataclass

from . import fieldcrypt


@dataclass(frozen=True)
class Column:
    """One encrypted column, and how to find its key id."""

    #: `"wallet.Document"`, for the report and for the gate.
    label: str

    #: The app's own name for the module, imported late like everything
    #: else that touches a model from this package.
    app: str
    model: str

    cipher: str
    key_id: str

    #: What the column is, in the words the report uses.
    what: str

    def rows(self):
        """Every row with something encrypted in it, across accounts."""
        from django.apps import apps

        model = apps.get_model(self.app, self.model)
        manager = getattr(model, "across_accounts", None) or model._default_manager
        return manager.exclude(**{self.cipher: b""}).iterator()


#: Every encrypted column in the product.
#:
#: Held in one place because the rotation has to reach all of them, and
#: guarded by a test that reads the models — see the module docstring.
COLUMNS: tuple[Column, ...] = (
    Column(
        label="wallet.Document",
        app="wallet",
        model="Document",
        cipher="document_number_cipher",
        key_id="document_number_key_id",
        what="a document number",
    ),
    Column(
        label="wallet.OcrResult",
        app="wallet",
        model="OcrResult",
        cipher="text_cipher",
        key_id="text_key_id",
        what="the text read off a scan",
    ),
    Column(
        label="meetings.TranscriptSegment",
        app="meetings",
        model="TranscriptSegment",
        cipher="text_cipher",
        key_id="text_key_id",
        what="what somebody said in a meeting",
    ),
    Column(
        label="meetings.Minutes",
        app="meetings",
        model="Minutes",
        cipher="body_cipher",
        key_id="body_key_id",
        what="a reviewer's summary",
    ),
    Column(
        label="meetings.MinutesItem",
        app="meetings",
        model="MinutesItem",
        cipher="text_cipher",
        key_id="text_key_id",
        what="a decision or an action",
    ),
    Column(
        label="meetings.MinutesItem.responsible",
        app="meetings",
        model="MinutesItem",
        cipher="responsible_cipher",
        key_id="responsible_key_id",
        what="who an action was given to",
    ),
)


@dataclass
class Rotated:
    """What one column's walk did."""

    label: str
    what: str

    #: Rows whose bytes the current key already wrote.
    current: int = 0

    #: Rows re-encrypted by this run.
    rotated: int = 0

    #: Rows no configured key can read. **Not touched** — see the module
    #: docstring, rule 1.
    unreadable: int = 0

    @property
    def pending(self) -> int:
        """What a `--check` fails on: rows the current key did not write."""
        return self.rotated + self.unreadable


def rotate(*, dry_run: bool = False) -> list[Rotated]:
    """Re-encrypt every row the current key did not write.

    Returns one [Rotated] per column. A dry run counts exactly what a real
    run would change and writes nothing.
    """
    if not fieldcrypt.available():
        raise fieldcrypt.FieldCryptUnavailable()

    current = fieldcrypt.current_key_id()
    report: list[Rotated] = []

    for column in COLUMNS:
        done = Rotated(label=column.label, what=column.what)

        for row in column.rows():
            cipher = bytes(getattr(row, column.cipher) or b"")
            if not cipher:
                continue

            key_id = getattr(row, column.key_id) or ""

            # The id is a hint and not proof — `unreadable_with_current_keys`
            # says so — so the value is read before anything is decided.
            try:
                value = fieldcrypt.decrypt(cipher, key_id)
            except fieldcrypt.FieldCryptUnavailable:
                done.unreadable += 1
                continue

            if fieldcrypt.written_by_current(cipher):
                # Already the current key's work. Decided by decrypting
                # with that key alone rather than by comparing ids, for
                # the reason above: an id is a hint and the bytes are the
                # fact, so a row whose id was edited by hand or written
                # during a half-finished rotation is still read correctly.
                done.current += 1
                continue

            done.rotated += 1
            if dry_run:
                continue

            fresh, fresh_id, _ = fieldcrypt.encrypt(value, normalise=False)
            setattr(row, column.cipher, fresh)
            setattr(row, column.key_id, fresh_id)
            row.save(update_fields=[column.cipher, column.key_id])

        report.append(done)

    return report
