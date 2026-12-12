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

### CI has never run

`.github/workflows/ci.yml` exists and has been maintained for fifty-three
stages **without a single observed run**. `gh` is not authenticated on
this machine, so I have never seen its output. It is written to do four
things: the suite on SQLite, the dialect tests on PostgreSQL,
`flutter analyze` + `flutter test`, and a job that installs
`pip install -e .` and drives the CLI to prove the core install still
needs nothing.

The most likely things to fail on a first run, in order:

1. **`test/core/late_errors_test.dart` shells out to `flutter`** (Stage
   51). It is the only test in either suite that runs a subprocess. A
   runner that restricts subprocesses fails it.
2. **The PostgreSQL job** — the whole suite there takes ~36 minutes and
   is meant to be nightly; the per-push job runs only the
   dialect-dependent tests. Nobody has watched either.
3. **Font-dependent golden tests** are excluded by tag, and that
   exclusion has never been exercised by the real runner.

### Forty-six commits are unpushed

Every stage is committed locally on `release-1/phase-1b` and **nothing is
on the remote**. This is the largest risk in the project right now —
larger than anything in the register — because the entire phase exists on
one disk.

I cannot push: the permission classifier blocks it. You can:

```bash
git push -u origin release-1/phase-1b
```

Then, to see CI for the first time:

```bash
gh auth login                                   # once, on this machine
gh run list    --branch release-1/phase-1b --limit 5
gh run watch                                    # the newest run
gh run view --log-failed                        # if anything fails
```

If `gh` is not available, the Actions tab on the branch shows the same
thing.

### The app has never run against the real backend

Both halves are tested and the contract between them is held by
`tests/test_app_contract.py` (420 fields, 364 type comparisons) — but
nobody has run the Flutter app against a live Django server with a real
Google sign-in and a real file upload. The mock plays the server
faithfully enough that this is plausible rather than certain.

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

1. **Push** (one command, above). Nothing else matters while the phase
   lives on one disk.
2. **Watch CI** and fix what it finds. My guess is the subprocess test.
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
