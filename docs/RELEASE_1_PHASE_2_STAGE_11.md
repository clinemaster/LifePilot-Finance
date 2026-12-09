# Release 1, Phase 2 — Stage 11: the app

**Status: complete.** Module C is finished: the backend of Stages 9 and 10
now has screens, and the three modules the directive asked for are all
reachable from the Organize hub.

What this stage added is 7,484 lines of Flutter under
`mobile/lib/features/meetings/` and 3,782 lines of tests beside it, plus
four small changes on the server that the app made necessary and one fix
to a design-system widget that the app's layout sweep found.

Two sentences carry the stage:

> **Nothing opens the microphone except the one path that asked for
> consent** — and an absence is held by a test that fails if a second
> caller appears, not by remembering.

> **The audio is never written to the phone.** A meeting holds other
> people's voices, so the bytes live between stopping and uploading and
> nowhere else.

---

## 1. The acceptance gate, met

| Gate | Where it is held |
|---|---|
| **A recording is visibly in progress at all times** | `test/meetings/recorder_test.dart` — the indicator is drawn from `CaptureState.isLive` and nothing else, and a table test walks all six states asserting that none of them holds the microphone while `isLive` is false. `paused` is deliberately **live**: the clock stops, the indicator does not. `meetings_screens_test.dart` then follows it onto the list screen, where it sits above the search field |
| **Nothing records without consent** | `architecture_test.dart` reads every Dart file in the app and fails unless `AudioRecorder.start` has **exactly one** caller; it also reads `consentGiven`'s own source for the guard that refuses unless the notice was shown. `tests/test_api_recordings.py` asserts the same thing from the Python side, so it fails for somebody who only runs `pytest` |
| **A transcript edit persists** | `meetings_screens_test.dart` — the row is replaced with **what came back**, not with what was typed, so a double space the server collapsed does not leave the screen disagreeing with the store. A refused edit leaves the field open |
| **Large text does not break the editor** | `layout_test.dart` — 87 cases: three phone sizes × three text scales × nine screens, plus both languages on the longest prose in the module. It found four real overflows (§4) |

Plus the two every stage in this phase carries:

| | |
|---|---|
| **Nothing crosses accounts** | unchanged on the server, and the app has no path that names another account; `api_meetings_repository_test.dart` drives the 403 and 404 answers so the screens are reviewed against them |
| **Both languages** | new keys in both ARBs, with `test/l10n/translations_test.dart` enforcing shape, placeholders, emptiness, dead keys and *Kiswahili that is a copy of the English* |

---

## 2. Files

### Added — `mobile/lib/features/meetings/`

| File | Lines | What it is |
|---|---|---|
| `domain/recording.dart` | 336 | `Recording`, its two summaries, `RecordingSource`, `AudioUploadState`, `TranscriptionState`, `RecordingPage` |
| `domain/transcript.dart` | 144 | `Transcript`, `TranscriptSegment` |
| `domain/minutes.dart` | 389 | `Minutes`, `MinutesItem`, their kinds and states, `ItemEdit`, `ExportFormat` |
| `domain/language_hint.dart` | 92 | the four hints, and which three are offered |
| `domain/audio_recorder.dart` | 187 | the seam: `AudioRecorder`, `RecorderStatus`, `RecorderBlocker`, `CapturedAudio`, `RecordFailed` |
| `domain/meetings_repository.dart` | 204 | the repository interface, `AudioTicket`, `MeetingsUnavailable`, and `MeetingCode` |
| `data/api_meetings_repository.dart` | 466 | translation only, eleven endpoints |
| `data/mock_meetings_repository.dart` | 982 | the server played locally, refusal codes included, with seven scenarios |
| `data/device_audio_recorder.dart` | 249 | the `record` plugin: AAC in m4a, 32 kbps, 16 kHz mono, **and the temp file deleted** |
| `data/fake_audio_recorder.dart` | 162 | a microphone a test can refuse, break, or leave silent |
| `presentation/providers/meetings_providers.dart` | 257 | the repository choice, the list, the seam's choice of recorder |
| `presentation/providers/recorder.dart` | 480 | `RecorderController` — the consent gate, the clock, the upload, the retry |
| `presentation/providers/transcript_editor.dart` | 225 | one segment at a time, polling while the job runs |
| `presentation/providers/minutes_review.dart` | 304 | draft, correct, approve |
| `presentation/screens/recordings_screen.dart` | 186 | the list, with the indicator above the search field |
| `presentation/screens/recorder_screen.dart` | 479 | the consent notice as a **state of the screen** |
| `presentation/screens/recording_detail_screen.dart` | 687 | one meeting: transcript, minutes, audio |
| `presentation/screens/transcript_screen.dart` | 418 | read and correct |
| `presentation/screens/minutes_screen.dart` | 633 | review and approve, the button at the bottom |
| `presentation/widgets/meeting_widgets.dart` | 456 | the tiles, chips, citation line, indicator |
| `presentation/widgets/export_sheet.dart` | 148 | the three formats, rendered and shown |

