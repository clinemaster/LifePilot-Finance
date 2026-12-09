# Release 1, Phase 2 — Stage 8: cross-module reminders

**Status: complete.** 2,009 Python tests passing (58 of them this stage's new
file, plus 22 added to existing suites), 2,004 Flutter tests passing,
`flutter analyze` clean, both languages complete.

Two features that have been quietly collecting dates since Stages 2 and 6
finally say something about them. A document running out of time and a
reminder somebody set on a note both become notices — through the pipeline
that already existed, with the same keys, the same preferences and the same
quiet wording.

And **R45 is closed**: the reminder that rings on the phone and the notice
that records it no longer say the same thing twice.

---

## 1. The acceptance gate, met

The gate for this stage was *"a notice appears once and not twice"*, and it
had to hold across three ways of running the same work.

| Gate | Where it is held |
|---|---|
| **A document inside its window produces one notice, not thirty** | `tests/test_sweeps.py::TestTheKeyIsTheState` — the key carries the state, so day 30 and day 1 are the same notice; `TestRunningIt::test_the_second_run_writes_nothing` |
| **Crossing into expired says something new** | `TestRunningIt::test_crossing_into_expired_is_worth_saying` |
| **A note reminder goes out once** | `test_a_note_that_goes_out_is_marked`, and `reminded_at` takes it out of the next sweep's query |
| **…and is not rung twice** | `test/api/live_notifications_test.dart` — *"a note reminder is recorded and not rung again"*, and *"a sync of only note reminders asks the phone nothing"*. **R45** |
| **A switched-off channel writes nothing** | `test_a_switched_off_expiry_channel_writes_nothing`, and the note case additionally asserts `reminded_at` is **not** set |
| **Two ways in are safe** | `TestTheJob::test_running_it_twice_writes_one_notice`, `TestTheCommand::test_running_it_twice_in_a_day_queues_one_sweep` |
| **Nothing leaks across accounts** | `test_somebody_else_s_document_is_never`, `test_a_sweep_writes_into_the_sweeper_s_own_inbox_only`, and the API's own `test_a_stranger_never_sees_the_owner_s_expiry` |
| **Both languages** | `test/notifications/notice_wording_test.dart` writes every new template in both, from the same stored row |
| **No content in a log** | `TestTheJob::test_the_job_logs_a_count_and_not_a_title`, `TestTheCommand::test_the_command_logs_no_titles` |

---

## 2. Files

### Added

| File | Lines | What it is |
|---|---|---|
| `backend/lifepilot_api/sweeps.py` | 221 | Reads two Django tables, asks four questions, writes the answers. Decides nothing |
| `backend/lifepilot_api/sweep_job.py` | 94 | The same work as something the queue can run |
| `backend/jobs/management/commands/sweep_reminders.py` | 130 | One sweep per account that has something due |
| `tests/test_sweeps.py` | 722 | 58 tests: the sentence and the key, the sweep, and the three ways it runs |
| `mobile/test/notifications/notice_wording_test.dart` | 234 | 19 tests: the three new templates in both languages, and the lock screen |

### Changed — the engine

| File | What changed |
|---|---|
| `src/lifepilot/notifications.py` | Two kinds (`document_expiry`, `note_reminder`), two channels, three templates, and two pure builders. +158 |
| `src/lifepilot/db.py` | **Schema v11**: two columns on `notification_settings`, both defaulting to 1. Idempotent, reader and writer updated. +62 |
| `src/lifepilot/services.py` | `record_notices` extracted — preferences and dedup in one place, two callers now |
| `backend/api/notifications.py` | `sync` sweeps the wallet and the notepad as well |
| `backend/jobs/apps.py` | Registers the sweep handler |

### Changed — the app

