# Release 2 Phase N — the Smart Meeting Recorder in the app

Phase 2 of the Smart Meeting Recorder directive: the Flutter side of what
Phase M built on the server. `docs/RELEASE_2_PHASE_M.md` is the backend
record and should be read first — this phase adds no endpoint and no
column.

---

## 1. What this phase is, and the three decisions behind it

Phase M left six endpoints and four columns with nothing in the app able
to reach them. This connects them, and it was scoped by three decisions
the owner made rather than by my guesses:

| Question | Answer | Consequence |
|---|---|---|
| How does the app open the socket? | **`dart:io` `WebSocket`** | No new dependency; the `Authorization` header works; no web support |
| Does a live meeting keep its audio? | **Yes, upload it too** | Playback and re-transcription survive; a byte ceiling appears |
| How much of Phase M's surface? | **All of it** | Live, speakers, history, and the four meeting fields |

The app's recorder was already 8,692 lines across five screens and both
repositories. This is an extension of `features/meetings/`, as Phase M was
of `backend/meetings/`: no screen, repository or domain type was
duplicated.

---

## 2. Live transcription, and the seventh device seam

`TranscriptionStream` is the seventh seam in the shape the six before it
established: an interface, a device implementation, a fake, and a
`--dart-define` where the **absence** of the define selects the device.

It is a seam for the reason all of them are — *a widget test must never
reach a device* — with one edge none of the others have: left unfaked, it
would open a socket to a **paid** service and stream a microphone into it.
`test/core/seam_coverage_test.dart` reads the seams out of `lib/`, so this
one was covered by that gate the day it was written rather than the day
somebody remembered it.

### Why `dart:io` and not a package

- It can set the **`Authorization` header**, which is what the provider
  wants. The protocols-list form exists as a fallback for browsers that
  cannot set headers, and a key in a header is not in a sub-protocol list
  that intermediaries log.
- No dependency added to a `pubspec.yaml` that is deliberately lean — the
  same reasoning as Phase M using stdlib `urllib` rather than `requests`.
- The cost is **no web support**, which this app does not target. The seam
  is why that is one file's problem rather than the feature's.

### It is not the microphone

`AudioRecorder` is, and it has exactly one caller of `start` because the
directive's prohibition on covert recording is an *absence* that needs
guarding. Phase N adds `startStreaming` to that same interface and it has
exactly one caller too — `LiveTranscriptionController.consentGiven` —
held by `test/meetings/architecture_test.dart`.

### A frame is a revision, not an append

The provider re-sends the tail of the transcript as it settles, so
`heardFrom` is a pure function of a frame plus what came before it.
Settled tokens accumulate; provisional ones are replaced wholesale on
every frame. A consumer that treated each frame as new text would print
every word two or three times.

**Grouping tokens into lines happens twice, deliberately.** In the app so
something can be drawn while somebody is talking, and on the server —
which is the authority, because it assigns the indexes everything else
addresses a segment by. What gets **stored** is always the server's
reading of the raw tokens. If the two disagree about where a sentence
breaks, the stored one is right and the preview was only ever a preview.

### The order of operations is the whole controller

1. **Consent**, before anything.
2. **Register the meeting** — the row carries the consent stamp.
3. **Ask for a key.** This is where *live transcription is not set up* is
   found out, and it is found out **before the microphone opens**, so
   somebody who cannot use the feature is told rather than recorded
   pointlessly.
4. **Open the socket, then the microphone.** In that order: a microphone
   open with nowhere to send the audio is a recording nobody asked for.
5. On stop: finish, settle, **finalise the transcript**, then upload the
   audio.

The transcript goes first on the way out because it is the thing that
cannot be reconstructed — the words exist only on the device until the
finalise lands. Uploading first would risk a long upload failing and
taking the only copy of the meeting with it.

---

## 3. Keeping the audio, and the ceiling that creates

The owner chose to keep it, so `startStreaming` tees the capture: the
caller gets every PCM chunk to send onward, and a copy is kept so the
meeting can also have playback. One capture, two uses — no platform
allows recording twice.

The bytes go up as **WAV**, which is the same samples behind a 44-byte
header, so the upload costs no re-encoding. `wavFromPcm` is written here
rather than taken from a package because it is forty-four bytes of
arithmetic with a specification.

**And there is a ceiling lower than the product's, which is the one thing
to know before relying on this:**

> PCM16 at 16 kHz mono is 32,000 bytes a second, so the store's 150 MB cap
> is about **78 minutes** — where D72 permits ninety. Past that the
> transcript still completes and the audio is dropped, with the screen
> saying so.

