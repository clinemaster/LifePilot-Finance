"""Attribute an existing ledger to the account that owns it.

Phase 1B step 4, and decision D21. Migration v9 added `user_id` to every
table that owns records, defaulting to `db.UNASSIGNED_OWNER` — a sentinel no
account can match. This command is what turns those rows into somebody's.

## Why this is a command and not part of the migration

The owner is identified by an email address in Django's settings, and the
engine's migration runner can read neither Django's settings nor Django's
tables: `src/lifepilot/` is framework-free (Rule 3), and the CLI and the
dashboard run with no Django installed at all. A migration that reached for
`accounts_user` would fail on exactly the installation that has no accounts
app — and would still have to guess which account was the owner.

So the migration states the question (`user_id = 0`) and this command
answers it, where both halves are in scope.

## Running it

    python manage.py backfill_ownership --dry-run   # report, change nothing
    python manage.py backfill_ownership             # assign

Idempotent: only rows still at the sentinel are touched, so a second run
reports nothing to do and can never move a record that already belongs to
somebody.

**Step 5 depends on this having been run.** Once queries are scoped to the
calling account, a row left at the sentinel belongs to nobody and stops
being visible to anybody.
"""

from __future__ import annotations

from django.conf import settings
from django.contrib.auth import get_user_model
from django.core.management.base import BaseCommand, CommandError

from lifepilot import db


class Command(BaseCommand):
    help = "Attribute unowned finance records to the configured owner account."

    def add_arguments(self, parser):
        parser.add_argument(
            "--dry-run",
            action="store_true",
            help="Report what would change and write nothing.",
        )
        parser.add_argument(
            "--email",
            default="",
            help=(
                "Attribute to this account instead of $LIFEPILOT_OWNER_EMAIL. "
                "For a deployment whose owner setting has already moved on."
            ),
        )

    def handle(self, *args, **options):
        address = (options["email"] or settings.LIFEPILOT_OWNER_EMAIL or "").strip().lower()
        if not address:
            raise CommandError(
                "No owner to attribute records to. Set LIFEPILOT_OWNER_EMAIL, "
                "or pass --email."
            )

        users = get_user_model()
        owner = users.objects.filter(email=address).first()

        with db.session(settings.LIFEPILOT_DB) as conn:
            pending = db.count_unassigned(conn)
            total = sum(pending.values())

            self.stdout.write(f"Database: {db.describe_target(settings.LIFEPILOT_DB)}")
            self.stdout.write(f"Owner:    {address}")

            if total == 0:
                self.stdout.write(
                    self.style.SUCCESS("Every record already has an owner. Nothing to do.")
                )
                return

            self._report("Unowned records", pending)

            if options["dry_run"]:
                self.stdout.write(
                    self.style.WARNING(f"--dry-run: {total} rows left unchanged.")
                )
                return

            if owner is None:
                # Created rather than refused: the command's whole purpose is
                # to say this ledger belongs to the owner, and it cannot say
                # that if the owner has no row. This is the same account the
                # static-token path would create on first use.
                owner = users.objects.create_user(email=address)
                self.stdout.write(f"Created the owner account (id {owner.pk}).")

            changed = db.assign_owner(conn, owner.pk)
            self._report(f"Attributed to account {owner.pk}", changed)
            self.stdout.write(
                self.style.SUCCESS(f"Done: {sum(changed.values())} rows now owned.")
            )

    def _report(self, heading: str, counts: dict[str, int]) -> None:
        self.stdout.write(f"{heading}:")
        for table, count in counts.items():
            if count:
                self.stdout.write(f"  {table:<22} {count}")
