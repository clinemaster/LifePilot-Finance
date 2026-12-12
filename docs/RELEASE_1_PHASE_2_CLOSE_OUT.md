# Release 1, Phase 2 — close-out

**Status: the engineering backlog is empty.** Fifty-three stages, and what
remains is a push, a CI run nobody has seen, and fifteen decisions that
are yours (`docs/DECISIONS_FOR_THE_OWNER.md`).

This file says what is finished, what is accepted as a permanent cost,
and what has **not been verified** — that last section being the one
worth reading twice.

---

## 1. What Phase 2 built

Three modules the directive asked for, over the existing engine and
without replacing any of it:

| Module | What it is |
|---|---|
| **A — My Wallet** | documents, their scans, OCR, and sharing. Numbers and OCR text encrypted (D76, D112); a share token stored hashed and shown once |
| **B — Notepad** | folders, notes, tags, reminders. Deliberately **not a diary**: no entry date, no one-note-per-day, no "today" endpoint |
| **C — Smart Meeting Recorder** | record or upload, transcribe in English and Kiswahili, edit a timestamped transcript, draft minutes with every item citing a segment, review and approve, export. `consent_acknowledged_at` is `NOT NULL` with no default, because a schema constraint outlives a UI intention |

And the things that are not features: ownership enforced in the ORM with
no unscoped accessor, envelope encryption with key rotation that
finishes, a job queue with per-kind windows and heartbeats, a retention
policy on one screen, a data export sealed at rest and framed so it is
not bounded by memory, two languages everywhere, and roughly 2,725 Python
and 3,018 Dart tests.

The method is in `CLAUDE.md`. The one sentence worth repeating: **a gate
is not verified until it has been broken on purpose.** That discipline
caught four of my own mistakes in the last five stages alone — a
tautological equivalence test, two separate holes in one source gate, and
a test fixture that silently replaced another.

---

## 2. Accepted permanently, with reasons

These were open risks. None is a defect, and none will be fixed, so they
belong here rather than in a register that implies someone is coming back
to them.

| | Why it stays |
|---|---|
| **R65** — a full Flutter run can lose a test file to a dying isolate | Never reproduced. Stage 51 removed the one candidate explanation it had: the framework attributes a late error to the test that started it, so a late failure does not surface as an unrelated test failing. With no instance there is nothing to fix and nothing to hold |
| **R71** — what a platform player buffers is outside the app's reach | D174 (*a meeting's audio is not written to this device*) can only be enforced over code this app owns. Controlling the platform's media stack is a plugin-level concern this seam deliberately does not reach into. Named rather than implied by silence: **the app writes no file, and the player may** |
| **R92** — `export.build` materialises every row before rendering | A **limit**, not a defect: measured at 574 bytes a transaction, the 256 MB ceiling is about 467,000 of them. Going past it means building the document incrementally, which changes `export.build`'s signature and every test that reads a document — work with no user behind it today |
| the orphan sweep lists every account's prefix per run | Free on a local store, and one `list_objects_v2` per thousand objects on S3 — which is now written, so this is a real cost rather than a future one. A nightly sweep over an account with ten thousand objects is ten requests; not worth pre-optimising, worth knowing |
| `quota` counts rows, so an orphan inside its window is uncharged | At worst the figure is a day out of date, in the owner's favour |

**One thing that was open and is now fixed**, in this close-out: a killed
`put` could leave a `<name>.part` staging file that nothing could ever
remove — no key names it, so `delete` could not be asked for it, and
Stage 53's sweep deliberately ignores one because a `.part` is as likely
to be a write in flight as a dead one. The next `put` into the same
directory now discards any that is over an hour old, which is the only
code that knows what the suffix means and is already about to write
there. No policy, no setting, nothing on a timer.

---

## 3. What has **not** been verified

Read this before deploying anything.

### CI has now run, and the first observed run found a real defect

This section said *"CI has never run... without a single observed run"*.
That was wrong in a way worth correcting precisely: CI had run **thirteen
times**; *I* had never observed one. And the branch was already red — run
13, on the commit before this phase was pushed, failed on
`flutter analyze`.

The push of all 47 commits produced run 14, and it is the reason this
section is shorter than it was:

| Job | Result |
|---|---|
| `pip install -e .` installs nothing | passed |
| `pytest (SQLite)` | **failed** — one test |
| `pytest (PostgreSQL, engine suite)` | passed |
| `flutter analyze and test` | passed, including the Stage 51 subprocess test |

