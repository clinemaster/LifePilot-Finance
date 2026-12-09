# Release 1, Phase 2 — Stage 9: Module C's backend — recordings

**Status: complete.** 2,206 Python tests passing (205 of them this stage's:
91 in `tests/test_meetings.py`, 97 in `tests/test_api_recordings.py`, 8 in
`tests/test_isolation.py`), 2,004 Flutter tests unchanged and passing,
both languages complete.

A meeting somebody recorded, the audio, and what was said in it. Consent
as a column rather than a checkbox, a ninety-minute ceiling that bites
before the upload, and a transcription that nothing starts except somebody
asking for it.

**This is the first feature in the product that records other people.**
Every row until now held one person's own information — their money, their
documents, their notes. A transcript holds a room's, and most of what this
stage decided is that one difference worked through.

---

## 1. The acceptance gate, met

The inspection set three for this stage.

| Gate | Where it is held |
|---|---|
| **No recording row exists without consent** | `tests/test_api_recordings.py::TestNoRecordingExistsWithoutConsent` — eleven tests, including the eight values that are not yes, that consent is refused *before* anything else is, that `PATCH` cannot rewrite the stamp, and that the column is `NOT NULL` with no default |
| **A 90-minute file is refused at ticket time** | `TestTheAudioTicket` — ninety-one minutes is a 400 before any bytes move; exactly ninety is allowed; `duration_ms` is required, unlike a document file's figures, because it *is* the ceiling |
| **Transcription state is visible and recoverable** | `TestTheStateIsVisibleAndRecoverable` — four distinguishable answers (`404` never asked, `409`+`Retry-After` running, `409` nothing-said, `409` failed), a failure that keeps the audio, and a retry that actually does something |

Plus the two every stage in this phase carries:

| | |
|---|---|
| **Nothing crosses accounts** | `tests/test_isolation.py` — eight tests, including both directions on `PATCH /transcripts/{id}/segments/{index}/`, which is the one path in Module C naming a row with no owner column |
| **Both languages** | `tests/test_api_refusals.py` — 21 new codes, each with a sentence in both; the consent refusal asserted in Kiswahili |

---

## 2. Files

### Added — `backend/meetings/`

| File | Lines | What it is |
|---|---|---|
| `consent.py` | 110 | The rule with a prohibition behind it. No Django |
| `languages.py` | 110 | Four hints, and why `mixed` tells a provider nothing. No Django |
| `limits.py` | 88 | The ceilings, as numbers with reasons. No Django |
| `segments.py` | 428 | Provider output made into something citable. No Django, and where most of this stage's thinking is |
| `models.py` | 373 | `Recording`, `Transcript`, `TranscriptSegment` |
| `transcribe.py` | 527 | The fifth provider seam, and the `Kind.TRANSCRIPTION` handler |
| `apps.py` | 17 | Registers the handler |
| `migrations/0001_initial.py` | — | Three tables, one unique constraint, three indexes |

### Added — elsewhere

| File | Lines | What it is |
|---|---|---|
| `backend/api/recordings.py` | 1,086 | Eight endpoints |
| `tests/test_meetings.py` | 608 | 91 tests, no database |
| `tests/test_api_recordings.py` | 1,428 | 97 tests over HTTP |
| `docs/MEETINGS.md` | 428 | The model, the rules and the costs |

### Changed

| File | What changed |
|---|---|
| `src/lifepilot/refusals.py` | 21 `meetings.*` codes in both languages |
| `backend/audit/models.py` | Five events, and `0004_meeting_events` |
| `backend/lifepilot_api/storage.py` | `audio_types()`, **derived** from `MAX_BYTES` — see §4 |
| `backend/lifepilot_api/settings.py` | `meetings` installed; the transcription provider and both daily limits declared |
| `backend/api/urls.py` | Eight paths |
| `tests/test_isolation.py` | Eight tests, and the new paths classified |
| `tests/test_jobs.py` | The unhandled-kind example moved to `MINUTES`; the handler map now expects three |
| `docs/API_REFERENCE.md` | The endpoints; the *"no recording endpoints"* paragraph replaced |
| `docs/BACKEND_SETUP.md` | Three settings in the environment table |
| `CLAUDE.md` | The `meetings` tables, five seams instead of three, and one correction (§5) |

