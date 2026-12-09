"""Queue one sweep per account that has something to be told about.

    python manage.py sweep_reminders             # queue the sweeps
    python manage.py sweep_reminders --dry-run   # report, queue nothing
    python manage.py sweep_reminders --run       # queue them and do them now

Phase 2 Stage 8. Meant for a nightly timer:

    0 7 * * *  cd /srv/lifepilot/backend && python manage.py sweep_reminders

## Why this exists when the app's sync already sweeps

`POST /notifications/sync/` does the same work every time the app opens,
and for somebody who opens the app most days that is the whole story. The
person this command is for is the other one — the one who has not opened
it in three weeks, which is exactly the person whose licence quietly
expires. A notice about an expiry is the first thing in this product that
is worth saying *before* being asked.

It stays optional. Nothing breaks on an installation that never adds the
timer; the notices arrive on the next sync instead. That is why this is a
command and not a dependency.

## Why it asks who first

`accounts_with_anything_due` is one query per table across all accounts;
without it a nightly run over a thousand accounts would open the ledger a
thousand times to find the four accounts with an expiring passport. It is
deliberately `across_accounts`, which is the manager that makes crossing
accounts something you can see in the diff.

The sweep itself is then owner-scoped, one account at a time, through a
`Kind.SWEEP` job — so it is retried like any other work, recovered by
`--reclaim-only` like any other work, and visible in the same table.

## Running it twice costs nothing

Three layers of that, and this command adds the first:

1. The job's idempotency key is `sweep:<date>` per account, so a timer
   that fires twice, or an operator running this by hand after it has
   already run, queues nothing new.
2. A notice's own key, so a document inside its reminder window for a
   month produces one notice and not thirty.
3. `Note.reminded_at`, set by a conditional `UPDATE` as each note's notice
   is written.

## What is logged

How many accounts and how many jobs. Never a title, never a document, for
the reason `api/notifications.py` gives: these strings are the sensitive
part, and a cron log is not exempt from that.
"""

from __future__ import annotations

from django.contrib.auth import get_user_model
from django.core.management.base import BaseCommand
from django.utils import timezone

from jobs import queue
from jobs.models import Kind


class Command(BaseCommand):
    help = "Queue a reminder sweep for every account that has one due."

    def add_arguments(self, parser):
        parser.add_argument(
            "--dry-run",
            action="store_true",
            help="Report which accounts have something due, and queue nothing.",
        )
        parser.add_argument(
            "--run",
            action="store_true",
            help=(
                "Hand each sweep to the configured runner now, instead of "
                "leaving it queued for `run_jobs`. With the default inline "
                "runner that means this command does the work itself."
            ),
        )

    def handle(self, *args, **options):
        from lifepilot_api import sweeps

        now = timezone.now()
        today = now.date()

        owner_ids = sweeps.accounts_with_anything_due(today=today, now=now)

        if not owner_ids:
            self.stdout.write("Nothing due.")
            return

        if options["dry_run"]:
            self.stdout.write(
                f"{len(owner_ids)} account(s) have something due; queued nothing."
            )
            return

        users = get_user_model().objects.filter(pk__in=owner_ids)

        queued = 0
        for owner in users:
            queue.enqueue(
                owner=owner,
                kind=Kind.SWEEP,
                # One sweep per account per day. A timer that fires twice
                # gets the first day's job back rather than a second one —
                # which is `enqueue`'s own behaviour on a repeated key, and
                # the reason the date is in it rather than nothing being.
                idempotency_key=f"sweep:{today.isoformat()}",
                # A sweep that fails is not worth three goes: tomorrow's
                # run would find the same thing due and say the same thing,
                # and the notice keys mean it costs nothing to wait.
                max_attempts=1,
                # Queued and left alone by default, because a timer for
                # this and a timer for `run_jobs` are the same two cron
                # lines either way, and a command that only writes rows
                # cannot be the thing that was slow. `--run` goes through
                # `submit`, so *where* the work happens stays the runner
                # seam's decision and not this command's.
                start=options["run"],
            )
            queued += 1

        self.stdout.write(
            f"{len(owner_ids)} account(s) due; {queued} sweep(s) queued."
        )