That is measured arithmetic, not a guess, and it is handled rather than
hidden: `pcmCeilingBytes` stops the keeping and keeps the streaming, so
the words still arrive. `liveAudioFailed` is the sentence.

---

## 4. A status is the server's, except where it cannot be

`MeetingStatus` is read off `status` on the payload and the app does
**not** compute it. A second derivation could disagree with the one that
ships, and the one on screen would be the wrong one.

The mock computes it, which is a deliberate second copy — a build with no
backend has no payload, and leaving it at the default would draw every
seeded meeting as `completed`, including the ones seeded mid-upload. Every
screen would then be reviewed against a state that cannot happen.

This project allows that for a mock and charges for it one way: *a mock
that reproduces a server rule is held to it by a test that reads both
sides.* `tests/test_app_meeting_status.py` is that test — it walks the
Dart method and checks the clauses, their order, and the two facts that
are columns on both sides. It is honest about being weaker than running
both over 432 inputs: `tests/test_meeting_status.py` does the exhaustive
half on the side that ships. What this catches is somebody editing one of
the two and not the other, which is the failure that actually happens.

---

## 5. `CapturePhase`, not `CaptureState`

`CaptureState` already existed in `presentation/providers/recorder.dart`
and is a different thing: the recorder screen's own state machine — idle,
asking for consent, paused, saving — which lives as long as a screen does.
Phase N's is three values in a column.

Two types with one name in one feature is how somebody eventually reads
the wrong docstring. The analyzer found the collision before I did.

---

## 6. Naming a voice is not identifying one

`SpeakerVoice.shown` is the one place the fallback lives — the owner's
name where there is one, the provider's label otherwise — because three
screens ask the same question and a fallback written three times
eventually differs.

The sheet says the boundary out loud, on the screen where it matters:
*this is you writing down who you know was speaking; nothing here works
out whose voice it is.* An alias is scoped to one meeting, which is the
server's rule and the one worth reproducing in the mock — a name that
leaked between meetings would be the voice matching this product refuses
to do.

---

## 7. What the gates caught

Seven fired, and every one of them was right.

1. **`seam_coverage_test.dart`** — the new seam was not in the one list of
   fakes. Added, which is the point of that gate existing.
2. **`router_test.dart`** — the route was unclassified. Named as an errand
   over the shell, like the recorder beside it.
3. **`sweep_coverage_test.dart`** — the screen was opened by no layout
   sweep. Three entries added to `test/meetings/layout_test.dart`,
   including the consent notice, which is the densest text in the feature
   and the thing most likely to overflow at 2.0×.
4. **`screen_accessibility_test.dart`** — the destination was in neither
   table.
5. **`architecture_test.dart`** — *no time or size arithmetic above the
   repository* caught the fake inventing token timestamps. **Exempted with
   a reason rather than worked around**: it plays the *provider*, so it is
   the source of those figures rather than a screen re-deriving one the
   server sent — the same exemption the mock repository has one line above
   it.
6. **`translations_test.dart`** — twelve dead ARB keys. Nine were for
   screens I had not finished wiring, and finishing them was the right
   answer. **Four were dropped**: three I had defined and did not need,
   and `meetShowArchived`, which names a filter the server's list endpoint
   does not have (see §9).
7. **`untranslated_literals_test.dart`** — three `noteFailure` labels read
   as English sentences. Skipped **by context**, like the `what:` log
   subject already was: `diagnostics.dart` *requires* a label to be a
   literal written at the call site, so it is by construction a log label
   and never a sentence anybody reads.

And nine recorder tests broke on the description field making the form
taller — D391 again, where a widget past a lazy `ListView`'s viewport is
*absent from the tree* rather than off screen. Fixed by scrolling to the
button, not by shortening the form: the layout sweep measures that screen
at three widths and three text scales and it fits.

---

## 8. Test results, measured

Run on 2026-12-21 on this branch.

```
pytest                                3849 passed, 23 skipped   (+13)
flutter analyze                       No issues found
flutter test test/meetings/            356 passed
flutter test test/core/                525 passed
```

New: `mobile/test/meetings/live_stream_test.dart` (20) and
`tests/test_app_meeting_status.py` (13).

**No test opens a socket**, and that is structural rather than a
convention: every harness gets `FakeTranscriptionStream` from
`test/core/device_seams.dart`, and `seam_coverage_test.dart` fails the
build when one does not.

---

## 9. What is not done