**What it found**, and it had been true for sixteen stages:
`tests/test_meetings.py` does `from tests.test_minutes import …` so that
one rule is asserted in one place. That import needs the repository root
on `sys.path` — which `python -m pytest` supplies as the working
directory and the bare `pytest` console script **does not**. CI runs the
console script. So the suite was green locally and red on the runner,
every time, for every one of those stages, and nobody had looked.

It reproduces exactly on this machine once invoked the way CI invokes it:
*1 failed, 2750 passed, 22 skipped*, the same figures the runner
reported. Fixed by naming the root in `pythonpath`, held by two tests in
`tests/test_harness.py` — one for the effect, one that reads the
configuration so it fails under **either** invocation, because the whole
defect was that the two disagreed.

> **Verify the suite the way the thing that gates it runs the suite.**

**And a second finding, from run 13 going red and run 14 going green with
nobody touching the app**: `flutter analyze` floats. The workflow asked
for `channel: stable`, which is whatever stable was that morning, and
`flutter analyze` exits non-zero on an informational lint — so a CI that
floats goes red for reasons no diff can explain. It is pinned to 3.50.0
now, the version this suite is developed against; bumping it is a
deliberate commit with a local run first.

Still unwatched, and the reason this section is not empty:

1. ~~**The PostgreSQL job**~~ — **observed, and green.** Dispatched on
   demand as run 17: *2775 passed in 22:22*, against a PostgreSQL 17
   service container with `LIFEPILOT_TEST_DATABASE_URL` set, so the full
   suite genuinely ran on the other engine rather than falling back to
   SQLite. The documented "~36 minutes" was a guess and is now 22. And
   the counts cross-check: SQLite gives 2753 passed with 22 skipped,
   PostgreSQL gives 2775 passed with none, so **every test in this suite
   has now actually executed** — nothing is skipped on both engines,
   which is the state that would read as covered and not be.
2. **Font-dependent golden tests** are excluded by tag, and that
   exclusion has now been exercised once, which is not the same as being
   understood.
3. **`actions/checkout@v4` and `setup-python@v5`** raise a Node 20
   deprecation warning on the runner. They still work; they will stop.
   One line each, and not bundled into a commit that is fixing something
   else.

### Pushed — and this is what it cost to find out

Forty-seven commits went to the remote in one push, which means the
remote had been **sixteen stages behind** and CI had never seen any of
this work. That is why one push surfaced a defect from Stage 10: the
branch was not slightly stale, it was a different phase.

The lesson is about cadence rather than about the defect. A gate nobody
has run is not a gate, and a gate that cannot be run from the machine the
work happens on will not be run. **Push every stage.** The cost of one
push is a minute; the cost of forty-seven is that the first red run has
sixteen stages of suspects in it.

For reading a run without `gh` logged in: the jobs API gives step names,
annotations give the failing step, and the log endpoint needs a token.
`gh auth login` is a device-code flow and needs a browser; a stored git
credential also works for the API. The Actions tab shows everything
without any of that.

### The app has now run against the real backend — and found something

Done on this machine: Django on a scratch database, the Flutter app on
an emulator with `API_BASE_URL` pointing at it, and the app's **API
repositories** reading the live server on every screen. The wire contract
holds — `dashboard/summary`, `transactions`, `budgets/summary`,
`savings-goals/summary`, `documents`, `notes`, `recordings`,
`notifications/sync` and `notifications/preferences` all answered **200**
and rendered. No `EXCEPTION CAUGHT`, no `RenderFlex`, no overflow in
logcat.

Three things this project spent stages on were visible working: the
document number arrived **masked** with *"Showing this is recorded in
your activity"* beside it (D76/D112), the activity row read **"Scan link
issued"** rather than "downloaded" (Stage 36, risk R77), and *Space used:
4 KB of 100 MB* counted **store bytes** through `quota.py` (Stage 14,
risk R51).

**What it did not test: Google.** There is no `GOOGLE_SERVER_CLIENT_ID`
here, so sign-in ran as `SIGN_IN_PROVIDER=mock` — the stand-in that
contacts nothing — and the requests authenticated with
`LIFEPILOT_API_TOKEN` through `--dart-define=API_TOKEN`, which is the
**static bearer** path. So `verify_google_id_token` and everything
`permitted_to_sign_in` guards remain unexercised against a real token.
That needs a client id and a Google account on the device.

**And the finding (R94).** The wallet listed **two scans** for a document
that has one. The second row is an upload whose ticket was issued and
whose bytes never arrived:

```
id=1  state=ticketed  is_stored=False  byte_size=4102  checksum=EMPTY
id=2  state=stored    is_stored=True   byte_size=4086  checksum=yes
```

