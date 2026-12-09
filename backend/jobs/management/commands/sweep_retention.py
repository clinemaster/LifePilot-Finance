"""Remove what the retention policy says is no longer kept.

    python manage.py sweep_retention             # purge, and report
    python manage.py sweep_retention --dry-run   # report, purge nothing
    python manage.py sweep_retention --policy    # print the windows and exit
    python manage.py sweep_retention --check     # fail if the policy is not in force

Phase 2 Stage 12, answering warning **W2**. Meant for a daily timer:

    30 3 * * *  cd /srv/lifepilot/backend && python manage.py sweep_retention

`backend/lifepilot_api/retention.py` is the policy and `docs/RETENTION.md`
is the prose. This file is the handle.

## Why a command and not a job

Every other slow thing in this product is a `ProcessingJob`, because every
other slow thing belongs to an account, is asked for by somebody, and has
to be reported back to them. This belongs to the installation. There is
nobody to report it to, no account to scope it by, and nothing in the app
that should be able to ask for it — so the queue would add a row, a retry
policy and an owner column to something that has no use for any of them.

It is also the most destructive thing in the codebase, which is an
argument for the entry point being a person at a shell rather than an
endpoint behind a permission class.

## Start with `--dry-run`

The first run on a database that has never been swept is the one that
removes a year of accumulated rows, and it is worth seeing the counts
before the deletion rather than after. `--dry-run` reports exactly what
the real run would touch, and touches nothing.

## `--check`, and why a deployment wants it (R59)

The policy is enforced by a timer, and an installation that never added
the cron line keeps everything forever with nothing anywhere to say so.
That is risk R59, and it is the same shape as T13 — the backfill that
never ran, where `backfill_ownership --check` refuses the deploy rather
than letting somebody open an empty ledger and wonder.

So this has the same gate. It asks *what should already be gone and is
not*, allowing two days of slack so a deployment whose timer ran last
night passes, and exits non-zero with the counts when the answer is
anything at all. It writes nothing, and it needs no configured owner.

## What is logged

Counts and kinds. Never a title, never a key, never an address — the same
rule the reminder sweep follows, and here it matters more: every row this
command touches is one somebody wanted gone.
"""

from __future__ import annotations

import logging

from django.core.management.base import BaseCommand, CommandError

log = logging.getLogger(__name__)


class Command(BaseCommand):
    help = "Purge rows the retention policy no longer keeps."

    def add_arguments(self, parser):
        parser.add_argument(
            "--dry-run",
            action="store_true",
            help="Report what would be removed, and remove nothing.",
        )
        parser.add_argument(
            "--policy",
            action="store_true",
            help="Print the windows in force, and do nothing else.",
        )
        parser.add_argument(
            "--check",
            action="store_true",
            help=(
                "Exit non-zero if rows the policy no longer keeps are still "
                "here, which means the timer is not running. Changes nothing."
            ),
        )

    def handle(self, *args, **options):
        from lifepilot_api import retention

        if options["policy"]:
            for window in retention.windows():
                state = f"{window.hours}h" if window.enabled else "disabled"
                self.stdout.write(f"{window.kind}: {state} ({window.setting})")
                self.stdout.write(f"    {window.why}")
            return

        if options["check"]:
            late = retention.overdue()
            if not late:
                self.stdout.write("The retention policy is being enforced.")
                return

            for one in late:
                self.stdout.write(f"overdue: {one}")
            raise CommandError(
                "Rows the retention policy no longer keeps are still here. "
                "Is `sweep_retention` installed as a timer? See "
                "docs/RETENTION.md."
            )

        dry_run = options["dry_run"]
        swept = retention.sweep(dry_run=dry_run)

        for one in swept:
            self.stdout.write(str(one))

        rows = sum(one.rows for one in swept)
        files = sum(one.files for one in swept)

        if dry_run:
            self.stdout.write(
                f"Would remove {rows} row(s) and {files} file(s). Nothing was "
                "touched."
            )
            return

        log.info("Retention sweep removed %s rows and %s files", rows, files)
        self.stdout.write(f"Removed {rows} row(s) and {files} file(s).")