| File | What changed |
|---|---|
| `domain/app_notification.dart` | Two `NoticeKind`s, and `alreadyRang` — the one kind the sync does not show |
| `domain/notice_wording.dart` | The three templates, the two quiet wordings, `_documentName` / `_noteName` |
| `domain/notification_settings.dart` | Two `NoticeChannel`s, a `NoticeGroup.yourThings`, both on in `initial` |
| `providers/notification_providers.dart` | **R45**, and `noteRemindersWantedProvider` |
| `providers/note_reminders.dart` (notes) | The channel governs the alarm too |
| `screens/notification_settings_screen.dart` | The new group and its two switches |
| `l10n/app_{en,sw}.arb` | 16 keys in both languages, two of them ICU plurals |

No existing behaviour changed except one string: the empty-inbox sentence now
mentions an expiring document, because the inbox now holds one.

---

## 3. Architectural decisions

### D143 — The sweep lives in `lifepilot_api/`, and decides nothing

The central constraint of the stage: the notification pipeline is in the
engine, documents and notes are Django tables, and **Rule 3 keeps the engine
unable to import Django**. Something has to stand between them, and it could
not live in either feature app — not in `wallet`, because it reads `notes`;
not in `notes`, for the same reason; not in `api`, because a management
command and a background job both run it with no request in sight.

`lifepilot_api/` is where this project already keeps what two feature apps
both need and neither owns (`storage.py`, `fieldcrypt.py`, `ownership.py`),
so that is where it went.

The property that makes this safe rather than merely placed somewhere is
that it decides **nothing**:

| Question | Who answers it |
|---|---|
| Is this document close enough to its expiry to mention? | `wallet.expiry.state_of`, per row |
| How many days is that? | `wallet.expiry.days_until` |
| What does the sentence say, and what is its key? | `lifepilot.notifications` |
| Does the user want to hear it at all? | `lifepilot.services.record_notices` |

A module that reads two tables and asks four other modules is a seam. One
that also decided what *expiring soon* means would be a second copy of the
rule, and the two would eventually disagree about a badge the user is looking
at.

### D144 — Preferences and dedup extracted to `services.record_notices`

Both rules were inline in `sync_notifications`, and a second caller was
arriving. They are the two things that must not be duplicated: **a channel
the user switched off is never written** — an inbox that fills up with things
somebody said they did not want is the same intrusion by a quieter route —
and **the key is what stops a situation being reported twice**.

One function, two callers, and the sweep could not get either of them wrong
if it tried.

### D145 — Pull-only stays, with an optional push of its own

Every notice until now was about something the user just did, so §1 of
`NOTIFICATIONS.md` argued the next sync is soon enough and *"a cron job that
fires at 3am to tell someone about their shopping is worse than one that does
not"*.

An expiring document is the first notice that breaks that: the person whose
passport quietly runs out is exactly the person who has not opened the app in
three weeks. So there are now two ways in, doing the same work:

```bash
POST /api/v1/notifications/sync/        # the app, every time it opens
0 7 * * *  manage.py sweep_reminders    # a nightly timer, optional
```

The command is **optional and stays optional**. Nothing breaks on an
installation that never adds it; the notices arrive on the next sync instead.
That is what makes this an addition to the design rather than an abandonment
of it — and it is only possible because every layer is idempotent.

### D146 — `Kind.SWEEP` already existed, and `jobs.apps` registers it

Stage 1 named five kinds and described this one as *"scheduled housekeeping:
orphaned uploads, expiries, purges"*. Using it meant **no new `Kind` and no
Django migration**, which is the cheapest version of this stage there is.

Registration is `jobs.apps.ready` rather than `wallet.apps.ready`, and the
difference says whose work it is: OCR is the wallet's, and a sweep that looks
at a wallet and a notepad in one pass is nobody's feature. `jobs/apps.py`
anticipated exactly this from the start — *"imported here so that a worker
process has the registry populated without having to know which features
exist"* — which `sweep_job.py` makes literally true by importing no feature
at module scope.

### D147 — Four mechanisms for *once*, because they stop four duplicates

| | What it stops |
|---|---|
| The notice key | The same situation reported on every sweep |
| `sweep:<date>` as the job's idempotency key | A timer that fires twice queueing two sweeps |
| `Note.reminded_at`, by conditional `UPDATE` | Two sweeps running at once both writing a reminder — and the phone's alarm outliving it |
| `NoticeKind.alreadyRang` in the app | The phone ringing for something it already rang for |

