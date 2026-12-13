"""Write the transactions every account's schedules owe.

Release 2 Phase C, and meant for a timer — the same posture as
`sweep_reminders`, which this is modelled on and for the same reason:

> `POST /api/v1/notifications/sync/` does the same work every time the
> app opens, which is enough for somebody who opens it; this is for the
> person who has not.

For recurrence the stakes of *not* running it are higher than for a
notice, and worth stating plainly. A notice nobody receives is a licence
somebody forgets to renew. A **transaction** nobody generates is a ledger
that is quietly incomplete — reports that are too low, budgets that look
healthier than they are, and a dashboard that is wrong without saying so.

Nothing breaks without it, because every layer is idempotent and the
catch-up walks from each schedule's cursor to today, so whatever runs
first recovers everything missed. What it costs is **timeliness**, which
is risk R97 and the consequence of Q4 being unanswered.
"""

from __future__ import annotations

from django.contrib.auth import get_user_model
from django.core.management.base import BaseCommand
from django.utils import timezone

from jobs import queue
from jobs.models import Kind


class Command(BaseCommand):
    help = "Record the income and expenses every active schedule owes."

    def add_arguments(self, parser) -> None:
        parser.add_argument(
            "--dry-run",
            action="store_true",
            help="Report what is owed and write nothing.",
        )
        parser.add_argument(
            "--run",
            action="store_true",
            help="Hand the work to the runner now instead of queueing it.",
        )

    def handle(self, *args, **options) -> None:
        from api.ledger import ledger
        from lifepilot import db, recurrence

        # There is deliberately no `--today`. It was written first and
        # removed, because it could not reach the work: the handler has no
        # request to take an anchor date from and reads
        # `timezone.localdate()` itself, so a command that accepted a date
        # reported *three occurrences owed* and then queued a job that
        # wrote **eleven**. A dry run that measures a different day from
        # the one the real run uses is worse than no flag at all.
        #
        # Nothing is lost. Generation is a catch-up from each schedule's
        # cursor, so running it today writes everything owed up to today,
        # which is what any backfill would have wanted anyway.
        today = timezone.localdate()

        accounts = get_user_model().objects.filter(deleted_at__isnull=True)
        queued = 0

        for owner in accounts:
            # Asked before anything is queued, so an account with nothing
            # owed costs one read rather than a job row. `due` writes
            # nothing, which is what makes a dry run and a real run ask
            # exactly the same question.
            with ledger() as conn:
                owed = sum(
                    len(recurrence.due(schedule, today=today).occurrences)
                    for schedule in db.list_recurring_schedules(
                        conn, owner_id=owner.pk, status=recurrence.ACTIVE
                    )
                )

            if not owed:
                continue

            if options["dry_run"]:
                self.stdout.write(
                    f"account {owner.pk}: {owed} occurrence(s) owed"
                )
                queued += 1
                continue

            # Keyed on the account and the day, so running this twice
            # on the same day is one job rather than two. The generation
            # itself is idempotent either way; this keeps the job table
            # from filling up with duplicates of work already done.
            job = queue.enqueue(
                owner=owner,
                kind=Kind.RECURRENCE,
                idempotency_key=f"recurrence:{owner.pk}:{today.isoformat()}",
            )
            queued += 1
            self.stdout.write(
                f"account {owner.pk}: {owed} occurrence(s) owed, job {job.pk}"
            )

            if options["run"]:
                queue.execute(job.pk)

        if options["dry_run"]:
            self.stdout.write(f"{queued} account(s) have something owed")
        else:
            self.stdout.write(f"{queued} account(s) queued")
