# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A personal finance tracker with **one financial engine (Python) and four interfaces over
one database**: a CLI, a server-rendered web dashboard, a Django REST API, and a Flutter
Android app. SQLite when run locally, PostgreSQL when served — same engine, same SQL.
`README.md` is the user-facing tour; `docs/` holds the design records.

```
src/lifepilot/        the engine — standard library only
backend/              Django REST Framework over the engine (optional extra)
  api/                HTTP: views, auth, serializers, the provider seams
  accounts/           identity — the ORM model every record belongs to
  audit/              what happened to somebody's records, append-only
  jobs/               one row per slow thing: OCR, transcription, minutes, sweeps
  wallet/             documents and their scans — the rules, and four tables
  notes/              folders, notes, tags — the rules, and four tables
  meetings/           recordings, transcripts and minutes — the rules, and five tables
  speech/             the shared speech engine — sessions, transcript events,
                      and the eighth provider seam (global voice input and
                      the recorder both read it; neither owns it)
mobile/               Flutter app — presentation only
                      (features/finance/ and features/organize/ are the two
                      hubs behind the bar's middle tabs; both are the app's,
                      not the backend's)
tests/                pytest: domain, CLI, web, the API, and cross-account isolation
docs/                 architecture, API contract, per-feature design records
```

It is single-user *by configuration* and multi-user underneath — a distinction that is
load-bearing when adding a feature, described below.

## Commands

### Python (repo root)

```bash
python -m venv .venv && .venv/Scripts/activate   # Windows; source .venv/bin/activate elsewhere
pip install -e ".[dev]"        # pytest + Django + DRF + google-auth
pip install -e ".[api]"        # the API's deps without pytest
pip install -e .               # CLI + dashboard only — stays dependency-free, deliberately

pytest                                  # whole suite
pytest tests/test_reports.py            # one file
pytest tests/test_reports.py::test_name # one test
pytest -k "budget and not api"          # by expression
LIFEPILOT_LANGUAGE=sw pytest            # same suite with the CLI's default language flipped

lifepilot init                          # create data/finance.db + seed rules
lifepilot serve --open                  # read-only dashboard on 127.0.0.1:8765
lifepilot -L sw report summary          # any command, in Kiswahili
python -m lifepilot --help              # without installing
```

**Run `pytest`, not `python -m pytest`.** They are not the same command: the module form
puts the working directory on `sys.path` and the console script does not, so
`tests/test_meetings.py`'s `from tests.test_minutes import ...` passed one way and raised
`ModuleNotFoundError: No module named 'tests'` the other — for **sixteen stages**, because
the local habit was the module form and CI runs the console script. `pythonpath` in
`pyproject.toml` now carries `.` so both work, and `tests/test_harness.py` holds it. The
general version is the lesson: **verify the suite the way the thing that gates it runs
the suite.**

There is no linter or formatter configured. `pytest` is the gate, and since Phase 1B
step 7 `.github/workflows/ci.yml` enforces it: the suite on SQLite, the dialect-dependent
tests on PostgreSQL, `flutter analyze` + `flutter test`, and a job that installs
`pip install -e .` and drives the CLI to prove the core install still needs nothing. The
*whole* suite on PostgreSQL takes **19-51 minutes** (every test touching Django's tables
migrates a fresh schema), so it is gated on `schedule || workflow_dispatch` rather than
run per push. That figure was "~36 minutes" until it was first observed, on run 17: a
guess, replaced by a measurement. Six observations now, all on `ubuntu-latest`: **18.7**
and **28.9** on the first two scheduled runs, **22** on run 17, then three dispatches —
**50.6** (52934703844, `e696055`), **36.4** (52954043147, `bb7011f`) and **49.9**
(52998547655, `630f568`).

The spread is the point, and it is why this is not quoted as a single number. The
**19-22** written here one morning was obsolete by that evening — two samples that
happened to sit close together, read as a range they did not earn. The **19-29** that
replaced it lasted a fortnight and was then beaten by **75%** in a single reading.

So the range is nearly 3x end to end, and sorted it is the shape that settles what this
paragraph has been circling:

```
18.7    22    28.9    36.4    49.9    50.6
```

Six points spread almost evenly across 19-51, with no cluster anywhere. That is not what
a suite with a characteristic duration looks like — it is what sampling an uneven pool
looks like. **A runner's speed is not a property of this suite**, and six readings on one
label cannot be told apart from six different machines, because `ubuntu-latest` is a pool
and not a machine.

Two candidate stories are dead. The suite is not getting slower: it grew about 2% between
the third reading and the fourth (4123 tests to 4204), nowhere near enough to explain 28.9
to 50.6, and after the 50.6 the next run came back at **36.4 on a larger suite** — a
figure that moves down while the work only grows is measuring the machine. And the order
carries no trend either: 50.6, then 36.4, then 49.9, all within three hours of each other
on the same day.

Do not treat any of these as a budget, and allow an hour for anything that waits on this
job. If something needs to know whether the suite is getting *slower*, this is still the
wrong instrument: six points drawn from a pool answer a question about the pool, and the
answer is that the pool is uneven.

**A seventh run exists and is not a reading.** Run 52993756809, against `56533a1`, was
`cancelled` at **28.1 minutes** by a push to `main` — the collision the concurrency note
below describes. That 28.1 is how long it had been running when it was killed, not how
long the work takes, and the two are not interchangeable: a cancelled job tells you when
it was interrupted and nothing else. It is left out for the same reason the "~36 minutes"
that opens this paragraph was wrong — a number nobody finished measuring.

**The cron was inert for the whole of Phase 1B and Phase 2, and nobody knew**, because
this line said *"it runs nightly and on demand"* and only the second half was ever true.
Two things made it inert, either sufficient on its own:

- GitHub fires `schedule` **only on the default branch**, and the work was on
  `release-1/**` — the half of W1 that `on.push` was widened to cover, left uncovered for
  the cron;
- **`main` had no `.github/workflows/ci.yml`.** The workflow existed only on the release
  branch, so there was no scheduled workflow on the default branch for the cron to fire.

Measured rather than reasoned: at that point the Actions API reported **zero** runs with
`event=schedule` in this repository's history and exactly **one** `workflow_dispatch` —
run 17, recorded by commit `95788c5`, whose subject says *"the nightly PostgreSQL job,
observed at last"* and whose **body** says *"dispatched on demand"*. The evidence that
the cron had never fired was inside the commit that first claimed it had.

**Both of those causes are gone**: `release-1/phase-1b` fast-forwarded into `main`, so
the default branch carries the workflow *and* the `LIFEPILOT_TEST_DATABASE_URL` harness
its Postgres jobs need — without that harness the job sets the variable, `conftest`
ignores it, and a 22-minute "PostgreSQL" run is **SQLite wearing its name**, which is the
false green run 17 went to the trouble of ruling out.

**And the cron still did not fire.** The first slot after that fix — 02:00 UTC on
2026-12-15 — produced nothing: at 05:15 the Actions API reported `event=schedule`
`total_count: 0`, with a clean gap in the run list where the run should have been. Two
necessary causes are not the same as all of them.

The third suspect was **the minute**. GitHub queues `schedule` on a best-effort basis and
documents that runs "can be delayed" and "may be dropped" under load, and `0 2 * * *` sits
on the most contended minute there is. So the cron became **`17 2 * * *`**, which costs a
nightly job nothing.

**It fires every night, and it has done since.** Fifteen scheduled runs as of
2026-12-31, one per night from 2026-12-17, **no gaps and every one green** — including
`pytest (PostgreSQL, everything)`, the full suite against a freshly migrated schema,
which `RELEASE_1_PHASE_2_CLOSE_OUT.md` lists among the things nobody had watched run. It
had not, until the first of these.

The second of them also matters for a reason beyond the count: it ran on `a51c90f`, the
tip of `main`, making it the first scheduled run to cover the Release 2 UI work. Before
it, four merges had landed whose push runs all passed while skipping that job by design —
the gap the gating creates, and the nightly is the only thing that closes it.

**It is also hours late, every night, and that is now measured rather than inferred.**
The cron asks for 02:17 UTC. How long after it the run was actually created:

```
2026-12-17  08:35   378 min        2026-12-25  09:10   414 min
2026-12-18  08:26   370 min        2026-12-26  08:47   390 min
2026-12-19  08:04   347 min        2026-12-27  08:58   401 min
2026-12-20  08:21   365 min        2026-12-28  09:56   460 min
2026-12-21  09:07   411 min        2026-12-29  09:43   447 min
2026-12-22  09:07   411 min        2026-12-30  09:31   434 min
2026-12-23  08:53   396 min        2026-12-31  02:26    10 min
2026-12-24  08:58   402 min
```

Fourteen consecutive nights between **347 and 460 minutes** — a median of 401, call it
six and three quarter hours — and then one at **ten**.

This paragraph used to reason from the first two of those and said so: *"two samples,
strikingly consistent, which makes lateness look like a property of this repository's
scheduling rather than a one-off."* Fourteen say it was right. A contended minute costs
minutes, not a third of a day, so whatever is happening is queueing rather than
contention, and the 02:00 slot that produced nothing on 2026-12-15 was almost certainly
the same lateness, read at 05:15 — three hours in, before the window it actually lands
in.

**The fifteenth is one sample and is written down as one.** Ten minutes is not a small
improvement on 401, it is a different regime, and a single reading cannot tell a change
at GitHub's end from a quiet night. It is here to be checked against, not to be acted
on. If it holds for a week the paragraph above needs rewriting; until then the operative
figure is still *hours*.

Three things follow:

- **Check for the run before concluding it did not happen**, and check late in the day
  rather than three hours after the slot. The 05:15 reading that declared the 02:00 slot
  dead is the mistake this paragraph exists to prevent, and it was made here.
- **The minute change cannot be credited with the lateness, and that is now settled.**
  Fourteen nights under `17 2 * * *` ran between 5.8 and 7.7 hours late, so moving off
  the stampede did not fix lateness — it was never the cause. Whether it helped the cron
  *fire at all* remains unanswerable, because it landed alongside the workflow reaching
  the default branch and nothing separates the two.
- **Fifteen green nights is not a reason to stop dispatching.** The nightly proves the
  suite still passes; it cannot tell you about a commit pushed this morning, and it is
  late by an amount nobody can predict to within six hours.

So: the nightly works, it is hours late, and its timeliness is **not** something to
rely on. Anything that needs the full PostgreSQL suite at a known moment should dispatch
it. Check with:

```bash
curl -s "https://api.github.com/repos/clinemaster/LifePilot-Finance/actions/runs?event=schedule"
```

and dispatch it in the meantime — `gh workflow run ci.yml --ref <branch>`, which needs a
token, where every status *read* above needs none because the repository is public.

**The ref may be any branch, not only `main`**, which matters because `on.push` is
filtered to `main` alone: a push to a feature branch runs nothing, and a `pull_request`
run skips the full PostgreSQL job by design. So a branch gets that job only by being
dispatched. Done on 2026-12-31 against `feat/on-device-speech` (run 52934703844) — the
third `workflow_dispatch` in this repository's history, and the first against anything
that was not a release branch.

**Dispatching against `main` cancels `main`'s own push run**, and nothing said so until
it happened. `ci.yml`'s concurrency group is `${{ github.workflow }}-${{ github.ref }}`
with `cancel-in-progress: true`, which that file explains as costing "one run per branch
rather than one per commit" — true of pushes, and silent about the other events sharing a
ref. A `workflow_dispatch` against `main` has the same `github.ref` as a push to `main`,
so the newer one kills the older. Measured on 2026-12-31: merging PR #3 started push run
52953272167 on `bb7011f` at 11:05:44 UTC, a dispatch at 11:11:10 started 52954043147 on
the same commit, and the push run ended **cancelled** -- five and a half minutes in, with
four jobs still running.

Nothing was lost that time, because a dispatch run is a strict **superset** of a push run
— the same four jobs plus `pytest (PostgreSQL, everything)`. The shape to be careful of
is the one where it is not: a dispatch that is refused, mistyped or aimed at the wrong ref
*after* cancelling a push run leaves no run at all, and a cancelled run is not a red one.
So dispatch against `main` deliberately, and check afterwards that the run you meant
exists.

This does not arise on a feature branch, where `on.push` is filtered out and there is no
push run to cancel.

**And it cuts the other way, where nothing is a superset.** A push to `main`
lands in that same group, so a commit pushed while a dispatch is running
**kills the dispatch** — and a push run skips `pytest (PostgreSQL,
everything)` by design, so what is lost is the only job anybody dispatches
for. Measured on 2026-12-31, by doing it: push run 52997966603 was created
at 16:17:04 and dispatch 52993756809 was cancelled at 16:17:20, **28.6
minutes into the full suite**, sixteen seconds later.

The reasoning that allowed it is the part worth keeping. The direction above
was known and written down; the reverse was assumed harmless on the grounds
that the two would only collide "while runs overlap" — which was true, and
they *were* overlapping, and the conclusion drawn from it was still the
opposite of what the mechanism says. **Do not push to `main` while a
dispatch against it is running**, and remember that a cancelled run is not a
red one, so nothing will tell you.

**Between the two engines, every test executes.** SQLite reports *4204 passed, 23
skipped* (measured on 2026-12-31, on `feat/on-device-speech` at `e696055`), and on
PostgreSQL those 23 are the ones that unskip — so nothing in this suite is skipped
everywhere. Worth knowing because a test skipped on both engines reads as covered and is
not.

Phase K checked that rather than repeating it, and the breakdown is worth having: all 23
skip for the same reason — *PostgreSQL not configured* — and they sit in **three** files,
`test_dialect.py` (17), `test_migrations.py` (4) and `test_harness.py` (2). Running those
three with the variable set is 112 tests in about a minute, because almost none of them
touch Django's tables. That is the cheap way to prove the property; it is **not** the
whole suite, which is the expensive thing the nightly is for.

**The count here is a measurement with a date on it, and it goes stale every phase** —
it read *3209 passed, 22 skipped* until Phase K added 130 tests and a second
dialect-dependent one, *3664* until Phase L added the catalogues, *3708* once §5
and §10 landed, *3836* after Phase M's recorder work, *3886* after Phase P's, *4035*
once Phases Q and R were merged, *4123* after the speech engine's 88, and *4204* on
2026-12-31. That last step is **not** attributed to one phase, deliberately: it spans the
rest of the speech work and Phase S's wallet formats together, and nobody measured in
between, so splitting 81 between them would be arithmetic presented as a reading.
Re-measure rather than trusting it; what does not go stale is the property, which is that
the skip count on SQLite equals the number of tests PostgreSQL unskips — none of Phase M,
P, Q, R, the speech engine or Phase S added a dialect-dependent test, which is why the 23
has not moved since Phase K.

The PostgreSQL **total** is deliberately not quoted here any more. It was, as *"3139
passed, 0 skipped"*, and that stopped being true the moment the suite grew — which is
every phase. Nobody can re-measure it per push, because the full run is on demand (above),
so a figure in this file would be a measurement that silently became a guess. Add the 23
to whatever SQLite reports if you need the arithmetic, and dispatch the run if you need
the fact.

### Backend

```bash
cd backend && python manage.py runserver 127.0.0.1:8000
curl http://127.0.0.1:8000/api/v1/health/
```

`LIFEPILOT_SECRET_KEY` and `LIFEPILOT_OWNER_EMAIL` have no safe defaults — without them
the server refuses to start or refuses every request. `docs/BACKEND_SETUP.md` has the full
environment table. `manage.py migrate` creates `accounts_user` and `audit_auditentry`
(plus inert `django.contrib.auth`/`contenttypes` tables); the finance tables are the
engine's own runner's job and arrive when a connection is opened. Setting up needs both —
see *Two ORM tables, and only two*.

```bash
python manage.py backfill_ownership --dry-run   # report, change nothing
python manage.py backfill_ownership --check     # exit non-zero if any row is unowned
python manage.py backfill_ownership             # attribute pre-ownership rows
```

`--check` is the deployment gate (T13): a ledger whose backfill never ran answers every
scoped query with nothing, so the owner opens the app to an empty ledger and nothing
anywhere says why. It reads only, needs no owner configured, and fails the deploy instead.

```bash
python manage.py run_jobs                 # drain the queue and exit
python manage.py run_jobs --forever       # keep going, polling
python manage.py run_jobs --reclaim-only  # just return jobs a restart stranded
```

The worker. `LIFEPILOT_JOB_RUNNER` decides where work runs — `inline` (the default, and
what the tests use), `thread`, and **`celery`**, which arrived in the Phase 2 close-out.
The `thread` runner is the fast path and cannot survive a restart, which is what
`--reclaim-only` is for on a frequent timer — and it is worth keeping on that timer under
`celery` too: a broker redelivers a message its worker never acknowledged, and it cannot
know about a job whose worker was killed between claiming the row and finishing it.

`celery` needs `pip install -e ".[celery]"` and `LIFEPILOT_CELERY_BROKER`, which has **no
default** for the reason `LIFEPILOT_SECRET_KEY` has none: a guessed `localhost` broker
makes a misconfigured production server look healthy while every job waits in a queue
nobody drains. `lifepilot_api/celery_app.py` holds the app and **one task**, which is a
single line calling `queue.execute` — because `queue.py` already decides which job may
run, how many attempts it has had and what its failure means in the reader's language, and
a second place that knew any of that would be a second copy of the contract. So every
property the queue holds is unchanged: `claim` makes a redelivered message a no-op on the
second worker, `beating` keeps a long transcription from being reclaimed, and
`end_unending` stops one that is alive and getting nowhere.

`CeleryRunner.submit` goes through `transaction.on_commit` rather than a bare `delay`. A
worker that takes the message before the row is visible finds nothing and does nothing, so
the job then waits for a timer. `ATOMIC_REQUESTS` is off today, which makes that a no-op
now and correct the day somebody wraps a view in `atomic`.