The third is this project's race-safe primitive, the same one `jobs.queue.claim`
and the share view counter use. It is set **only when the notice was actually
written**: marking a note whose channel is switched off would be the quietest
possible data loss — a reminder somebody set, silently consumed by a sweep
that was never allowed to say anything about it. That is its own test.

### D148 — Both new channels default **on**

Unlike the two reminder channels, which default off. The difference is who is
asking whom: a transaction reminder is the app asking the user to come and do
some bookkeeping, and an expiring passport is the user's own earlier request
being answered. Somebody who filed a document with an expiry date *and chose
a reminder window* has already said they want to hear about it, and
defaulting that off would mean the feature does nothing until a settings
screen is found.

The default now exists in two places — `notifications.DEFAULT_CHANNELS` and
`NotificationSettings.initial` — because the app shows something before the
first fetch answers. `tests/test_api_notifications.py::TestTheAppAgreesWithTheServer`
reads the Dart and fails if they disagree.

### D149 — One switch, one meaning: `note_reminders` governs the alarm too

The channel could have governed only the server's notice, leaving the phone's
alarm to ring regardless. That would be a switch that lies.

So `NoteReminderScheduler` cancels its alarms when the channel goes off, and
does not even ask the server what has a reminder. The reverse is also
deliberate: neither new channel is `isDeviceScheduled`, because that flag
selects the two channels that fire at a daily time the user picked once, and
a note's reminder is a moment chosen per note — it has no business making a
time picker appear.

### D150 — The day count travels as a magnitude, with the state in the template

`params.days` is always positive; `document_expiring` versus
`document_expired` carries the direction. A client never has to work out what
a negative day count means, and nothing in Dart subtracts two dates — which
is Rule 1 generalised, *"a Dart file subtracting two dates to colour an expiry
badge is the same defect as one adding two `*Cents` values"*.

---

## 4. Findings, and what was done about each

**The engine cannot read Django's tables, and the sweep has to.** The whole
shape of §3's D143. Resolved by keeping the sentence and the key in the
engine and the table-reading in `lifepilot_api/`, writing through a newly
extracted `services.record_notices`.

**`ALTER TABLE ADD COLUMN` failed the migration retry test** —
*"duplicate column name: document_expiry"*. Guarded with
`conn.dialect.table_columns()` before each add, which is exactly what
`tests/test_migrations.py` documents as the requirement: a step is stamped
only after it commits, so every step must be safe to run twice.

**A v11 retry assertion was wrong** before it was right: `read_preferences`
returns `None` for a fresh v1 build with no preferences row, so the retry
test now asserts the columns exist and the version stamp moved.

**`updated_at=F("updated_at")` in `_mark_reminded` was noise.** Django's
`.update()` does not apply a field default, and marking a reminder as sent is
not an edit of the note. Removed.

**The note reminder's title was going out as an English stand-in.** The
builder wrote *"A note"* into both the sentence and `params`, which would have
left a Kiswahili reader looking at an English word. The parameter now carries
the title **as written** and the app uses its own `noteUntitled` — the same
chain `Note.heading` already uses on screen. The sweep sends the note's
opening words when there is no title, because those are the user's writing
and not a word in a language.

**`noticeNoteUntitled` was a second copy of an existing key.** Added, then
removed in favour of `noteUntitled`, which Stage 7 already had in both
languages. A dead key looks translated and is how a second copy of a word
gets written.

**The settings hub said "2 of 5 on".** Two new channels, both defaulting on,
make it 4 of 7. Updated with a comment saying why the count moved rather than
left to look like a regression.

**Two analyzer warnings predated this stage** — an unused import and an
unused local in Stage 7's notes tests. `flutter analyze` is supposed to be
clean, so both were fixed here rather than carried.

**`test_the_handlers_are_registered_by_their_app_and_not_by_a_view` asserted
the handler map held exactly `{OCR}`.** It now holds `{OCR, SWEEP}`, and the
test says which app registers each and why — which is the property it existed
to hold, now with two cases to compare.

