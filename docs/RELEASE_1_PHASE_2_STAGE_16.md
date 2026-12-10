# Release 1, Phase 2 — Stage 16: the duration stops being a claim

**Status: complete.** One number nobody verified, and the three things
that rested on it.

> **A three-hour meeting declared as sixty seconds passed every check.**

That is risk **R50**, and `RecordingAudioConfirm` had been describing it in
its own docstring since Stage 9: *"nothing in this install can decode
audio to measure it, so what this endpoint can do is enforce the rule
again on the declared figure. The check moves to a measurement the day a
provider reports one."*

That day did not need a provider. It needed somebody to read the file.

---

## 1. What rested on the number

`duration_ms` came from the client and three things used it:

1. **D72's ninety-minute ceiling**, enforced against it — so the ceiling
   was advisory. The byte cap does not catch an under-declared file
   either: three hours at the recorder's own 32 kbps is about 43 MB
   against a 150 MB limit.
2. **The cost of transcribing**, in minutes — so the figure somebody had
   an incentive to shave was the one the bill was computed from.
3. **The length on screen**, which was whoever-uploaded-it's opinion.

---

## 2. No decoder was needed

A container declares its own length:

| Format | Where it says | What it says |
|---|---|---|
| `audio/mp4` (ISO-BMFF) | `moov/mvhd` | a duration and the timescale it is counted in — 32-bit in version 0, 64-bit in version 1 |
| `audio/wav` (RIFF) | `fmt ` and `data` | a byte rate and a size, and the division is exact because WAV is uncompressed |

`meetings/audio.py` reads either out of the header the confirm step is
**already walking** for the checksum. So the measurement costs one pass
that was happening anyway, and it avoids `ffprobe` — which would have been
the third system binary a deployment must install, after Tesseract and a
Whisper CLI, and would have made *"we cannot check"* the honest answer on
most installs.

---

## 3. The acceptance gate

| Gate | Where it is held |
|---|---|
| **The ceiling is enforced on the file** | `tests/test_audio_duration.py` uploads three hours declared as one minute: a **400**, the bytes deleted, the row back to `orphaned` |
| **The reader is right** | Headers built byte by byte — both `mvhd` versions, four timescales, a WAV, and a WAV mislabelled as m4a. A parser tested only against files it likes is tested against nothing |
| **It is safe on hostile bytes** | Truncated, lying about its own sizes, nested past the depth limit, five thousand empty boxes, a duration of `0xFFFFFFFF`, a timescale of zero, forty days of audio. Every one answers *unknown* |
| **Unknown is a real answer** | A header that says nothing keeps the declared figure and `measured_duration_ms` stays null, so a reader can always tell a figure from a claim |
| **The cost is the honest one** | Charged from the longer of the two, asserted on a job whose recording was declared short |

---

## 4. Files

| File | What |
|---|---|
| `backend/meetings/audio.py` | **new**, 233 lines — the reader, framework-free and bounded |
| `backend/meetings/models.py` | `measured_duration_ms`, nullable |
| `backend/meetings/migrations/0004_measured_duration.py` | **new**, additive |
| `backend/api/recordings.py` | `_measure` returns a duration; confirm enforces the ceiling on it, replaces the claim, and deletes the bytes of a file that does not fit |
| `backend/meetings/transcribe.py` | the cost is charged from the longer figure |
| `tests/test_audio_duration.py` | **new**, 28 tests |
| `tests/test_minutes.py` | the framework-free gate now names `audio.py` as checked |
| `mobile/…/providers/recorder.dart` | one comment that said the server cannot measure |
| `tests/test_migrations.py` | **new test** — the ORM has no migration waiting to be written |
| `backend/audit/migrations/0006_data_rights_events.py` | **new**, the one Stage 13 left unwritten; no SQL |
| `CLAUDE.md`, `docs/{API_REFERENCE,MEETINGS}.md` | the rule, the contract, and what null means |

**The app's behaviour is untouched.** It reads `duration_ms`, which is now
the truth rather than a claim, so the fix arrives without a release. The
one Dart edit is a comment: `recorder.dart` explained that the elapsed
clock is the app's figure *because the server has no decoder*, and a
comment that is now wrong is worse than no comment — the next person reads
it and designs around a limit that has gone.

---

## 5. Architectural decisions

### D217 — The ceiling is checked twice, on a claim and then on the file

The ticket keeps its check against the declared figure, because that one
is **cheap and early**: somebody who says *ninety-one minutes* learns
before spending a minute of mobile data. The confirm checks the file,
because that one is **true**.

Exactly the shape the byte size has had since Stage 2 — declared at the
ticket, measured when the bytes land — and the reason that shape exists is
the same: refusing early is kind, and refusing on evidence is correct.

### D218 — A file that breaks the ceiling loses its bytes

The alternative is a store holding a file the rules say may not be there,
and a row nothing may ever be done with. The owner can record again inside
the limit, which is a better position than owning a recording that is
permanently stuck.

The row goes back to `orphaned`, which is the state the retention sweep
already understands, so nothing new is needed to clean up after it.

### D219 — Unmeasurable is a real answer, and the row says which it got

`measured_duration_ms` is null for a container that does not declare a
length and for every row written before this stage. `duration_ms` is the
figure in force either way.

A parser that guessed would be **worse than the claim it replaced**: a
client's number is visibly a claim, and an invented measurement is not.

### D220 — The cost is charged from the longer figure

A provider bills for the audio it processed, not for what a client
declared. Taking the smaller number would under-report by exactly the
amount somebody had an incentive to shave off.

### D221 — The reader lives in `meetings/`, and the rule stays in `storage/`

