# Phase 2 completion report — global voice input and the recorder

> §12's report. `docs/SPEECH_ENGINE.md` is the feature view (its §12 is the
> app half added by this phase) and `docs/SPEECH_PHASE_1_ASSESSMENT.md` is
> the architecture assessment the backend half was built from. Measured on
> 2026-12-26.

**Phase 3 has not been started.** §12's last line, honoured.

---

## 1. What was already there, and what this phase added

§2 asks for an investigation first, and it found the same shape Phase 1 did:
the recorder half of this directive is **largely built**. Release 2 Phases
M, N and P gave the Smart Meeting Recorder live transcription, consent, a
language hint, pause and resume, speaker labels, an upload queue, a sealed
local vault and a connection status. §6's list is nine items and eight of
them shipped before this phase.

So Phase 2's work divides unevenly, and the report says so rather than
implying parity:

| §6's item | State |
|---|---|
| Create a meeting, confirm consent, pick a language, start, stop, review | shipped (Phase N) |
| Live transcript, speaker labels, transcription/network/recording status | shipped (Phase N, P) |
| Pause and resume | shipped (Phase P) |
| Recording survives transcription failure | shipped (Phase P's vault and queue) |
| **Audio level** | **added here** |

Global voice input, by contrast, did not exist in the form §3 describes.
What existed was the *spoken-entry* flow — three screens that dictate a
whole transaction, budget or goal through the **device's** recogniser and
hand the sentence to an extractor. That is §5's "structured voice-command
parser … already implemented", and it is untouched.

## 2. Screens modified

Eight, each by one line per field plus an import:

| Screen | Fields given a microphone |
|---|---|
| `transaction_form_screen.dart` | description, paid to / received from, notes |
| `note_editor_screen.dart` | title, body |
| `goal_form_screen.dart` | name, note |
| `budget_form_screen.dart` | note |
| `recurring_form_screen.dart` | name, note |
| `recorder_screen.dart` | meeting title, description |
| `assistant_screen.dart` | the question |
| `preferences_screen.dart` | — (the app-level language setting) |

Plus `settings_screen.dart`, which gains the review switch for *speaking is
not set up on this server*, and `live_transcription_screen.dart`, which
gains the audio level.

**What deliberately has no microphone**, which §3 asks for as plainly as it
asks for the rest: every `AmountField`, every `DateField`, every dropdown
and chip picker, the repeating entry's interval, the wallet's document
number and issuing authority, a profile name, a category name and a tag.
Dictating "two hundred and fifty thousand" is worse than the number pad, and
a NIDA number read aloud is a transcription error with somebody's identity
attached. `test/voice/dictation_field_test.dart` asserts the absence on the
amount field, so the next person to add one helpfully has to argue with a
test.

## 3. The component

`features/voice/presentation/widgets/dictation_sheet.dart` — one sheet and
one button:

- **`DictationButton`** goes in `AppTextField`'s `suffix` slot. It is
  **absent** rather than disabled where the server has no engine: a disabled
  microphone invites a tap that explains nothing, and a field without one is
  simply a field. One `FutureProvider` answers for every field, so twenty
  microphones cost one request.
- **`DictationSheet`** is §3's nine operations: start, pause, resume, stop,
  cancel, clear, add, replace, and the review-and-edit step between hearing
  and inserting. It returns the text; joining is the caller's, which is why
  `joinDictation` is a function and not a method on the state.

§3's prohibitions are structural rather than remembered:

- **Nothing is erased on start.** The field's text is passed *into* the
  sheet, never reached for, and the default is append. *Replace* appears
  only once there is a transcript and carries a line saying what it does.
- **The listening indicator is drawn from `phase.isCapturing` and nothing
  else**, so a blocked microphone cannot show one however a screen is wired.
  `dictation_test.dart` asserts that of every phase.
- **Provisional words are never inserted.** They are drawn outside the
  editable field, faintly, with a line saying they are still being checked —
  and `DictationState.text` excludes them.

## 4. Language support

`en`, `sw` and automatic, from the four hints the server takes
(`unknown` is what *automatic* sends — omitting the hint is how an engine
is told to detect rather than assume).

- **An application-level preference**, in Profile & settings → Preferences,
  stored in `KeyValueStore` and defaulting to automatic.
- **A per-session override** in the sheet, which *starts* from the
  preference and does not write to it: correcting one misheard sentence
  must not quietly re-aim every future dictation.
- **What was heard is shown beside what was asked for**, with a line saying
  what to do if it is wrong — §4 asks for the correction, not only the
  indication.
- The language cannot be changed mid-sentence, because the engine was told
  which to listen for when the socket opened.

Nothing is translated: the text that lands in the field is the language it
was spoken in.

## 5. Offline and interruptions

For **meetings**, §8's requirements were met by Phase P and are untouched:
the audio is sealed into the on-device vault, the upload queue retries, and
the local copy is kept until the server confirms.

For **dictation**, §8 asks for one thing — *clearly explain when live
transcription cannot continue offline* — and that is what it does:
`dictateOffline` says speaking needs a connection and that the user can type
it instead. Nothing captured is discarded silently: a stream that drops and
a server that cannot be reached both leave the words on screen and
insertable, which `dictation_controller_test.dart` holds.

## 6. Dependencies added

**None.** The socket is `dart:io`'s `WebSocket` through the existing
`TranscriptionStream` seam, the microphone is the existing `AudioRecorder`,
and the state is Riverpod as everywhere else.

## 7. Files created and modified

**Created** (7 source, 3 test, 1 doc):

```
lib/features/voice/domain/dictation.dart            state, phases, joining
lib/features/voice/domain/speech_session.dart       the server's models
lib/features/voice/domain/speech_repository.dart    four requests
lib/features/voice/data/api_speech_repository.dart
lib/features/voice/data/mock_speech_repository.dart
lib/features/voice/presentation/providers/dictation.dart
lib/features/voice/presentation/widgets/dictation_sheet.dart
test/voice/dictation_test.dart                      19 cases, no database
test/voice/dictation_controller_test.dart           17 cases, through providers
test/voice/dictation_field_test.dart                4 cases, on a real form
```

**Modified**: the eight screens above, `voice_providers.dart` (three new
providers), `voice_language.dart` (`speechHint`), `settings_store.dart`,
`live.dart` (`LiveStream.fromPayload`, promoted so two endpoints share one
reader), `api_meetings_repository.dart` (delegates to it),
`live_transcription.dart` (the level), both ARBs (32 keys), and **one** gate
table: `seam_coverage_test.dart`'s `ownContainer`, which is where a test that
builds its own container says so and why.

## 8. Test results

```
flutter analyze                      No issues found
flutter test --exclude-tags golden   4131 passed          (14m 56s)
pytest                               4123 passed, 23 skipped
```

The backend is untouched by this phase; `pytest` is reported because §11
asks for it and because a green backend is what the app's contract tests are
checked against.

§11's list, each to a test: the component (19), Riverpod state (17),
reconciliation (the first file's middle group), English and Kiswahili and
automatic configuration, microphone permission (`blocked`, not `failed`),
form integration (4, on the real transaction form), meeting recording and
speaker labels and network interruption and offline recording and upload
retry (Phase N and P's suites, unchanged and still passing), and the
existing 4,100 as the regression.

**Four defects were found by these tests and fixed**, three of them in code
I had just written and one older:

- **`Ref` touched inside `onDispose`.** Riverpod forbids it, the microphone
  still has to be closed on teardown, and `SpokenEntryController` records
  both facts eight lines away. Every case in the controller suite failed
  until the recorder was held rather than read.
- **`_release` deadlocked `stop()`.** It is reachable from three places and
  two can run at once; awaiting the platform's discard left the sheet on
  *Finishing…* for ever with the transcript already in hand. The discard is
  now let go of — somebody's words must not wait on a microphone handle —
  and a re-entry guard makes the second call a no-op. Found by the widget
  test; invisible to the unit tests, which stop a session nothing else is
  tearing down.
- **Three dead ARB keys and a mock that took `readsFail` without asking
  it.** Both caught by gates that exist for exactly that, and both were the
  shape those gates describe: a string that looks translated and a switch
  that looks wired.
- **The live meeting had no audio level** — `RecordingIndicator` has taken
  one since Stage 11 and the live screen was passing none, so a live meeting
  drew a steady dot whether the room was talking or silent.

## 9. Known limitations

- **A widget test cannot settle the stop step.** `FakeTranscriptionStream`'s
  `close()` does not complete under a widget test's fake clock — measured:
  twenty pumped frames left the sheet mid-finish with the words already in
  hand — so `dictation_field_test.dart` runs that one step inside
  `tester.runAsync`. Phase R's lesson in a new shape, and the reason it is
  written down here rather than worked around quietly.
- **Nothing has spoken to the real socket from a field.** The seams are
  faked in every test and the mock repository hands out a credential that is
  not one. What is unproven is the same thing Phase 1 left unproven — that a
  real client opens a real stream with the config this server builds — and
  it needs a key, a device and somebody talking.
- **The recorder still uses `meetings.LiveSession`.** Phase 1's overlap is
  not closed by this phase: §6's instruction was to integrate the shared
  engine into the recorder, and what was integrated is the **engine's
  client-side seams** (which the recorder already shared) rather than its
  session table. Converging those remains Phase 1's §10 item, and it is a
  backend-and-app change rather than an app one.
- **`features/voice` imports `features/meetings`** for the two device seams
  and the `LiveStream` model. One direction, no cycle, and the honest fix is
  to move `AudioRecorder` and `TranscriptionStream` to `core/` the way
  `LinkOpener` moved when a second feature needed it — deferred because
  `TranscriptSegment` would have to move with them, which is a wider change
  than this phase's UI work wanted to carry.
- **No waveform**, only a level. §6 asks for "audio level **or** waveform";
  a waveform needs a buffer of samples the seam does not expose.
- **Dictation keeps no audio at all**, by design (D123's posture, and a
  dictation genuinely does not need the bytes) — so there is nothing to
  queue and nothing to retry if the words fail to store. The words
  themselves are kept on screen, which is what §8 asks for.
