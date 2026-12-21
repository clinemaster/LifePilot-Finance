> **This is the pull-request description for Release 2 Phase N, kept for the record.** It is a summary written for a
> reviewer, and it is **not** the authority on anything: `docs/RELEASE_2_PHASE_N.md`
> is the design record, and the code is the authority over both. Where this
> file and the design record disagree, the design record is the one that was
> maintained.

# Smart Meeting Recorder in the app — Phase 2

`release-2/phase-n` → `release-2/phase-m`

Branched off Phase M, not `main`. **Review Phase M first** — this adds no
endpoint and no column, and every screen here talks to something that
branch built. A PR against `main` would carry L, M and N together.

Two commits, split because the first half is reviewable on its own:

```
5a3d99c  the recorder in the app — live, speakers, history   33 files, +2767
ced5d58  the layer beneath — domain, seam, both repositories  24 files, +2140
```

---

## What this is

Phase M left six endpoints and four columns with **nothing in the app able
to reach them**. This connects them.

The app's recorder was already 8,692 lines across five screens and both
repositories, so this is an extension of `features/meetings/` exactly as
Phase M was of `backend/meetings/`: no screen, repository or domain type
is duplicated.

| Phase M built | Phase N reaches it from |
|---|---|
| `POST/GET /recordings/{id}/live/` | `/recordings/live`, a new screen |
| `GET/PATCH /live/{id}/`, `POST .../finalise/` | `LiveTranscriptionController` |
| `GET/PUT /recordings/{id}/speakers/{label}/` | A sheet over the transcript |
| `GET /transcripts/{id}/segments/{index}/revisions/` | Tapping *edited* on a line |
| `description`, `ended_at`, `archived_at`, `status` | The recorder form and the detail screen |

Scoped by three decisions the owner made rather than by my guesses:
`dart:io` over a package, keep the live audio as well as the words, and
all of Phase M's surface rather than live transcription alone.

---

## What to look at, in order

### 1. `domain/transcription_stream.dart` — the seventh device seam

Shaped like the six before it: an interface, a device implementation, a
fake, and a `--dart-define` where the **absence** of the define selects
the device.

It is a seam for the reason all of them are — *a widget test must never
reach a device* — with one edge none of the others have: left unfaked it
would open a socket to a **paid** service and stream a microphone into it.
`test/core/seam_coverage_test.dart` reads the seams out of `lib/`, so this
one was covered the day it was written.

**`dart:io`'s `WebSocket` and no new dependency.** It can set the
`Authorization` header, which is what the provider wants and what the
protocols-list form only exists as a browser fallback for; a key in a
header is not in a sub-protocol list that intermediaries log. Same
reasoning as Phase M using stdlib `urllib` rather than adding `requests`.
The cost is no web support, which this app does not target, and the seam
is why that is one file's problem.

**It is not the microphone.** `AudioRecorder` is, and it has one caller of
`start` because the prohibition on covert recording is an *absence* that
needs guarding. `startStreaming` is new and has exactly one caller too —
`LiveTranscriptionController.consentGiven` — held by
`test/meetings/architecture_test.dart`.

**A frame is a revision, not an append.** The provider re-sends the tail
of the transcript as it settles, so `heardFrom` is a pure function of a
frame plus what came before it: settled tokens accumulate, provisional
ones are replaced wholesale. A consumer that treated each frame as new
text would print every word two or three times.

### 2. `providers/live_transcription.dart` — the order is the class

1. **Consent**, before anything.
2. **Register the meeting** — the row carries the consent stamp.
3. **Ask for a key.** This is where *live transcription is not set up* is
   found out, and it is found out **before the microphone opens**.
4. **Open the socket, then the microphone.** A microphone with nowhere to
   send audio is a recording nobody asked for.
5. On stop: finish, settle, **store the transcript**, then upload the
   audio.

The transcript goes first on the way out because it is the thing that
cannot be reconstructed — the words exist only on the device until the
finalise lands. The other order would risk a long upload failing and
taking the only copy of the meeting with it.

### 3. The consent notice, which says two things

Every recording in this product needs consent. This one also sends what is
said in the room to a service **outside the app**, and the person pressing
the button is the only one who can tell the room that. So the notice says
both, and the offsite sentence is the second line rather than small print.

### 4. Keeping the audio, and the ceiling that creates

The capture is tee'd: the socket gets each PCM chunk, a copy is kept and
uploaded as WAV — the same samples behind a 44-byte header, so no
re-encoding. One capture, two uses; no platform allows recording twice.

**The ceiling is lower than the product's**, and it is the one thing to
know before relying on this:

> PCM16 at 16 kHz mono is 32,000 bytes a second, so the store's 150 MB cap
> is about **78 minutes** — against the ninety D72 permits. Past it the
> transcript still completes and the audio is dropped, with the screen
> saying so.

Measured arithmetic, handled rather than hidden.

### 5. A way in, deliberately

A second button on the recordings screen, added **with** the route rather
than after it. Phase J shipped `/position/rates` tested, swept and
unreachable, and no gate caught it because every gate asks *is this screen
correct?* and none asks *can anybody get to it?*.

### 6. A status is the server's, except where it cannot be