`storage.check_duration` is still the single place the ninety-minute rule
lives — what changed is what it is handed. Reading an m4a header is audio
knowledge and belongs to the module that owns audio, which also keeps the
store free of format-specific parsing for a format only one feature
uploads.

---

## 6. Findings

### The docstring had been describing the risk for six stages

Not a defect found by testing — a defect found by **reading what the code
already said about itself**. The confirm endpoint named the gap, named the
condition for closing it (*"the day a provider reports one"*), and nobody
re-examined whether that condition was the only one. The file had been
answering the question all along.

Worth remembering as a way to find work: the honest comments in this
codebase are a list of known gaps, and some of them have cheaper fixes
than the one they anticipated.

### Parsing untrusted bytes needed its limits written down first

Five of the twenty-eight tests exist because the reader walks a structure
whose sizes it is being told by the file. `MAX_BOXES`, `MAX_DEPTH`,
`MAX_HEADER_BYTES` and `IMPLAUSIBLE_MS` are in the module rather than
inline, so each one is a number somebody can argue with — and the test
that builds five thousand empty boxes is there because the first version
of the walk had no box count at all.

### The existing suites were only exercising the fallback

Every meetings fixture in the project uploads the same 76-byte header: a
real `ftyp` and no `moov`. That is a legitimate case — it is what a stream
cut short looks like — and it measures as *unknown*, so the whole existing
suite passed without touching the new path. The new tests build real
headers, and `test_a_file_that_does_not_say_keeps_the_declared_figure`
pins the old fixtures' behaviour deliberately rather than by accident.

---

### The framework-free gate caught the new module before I did

The full suite failed twice, in `tests/test_meetings.py` and
`tests/test_minutes.py`, and the failure was the right one: Stage 10's
version of that assertion does not list which modules are *allowed* to
import Django and stop there — it also asserts **which modules it
checked**. So a rule module somebody adds and nobody thinks about does not
quietly pass; it fails, and the fix is to say out loud what the new file
is.

`audio.py` needs nothing but `struct`, so it is in the checked set rather
than the allowed one. The alternative shape — a list of exceptions — would
have passed silently and grown.

This is the second time a Stage 10-or-later gate has caught a later stage
(Stage 12's three gates caught Stage 13). Both times the cost was a
one-line edit and the value was a question asked at the right moment.

### And it found a migration nobody had written

`makemigrations --check` is clean now; it was not when this stage started.
**Stage 13 added two audit event types** — `export_downloaded` and
`deletion_cancelled` — to a closed `choices` list and never wrote the
`AlterField`. That particular one emits no SQL at all (`sqlmigrate` prints
`(no-op)`), so nothing was broken and nothing would have been; the next
omission might be a column.

Why nothing noticed: the suite builds its Django schema **from the
migrations**, so a model that has drifted from them passes every test. The
mismatch surfaces on a deployment that runs `migrate`, gets nothing, and
then fails on a column that does not exist.

So `audit/migrations/0006_data_rights_events.py` was generated, and
`tests/test_migrations.py` gained
`test_the_orm_has_no_migration_waiting_to_be_written` — Django's own
autodetector, no database needed. **Rule 4 is now held on both runners**
rather than only on the engine's, which is the gap worth fixing: that file
has tested the engine's migrations since Phase 1 and never once asked the
other runner the same question. Verified by adding a field to `Recording`
and watching it fail.

---

## 7. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2586 passed, 22 skipped** — green after two failures on the way, both the same gate asking about `audio.py` |
| `makemigrations --check` | clean, which it was not when the stage started |
| `flutter analyze` | **0 issues**. The only Dart change is a doc comment: `recorder.dart` said the server has no decoder, which stopped being true in this stage |
| `flutter test` | **not run and not needed** — no Dart behaviour changed, and the payload gained one additive field the app does not read |
| Migrations | two — `meetings.0004` additive and nullable, `audit.0006` a choices-only no-op |
| Both languages | no new refusal: an over-long file is refused with `storage.file.duration.too_long`, which has been worded in both since Stage 9 |

---

## 8. Outstanding

- **A file whose container lies** still measures as whatever it claims.
  `mvhd` is a declaration too, and a determined uploader could write one
  that disagrees with the audio behind it. Catching that needs a decoder,
  which is where this stage started; the gap is now one layer deeper and
  much narrower (**R67**).
- **The speech-end cross-check is not wired in.** `Heard.duration_ms`
  already reports where the last segment ends — a lower bound on the audio
  — so a transcript could contradict a header. Not used here, because
  after transcription the cost is already paid and the only honest
  response is to record the truth, which the header now does earlier and
  better.
- **No re-measurement of rows written before this stage.** They keep their
  declared figure and a null measurement. A command like Stage 15's could
  walk them, but every one of those files is already stored and already
  transcribed, so the figure it would correct is historical.
- **R5** is where the cost of all this lands, and it is still open.

---

## 9. Decision log additions

D217 — the ceiling is checked twice, on a claim and then on the file.
D218 — a file that breaks the ceiling loses its bytes.
D219 — unmeasurable is a real answer, and the row says which it got.
D220 — the cost is charged from the longer figure.
D221 — the reader lives in `meetings/`, and the rule stays in `storage/`.

---

## 10. Risk register

### Closed

**R50** — the ninety-minute ceiling is enforced against the file's own
header, the length on the row is the measured one where there is one, and
transcription is charged from the honest figure.

### Added

| | What | Why it is not fixed here |
|---|---|---|
| **R67** | A container's header is itself a declaration; a file could carry an `mvhd` that disagrees with the audio behind it | Catching it needs a decoder, which is the dependency this stage was built to avoid. The gap is one layer deeper and far narrower than R50 was: it now takes a deliberately crafted file rather than a wrong integer |