### Added — `mobile/test/meetings/`

`harness.dart` (301), `domain_test.dart` (500),
`mock_meetings_repository_test.dart` (896), `recorder_test.dart` (491),
`api_meetings_repository_test.dart` (526), `meetings_screens_test.dart`
(604), `layout_test.dart` (187), `architecture_test.dart` (277).

### Changed — the server

| File | Why |
|---|---|
| `backend/api/errors.py` | `detail()` now sends the refusal **code** beside the sentence. Additive; nothing that read `detail` notices |
| `src/lifepilot/refusals.py` | one new code, `meetings.minutes.none` (§4) |
| `backend/api/minutes_views.py` | the *nobody has asked* 404 answers with that code |
| `backend/api/recordings.py` | `minutes_summary` on the recording payload, prefetched, so a list row can say *approved* without a query per row |
| `tests/test_api_recordings.py` | 16 `TestTheAppAgreesWithTheServer` tests that read the Dart |

### Changed — the app, outside this module

| File | Why |
|---|---|
| `core/api/api_client.dart` | `getText` for the export, and `code` on the two refusal exceptions |
| `core/widgets/app_states.dart` | `EmptyState` scrolls when it cannot fit (§4). The notepad and the wallet share the fix |
| `core/router/{routes,app_router}.dart` | five routes |
| `core/design_system/tokens/app_icons.dart` | `record`, `meeting`, `transcript` |
| `features/organize/presentation/screens/organize_screen.dart` | the hub's third row |
| `l10n/app_{en,sw}.arb` | the module's strings, in both |
| `test/l10n/translations_test.dart` | the placeholder check now understands an ICU case body (§4) |
| `pubspec.yaml` | `record` |

---

## 3. Architectural decisions

### D172 — The microphone is its own seam, and `start` has exactly one caller

`SpeechService` already existed — it is the microphone a *transaction* is
dictated into. This is the one a meeting is recorded with. Two features,
two seams, and neither borrows the other's permission, because the consent
a dictation needs and the consent a room full of people needs are not the
same question.

The one-caller rule is the interesting half. The directive's prohibition on
covert recording is an **absence**, and an absence cannot be implemented —
only guarded. `architecture_test.dart` reads the whole app for
`AudioRecorder.start` and fails the build on a second caller, and
`tests/test_api_recordings.py` repeats it so it also fails for somebody who
never runs `flutter test`.

### D173 — Consent is a state of the screen, not a dialog's return value

`CaptureState.askingConsent` records nothing; the notice is drawn from that
state, and `consentGiven` is the only caller of `start`.

A dialog was the obvious shape and is the wrong one: a dialog can be
dismissed by a back gesture with its `await` never resolving, which is a
path where the microphone is open and nothing says so. A state cannot have
that path.