**A reclaim window is per kind, and it is a guess** (Phase 2 Stage 43, risk R86).
`reclaim_stale` returns a long-`running` job to the queue on the assumption that the
process running it is gone — and for twenty-seven stages that assumption was one number,
twenty minutes, under a comment saying it was *"longer than any handler should take"*.
D72 permits a **ninety-minute** recording and a transcription provider may be several
times slower than realtime, so for the longest input this product accepts the assumption
was false. A reclaim then did not recover a dead worker: it started a **second,
concurrent** run beside a live one. Measured in Stage 43 — the provider called **twice**
(the bill the transcription handler's own docstring calls the thing that matters most),
the second run writing the transcript, the first hitting `Transcript.recording`'s
uniqueness constraint, and the job settling `jobs.job.failed` and re-queued **while a
good transcript existed**.

The handlers' idempotency guards do not help: they look for the output *before* doing the
work, which protects a sequential re-run after a restart — what their docstrings claim —
and says nothing about two workers at once. So `queue.STALE_AFTER` gives transcription
six hours and minutes two, because the two ways of being wrong are not equal: too long
and a dead job looks alive until the window passes, which a person can wait out; too
short and the product pays twice and then reports a failure for work that succeeded.
`tests/test_jobs.py` ties those windows to `storage.MAX_DURATION_MS` so the numbers
cannot drift apart in silence again.

**And since Stage 44 the windows are the fallback rather than the rule** (R86 closed).
`ProcessingJob.heartbeat_at` is a fact reported by the process doing the work instead of
an inference from a clock: `queue.beating` runs a watchdog thread around the handler
call, and `reclaim_stale` reads **silence first and elapsed time second**. Both halves of
Stage 43's trade got better at once — a job that is beating is not reclaimed while it is
inside its kind's window, and one that has gone quiet is reclaimed after two minutes
instead of six hours.

**That first clause said "never reclaimed however long it runs" until Stage 52**, and it
was both the intent and risk **R87**: *a beat says the process is alive, not that the work
is moving.* A watchdog thread beats on a timer and knows nothing about the work, so a
handler blocked for ever — a database lock, a provider call with no timeout, a loop —
kept a fresh beat and matched no clause in `reclaim_stale` at any age. Measured: a job
beating for **seven days** was not reclaimed, and `may_be_retried` is false while a job
runs, so the owner was told *still working on it* permanently and could not even ask
again. That is Stage 18's defect arriving through a different door.

`queue.end_unending()` is the answer and it **fails** such a job rather than re-queueing
it, which is the design decision worth knowing: `reclaim_stale`'s assumption is *the
process is gone*, and that is what makes running the work again safe. Here the process is
demonstrably **not** gone, so a second run would sit beside a live one — Stage 43's
defect exactly, the provider billed twice and a failure reported for work that succeeded.
So the job stops at `failed` with `jobs.job.stalled`, `may_be_retried` becomes true, and
starting again is a person's decision. The two sweeps' conditions are **disjoint**
(beating-and-overdue versus silent-or-no-beat-and-overdue), so they run in either order
and no row is ever both; `run_jobs` calls both.

Two more things fall out of it. **A late result still wins**: if the wedged handler
eventually finishes, `_succeeded` writes its row unconditionally, so somebody's transcript
is not thrown away by the job that made it being marked failed — deliberate, and held by a
test. And the ceiling **is** `stale_after(kind)`, which already means *the longest this
kind may legitimately run*; what the beat buys is earlier reclaim of a dead worker, not
unlimited life for a live one. Measured in Stage 52 for the slowest of the rest: an export
runs at **0.28 s/MB**, so a 256 MB copy is about 1.2 minutes inside a twenty-minute
window.

`queue.OWN_FAILURES` names the codes the queue stores on its own account — two — and
`tests/test_jobs.py::test_every_code_the_queue_stores_is_classified_and_worded` holds each
to the same two questions as a handler's raise site: is another attempt worth making, and
can the owner read the answer in their own language. It needed a table of its own:
`CLASSIFIED` is keyed on raise sites, and putting a bulk-`UPDATE` code in it broke two
existing gates that were right to object.

Three things about it are load-bearing. **The first beat is one interval in**, so a job
that finishes in milliseconds — every job in the suite — writes nothing, and the watchdog
costs a thread start and no database traffic. **The watchdog closes its own connection**,
because Django connections are per-thread and one left open would leak a connection per
job and hold the SQLite file. And **`touch` is conditional on the row still being
`running`**, the same shape as `claim`, so a last beat landing after the job settled
writes nothing rather than leaving a finished job looking like one in progress.

Null is the honest value in three different situations and a reader must not guess
between them: the job is not running, it was claimed by a worker from before the column
existed, or its runner has no spare thread. In all three `reclaim_stale` falls back to
the per-kind window, so Stage 43's rule is the floor rather than something replaced —
which is also why the migration needs no backfill. `queue.HEARTBEAT_SECONDS = 0` turns
the watchdog off and is a return to Stage 43, not to the defect.

**Every kind has a handler**, which became true in Phase 2 Stage 13 and had not been
before. *Which* `AppConfig.ready` registers each one says whose work it is. **OCR** by
`wallet.apps`, because reading a document's text is the wallet's. **TRANSCRIPTION** and
**MINUTES** by `meetings.apps`, because listening to a meeting and summarising it are the
recorder's. **SWEEP**, **EXPORT** and **RECURRENCE** by `jobs.apps`, because looking for
expiring documents in one pass, copying out everything an account holds, and writing what a
repeating schedule owes belong to no feature — all three read
across all of them.

**RECURRENCE is its own kind rather than more work inside SWEEP** (Release 2 Phase C,
decision D368), which is a reversal of the argument `sweep_job.py` makes against adding
kinds — *"adding a `Kind` would have needed a Django migration to widen the choices"*. It is
worth the migration because the two are not the same risk: a sweep writes **notices** and
this writes **money rows**. Separating them means a failure to generate does not also stop
somebody being told their licence is expiring, the owner can retry one without the other,
and the job list says which of the two went wrong. It takes no `STALE_AFTER` entry, because
the work is bounded at sixty occurrences per schedule and the default twenty minutes is
ample — the honest answer rather than a number copied from a neighbour. Never by the view that queues the job: the worker is the process that
has to run it, and a worker never imports a view.

`tests/test_jobs.py` still holds *a kind with no handler is refused*, by unregistering one
for the length of the test. It used to name whichever kind was unbuilt — OCR, then
TRANSCRIPTION, then MINUTES, then EXPORT — and moving it along was how each stage proved it
had built something.

**A failure is retried only when its cause is unknown** (Phase 2 Stage 18, risk R69).
`JobFailed` is **final**: a coded refusal is a statement about the work — no field key, a
recording past the ceiling, a transcript that is not there — and running the same handler
again a minute later changes none of them, so the job ends `failed` with its attempts
unspent. `JobInterrupted` is the retryable half, and across all four handlers there are
exactly three of them: the `except Exception` around a provider call, where nothing knows
what went wrong.

Until that stage everything went back to `queued` while attempts remained, which every
client reads as *still working on it* — the export answered *your copy is still being
prepared* for ever, and the app disabled its own "ask again" button because it believed
work was in progress. A human retry is still allowed and is the point: somebody installs
Tesseract, configures a key, and taps again (`may_be_retried` is true for a failed job).
`tests/test_jobs.py::test_every_job_failure_is_classified` reads the handlers and fails on
a raise site nobody has classified, so the question is answered by whoever writes it.

```bash
python manage.py generate_recurring             # queue generation per account with something owed
python manage.py generate_recurring --dry-run   # report what is owed, write nothing
python manage.py generate_recurring --run       # hand the work to the runner now
```

Release 2 Phase C. Writes the transactions every active schedule owes, and
meant for a timer in the same way `sweep_reminders` is — except that the
stakes of *not* running it are higher. A notice nobody receives is a
licence somebody forgets to renew; a **transaction** nobody generates is a
ledger that is quietly incomplete, with reports too low and budgets
looking healthier than they are.

Nothing breaks without it. `POST /api/v1/recurring/generate/` does the
same work every time the app opens, and the catch-up walks from each
schedule's cursor to today, so whatever runs first recovers everything
missed. What is lost is **timeliness** (risk R97), which is what **Q4**
being unanswered actually costs.

**There is deliberately no `--today`.** It was written and removed: the
handler has no request to take an anchor date from and reads
`timezone.localdate()` itself, so the flag could not reach the work it
queued — it reported *three occurrences owed* and then wrote **eleven**. A
dry run that measures a different day from the real run is worse than no
flag. Nothing is lost, because generation is a catch-up: running it today
writes everything owed up to today.

```bash
python manage.py sweep_reminders             # queue a sweep per account with something due
python manage.py sweep_reminders --dry-run   # report, queue nothing
python manage.py sweep_reminders --run       # hand them to the runner now
```

Optional, and meant for a nightly timer. `POST /api/v1/notifications/sync/` does the same
work every time the app opens, which is enough for somebody who opens it; this is for the
person who has not, and whose licence is quietly expiring. Nothing breaks without it —
every layer of the sweep is idempotent, which is what makes two ways in safe. See
`docs/NOTIFICATIONS.md` §11.

```bash
python manage.py encrypt_meeting_text          # encrypt what predates Stage 15
python manage.py encrypt_meeting_text --check   # fail if any is still in the clear
```

Only for a database with transcripts written before Stage 15. New rows are
encrypted as they are written; old ones keep their plaintext column and are
read through a fallback, so an unmigrated database **looks and behaves
exactly like a migrated one** — which is why the command exists and why
`--check` is worth putting beside `backfill_ownership --check` in a
deployment.

```bash
python manage.py rotate_field_keys             # re-encrypt with the newest key
python manage.py rotate_field_keys --dry-run   # report, change nothing
python manage.py rotate_field_keys --check     # fail while any row is behind
```

The step that **finishes** a key rotation, added in Phase 2 Stage 35.
Since Stage 49 it re-seals an artefact **to a new key** and moves the row
to it (`put` -> `save` -> `delete`), rather than writing at the object's
own key: a framed artefact is re-sealed by reading and writing in one
pass, and a staging file cannot be moved over a file the same process
still has open — refused outright on Windows, measured rather than
assumed. Every window that leaves is an orphaned object, never a row
naming bytes that are not there.
`fieldcrypt` has recorded which key wrote every ciphertext since Stage 2 and
`LIFEPILOT_FIELD_KEYS` has taken several keys, newest first — but nothing
re-encrypted the old rows, so adding a key was a thing an operator could start
and never complete, and the key they were retiring could never be dropped.

The order is: add the new key **first** in the list keeping the old one, run
this, run it again with `--check` (which exits non-zero while anything is
behind, like `backfill_ownership --check`), and only then remove the old key.
It never writes a row it could not read: a row no configured key opens is
reported and left exactly as it is, because putting the key back is a recovery
and overwriting the bytes is not. `lifepilot_api/rotation.py` holds the walk
and two registries — `COLUMNS` and `ARTEFACTS`.

**`ARTEFACTS` is Stage 38's half** (risk R82), and the reason it exists is the
lesson: a key does not only write columns. The **account export** is bytes in
the store sealed by the same envelope (Stage 17) with its key id on
`accounts.AccountExport`, and the rotation walked straight past it — so an
operator could follow every instruction above and make the one object holding
every document number and every transcript at once permanently unreadable,
while `--check` said *every row is on the current key*. It is re-sealed at its
own key (`put` is atomic over a key, now stated in the storage Protocol, so a
failed write leaves the object the old key sealed rather than half a file), and
the row's `byte_size` and `checksum_sha256` are untouched because both describe
the **plaintext**, which sealing does not change. An object the store no longer
has is reported and deliberately does **not** hold the rotation open: dropping a
key cannot make a file that is already gone less readable, and a `--check` that
failed for ever would be the trap this command exists to remove.

The registry is a gate, and **the gate is what let R82 live for three stages**.
Stage 35 wrote it to ask *is every `*_cipher` column reached?* — the shape all
six of the things it knew about happened to have — and the export has a key id
and no cipher, so it was invisible to that question by construction.
`tests/test_rotation.py` now reads the models for a `*key_id` column that
neither registry reaches, which is the column that actually means *a field key
wrote this*.

```bash
python manage.py sweep_retention             # purge what the policy no longer keeps
python manage.py sweep_retention --dry-run   # report, purge nothing
python manage.py sweep_retention --policy    # print the windows in force
```

The other timer, and the **most destructive code in the repository** (Phase 2 Stage 12,
warning W2 — *"forever" is a choice, not a default*). Abandoned uploads after a day,
soft-deleted rows after a month, dead share links after a week, finished jobs after a
month, audit entries after thirteen months. `docs/RETENTION.md` is the policy and
`backend/lifepilot_api/retention.py` is all of it on one screen.

Three things to know before running it: **start with `--dry-run`** (the first run on a
database that has never been swept is the one that removes a year of rows); **a window of
zero means *keep*, not *delete now***; and **nothing triggers it automatically**, for the
same reason nothing triggers OCR automatically. Bytes go before rows, always — a row is
the only record of its storage key.

**One of the eight sweeps deletes by *not* finding something** (Stage 53, risk R93), and
it is the one to be careful near. Every other starts from a row that says *delete me*;
`orphan_objects` starts from the **store** and removes what no row names. Before it, an
object whose row was never written — a crash between `store.put` and the `create`, in the
export job or the key rotation — was reachable by nothing: `quota` reported **0 bytes**
because it sums rows, every window reported **0** because each starts from one, and the
storage Protocol could not be *asked* what it held. So somebody's identity document could
sit in a private store, uncounted and unfindable, for the life of the account.

`storage.holdings(owner_id)` is the new Protocol method and `uploads.named_keys()` is the
set the sweep spares — built from `TICKETED` and `NEVER_TICKETED` rather than a list of
its own, because a table missing from it would have its files deleted a day after they
arrived. Stage 41's gate fails the build on a `storage_key` column neither registry names;
Stage 53's puts a row in every registered table and fails if its key is not in the set.
Between them: every column registered, every registered table read. The window is not
optional either — `put` returns before its row is written, so an object younger than the
cutoff is never an orphan.

Only for a ledger that predates migration v9, which defaulted `user_id` to
`db.UNASSIGNED_OWNER`. The migration states the question; the command answers it, because
only Django's side knows which address is the owner. It may **only** touch rows belonging
to nobody — `tests/test_ownership.py` is that property.

### Mobile

`flutter` only works from `mobile/`.

```bash
cd mobile
flutter pub get
flutter analyze                               # expected: 0 issues
flutter test                                  # whole suite
flutter test test/reports/annual_test.dart    # one file
flutter test --name "donut"                   # by test name
flutter test --exclude-tags golden            # what CI runs
flutter test --update-goldens test/golden     # regenerate review screenshots
flutter gen-l10n                              # after editing an .arb (output is committed)

flutter run                                                        # mock data, stand-in sign-in
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000        # against a local backend
flutter run --dart-define=GOOGLE_SERVER_CLIENT_ID=<web client id>  # real Google Sign-In
flutter run --dart-define=DOCUMENT_PICKER=fake                     # no camera (desktop, review)
flutter run --dart-define=AUDIO_RECORDER=fake                      # no microphone (desktop, review)
flutter run --dart-define=AUDIO_PLAYER=fake                        # no playback (the default without a backend)
flutter run --dart-define=LINK_OPENER=fake                         # no browser (the default without a backend)
flutter run --dart-define=TRANSCRIPTION_STREAM=fake                 # no live socket (the default without a backend)
flutter run --dart-define=AUDIO_VAULT=fake                          # keep nothing on disk (the default without a backend)
```

**The goldens are a local review artefact, not a gate.** Font hinting differs between
machines, so a PNG rendered here fails on CI for reasons that have nothing to do with the
design; they are tagged `golden` and CI excludes them. What a screenshot catches best — a
row that does not fit — is checked portably instead, by sweeping screens across phone sizes
and text scales and failing on the layout exception (`test/wallet/layout_test.dart`). Add
one of those with a feature; do not add a golden as a regression gate.

**Three widths × three text scales, and the longer language.** Since Phase 2 Stage 32 the
sweep reaches the whole app rather than the four features whose stages happened to write
one: `test/l10n/kiswahili_layout_test.dart` crosses its twenty-one screens with 1.0×, 1.3×
and 2.0× text, and `test/settings/layout_test.dart` and `test/notifications/layout_test.dart`
cover the settings tree, the inbox and the activity screen. That stage found **nine
overflows on seven shipped screens**, all at 1.3× or 2.0×, and the lesson worth keeping is
the shape they shared: *a `Row` with one `Expanded` child and one intrinsic child overflows
as soon as the intrinsic one is wider than the row.* The answer is `Flexible` on the other
child — `StatusIndicator` and `MoneyText` already shrink inside the width they are given —
and never a width threshold, which Stage 13 tried and got wrong by 11px.

**And since Stage 33 a gate says which screens are swept.**
`test/core/sweep_coverage_test.dart` walks `Routes` — the closed list the router test already
holds the router to — and fails on a destination no sweep opens. Three tables, each a
reason rather than a shrug: `exempt` (a path prefix; the design-system gallery), `reached`
(a screen a sweep opens by **navigating**, naming the file and how — the transcript and the
minutes, because tapping *Transcribe* is better coverage than a route constant), and
everything else must be named by a sweep. It also fails a `layout_test` that never changes
the text size, which it caught in its own first run: the meetings sweep hands a scale to its
harness rather than setting the platform value, and both spellings are real.

Two more things that stage settled. **Every sweep overrode the data it swept**, each with
its own seeded ledger and pinned clock, so none of them had ever drawn the state a build
with no backend starts in — `test/dashboard/layout_test.dart`'s last group pumps the app
with nothing seeded, in two months, because the budget status the mock computes is what
decides how wide the widest label is. And **a fixed-height placeholder is a row that does
not fit**: the annual report's two loading skeletons are 424 logical pixels in a box that is
397 at 2.0×, which is why that screen's `_ => …` branch scrolls.

**And since Stage 39 a sweep asks what no isolated widget can answer.**
`test/core/screen_accessibility_test.dart` opens every destination in **both themes**
at 1.0x and 2.0x text and runs Flutter's own `androidTapTargetGuideline`,
`labeledTapTargetGuideline` and `textContrastGuideline` over the laid-out semantics
tree. `test/accessibility_test.dart` had held this product's accessibility promises
since Phase 1 and is careful work — WCAG luminance from the spec, a 48x48 floor, a
screen reader's sentence for an amount — but every test in it mounts **one widget**
and measures **one pair of colours**, so it answered *does the design system meet the
guidelines?* and nothing asked *do the screens?*. That is R42's shape, and R42
survived nineteen stages.

The first run found five defects. Two things a screen reader could find and not name:
the **welcome screen's brand mark** (an 88x88 node carrying the developer long-press,
announced as actionable with no label — the first such node on the first screen
anybody meets, now out of the semantics tree) and a **notification settings switch**
announced as *"on, switch"*, because `SettingsRow` merged its semantics for a row that
*opens* something and not for a row whose control **is** the row. Then **text below AA
on fifteen screens, in both themes**: `textSecondary` promised *AA at any size* and
had been measured against two of the three surfaces (4.34:1 on `surfaceMuted`, where
every input fill and table stripe is); `textTertiary` was documented *large text only*
and used at 12pt in **a hundred and twenty places**, so the exemption was the part
that was wrong; and in the dark theme `infoText` **was** `info` — one colour under two
names — while `darkExpenseText` measured 3.62:1 on its own tint. `app_colors.dart`
already explained beside the red that an ink must be measured against its own tint and
ended *"Caught by a contrast test, not by eye"*; the dark palette has five tints and
that had been checked for none of them. And the **assistant's app-bar title** was
squeezed to 18.8 of 320 points at 2.0x by an unconstrained usage badge — no overflow,
no exception, so every layout sweep passed, and it surfaced only because the contrast
guideline sampled a node too narrow to hold a glyph and reported 1.00:1.

Two rules come out of it. **Every text ink is AA at any size on every surface** —
there is no large-text exemption left, `textDisabled` excepted because WCAG exempts
inactive controls — and `accessibility_test.dart` now crosses the inks with the
grounds **by slot, over both palettes**, so a token that changes or a theme that is
added is covered without anybody adding a pair. **A mark is never an ink**, in either
theme. The arithmetic half and the on-screen half catch the same defect two ways,
deliberately: the matrix is milliseconds and knows the palette, the sweep is six
minutes and knows the pairings the palette does not know it has. A gate reads `Routes`
and fails on a destination neither opens.

It also found that `L10nHarness` had never overridden the **tray** seam, so the
Kiswahili sweep had been opening the notification settings screen against a failed
platform call since Stage 8 — and that nothing reported it, because a channel answers
*after the test body ends* and an error that lands then is reported by nothing. That
is **R83**, whose first half Stage 40 closed.

**A test never reaches a device**, and since Stage 40 that is a gate rather than a
habit. Each seam is chosen by a `--dart-define` and **the absence of the define
selects the device implementation**, so in a widget test four of the six resolved to
the real thing: `DeviceSpeechService`, `DeviceDocumentPicker`, `DeviceAudioRecorder`
and `LocalDeviceNotifier` — the last with no fake branch in `lib/` at all.
`test/core/device_seams.dart` is the one list of fakes, with a named parameter per
seam so a harness wanting a particular one passes it through rather than adding a
second override, and `test/core/seam_coverage_test.dart` fails the build when a file
that boots `LifePilotApp` does not take them, when a seam is missing from the list
(the seams are **read from `lib/`** — a provider whose body constructs a `Device*` or
`Local*` class — so the seventh is covered the day it is written), or when anything
overrides a seam twice.

It is structural because a source gate cannot be fooled by timing, and because the
rule was already written down in `RecordingNotifier`'s own docstring: *"A widget test
has no notification tray and must never ask for one."*

