# Release 2 Phase P — the recorder, finished

The Smart Meeting Recorder directive's **Phase 2** closed with six of its
twelve sections complete and six carrying gaps. This phase closes them,
and one of the six required reversing a decision this repository had held
since Release 1.

`docs/MEETINGS.md` is the feature; this is the record of what changed and
why.

---

## D455 — a meeting's audio may be written down, sealed

**This reverses D123 for one file, and the reversal is the owner's.**

### What D123 said

> And a meeting's audio is not written down at all. The same decision with
> more at stake, because a recording holds *other people's* voices: the
> plugin writes a temporary file, `DeviceAudioRecorder` reads it into
> memory and deletes it, and the bytes live in `RecorderController`
> between stopping and uploading and nowhere else. The honest cost is that
> a killed process loses an unuploaded recording, which is why the upload
> starts the moment capture stops.

Two things in that are worth separating, because only one of them has
changed.

The **reason** was never that files are untidy. It was that a meeting
holds voices belonging to people who are not the account holder — the only
thing in this product that is not one person's own information — and that
150 MB of a meeting sitting on a phone is a different privacy posture from
a row in a database.

The **cost** was written down beside it, in the same paragraph: *a killed
process loses an unuploaded recording.*

### What forced the reversal

§7 of the Phase 2 directive:

> **Recording Must Work Without Internet.** A user must not lose a meeting
> because of internet interruptions. … Do not delete local audio until the
> backend confirms successful upload and the applicable retention policy
> permits deletion.

Those two sentences are incompatible with D123 as written, and not by a
technicality. *Do not delete until the backend confirms* presumes there is
something to delete. A recording made with no connection cannot be
registered, cannot be ticketed and cannot be uploaded; under D123 it could
only be held in memory until the process died, which is the opposite of
the requirement.

The owner was asked, chose **an encrypted local store**, and chose it with
the narrowing below.

### What the amendment is

**The bytes are persisted and sealed.** AES-GCM with a 256-bit key that
lives in the platform keystore, never in the file, never in
`KeyValueStore`, and never in a log. One file —
`mobile/lib/features/meetings/data/audio_vault.dart` — may touch the
filesystem; everything else in the module is still held to the old rule by
`test/meetings/architecture_test.dart`, which was **narrowed rather than
deleted**.

What D123 protected is still true: a meeting's audio is not readable at
rest by anything that can read the filesystem. What changed is that losing
the process no longer loses the meeting.

### The three rules that make it safe

- **Sealed before it touches the disk.** There is no code path that writes
  plaintext audio, not even briefly. Held by a test that reads the vault's
  source rather than exercising it, because the failure being guarded
  against is a *path* — a debug line, a temporary copy, a half-written
  retry — and a test that recorded something and looked at the folder
  afterwards would pass over all three.
- **Deleted when the server confirms**, and on nothing else. The one
  exception is the owner's own decision, which §7 forbids the *app*
  making and does not forbid them making.
- **Application support, not documents.** Not user-visible, not swept
  into a cloud backup, removed with the app.

### Where the words went

A queue entry needs a title to register a row with, and a title is not
audio. It is sealed **beside** the audio in the vault rather than written
to `shared_preferences`, which holds only a local id, the server's id once
there is one, and an attempt count.

That is a tightening of what D136 would have allowed. A note's unsaved
typing is in the clear on this phone because a note's body is in the clear
on the server by design (D128) — the local posture matches the remote
one. A meeting's transcript is **encrypted** on the server (Stage 15), so
the matching local posture is encrypted too, and *"Disciplinary hearing,
Asha"* in a preferences file would have said more about a room than a
queue has any business saying.

### What is still true after it

- A meeting's audio is never readable at rest on the device.
- Exactly one file may seal one, and a fourth file matching
  `File(`/`writeAsBytes`/`KeyValueStore`/`CredentialStore` anywhere in
  `features/meetings` fails the build.
- The upload still starts the moment capture stops. The vault is what
  happens when that upload cannot finish, not a replacement for trying.

---

## D456 — registration belongs to the queue, not the recorder

A recording made offline has no server id, so the audio cannot be keyed on
one. Every queue entry therefore carries a **local id** made on the
device, which is the vault's key for its whole life, and `recordingId` is
null until a row exists.

That moves `register` out of `RecorderController` and into
`MeetingUploadsController`, where it is the first of three requests. The
recorder keeps one path of its own — the fallback for a device that cannot
*keep* the bytes at all, where it uploads from memory exactly as it did
before this phase, because a meeting that cannot be kept can still be
sent.

### Duplicate prevention, in three parts

| Where | How |
|---|---|
| Within a run | One entry is `sending` and the pump takes one at a time |
| Across runs | The queue asks the server before sending; audio already `stored` is dropped from the vault without a byte crossing the network |
| Registration | The row's id is written down the moment it returns, before any bytes move |

The third leaves a window of milliseconds, and the trade is disclosed
rather than hidden: `register` has no idempotency key, so a crash inside
that window leaves an **empty row** for the orphan sweep and the meeting
is registered again. An extra empty row is cheaper than a missing meeting.

---

## D457 — the derived status may be filtered, and the duplication is gated

§3 asks for status filtering. A row's status is **derived**
(`meetings/status.py`) rather than stored, and a list endpoint has to
filter and paginate in SQL — so `api/recordings.py._status_clause` is a
second expression of `status.of`, as `Q` objects.

A second expression of a rule is the thing this repository's own notes
warn about most often, so what makes it safe is not care:
`tests/test_api_recordings.py::TestFilteringByStatus` builds a meeting in
each state a client can reach, asks for every status in turn, and fails
unless the ids that come back are exactly the rows whose **payload** says
that status. A clause that drifts fails that test rather than quietly
hiding somebody's meeting from a filter.

The four figures above the list take the other road, because a summary
endpoint is not paginated: `meetings/overview.py` reads `status.of` for
every row, one pass, no second expression at all.

---

## D458 — a transcript is searched on the server

§8 asks for search within a transcript. A segment is **encrypted at rest**
(Stage 15), so this cannot be a `WHERE` clause — which is the exact
inverse of D128's reason for keeping a note's body readable.

The matching therefore happens after decryption, on the server, over the
**whole** transcript rather than the page the reader is on. Three
consequences, all deliberate:

- the cost is one decrypt per segment, which is what serving the export
  already does for the same transcript, bounded by D72's ninety minutes;
- a hit keeps its own `index`, so a line found by searching is corrected
  exactly where it was found;
- it stays on the server, because decrypting in the app would mean
  shipping a field key to a phone.

---

## D459 — pause withholds the audio rather than pausing the subscription

§5 asks for pause and resume during live transcription. Pausing a
`StreamSubscription` *buffers* what arrives meanwhile, so resuming would
send the paused minutes in a burst — the provider would transcribe exactly
what the owner asked it not to hear, and bill for it.

So pause drops the chunks and leaves the socket open. The indicator stays
on screen, which is `CaptureState.paused`'s rule in the recorder and the
same promise to the room: a paused recorder is still a recorder.

The known limitation is in §12's report: a provider may close an idle
socket, and nothing here reconnects one.

---

## D460 — three connection states, because there are three facts

§6 asks for connection status. `LiveLink` has `opening`, `open` and
`lost`, and deliberately no *reconnecting*: nothing reconnects a live
transcription, because a provider session cannot be resumed and what was
heard is kept instead. A fourth state would be a sentence this app cannot
honestly say.

`open` is set by a frame arriving, which is the only evidence the app has
that the words are getting through — not by the socket opening, which is
what the screen already showed while no words ever came.
