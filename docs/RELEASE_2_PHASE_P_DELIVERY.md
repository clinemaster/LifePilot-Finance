# Release 2 Phase P — completion report

§12 of the Smart Meeting Recorder Phase 2 directive asks for a report
covering what was implemented, what was tested, and what was not done.
This is it. `docs/RELEASE_2_PHASE_P.md` holds the decisions and the
reasoning; this holds the claims and their evidence.

Every figure below was produced by running the command beside it. Nothing
here is asserted from reading code.

---

## 1. What this phase was

Phase 2 shipped with six of its twelve sections complete. The owner
approved closing the remaining six — §3, §5, §6, §7, §8 and §11 — plus a
reversal of decision D123, which §7 required and which no amount of
implementation could have avoided.

| § | Was | Now |
|---|---|---|
| **3** | search only | four figures from the server, plus status and date filters |
| **5** | pause and resume for a device recording | …and for a live transcription |
| **6** | provisional and final words, speaker labels | …plus timestamps and connection status |
| **7** | upload starts when capture stops, bytes in memory | sealed local store, queue, retries, sync status, duplicate prevention |
| **8** | editing with version history | …plus search, on the server |
| **11** | the seams, the states, the layouts | …plus offline, retries and interruption |

§§1, 2, 4, 9, 10 were complete in Phase N and are untouched. §13's
prohibition is honoured: **no AI summaries, no minutes drafting and no
Tasks or Notepad integration** is in this phase.

---

## 2. The reversal, stated plainly

**D123 said a meeting's audio is never written to the phone. It is now
written, sealed, by exactly one file.**

That is a privacy-relevant reversal and it is the first thing a reviewer
should read. `docs/RELEASE_2_PHASE_P.md` D455 has the argument; the short
version is that §7 asks for two things — *a user must not lose a meeting
because of internet interruptions* and *do not delete local audio until
the backend confirms* — and neither is achievable while the bytes live
only in memory.

What is unchanged: a meeting's audio is not readable at rest by anything
that can read the filesystem. AES-GCM, 256-bit, key in the platform
keystore, never in the file, never in `shared_preferences`, never logged.

What is newly true: a killed process no longer loses the meeting.

Three things hold it, and they are tests rather than intentions:

- `test/meetings/architecture_test.dart` — `File`, `writeAsBytes`,
  `KeyValueStore` and `CredentialStore` still fail the build anywhere in
  `features/meetings` except three named files, each with its reason.
- the same file — the vault **seals before it writes**, read from its
  source, because the failure guarded against is a *path* and a test that
  recorded something and looked at the folder afterwards would miss it.
- `test/meetings/upload_queue_test.dart` — what reaches the disk is not
  the audio, measured against the real cipher: the file is longer than
  the plaintext by exactly the nonce and the tag, and a hundred-byte run
  of the plaintext appears nowhere inside it.

---

## 3. What was tested, and how

### Run on 2026-12-22

```
pytest                                   3886 passed, 23 skipped   (+50)
flutter analyze                          No issues found
flutter test --exclude-tags golden       4039 passed              (+23)
makemigrations --check                   No changes detected
```

### New test files

| File | Tests | What it holds |
|---|---|---|
| `tests/test_meeting_overview.py` | 17 | the four figures, as a table of rows |
| `mobile/test/meetings/upload_queue_test.dart` | 20 | the vault against the real cipher, and the queue against an outage |

### New tests in existing files

`tests/test_api_recordings.py` gained four classes — the summary endpoint,
filtering by status, filtering by date, and searching a transcript.

The one worth reading is **`TestFilteringByStatus`**. A row's status is
derived (`meetings/status.py`) and a list endpoint has to filter in SQL,
so `_status_clause` is a second expression of the same rule — the thing
this repository's notes warn about most often. What makes the duplication
safe is not care: that test builds a meeting in each state a client can
reach, asks for every status in turn, and fails unless the ids that come
back are exactly the rows whose **payload** says that status.

### What §11 asked for, and where it is

| §11 asks for | Where |
|---|---|
| upload retries | `upload_queue_test.dart` — *a retry the owner asked for sends it*, and the backoff's own test |
| offline behaviour | *with no connection*, three tests: the audio is untouched, it goes when there is a connection, and a retry works |
| network interruption | *across a restart*, four tests, including a meeting the server already has being dropped without re-sending |
| the recorder's own contract | `recorder_test.dart`'s *when the upload fails*, rewritten — see §5 below |

---

## 4. Five defects this phase found in code it did not write

All five were found by the tests above rather than by reading, and three
of them were latent before this phase.