`MeetingStatus` is read off the payload and **never computed** in an API
build — a second derivation could disagree with the one that ships.

The mock computes it, which is a deliberate second copy: a build with no
backend has no payload, and the default would draw every seeded meeting as
`completed`, including ones seeded mid-upload. Every screen would then be
reviewed against a state that cannot happen.

This project allows that for a mock and charges for it one way — *a mock
that reproduces a server rule is held to it by a test that reads both
sides.* `tests/test_app_meeting_status.py` is that test: the clauses,
their order, and the two facts that are columns rather than derivations.
It is honest about being weaker than running both over 432 inputs;
`tests/test_meeting_status.py` does the exhaustive half on the side that
ships.

### 7. Naming a voice is not identifying one

`limits.MAX_SPEAKER_LABEL` has refused voice matching since Stage 9 and
that is unchanged. The sheet says the boundary on the screen where it
matters: *this is you writing down who you know was speaking; nothing here
works out whose voice it is.* An alias is scoped to one meeting, which the
mock reproduces — a name that leaked between meetings would be exactly the
matching this product refuses to do.

---

## Seven gates fired, and every one was right

1. **`seam_coverage_test.dart`** — the new seam was not in the one list of
   fakes.
2. **`router_test.dart`** — the route was unclassified. Named as an errand
   over the shell.
3. **`sweep_coverage_test.dart`** — the screen was opened by no layout
   sweep. Three entries added, including the consent notice, which is the
   densest text in the feature.
4. **`screen_accessibility_test.dart`** — the destination was in neither
   table.
5. **`architecture_test.dart`** — *no time or size arithmetic above the
   repository* caught the fake inventing token timestamps. **Exempted with
   a reason**, not worked around: it plays the *provider*, so it is the
   source of those figures rather than a screen re-deriving one the server
   sent — the same exemption the mock repository has one line above.
6. **`translations_test.dart`** — twelve dead ARB keys. Nine were screens I
   had not finished wiring, and finishing them was the answer. **Four were
   dropped**, including `meetShowArchived`, which names a list filter the
   server does not have.
7. **`untranslated_literals_test.dart`** — three `noteFailure` labels read
   as English sentences. Skipped **by context**, like the `what:` log
   subject already was: `diagnostics.dart` *requires* a label to be a
   literal, so it is a log label by construction.

And nine recorder tests broke on the description field making the form
taller — **D391 again**, where a widget past a lazy `ListView`'s viewport
is absent from the tree rather than off screen. Fixed by scrolling to the
button, not by shortening a form the layout sweep measures at three widths
and three text scales and finds fits.

---

## Two things I got wrong

- **`CapturePhase` was `CaptureState`.** That name already existed in
  `presentation/providers/recorder.dart` as that screen's state machine —
  idle, asking for consent, paused, saving. Two types with one name in one
  feature is how somebody reads the wrong docstring. The analyzer found it
  before I did.
- **Dropping four ARB keys with `json.dumps(indent=2)` reformatted every
  placeholder block in both files** — 278 lines of diff for 16 lines of
  change. Rebuilt from HEAD's bytes, with an assertion that the content is
  identical to what the tests passed against. The diff is now 16 lines.

---

## Test results — actually executed

```
pytest                               3849 passed, 23 skipped   (+13)
flutter test --exclude-tags golden    4011 passed              (+51)
flutter analyze                       No issues found
```

New: `mobile/test/meetings/live_stream_test.dart` (20) and
`tests/test_app_meeting_status.py` (13).

**No test opens a socket**, structurally: every harness gets
`FakeTranscriptionStream` from `test/core/device_seams.dart`, and
`seam_coverage_test.dart` fails the build when one does not.

**Dependencies added: none.**

---

## What is not done

1. **Nothing has spoken to the real provider**, from either side. Phase M
   said this of the server; the socket code has never opened one either.
2. **Archiving marks but does not hide.** A filed meeting gets a chip and
   stays in the list, because `GET /recordings/` has no filter for it. A
   client-side filter would be wrong under pagination, so the honest
   options were a server parameter — backend work this phase was not
   scoped for — or saying so. This says so.
3. **No live-session history screen.** `GET /recordings/{id}/live/` is
   implemented in both repositories and nothing calls it, so an owner
   cannot see what a past session cost. The clearest next thing.
4. **The 78-minute audio ceiling** — above. The transcript is unaffected.
5. **No pause for a live meeting.** The recorder has pause and resume; a
   stream does not, because the provider's session is a continuous
   connection and a paused one is still billed. Stopping and starting
   again makes two meetings — possibly the wrong answer, at least an
   honest one.
6. **The live screen shows labels, not names.** Aliases are a property of
   a stored transcript and there is not one yet while words are arriving.
7. **Re-transcribing a live meeting is possible and untested.** The audio
   is uploaded, so `POST .../transcribe/` would work and would replace a
   live transcript with an uploaded one. Nothing stops it and nothing
   tests it.
8. **Kiswahili quality is still unmeasured** (R16) — inherited from Phase
   M and not something an app change can close.

`docs/RELEASE_2_PHASE_N.md` is the full design record;
`docs/MEETINGS.md` §20 is the feature view.