**And since Stage 51 the timing half is closed too** (R83's second half), with a
correction to how Stage 39 described it. That stage said *"a platform channel answers
after the test body ends, and an error that lands then is reported by nothing"*.
Measured, every clause of that is wrong: `package:test` gives each test its own error
zone, the zone **outlives the body**, and a late error is attributed to the test that
started it — printing *"This test failed after it had already completed"* and
re-marking a test the reporter had already shown as passed. A three-test file was
probed with a mock channel throwing 50ms late, a timer and a microtask, and all three
failed the run.

What is blind is **the end of a file**. When the test that starts the work is the last
one, nothing afterwards keeps the isolate busy: the run finishes and the error arrives
into a process that has stopped caring. A one-test file with a fifty-millisecond
failure said *All tests passed*. That is the end of each of 120 files, and it is where
a sweep tends to live, because sweeps are long and get written last — Stage 39's tray
was exactly that, and the only reason that stage caught it was a `pump(1s)` added for
an unrelated reason.

So the framework was never missing a mechanism; it was missing **time**.
`mobile/test/flutter_test_config.dart` — the one hook Flutter gives a package, wrapping
`main()` for every test file — registers the file's last `tearDownAll` and waits 150ms
in it. Nothing else: an earlier version installed a `runZonedGuarded` trap of its own,
and the probe proved that list can never fill, because a test's zone is a child of it
and claims the error first. **A trap that cannot fire is worse than no trap**, so it
was deleted.

The cost is 150ms per *file* — about eighteen seconds on a nine-minute run — and the
limit is honest and written down: a failure parked behind a timer longer than that
still passes, and waiting three seconds a file would cost six minutes to catch a shape
nothing in this app has.

`test/core/late_errors_test.dart` holds it, and it is the one test in this suite that
**runs a subprocess**, because the property is *a file whose last test fails late does
not report success* and a test demonstrating that from inside would be that failure.
`test/core/late_error_probe.dart` is a file that passes and then fails on purpose,
named without `_test` so the suite never runs it. Twenty seconds, and worth it: what
was wrong with the first config was in its **wiring** — it drained microtasks, where
the error it existed for is fifty milliseconds away on the clock — and a unit test of
the logic passed over exactly that.

To actually launch it on an emulator here, use the `run-mobile-app` skill — the emulator
and `adb` on this machine need non-obvious handling and will otherwise waste ~10 minutes.

## The five architectural rules

Rules 1–4 are from `docs/PROPOSED_SYSTEM_ARCHITECTURE.md` §3; Rule 5 was added by
`docs/RELEASE_1_PHASE_1_REVIEW.md` §14 and is enforced from Phase 1B step 5. These are the
load-bearing constraints; breaking one is a defect, not a style disagreement.

1. **One financial engine, in Python.** All aggregation, categorization and budget
   evaluation lives in `reports.py`, `categorize.py`, `budgets.py`, `savings.py`. If a
   number appears on a Flutter screen or an HTML page, an API response or a report
   function produced that number. Review heuristic: a Dart file applying `+`, `-` or `/`
   to a `*Cents`/minor-unit value, or folding over amounts, is a bug unless it is laying
   out a chart bar. `Money` has no `+` operator on purpose.
2. **Integer minor units cross every boundary** — storage, domain, JSON, Dart. Never
   float, never `Decimal`, never a formatted string as the only representation. JSON
   fields are `amount_minor` / `*_cents`. The unit is the *currency's* minor unit, so
   `currency_digits` travels with the amount (TZS has none: `12500` is TSh 12,500).
   Currencies are never summed — `totals` is a list, one entry per currency.
3. **The domain layer takes no web framework.** Nothing in `src/lifepilot/` imports Django,
   DRF or HTTP. It *may* import a database driver, declared as an optional extra
   (`pip install -e ".[postgres]"`), which is what lets the engine run on PostgreSQL when
   served and SQLite when run locally — `dialect.py` imports psycopg lazily, so
   `pip install -e .` still installs nothing. HTTP stops at `backend/api/`, and custody of
   bytes (storage, OCR, transcription) belongs in `backend/`, never in the engine.
4. **Database changes are additive and versioned.** No `DROP`, no type change, no rename.
   New columns arrive with a `DEFAULT`. Finance tables go through the migration runner in
   `db.py` (`SCHEMA_VERSION`, `MIGRATIONS`, keyed on the version the database reports:
   `PRAGMA user_version` on SQLite, a `schema_version` row on PostgreSQL), and
   `tests/test_migrations.py` upgrades a database *built by the previous version* — a
   fresh database only proves the schema parses. Django's own tables go through Django's
   runner instead; the two runners never touch each other's tables.
5. **Ownership is a required argument, not a filter.** Every engine function reading or
   writing a stored record takes the owner as a **required keyword argument** — never an
   optional parameter, never a default, never a field on a query object that could be left
   unset. A missing owner is a `TypeError` at the call site, not a query that quietly
   returns somebody else's rows. `tests/test_isolation.py` drives two accounts and walks
   the engine with `inspect`, so a function added later is covered without anybody
   remembering to cover it.

## Layering

```
db.py                 the schema, the migrations, and most of the SQL
dialect.py            the one place SQLite and PostgreSQL differ
money/models/periods  value types, parsing, date windows
reports, categorize, budgets, savings, notifications, voice, assistant
                      every financial rule and derived figure
services.py           orchestration shared by interfaces — no SQL, no new rules
cli.py / web.py+render.py / backend/api/    interfaces: words, HTML, HTTP
```

A new rule belongs in the engine layer, not in an interface. `services.py` exists so the
API and the CLI do not each re-derive "which month did they mean, and what goes on the
dashboard".

Nearly all of the engine's SQL is in `db.py`. `reports.py` and `categorize.py` hold the
rest, because there the SQL *is* the aggregation logic, and `dialect.py` holds the handful
of statements that exist only because the two engines differ. An **interface** holding SQL
is a defect, and none do — `grep` the interfaces for `SELECT` before adding one. Every
statement runs through `dialect.Connection`, so it works on both engines wherever it is
written.

### What the ORM may hold, and what it may never

Every figure goes `backend/api/ → lifepilot.services → lifepilot.db → the database`. **There
is no ORM model for a transaction, a budget or a goal, and there must never be one** — the
schema, the migration runner and the engine already exist and Rule 1 says there is one of
each. That sentence is the rule; everything below is which tables the ORM is allowed.

This section used to be called *"Two ORM tables, and only two"*, and counting stopped being
useful when decision **D67** approved `wallet`, `notes` and `meetings` as Django apps. The
count was always a proxy for the principle, so here is the principle: the ORM holds
**identity, custody and operational state**. It never holds a financial record, and it never
computes a figure.

- **`accounts.User`** (step 3). Identity is custody of a person's record, and the engine
  could not hold it anyway because Rule 3 keeps `src/lifepilot/` framework-free.

  **Two deletion columns, not one** (Stage 13), and the difference is the whole safety
  property of account deletion. `deletion_requested_at` is the grace window and leaves
  the account **usable**, because somebody who asked by mistake has to be able to sign in
  and say so; `deleted_at` is the point of no return, set by the purge as it begins, and
  `is_usable` is false from there. An account that cannot sign in cannot change its mind.

- **`accounts.AccountExport`** (Stage 13). Where one copy of everything an account holds
  is waiting to be fetched: an owner, a storage key, a size and a checksum. Byte custody,
  which is D67's test. It is the shortest-lived row in the product — the artefact holds
  every transcript and all of a document's text at once, so the retention policy removes
  it after a day — and the key lives here rather than on the job row for the reason that
  table holds no content.

  **Framed since Stage 49** (risk R91), which is the thing to know before
  touching the artefact's bytes. `LPSEAL2` is the magic number then one
  `fieldcrypt` envelope per frame, each behind its own four-byte length, so
  rendering, sealing, storing, serving and opening are each O(one frame) —
  where Stage 17's `LPSEAL1` was one Fernet token over the whole document,
  and one token needs its whole plaintext in memory. That is why Stage 48
  could only *refuse* a large account its copy. Both formats open, only the
  second is written, and `rotate_field_keys` upgrades an old object when it
  walks one.

  Three rules come out of it, and all three are held by
  `tests/test_export_frames.py`:

  - **There is one reader.** `sealed.opened_stream` is the only thing that
    decides what format an object is in. The defect that taught this was
    live and green: `opened` stripped `len(SEALED_MAGIC)` bytes and
    decrypted the rest — as did `rotation._reseal`, which had its own copy
    of the same two lines — and against a framed object that leaves the
    first frame's length prefix glued to the token, where `base64`
    **silently discards bytes outside its alphabet**. So it worked or
    failed on whether a length happened to contain a letter, a digit, `-`,
    `_` or `=`. The fixtures' 2,198-byte document gave `00 00 0b cc` and
    opened perfectly; seventeen tests passed over a reader that was wrong
    for most inputs. The gate plays every prefix.
  - **A frame is a run of characters, never half of one**, which is why
    `seal_frames` takes `str` fragments: a boundary chosen in bytes can
    fall inside a UTF-8 character. The fragments come from
    `json.JSONEncoder.iterencode`, and `export.rendered` is **kept** as a
    plain `json.dumps` so the two can be held equal — a one-shot renderer
    defined as the join of the fragments makes that test a tautology,
    which it was until the gate was broken on purpose and did not fail.
  - **The new copy is written before the old one is removed.** The ceiling
    is checked as the document goes into the store, so
    `account.export.too_large` is raised from inside the generator `put`
    is pulling; with the old order the previous artefact would already be
    gone. Stage 48's property — *a previous copy survives a refusal* — is
    worth more than the seconds in which two copies overlap.

  **Two size ceilings, both enforced since Stage 48** (risk R91).
  `ARTEFACT_PLAINTEXT_BYTES` (64 MB) bounds the document and `ARTEFACT_BYTES`
  (96 MB) the object it seals into, because a Fernet token is about four thirds
  of what went in. Only the second existed before, and the comment beside it had
  named the consequence — *"the export would otherwise build successfully and be
  refused on the way into the store, which is the worst of both"* — while nothing
  enforced the first. So that is what happened: a large account read every row,
  rendered the document, sealed it, and was refused by `put` at the very end.
  `export_job` now checks the moment the document is rendered, which is the first
  point the answer is known and the last before the second and third copies, and
  fails with `account.export.too_large` worded about the account's records rather
  than about a file. Measured: **574 bytes** a transaction, so 64 MB is about
  **110,000** of them — where the old comment claimed "a decade of records",
  which at a thousand a month is 120,000 and does not fit.
  `tests/test_export_size.py` holds the ratio between the two ceilings and
  **re-measures the coverage on every run**, so the claim cannot quietly stop
  being true. Stage 49 raised them to **256 MB** and **384 MB**, because
  frames took memory out of the reason: what bounds a copy now is
  `export.build`, which still materialises every row before any of them are
  rendered (R92). Neither thing that fills it is charged for: the quota counts bytes
  in the store, and a note body and a transaction row are in the database.

  **Sealed at rest since Stage 17** (risk R62), which is the thing to know before
  touching the export. For four stages the object in the store was readable JSON: a
  transcript that `fieldcrypt` protects in its column was plain text in the one file that
  holds all of them. It is now an envelope — `lifepilot_api/sealed.py`, the same
  primitive, with `key_id` on the row — and `GET /account/export/{token}/` is what opens
  it, because a link that hands over the store's bytes hands over the envelope. Two rules
  fall out of that: **there is no artefact content type that means plaintext**
  (`storage.ARTEFACT_BYTES`), and **a server with no field keys fails the export** rather
  than writing a readable one. `tests/test_export_privacy.py` holds both.
- **`audit.AuditEntry`** (step 7). What happened to somebody's records, append-only:
  `save()` refuses to rewrite an existing row, and there is no update or delete API. A row
  is an event type from a closed list, the account, optionally a target kind and id,
  optionally the caller's address, and a time. **There is deliberately no free-text
  column** — a `details` field is where somebody eventually puts an amount, a document
  number or an OCR excerpt, and an audit trail that accumulates the data it is auditing is
  a second copy of the thing that needed protecting. Record events through
  `audit.trail`'s verbs, which never fail the request they are auditing.

  **Every name in the closed list is written by something**, held by
  `tests/test_audit.py::TestTheVocabulary` since Phase 2 Stage 30 — the dead-ARB-key
  rule applied to the audit vocabulary, because a declared event nobody records *reads
  as covered*. One was not: `sign_in_refused` was declared in step 7, named in
  `trail.ADDRESS_MATTERS` the same day as one of the two events where the caller's
  address is the point, and written by nothing for twenty-three stages. The same test
  reads every call site and fails on an event name the catalogue does not have, which
  matters because `api/authentication.py` spells its events as **strings** (it is
  imported before `django.setup()`, so it cannot import the enum) and `trail.record`
  raises on a name it does not know.

  **An event's label names the moment it is recorded**, which took a correction in
  Stage 36 (risk R77). `document_downloaded` said *"Document file downloaded"* and
  fires when the server hands out a **signed URL**; the fetch that follows goes
  straight to the store, and with an object store never reaches this server at all —
  so issuing is the only moment any deployment can record, and the label was the half
  that had to change. It and `recording_downloaded` now read *"Scan link issued"* and
  *"Audio link issued"*, in both languages. The value in the column is untouched:
  renaming it would have split one event across two spellings for no gain.

  **A refused sign-in is now recorded on the owner's trail** — a verified Google token
  for another account, or a second identity presenting an address that is taken — with
  the caller's address and nothing else. Not the attempted email: there is nowhere to
  put it and no reason to keep it. At most one entry per address per hour, because the
  caller decides how many refusals happen and must not get to decide how long the
  owner's trail is. Stage 30 reversed step 7's decision that a stranger's attempt *must
  not* appear there: the trail records events concerning the **account**, not actions by
  the owner, and `share_resolved` — somebody else opening a shared document — was
  already the precedent sitting in the same frozenset.
- **`jobs.ProcessingJob`** (Phase 2 Stage 1). One row per slow thing — OCR, transcription,
  AI minutes, an export, a scheduled sweep — so *"is it done yet?"* has one answer and one
  endpoint instead of a status column on every feature's table. Ids, states, counts and
  times; **no content**, for the reason the audit trail has none. `failure_code` is a
  refusal code, worded at the edge. Ask for work through `jobs.queue`'s verbs, never by
  writing the model.

- **The `wallet` tables** — `Document`, `DocumentFile`, `OcrResult`, `DocumentShare`
  (Phase 2 Stages 2–4). A document somebody keeps, the scans that are it, their text,
  and the links that let somebody else see them. Byte custody, which is decision D67's
  test for whether something belongs here. The *rules* are not in the models:
  `wallet/kinds.py`, `wallet/expiry.py`, `wallet/inspect_file.py` and
  `wallet/shares.py` import no Django, so the awkward cases are tested as tables.
  **Both a document number and its OCR text are encrypted** (`fieldcrypt.py`, D76 and
  D112) — the text of a card contains the number, so protecting one and not the other
  made the careful column decoration. A share token is stored **hashed** and shown
  once. See `docs/WALLET.md`; sharing is the most security-bearing thing in the
  product.

  **The app stopped offering sharing on 2026-12-28**, at the owner's request: the
  *Create link* button, the share sheet and the Shares section are gone from
  `document_detail_screen.dart`, and `documentSharesProvider` and the two controller
  methods went with them. **The server kept everything** — the table, the endpoints,
  `wallet/shares.py` and `tests/test_api_shares.py` — because Rule 4 forbids dropping
  a table and because the security properties are worth keeping tested whether or not
  a screen reaches them. So a link made before that date still expires and can still
  be revoked exactly as it did; what no longer exists is a way to make or stop one
  from a phone. Fourteen ARB keys became dead and were removed in both languages,
  which is the gate in `test/l10n/translations_test.dart` doing its job — the eight
  that remain are read by `document_share.dart`, which the repository layer still
  needs.

- **The `notes` tables** — `Folder`, `Note`, `Tag`, `NoteDocument` (Phase 2
  Stage 6). What somebody writes down and where they keep it. **It is a
  notepad and deliberately not a diary**: there is no entry date, no "one
  note per day" uniqueness and no endpoint that means "today's note", and
  that absence is the feature the directive asked for. The rules are
  framework-free as the wallet's are — `notes/folders.py` (cycles and
  depth), `notes/tags.py` (when two tags are one), `notes/search.py` (what
  the words are, never how they are matched), `notes/reminders.py`,
  `notes/limits.py`. A note's body is stored **in the clear**, which is
  decision D128 and the one place this module departs from the wallet's
  instinct: the directive asks for search, a database cannot search what it
  cannot read, and a server that could would be one that decrypts every
  note to answer a query. See `docs/NOTES.md`.

- **The `meetings` tables** — `Recording`, `Transcript`, `TranscriptSegment`
  (Phase 2 Stage 9), `Minutes`, `MinutesItem` (Stage 10). A meeting somebody
  recorded, what was said in it, and what was decided.
  Byte custody again, and **the only feature in this product that records
  other people**: every other row holds one person's own information, and a
  transcript holds a room's. The rules are framework-free as the other two
  apps' are — `meetings/consent.py`, `meetings/languages.py`,
  `meetings/segments.py`, `meetings/limits.py`, `meetings/minutes.py`,
  `meetings/cues.py`, `meetings/export.py`.

  Three things about these tables are load-bearing rather than incidental.
  **`consent_acknowledged_at` is `NOT NULL` with no default**, because the
  directive prohibits covert recording and *a schema constraint outlives a
  UI intention*; there is no `consent_declined` state, because a declined
  recording is one that does not exist. **The transcript is three tables
  and not a column**, because Stage 10's minutes cite the segment every
  extracted item came from, and a citation into a text blob breaks the
  moment somebody edits a word.

  **A recording's length is read from the file**, not taken from the client
  (Stage 16, risk R50). `meetings/audio.py` reads `moov/mvhd` out of an
  ISO-BMFF header or the byte rate out of a WAV's — no decoder, no system
  binary — while the confirm step is already walking the bytes for the
  checksum. Until then D72's ninety-minute ceiling was enforced against a
  number the uploader chose, so a three-hour meeting declared as sixty
  seconds passed every check: the byte cap does not catch it either, since
  three hours at 32 kbps is about 43 MB against a 150 MB limit. The ticket
  still checks the claim — cheap, before any bytes move — and the confirm
  checks the file. `measured_duration_ms` is null when the container does
  not say, which is how a reader tells a figure from a claim.

  **What a meeting says is encrypted at rest** since Phase 2 Stage 15
  (closing risk R49): the transcript's segments, the reviewer's summary,
  every extracted statement and every responsible name, through the same
  `fieldcrypt` envelope a document number has used since Stage 2. It was
  in the clear for six stages *by the same argument as a note's body* —
  and that argument never applied, because D128 keeps a note readable so
  it can be **searched** and nothing searches a transcript. Read it
  through `meetings/encrypted.py`, which is the one place that decides
  when a transcript is decrypted, and never off the model. A server with
  no `LIFEPILOT_FIELD_KEYS` fails the transcription job rather than
  keeping plaintext.

  Stage 10 added the fourth load-bearing thing, and it is the rule the
  minutes rest on — with the correction Stage 34 had to make to it.
  **`MinutesItem.source_segment` is `on_delete=RESTRICT`, never `PROTECT`**:
  Django's `PROTECT` raises even when the citing row is being deleted in the
  same operation, so for twenty-four stages deleting a recording that had been
  written up raised `ProtectedError` — which meant an account that had ever
  drafted minutes **could not be deleted**, and `sweep_retention` died on the
  first soft-deleted recording with minutes, taking every other account's
  retention with it. `RESTRICT` means *not while it is cited, unless the
  citation is going too*, which is what that field was always for.
  `tests/test_purge_coverage.py` is the gate: one row in every table we own,
  a purge, and a walk over `apps.get_models()` that fails on anything left.
  **`MinutesItem.source_segment` is not nullable**, and
  `meetings.minutes.resolve` drops any item whose citation is missing or
  outside the transcript *before* it reaches a row. The assistant's rule
  generalised — *a provider may summarise segments it was given, and every
  extracted item points at one*. Nothing may add an item by hand, for the
  same reason. See `docs/MEETINGS.md`.

- **The `speech` tables** — `SpeechSession`, `TranscriptEvent` (Phase 1 of the
  shared speech engine). One row per time somebody asked for speech
  recognition, and the events it produced. Operational state and custody of
  what was said, which is D67's test — and **in their own app**, which is the
  decision to understand before touching them.

  A capability two features need does not live inside one of them. Global voice
  input is a finance screen and the recorder is `meetings`, and this product has
  twice paid for putting a shared read inside one feature: `wallet/quota.py`
  counted one feature's bytes for twelve stages while the recorder stored past
  the allowance (R51), and `StorageUsage` sat on `WalletRepository` so the
  recorder would have had to reach into another feature to ask about its own
  uploads (R63). `lifepilot_api/quota.py`'s rule — *a read that needs two
  features moves to where both can see it* — applied before the second feature
  exists rather than after it has been wrong for twelve stages.

  Four things are load-bearing:

  - **There is no credential column and there must never be one.**
    `meetings.LiveSession` says this and it is just as true here: the temporary
    key is handed to the client once and written down nowhere. A column holding
    one turns a single database read into provider credentials.
  - **`session_type` is a column because §6 says the two must not be mixed.** A
    dictation is bounded at two minutes, counted against its own allowance, and
    asks the engine for endpoint detection and **no** diarization; a meeting runs
    to D72's ninety and asks for the opposite. One table with a type column
    rather than two, because every field is the same for both and only the
    ceilings differ — and those are functions of the type.
  - **A finalised event is never rewritten**, which is the rule the whole of §7
    rests on. `speech/events.py` is pure and holds it as a table of cases; the
    uniqueness constraint on `(session, sequence)` is duplicate prevention in the
    schema, so a race between two frames cannot produce two rows at one
    position. **Two watermarks**, and the difference was a defect: the mark that
    protects settled text is where the *already stored* settled audio ends.
    Advancing one mark while walking a frame meant two people talking over each
    other lost a line.
  - **The words are encrypted and the comparison is not.** `text_cipher` goes
    through the same `fieldcrypt` envelope as a transcript segment (D128 does not
    apply: nothing searches a speech event), and `_as_events` decrypts before
    comparing — *compare the ciphertexts* would silently disable the rule above,
    because Fernet is randomised and the same sentence sealed twice is two
    different byte strings.

  **There were two session tables, and the duplication resolved itself.**
  The recorder kept `meetings.LiveSession` because its payload's state
  vocabulary was a shipped contract the Flutter app read. Recognition then
  moved on-device: nothing mints a live session any more, the endpoints
  that did are gone, and the table is history Rule 4 keeps rather than a
  second copy of anything. `speech.SpeechSession` is the one that is still
  written — by a seam with **no provider configured**, which answers
  `speech.unavailable` until something needs arranging server-side again.
  See `docs/SPEECH_ENGINE.md`.

### Who a transaction was paid to, and how

Release 2 Phase G, schema **v16**, decision **D419**. Two additive columns
on `transactions` — `merchant` (free text) and `payment_method` (one of
`payments.IDS`, or the empty string) — plus `notes`, which the engine has
had since v1 and which nothing outside the CLI could reach until this
phase.

Three things about them are load-bearing:

- **The empty string means *nobody was asked*, and `payments.UNSTATED`
  names it.** That is what makes v16 additive in **meaning** as well as in
  schema, which is v13's own test: every row written before this phase was
  recorded without anybody being asked, and a blank method is not cash. The
  API sends `payment_method: null` for it, the way it sends
  `schedule_id: null` for a hand-entered row and for the same reason.
- **Neither joins the fingerprint.** `Transaction.fingerprint` hashes date,
  description, amount and account. A CSV import knows neither of these, so
  folding them in would hash an imported row differently from the same row
  re-imported after somebody filled in a merchant by hand — which is the
  general reason that docstring already gives for a fingerprint never
  changing shape.
- **`replace_transaction` carries them.** `db.update_transaction` writes
  both columns, so a record built without them there would take the
  merchant off any row somebody corrected a typo on. Silent, and held by a
  test.

The *provider* — M-Pesa, NMB — is a **merchant**, never a method (D421). A
method people can filter by has to be a closed list; the name of the thing
they paid through does not.