Nothing existing changed behaviour. Two tests in `test_jobs.py` moved
their example along, which is what that test exists to make somebody do.

---

## 3. Architectural decisions

### D151 — Consent is a `NOT NULL` column, and the server stamps it

The directive prohibits covert recording. §8.6 turned that into four
things, and this stage built the two that are server-side.

**The column.** `consent_acknowledged_at` is `NOT NULL` with no default,
so the API cannot write a row without it. The view's refusal is a sentence
somebody can read; the column is what makes the sentence impossible to
route around — *a schema constraint outlives a UI intention*. There is
deliberately no `consent_declined` state: a recording that was declined is
a recording that does not exist.

**The stamp.** The client sends a flag, never a timestamp, and `PATCH`
cannot rewrite it. A client-supplied time would let a recording claim
consent was given last March, and **evidence written by the party being
evidenced is not evidence**.

**And the fourth thing is an absence.** There is no endpoint that opens a
microphone, and `tests/test_api_recordings.py` reads the URL table and
fails on a recording path containing `start`, `begin`, `capture` or
`listen`. An absence needs guarding rather than implementing, or it
survives only as long as nobody adds a convenience endpoint.

### D152 — `consent.given` is not a truthiness check, and that caught a bug

```python
if acknowledged is True:
    return True
return isinstance(acknowledged, str) and acknowledged.strip().lower() == "true"
```

Three failures, two of them one line away:

- `bool("false")` is **True** in Python. A client sending the string
  `"false"` would have had its user recorded having declined.
- `1 == True`, so `acknowledged in (True, "true")` reads the integer `1`
  as consent. **The first version did exactly that**, and the test table
  caught it within the hour (§4).
- `"yes"`, `"maybe"` and `"1"` are refused. A client that cannot send
  `true` for a consent notice has not been written against this contract.

The serializer field is `JSONField` and not `BooleanField` for the same
reason: DRF's `BooleanField` reads `"False"`, `0` and `"no"` as false and
a good deal else as true, which would be a **second, hidden copy** of this
rule — and the two would eventually disagree about whether somebody
consented.

### D153 — The transcript is three tables, because Stage 10 has to cite

Collapsing it into a text column on the recording would lose the only
thing that makes the next stage honest. Minutes extract decisions and
action items, and every extracted item will cite the segment it came from,
so a reviewer can tap it and hear the sentence. **A citation into a text
blob can only point at a character offset, which breaks the moment
somebody edits a word.**

One transcript per recording — a `OneToOneField`. A second engine's answer
about the same audio would be a second truth about one meeting, and
nothing could say which one the minutes were drawn from.

`Transcript` and `TranscriptSegment` carry no owner column (§7.1: *child
tables reach their owner through their parent*), which makes the join
**the authorization** for `PATCH /transcripts/{id}/segments/{index}/`. If
that join were ever dropped, one account could rewrite what was said in
another account's meeting. Two isolation tests drive it, in both
directions, for exactly that.

### D154 — Nothing trusts a provider's segments

`segments.normalise` is where every malformed thing a speech model emits
gets dealt with, and the order of operations is load-bearing: clean, sort,
split, cut, **then** index — because every earlier step changes how many
there are.

| What a provider does | What happens |
|---|---|
| Returns them out of order | Sorted by time, then by text, so two in the same millisecond are **stable** |
| `end < start` (real engines, on silence) | Collapsed to zero-length at its start |
| A broken or missing timestamp | Becomes 0 rather than raising |
| One "segment" holding the whole meeting | **Split**, with the time divided in proportion to the characters |
| Numbers its own, with gaps | Indexes **assigned** contiguously from zero |
| Claims speaker labels and labels nothing | `has_speaker_labels` is false: claimed *and* evidenced |
| More than the ceiling | **Truncated**, and `was_truncated` says so |

Stable ordering matters more than it looks: a transcript that reordered
itself between two runs over the same audio would move every one of Stage
10's citations.

A long segment is **split rather than cut** because the words are there
and only the boundary is wrong. The time is divided in proportion — a
guess, and the honest kind: the alternative is every piece claiming the
whole span, so a citation into the third piece would play from the
beginning.