---

## 5. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2,009 passed**, 22 skipped |
| `pytest` on PostgreSQL 17 — `test_sweeps`, `test_migrations`, `test_api_notifications`, `test_jobs` | **220 passed** in 8m14s, run locally against a real PostgreSQL rather than deferred to nightly CI |
| `flutter analyze` | **0 issues** |
| `flutter test --exclude-tags golden` | **2,004 passed** |
| Migration v10 → v11 on a database built by the previous version | `tests/test_migrations.py::TestTwoMoreChannels` — the columns arrive, an existing row gets both on, every channel has a column, and the step survives a retry |
| Both languages, no dead keys | `translations_test.dart` |
| The app agrees with the server | `TestTheAppAgreesWithTheServer` — kinds, channels, templates, targets, and the defaults |
| Cross-account isolation | `test_isolation.py` unchanged and passing; the sweep's own cross-account tests added |
| No content in logs | asserted for the job and the command |

---

## 6. Outstanding, and what it blocks

| | | |
|---|---|---|
| **CI** | Unverified from this machine — `gh` is not authenticated. The four suites that matter for v11 were run locally on PostgreSQL 17 instead (§5), so what is unverified is the runner, not the code | Still open |
| **R41** | Note bodies unencrypted at rest, so search can work | **A product decision, yours** |
| **R42** | `api/documents.py` answers DRF field refusals in English | A stage allowed to touch Stage 2's code |
| **R7** | Offline. Only the local draft survives a dropped connection | Still open |
| **R36** | Keep `/api/v1/shares/` out of the proxy access log | Deployment |
| **R38** | The dashboard overflows at 2.0× text | A hardening stage |
| **R46** | The wallet's mock cannot fail a read | Open |
| **R48** | *(new)* The mock build raises no expiry or reminder notices | §8 |
| **Q4 / R10** | Hosting region, and the data-protection assessment | Before shipping |
| **R5 / R13** | Transcription provider and its privacy terms | **Before Stage 9** |

---

## 7. Decision log additions

| # | Decision | Status | Note |
|---|---|---|---|
| D143 | The cross-module sweep lives in `lifepilot_api/` and decides nothing | **Implemented** | §3 |
| D144 | Preferences and dedup extracted to `services.record_notices` | **Implemented** | §3 |
| D145 | Pull-only stays; the nightly sweep is an optional addition | **Implemented** | §3 |
| D146 | `Kind.SWEEP` reused; `jobs.apps` registers work no feature owns | **Implemented** | §3. No Django migration |
| D147 | Four mechanisms for *once*, each stopping a different duplicate | **Implemented** | §3 |
| D148 | Document expiry and note reminders default **on** | **Implemented** | §3 |
| D149 | A channel governs the phone's alarm as well as the server's notice | **Implemented** | §3 |
| D150 | The day count is a magnitude; the direction is in the template | **Implemented** | §3 |

---

## 8. Risk register additions

| # | Risk | Status |
|---|---|---|
| **R45** | Double-notifying a note reminder the phone already rang for | **Closed.** `NoticeKind.alreadyRang`, and the sync does not even ask the phone |
| **R48** | *(new)* A mock build shows neither new notice: the inbox is a server feature, so a demo build has no notices at all and these two are no exception. The settings switches are reviewable; the notices are not | Accepted — consistent with every other notice since Stage 0 |

---

**Stage 8 is complete.** A licence expiring in three weeks now says so, on
the lock screen without naming itself, in the reader's language, once —
whether the app is opened or a nightly timer finds it first. A note reminder
rings on the phone and is recorded on the server, and those are two halves of
one thing rather than two notifications.

**Stages 9–11 — Module C, the Smart Meeting Recorder — start on your
instruction**, and **R5/R13 need answering first**: which transcription
provider, and what its privacy terms allow, because a meeting recording is
the most sensitive thing this product will ever hold and the provider
decision is not one to discover halfway through an implementation.
