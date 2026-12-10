# Release 1, Phase 2 — Stage 19: you can listen to your own meeting

**Status: complete.** The oldest open gap in Module C.

> A meeting could be recorded, uploaded, transcribed, **corrected word by
> word** and approved — without anybody ever hearing it.

That is risk **R55**, open since Stage 11, where the reason was recorded
as:

> *"A player is a platform capability; the signed URL is offered
> instead."*

What the app actually offered was the signed URL **in a dialogue**, for
somebody to copy into a browser. And the reason describes a cost rather
than an obstacle: this app already had four platform seams, one of them
for the microphone.

The third stage in a row where re-reading a deferral's own reason was the
work. R50's said *"the day a provider reports one"*; R62's said *"it would
be unreadable to the person it is for"*; this one said *"a player is a
platform capability"*. All three were true sentences that had stopped
being reasons.

---

## 1. Why it is not a nice-to-have

The directive asks for an **editable timestamped transcript** and a
**review-and-approve** step. Correcting a word a machine misheard, and
then signing your name under the result, is guesswork unless you can hear
the moment it came from.

Every segment has carried `startMs` since Stage 9. This is the stage that
makes that number worth something.

It also answers a question that had no answer in the app at all: **did it
actually record?** R58 says an unuploaded capture can be lost, and the
first thing anybody wants after a ninety-minute meeting is thirty seconds
of it back — before paying to transcribe it.

---

## 2. The fifth seam

`AudioPlayer`, with `DeviceAudioPlayer` over `just_audio` and
`FakeAudioPlayer` for tests and mock builds — the same shape as
`SpeechService`, `DocumentPicker`, `DeviceNotifier` and `AudioRecorder`,
and chosen the same way (`--dart-define=AUDIO_PLAYER=fake`).

**A mock build uses the fake**, which is the opposite of the recorder's
default and deliberately so: a mock build has no server, so the link a
mock repository hands back names nothing.

### The one new dependency

`just_audio ^0.10.6`, the first added since `record` in Stage 11. §1 of
the directive asks for the justification, so: playing an MP4-contained
AAC stream over HTTPS with a **seekable position** is the platform's media
stack (ExoPlayer, AVPlayer), reachable only through a plugin — the same
argument the microphone needed. It exposes the three things this feature
uses and nothing it does not: a position stream, a seek in milliseconds,
and a duration the decoder measured.

Nothing was replaced. `record` still captures; this plays.

---

## 3. Three decisions a user can feel

### Nothing is fetched until somebody taps

`PlaybackController.open` remembers which recording a screen is showing
and **makes no request**. Opening a transcript does not start streaming
ninety minutes of audio on somebody's mobile data, which is the listening
side of the recorder's own rule that audio moves from a tap.

### The timestamp is the play control

Tapping `0:04` plays from there. A transcript is forty rows of somebody's
own words, and forty play buttons is exactly the overcrowding §4 asks us
to avoid — while a time already *means* "this moment".

The card's own tap still opens the editor, so the two affordances do not
compete: a precise tap on the time plays, anywhere else corrects. Because
a timestamp does not look like a button, the bar says *"Tap a line to hear
it"* — on the transcript only, where there are lines to tap.

### An expired link is replaced once, silently

`audioUrl` is a five-minute capability and a meeting runs ninety, so being
refused part way through is the **ordinary** case. A refusal that reads
*expired* is retried once with a fresh link and the user is told nothing,
because nothing went wrong from where they sit.

Twice is a different answer. And *try again* is offered only where it
would do something — audio the server does not have, or a codec this phone
cannot open, will not arrive by asking again. That is backend Stage 18's
rule on this side of the wire.

---

## 4. The acceptance gate

`test/meetings/playback_test.dart`, 16 cases. Three are gates rather than
cases:

| Gate | What it holds |
|---|---|
| **`nothing is fetched until somebody taps`** | The fake records every URL it was handed, and after opening the screen that list is empty |
| **`an expired link is replaced without the user hearing about it`** | Two links fetched, one failure swallowed, playing, and no sentence on screen |
| **`try again is only offered when it would work`** | `notStored` and `unsupported` fetch once and offer nothing; `linkExpired` and `unreachable` offer, and taking the offer plays |