### D155 — Truncate provider output; refuse a person's edit

Every ceiling on *provider* output cuts and says so. Ninety minutes of
somebody's meeting is not worth losing because its last four minutes would
not fit.

A **person's** edit is the opposite: too long is refused, not split,
because silently splitting what somebody typed would renumber everything
after it and move every citation. Empty is refused too — hollowing out a
segment leaves a citation target with no evidence in it.

### D156 — The language hint has four values, and two of them say nothing

`en`, `sw`, `mixed`, `unknown`. Real meetings in Dar es Salaam are held in
both languages at once, and `mixed` asks the provider for **no** language,
because a multilingual model given none detects — where one told the wrong
language transcribes Kiswahili as confident nonsense English, which is the
worst available failure.

**The default is `unknown`, not `en`.** Defaulting to English would make
the common Kiswahili meeting the one that needs configuring, in a product
built for a market where that is the wrong way round.

The hint is a guess and `transcript.language` is the evidence. They are
allowed to disagree, and `tests/test_api_recordings.py` asserts that they
can.

### D157 — Transcription is explicit, and `cost_units` is minutes

`POST .../transcribe/` is the only thing that starts it; confirming an
upload does not, and a test holds that absence so a later stage cannot
quietly change it.

It matters more than it did for OCR. Transcription is billed **by the
minute** and ninety minutes of audio is ninety minutes of billing against
a product priced at TZS 5,000–10,000 a month (**R5**). So:

- **`cost_units` is minutes of audio**, rounded up, because a provider
  billing by the minute charges for a part minute and a count of jobs
  cannot tell a two-minute voice note from an eighty-minute board meeting.
- **The daily allowance is ten**, where OCR's is fifty, because a
  transcription is minutes of billing where a reading is seconds of CPU.
- **Asking twice is one job**, so a retrying client does not pay twice —
  and the handler checks for the *transcript* rather than the state, so a
  crash between the two writes does not produce a second bill either.

### D158 — The fifth seam, with the cloud provider deliberately absent

Shaped exactly like the four before it, because the point of a seam is
that the next one is recognisable. `local` is a `whisper`-compatible CLI —
the **Tesseract precedent exactly**: a system package, absent without
apology, answering `meetings.transcription.unavailable` rather than
pretending. Unlike OCR there is no zero-dependency path; a PDF's text
layer has no audio equivalent.

A **subprocess and not a library**, because the Python packages in that
family pull PyTorch — two gigabytes on a server whose entire point is that
`pip install -e .` needs nothing — and because a model that falls over
should take its own process with it.

The **parsing is not in the provider**: `segments.from_whisper` is a pure
function of a dict, which is why nineteen tests cover every malformed
payload a model can emit with no binary and no audio.

**No cloud provider is in the map**, deliberately rather than by omission.
A name this server accepted and could not honour would fail on somebody's
first meeting; a name it accepted and *did* honour by sending a meeting to
a third party nobody had assessed would be worse. `sends_file_offsite` is
on the Protocol for the day that changes.

### D159 — A transcript is stored in the clear, and that is R49

The same argument a note's body made (D128), reached from a different
direction: the feature's value is in reading and searching it, and a
database cannot search what it cannot read.

But it is a **bigger exposure than a note**, because unlike a note it
contains other people's words. That is written into `models.py`, into
`MEETINGS.md` §8 and into the risk register as **R49**, and the position
is explicit: if the assessment says it must be encrypted, **search over
transcripts is what gets dropped** — not the encryption.

Nothing in this stage searches a transcript, for a second reason as well:
searching one means deciding how a hit is shown, which means quoting
somebody else's words in a list.

---

## 4. Findings, and what was done about each

**`consent.given` read the integer `1` as consent.** `1 == True` in
Python, so `acknowledged in (True, "true")` was a membership test that
matched `1`. The module's own docstring said *"notably not `1`"* while the
code accepted it. Caught by `tests/test_meetings.py`, whose parametrised
list of not-consent includes `1` on purpose. Now an identity check on the
boolean and a string comparison, with the reasoning in the docstring.