### D174 — The audio is never written to the phone

Decision D123 for a wallet scan; a stronger case here, because a recording
holds other people's voices. The plugin writes a temporary file,
`DeviceAudioRecorder` reads it into memory and **deletes it**, and
`architecture_test.dart` fails the build if anything in the module touches
`File`, `writeAsBytes` or a key-value store — the one exemption being the
recorder that deletes what it read.

The honest cost: a killed process loses an unuploaded recording. Which is
why the upload starts the moment capture stops rather than waiting for a
tap, and why a failed upload says *the recording is still here; closing the
app will lose it*.

### D175 — One output file, so `recording_part` was never built

D71 left a fallback open in case a platform could not pause and resume one
file. Both can. `recorder_test.dart` asserts the platform saw one `start`
and no `stop` across a pause, and the table stays unbuilt.

### D176 — A refusal carries its code, and `MeetingCode` is the only list in Dart

Everything in this product shows a refusal's sentence. Four of Module C's
need a different **screen**: *pending* means keep polling, *nothing* means
stop asking, *no transcript* offers a different button. The first version
of `ApiMeetingsRepository` told them apart by matching phrases from the
sentence **in both languages** — a second copy of the refusal catalogue
living in Dart, which is the one thing `CLAUDE.md` says no interface may
hold.

So `errors.detail` sends the code too, `MeetingCode` names the four in one
place, and `tests/test_api_recordings.py` reads that list against
`refusals.py` so a renamed code fails the build.

### D177 — *Nobody has asked* and *the engine found nothing* are two codes

`meetings.minutes.nothing` was answering both, with only the HTTP status to
tell them apart — and the app acts on the code. The first is an offer to
make and the second is not, so a client that could not distinguish them
either offered a button that lied or withheld one that was needed. The 404
now answers `meetings.minutes.none`.

### D178 — The elapsed clock is the one figure the app computes, and zero means nothing happened

The server has no decoder, so the phone is the only thing that knows how
long it recorded for (which is why `storage.check_duration` checks that
figure twice on the way in, and why **R50** exists). Everything else comes
down the wire computed, and `architecture_test.dart` fails the build for a
`-` or a `/` over `durationMs`, `startMs`, `endMs` or `byteSize` anywhere
above the repository, with four named exemptions that each say why.

A capture whose declared duration is zero is dropped **before** anything is
registered: no row, no error, no trace.

### D179 — Approval is at the bottom of what is being approved

No approve action in the app bar, and no path from draft to approved that
does not pass through the screen showing the items. Somebody has to scroll
past what they are signing.

And every item's citation is on screen — not behind a tap, not collapsed.
The citation is the only thing standing between an extracted action and an
unverifiable claim, and evidence one tap away is evidence most people never
check.

### D180 — A list row says *approved* without a query per row

`minutes_summary` rides on the recording payload, built from one
`prefetch_related("items")` per page. The alternative was a request per row
from the app, which is the same N+1 moved somewhere it cannot be measured.

### D181 — The mock plays the job row, not just the endpoint

A mock that reproduces a server rule is held to it by a test that reads
both sides. This stage found the shape of that which is easy to miss: the
server answers *nothing in this reads as a decision* because a **job row**
says a drafting job succeeded and wrote nothing. A mock that only knew
about rows and minutes offered *Draft the minutes* again the moment a draft
came back empty — the one thing that screen must never do, since the answer
will not change and the button would spend somebody's allowance to say so
twice.

### D182 — `EmptyState` scrolls when it cannot fit

A design-system change, made where the system holds the widget rather than
in the screen that found the fault, so the notepad and the wallet get it
too. See §4.

### D183 — No `==` on identity alone for anything held as provider state