The rest are the ordinary states nobody can produce on a device on demand:
a pause, a replay from the end, a tap on a timestamp, the line being
spoken, the editor still opening, a codec refusal, a dropped connection,
and the whole thing in Kiswahili.

`segmentAt` — which line the playhead is inside — is tested as
**arithmetic**, with its boundaries, because that is what it is.

---

## 5. Files

| File | What |
|---|---|
| `domain/audio_player.dart` | **new** — the seam, `Playhead`, and the blockers |
| `data/device_audio_player.dart` | **new** — `just_audio`, translating events and errors and nothing else |
| `data/fake_audio_player.dart` | **new** — a player that makes no sound and a clock a test can advance by hand |
| `presentation/providers/playback.dart` | **new** — the controller, the expiry retry, and `segmentAt` |
| `presentation/widgets/player_bar.dart` | **new** — one button, one clock, one scrubber |
| `screens/transcript_screen.dart` | the bar above the list; the timestamp plays; the spoken line is marked |
| `screens/recording_detail_screen.dart` | the bar, for *did it record?* |
| `providers/meetings_providers.dart` | `audioPlayerProvider`, `AUDIO_PLAYER` |
| `l10n/app_{en,sw}.arb` | ten strings, both languages |
| `test/meetings/{playback_test,harness}.dart` | the suite, and the fake on the harness |
| `pubspec.yaml` | `just_audio` |
| `CLAUDE.md`, `docs/MEETINGS.md` | the fifth seam, and §17c |

**No backend change.** `audioUrl` has been on the repository since Stage
11 and the endpoint since Stage 9; what was missing was something to play
what they hand back.

---

## 6. Architectural decisions

### D232 — Playback is a seam, like every other device capability

The fifth, and by now the pattern is the argument: a plugin cannot run in
`flutter test`, so everything worth testing is what the app *does* with
what it was handed. The fake is what makes a dropped connection, an
expired capability and a codec refusal reachable from a widget test.

### D233 — It plays from a URL, never from a file

Decision **D174** keeps a meeting's audio off the device, because a
recording holds other people's voices. The source here is the server's
signed link, so nothing in the feature opens or writes a file and
`architecture_test.dart` still enforces that by reading the source.

The limit this leaves is real: what a platform player buffers while
streaming is outside the app's reach (**R71**).

### D234 — The clock on screen is the player's, not the server's

`Recording.durationMs` is the server's figure, measured from the
container since backend Stage 16. The scrubber is drawn from whatever the
platform decoder reports instead, and the two are deliberately not
reconciled: a scrubber that disagrees with the audio under it is worse
than one that disagrees with a label.

### D235 — The spoken line is marked, and nothing scrolls itself

Marked on the **time**, not behind the words: a highlight under text
somebody is about to edit makes it harder to read, and this screen is for
editing. And no auto-scroll, because a list that moves itself takes the
screen away from the person using it.

---

## 7. Findings

### `AppCard.semanticLabel` must not be used on a card with controls

The obvious way to name the bar for a screen reader was
`AppCard(semanticLabel: …)`, which the design system offers and which sets
**`excludeSemantics: true`** — correct for a summary card read as one
sentence instead of a dozen fragments, and wrong here: it would have
announced *"Listen to the recording"* and offered no way to do it.

The replacement needed a second correction. A plain
`Semantics(container: true, label: …)` **merges** its descendants, so the
play button was still not separately reachable — the same defect by
another route, and the test caught it by looking for a node labelled
*Play* and finding none. `explicitChildNodes: true` is what makes a named
group whose controls remain controls.

Worth knowing beyond this card: a semantic label that hides what it
describes is the accessibility equivalent of a test that cannot fail.

### A guessed breakpoint was 11 pixels wrong