**A merchant is read from the speaker's capital letter**, which is risk
R113 measured and closed (`docs/VOICE.md` §17, `RELEASE_2_PHASE_G.md` §10).
Forty sentences in both languages, and the first run produced **five
merchants nobody had mentioned** — *end* from "at the end of the month",
*time*, *work*, *town*, *nyumbani*. All five were one defect and it is the
one a stop-list can never fix: a marker followed by a common noun. The
rule went 30 exact to **40 of 40, with none invented** — the last two
needing Kiswahili's associative construction (*duka **la** Kariakoo*),
which is R114 and which `_steppable` admits without loosening the guard
that keeps a scan out of the next clause.

Three things to know before touching it:

- **Where the capital is absent, this reads no merchant.** That is the
  deliberate half of the trade — an empty optional field rather than a
  shop called *end* — and `tests/test_voice_details.py` states it.
- **`kwa` is a marker because the capital is.** It was excluded while this
  was a word list, correctly: it marks a purpose, a method and a rate too.
  A capital separates those without a list, because *chakula* and *mwezi*
  are never capitalised mid-sentence.
- **`_Opening.cased` must lose the same slices as `words`.** The readers
  remove a payment method and a date, and a capital read off a list those
  removals skipped points at the wrong word. That was live for one commit:
  every sentence with both a merchant and a payment method read no
  merchant at all, and the **forty-sentence corpus missed it** because
  sentences people say do not cross two features on purpose.
  `MERCHANT_WITH_REMOVALS` is the table that does — a corpus measures a
  reader, a table measures a seam, and this needed both.

### What somebody owns and owes, and the books behind both

Release 2 Phase I, schema **v17**, seven engine tables and no ORM model —
`recurring_schedules`' precedent, for the same reason: a financial position
holds no bytes, needs no custody and computes figures, which is D67's test
pointing the other way. `docs/RELEASE_2_PHASE_I.md` is the design record.

Five things are load-bearing, and each of them is a sentence from the brief
rather than a preference:

- **A balance is derived, never stored.** There is no `current_balance`
  column and there must never be one: `db.ledger_balances` sums the journal
  lines. A stored balance is a second source of truth that Phase 2's
  automatic posting would have to keep in step with, and the first thing to
  go out of step is the one nobody watches.
- **An opening balance is not income.** It is a balanced entry against the
  equity account `opening_balances` with an effective date of its own, so it
  reaches no report — every statement in `reports.py` reads `transactions`,
  and nothing in this phase writes one. Fifteen years of savings is not
  fifteen years of earnings because of *where the row goes*, not because of
  a flag on it.
- **A figure is restated, never overwritten.** A valuation or an adjustment
  posts the **difference** against `revaluations` and leaves the earlier
  entry standing. The edit form has **no amount field at all** and
  `PositionRepository` has no `setBalance` — §7 asks for auditable
  corrections, and the way to make that true is to offer no unauditable
  alternative. `test/position/architecture_test.dart` fails the build if one
  appears.
- **One entry is single-currency**, with one equity account per currency, so
  a shilling opening balance and a dollar one can never meet in the same
  account. Totals are a list, which is Rule 2 as written; nothing converts
  anything, because the honest combined figure needs a rate this product does
  not have.
- **`balances` is a comparison, not an assertion**, and that cost two
  defects. The first version read `assets - liabilities == assets -
  liabilities`, which is true for every input there is — *a check that cannot
  fail is worse than no check*, because the screen says balanced over a
  ledger that is not. The fix then summed the equity side **unsigned**, and
  every ledger holding a debt came out of balance: an asset's opening credits
  equity and a debt's opening **debits** it. Both halves are now held on both
  sides of the wire.

Two smaller ones worth knowing before touching it. **An asset's category is
not a spending category** — they overlap by `other` and nothing else, and
`db.CATEGORY_HOLDERS_UNRELATED` says so to the gate that reads `db.py`'s own
`CREATE TABLE` statements. And **a supporting document is pointed at, never
copied**: `asset_documents` holds a pair of ids, the bytes stay in the
wallet, and `_document_of` checks the document is the same account's before
the link is written — there is no foreign key that could, because the two
runners never touch each other's tables.

**A system account's name is its key, and the edge words it.** `name` holds
`opening_balances` because the engine has no reader to word it for, so
`_line_name` in `backend/api/positions.py` turns it into *Opening balances* /
*Salio za kuanzia* and leaves an account named after somebody's own record
exactly as they typed it. Sending the column through was live for one commit:
the history screen read `opening_balances` **in both languages**, since a key
is in neither, and no refusal gate or language sweep looks at a field that is
neither a refusal nor a declared label.

### How a transaction reaches the books

Release 2 Phase J, schema **v18**. Phase I built a ledger only opening
balances and valuations could reach; this connects the transactions people
record to it. `docs/RELEASE_2_PHASE_J.md` is the design record.

**`transactions.account` is not an account.** It is a free-text statement
label defaulting to `'default'` — what a CSV import puts the file's name in
— and it has no relationship to `financial_accounts`. That is why v18 had
to add `financial_account_id`, and it is the first thing to know before
touching either field.

Five things are load-bearing:

- **The event is derived, never stored.** `positions.event_for` reads the
  **sign** of the amount and the **counterpart** (`account`, `liability`,
  `asset`, or nothing) and returns exactly one of §3's seven events. There
  is no `event` column, for `services.kind_of`'s stated reason: a second
  source of truth could say *loan repayment* on a row whose counterpart is
  an asset and nothing would notice.
- **Zero means nobody said.** `financial_account_id = 0` is the truth about
  every row written before v18 and every CSV import, and such a row is
  **not posted**. `services.posting_state` says so rather than leaving a
  reader to infer it from a missing entry. The API sends `null` for it, as
  it does for `schedule_id`.
- **Borrowed money is not income, a principal repayment is not an expense,
  and buying something is not spending it.** All three are §3's own
  emphases and all three are wrong in a way that looks right. A loan
  recorded as income inflates a month's earnings and a savings rate and
  leaves the debt invisible. The repayment is the one event that posts
  **three** lines, because only the interest is an expense.
- **Idempotency is a read.** *Has this been posted* is answered by looking
  for a standing entry under `transaction:{id}` — not by a flag, which
  could say *posted* over a ledger holding nothing. An **edit** reverses
  what stood and posts what the record now says, unconditionally rather
  than by diffing, so there is no field whose change somebody could forget
  to react to; a **delete** reverses and keeps both.
- **`with conn:` nests since this phase.** `dialect.Connection` counts
  depth — the outermost block commits, an inner one is a no-op — which is
  what lets `services.create_transaction` wrap `db.add_transaction`'s own
  block and have a refused posting take the row back out with it. §4 asks
  for exactly that. The single-block case is unchanged.

**`reports.py` counts what was earned or spent, which is narrower than
what was recorded**, and the hole this closed is worth knowing. Until
Phase J the only thing excluding a transfer was
`exclude_categories=("transfers",)` — and **`transfers` is not in the
category catalogue**: it is an id `categorize.py`'s seeded import rules
match descriptions under, so a CSV import produced it and
`services._valid_category` refuses it from a hand-entered row. Every
transfer somebody recorded in the app counted on **both sides** of their
month. `_EARNED_OR_SPENT` is the clause now, spelled at all ten statements
beside `_COUNTED` and counted by the same gate; it is positive rather than
a list of exclusions, because an empty counterpart is ordinary income or
an ordinary expense and nothing else belongs in a report. No existing
figure moved, because nothing wrote `counterpart_kind` before v18.

The cost of that is disclosed rather than fudged: **a report understates
expenses by the interest somebody paid**, because the interest is a *part
of a row* and these statements count rows. The ledger has it. Phase 3's
reporting reads the ledger.

### Reading a position as it was, and in one currency

**`as_of` cost one `WHERE` clause**, which is the dividend of Phase I's
decision that a balance is a history added up: no snapshot to invalidate,
no recomputation, and no second code path that could disagree.
`db.ledger_balances(as_of=…)` filters on **`entry_date`** and never on
`posted_at` — when an entry was typed is an audit fact, and when it took
effect is the financial one. A record opened after the reading's date is
**named** in `opened_after` and kept in the response at zero, because §6
asks for a limitation to be disclosed rather than a shorter list that
looks complete.

**A rate never reaches a journal line**, and that is what keeps Phase I's
*one currency per entry* true after §8 asked for exchange rates. The books
stay in the currency the money was in; `services._post` still refuses a
cross-currency entry, and an expense in dollars from a shilling account is
refused rather than converted. A conversion happens where somebody
**reads** a figure, and carries the rate and date it used so it can be
checked. See `exchange.py`.

A rate is **a pair of integers** in each currency's own minor unit — *1 USD
= 2,550 TZS* is `from_minor: 100, to_minor: 2550` — which is Rule 2 applied
to something that is not money: no scale to agree on, no special case for a
currency with no subunit, and exactly what a bureau's board says.
Appended, never updated, so a historical position converts at the rate in
force **then**. A missing rate is **disclosed** (`unconvertible`, and
`combined` withheld), never raised: one currency without a rate must not
make a whole position unreadable.

**Reconciliation writes nothing**, and the absence is the feature.
`GET /position/reconcile/` has no `POST` and no `fix` parameter, because
§7 asks for an imbalance to be investigated rather than silently adjusted
— the only legitimate reason this ledger disagrees with itself is a
defect, and a defect papered over with a balancing entry is one nobody will
ever find. Of its five checks, `unposted_transactions` and
`doubled_transactions` are the ones worth having: the other three are
invariants the posting code already enforces, and these two are about a
relationship between two tables that nothing enforces.

**The mock keeps a real chart of accounts, and the rebuild was the app
work.** Phase I's mock keyed a balance on a **reference** — one entry was
one record plus equity — which cannot express a transfer, because a
reference cannot name two records. It is now what the server is: ledger
accounts, explicit lines, balances summed per account and signed by
classification. `MockTransactionRepository` posts into it through
`PositionPostings`, a three-verb interface, so a reviewer with no backend
watches an account balance move when they record an expense. The
interface exists rather than a direct reference for risk R63's reason: one
feature's mock reaching into another's concrete class is how the wallet
came to hold `StorageUsage`.

**The form asks one question in the ordinary case.** *Which account?*
appears the moment an account exists; *what was on the other side?* only
once one is chosen; the interest field only on a repayment. Each of the
four events that is not earning or spending carries one sentence saying
what will be recorded, and ordinary income and expense carry none — a note
on every record teaches somebody to stop reading the ones that matter.
`docs/RELEASE_2_PHASE_J.md` §13 is what is still not done.

### Statements, and why they are not reports

Release 2 Phase K, schema **v19** — one additive table, `saved_statements`.
Eight endpoints, one engine module (`statements.py`), one rendering module
(`backend/lifepilot_api/documents.py`), and a Financial Statements section in
the app. `docs/RELEASE_2_PHASE_K.md` is the design record and
`docs/RELEASE_2_PHASE_K_DELIVERY.md` is §13's report — the measured
figures, the export verification, the PostgreSQL run and the
limitations.

**`reports.py` and `statements.py` answer different questions and both are
right.** The first counts **transaction rows** and is the dashboard's; the
second counts **journal lines** and is the accountant's. The interest inside a
loan repayment is visible to the second and invisible to the first, which is
the limitation Phase J disclosed and this phase answers — so adding a figure
to `reports.py` to "fix" it would be the competing engine §14 forbids. Nothing
in this phase computes a balance: `statements.py` arranges what
`db.ledger_balances` already sums.

Five things are load-bearing:

- **§3's three exclusions are structural, not filtered.** An income statement
  is built from the income and expense ledger accounts, and a transfer touches
  two assets, a loan an asset and a liability, a principal repayment a
  liability alone. None of them can reach a line on one, so there is no
  `WHERE` clause a later phase could forget. Only the **interest** part of a
  repayment posts to an expense account. Phase J's first attempt at the same
  rule in `reports.py` *was* a filter, and it let a loan read as a million
  shillings of income until a smoke test caught it.
- **A position is as at a date and never a period sum.** §4 says so in those
  words. `db.ledger_balances(as_of=…)` sums every line on or before a date;
  the `since=` edge exists for the income statement, which genuinely is a
  period sum, and the position endpoint never passes it. The app enforces the
  same distinction by **shape**: `statementAsOfProvider` is separate state
  from `statementRequestProvider`, and the position screen has a date picker
  and no period control at all.
- **A percentage is `None` where the baseline is zero**, which is §6's own
  requirement. All three available answers are worse than silence — 0% says
  nothing changed, 100% and infinity both say something a reader takes as
  measured — and the absolute difference beside it is always true. It is the
  only float this product produces, deliberately: Rule 2 is about amounts, and
  nothing stores or sums a ratio. A negative baseline divides by its
  **magnitude**, so a deficit that halves reads as an improvement.
- **Nothing about a saved statement is frozen.** §9 asks that later activity
  not *silently* change an issued report, and freezing one would be wrong
  bookkeeping: a reversal is dated at the **original** entry's date, so putting
  a March mistake right in July genuinely changes what a March statement says.
  So `GET /statements/saved/{id}/` returns the copy as issued, what the
  parameters say now, and `differs`. There is no `PATCH`, and a client does
  not send the figures — the server re-reads them, which is what makes a saved
  copy evidence rather than an assertion.
- **A disclosure is a note, never a refusal.** §10 asks for missing
  information to be *identified*, not for a statement to be withheld: a person
  with one unposted transaction still wants their statement, and what they
  must not get is one that looks complete. `is_reliable` is false for
  `out_of_balance` only — the other three mean *incomplete*, and that one
  means *wrong*.

**One `period` parameter serves §5's eight shapes**: `month`, `quarter`,
`half` and `year` take an `anchor` (any day inside the window, so the 17th
resolves to the whole month); `months` and `custom` take two dates. `months`
is not `custom` with tidier edges — both edges widen to whole months, which is
what lets a reader of a statement headed *Jan–Jun 2026* assume whole months —
and it is what carries the cross-year and multiple-consecutive-year examples.
`day` and `week` are **refused**: an income statement for a Tuesday is a thing
the arithmetic allows and nobody wants.

**The exports are the server's and the app says so.** `documents.py` makes
bytes, which is D67's test, and both writers are imported inside the function
that uses them — `pip install -e ".[reports]"`, and a missing one is
`statement.export.unavailable` rather than an `ImportError` mid-request.
*Exported figures match the backend report calculations* is structural: the
export endpoint calls the same `services` function the JSON one does, and that
module contains no arithmetic on a `*_minor` value at all. **The app does not
export** — handing a file to the phone needs a plugin it does not carry — and
the hub says so in a sentence rather than offering a button that cannot work.

**`?format=` is not DRF's.** `URL_FORMAT_OVERRIDE` is `"format"`, so DRF reads
it **before a view runs** and answers 404 for a value that is not one of its
renderers; every export answered *not found* until `api/negotiation.py` was
applied. `minutes_views.py` had found the same wall a phase earlier with a
private copy of the fix, and this phase promoted it — `quota.py`'s rule, that
a thing two features need moves to where both can see it.

**The app carries its own words for a section, and that is the mock's
fault.** The server translates a section name, so an API build could have
shown `section.label` and stopped; a build with no backend has no reader to
translate for, and a mock that wrote English would make the Kiswahili review
build a build nobody can read. So the mock sends the **key** with an empty
label — `mock_notification_repository`'s arrangement — and `StatementLabels`
supplies the sentence, with the server's label as the fallback for a section a
newer server knows. The price is a second catalogue, and
`tests/test_api_statements.py::TestTheAppHasWordsForEverySection` is what pays
for it.

**The mock sums dated postings** rather than holding finished statements,
which is `mock_position_repository`'s argument one phase on: three of the
properties these screens exist to show are properties of that sum, and a
figure with nothing before it has no percentage — in a build with no backend
that is the default state, not an edge case.

Two defects worth remembering came out of this phase's gates. **`ErrorState`
overflowed by three pixels** at 320px and 2.0x text — `EmptyState` had carried
*centred when it fits and scrollable when it does not* since Module C and its
sibling never had, so every error state in the app had it, in the one place a
layout defect is worst. And
`tests/test_dialect.py::test_an_inner_commit_survives_an_outer_failure_on_both`
**pinned the opposite of what Phase J had decided** — that phase's depth
counter reversed the semantic deliberately, and because the test takes the
`postgres_conn` fixture it never ran. That is the argument for §12's *test
against both engines* being something somebody runs rather than a line in a
report.

### Every currency, and the one event that spans two

Release 2 Phase L, schema **v20**. The global-currency directive.
`docs/RELEASE_2_PHASE_L.md` is the design record and §14's report.

**155 ISO 4217 currencies and 184 countries**, where there were five of
each. `currencies.py` and `countries.py` are the authority and the Flutter
app's tables are **generated** from them by `tools/generate_dart_*.py`,
held equal by `tests/test_countries.py` — in both directions, and
separately for the country-to-currency map, because a dial code drifting
is cosmetic where a wrong suggested currency pre-fills somebody's ledger
with the wrong unit on their first screen.

Five things are load-bearing:

- **TZS keeps 0 decimal places, against ISO and against §8 of the
  directive.** ISO assigns it two; `transactions.amount_cents` holds whole
  shillings, so `12500` means TSh 12,500 and the ISO reading would make
  the same stored integer mean TSh 125.00 — every transaction, budget,
  goal, opening balance and journal line in every Tanzanian ledger out by
  a hundred, with nothing able to say which reading a row was written
  under. The owner was **asked** and chose to keep 0. `TZS_DEPARTS`
  records it beside the table; do not "fix" it without reading that.
- **An unknown currency code comes back as itself**, never as the default.
  It came back as *shillings* until this phase, which was close to
  unreachable at five currencies and is a mislabelling bug with money
  behind it at 155 — a reader cannot tell *TSh 12,500* that is wrong from
  one that is right. `Currency.byCode` is the app's one lookup; thirteen
  hand-rolled loops with the same fallback were collapsed into it.
- **A catalogue is not a menu.** `supported` is sorted **by code**, which
  is what catches a duplicate row the generator emitted twice and is not
  an order anybody should scroll. `offered` is what a person sees. Pickers
  read the second; the gates read the first.
