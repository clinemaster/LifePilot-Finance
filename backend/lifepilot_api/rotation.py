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

## A column is not the only thing a key writes

Phase 2 Stage 38, risk **R82**. The walk above reaches every **column**,
and the account export is not one: it is bytes in the store, sealed by
the same `fieldcrypt` envelope (Stage 17), with its `key_id` on
`accounts.AccountExport` rather than beside a ciphertext. So a rotation
left it exactly where it was, and an operator who followed every
instruction in `rotate_field_keys` — add the key, rotate, `--check`, drop
the old key — could make the one object that holds **every** document
number and **every** transcript at once permanently unreadable, while the
command said *every row is on the current key*.

`ARTEFACTS` is the second registry and `rotate` walks it after the
columns. The two rules above hold unchanged, and the store adds three
states a column does not have:

- **The object is not in the store.** Reported, not touched, and
  deliberately **not** counted as pending — see `Rotated.missing`.
- **The object was never sealed.** An artefact written before Stage 17 is
  readable JSON; it is re-written sealed, which is the same write every
  other value gets.
- **A write that fails.** The object is replaced **at its own key**, so
  the row never points at bytes that are not there. That relies on
  `put` being atomic over a key, which is now stated in the storage
  Protocol rather than assumed.

## Why the registry is a gate

`COLUMNS` and `ARTEFACTS` name everything in the product a field key
writes. A column missing from them would be a column the rotation
silently skips — and the operator would drop the old key believing they
were done. So `tests/test_rotation.py` reads the models and fails on a
`*_cipher` **or** a `*key_id` field that neither list mentions.

That gate is also how R82 lasted three stages. Stage 35 wrote it to ask
about `*_cipher` columns, which is the shape all six of the things it knew
about happened to have — and `AccountExport` has a `key_id` and no cipher,
so the gate could not see the one row that was missing. It asks about the
key id now, which is the column that actually means *a field key wrote
this*.
"""

from __future__ import annotations

import io
import logging
from dataclasses import dataclass

from . import fieldcrypt

log = logging.getLogger(__name__)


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


@dataclass(frozen=True)
class Artefact:
    """One sealed object in the store, and the row that holds its key id.

    Phase 2 Stage 38. The export is the only one today, and this is a
    registry rather than a special case for the reason `COLUMNS` is: the
    next thing this service seals and writes to the store has to be
    impossible to forget.
    """

    label: str
    app: str
    model: str

    #: The column holding the id of the key that sealed the object.
    key_id: str

    #: The column holding the object's key in the store.
    storage_key: str

    what: str

    def rows(self):
        """Every row pointing at an object, across accounts."""
        from django.apps import apps

        model = apps.get_model(self.app, self.model)
        manager = getattr(model, "across_accounts", None) or model._default_manager
        return manager.exclude(**{self.storage_key: ""}).iterator()


#: Every sealed object this service writes.
#:
#: Guarded by the same test as `COLUMNS`, which reads the models for a
#: `key_id` column nothing here reaches — the check that would have caught
#: R82 when the export was sealed in Stage 17.
ARTEFACTS: tuple[Artefact, ...] = (
    Artefact(
        label="accounts.AccountExport",
        app="accounts",
        model="AccountExport",
        key_id="key_id",
        storage_key="storage_key",
        what="one copy of everything an account holds",
    ),
)


@dataclass
class Rotated:
    """What one column's or one artefact's walk did."""

    label: str
    what: str

    #: Rows whose bytes the current key already wrote.
    current: int = 0

    #: Rows re-encrypted by this run.
    rotated: int = 0

    #: Rows no configured key can read. **Not touched** — see the module
    #: docstring, rule 1.
    unreadable: int = 0

    #: Artefacts whose row points at an object the store does not have.
    #:
    #: **Not pending**, which is a judgement worth stating: `--check`
    #: answers *is it safe to drop the old key?*, and an object that is
    #: already gone cannot be made less readable by dropping anything. A
    #: rotation cannot fix it either, so counting it would leave `--check`
    #: failing for ever and the operator unable to finish — the exact
    #: trap this command was written to remove. It is reported loudly
    #: instead.
    missing: int = 0

    @property
    def pending(self) -> int:
        """What a `--check` fails on: rows the current key did not write."""
        return self.rotated + self.unreadable


def rotate(*, dry_run: bool = False) -> list[Rotated]:
    """Re-encrypt every row the current key did not write.

    Returns one [Rotated] per column and one per artefact. A dry run
    counts exactly what a real run would change and writes nothing.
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

    for artefact in ARTEFACTS:
        report.append(_reseal(artefact, dry_run=dry_run))

    return report