1. **The upload queue used `ref` after disposal.** Every request in
   `_send` is an await, and Riverpod throws on `state` or `ref.read` once
   a provider is gone: *"Cannot use the Ref … after it has been
   disposed."* An upload outlives the screen that started it — that is
   the point of a queue — and closing the app mid-upload hit it. The
   bytes were always safe, because they are in the vault; the crash was
   in reporting about them.
2. **`RecordingListController.refresh` had the same shape**, and it is
   **pre-existing** — `state = await AsyncValue.guard(_load)` with no
   `ref.mounted` check. It had never fired because nothing refreshed that
   list from outside its own screen until the queue did.
3. **`TranscriptEditorController.saveSegment` could throw on an empty
   list.** `firstWhere(..., orElse: () => segments.first)` — and `.first`
   throws on an empty list, which a narrowed transcript legitimately is.
   Also pre-existing, and unreachable until there was a way to narrow a
   transcript.
4. **Four meetings tests were measuring a fallback.** The vault was a
   plain class, so a test that did not override it reached
   `path_provider`, got nothing, answered *could not keep it*, and the
   recorder took its upload-from-memory path. The symptom was a screen
   that never navigated. That is what made `AudioVault` the **eighth
   device seam**: *a test never reaches a device* is a rule this
   repository enforces structurally, and the vault was outside it.
5. **The live screen's status line said "Pause".** A button's word in a
   state's place, and the paused sentence was written twice on the same
   screen. Caught by reading the rendered strings rather than by a test,
   which is worth saying.

---

## 5. One behaviour change a reviewer must agree to

**An upload that fails no longer leaves the recorder in a failed state.**

It used to: `CaptureState.failed`, the bytes in memory, and two honest
offers — *try again* and *discard*. Under §7 that is the wrong report.
The meeting is sealed on the device and the queue will keep trying, so
nothing failed that the owner must act on, there is nothing to retry on
that screen, and there is no row to open yet.

What the recorder says instead is **kept**: *"Kept on this phone. It will
be sent when there is a connection."* The failure, its attempt count and
the two offers live with the queue, reachable from the row at the top of
the meetings list.

`recorder_test.dart`'s *when the upload fails* group was rewritten to that
contract rather than deleted, and the **old** behaviour is still tested —
it is still reachable, on a device that cannot keep the bytes at all,
where this controller uploads them itself exactly as it did before.

---

## 6. What is not done

Stated rather than implied, which is the half of §12 that is easy to skip.

1. **Nothing reconnects a dropped live stream.** A provider may close an
   idle socket — and pause now makes a socket idle on purpose — and a
   session cannot be resumed once ended. What was heard is kept, which is
   the same promise a lost signal already had. **This is the limitation
   most likely to be met in practice**, and it is the one to fix next.
2. **The offline state is not reachable in a review build.** A mock build
   can fail every *read* through Review controls, but nothing makes a
   *write* fail, so *kept, not sent* cannot be seen without a server to
   switch off. `MockMeetingsRepository.writesFail` exists and only the
   tests drive it; a Review controls switch for it is unwritten.
3. **A meeting kept in a review build does not survive a restart**, by
   design: a build with no backend gets `FakeAudioVault`, which keeps a
   map. Nothing would ever come to collect what a real vault sealed there.
4. **The queue sends one meeting at a time and never gives up.** There is
   no attempt ceiling: a meeting the server refuses permanently — past
   the quota, say — retries every five minutes until the owner deletes
   it. The refusal is shown, so they can; the queue does not decide.
5. **The stats are re-read when the meetings screen is opened**, not
   pushed. The provider is `autoDispose` and nine places refresh the
   list, so coming back to the screen is what makes the figures true. A
   figure can be a few seconds stale while somebody is on the screen.
6. **A transcript search decrypts every segment per request.** Bounded by
   D72's ninety minutes and the same work the export already does, but it
   is per keystroke on a phone — there is no debounce in the field.
7. **Kiswahili quality is still unmeasured** (R16). Inherited, and not
   something an app change can close.
8. **No golden screenshots were regenerated.** They are a local review
   artefact and CI excludes them; the layout sweeps are what gate this,
   and they caught one real overflow this phase (the four figures above
   the list, 65 pixels over at 2.0× on a 320px phone — they scroll with
   the list now).

---

## 7. What a reviewer should look at first

In this order:

1. `mobile/lib/features/meetings/data/audio_vault.dart` — the reversal.
2. `mobile/test/meetings/architecture_test.dart` — what still holds it.
3. `backend/api/recordings.py::_status_clause` and
   `tests/test_api_recordings.py::TestFilteringByStatus` — the one
   deliberate duplication in this phase and the gate that makes it safe.
4. `mobile/lib/features/meetings/presentation/providers/meeting_uploads.dart`
   — the ordering in `_send`, and the three parts of duplicate prevention.
5. §5 above — the behaviour change.