1. **Nothing has spoken to the real provider**, from either side. Phase M's
   §13 said this of the server and it is equally true here: the socket
   code has never opened one.
2. **Archiving marks but does not hide.** A filed meeting gets a chip and
   stays in the list, because `GET /recordings/` has no filter for it. A
   client-side filter would be wrong under pagination, so the honest
   options were a server parameter — which is backend work this phase was
   not scoped for — or saying so. This says so.
3. **No session history screen.** `GET /recordings/{id}/live/` is
   implemented in both repositories and nothing in the app calls it, so an
   owner cannot see what a past live session cost. It is the clearest
   thing to build next.
4. **The 78-minute audio ceiling** — §3. The transcript is unaffected.
5. **No pause for a live meeting.** The recorder has pause and resume; a
   live stream does not, because the provider's session is a continuous
   connection and a paused one would still be billed. Stopping and
   starting again makes two meetings, which may be the wrong answer and is
   at least an honest one.
6. **The live screen does not show speaker names**, only labels — the
   aliases are a property of a stored transcript and there is not one yet
   while the words are still arriving.
7. **Re-transcribing a live meeting is possible and untested.** The audio
   is uploaded, so `POST .../transcribe/` would work and would replace a
   live transcript with an uploaded one. Nothing stops it and nothing
   tests it.

---

## 10. What running it on a device found (Phase O)

Four defects, none of which any test had caught, and the first two are
the reason this section exists.

### 1. The live stream was closed the instant it opened

`transcriptionStreamProvider` was `Provider.autoDispose` and the
controller took it with `ref.read` — which **creates no dependency**, so
the provider had no listeners and Riverpod disposed it on the next
microtask, running `ref.onDispose(stream.close)` on the socket the
controller had just opened.

Every `await` succeeded. The screen reached `listening`, the recording
indicator came up, the clock showed 0:00, and no words ever arrived.

Fixed by giving the lifetime **one owner**: the provider is now a factory
and the controller, which already closed the stream in three places, also
builds it. A factory is also what makes a *second* live meeting in one
session work — a closed socket cannot be reopened.

### 2. Every line appeared up to four times

The fake appended its whole script prefix on each tick instead of
replacing it, so the screen filled with the same sentence repeatedly.
`_settled` is *everything settled so far*, which is a statement about the
list rather than about what just changed.

### 3. A finished live meeting said it was uploading, for ever

`Recording.upload_state` defaulted to `ticketed`, so the column meant two
things: *a ticket was issued and the bytes have not arrived*, and
*nothing has ever been asked for*. For a recording that was going to be
uploaded the two are a moment apart and the conflation was invisible.

A live meeting made it visible, because it can finish with a complete
transcript and **no audio at all** — keeping the stream is optional and
bounded. `status.of` read such a row as `uploading` permanently.

`UploadState.NONE` is the fourth state and the new default
(`meetings/0007_phase_o_upload_state_none`), with a data step correcting
the rows already written: `storage_key IS NULL AND upload_state =
'ticketed'` cannot be waiting for bytes at a key, because the server
writes both in one save. `uploading` now means exactly one thing.

What is given up is the fraction of a second between a device recording
stopping and its ticket being asked for, which reads `completed`. A
transient wrong answer that corrects itself beats a permanent one.

### 4. A four-part transcript sat beside "0 sec"

A live meeting's row is registered **before the first word**, so it is
created with `durationMs: 0` — and nothing ever wrote the real figure
back. `describe` takes a duration now, validated against D72's ceiling on
the way in, because this path has no ticket behind it and
`storage.check_duration` would otherwise never run on a live meeting at
all.

The figure is the audio's where audio was kept, because that one is
measured from the bytes, and the provider's processed total otherwise.

### The uncomfortable part

`live_controller_test.dart` was written after the first defect and asserts
the behaviour that was broken. It would **not** have caught it: it
overrides `transcriptionStreamProvider`, so the provider's own body —
where the fault was — never runs. A test that replaces the suspect code
cannot find a fault in it.

Two of these four are only visible on a screen, and the other two are
only visible in a state that no test had constructed. The emulator is
worth the ten minutes.

### Still open

**The audio row contradicts the chip above it.** A live meeting shows
*Transcribed* and, below, *"The audio has not arrived — nothing was
uploaded for this meeting, so there is nothing to transcribe."* The copy
predates a meeting being transcribable without audio. Not fixed here; it
is wording rather than behaviour, and it needs a sentence written for the
state rather than borrowed from another one.