def _reseal(artefact: Artefact, *, dry_run: bool) -> Rotated:
    """Re-seal every object [artefact] names that an older key sealed.

    The column walk reads a row and writes a row. This one has to read
    the **store**, which is where the three extra states come from and
    where the care goes: nothing is written until the plaintext is in
    hand, and nothing is removed at all.
    """
    from . import sealed, storage

    done = Rotated(label=artefact.label, what=artefact.what)
    store = storage.provider()
    current = fieldcrypt.current_key_id()

    for row in artefact.rows():
        key = getattr(row, artefact.storage_key)
        key_id = getattr(row, artefact.key_id) or ""

        try:
            with store.open(key, owner_id=row.owner_id) as handle:
                raw = handle.read()
        except storage.StorageRefused as refused:
            if refused.code != "storage.file.missing":
                raise

            # The row says there is an object and the store has none —
            # a crash between the retention sweep's two halves looks
            # exactly like this. Nothing to read, so nothing to write.
            #
            # Only for *that* code. A store that is unreachable is not a
            # file that is gone, and reporting an outage as data loss
            # would tell an operator the opposite of what happened:
            # anything else propagates and the command fails.
            done.missing += 1
            log.warning("no object to re-seal for %s #%s", artefact.label, row.pk)
            continue

        if sealed.is_sealed(raw):
            cipher = raw[len(storage.SEALED_MAGIC) :]
            try:
                body = fieldcrypt.decrypt(cipher, key_id)
            except Exception:
                # Rule 1, byte-for-byte: putting the old key back is a
                # recovery and overwriting the object is not.
                done.unreadable += 1
                continue

            if fieldcrypt.written_by_current(cipher):
                done.current += 1

                # The bytes are right and the row's id is not, which is
                # what a crash between the two writes below leaves
                # behind. Harmless — an id is a hint — and corrected
                # here so the window closes on the next run rather than
                # staying for the life of the row.
                if key_id != current and not dry_run:
                    setattr(row, artefact.key_id, current)
                    row.save(update_fields=[artefact.key_id])
                continue
        else:
            # Written before Stage 17, when the artefact was readable
            # JSON. `sealed.opened` tolerates it on the way out; this is
            # the one walk that can retire it, and an artefact in the
            # clear is the defect that stage exists to prevent.
            body = raw.decode("utf-8")

        done.rotated += 1
        if dry_run:
            continue

        object_bytes, fresh_id = sealed.seal(body)

        # **At its own key**, so the row never points at bytes that are
        # not there: a write that fails leaves the object the old key
        # sealed, which the old key still opens. The store's `put` is
        # atomic over a key — stated in the Protocol, and
        # `LocalFileStorage` writes to a staging name and moves it.
        #
        # `byte_size` and `checksum_sha256` describe the **plaintext**,
        # which sealing does not change, so neither column is touched
        # and the figure the owner checks their file against still
        # matches.
        store.put(
            key,
            io.BytesIO(object_bytes),
            owner_id=row.owner_id,
            content_type=sealed.CONTENT_TYPE,
        )
        # The bytes before the id, and not the other way round. Both
        # orders leave a window, and only this one is harmless: an id is
        # a hint `decrypt` tries first and not a requirement, so a crash
        # here leaves a row naming the old key over bytes the new one
        # sealed — which still opens, and which the branch above
        # corrects on the next run. The other order would have the row
        # claim a key that had sealed nothing, and that one stops
        # opening the moment the old key is dropped.
        setattr(row, artefact.key_id, fresh_id)
        row.save(update_fields=[artefact.key_id])

    return done