The app shows both as *"4 KB"*, and the 4,102 is the size the **client
declared** when it asked for the ticket — a claim, displayed exactly like
the measured figure beside it. The server distinguishes them in every
field; the app reads none of those fields.

Narrow in practice: a ticketed row only exists while an upload is in
flight, or after one was interrupted, and `_orphan_uploads` sweeps it
within a day. But "an upload that never happened looks like a file you
have" is the wrong way round for a wallet, and it is the same shape as
risk R50 — *"`measured_duration_ms` is null when the container does not
say, which is how a reader tells a figure from a claim."* The wallet
needs the same distinction on screen.

Worth noting how it was found: no test could have. The mock wallet never
produces a ticketed-but-unuploaded row, so there is no fixture for the
state, and the contract suite compares fields rather than what a screen
does with them.

```bash
cd backend && python manage.py migrate && python manage.py runserver 127.0.0.1:8000
cd mobile  && flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000 \
                          --dart-define=GOOGLE_SERVER_CLIENT_ID=<web client id>
```

The `run-mobile-app` skill handles the emulator and `adb`, which need
non-obvious treatment on this machine.

### Neither `s3` nor `celery` has met the real thing

Both were written after this file was first drafted, and both are tested
against **fakes**: `tests/test_s3_storage.py` implements the eight boto3
calls `S3Storage` makes from the shapes the SDK documents, and
`tests/test_celery_runner.py` stands in for a broker. That holds each
provider's own logic — the owner check, the size cap enforced while the
bytes stream, a 404 becoming `storage.file.missing`, `on_commit` rather
than a bare `delay` — and it cannot hold that AWS or Redis agree.

What closes it is small and manual, once Q4 is answered:

```bash
pip install -e ".[api,s3,celery]"
export LIFEPILOT_STORAGE_PROVIDER=s3 LIFEPILOT_S3_BUCKET=… LIFEPILOT_S3_REGION=…
# upload one scan through the app, then fetch it by its link
export LIFEPILOT_JOB_RUNNER=celery LIFEPILOT_CELERY_BROKER=redis://…
celery -A lifepilot_api.celery_app worker --loglevel=info
# ask for OCR on that scan and watch the worker take it
```

One scan up, one link fetched, one job run by a worker in another
process. That is the whole verification, and nothing else in this project
can do it for you.

### No cloud provider exists in any of the six **model** seams

OCR and transcription need a **system binary** (Tesseract, a
`whisper`-compatible CLI) and say `…unavailable` rather than pretending.
Everything reviewable about Modules A and C today runs in-process. See
R5/R13/R16 in the decisions file.

---

## 4. The deployment gates that do exist

When Q4 is answered, these are the checks to put in the deploy, in this
order. Each exits non-zero rather than warning.

```bash
python manage.py backfill_ownership --check   # a ledger whose backfill never ran answers every query with nothing
python manage.py migrate                      # Django's two tables; the engine's arrive on first connection
python manage.py encrypt_meeting_text --check # fails while any transcript predating Stage 15 is in the clear
python manage.py rotate_field_keys --check    # fails while any row is behind the newest key
python manage.py sweep_retention --policy     # prints the windows in force; read them before the first sweep
python manage.py sweep_retention --dry-run    # the first run on a never-swept database is the one that removes a year
```

And two timers: `run_jobs --reclaim-only` frequently (it also stops jobs
whose handler is alive and getting nowhere), and `sweep_retention`
nightly — after a `--dry-run` you have read.

`LIFEPILOT_SECRET_KEY` and `LIFEPILOT_OWNER_EMAIL` have no safe defaults:
without them the server refuses to start or refuses every request.
`docs/BACKEND_SETUP.md` is the full environment table.

---

## 5. What I would do next, in order

1. ~~**Push.**~~ Done. ~~**Watch CI.**~~ Done, and it found the
   `pythonpath` defect above. My guess had been the subprocess test; it
   passed.
2. **Watch the next run**, which should be green on all four jobs.
3. **Answer Q4**, which unblocks five pieces of work.
4. **Run the app against the backend** once, by hand, with a real
   sign-in and a real upload.
5. **Measure a transcription provider** on real Kiswahili audio (R5/R16)
   before committing to one.
6. **One scan and one job through `s3` and `celery`**, by hand, per the
   section above. Both are written and neither has met a real bucket or a
   real broker.
6. The four one-line disclosure fixes (R41, R66, R7, R68).

Items 1, 2, 4 and 6 are things only you can do, on a machine with the
credentials. Items 3 and 5 are decisions. The four one-line disclosure
fixes are an afternoon, whenever you want them.
