"""Encrypt the meeting text that predates Phase 2 Stage 15.

    python manage.py encrypt_meeting_text             # encrypt it
    python manage.py encrypt_meeting_text --dry-run   # report, change nothing
    python manage.py encrypt_meeting_text --check     # exit non-zero if any is left

Stage 15 encrypted what a meeting says (risk R49) the way the wallet
encrypts a document number: additive columns, and the plaintext column left
in place because Rule 4 does not drop one. New rows are written encrypted
from the moment the code ships.

**Rows written before it are still in the clear**, and nothing about the
feature makes that visible: every endpoint reads through
`meetings.encrypted`, which falls back to the plaintext column, so an
unmigrated database looks and behaves exactly like a migrated one. That is
what makes this command necessary rather than tidy — without it, Stage 15
stops the exposure growing and never closes it.

## `--check` is the deployment gate

The same shape as `backfill_ownership --check` and
`sweep_retention --check`: it reports and exits non-zero while any
plaintext is left, so a deployment can refuse rather than quietly keep
serving rows the release was supposed to have protected.

## It is safe to run twice

Each row is encrypted and its plaintext column emptied in one `UPDATE`, and
a row whose cipher is already set is skipped. A run interrupted half way
leaves a database that is partly migrated and wholly readable — the
fallback is per row, not per table — and the next run finishes it.

## What is logged

Counts. Never a sentence, a name or a key, for the reason `sweep_reminders`
gives: these strings are the sensitive part, and a console log is not
exempt from that.
"""

from __future__ import annotations

import logging

from django.core.management.base import BaseCommand, CommandError
from django.db import transaction

log = logging.getLogger(__name__)


class Command(BaseCommand):
    help = "Encrypt transcript and minutes text written before Stage 15."

    def add_arguments(self, parser):
        parser.add_argument(
            "--dry-run",
            action="store_true",
            help="Report how much is still in the clear, and change nothing.",
        )
        parser.add_argument(
            "--check",
            action="store_true",
            help=(
                "Exit non-zero if any meeting text is still in the clear. "
                "Changes nothing."
            ),
        )

    def handle(self, *args, **options):
        from meetings import encrypted
        from meetings.models import Minutes, MinutesItem, TranscriptSegment

        #: Each table, and the plaintext columns to sweep out of it.
        #:
        #: `(model, [(plaintext, cipher, key_id), ...])` — spelled out
        #: rather than derived from the models, because *which column is
        #: the encrypted twin of which* is knowledge this file should
        #: state rather than guess at from names.
        #: The manager is named per entry rather than assumed: `Minutes`
        #: carries an owner and an `OwnedManager` with no unscoped
        #: queryset (D168), so housekeeping over it has to say
        #: `across_accounts` out loud. A segment and an item reach their
        #: owner through a parent and have plain managers.
        work = [
            (
                TranscriptSegment.objects,
                "segment",
                [("text", "text_cipher", "text_key_id")],
            ),
            (
                Minutes.across_accounts,
                "minutes",
                [("body", "body_cipher", "body_key_id")],
            ),
            (
                MinutesItem.objects,
                "item",
                [
                    ("text", "text_cipher", "text_key_id"),
                    (
                        "responsible_name",
                        "responsible_cipher",
                        "responsible_key_id",
                    ),
                ],
            ),
        ]

        checking = options["check"]
        dry_run = options["dry_run"] or checking

        left = 0
        changed = 0

        for manager, label, columns in work:
            for plaintext, cipher_field, key_field in columns:
                rows = manager.exclude(**{plaintext: ""})

                count = rows.count()
                if not count:
                    continue

                self.stdout.write(
                    f"{label}.{plaintext}: {count} row(s) in the clear"
                )
                left += count

                if dry_run:
                    continue

                for row in rows.iterator():
                    text = getattr(row, plaintext)
                    try:
                        value, key_id = encrypted.write(text)
                    except encrypted.FieldCryptUnavailable:
                        raise CommandError(
                            "No field key is configured, so nothing can be "
                            "encrypted. Set LIFEPILOT_FIELD_KEYS first — see "
                            "docs/BACKEND_SETUP.md."
                        ) from None

                    with transaction.atomic():
                        setattr(row, cipher_field, value)
                        setattr(row, key_field, key_id)
                        setattr(row, plaintext, "")
                        row.save(
                            update_fields=[
                                cipher_field,
                                key_field,
                                plaintext,
                            ]
                        )
                    changed += 1

        if checking:
            if left:
                raise CommandError(
                    f"{left} row(s) of meeting text are still in the clear. "
                    "Run `manage.py encrypt_meeting_text`."
                )
            self.stdout.write("No meeting text is stored in the clear.")
            return

        if dry_run:
            self.stdout.write(
                f"{left} row(s) would be encrypted. Nothing was changed."
            )
            return

        if not left:
            self.stdout.write("Nothing to do: no meeting text is in the clear.")
            return

        log.info("Encrypted %s row(s) of meeting text", changed)
        self.stdout.write(f"Encrypted {changed} row(s).")