`Recording`, `Minutes`, `MinutesItem` and `TranscriptSegment` had an
id-only `operator ==`, which is a natural thing to write and silently
wrong: Riverpod compares old state with new and notifies nobody when they
are equal, so a recording whose transcription had just finished compared
**equal** to its earlier self and the screen kept saying *Not transcribed*.
All four were removed, and the reason is written where the next person will
read it.

---

## 4. Findings, and what was done about each

### An id-only `operator ==` froze the screens

Tapping **Transcribe** left the provider holding `done` and the screen
drawing *Not transcribed*. Found by a screen test, not by looking. Removed
from all four models — D183.

### `EmptyState` overflowed on a small phone at large text

An 88-pixel circle, two blocks of centred prose and a button come to more
than a 320-wide phone has left over at 1.3× text once a screen has spent
height on a search field and a primary action. The widget was a bare
`Column`, so what somebody saw there was the yellow-and-black overflow
stripes. Now centred when it fits and scrollable when it does not.

This one is worth noting for a reason beyond itself: the wallet and the
notepad sweep the same three text scales and never caught it, because
neither puts an empty state on the screen with the least vertical room.
Shared widgets need the **worst** caller in the sweep, not a representative
one.

### Three overflows in Module C's own screens

| Where | What | Fix |
|---|---|---|
| the audio card on a meeting | *Audio saved · About 17 MB · Get a link* across 320 pixels at 2.0× — 58 pixels over | stacked at accessibility sizes, which is the answer the transcript segment had already reached |
| a transcript segment's header | timestamp, speaker and *Edited* as three unflexible `Text`s — 58 pixels over | the timestamp and speaker **wrap**; ellipsis was refused, since a half-printed speaker label is worse than a second line |
| a metadata pill | *Device recording* wider than its line at 2.0× — 18 pixels over | ellipsis, because a pill is metadata the screen says again in full further down |

### The layout sweep was failing on somebody else's screen

Twenty-one of the 87 cases were failing for a defect three screens away.
The app's initial route is the dashboard, it overflows at 1.3× text on a
narrow phone, and a test binding holds **one** pending exception at a time:
the dashboard's first was drained by the harness, its second only printed,
and its third — thrown while the navigation transition was still
relayouting it — surfaced later as though a meetings screen had overflowed.

The harness now boots at a comfortable size and 1.0× text and applies the
case's own size and scale **after** navigating, so every exception the
sweep sees was thrown by the screen it is sweeping. The dashboard's own
overflow is real and is **R54**: pre-existing, not Module C's, and not
fixed here.

### A test helper that dragged a text field

`find.byType(Scrollable).last` is the obvious way to reach the list on a
screen, and it is wrong: a `TextField` contains an `EditableText`, an
`EditableText` contains a `Scrollable`, and the recorder screen has a title
field — so every drag landed on a one-line text box, nothing moved, and the
row the test wanted was never built. The harness now takes the biggest
scrollable that scrolls vertically, scrolls **both** ways (a row can be
above the fold as easily as below it), and finishes with `ensureVisible`,
because *built* is not the same as *visible*: a lazy list builds a cache
extent past the bottom of the viewport, and `tap` on a row at y=789 of a
780-tall phone warns and misses rather than failing.

### The placeholder check called a correct translation a mistake

`=0{Draft}` is the first plural in this app whose case body is a single
word, and to a regular expression a single word in braces is a
placeholder. So the check read `Draft` as one, found `Rasimu` in its
place, and reported a perfectly correct translation as a mismatch. It now
blanks the braces around each plural or select case body first, which
leaves a real `{count}` inside a body still findable and a dropped one
still fatal.

Worth saying plainly: the test was wrong and the translation was right.
The suites in §*Other things worth knowing* of `CLAUDE.md` are the ones
where a failure is usually a real defect — *usually* is doing work in that
sentence, and this was the other case.

### A capture stopped inside the first second became an unretryable failure

