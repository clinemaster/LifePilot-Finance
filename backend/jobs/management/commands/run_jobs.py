"""The worker: do whatever is queued, then stop or wait.

    python manage.py run_jobs                 # drain the queue and exit
    python manage.py run_jobs --forever       # keep going, polling
    python manage.py run_jobs --reclaim-only  # just return stranded jobs

## Why this is worth running even with the `thread` runner

The thread runner is the fast path: a request submits, a thread picks it up,
and the work is usually done before anyone asks. What it cannot do is survive
the process. A job in flight when the server restarts is left in `running`
with nothing running it, and no request will ever submit it again because the
row already exists.

This command is what notices. `--reclaim-only` is the cheapest version of
that — suitable for a frequent timer — and a plain run does the reclaim and
then drains whatever is queued.

## Draining rather than looping forever, by default

A command that exits is easier to schedule, easier to reason about, and
cannot wedge: a timer that fires every minute and a run that takes ninety
seconds overlap harmlessly, because `claim` makes a second worker a no-op on
the same row. `--forever` exists for a development machine where watching the
queue drain is the point.

Nothing here is owner-scoped, and that is the whole function: the worker acts
for nobody in particular. It says so by going through `queue.run_next`, which
uses `across_accounts`.
"""

from __future__ import annotations

import signal
import time

from django.core.management.base import BaseCommand

from jobs import queue
from jobs.models import State


class Command(BaseCommand):
    help = "Run queued background work, and return jobs a restart stranded."

    def add_arguments(self, parser):
        parser.add_argument(
            "--forever",
            action="store_true",
            help="Keep polling instead of exiting when the queue is empty.",
        )
        parser.add_argument(
            "--interval",
            type=float,
            default=2.0,
            help="Seconds to wait between polls with --forever. Default 2.",
        )
        parser.add_argument(
            "--limit",
            type=int,
            default=0,
            help="Stop after this many jobs. 0 means no limit.",
        )
        parser.add_argument(
            "--reclaim-only",
            action="store_true",
            help=(
                "Return long-running jobs to the queue and exit without "
                "running anything. For a frequent timer."
            ),
        )

    def handle(self, *args, **options):
        self._stopping = False
        self._listen_for_a_polite_stop()

        # Both, and in either order: the conditions are disjoint. One
        # returns jobs whose worker is gone; the other stops jobs whose
        # worker is there and getting nowhere (Stage 52, risk R87).
        stopped = queue.end_unending()
        if stopped:
            self.stdout.write(
                self.style.WARNING(
                    f"{stopped} job(s) stopped for running too long"
                )
            )

        reclaimed = queue.reclaim_stale()
        if reclaimed:
            # Worth saying out loud rather than only counting: a number
            # that is never zero is telling you something about how often
            # this deployment is being restarted mid-job.
            self.stdout.write(
                self.style.WARNING(
                    f"Returned {reclaimed} stranded job(s) to the queue."
                )
            )

        # Release 2 Phase M. A live transcription session is not a job --
        # the work happens on a device and reaches no worker -- so it has
        # its own closing sweep here rather than a `Kind` of its own.
        #
        # Beside the two above because it is the same kind of tidy-up: a
        # row left saying `streaming` because an app was killed
        # mid-meeting is the ordinary case, and one left saying it for
        # ever would make both the history and the daily allowance wrong.
        from meetings import live as live_sessions

        abandoned = live_sessions.expire_stale()
        if abandoned:
            self.stdout.write(
                self.style.WARNING(
                    f"Closed {abandoned} abandoned live transcription session(s)."
                )
            )

        # Phase 1 of the shared speech engine. The same sweep for the same
        # reason, over the sessions that are not a meeting: a dictation
        # whose app was killed mid-sentence leaves a row that would
        # otherwise say `connecting` for ever and spend an allowance slot
        # nobody got any speech out of.
        from speech import sessions as speech_sessions

        closed = speech_sessions.expire_stale()
        if closed:
            self.stdout.write(
                self.style.WARNING(
                    f"Closed {closed} abandoned speech session(s)."
                )
            )

        if options["reclaim_only"]:
            return

        done = 0
        limit = options["limit"]

        while not self._stopping:
            job = queue.run_next()

            if job is not None:
                done += 1
                self._report(job)
                if limit and done >= limit:
                    break
                continue

            if not options["forever"]:
                break
            time.sleep(options["interval"])

        self.stdout.write(
            self.style.SUCCESS(f"Ran {done} job(s)." if done else "Nothing to do.")
        )

    def _report(self, job) -> None:
        """One line per job: what it was, and how it ended.

        Ids and states only. A job's *subject* is somebody's document or
        somebody's meeting, and a worker's console output is no more a
        place for that than a log file is.
        """
        line = f"  {job.kind} #{job.pk} -> {job.state}"
        if job.failure_code:
            line += f" ({job.failure_code}, attempt {job.attempts})"

        if job.state == State.SUCCEEDED:
            self.stdout.write(self.style.SUCCESS(line))
        elif job.state == State.FAILED:
            self.stdout.write(self.style.ERROR(line))
        else:
            self.stdout.write(line)

    def _listen_for_a_polite_stop(self) -> None:
        """Finish the job in hand before exiting on Ctrl-C or a shutdown.

        Without this, a stopped worker leaves a `running` row that only
        `reclaim_stale` will recover it once that kind's window has
        passed — twenty minutes for OCR, six hours for a transcription
        (`queue.STALE_AFTER`). With it, the
        common case — a deployment restarting its worker — costs nothing.
        """

        def stop(_signal, _frame):
            if self._stopping:
                return
            self._stopping = True
            self.stdout.write(
                self.style.WARNING("\nStopping after the job in hand.")
            )

        for caught in (signal.SIGINT, signal.SIGTERM):
            try:
                signal.signal(caught, stop)
            except (ValueError, OSError, AttributeError):
                # Not the main thread, or a platform without the signal.
                # A worker that cannot be asked politely still works; it
                # just loses the courtesy.
                pass
