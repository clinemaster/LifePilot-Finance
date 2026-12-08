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
    python manage.py backfill_ownership --check     # fail if any row is unowned
    python manage.py backfill_ownership             # assign

Idempotent: only rows still at the sentinel are touched, so a second run
reports nothing to do and can never move a record that already belongs to
somebody.

**Step 5 depends on this having been run.** Once queries are scoped to the
calling account, a row left at the sentinel belongs to nobody and stops
being visible to anybody.

## `--check`, and why a deployment wants it (T13)

The failure this guards against is silent and total: an upgraded ledger whose
backfill never ran has every row at the sentinel, every query scoped to a real
account matches none of them, and the owner opens the app to **an empty
ledger**. Nothing errors. Nothing is lost either — the rows are all still
there — but the person holding the phone cannot tell those two situations
apart, and "my data is gone" is the worst thing this product can say.

`--check` is that situation, detected before anybody sees it: it writes the
same report as `--dry-run` and then **exits non-zero**, so a deployment script
can run it as a gate rather than reading its output. A deploy that fails here
has one obvious remedy, which is to run the command without the flag.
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
            "--check",
            action="store_true",
            help=(
                "Report and change nothing, but exit non-zero if any record "
                "is still unowned. For a deployment gate — see the module "
                "docstring."
            ),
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
        checking = options["check"]

        address = (options["email"] or settings.LIFEPILOT_OWNER_EMAIL or "").strip().lower()
        if not address and not checking:
            raise CommandError(
                "No owner to attribute records to. Set LIFEPILOT_OWNER_EMAIL, "
                "or pass --email."
            )

        users = get_user_model()
        # Not looked up under --check: a check reads the ledger and has no
        # use for an account, so it must work on a deployment whose owner
        # setting is absent as well as on one whose backfill is pending.
        owner = None if checking else users.objects.filter(email=address).first()

        with db.session(settings.LIFEPILOT_DB) as conn:
            pending = db.count_unassigned(conn)
            total = sum(pending.values())

            self.stdout.write(f"Database: {db.describe_target(settings.LIFEPILOT_DB)}")
            if address:
                self.stdout.write(f"Owner:    {address}")

            if total == 0:
                self.stdout.write(
                    self.style.SUCCESS("Every record already has an owner. Nothing to do.")
                )
                return

            self._report("Unowned records", pending)

            if checking:
                # Non-zero, so a deployment script can gate on this rather
                # than parse the report above.
                raise CommandError(
                    f"{total} record(s) belong to nobody. The ledger will read "
                    "empty for every account until `manage.py "
                    "backfill_ownership` has been run."
                )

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