**A JPEG could be uploaded as a meeting's audio.** The audio ticket
delegated the type check to `storage.provider().ticket()`, whose allow-list
is the **whole store's** — and the store legitimately holds scans and
PDFs. So `image/jpeg` sailed into a recording's audio slot and would have
reached the transcription provider. Caught by a parametrised test over five
types that are not audio. Fixed with `storage.audio_types()`, **derived**
from `MAX_BYTES` rather than a second copy of it, and a new refusal:
*"A recording has to be audio."*

That is the division the fix had to respect: *which types are audio* is
the storage seam's question, and *a recording holds audio* is `meetings`'.

**`consent_acknowledged` as a DRF `CharField` rejected a JSON `true`.**
The whole design is that `consent.given` decides, so the field had to pass
the value through untouched. `JSONField`, with a comment on why
`BooleanField` would have been a second hidden copy of the rule.

**Three refusal codes nothing raised.** `meetings.consent.not_a_time`,
`meetings.recording.title.too_long` and
`meetings.transcription.language.unsupported` were written into the
catalogue and never used — the first two because DRF's own field
validation covers them, the third because `LocalWhisper` lets its model
decide. Caught by `test_api_refusals.py`'s dead-key scan once that scan
was taught to read `backend/meetings/`. Removed, and the Protocol's
docstring now promises `TranscriptionUnavailable` rather than a code that
does not exist. *A dead key is worse than a missing one: it looks
translated, so the next person who wants that sentence writes a second
copy.*

**The dead-key scan did not read the new app.** It lists folders
explicitly, so a new one is invisible to it — which would have hidden
every genuinely-used `meetings.*` code as an orphan *and* hidden genuinely
dead ones among them. `backend/meetings` added.

**`character_count` was recalculated with a query that counted rows and
then summed them.** A leftover from a first draft, and wrong as well as
slow. Now adjusted by the difference the edit actually made, which this
request already knows.

**`updated_at=F("updated_at")` …** — no, that was Stage 8. This stage's
equivalent small wrongness was `queue.retry` in the idempotence test:
`retry` refuses a job that succeeded, so the test was asserting on an
exception rather than on idempotence. The handler is now called directly,
which is the actual scenario — *a worker re-claims a `running` row* — and
a second test covers a crash landing between the two writes.

**`LIFEPILOT_TRANSCRIPTION_PROVIDER` was only a `getattr` default.**
`monkeypatch.setattr` on Django's `LazySettings` could not undo an
attribute that had never existed, so thirty-one tests errored in teardown.
Declared in `settings.py` properly — along with
`LIFEPILOT_OCR_DAILY_LIMIT`, which had the same gap since Stage 3 — so
`BACKEND_SETUP.md`'s environment table has something to point at.

**CLAUDE.md listed `backend/organize/`, which does not exist.** The
Organize hub is the app's (`mobile/lib/features/organize/`). Corrected
while adding `backend/meetings/` to the same tree.

---

## 5. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2,206 passed**, 22 skipped |
| `manage.py check` | 0 issues |
| `manage.py makemigrations --check` | no changes pending |
| `flutter analyze` / `flutter test` | unchanged by this stage; last run 0 issues, 2,004 passed |
| Both languages, no dead keys | `test_api_refusals.py`, now reading `backend/meetings/` |
| Cross-account isolation | `test_isolation.py` — every new path classified, eight new tests |
| No content in logs | `TestWhatIsNeverWrittenDown` — no transcript, no title, no storage key, and no free-text audit column |
| Rule 3 (no framework in the rules) | `test_meetings.py` walks `backend/meetings/*.py` and fails on a Django import outside `models.py`, `transcribe.py` and `apps.py` |

Not run this stage: the PostgreSQL pass. The three new tables are Django's
runner's, not the engine's, so **no engine migration was written and
`SCHEMA_VERSION` is untouched** — which is why the dialect risk here is
lower than Stage 8's. It should still run before this ships; see §6.

---

## 6. Outstanding, and what it blocks