The first player bar used a `LayoutBuilder` and moved the scrubber to its
own line below 260 logical pixels of room. The meetings layout sweep
failed six cases: available width was never the problem — **the clock
grows with the text scale**, and the threshold was a guess.

There is no threshold now. The button is the only child that cannot
shrink and everything else lives in the `Expanded` beside it, which cannot
overflow at any scale. That is the fifth time this sweep has caught an
unflexible `Row`, and the first time the fix was *remove the arithmetic*
rather than add some.

### `dart format` is not safe to run in this repo

Running it over `lib/features/meetings` and `test/meetings` reformatted
**22 files**, most of them untouched by this stage: the committed style
came from a different Dart SDK, and `CLAUDE.md` is explicit that *there is
no linter or formatter configured*. Every hunk it produced in a file this
stage did not edit was reverted, and the five it produced inside files
this stage did edit were put back by hand, so the diff is the stage and
nothing else.

Worth knowing before the next person reaches for it: format the files you
wrote, never a directory. And the real decision underneath — whether to
adopt a formatter and reformat everything once, deliberately, in its own
commit — is a project question rather than something to do by accident in
the middle of a feature.

### R65 does not reproduce

Before choosing this stage I tried to reproduce **R65** — *a full Flutter
run with default concurrency can lose a whole test file to a dying
isolate* — and could not: `flutter test --exclude-tags golden` passed at
default concurrency, 2344 tests in 6m23s. One green run does not disprove
a flake, so it stays open with that noted rather than closed.

### The suite's own idioms were the cost of the stage

Three of the four debugging rounds were not about playback at all: a lazy
list had not **built** the bar below the fold (so `ensureVisible` threw on
an element that did not exist — the harness's own `scrollTo` exists for
exactly this), the segment editor is an `EditableText` and not a
`TextField`, and the mock only holds a transcript once one has been asked
for.

All three are written into the new file's comments, because the next
person writing a meetings widget test will meet all three.

---

## 8. Acceptance checks

| Check | Result |
|---|---|
| `flutter analyze` | **0 issues** |
| `flutter test --exclude-tags golden` | **2360 passed** (2344 before this stage) |
| `pytest` | **2605 passed, 22 skipped** — unchanged, and nothing in `backend/`, `src/` or `tests/` was touched |
| Layout sweep | 3 sizes × 3 text scales × 2 languages, including the new bar |
| Both languages | ten new strings, no dead keys, `l10n_missing.json` empty |
| Migrations | none |
| The no-file rule | `architecture_test.dart` green: nothing in the module touches `File` |
| The diff | additive in every existing file: no formatter churn, no reflowed lines this stage did not write |

**Not verified on a device.** `flutter test` cannot load a platform
plugin, so `DeviceAudioPlayer` is exercised only by the analyzer — the
same position `DeviceAudioRecorder` has been in since Stage 11, and the
reason the seam exists. The first run on a phone is where its error
mapping gets its real test.

---

## 9. Outstanding

- **A platform player's buffering is outside the app's reach** (**R71**).
- **No speed control, no skip-back, no waveform.** Deliberate: §4 asks for
  screens that are not overcrowded, and this one sits above a transcript
  somebody is reading.
- **The old link dialogue is still there**, because saving the audio as a
  file is a different thing from hearing it (R56's shape).
- **R65** stays open, not reproduced.

---

## 10. Decision log additions

D232 — playback is a seam, like every other device capability.
D233 — it plays from a URL, never from a file.
D234 — the clock on screen is the player's, not the server's.
D235 — the spoken line is marked, and nothing scrolls itself.

---

## 11. Risk register

### Closed

**R55** — a recording can be played in the app, from the recording's own
screen and from its transcript, where tapping a line's time plays that
moment.

### Added

| | What | Why it is not fixed here |
|---|---|---|
| **R71** | What a platform player caches or buffers while streaming is the platform's business, and decision D174 — *a meeting's audio is not written to this device* — can only be enforced over code this app owns | Controlling it means configuring the platform's media stack per platform, which is a plugin-level concern this seam deliberately does not reach into. Named rather than implied by silence: the app writes no file, and the player may |
