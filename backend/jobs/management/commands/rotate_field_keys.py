"""Re-encrypt every encrypted column, and re-seal every artefact, with the newest key.

    python manage.py rotate_field_keys             # rotate
    python manage.py rotate_field_keys --dry-run   # report, change nothing
    python manage.py rotate_field_keys --check     # exit non-zero if any row is behind

`fieldcrypt` was built for rotation in Phase 2 Stage 2: every ciphertext
records which key wrote it, `LIFEPILOT_FIELD_KEYS` names several, the
newest encrypts and the rest only decrypt. The step that finishes a
rotation — reading each row with whichever key opens it and writing it
back with the newest — had no implementation until Stage 35, so adding a
key was a thing an operator could start and never complete.

## The order to run it in

1. **Add** a new key to `LIFEPILOT_FIELD_KEYS`, **first** in the list,
   keeping the old one after it — the order is the convention
   `docs/BACKEND_SETUP.md` states and `fieldcrypt._configured` reads:
   *newest first*, the first encrypts and the rest only decrypt. New rows
   are written with the new key from that moment; nothing old is touched.
2. `rotate_field_keys` — every old row is read with the old key and
   written back with the new one. Safe to interrupt and safe to repeat:
   one row per save, and every row readable throughout.
3. `rotate_field_keys --check` — exits non-zero while anything is still
   behind. **This is the gate before step 4**, in the same shape as
   `backfill_ownership --check`.
4. **Remove** the old key. Only now, and only if step 3 was silent.

## It reaches the sealed export too

Since Phase 2 Stage 38 (risk R82). The account export is not a column —
it is bytes in the store, sealed by the same envelope, with its key id on
`accounts.AccountExport` — so for three stages this command walked past
it and said *every row is on the current key*. An operator who followed
these instructions exactly could make the one object holding every
document number and every transcript at once permanently unreadable.

It is re-sealed at its own key, with the plaintext never written down and
the row's size and checksum untouched (both describe the plaintext, which
sealing does not change). An object the store no longer has is reported
and does **not** hold the rotation open: dropping a key cannot make a file
that is already gone less readable, and a `--check` that failed for ever
would be the trap this command exists to remove.

## It never writes a row it could not read

A row that no configured key can open is counted as `unreadable` and
left untouched. That row means a key was dropped before this command
ran, and the fix is to put the key back — which stays possible as long as
nothing overwrites the bytes. Overwriting them would turn a recoverable
mistake into a permanent one.

## What is logged

Counts and column names. Never a value: these columns are a document
number, what somebody said in a meeting, and who an action was given to.
A console log is not exempt from that, which is the rule
`sweep_reminders` states and `encrypt_meeting_text` follows.

**Nor a storage key.** An artefact that cannot be found is logged by its
row id, because a key is the one string that leads to the most sensitive
object this product can produce — which is why `AccountExport` exists as
a table rather than as a column on the job row.

## Why it lives in `jobs`

Where `sweep_retention` and `sweep_reminders` live, and for the same
reason: it belongs to no feature. It reads the wallet, the recorder, the
account's own artefact and the store, so the work itself is in
`lifepilot_api/rotation.py` — the package for reads that cross features —
and this file is only the console's half of it.
"""

from __future__ import annotations

import logging

from django.core.management.base import BaseCommand, CommandError

log = logging.getLogger(__name__)


class Command(BaseCommand):
    help = "Re-encrypt every encrypted column and sealed object with the newest field key."

    def add_arguments(self, parser):
        parser.add_argument(
            "--dry-run",
            action="store_true",
            help="Report what would be re-encrypted, and change nothing.",
        )
        parser.add_argument(
            "--check",
            action="store_true",
            help=(
                "Exit non-zero if any row was written by an older key. "
                "Changes nothing — run this before dropping a key."
            ),
        )

    def handle(self, *args, **options):
        from lifepilot_api import fieldcrypt, rotation

        checking = options["check"]
        dry_run = options["dry_run"] or checking

        try:
            current = fieldcrypt.current_key_id()
        except fieldcrypt.FieldCryptUnavailable:
            raise CommandError(
                "LIFEPILOT_FIELD_KEYS is unset, so there is no key to "
                "rotate to. Generate one with:\n"
                '  python -c "from lifepilot_api import fieldcrypt; '
                'print(fieldcrypt.generate_key())"'
            ) from None

        report = rotation.rotate(dry_run=dry_run)

        behind = 0
        unreadable = 0
        missing = 0

        for column in report:
            behind += column.pending
            unreadable += column.unreadable
            missing += column.missing

            if not column.pending:
                continue

            self.stdout.write(
                f"{column.label}: {column.rotated} row(s) to re-encrypt"
                + (
                    f", {column.unreadable} unreadable"
                    if column.unreadable
                    else ""
                )
                + f" — {column.what}"
            )

        if unreadable:
            # Loud, and not a failure of this command: the rows are
            # intact and a key is missing.
            self.stdout.write(
                self.style.ERROR(
                    f"{unreadable} row(s) cannot be read by any configured "
                    "key. Put the key that wrote them back into "
                    "LIFEPILOT_FIELD_KEYS and run this again; nothing has "
                    "been overwritten."
                )
            )

        if missing:
            # Said out loud and not a failure of anything: the row is
            # there, the object is not, and no key can change that.
            self.stdout.write(
                self.style.WARNING(
                    f"{missing} sealed object(s) are no longer in the store. "
                    "Nothing to re-seal, and this does not hold the "
                    "rotation open — the bytes are already gone."
                )
            )

        if checking:
            if behind:
                raise CommandError(
                    f"{behind} row(s) were not written by the current key "
                    f"({current}). Do not drop a key yet."
                )
            self.stdout.write(
                self.style.SUCCESS(f"Every row is on the current key ({current}).")
            )
            return

        if dry_run:
            self.stdout.write(
                f"Dry run: {behind} row(s) would be re-encrypted with {current}."
            )
            return

        rotated = sum(column.rotated for column in report)
        log.info("rotated %s field(s) onto key %s", rotated, current)
        self.stdout.write(
            self.style.SUCCESS(
                f"Re-encrypted {rotated} row(s) with {current}."
                + (
                    " Run with --check before dropping the old key."
                    if rotated
                    else ""
                )
            )
        )