- **An exchange is two entries, and Phase I's rule stands.** An entry is
  single-currency and `_post` enforces it, so a currency exchange posts
  **two** balanced entries — one per currency — bridged by the new equity
  account `positions.FX_CLEARING` and sharing `journal_entries.exchange_of`
  (the first entry's own id). The obvious shortcut was to relax the
  single-currency check, which would have let every future caller post an
  entry that balances and means nothing. The exchanged principal is
  therefore neither income nor expense **structurally** — the clearing
  account is equity — and a **fee** is a third entry that is an ordinary
  expense in the source currency. A group is two entries, or three.
- **No live rate provider is implemented**, and that is §14's own
  instruction rather than a gap. `backend/lifepilot_api/rates.py` is the
  **seventh** provider seam, shaped like the six before it; the only
  provider shipped is `Manual`, which fetches nothing and refuses with
  `rate.fetch.unavailable` — *record one yourself and it will be used*. A
  guessed rate converts somebody's net worth into a number nobody can
  check.

**Caching a rate is the table, not a cache.** A fetched rate is written to
`exchange_rates` and every reader goes through *the newest rate for this
pair on or before this date*, so a second read on the same day costs no
network call and a March rate is still what a March statement converts at.

**`rate_source`, not `source`.** `exchange_rates.source` is the source
**currency** — the USD in USD→TZS — and has been since Phase J, so §5's
provenance column needed the clumsier name. Two columns a reader tells
apart by context would have cost more.

**`db.link_exchange` is the only update this product makes to a journal
entry.** One column, on a row written moments earlier inside the same
transaction, naming the group the caller just created — it exists because
the group id *is* the first entry's id and cannot be known until that row
is written. Nothing else rewrites an entry and nothing may: a correction
is a reversal, which is a new entry.

Two things this phase found the hard way, both worth keeping:

- **v20's first draft was not retry-safe.** A bare `ADD COLUMN` fails with
  *duplicate column* on a retry and leaves the database stuck, because the
  runner stamps a version only after the step commits. `_to_v9` had
  written that down and the new step ignored it; *the step survives being
  retried* caught it.
- **A hand-written Django migration does not match `makemigrations`.** The
  audit migration was written by hand first and `--check` rejected it.
  Generate it.

### A meeting transcribed as it happens, and the first provider that sends it away

Release 2 Phase M, two Django migrations — `meetings/0006_phase_m_recorder`
and `audit/0014_phase_m_recorder_events`. The Smart Meeting Recorder
directive. `docs/RELEASE_2_PHASE_M.md` is the design record and §10's
report; `docs/MEETINGS.md` §19 is the feature view.

**The module already existed**, which is the first thing to know. The
directive is written as though the recorder is new; `backend/meetings/` has
had five tables, a provider seam, a consent gate and an upload path since
Phase 2 Stage 9. This phase **extended** it — no table, endpoint or module
was duplicated — and what was genuinely absent was live transcription, a
cloud provider, provisional/final states, the original transcript kept
beside its edits, speaker **names**, and four columns on the recording.

Five things are load-bearing:

- **The cloud provider this phase added has been removed.** It was the
  first in any seam here that sent a file offsite; recognition moved
  on-device afterwards, and a server-side engine that ships audio away
  had nothing left to do. `set(transcribe.PROVIDERS) == {"local"}` once
  more — and the gate is stronger than it was before Phase M: it now
  pins that **no** provider in the map sends audio anywhere, so adding
  one is a deliberate act. R5 and R13 are closed by removal rather than
  by argument.
- **Live transcription does not come through this server.** The backend is
  WSGI, a relay would need ASGI plus a channel layer plus a second
  process, so the app streams **directly** to the provider under a key
  this server mints — temporary, single-use, and capped at the ninety
  minutes D72 already allows. **`LiveSession` has no column for that key
  and must never have one**: a row holding one would turn a database read
  into provider credentials. The honest costs are that this server never
  holds the live audio, and that the finalised transcript arrives from a
  client.
- **A status is derived, never stored.** §4 asks for seven, and
  `meetings/status.py` derives all of them from the three state columns
  that already hold facts — `positions.event_for`'s argument, because a
  second source of truth could say `completed` over a recording whose
  audio never arrived. Only two things are columns, because only two are
  underivable: `archived_at` (the owner's filing decision) and
  `capture_state` (a draft and a meeting being recorded look identical to
  a server — both have consent, no bytes and no ticket). `captured` is the
  default, which is what makes the migration additive in **meaning**.
- **A sentence now has a history.** An edit used to overwrite the words and
  set `is_edited`, so the product could say *somebody changed this* and not
  what it used to say. `SegmentRevision` keeps both, revision zero being
  the machine's, written **lazily** on the first edit — a ninety-minute
  meeting is a thousand segments and almost none are ever touched. Not a
  `JSONField` of versions, and the deciding reason is that
  `rotate_field_keys` walks `*_cipher`/`*key_id` **columns** and would have
  skipped every previous version of every sentence.

**Naming a voice is not identifying one.** `SpeakerAlias` is the owner
writing *Asha* over the provider's `1` — a fact they already had.
`limits.MAX_SPEAKER_LABEL` has refused voice matching since Stage 9 and
that is unchanged: nothing is inferred, and an alias is scoped to **one
recording**, because the provider numbers voices per session and carrying a
name across would be exactly the matching this product refuses to do.

**The provider module and `meetings/live.py` are gone**, along with
`POST /recordings/{id}/live/`, `GET`/`PATCH /live/{id}/` and
`POST /live/{id}/finalise/`. What replaced them is one endpoint —
`POST /recordings/{id}/transcript/` — which takes settled sentences the
device recognised. `LiveSession` rows written before the change are
untouched, because Rule 4 forbids dropping a table.

One defect from this phase is worth keeping even though its code is gone,
because the shape recurs: **a keyless server answered 500 to a finalise**,
because the view caught `FieldCryptUnavailable` where `transcribe._store`
raises `JobFailed` carrying a refusal code; the fix then read
`str(exception)`, which is the rendered English sentence, where `.code`
was wanted. `RecordingTranscript` catches `JobFailed` and reads `.code`
for exactly that reason.

### The recorder in the app, and the seam that streams a meeting

Release 2 Phase N, the Flutter half of Phase M. No endpoint and no column:
`docs/RELEASE_2_PHASE_N.md` is the record, and `docs/RELEASE_2_PHASE_M.md`
is the server it talks to.

Five things are load-bearing:

- **`TranscriptionStream` is the seventh device seam**, and the one with
  the sharpest edge — left unfaked it opens a socket to a **paid** service
  and streams a microphone into it. `dart:io`'s `WebSocket`, no new
  dependency, because it can set the `Authorization` header the provider
  wants. It is **not the microphone**: `AudioRecorder` is, and
  `startStreaming` has exactly one caller for the reason `start` has one.
- **The order in `LiveTranscriptionController` is the whole class.**
  Consent, register, *ask for a key*, open the socket, **then** the
  microphone. The key is asked for before the microphone opens so that a
  server with live transcription switched off says so rather than
  recording somebody pointlessly; the socket opens before the microphone
  because a microphone with nowhere to send audio is a recording nobody
  asked for. On stop the **transcript** is stored before the audio, because
  the words exist only on the device until the finalise lands.
- **The status is the server's and the mock's copy is paid for.**
  `MeetingStatus` is read off the payload and never computed in an API
  build. The mock computes it so a build with no backend does not draw
  every seeded meeting as `completed`, and
  `tests/test_app_meeting_status.py` reads **both sides** — the clauses,
  their order, and the two facts that are columns rather than derivations.
- **Keeping a live meeting's audio has a ceiling the product does not.**
  The capture is tee'd — the socket gets each PCM chunk, a copy is kept
  and uploaded as WAV — and PCM16 at 16 kHz mono is 32,000 bytes a second,
  so the store's 150 MB cap is about **78 minutes** against D72's ninety.
  Past it the transcript still completes and the audio is dropped, with
  the screen saying so.
- **Grouping tokens into lines happens twice, deliberately.** In the app
  so something can be drawn while somebody is talking, and on the server,
  which is the authority because it assigns the indexes everything else
  addresses a segment by. What is **stored** is always the server's
  reading of the raw tokens.

**`UploadState.TICKETED` is set by one place and means one thing**, since
Release 2 Phase O. It used to be the column's **default**, so it meant
both *a ticket was issued and the bytes have not arrived* and *nothing
has ever been asked for* — a conflation that is invisible for a recording
which is going to be uploaded, because the two are a moment apart.

A live meeting made it visible: it can finish with a complete transcript
and **no audio at all**, since keeping the stream is optional and bounded
at about 78 minutes. `status.of` read such a row as `uploading`
**permanently** — a finished, transcribed meeting telling its owner it
was still uploading something. `UploadState.NONE` is the default now
(`meetings/0007`, with a data step for the rows already written), and
what is given up is the fraction of a second between a device recording
stopping and its ticket being asked for, which reads `completed`. A
transient wrong answer that corrects itself beats a permanent one.

**A live meeting's length is written back when it ends.** Its row is
registered before the first word, so it is created with `duration_ms: 0`
and `describe` is the only moment the real figure can be written —
validated against D72's ceiling there, because that path has no ticket
behind it and `storage.check_duration` would otherwise never run on a
live meeting.

**Both of those were found by running the app on an emulator**, along
with a provider that disposed the socket it had just handed out and a
fake that printed every line four times. None of the four was caught by a
test, and one of them *could not* be: `live_controller_test.dart`
overrides `transcriptionStreamProvider`, so the provider's own body —
where that fault was — never runs. A test that replaces the suspect code
cannot find a fault in it. `docs/RELEASE_2_PHASE_N.md` §10.

**`CapturePhase` is not `CaptureState`.** The second already existed in
`presentation/providers/recorder.dart` and is that screen's state machine —
idle, asking for consent, paused, saving. The first is three values in a
column. Two types with one name in one feature is how somebody reads the
wrong docstring, and the analyzer caught it before a human did.

Two gate lessons worth keeping. **A fake that plays a provider is exempt
from *no arithmetic above the repository*** — it is the *source* of those
timestamps rather than a screen re-deriving one the server sent, which is
the same exemption the mock repository has. And **a `noteFailure` label is
skipped by context, not excused by name**: `diagnostics.dart` requires it
to be a literal written at the call site, so it is a log label by
construction and never a sentence anybody reads.

### What a meeting means, and the review that says a person checked it

Release 2 Phase Q, two Django migrations — `meetings/0008_phase_q_meeting_
intelligence` and `meetings/0009_phase_q_meeting_notes`. The AI-powered
meeting intelligence directive. `docs/RELEASE_2_PHASE_Q.md` is the design
record and `docs/RELEASE_2_PHASE_Q_DELIVERY.md` is §14's report.

**Three things the directive assumed, and none of them existed**, which is
the first thing to know before reading it: there is **no Tasks module**
(§6 says to use one), **no subscription system** (§12 says to reuse one),
and **no model provider in any seam** (§2 and §8 need one). The owner was
asked and chose, in order: scope §6 to the action items that already
exist, reuse the daily allowances already in place, and ship the seams
with no cloud provider. R5, R13 and R49 stay open.

Six things are load-bearing:

- **Topics and points are kinds of item, not fields on the minutes**
  (D461). §11 asks that AI-generated content link to transcript evidence,
  and an item is the only shape here that carries a citation —
  `source_segment` is not nullable, so a topic without evidence does not
  reach the table. A list of topic strings could be checked against
  nothing. `READING_ORDER` puts them above the Phase 2 three and leaves
  those three in their own order.
- **A cue for a heading loses to a cue for a decision** (D462). *"Let's
  discuss the budget — we agreed to cut it"* is a **decision**: a heading
  that swallowed it would lose the thing people act on. So a loose cue in
  either new list can only add a weak item, never relabel a right one —
  the inverse of the danger `"is to"` taught `ACTION_CUES`. **`"kuhusu"`
  is deliberately not a cue**: it means *about* and fires on ordinary
  sentences.
- **A provider may not set a priority or a review** (D463). §5's *request
  user input instead of inventing one*, applied to the two columns a draft
  could otherwise fill: `minutes.resolve` discards both, so a model cannot
  decide what matters to somebody else and cannot mark its own homework.
  Tested in the rules **and** end to end, deliberately, because this is
  the rule §11 rests on.
- **`review` is a second column, not a widened `state`** (D464). An action
  nobody has verified and an action nobody has started are both `open`.
  `rejected` and `dropped` look alike and are not — one says the model was
  wrong, the other says the room changed its mind — and both keep the row,
  because an item a model invented and a person struck out is evidence
  about the model.
- **A redraft keeps what a person has touched** (D465). §2 asks for
  regeneration and §11 asks that edits be preserved; `survives_a_redraft`
  keeps every item somebody edited, confirmed or rejected and replaces the
  rest. **The endpoint carries its own idempotency key**, which was
  measured rather than reasoned: `enqueue`'s default key is the *work*, so
  the first version answered 202 and changed nothing.
- **§10's search cannot be a `WHERE` clause** (D466), because everything
  it searches except the title is encrypted — the exact inverse of D128
  keeping a note's body readable *so that search can work*. Hence its own
  endpoint, and `considered`/`complete` in the response: a search that
  quietly read half an account and said *not found* would be wrong in the
  one way a search must never be wrong.

**A rejected item is never searched, never an assistant answer, and never
in a note made from the minutes.** Somebody read it and said it was wrong,
and returning it would be the product arguing with them.

**One assistant, three modules** (D468). §8 forbids a second assistant, so
`POST /assistant/chat/` answers meeting questions too and asks the meeting
reading first, because it is narrower. `meetings/questions.py` reads which
question was asked (no Django, so the two-language phrase lists are a
table), `lifepilot_api/meeting_answers.py` gathers the evidence across
four tables, `api/meeting_replies.py` words it. **Every line of an answer
names the meeting and the moment it came from** — `Cited` carries both,
nothing composes a line without one, and the sentence above the card
carries only counts. `intent_of` returns **None** rather than falling
back, unlike every other reader here: answering an unasked question with a
meeting's contents would be a wrong answer made of real data.

**The link between a note and a meeting lives in `meetings`** (D467),
because that app already imports `notes` and a cycle between two feature
apps is what `lifepilot_api/` exists to prevent. Duplicate prevention is a
**unique constraint** on `(recording, keep, source_segment)` rather than
an idempotency key: that triple *is* what *the same thing saved twice*
means.

**§9's PDF and DOCX are not done**, and D78 still stands for a narrowed
reason: the renderer this product has is statement-shaped — rows, amounts,
a currency — and minutes are headings and cited sentences. Not *nobody
wants a PDF*, but *this is not the renderer this document needs*.

### Which face of a document a scan is, and showing both

Release 2 Phase R, one Django migration (`wallet/0006_phase_r_scan_side`) and
no endpoint. `docs/RELEASE_2_PHASE_R.md` is the design record and
`docs/WALLET.md` §18 the feature view. The upload itself was already built in
Phase 2 Stage 2 and this phase did not touch it: what was missing was *which
face*, and a screen that shows one.

Five things are load-bearing:

- **Blank means nobody said.** `sides.UNSTATED` is the empty string — not
  *front by default* and not *missing* — which is the truth about every scan
  uploaded before the column existed and what makes the migration additive in
  **meaning** as well as in schema. `payments.UNSTATED` is the precedent, and
  the consequence is the same: a blank method is not cash and a blank side is
  not the front. Nothing is inferred from the image, so the **edge refuses** a
  side it does not recognise (`wallet.scan.side.unknown`) while
  `sides.normalised` stays forgiving about a value already stored.
- **`TWO_SIDED` is advice, and its first draft named five kinds that did not
  exist.** Nothing would have failed — a kind that cannot match makes
  `asks_for_sides` false everywhere, so the question is never asked and no
  test says why. *A list of guesses nobody checks is a list that silently
  does nothing*; `tests/test_wallet_sides.py` reads it against `kinds.ALL`,
  and `tests/test_api_documents.py` holds the app's copy equal to it. Nothing
  refuses a `back` on a certificate: a guess hardened into a refusal is a
  guess somebody has to work around.
- **An unlabelled scan counts for nothing.** `missing_sides` is computed in
  `_counts`, in the same pass as the OCR state, and three photographs nobody
  labelled are still not a front and a back. It is empty both for a
  certificate and for a card with both faces — the same answer to a screen,
  *there is nothing left to ask for* — and a screen that must tell those apart
  reads `asks_for_sides`.
- **The viewer takes bytes, never a URL.** `scanBytes` gives the screen one
  code path (a mock composes a placeholder, an API build fetches the signed
  link, both answer `Uint8List`, so `Image.memory` is the only widget), and it
  keeps a capability out of Flutter's image cache. `scanBytesProvider` is
  `autoDispose` where `ocrTextProvider` beside it is not, because a NIDA
  photograph is not something to leave in memory after its screen closed —
  D123 on the reading side. `ApiClient.fetchBytes` is `putBytes`' reading half
  and carries **no credential**, for that method's own reason: with the `s3`
  provider the address is a bucket, not this server.
- **The side is asked before the camera opens and persisted with the queued
  record.** Asking afterwards makes the answer a form to fill in. Persisting
  it matters *because* the bytes deliberately are not (D123): a queue that
  came back from a killed process having forgotten it was going to be the back
  asks for the wrong photograph.

**A widget test's fake clock never completes an engine future**, and this is
the general lesson the phase paid for. The placeholder began as a `Canvas` and
`toImage().toByteData(png)`; `testWidgets` runs its body inside `FakeAsync`,
and `Picture.toImage`, `Image.toByteData` and `decodeImageFromPixels` are
completed by the rasterizer rather than by a timer in that zone. Measured —
twenty frames over a second of fake time, future still pending, where the same
call in a plain `test()` returns in milliseconds.

The cost was not one test. `test/wallet/layout_test.dart` and
`test/core/screen_accessibility_test.dart` open **every** destination and wait
for it to settle, so a screen whose content never arrives hangs the gates that
review every screen — nine sweeps failed with `pumpAndSettle timed out`, which
points at the test rather than at the cause. What settles a screen is the
**bytes arriving**, not the picture appearing — a PNG composed in pure Dart
(`scan_placeholder.dart`: IHDR, stored deflate blocks, Adler-32, CRC-32)
completes under that clock, so the screen leaves its loading state. So if a
mock has to produce an image, compose it; do not rasterise it.

`Image.memory` does **not** resolve under that clock either — measured:
unresolved, `pixels: null`, zero size after a simulated second, resolving only
inside `tester.runAsync`. That claim was written down four times as *decoding
is fine* before anybody measured it, and it matters twice: a widget test lays
a screen out around an image that has no size, and **an image with no size
claims no gestures**, which is why no gesture test could reproduce the defect
below.

**A `PageView` whose controller changes identity stops scrolling**, and
nothing says so. The viewer built its `PageController` on the first frame
that had the file list, so it could take `initialPage` — which left the
`PageView` using its own internal controller first and being handed a
different one after, keeping a scroll position the new controller does not
own. Two scans, *1 of 2*, no gesture moving it, no error, every test passing.
Make the controller in `initState` and apply the starting page with
`jumpToPage`.

**The first diagnosis was wrong and that is the lesson.** An
`InteractiveViewer` wraps each page, a pan is a horizontal drag and so is
paging, so it looked like the inner widget winning the arena. Panning was
gated on zoom, the app rebuilt — and the screen still would not swipe. *A
plausible cause that is not re-measured after the fix is a guess that gets
written down.* (The gating stayed, because it is right on its own terms.)

**No gesture test can hold it.** `fling` at a `PageView` dispatches at its own
render object; flinging at the image hits one that is unresolved under the
fake clock; resolving it with `runAsync` still loses the arena to a fast
horizontal drag. All three passed with the defect restored on purpose, so the
test that ships asserts the flag instead. Phase N's lesson in a new shape: a
test that cannot dispatch the suspect gesture cannot find a fault in it.

### Every image this product accepts, and the PDFs it can now draw

Release 2 Phase S. No migration and no endpoint: one content type added to
the storage seam, and a ninth device seam in the app.

**WebP is accepted, and the defect that forced it is the one worth
remembering.** The app's file browser offered `.webp` — it was in
`DeviceDocumentPicker`'s `allowedExtensions`, under a comment saying the list
exists *"so the browser itself greys out the files the server would refuse"* —
while `PickedDocument.sniff` had an explicit comment declining to recognise
one and `storage.MAX_BYTES` had no entry for it. So choosing a WebP got as far
as the sniff, came back empty, and was refused as **`PickBlocker.unreadable`**:
*could not be read*, about an image the browser had just presented as
acceptable. A list of what a person may choose and a list of what the upload
will carry are the same list, and nothing held them equal.

`tests/test_wallet_formats.py` is that gate now, and it reads **four** copies:
`storage.MAX_BYTES`, `PickedDocument.accepted`, the offered extensions, and
`inspect_file.IMAGES`. The mock's `maxFileBytes` was already held to the first
by `tests/test_api_documents.py`, which is why the *demo* build's ceilings
never drifted and the half deciding whether a file can be chosen at all did.

Two things about the type itself are load-bearing:

- **`RIFF` is a container, not a format.** A WebP picture and a WAV recording
  open with the same four bytes, so `SIGNATURES` cannot be matched on the
  header — `RIFF_FORMS` reads the form type at offset 8, which is the same
  shape `HEIC_BRANDS` and `AUDIO_BRANDS` already had for ISO-BMFF. AVI is also
  RIFF and is still refused, by both halves.
- **The sniff stays the convenience and never the authority.** `check_contents`
  refuses a WebP declared as a PNG exactly as before; what the app's copy buys
  is a refusal at the moment of choosing rather than at the end of an upload.

**A PDF is drawn in the app**, which it was not for two phases: the viewer
showed *the scan opens outside LifePilot* and a link to a browser, because
there was no renderer. `PdfRenderer` is the **ninth device seam**
(`DevicePdfRenderer` over `pdfx`, which renders through
`android.graphics.pdf.PdfRenderer` and PDFKit — the platform's own stack, so
nothing is fetched at build time). Five things:

- **The seam hands back bytes**, like `scanBytes` and for the same reason: one
  code path, so `Image.memory` stays the only widget and the PDF branch is laid
  out by the code the photograph branch is. `pdfx`'s own viewer widget is not
  used — a screen here is built from the design system.
- **The fake exists for the test clock, not only for the channel.** This is the
  sharpest of the seams: *a rasterizer's future never completes under
  `FakeAsync`*, so a screen waiting on one never leaves its loading state and
  hangs every sweep that opens every screen with `pumpAndSettle timed out` —
  Phase R measured that, and `ScanPlaceholder` carries the account. So
  `FakePdfRenderer` composes its pages in **pure Dart**.
- **A mock build keeps the real renderer**, the way it keeps the real camera,
  so `MockWalletRepository.scanBytes` hands over a **genuine** PDF
  (`PdfPlaceholder`, written byte by byte — objects, a content stream, and a
  cross-reference table of real byte offsets). Bytes that merely claimed to be
  a PDF would put every demo PDF into an error state, and a reviewer cannot
  tell that from a broken feature.
- **Nothing is rendered on open.** A page is rasterised by the widget showing
  it, which is most of the handling a large PDF gets; the rest is
  `DevicePdfRenderer.maxWidth`, because what has to be bounded is the bitmap
  asked for rather than the file. Renders are also **serialised** — `PdfPage`'s
  own documentation says Android will not render two at once.
- **The pager is vertical.** The scans are paged horizontally by the screen
  above, and two pagers on one axis are two claims on the same drag.

**The apology is the fallback rather than the answer.** `walletPreviewUnavailable`
and its *Open* button are still reached, for a platform with no PDF stack and
for bytes that will not parse — the two failures where a retry reads the same
answer, which is backend Stage 18's rule on this side of the wire. A render
that *failed* gets a retry, because the next attempt may ask for fewer pixels.

**The one place `ref.onDispose` has to come first.** `pdfDocumentProvider`
registers its close callback **before** either await. The obvious order —
open, then register — has two faults in the window somebody navigates away in
while a page is loading: `onDispose` on an already-disposed ref **throws**, so
the provider fails with a `StateError` about Riverpod rather than anything
about a document, and the open still lands, leaving a platform handle nothing
holds.

### A theme is switched from the header, not configured in settings

`DashboardHeader` carries a one-tap light/dark switch beside the notification
bell. Profile & settings still offers all three modes by name and is still
where one is *chosen*; this is for the reason somebody actually reaches for
it, which is the room they are sitting in having changed.

**`ThemeModeController.toggle` takes the brightness as an argument**, and that
is the whole of the method. `ThemeMode.system` is the default, so the common
case is a phone that is **already dark** in a mode that is neither — and a
toggle reasoning from its own `state` answers `dark` there, changes nothing
visible, and reads as a button that does not work. Only the widget being
painted knows which theme won, so it is the thing that says. The icon and the
tooltip are read off the same brightness, so all three cannot disagree.

**The icon names the destination, not the present**: a sun shown in the light
theme is a button most people read as *turn the lights up*, where a moon there
is an offer. Hence two tokens, `AppIcons.themeToDark` and `themeToLight`.
Tapping leaves `system` behind for good, which is the honest cost of a one-tap
switch and is why *Match system* stays in settings.

### Which part of LifePilot a spoken sentence is about

Phase 3 of the shared speech engine, §2's Stage B. Three engine modules, no
table, no migration: a sentence is read and then **thrown away** — what gets
stored is the record the user confirms, through the API they would have used
by hand.

`src/lifepilot/intent.py` says which module a sentence belongs to.
`when.py` reads a **future** date and time. `spoken_notes.py` turns a
sentence into a note or a reminder. All three are pure — no Django, no
clock, no database — so each is tested as a table of cases, and the first
two are tested against a **corpus**: forty sentences in both languages, which
is what found five defects in the merchant reader in Release 2 Phase G.

Six things are load-bearing:

- **Precedence is the whole of `intent.py`**, and the order is
  `question > reminder > note > goal > budget > transaction`. Four steps of
  it exist because of a sentence that is wrong without them, and the one
  that matters most is *"remind me to pay the rent on Monday"*: read as a
  transaction it **files money nobody has spent yet**. This is Phase Q's
  D462 in a new place — when two cues fire, the one whose mistake is worse
  loses.
- **A question is recognised by how a sentence opens**, because speech has
  no punctuation. The marker must be in the first four words, or it is
  somebody using the words in passing. Kiswahili's own interrogatives are
  the exception: *kiasi gani* is interrogative anywhere, and is matched as a
  **pair**, because `kiasi` alone means *amount*.
- **The spending words are not copied.** `intent.py` reads the transaction
  cue out of `voice._SPENT | voice._RECEIVED` at import, because a second
  list of spending words is a second answer to *is this an expense*. A test
  compares the sets rather than searching the source — the first version
  searched the text and failed on the module's own docstring, and **a gate a
  comment can trip is a gate that gets weakened to shut it up**.
- **`when.py` is forward-looking and `voice._date_in` is backward-looking**,
  which is why there are two. That one reads the date of money already
  spent and says so in its own code; every weekday name is in its vague
  list, because *"on Monday"* about a payment means the Monday that has
  gone. One function doing both would be a flag that reverses its every
  rule.
- **Kiswahili counts hours from dawn.** *Saa nne asubuhi* is **ten** in the
  morning, not four, and the introducing word says which reckoning is in
  use — `saa` or `at`. This was wrong in the module's first version *and in
  the test that passed over it*, which asserted 04:00 for the same reason
  the reader produced it. Two mistakes an hour apart by somebody who knew
  better; a reminder six hours early is reported as *"it just does not
  work"*.
- **A reminder is a note with a time on it**, which is the owner's decision
  for this phase: there is no Tasks module, §1 forbids duplicating one that
  does not exist, and `Note.remind_at` carries four of the five fields asked
  for. The fifth, **priority, is absent rather than invented**.

**`POST /voice/interpret/` dispatches rather than reading.** It asks the
intent and then calls whichever of the three existing extraction readers
belongs, answering with **their** payload plus `intent` — so a client that
handles `/voice/transactions/extract/` handles this too, and the review
screens are reused rather than rewritten. A question comes back
**unanswered**: the assistant answers those, through its own endpoint and
its own allowance, and a test holds that `interpret` never calls it.

**The app sends the account's currency now, and did not before.** The server
has taken a `currency` since Release 2 Phase L; the app sent none, so every
spoken amount was read as shillings whatever the profile said. A currency
named in the sentence still wins over it.

### Repeating income and expenses are engine tables, not ORM ones

Release 2. A recurring schedule **is a financial record that produces
transactions** — it holds no bytes, needs no custody, and computes figures
— so unlike `wallet`, `notes` and `meetings`, which are Django apps
because D67's test is byte custody, it lives in the engine behind the
engine's own migration runner. `recurring_schedules` is schema **v12** and
there is no ORM model for it. Three things fall out for nothing: the CLI
gets schedules without a line of extra work, `tests/test_isolation.py`
covers the new functions by walking the engine with `inspect`, and Rule 3
is not strained.

`src/lifepilot/recurrence.py` holds the arithmetic and imports no
database, no framework and no clock, so every rule in it is tested as a
**table of cases** the way `wallet/expiry.py` is. Two of those rules are
load-bearing:

- **An occurrence is derived from the anchor, never from the one before
  it.** Step from the previous date and a monthly schedule on the 31st
  goes 31 Jan, 28 Feb, 28 Mar — and the error is permanent: it has
  silently become a 28th-of-the-month schedule.
- **A date that does not exist is clamped into its month, never spilled
  out of it.** The 31st of February is the 28th, not the 3rd of March. This
  is the dangerous one because nothing raises: the transaction is simply
  filed against the next month's budget, and a month is the unit every
  budget in this product is keyed by. It also makes `day_of_month = 31`
  exactly "the last day of the month", with no second flag for it.

**`transactions.status` decides what counts** (schema v13, the owner's
decision **Q6**, answer C). The directive asks for two things that pull
against each other: a generated entry is *"not proof that money has
actually been received or paid"* and generated entries *"should contribute
to the relevant income summaries and reports"*. So the engine answers the
two questions separately — **`reports.py` counts `confirmed` only** through
`_COUNTED`, spelled at all ten of its statements, and **`db.py`'s readers
count everything**, because a scheduled row the owner cannot see is one
they can never confirm or correct. Transfers set the precedent: a
transaction that exists and does not count is not a new idea here, only a
new reason. The column defaults to `confirmed`, which is what makes v13
additive in **meaning** as well as in schema.

**Duplicate prevention needed no new mechanism**, and the reason is worth
knowing before touching either half. `services.create_transaction` already
took an `idempotency_key` and `db.update_transaction` already refused to
recompute the fingerprint — *"it identifies where a row came from … and
that does not change because someone corrected a typo"* — so
`recurrence.occurrence_key` gives both halves of a requirement that fights
itself under a content hash: an occurrence cannot be generated twice **and**
the user may still edit what was generated.

**The cursor and the key are not the same safeguard**, and a test that
cannot tell them apart will pass when one of them is deleted.
`last_generated_date` stops the *ordinary* second run — nothing is even
offered — and the occurrence key stops the one that matters: a process
killed between the last write and the carry, which leaves rows in the
ledger and a schedule that still believes it owes them. Phase C found this
by removing the key and watching every idempotency test pass;
`tests/test_api_recurring.py::crashed_before_carrying` builds that state
with raw SQL, because `carry_recurring_schedule` is monotonic by design and
a cursor cannot be rewound through it.

**Four modules read across every app**, and they all live in `backend/lifepilot_api/`
for the same reason: each reads several features, none is HTTP, and Rule 3 keeps the engine
unable to see Django at all. `sweeps.py` (Stage 8) writes notices for expiring documents
and due reminders; `retention.py` (Stage 12) is the whole retention policy on one screen;
`export.py` (Stage 13) builds the copy of everything an account holds; `quota.py` (Stage
14) sums what an account is storing, across the wallet and the recorder.

`quota.py` is the one that arrived by being wrong. It was `wallet/quota.py` for twelve
stages — right while the wallet was the only thing storing bytes — and Module C changed
that without changing it, so an account could hold 150 GB of meetings against a 100 MB
allowance while `GET /account/` reported *2 MB of 100 MB* (risk R51, closed in Stage 14).
Summing two apps meant `wallet` importing `meetings`, which is exactly what this package
exists to prevent. **A read that needs two features is the signal to move it here**, and
that is the lesson rather than the quota.

The app had the same mistake one layer up until Stage 27 (risk R63): `StorageUsage` and
`usage()` lived on `WalletRepository`, so the recorder would have had to reach into another
feature to ask about its own uploads — and the *mock* figure counted documents only, which
made Stage 14's behaviour unreviewable in a build with no backend. Both now live in
`features/account/`, the mock asks each feature for its own bytes the way `quota.py` does,
and the recorder screen warns before capture when the account is nearly full (R64).

A new cross-module read goes here and keeps that property. The first of the four is the
one worth reading first:

**Where the two feature apps meet the engine's tables** is one module, and it was
added in Phase 2 Stage 8 for one reason: a document's expiry date and a note's
reminder both deserve a notice, the notification pipeline is in the engine, and
Rule 3 keeps the engine unable to read Django. `backend/lifepilot_api/sweeps.py`
stands between them — not in `wallet` because it reads `notes`, not in `notes` for
the same reason, not in `api` because it is not HTTP. It **decides nothing**: the
state is `wallet.expiry`'s answer, the sentence and the key are
`lifepilot.notifications`', and whether the user wants to hear it is
`lifepilot.services.record_notices`'. A new cross-module read goes here and keeps
that property.

**Every rule is enforced once and worded once.** `storage.quota.exceeded` is the example
worth knowing, because its name changed in Stage 14: it was `wallet.quota.exceeded`, and a
meetings endpoint refusing an upload with the wallet's code would have been one rule
wearing another feature's name. A code's namespace says whose rule it is, so when a rule
stops belonging to one feature, the code moves with it.

**Ownership in the ORM is not free the way it is in the engine.** Rule 5 is enforced by the
interpreter in `src/lifepilot/`; `Document.objects.filter(id=pk)` with the owner forgotten
compiles and returns somebody else's record. So every owner-holding ORM model uses
`lifepilot_api.ownership.OwnedManager`, which has **no unscoped accessor**: reads go through
`objects.owned_by(user)`, writes through `objects.create_for(user, …)`, and work that
genuinely crosses accounts says so by name through `across_accounts`. A model's `Meta` must
name that manager in **both** `base_manager_name` and `default_manager_name`.
`tests/test_isolation.py` walks the models and fails if a new one does not.

So `DATABASES` is configured (derived from `LIFEPILOT_DB` by
`backend/lifepilot_api/database.py`, which is why a PostgreSQL URL and a SQLite path both
work), `django.contrib.auth` is installed for `AUTH_USER_MODEL`, and there are **two
migration runners over one database** across disjoint tables. Still absent: no admin, no
sessions, no permission framework; `IsAccountOwner` is still the only permission class.

API tests therefore now need Django's tables — which `tests/conftest.py` provides without
`pytest-django`; see *Other things worth knowing*.

Auth: a Google ID token is verified as before (signature, expiry, issuer, audience) and
resolves to an `accounts.User` row, created on first sign-in. `LIFEPILOT_OWNER_EMAIL` still
refuses every other account — see *Single-user by configuration* below.
`docs/API_REFERENCE.md` is the contract and does not yet describe accounts (step 8).

### Single-user by configuration, multi-user underneath

This distinction is load-bearing and easy to get wrong when adding a feature.

**Underneath, the product is multi-user and finished.** Ownership is a **required keyword
argument** on every engine function that touches a stored record (Rule 5), every query filters
on `user_id`, and the schema has no single-user constraint left — step 5a replaced the two
tables whose uniqueness ignored the owner (`categorization_rules`, `notification_settings`)
and folded the owner into the transaction fingerprint. `tests/test_isolation.py` holds all of
it, driving two accounts and walking the engine with `inspect` so a function added later is
covered without anybody remembering to add it.

**In practice there is one account**, because `api.authentication.permitted_to_sign_in`
admits only the configured owner. That is decision D50, taken deliberately on 2026-12-07 after
the technical blockers were cleared: registration policy is a product question. Removing that
one function opens registration; an allow-list of several addresses goes in the same place.

**Leaving is built, and it reaches both databases** (Stage 13). `DELETE /account/` opens a
fourteen-day window and destroys nothing; `sweep_retention` carries it out when the window
closes, through `retention.purge_account`. The step that is easy to forget is step four:
`db.forget_owner` deletes the **engine's** rows, because there is no foreign key from a
transaction to `accounts_user` — two runners over one database — so Django's cascade stops
at the ORM and would leave the whole ledger behind, owned by an id that resolves to
nobody. `tests/test_ownership.py` walks the schema and fails if a table carrying `user_id`
is missing from the purge.

What this means for new work:

- **Never add a query without an owner.** It will not compile — the argument is required — and
  the isolation suite will fail if the `WHERE` clause omits it.
- **Do not "simplify" by assuming one user.** A single-account installation is a configuration,
  not an invariant, and the tests exercise two.
- The CLI and the dashboard have no sign-in; they resolve an owner from the data with
  `db.local_owner`, and refuse rather than guess when a file holds more than one.

### Mobile

Feature-first with `domain/` (pure Dart), `data/`, `presentation/{providers,screens,widgets}`
under each of `mobile/lib/features/*`. Riverpod + go_router + hand-written repositories over
`core/api/api_client.dart`.

**Four tabs, and they are branches of one `StatefulShellRoute`** — Home, Finance,
Organize, Assistant (decision **D69**, Phase 2 Stage 12). There were five and all five
were finance; three modules that are not about money needed the room, and the bar cannot
carry more than five without the targets getting too narrow for a thumb. Activity,
Budgets and Goals are sections of the Finance hub now, and the wallet, the notepad and
the recorder are sections of Organize.

Two rules come out of that, and `test/core/router_test.dart` holds both:

- **A branch holds roots; errands go over the shell.** A list is a destination and keeps
  the bottom bar. A form, an editor, the recorder, a single scan, a transcript, the
  minutes — each wants the whole screen and a keyboard, so each covers the bar. Keeping
  them out of the branches is also what keeps route order unchanged, so `/documents/new`
  is still matched before `/documents/:id`.
- **No path changed when the tabs did.** A branch decides which stack a screen hangs in,
  not what it is called. Every constant in `core/router/routes.dart` is the string it
  always was, which is why no deep link and no bookmark broke — and the router test reads
  that file so a route added later cannot slip past it unclassified.

Every feature has **two repositories** — `api_*_repository.dart` and `mock_*_repository.dart`
— selected by whether `API_BASE_URL` was compiled in. The mock plays the server (including
its refusals) so the app stays reviewable without provisioning a backend; the API repository
does translation only. When adding a feature, both sides move together.

**And since Stage 28 that sentence is a test**, because for twenty stages it was not true:
`notifications` had an API repository and no mock, and its provider answered **null** without
a server (risk R48, raised in Stage 8). So the inbox was permanently empty in the build this
project is reviewed in, and — the half nobody had registered — the *notification settings*
screen was **inert**: every switch called a controller that returned at once while the
repository was null, so it sprang back with no error and no explanation.
`test/core/mock_coverage_test.dart` walks the **features** and fails the build if anything
under a feature's `data/` holds an `ApiClient` with no `mock_*` beside it, and if a mock
exists that the feature's own providers never select. It walks features rather than mocks
deliberately: `broken_reads_test.dart` enumerates the mocks that exist, so a feature with
none was invisible to it — *three of twelve* counted twelve, and the thirteenth was not in
the denominator.

A mock that reproduces a server rule is **held to it by a test that reads both sides**:
`tests/test_api_categories.py` does that for the category labels and
`tests/test_api_documents.py` for the wallet's thresholds, limits and kind labels. Add that
test with the rule — a mock quietly disagreeing with the server is worse than no mock,
because every screen is then reviewed against behaviour that does not ship. It caught three
drifts the hour it was written.

**And the app's idea of a payload is held to the payload** (Phase 2 Stage 24).
`mobile/test/**/api_*_repository_test.dart` and `test/api/fake_backend.dart` carry
thirty-four hand-written `wire…` fixtures spelling out the JSON the server is believed to
send; they were accurate when written and tied to nothing, so a rename server-side would
leave every one of those tests passing while the app read `null`.
`tests/test_app_contract.py` builds the real payloads through the API and fails if a
fixture expects a key the server does not send. A field the server *adds* is reported and
not failed — additive is allowed.

**All thirty-four are compared** since Stage 25: thirty-two against a payload, and two —
`wireExpiryNotice`, `wireNoteReminderNotice` — through the `wireNotice` they delegate to,
which the suite checks is itself compared. Half are nested (a slice inside a report, a
notice inside an inbox, an insight inside an answer), so the table holds an accessor
rather than a key: comparing a nested fixture against its container would pass for the
wrong reason.

A fixture must spell its map out. One that assembles itself from another cannot be read,
and that is also how two different payloads came to share one fixture — `wireReport`
served both `/dashboard/summary/` and `/reports/summary/`, which differ by two keys.

**And the types are compared too**, since Stage 29 (risk R74). A name check catches a
rename, which makes the app read `null` and show an empty state; it misses the quieter
failure, where a field keeps its name and changes type — `amount_minor` as `"12500"` or
`125.0` makes `_int(value)` fall back and a screen shows **zero** with nothing to say why.
The type of each value comes out of the fixture itself: a literal says what it is, and a
parameter or a local says so in its declaration, which types 314 of the 315 values in
those four files. Its first run found that six fixtures spelled a record's **id as a
string** while every one of those endpoints sends a Django primary key; nothing was broken,
because every repository reads an id as `'${row['id']}'`, and that tolerance is what kept
it invisible.

**And it reads the maps inside them**, since Stage 37 (risk R75). Fifty-six of the
fixtures' fields are a map or a list, and what was inside them was compared by nothing:
the gate stopped at the top level in both directions. It now walks a map's fields and a
list's first row, which took it from 315 fields to **420** and from ~250 type comparisons
to **364** — and found `wireRecording.transcript.id` saying `String` where the server
sends an `int`, the eighth of the family Stage 29 found seven of. One field is classified
in `VARIES` rather than compared: `wireNotice.params`, whose keys depend on the notice's
template, and whose real contract is held per template by `tests/test_api_notifications.py`.
The same stage found the *records* fixture comparing `wireRecording` against a **create**
response, where `transcript` and `minutes` are null — so a nested map can be invisible
because the payload says nothing rather than because the gate cannot look.

**Rule 2 is now enforced where it is stated.** `tests/test_app_contract.py` walks every
payload it builds, to any depth, and fails on a `*_minor` or `*_cents` value that is not
an integer — plus the app's side, where no fixture may spell an amount as a double or a
string. Before that, *integer minor units cross every boundary* was checked at the JSON
boundary by two hand-written assertions in two files.

**What the app says about its own failures is decided in one place**
(Phase 2 Stage 50, risk R90), and the reason is a comment that was wrong about
the toolchain. `forget` logged through `debugPrint` under the claim that it is
*"compiled out of a release build"*. It is not: `debugPrint` is a top-level
variable holding `debugPrintThrottled`, which calls `print`, and Flutter's own
docstring says it *"logs to console even in release mode"* and that calls to it
*"should be within a debug mode check or an assert"*. Nine sites in `lib/` were
relying on the opposite, and eight of them interpolated an **error object this
app did not write** — a `PlatformException` from the Google plugin, a keystore
failure, one of them with the stack trace — on the paths that handle an **ID
token**. Nothing provably printed a credential; nothing stopped it either, in
the build where the line reaches a real device's log, against the directive's
*protect sensitive information in logs*.

`core/platform/diagnostics.dart` is now the only thing in `lib/` that prints.
**The only text this app logs about a failure is text it wrote itself**: a
release line is the call site's literal label plus the error's **type**, a debug
line is everything, and `test/core/logging_test.dart` fails the build on a
`print` anywhere else and on a label that is **assembled rather than written** —
because the label is the only half a future call site controls, so a label that
cannot be interpolated cannot carry data. That gate reports a label it cannot
read rather than skipping it, which is how its own hole was found: the marker
needed a trailing space and matched nothing at all when the label sat on its own
line.

The other half of R90 — *"the intent is recorded in the call; the event is not
recorded anywhere"* — is `failures`, the last twenty in memory holding exactly
what the release line holds, shown under Profile & settings → Review controls. In
memory and never in `KeyValueStore`, for D123's reason.

Anything the device owns rather than the server — the microphone, the camera, the
notification tray, the filesystem — sits behind an **interface with a device
implementation and a fake** (`SpeechService`, `DocumentPicker`, `DeviceNotifier`,
`AudioRecorder`, `AudioPlayer`, `LinkOpener`, `TranscriptionStream`, `AudioVault`,
`PdfRenderer`), chosen
by a `--dart-define` or by a test override. That is what makes the states worth testing
reachable: a permission refused, a pick cancelled, a send that fails, an alarm scheduled
for a moment that has not come, a recording that captured nothing.

`AudioVault` (Release 2 Phase P) is the **eighth** and the quietest. Left unfaked it does
not fail: `DeviceAudioVault` catches its own platform failures and answers *could not keep
it*, so the recorder takes its upload-from-memory fallback and a test measures that instead
of the queue it meant to. Found exactly that way — four meetings tests broke on a vault
nobody had overridden, and the symptom was a screen that never navigated rather than an
error. It is the one seam whose device half is **also** exercised for real, by
`test/meetings/upload_queue_test.dart`, which hands it a temporary directory and an
in-memory keystore: a fake that performed the sealing would be a second implementation of
the one thing that file exists to get right.

`TranscriptionStream` (Release 2 Phase N) is the **seventh**, and the one with the
sharpest edge: left unfaked it does not merely reach a device, it opens a socket to a
**paid** third-party service and streams a microphone into it. `dart:io`'s `WebSocket` and
no new dependency — it can set the `Authorization` header, which is what the provider
wants and what the protocols-list form only exists as a browser fallback for. It is **not
the microphone**: `AudioRecorder` is, and the one caller of `startStreaming` is
`LiveTranscriptionController.consentGiven`, held by `test/meetings/architecture_test.dart`
for the reason the recorder's single caller is held.

`LinkOpener` (Phase 2 Stage 21, risk **R56**) is the sixth and the only one in `core/`,
because three features hand somebody a link: a copy of their data, a document's scan, a
meeting's audio. All three used to show the signed URL as **selectable text** — so
collecting a data export meant reading a token off the screen and finding a browser inside
five minutes, which is strategy §7's promise made uncollectable.

`openLink` is the one way to hand a link over, and it has three outcomes rather than one:
the browser takes it and nothing is said, or the clipboard takes it and a sentence says so,
or neither can and a **different** sentence says that. The middle one is the behaviour the
wallet already had, kept as the fallback it should have been — its own comment said
*"opening a URL needs a plugin this app does not carry yet"*, which is the condition that
has now been met.

It does **not** reverse Stage 11's decision to show these links rather than open them: the
link stays on screen, and a button somebody presses is the user's decision. A **share**
link still only copies, because that one is for giving to somebody else.

`AudioPlayer` (Phase 2 Stage 19, risk **R55**) is the fifth, and it is the one that
closed the oldest gap in Module C: a meeting could be recorded, transcribed, corrected
word by word and approved without ever being **heard**. What the app offered instead was
the signed URL in a dialogue, to paste into a browser. Two rules come out of it, and
`test/meetings/playback_test.dart` holds both:

- **Nothing is fetched until somebody taps.** `PlaybackController.open` remembers which
  recording a screen is showing and makes no request, so opening a transcript never
  starts streaming ninety minutes of audio on somebody's mobile data. It is the listening
  side of the recorder's own rule.
- **A link that expired is replaced once, silently.** `audioUrl` is a five-minute
  capability and a meeting runs ninety, so being refused part way through is the ordinary
  case rather than the edge one. Refused twice is a sentence, and *try again* is offered
  only where it would do something — backend Stage 18's rule on this side of the wire.

The timestamp on each transcript line **is** the play control: tapping `0:04` plays from
there, which is what the number already means and avoids forty play buttons on a screen
that is forty lines of somebody's own words.

`AudioRecorder` (Phase 2 Stage 11) is the fourth and the strictest. **It has exactly one
caller of `start`**, in `RecorderController.consentGiven`, and
`test/meetings/architecture_test.dart` fails the build if a second appears — because the
directive's prohibition on covert recording is an *absence*, and an absence needs guarding
rather than implementing. `SpeechService` is the microphone a **transaction** is dictated
into; this is the one a meeting is recorded with. Two features, two seams, and neither
borrows the other's permission.

**One controller dictates three kinds of record, and one scaffold draws eight of
their nine stages** (Release 2 Phase F2a/F2b, D409 and D413).
`VoiceSession` holds a `SpokenDraft` — a transaction, a budget or a goal — and
`SpokenEntryController` owns the microphone life cycle for all three, with
`readSentence` abstract and one line long in each subclass. The duplication that
avoids is not tidiness: a second copy of that life cycle is a second place a
microphone can be left open behind a screen that has forgotten about it. Three
*providers* though, never a family keyed on the kind, because the state is a
microphone and a half-finished record and one instance serving two screens would
carry a spoken budget into the goal screen. A screen narrows with
`is! VoiceExtraction` and renders nothing on a mismatch — no state produces one,
and a screen is not the place to prove it.

`SpokenEntryScaffold` is the screen half. The stage that settled it is
`_Blocked`: five problems with five ways out, three of which are the only place
the app says what to do about a microphone that will not work — writing that
three times is how two of the three end up subtly different. It takes a **session
reader and a controller getter rather than a provider** (D414), because Riverpod's
providers are invariant *and* `ProviderListenable` is not exported from
`flutter_riverpod`, so a field holding one would mean importing `src/`.

**This app cannot keep a standing budget** (risk R111). The server reads *"bajeti
ya chakula kwa mwezi"* as standing and sends `month: null`; the app's `Budget`
requires `year` and `month` and always sends one. So a spoken standing budget is
narrowed — which is forced — and the review shows **the month the save will
actually use** plus a note saying why, which is not. An "Every month" label was
written and deleted: a row saying *every month* above a save that files one month
is a promise the app cannot keep.

**"Say it instead" goes inside a form's scrolling content, never beside its save
button** (D418). In the footer it pushed `Create budget`'s text to y=799.5 of an
800px viewport, so `tester.tap` hit nothing and the save silently never ran — no
exception, no failed tap, two budget tests failing for reasons that looked
unrelated. Measured with a probe, not reasoned.

A **mock also needs a scenario for every state a screen can show**, including the ones a
working server never produces. Every list in this app has an error state, and **one switch
makes every one of them reachable**: *Break every read*, under Profile & settings → Review
controls (Phase 2 Stage 23, closing risk R72). Each mock takes a `readsFail` callback and
asks it at the moment of a read, so flipping the switch does not rebuild the repositories
and lose the data somebody is looking at.

Before that stage, three of twelve mocks could fail a read — notes (Stage 7), meetings, and
the wallet (Stage 22) — so nine screens shipped an error state nobody had looked at.
`test/core/broken_reads_test.dart` is the gate: a mock that does not take the switch, or
takes it and never asks it, fails the build unless it is named in that file's `exempt` table
with a reason. Three are exempt — sign-in, the assistant and dictation — because each is one
operation whose failure is already a reachable state of its own screen.

**Per-module scenarios stay for states only that module has**: `quotaFull`, `uploadFails`,
`ocrFails`, `draftWaiting`, `deletionStarted`, meetings' `loadingFails`, which is the
*server's own refusal* rather than an unreachable one and is therefore a different state
from the switch's, and the inbox's `emptyInbox` and `savingFails` (Stage 28) — the first of
which is what a build with no backend used to show *always*.

The inbox's mock is also where to look for how a seeded mock stays honest. It sends
**templates and params, not sentences**, the way `src/lifepilot/notifications.py` does, so
the inbox is reviewable in Kiswahili without a translated string in the mock; one row carries
no template at all, which is the fallback a build older than its server takes; its seeds point
at the *other* mocks' rows (the wallet's National ID, the notepad's *Renew the licence*), so a
tapped notice lands on something that exists; and `test/notifications/inbox_test.dart` reads
`notice_wording.dart` and fails if a template exists that no seeded notice shows.

The design system is one barrel import
(`package:lifepilot_finance/core/design_system/design_system.dart`). No literal colours,
text styles, radii or paddings in a screen — a screen that needs something the system lacks
adds it to the system. Secrets go to `CredentialStore` (keystore); everything else to
`KeyValueStore` (`shared_preferences`), which has no "secure" flag so nothing in the app can
write a credential to the wrong place by mistake.

**A toggle moves on the tap, not on the answer.** `AppSwitch` replaced
twelve call sites across six files that used Material's switch directly —
nine `Switch.adaptive`, three plain `Switch` — so the app shipped two
different toggle shapes depending on which screen somebody was on, and
three on iOS.
That is the reason a design system has components at all, but it is the
second reason that is load-bearing: most of those switches drive an
**async** write, and wired straight to `Switch.onChanged` that gives three
defects nobody sees until a connection is slow. The thumb does not move
until the write lands, so a toggle reads as broken and gets tapped again; a
second tap sends a second request; and a failure leaves the switch showing
whatever the caller last rebuilt it with.

So the displayed state is **optimistic for exactly as long as the work
takes and authoritative after it**. Three things fall out:

- **The caller never stops owning the truth.** `onChanged` may return a
  `Future`; the thumb returns to `value` in a `finally` when it settles,
  whatever happened — so a failed write reverts with no caller writing
  revert logic, and a screen that rethrows cannot leave the switch stuck.
- **`onChanged` owns its failures**, and every caller here already does:
  they `try`/`catch` and report through `AppSnackbar.error`. A throw
  escaping that callback is an unhandled async error in a gesture handler
  — a zone error, seen by nobody — so it is not a way to report anything.
  The switch does not swallow it either, which would make a failed write
  look like a successful one.
- **It is painted rather than themed.** A `Switch` can be coloured through
  `ThemeData` and cannot be handed an optimistic value, so once the thumb
  is positioned by an `Animation` the painting is four lines more. The
  dimensions are Material's (a 52x32 track, a 24 thumb) so a row's height
  did not move as the call sites migrated, and the track is
  `colors.primary` rather than `finance.accentMark` — the mark is
  validated against `surface` only, and nobody has measured it under a
  white thumb.

The gate is in `test/core/app_switch_test.dart`, which fails the build on
`Switch`, `Switch.adaptive`, `SwitchListTile` or `CupertinoSwitch`
anywhere in `lib/` but the component itself. Its lookbehind is what makes
it a gate rather than a nuisance: the app has an `AppSwitch`, a
`_ThemeSwitch` and an `_AutoconfirmSwitch`, and a bare substring search
would report all three for ever, which is how a gate gets commented out.

**An accent has two halves, and which one you reach for is a measurement
rather than a taste.** The six accents are named colours — Emerald Green
(the default), Ocean Blue, Royal Purple, Sunset Orange, Rose Pink, Teal —
and each family carries a `Mark` as well as the colour. `AppAccent.color`
(reached as `colors.primary`) is the **ink**: every button, link, focus
ring and selected state, derived to clear 4.5:1. `AppAccent.mark`
(reached as `finance.accentMark`, so it travels on the theme and a ring
repaints with no screen subscribing to anything) is the **specified
hue**, for strokes and fills carrying no words.

The split is not decoration-versus-text, it is **per ground**, and that
is the part that bites. Measured against white, four of the six
specified hues miss 4.5:1 — green 4.48, pink 3.97, teal 4.13 — and
Sunset Orange is **3.00**, missing even the 3:1 a non-text mark needs.
Deriving the inks against white then produced six colours measuring
**4.07-4.19 on their own tints**, which is where every selected chip and
badge puts them; they are derived against the tint for that reason, the
same lesson `app_colors.dart` already records for the red.

And a mark is validated against `surface` and nowhere else. The balance
ring is drawn on a card, so all six clear 3:1 there. `AppProgressBar`
sits in `chartTrack` instead and was measured before it was moved:
orange comes out at **2.80** and five of six pass, which is the shape of
a bug that ships — right for the default accent, wrong for one choice in
the picker. Progress bars stay on `colors.primary`. Measure before
moving anything else onto the mark.

Two deviations worth knowing. **Red was retired as an accent** when Rose
Pink arrived, so a stored `'red'` falls back to the default — it
survives only as the fixed swatch `AppIconTone.critical` wears, because
a tone is wayfinding and must not follow the user's choice. And **the
financial charts do not follow the accent**: they colour from
`finance.income` and `finance.expense`, and an accent that repainted
those would stop money-in being green and money-out being red.

A note's unsaved typing **is** "everything else", and the difference from a
scan is worth stating because the store is the same one: a note's body is in
the clear on the server by design (D128, so search can work), so a local
draft is the same posture rather than a worse one — where a plaintext NIDA
scan on the phone would be a downgrade from what the product promises.
`features/notes/data/draft_store.dart` is the only file allowed to write
one, and `test/notes/architecture_test.dart` keeps it that way. Decision
D136.

**Somebody's identity document is not "everything else".** The upload queue
(`features/wallet/presentation/providers/upload_queue.dart`) keeps the *record* of a scan in
`KeyValueStore` and the image only in memory, so a queue survives backgrounding and a killed
process comes back saying a scan was interrupted rather than silently resuming from an
unencrypted copy of a NIDA card. Decision D123,
`docs/RELEASE_1_PHASE_2_STAGE_5.md`.

**The mock wallet persisted nothing at all for the same reason, and since
Release 2 Phase R it keeps its records** — D126 reversed, narrowly, on the
owner's decision. What forced it was a bug report that was not a bug: *"I
have attempted to upload the document, but it does not appear in the system
after the upload is completed."* Reproduced on a phone, the scan appeared
immediately and was gone after a restart, because a demo build keeps no
server and D126 kept no file either. A reviewer cannot tell that from a
broken upload.

`wallet_store.dart` keeps the documents, their scans and **which face each
scan is**, the links and the trail. It still never writes **`number` or the
OCR `texts`** — the two columns `fieldcrypt` protects on the server (D76,
D112), the second being on that list precisely because the text of a card
contains the number. So the thing D123 exists to prevent still cannot
happen: there is no NIDA number in `shared_preferences`.

The gap that let this ship is worth more than the fix. Every wallet test
built its own repository and **none ever restarted one**, so a mock that
dropped everything on relaunch was invisible to a suite of 796 tests.
`test/wallet/wallet_store_test.dart` is the shape that catches it — build a
second repository over the same store, which is what a relaunch is.

**A meeting's audio is written down sealed, and that is a reversal.** D123 said it was
never written down at all — the plugin writes a temporary file, `DeviceAudioRecorder`
reads it into memory and deletes it, and the bytes lived in `RecorderController` between
stopping and uploading and nowhere else. The reason was never tidiness: a recording holds
*other people's* voices, and 150 MB of a meeting on a phone is a different privacy posture
from a row in a database. The honest cost was written down beside it — **a killed process
loses an unuploaded recording** — and §7 of the recorder directive does not accept it:
*a user must not lose a meeting because of internet interruptions*, and *do not delete
local audio until the backend confirms successful upload*. You cannot survive an outage
without persisting the bytes.

So **decision D455** (Release 2 Phase P) amends it, with the owner's approval and narrowed
to one file. `features/meetings/data/audio_vault.dart` seals a meeting with AES-GCM under a
key that lives in the platform keystore — never in the file, never in `KeyValueStore`,
never in a log — and `test/meetings/architecture_test.dart` still fails the build on
`File`, `writeAsBytes`, `KeyValueStore` or `CredentialStore` anywhere else in the module.
Three files are named in its exemption table, each with its reason. What D123 protected is
unchanged: a meeting's audio is not readable at rest by anything that can read the
filesystem. What changed is that losing the process no longer loses the meeting.

**The words go in the vault too.** A queue entry needs a title to register a row with, and
`shared_preferences` holds only a local id, the server's id once there is one, and an
attempt count — *"Disciplinary hearing, Asha"* in a preferences file would say more about a
room than a queue has business saying. That is a **tightening** of what D136 allows: a
note's draft is in the clear locally because a note's body is in the clear on the server by
design (D128), and a transcript is encrypted there (Stage 15), so the matching local
posture is encrypted too.

Two more rules fall out, and both are held by tests rather than by care. The vault **seals
before it writes**, with no path that puts plaintext audio on the disk even briefly — read
from the source, because the failure being guarded against is a *path* and a test that
recorded something and looked at the folder afterwards would pass over it. And `forget` is
called **when the server confirms** and on nothing else, except an explicit decision by the
owner, which §7 forbids the app making for them.

## Two languages, four interfaces

English and Kiswahili are both complete everywhere, and that is enforced by tests.
`docs/LOCALIZATION.md` is the full account.

| Interface | Words | Language chosen by |
|---|---|---|
| App | `mobile/lib/l10n/app_{en,sw}.arb` | profile, then device locale |
| Server refusals | `src/lifepilot/refusals.py` | `Accept-Language` |
| CLI | `src/lifepilot/phrases.py` | `--language`, `$LIFEPILOT_LANGUAGE`, shell locale |
| Dashboard | `src/lifepilot/phrases.py` | `?lang=`, then `Accept-Language` |
| An exported file | `src/lifepilot/phrases.py` | `Accept-Language` |

The Python side shares one mechanism, `wording.py`: a code, its parts, two strings,
`str.format`. No gettext, no `.po`, no build step — which is what lets one module serve a
DRF view, a `print()`, an HTML template and (since Stage 10) a downloaded file. An
exported set of minutes is on that catalogue for the same reason the other two are: it
has no translation files of its own.

**A rule is enforced once and worded twice.** The engine raises a *code* with its parts
(`refusals.py`); the edge turns it into a sentence in the reader's language
(`backend/api/errors.py` for HTTP, `phrases.py` for CLI/web). Do not let an interface word a
rule itself — that is a second copy of the rule.

**A refusal the handler does not know about answers 500.** `api.errors.FIELD_ERRORS`
names each engine refusal **by hand** so the handler can turn it into a field-keyed 400 in
the reader's language, and for one phase `InvalidSchedule` was missing from it — so
`POST /recurring/` answered **500** to a bad interval after twenty-one codes had been
written, catalogued in both languages, raised from twenty-one places and checked by every
existing refusal test. That failure is worse than the one R42 was about: an English sentence
to a Kiswahili client is a translation gap, and a 500 is a bug report. `tests/test_api_
refusals.py::TestEveryRefusalReachesTheEdge` now walks `Refused.__subclasses__()` and fails
the build on one this tuple does not name.

**A view reads a request body through `api.serializers.validated` and no other way**
(Phase 2 Stage 20, risk R42). Two things have to be true for a field refusal to come back
in the language that asked for it, and that function is the only place both are:

- the **language goes in the form's context**, because `Refusing` words the three refusals
  only a form can word — `max_length` knows its number, and `invalid` means something
  different on a date than on an integer;
- DRF's own refusals are **raised, not returned**, because `Response(form.errors)` skips
  `errors.exception_handler`, and the handler is what turns DRF's `required` into this
  project's catalogue.

Both were already documented, three times, in three modules that each had a private copy
of this helper — and the two modules written before it (`documents.py`, `account.py`) and
one written after (`shares.py`) had neither half. Six call sites answered *"Date has wrong
format. Use one of these formats instead: YYYY-MM-DD."* to a client that asked in
Kiswahili. `tests/test_api_language.py` now holds it two ways: a sweep that refuses every
write endpoint in both languages and fails on an answer that reads the same, and an `ast`
walk that fails the build on a `Response(…errors)` anywhere under `backend/api/`.

Since Phase 2 Stage 11, `errors.detail` sends the **code** beside the sentence, additively.
Almost nothing needs it: a client shows the sentence. A handful of refusals need the client
to do something *different* rather than say something different — a transcript that is not
ready means keep polling, one that never will means stop — and the app had been matching on
phrases from the sentence in both languages to tell them apart, which is the second copy of
the catalogue this rule exists to prevent. `MeetingCode` in
`mobile/lib/features/meetings/domain/meetings_repository.dart` is the only place that names
any of them, and `tests/test_api_recordings.py` reads it against `refusals.py`. The one deliberate exception is a
notification, written once and read later, possibly after the user switched language: the
server stores the shape and the app writes the words (`docs/NOTIFICATIONS.md` §5).

**An audit entry is the same exception**, and since Phase 2 Stage 31 it is honoured. Both
activity endpoints send `event` (the stable value) and `label` — and `label` is
`str(audit.Event(value).label)`, a Django enum label, **English always**, with no
`Accept-Language` near it. `GET /account/activity/` documented that from the start; the
wallet's activity list showed `label` anyway, under a comment claiming the sentence
*"arrives from the server already written in the reader's language"*. It never did, so a
Kiswahili reader read an English history of their own documents from Stage 4 to Stage 31
(risk R78). `mobile/lib/core/l10n/event_labels.dart` writes all forty, this build's
word always wins, and the server's label is the fallback for an event a **newer** server
records. `tests/test_audit.py::TestTheWords` fails the build if the server gains an event
the app has no sentence for, and `tests/test_api_documents.py` fails it if a mock records
an event the server does not have — which the wallet's did (`number_revealed` for
`document_revealed`, and a `file_stored` entry for something nothing audits).

Adding a string:

- **App** — add the key to *both* ARB files, `flutter gen-l10n`, then `context.strings.key`
  in a widget (a provider read inside `build` would not rebuild the widget on a locale
  change) or `ref.watch(appStringsProvider).key` outside the tree. A domain object that
  produces a sentence takes `AppStrings` as a parameter rather than holding English.
- **CLI/dashboard** — add the code to `phrases.CATALOGUE` in both languages and call
  `_("your.code", language)`. Spell the code out literally at the call site: `render`
  returns an unknown code verbatim rather than raising, so the only guarantee it exists is
  a test that reads the source, and a code assembled at runtime is invisible to that test.

`test/l10n/translations_test.dart`, `tests/test_api_refusals.py` and `tests/test_phrases.py`
all fail on: a key in one language and not the other, a placeholder that differs, anything
blank, Kiswahili that is a straight copy of the English, a code no catalogue has, **and a
key nothing reads**. A dead key is worse than a missing one — it looks translated, so the
next person who wants that word writes a second copy.

Every one of those asks *is the catalogue complete?* — and none of them asked *does this
endpoint use it?*, which is how R42 survived nineteen stages. `tests/test_api_language.py`
is the one that asks the second question.

## Reporting conventions that are easy to break

These are engine behaviours clients depend on; several are invisible from a JSON payload.

- **Transfers are excluded** from summaries, breakdowns and trends. Seeded rules route
  anything matching `transfer` to the `transfers` category.
- **Expenses are positive magnitudes** in reports, while `net` keeps its sign.
- **Budgets cover expenses only**, per calendar month.
- **A month with no records is `null`, not zero** — including future months. Zero-filling
  drags a chart line to the axis for every month still to come.
- **Savings rate is `0.0` when income ≤ 0.**
- **Rule precedence is `(priority ASC, id ASC)`** — insertion order breaks ties.
- `recategorize` only touches uncategorized rows unless `--all`, so manual
  `set-category` corrections survive.
- Setting money aside is not spending it: a savings contribution never becomes a
  transaction and cannot move a report or a budget bar.
- **An account may have categories of its own** (Release 2 Phase E2,
  schema **v15**), and the thing to know before touching them is the
  **id**: it is `custom:` + a slug of the label (`custom:shule`), never a
  row id. That is what lets `categories.label_for` — which has ten call
  sites and cannot reach a database — render one through its existing
  de-slug fallback. Passing `custom=` makes a label *exact*; it is not
  what makes it *readable*, so a call site that omits it is degraded
  rather than broken. Consequences: a custom category is **never
  relabelled** (the id holds the label, and D386 forbids renaming an id),
  an id can never collide with a system one, and `categories.is_custom` is
  pure so the ARB, icon and seeded-rule gates skip these without knowing
  an account's rows. A **write** must pass the owner's list — a category
  is validated in **three** engine functions (`services._valid_category`,
  `budgets.validate`, `recurrence.validate`) and in none at the edge, which
  is D397: only the engine knows whose ledger it is.
- **`db.CATEGORY_HOLDERS` is what deleting a category has to count**, and
  it is a gate. Six columns hold a category; four are live and re-filed
  (`transactions`, `budget_plans`, **`recurring_schedules`**,
  `categorization_rules`) and two are dead tables Rule 4 forbids dropping.
  The schedule is the one that bites: an active one left pointing at a
  deleted category writes transactions into something no picker offers,
  every month. Deleting refuses with a **count** and re-files only when the
  user names a destination (D396) — never `RESTRICT`, never a silent move
  to `other`. `tests/test_categories_custom.py` reads `db.py`'s own CREATE
  TABLE statements and fails on a seventh table nobody classified.
- **A category is either *offered* or merely *resolved*** (Release 2 Phase E,
  decision D387). `categories.for_kind` returns everything and
  `categories.offered` filters; `TransactionCategories.forType` and
  `offeredFor` are the same pair in the app. **Validation reads the
  unfiltered list** — an id is stored on `transactions.category` and
  `budget_plans.category`, so a row filed under `bills` years ago has to
  stay editable, and reports, budgets and the activity list all still name
  it. A **picker** reads the filtered one, *plus whatever the record it is
  editing already carries*: a form that cannot display the category a row
  holds re-files that row the moment somebody saves. An id is never
  renamed and never split (D386); retiring one means **re-pointing the
  seeded keyword rules that fed it, in place**, because `match_rule`
  breaks ties on insertion order and appending cannot win.
- **There are *three* keyword maps over this taxonomy, and that sentence
  above was honoured in only one of them.** `categorize.py`'s seeded rules
  file an imported description; `voice._CATEGORY_WORDS` files a spoken
  sentence on the server; `TranscriptReader.categoryWords` files one in
  the app, where the mock plays the server. Phase E retired `bills` and
  re-pointed the first. The second kept **twelve** words aimed at it and
  the third **ten**, so somebody who said *"nimelipia umeme"* was shown a
  category **no picker offers** — on the one screen whose whole purpose is
  to be corrected before saving. F1 fixed the second, F2a the third.
  Re-point **all three**, to the same destination: two maps disagreeing
  about one word is the defect, not a near miss. The gates are
  `tests/test_api_voice_plans.py::test_every_spoken_category_is_one_a_picker_offers`
  and `test/voice/transcript_reader_test.dart`'s *no keyword files under a
  retired category*, each reading a map against its own catalogue. Their
  shared limit is risk **R108**: they catch a destination nobody can pick,
  not two maps sending one word to two different pickable places.
- **An account's own categories reach a picker through a provider**
  (Release 2 Phase E2b, D399). Five call sites need them — the two
  pickers, the schedule form, the filter sheet and the form's type switch
  — and `offeredCategoriesProvider(type)` / `customCategoriesProvider` are
  how they get them, because the list is empty on the first frame and
  arrives on the next. `accountCategoriesProvider` **answers an empty
  list when the read fails** (D400): the shipped list is compiled in, so a
  picker degrades to thirty-five categories rather than to an error, and
  the screen that *manages* them keeps the error state because that is
  the screen the read is for. The managing screen is `/categories`, an
  errand over the shell.
- **A form's category picker shows one group, not the list** (D391). There
  are twenty-one expense categories and the tiles are 92 logical pixels
  wide, so three fit a phone: all of them is seven rows against three, and
  a `ListView` builds lazily, so a field pushed past the viewport is
  *absent from the widget tree* rather than merely off screen. The form
  shows the first group for the chosen side plus a **More** sheet. The
  group is read from the list rather than named — `everyday` exists only
  for expenses, and hard-coding it emptied the income picker. Note there
  are **two** pickers: `transactions/.../category_picker.dart` and a
  private one in `budget_form_screen.dart`.

## Docs: proposals vs. what shipped

`docs/` mixes design records with pre-implementation proposals, and the proposals were not
all followed. Read the code before trusting them:

- `FLUTTER_ARCHITECTURE.md` is headed "no Flutter project has been created" and proposes
  dio, freezed, drift and an OpenAPI-generated client. The app actually uses `http`,
  hand-written models and repositories, and `shared_preferences`. Its §1 governing
  constraint (no financial engine in Dart) *is* current and binding.
- `PROPOSED_SYSTEM_ARCHITECTURE.md` §10 proposes FastAPI under `src/lifepilot/api/`. What
  shipped is Django REST Framework in `backend/`. Its §3 rules are current and binding.
- `API_REFERENCE.md`, `BACKEND_SETUP.md`, `LOCALIZATION.md`, `REPORTING.md`, `BUDGETS.md`,
  `SAVINGS.md`, `VOICE.md` (with `RELEASE_2_PHASE_G.md`, which is where the
  three defects voice-first uncovered are written down), `ASSISTANT.md`,
  `NOTIFICATIONS.md`, `STORAGE.md`,
  `WALLET.md`, `NOTES.md`, `MEETINGS.md`, `RETENTION.md` describe what exists (and
  `RETENTION.md` covers the account purge, which is where deletion actually happens). The `RELEASE_1_PHASE_1B_STEP_*.md` records are per-step design records: what was
  built, and which decision (`D<n>`) it honours.

## Other things worth knowing

- **The web dashboard is read-only, loopback-by-default, and has no authentication.** It
  runs on `http.server` with `default-src 'none'`, server-rendered SVG charts, and no
  network access. Keep it that way: no JavaScript dependency (every chart has a "Table"
  toggle holding the same values as text), no outbound requests, descriptions HTML-escaped
  and tooltips built with `textContent`.
- **Eight provider seams, all shaped the same way on purpose** — a Protocol, named
  classes, a `PROVIDERS` map, and a `provider()` factory that fails loudly rather
  than quietly falling back. (`backend/lifepilot_api/rates.py` is the seventh,
  Release 2 Phase L; `backend/speech/engine.py` is the eighth, Phase 1 of the
  shared speech engine.) Voice extraction, the assistant and file storage
  (`backend/api/extraction.py`, `backend/api/assistant.py`,
  `backend/lifepilot_api/storage.py`), then OCR (`backend/wallet/ocr.py`,
  Stage 3), transcription (`backend/meetings/transcribe.py`, Stage 9) and minutes
  (`backend/meetings/draft.py`, Stage 10); `LIFEPILOT_EXTRACTION_PROVIDER`,
  `LIFEPILOT_ASSISTANT_PROVIDER`, `LIFEPILOT_STORAGE_PROVIDER`,
  `LIFEPILOT_OCR_PROVIDER`, `LIFEPILOT_TRANSCRIPTION_PROVIDER`,
  `LIFEPILOT_MINUTES_PROVIDER`, `LIFEPILOT_SPEECH_PROVIDER`. The point of a seam
  is that the next one is recognisable, so add the ninth this way too.

  **The eighth is the one that takes no bytes**, and that is the distinction to
  hold on to: `backend/speech/engine.py` *arranges* recognition — it mints a
  credential and says what the client should ask for — where
  `meetings/transcribe.py` performs it on a file. So it is the one seam with no
  in-process option: a `whisper` CLI can read a file on this machine and nothing
  in-process can hand a phone a socket to stream into. A server with nothing
  configured answers `speech.unavailable` rather than pretending — which is also
  the one place the sentence below stops being true.

  **Every default but the eighth's runs in-process and needs no credential.** OCR
  and transcription need a **system binary** — Tesseract, a `whisper`-compatible
  CLI — which a pip extra cannot install, so they say `…unavailable` rather than
  pretending; the speech seam needs a **key**, for the reason above. Whatever
  words an answer, the *figures* are always calculated from the ledger.

  **Dictating into a field is a different feature from speaking a record**,
  and the two live side by side in `features/voice/` (Phase 2 of the shared
  speech engine). `VoiceSession` + `SpokenEntryController` dictate a **whole
  record** through the *device's* recogniser and hand the sentence to an
  extractor; `DictationState` + `DictationController` dictate **text into a
  field** through the shared engine's socket. One state serving both would
  be one state doing neither job well — and a dictation that could hold a
  draft is a dictation somebody eventually wires straight into a save, which
  is the separation both directives' §5 insists on.

  Four things about the component are load-bearing:

  - **`DictationButton` goes in `AppTextField`'s `suffix`, and nowhere
    else.** Beside a description, a note, a goal's name, a meeting's title,
    the assistant's question. **Never** beside an amount, a date, a
    dropdown, a document number or a tag — the directive asks for that
    absence as plainly as for the rest, and
    `test/voice/dictation_field_test.dart` asserts it of the amount field so
    the next person to add one helpfully has to argue with a test.
  - **Nothing is erased on start.** The field's text is passed *into* the
    sheet rather than reached for, append is the default, and *replace*
    appears only once there is a transcript.
  - **The listening indicator is `phase.isCapturing` and nothing else**, so
    a blocked microphone cannot draw one however a screen is wired —
    `dictation_test.dart` asserts that of every phase.
  - **Nothing waits on the microphone handle.** `_release` lets go of the
    platform's discard: awaiting it **deadlocked `stop()`**, because
    `_release` is reachable from stopping, a stream error and disposal, and
    two of those can run at once. The sheet sat on *Finishing…* for ever
    with the transcript already in hand. Found by a widget test and
    invisible to the unit tests, which stop a session nothing else is
    tearing down.

  **The two microphone seams are still two**, and the dictation uses the
  recorder's: `SpeechService` is the device recogniser the spoken-entry flow
  uses, and `AudioRecorder` + `TranscriptionStream` are what stream PCM to
  the engine. So `features/voice` imports `features/meetings` for those two
  seams — one direction, no cycle, and the honest fix is to move them to
  `core/` the way `LinkOpener` moved when a second feature needed it.
  `TranscriptSegment` would have to move with them, which is why it is
  written down rather than done.

  **Voice is the default way in, not an alternative** (Release 2 Phase G).
  *Add expense*, *Add income* and *Create goal* open the voice screen with
  the side of the ledger carried through; **Type it** is the third quick
  action, and the keyboard is a button on the voice screen's first stage.
  No path changed -- `/transactions/new` is what it always was, it is just
  no longer what those taps point at -- and **no microphone opens until
  somebody presses the button on that screen**, which is `docs/VOICE.md`
  §8's rule and the reason a tile must never start listening.

  Two consequences worth knowing before touching a test. A tap that used
  to land on a form now needs a second tap (*Enter transaction manually*,
  *Enter goal manually*), and `find.byType(TextField).last` **stopped
  being the description**: the form grew a merchant and a note below it,
  so three test files now find a field by the hint only it has. A test
  that writes a description into the note field and then asserts the row
  shows it fails for a reason nowhere near the change.

  **A run of words that is not the amount comes out before the amount is
  read.** `_amount_in` sums every number group in the sentence, so a
  date's day is added to the amount: "I spent 20,000 on lunch on 5
  December" was **20,005 shillings**, which is the same shape as the
  2,000,012 that made the span removal necessary in Phase F. The payment
  method leaves before `_is_transfer` is even asked, and that is
  load-bearing rather than tidy -- `transfer` is in `_MOVED` and `bank` is
  in `_HOLDINGS`, so *"I paid 80,000 for electricity by bank transfer"*
  came back with **no type and no category at all** (risk R112). Add a
  fourth reading the same way: find the run, remove it, then read.

  **`requires_review` is a constant and stays one.** Phase G added a way
  to save a clear recording without stopping, and that is a **device**
  setting -- off by default -- gating on `confidence.overall`, the
  server's own judgement, which it already sends. The field means *the
  server does not authorise an unreviewed save*, which no reading ever
  makes false.

  **One of the six answers three questions.** `ExtractionProvider` reads a
  sentence about a transaction, about a **budget** and about a **goal** (Release
  2 Phase F), because the three differ in what they describe and not at all in
  how a sentence is heard — one `voice.py`, one review discipline, one
  `validate` per shape. A seam per record type would have been three copies of
  the throttle, the device's date, the language and the 503-not-500 rule.

  **A provider's answer is re-checked per shape, against the same rule**: *a
  value the save endpoint would refuse must never reach the review screen*
  (D406). The user confirms what they were shown, so a goal name past
  `savings.MAX_NAME` or a deadline past `MAX_YEARS_AHEAD` is cut or cleared
  here — in the reader **and** again in the seam, which is deliberate
  duplication and is why breaking the reader's half needed its own test.

  **No cloud provider is implemented in any seam, and that is true again
  rather than still.** One arrived in Release 2 Phase M — `soniox` in
  `backend/meetings/transcribe.py`, the first here that sent a file offsite —
  and was removed when recognition moved on-device. The reason the absence
  existed never changed: a transcription provider hears a room, a drafting
  provider is handed the **whole transcript**, and which engine may read
  either — and what its terms allow — is R5, R13 and R49, questions about a
  contract that no code can answer. What changed is that the work now happens
  on the phone, so there is nothing to send.

  Two things keep it honest. `sends_file_offsite` stays on the Protocol and
  reaches the client, and `tests/test_api_recordings.py` asserts it is
  **false for every name in the map** — a stronger gate than the one that
  pinned a single vendor, and what makes adding such a provider a deliberate
  act. And the eighth seam, `backend/speech/engine.py`, has **no provider at
  all**: `LIFEPILOT_SPEECH_PROVIDER` defaults to empty and a server answers
  `speech.unavailable`.

  **A provider's budget is proportional to its input** (Stage 45, risk R88).
  `transcribe.TIMEOUT_SECONDS` was a constant twenty minutes under a comment
  admitting it *"assumes a machine with some acceleration"* — and D72 permits
  **5400 seconds** of audio against a **1200**-second budget, which is **0.22x
  realtime**. A transcriber has to read the audio at least once, so 1.0x is the
  floor for any implementation there could be: the longest recording this product
  accepts could not be transcribed by anything, on any machine, and the person
  who waited got `meetings.transcription.timeout`. `transcribe.timeout_for` scales
  with the audio instead, floored at the model's startup so a ten-second voice note
  still fails fast, and the provider **measures the file it is holding** with Stage
  16's reader rather than taking the uploader's word. A container that does not say
  its length gets the *ceiling's* budget, not the floor's.

  **Three numbers in three modules have to be ordered**, and nothing related them
  until Stages 43–45: `storage.MAX_DURATION_MS` (what the product accepts) →
  `transcribe.timeout_for()` (how long the work may take) → `queue.stale_after()`
  (when the queue assumes the worker died). Stage 43 found the second and third
  inconsistent; Stage 45 found the first and second. If the queue's window were the
  shorter, a transcription still inside its own budget would be reclaimed and run
  twice, which is Stage 43's defect arriving from the other direction — so
  `tests/test_api_recordings.py` holds the whole ordering.

  Each seam also states what a provider **may not do**, and the two newest
  inherit the oldest's: *a provider may word figures it was given and may not
  introduce one* (the assistant) becomes *a provider may summarise segments it
  was given, and every extracted item points at one* (minutes) — enforced by
  dropping items, not by asking nicely.
- **A ticket is spent when its file is confirmed** (Phase 2 Stage 41, risk R84).
  `PUT /files/upload/{token}/` is unauthenticated by design — the signature is the
  capability, which is what keeps bytes out of a WSGI worker (D18) — and it never asked
  whether that key's file had already been confirmed. So for the five minutes a ticket
  lives the same token could be replayed and the object replaced, while the row kept
  every figure the confirm step had taken from the first upload: a scan's checksum, byte
  size, page count, dimensions and OCR **text**, and a recording's
  `measured_duration_ms`. The last is the serious one, because Stage 16 exists to make
  that figure *read from the file* rather than *claimed by the uploader* and D72's
  ninety-minute ceiling is enforced against it — a replay put a **three-hour** file
  behind a row that said sixty seconds. Not a cross-account hole (`storage.owner_of`
  takes the owner from inside the key), but an integrity one against the oldest rule in
  the storage design: a row holds metadata and a key, and the metadata has to describe
  what the key points at. `lifepilot_api/uploads.py` asks the key's row before any bytes
  are read; a late PUT is `409 storage.upload.closed`. **Step 2 may still be repeated**
  — a client whose upload failed half way sends it again — which is why the rule is
  *spent at confirm* and not *spent at first use*. `tests/test_uploads.py` reads the
  models and fails on a `storage_key` column that neither `TICKETED` nor
  `NEVER_TICKETED` accounts for, because a third feature that starts storing bytes would
  otherwise get the old behaviour by default.
- **The two unauthenticated download endpoints partition the store** (Stage 42,
  risk R85). Stage 17 fenced `account/export/{token}/` against a key that is not an
  export; nothing fenced `files/{token}/` against a key that is one, so the export's
  own token on the other path returned 200 and the sealed object. Never a plaintext
  leak — the envelope is useless without a field key — but `export_downloaded` is
  written by the export endpoint and by nothing else, so **a copy of somebody's data
  could leave unrecorded**. `files/` now serves a key only if a ticketed table claims
  it, asked of `uploads.TICKETED` rather than of `AccountExport` by name so an
  artefact added later is fenced out the day it exists.
- **Storage is a seam with two providers, and since the Phase 2 close-out both are
  written** (`docs/STORAGE.md`); documents have been uploading through it since Phase 2
  Stage 2. `s3` needs `pip install -e ".[s3]"` plus a bucket and a region, imports `boto3`
  **lazily** so a `local` deployment never loads it, and refuses at the first call rather
  than guessing a bucket name. What it buys is the rule below: `url()` is a presigned link,
  so fetching a scan does not pass through a worker at all. What it deliberately does not
  change is the **upload** path — a presigned PUT would let a client write bytes this
  server never inspects, and `put` is the only place a file is validated by its actual
  content. `_Checked` is how that validation survives streaming: boto3 pulls through it, so
  the type is checked on the first chunk and the size cap during the transfer rather than
  after it. No test has spoken to a real object store, which
  `docs/RELEASE_1_PHASE_2_CLOSE_OUT.md` lists among the things nobody has watched run. Three rules it exists to enforce: bytes never go in the database (a
  row holds metadata and a key), fetching is a signed expiring URL rather than
  a view streaming through a WSGI worker, and the store is private. Keys are generated server-side as `"{owner}/{random}"`,
  never supplied by a caller, so no client string ever reaches the filesystem. `s3` is
  declared in the Protocol and not implemented.
- **`.gitignore` is deliberately broad about ledgers, stored files and secrets** —
  `data/*.db.*` and `data/*backup*` exist because a pre-migration backup of a ledger is
  still a ledger; `data/files/` is a whole directory rather than a list of extensions
  because a format nobody anticipated is still somebody's identity document; `.env`,
  `*.env` and `api_token*` cover the files credentials actually get put in. Don't narrow
  those patterns.
- Tests pin `LIFEPILOT_LANGUAGE=en` per test so English assertions don't depend on the
  machine's locale; `tests/test_phrases.py` asks for Kiswahili explicitly.
- **No `pytest-django`.** `tests/conftest.py` builds one SQLite template per session and
  copies it per test; on PostgreSQL (`LIFEPILOT_TEST_DATABASE_URL`) it migrates a throwaway
  schema per test and drops it in a `finally` — `tests/test_harness.py` tests the sweep that
  cleans up after a killed run, because a sweep that drops a live schema loses somebody's
  test run.
- The suites that exist to catch a whole *class* of mistake, rather than one case:
  `test_isolation.py` (cross-account leakage, by walking the engine), `test_ownership.py`
  (the backfill may only touch unowned rows), `test_migrations.py` (upgrade from the
  previous version's database — and, since Stage 16, that the **ORM** has no migration
  waiting to be written, which is `makemigrations --check` held as a test because a check
  nobody runs is not a check), `test_dialect.py` (the two engines agree),
  `test_phrases.py` / `test_api_refusals.py` / `test/l10n/translations_test.dart` (both
  languages, including dead keys). Breaking one of these is usually a real defect rather
  than a test needing an update.
- `mobile/lib/l10n/generated/` is committed but excluded from `flutter analyze` — review
  the ARBs, not the generator's output.
- Review affordances for states that are hard to reach (sign-in cancelled/failed, the empty
  dashboard, the assistant failing, the voice states) live under Profile & settings → Review
  controls, and behind a long-press on the welcome screen's brand mark. They disappear with
  the mock data. That long-press is **excluded from the semantics tree** (Stage 39): it is a
  developer gesture, and a screen reader that can find it cannot be told what it does.