The clock ticks once a second, so a recording stopped before the first tick
declared a duration of zero — which the server refuses, correctly. But the
row had already been registered by then, so the screen offered a **retry
that could never succeed** and left a recording behind with no audio.
Now dropped before anything is registered — D178.

The test for it had been passing for the wrong reason:
`CapturedAudio.isEmpty` is true whenever the *platform* reported no
duration, which is the normal case on a recorder that reports none at all,
so the guard it was part of had never been the guard anybody thought.

---

## 5. Acceptance checks

| Check | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test --exclude-tags golden` | **2,292 passing**, 288 of them this stage's |
| `pytest` | **2,437 passing**, 22 skipped |
| Both ARBs complete, no dead keys | `test/l10n/translations_test.dart` |
| The app agrees with the server | 16 tests in `tests/test_api_recordings.py`, reading the Dart for ceilings, hints, states, kinds, reading order, export formats, refusal codes, the default title, and the one-caller rule |
| Migrations | none this stage |

Module C's own Flutter suites: `domain_test.dart` 42,
`mock_meetings_repository_test.dart` 53, `recorder_test.dart` 32,
`api_meetings_repository_test.dart` 24, `meetings_screens_test.dart` 42,
`architecture_test.dart` 8, `layout_test.dart` 87.

---

## 6. Outstanding, and what it blocks

Nothing blocks Stage 12. What this stage leaves undone is listed in
`docs/MEETINGS.md` §18 and summarised here:

- **No audio playback.** *Get a link* produces the signed expiring URL and
  shows it. A player is a platform capability this stage did not add — R55.
- **An export cannot be saved.** The document is rendered and shown to
  copy; writing a file needs a path, a permission and a plugin — R56.
- **No screen uploads a recording made elsewhere.** `source: upload` exists
  on the model and the server accepts it.
- **Transcripts are not searched**, here or on the server.
- A sub-second capture is discarded **silently**. The elapsed clock never
  moved, so nothing on the screen is wrong, but nothing says *too short*
  either — R57.

### What a reviewer should push on

- **The consent notice's wording is a legal question, not a design one.**
  Four sentences in two languages are there; whether they are the right
  four in Tanzanian law is **R13**, still open and still the user's.
- **Kiswahili long-form quality** remains R16, and the cue lists are the
  part a Kiswahili speaker should read.
- The **dashboard** overflow (R54) is worth a stage of its own: it is the
  first screen in the app and the sweep for it does not exist.

---

## 7. Decision log additions

D172 — the microphone is its own seam, and `start` has exactly one caller.
D173 — consent is a state of the screen, not a dialog's return value.
D174 — the audio is never written to the phone.
D175 — one output file; `recording_part` was never built.
D176 — a refusal carries its code; `MeetingCode` is the only list in Dart.
D177 — *nobody has asked* and *the engine found nothing* are two codes.
D178 — the elapsed clock is the one figure the app computes; zero means
nothing happened.
D179 — approval is at the bottom of what is being approved.
D180 — a list row says *approved* without a query per row.
D181 — the mock plays the job row, not just the endpoint.
D182 — `EmptyState` scrolls when it cannot fit.
D183 — no `==` on identity alone for anything held as provider state.

---

## 8. Risk register additions

| | What | Why it is not fixed here |
|---|---|---|
| **R54** | The **dashboard** overflows at 1.3× and 2.0× text on phones 320–393 wide, in at least three of its sections | Pre-existing and outside Module C. It needs its own layout sweep, which no other module's harness can stand in for |
| **R55** | A recording cannot be played in the app | A player is a platform capability; the signed URL is offered instead |
| **R56** | An export cannot be saved or shared as a file | Needs a path, a permission and a plugin |
| **R57** | A capture shorter than a second is discarded silently | The clock shows 0:00, so nothing is *wrong*; a sentence would still be kinder |
| **R58** | An unuploaded recording is lost if the process dies | The deliberate cost of D174. Mitigated by starting the upload the moment capture stops |