| | | |
|---|---|---|
| **R5** | Unit economics. This stage makes the cost *measurable* — `cost_units` in minutes — and does not answer it. No cloud provider is implemented | **Before Module C ships** |
| **R13** | Meeting-recording consent, for recording people who are not the user. The schema constraint and the server-side rules are built; the jurisdiction question is not | **Before Module C ships** |
| **R16** | Kiswahili long-form transcription quality is unvalidated, and the feature's value rests on it. Needs real meeting audio in both languages | **Before Stage 11 is worth building** |
| **R49** | *(new)* A transcript is stored in the clear and contains other people's words | §3, D159. Same assessment as R10 |
| **R10 / Q4** | The Tanzanian data-protection assessment, and hosting region. Audio leaving the phone is what Q4 was logged against | **Before Module C ships** |
| **PostgreSQL** | The new suites have not run on the second engine from this machine | Before shipping |
| **CI** | Still unverified from here — `gh` is not authenticated | Open |
| **R41, R42, R7, R36, R38, R46, R48** | Unchanged from Stage 8 | Open |

### What a reviewer should push on

- **The duration is still the client's figure.** Nothing in this install
  can decode audio, so the ninety-minute rule is enforced twice against a
  *declared* number. A client that lies about it gets a long recording
  transcribed, and the bill is the owner's. `storage.check_duration` is
  the single place that moves to a real measurement when a provider
  reports one — but today it is a cooperative client.
- **`MAX_RECORDINGS_PER_ACCOUNT` is the only count-based limit**, and
  storage quota is not charged for audio yet: `wallet/quota.py` counts
  document files. A 150 MB recording is not currently charged against
  anything but that count of 1,000.

---

## 7. Decision log additions

| # | Decision | Status | Note |
|---|---|---|---|
| D151 | Consent is a `NOT NULL` column; the server stamps it; no endpoint starts a recording | **Implemented** | §3 |
| D152 | `consent.given` is an identity check and a string comparison, never truthiness | **Implemented** | §3, §4 |
| D153 | The transcript is three tables, because Stage 10 cites segments | **Implemented** | §3 |
| D154 | Provider segments are normalised and never trusted | **Implemented** | §3 |
| D155 | Truncate provider output; refuse a person's over-long edit | **Implemented** | §3 |
| D156 | Four language hints; `mixed` and `unknown` tell the provider nothing; the default is `unknown` | **Implemented** | §3 |
| D157 | Transcription is explicit; `cost_units` is minutes of audio; ten a day | **Implemented** | §3 |
| D158 | The fifth seam, with no cloud provider in the map | **Implemented** | §3 |
| D159 | A transcript is stored in the clear; if that changes, search is what goes | **Implemented** | §3. Creates R49 |

---

## 8. Risk register additions

| # | Risk | Status |
|---|---|---|
| **R49** | *(new)* A transcript is the most sensitive text in this product — it contains other people's words — and is stored in the clear so it can be read and searched | **Open, and yours.** Belongs with R10 and R13 |
| **R50** | *(new)* The ninety-minute ceiling is enforced against a client-declared duration, because nothing in this install can decode audio. A lying client gets a long transcription at the owner's cost | Accepted for now; §6 |
| **R51** | *(new)* Recording audio is not charged against the storage quota, which counts document files only | Open — a Stage 10 or hardening fix |
| **R16** | Kiswahili long-form quality unvalidated | **Now the thing that decides whether Stage 11 is worth building** |

---

**Stage 9 is complete.** A meeting can be registered only by somebody who
has said everyone in the room was told, its audio goes to a private store
through the same ticket as everything else, and a ninety-one-minute file is
refused before a byte of it moves. Transcription happens because somebody
asked, costs a number the server records in minutes, and comes back as
segments with times and indexes that Stage 10 can cite and a person can
correct. Nothing crosses accounts, nothing reaches a log, and both
languages are complete.

**Stage 10 — the transcript's minutes, decisions, action items, approval
and export — starts on your instruction.** It is the stage where an AI
provider writes prose about somebody's meeting, so the rule it inherits
matters: *a provider may summarise segments it was given, and every
extracted item points at one.*

**R5, R13, R16 and R49 are all still open, and all four are now on the
path to shipping Module C rather than to building it.** The backend is
built; whether it may be pointed at a cloud engine, and whether a
Kiswahili meeting comes back usable, are not questions this stage could
answer.
