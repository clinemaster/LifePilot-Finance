# Release 2 Phase M — Smart Meeting Recorder, and Soniox

The design record and §10's completion report for the Smart Meeting
Recorder / Soniox directive.

Read §1 first: it is the finding the rest of this phase rests on.

---

## 1. The module already existed

The directive is written as though the Smart Meeting Recorder is new. It
is not. `backend/meetings/` has existed since Phase 2 Stage 9 — five
tables, a transcription provider seam, a consent gate, an upload path,
encryption at rest and 155 tests — and `backend/api/recordings.py` is
1,267 lines of HTTP over it.

So §1's instruction (*extend, do not rebuild; do not duplicate existing
services; do not introduce a parallel architecture unnecessarily*) and
§3's instruction (*add Smart Meeting Recorder to the existing
application*) pull against each other, and the resolution was put to the
owner rather than guessed. The decision was **extend `backend/meetings/`**,
and no table, endpoint or module was duplicated.

What was already built, against the directive's own list:

| §3/§4/§6/§7/§8 asks for | Where it already was |
|---|---|
| Meeting creation, management, history, metadata | `Recording`, full CRUD, owner-scoped |
| Audio recording metadata | `duration_ms`, `measured_duration_ms`, `content_type`, `byte_size`, `checksum_sha256` |
| Recording uploads, large files, validation, retry | Two-step signed ticket (D18); 150 MB; m4a/WAV sniffed on the first chunk |
| Post-meeting transcription | `meetings/transcribe.py`, the fifth of this project's seven provider seams |
| Transcript, timestamped segments, ordering, speaker ids | `Transcript`, `TranscriptSegment` — encrypted since Stage 15 |
| Recording consent workflow | `consent_acknowledged_at`, `NOT NULL` with no default |
| User-level isolation, audit, rate limits, safe errors | `OwnedManager`, eight meeting events, daily allowance, coded refusals |

What was genuinely absent, and is what this phase built:

| Absent | Built |
|---|---|
| Live transcription | `meetings/live.py`, `api/live_views.py`, three endpoints |
| Any cloud provider, in any seam | `meetings/soniox.py` |
| Provisional vs final segment states | `TranscriptSegment.is_final` |
| The original machine transcript, kept | `SegmentRevision`, `meetings/revisions.py` |
| Speaker **names** (the labels existed) | `SpeakerAlias`, two endpoints |
| `description`, `ended_at`, archiving, draft/recording | Four columns and `meetings/status.py` |

---

## 2. What was verified against Soniox, and when

Checked **2026-12-21** against `docs.soniox.com`. §5 says not to invent
parameters or use outdated implementations, so every name in the code
came from a page rather than from memory.

| Thing | Value |
|---|---|
| Base | `https://api.soniox.com` |
| Upload | `POST /v1/files`, multipart, field `file` → `{"id": …}` |
| Create | `POST /v1/transcriptions` with `file_id` → `{"id": …}` |
| Poll | `GET /v1/transcriptions/{id}` → `status` ∈ queued/processing/completed/error |
| Fetch | `GET /v1/transcriptions/{id}/transcript` → `{"tokens": [...]}` |
| Delete | `DELETE /v1/transcriptions/{id}`, `DELETE /v1/files/{id}` |
| Temporary key | `POST /v1/auth/temporary-api-key` |
| Auth | `Authorization: Bearer <key>` |
| Real-time | `wss://stt-rt.soniox.com/transcribe-websocket` |
| Models | `stt-async-v6`, `stt-rt-v6` (**v5 retires 2027-02-01**) |
| Token | `text`, `start_ms`, `end_ms`, `confidence`, `is_final`, `speaker`, `language` |
| Diarization | `enable_speaker_diarization`; ≤ 15 speakers; async materially more accurate |
| Kiswahili | **`sw`, officially supported** — one of 60+ on one unified model |
| Formats | auto-detected; includes the `wav`/`m4a`/`mp4` this product stores |
| Limits | 300-min file cap, 100 pending, 2,000 total, 10 GB; **files must be deleted by the caller**, else purged at 30 days |
| Retryable | 429 and a documented transient-backend class |

Three of those changed decisions in this phase:

- **The 15 January 2027 deadline.** Their `api_key` field in the
  WebSocket start message is deprecated and refused from that date; the
  key must travel in the `Authorization` header or the protocols list.
  Under a month away, so `start_payload` tells the client the mechanism
  explicitly rather than leaving the app to guess and break in February.
- **Files are kept for thirty days and must be deleted by the caller.**
  That turned cleanup from tidiness into a privacy obligation, which is
  why `listen` deletes both sides in a `finally`.
- **`audio_url` needs a publicly reachable URL.** This product's store is
  private by design, so the bytes are uploaded instead — slower, and the
  only one of the two that is honest about who can reach the audio.

---

## 3. Live transcription without an ASGI server

**This backend is WSGI.** There is no `asgi.py`, no Channels, no channel
layer. A relay — app streams to LifePilot, LifePilot streams to Soniox —
needs all three plus a second deployment process, which is the parallel
architecture §1 says not to introduce unnecessarily.

So the architecture is the one Soniox documents for exactly this case:

```
Flutter              LifePilot                  Soniox
  │  POST recordings/{id}/live/                   │
  ├────────────────────►│                         │
  │                     │ POST /v1/auth/temporary-api-key
  │                     ├────────────────────────►│
  │                     │◄────────────────────────┤
  │◄────────────────────┤  key + ws url + config  │
  │                                               │
  │  wss://stt-rt.soniox.com  (direct, with the temporary key)
  ├──────────────────────────────────────────────►│
  │                                               │
  │  POST live/{id}/finalise/  (settled tokens)   │
  ├────────────────────►│ stores the transcript   │
```

The key is **temporary** (10 minutes), **single-use** (one connection) and
**session-capped** (at `storage.MAX_DURATION_MS`, the ninety minutes D72
already allows a recording). The server's own key never leaves the server,
which is §5's *never expose secret API credentials in Flutter* — and is
what Soniox's own guide tells integrators to do: *"Never embed a
long-lived API key in a browser or mobile app. Have your backend mint a
temporary API key."*

**`LiveSession` has no column for the key and must never have one.** A row
holding one would turn a single database read into provider credentials
and undo all three properties above. The key is returned exactly once, by
`POST .../live/`, and `tests/test_api_live.py` walks every text column on
the row afterwards to prove it is nowhere.

### What this costs, stated rather than hidden

- **This server never holds the live audio.** A live meeting is not stored
  unless the client also uploads it. That is inherent in a direct stream.
- **A finalised transcript arrives from a client**, which is the only
  transcript in this product the server did not fetch itself. It goes
  through the same parser, the same `is_final` filter and the same
  ceilings as an uploaded one, and the session row records that it came
  from a live stream — but nothing proves the words came from Soniox
  rather than from a client that made them up. The owner is the only
  person who can write to their own transcript, and they can already edit
  every segment by hand, so this adds no new authority. It is still worth
  knowing.
- **Diarization is less accurate live than on an upload**, by the
  provider's own documentation. Nothing here can change that; what the
  product can do is offer the upload path as well, which it already does.

---

## 4. Phase I's and Stage 9's rules, kept

### A provider is a seam, and now there are two in it

`soniox` is the **first cloud provider in any of this project's seven
seams**. `transcribe.py` has said since Stage 9 that a cloud provider was
*deliberately absent rather than present and broken*, because which engine
may hear a meeting — and what its terms allow — is **R5 and R13**.

That gate (`set(PROVIDERS) == {"local"}`) was **rewritten, not deleted**.
What it was really protecting is that a name this server accepts is a name
it can honour, and that is what is pinned now: every entry is a class with
a real `listen`, nothing is a stub, the one provider that sends audio
offsite says so, and **the shipped default is still `local`**. Turning
Soniox on is a decision about where a room full of people's voices may go,
and a default that made it for every deployment would be the thing R5 is
about.

R5 and R13 are **narrowed and not closed**. They are questions about a
contract and no code can answer them.

### Kiswahili is supported, which is not the same as good

`sw` is in their language table. That is a claim about **coverage**, not a
measurement of accuracy on Tanzanian meeting audio, and nobody has made
one. Risk **R16** — *the feature's value rests entirely on that quality* —
narrows and stays open. What this phase does is what Stage 9 did: make the
answer cheap to find out.

### The audio does not stay on somebody else's disk

`Soniox.listen` deletes the uploaded file **and** the transcription in a
`finally`, whether the transcription succeeded, failed or timed out. Two
reasons, and the first is the one that matters: thirty days of somebody's
meeting on a third party's disk is not a thing this product gets to shrug
at. The second is that their file limit is 1,000, so a product leaking one
file per meeting stops transcribing after a thousand meetings.

A failed deletion is logged loudly and **swallowed** — a transcript that
was produced is worth more than a tidy remote account.

### Never the words, in any log

`transcribe.py`'s rule, unchanged. What is logged is the provider, the
elapsed time, the segment count and the language. The provider's own error
text goes to the log and **never to a client**: the owner gets this
product's catalogue in their own language, and
`tests/test_soniox.py::test_the_refusal_carries_none_of_the_providers_own_words`
holds that an API key cannot appear in a refusal.

---

## 5. A status is derived, never stored

§4 asks for seven statuses — draft, recording, uploading, processing,
completed, failed, archived. The honest way to provide seven is not a
seventh column.

`meetings/status.py` derives all of them from the three state columns that
already hold facts, which is `positions.event_for`'s argument from Phase J
applied here: **a second source of truth could say `completed` over a
recording whose audio never arrived, and nothing would notice.**

Two things are **not** derivable and are therefore columns:

- **`archived_at`** — the owner filing a meeting away. Nothing about the
  audio implies it. A timestamp rather than a flag, beside `deleted_at`,
  because *when* is worth as much as *that*.
- **`capture_state`** — a recording between consent and its first byte
  looks exactly like one somebody is talking into right now. Both have
  consent, no bytes and no ticket. Nothing on the server can tell them
  apart, so the client says.

`captured` is the default, which is what makes the migration additive in
**meaning** as well as in schema (v13's test): every recording registered
before this phase was registered by a client that had already finished
recording.

`tests/test_meeting_status.py` crosses **all 432 combinations** rather than
a selection, and asserts both that every one answers a known status and
that every declared status is reachable — the dead-ARB-key rule applied to
a status vocabulary.

---

## 6. The original transcript, kept

Before this phase, `PATCH .../segments/{index}/` overwrote `text_cipher`
and set `is_edited`. So the product could say *a person changed this
sentence* and could not say **what it used to be** — which is the half
that matters when the question is whether the correction was right.

`SegmentRevision` is §6's *original machine-generated transcript* and
*user-edited transcript versions*, both halves. Revision **zero is always
the machine's**, written lazily on the first edit along with revision one.

Lazily rather than one row per segment at transcription time, because a
ninety-minute meeting is over a thousand segments and almost none are ever
edited — writing a revision for each would double the largest table in the
product to record that nothing happened.

Three decisions worth keeping:

- **Not a `JSONField` of versions.** It was considered. A column holding a
  list grows without a ceiling, cannot be indexed, and — the deciding
  reason — **cannot be walked by `rotate_field_keys`**, which reads
  `*_cipher`/`*key_id` *columns*. It would have skipped every previous
  version of every sentence.
- **The fifty-first correction is refused, not rotated.** The row that
  would be dropped to make room is revision zero, which is the thing §6
  asked for. Answering a requirement by deleting its subject is not an
  answer.
- **Encrypted, with no plaintext column.** A previous version of a
  meeting's words is still a meeting's words. These tables were born after
  Stage 15 so there has never been a legacy row to fall back to, and
  `test_the_new_tables_keep_no_plaintext_column` fails the build if
  somebody adds one "for the legacy path".

---

## 7. Naming a voice is not identifying one

§7 asks for *managing speakers*. `limits.MAX_SPEAKER_LABEL` has said since
Stage 9 that nothing in this product works out who `S1` is, because **a
voice is biometric data and matching one to a person is a different
product with a different assessment behind it**.

`SpeakerAlias` does not change that. It records the owner **telling** us
that the first voice in their meeting was Asha — a fact they already had
and that nothing here derives. Three things follow, all enforced:

- **Scoped to one recording.** `1` in Monday's meeting and `1` in
  Tuesday's are two unrelated labels, because the provider numbers voices
  per session. Carrying a name across would be the matching this product
  refuses to do, and `test_an_alias_does_not_travel_between_meetings`
  holds it.
- **Labels are read from the segments**, never trusted from a client. An
  alias for a voice that is not in the meeting is a row that could never
  be shown.
- **The name is encrypted**, like `MinutesItem.responsible_name` and for
  the same reason: it is a person's name, and often a person who has never
  used this product. The audit entry records the recording and **not** the
  name — there is no free-text column on that table, which is the oldest
  rule it has.

---

## 8. Schema

Two Django migrations, both additive, both generated rather than written
by hand — which is Phase L's lesson (`makemigrations --check` rejects a
hand-written one).

**`meetings/0006_phase_m_recorder.py`**

| Change | Default | Why it is additive in meaning |
|---|---|---|
| `recording.description` | `""` | Nobody was asked |
| `recording.ended_at` | `NULL` | Nobody said |
| `recording.archived_at` | `NULL` | Nothing was filed away |
| `recording.capture_state` | `captured` | Every existing row was registered after capture finished |
| `transcriptsegment.is_final` | `True` | Nothing in an uploaded transcript was ever provisional |
| `SegmentRevision` | new | — |
| `SpeakerAlias` | new | — |
| `LiveSession` | new | — |

**`audit/0014_phase_m_recorder_events.py`** — two events:
`live_transcription_started`, `speaker_named`.

No engine migration. The finance schema is untouched at **v20**; nothing
in this phase is a financial record.

---

## 9. Endpoints

Six, all under the existing `/api/v1/` convention, all owner-scoped, all
documented in `docs/API_REFERENCE.md`.

| Endpoint | What |
|---|---|
| `POST` / `GET /recordings/{id}/live/` | Mint a key; list the sessions |
| `GET` / `PATCH /live/{id}/` | One session; `streaming` or `failed` |
| `POST /live/{id}/finalise/` | Store the streamed transcript |
| `GET /recordings/{id}/speakers/` | The voices, and their names |
| `PUT` / `DELETE /recordings/{id}/speakers/{label}/` | Name one, or clear it |
| `GET /transcripts/{id}/segments/{index}/revisions/` | What this sentence has said |

Existing endpoints extended, not replaced: `POST /recordings/` and `PATCH
/recordings/{id}/` take the four new fields; `GET
/recordings/{id}/transcript/` carries `is_final` and `speaker_name`;
`recording_payload` carries `status`.

---

## 10. Security

| §8 asks for | How |
|---|---|
| Recording consent | `consent_acknowledged_at`, `NOT NULL`, no default — unchanged, and a live session needs a recording, so it inherits the gate |
| Secure private storage | Unchanged. The live path stores no audio at all |
| User-level isolation | `OwnedManager` on `LiveSession`; `Recording.objects.owned_by` for the rest. Six new endpoints, each driven as **two accounts** in `tests/test_isolation.py` |
| Secure credentials | `LIFEPILOT_SONIOX_API_KEY` has no default; never logged, never returned, never stored. The client gets a temporary, single-use, session-capped key |
| Upload validation | Unchanged — `storage.put` is still the only thing that validates a file by its content |
| Rate limiting | `LiveSessionThrottle` (`live` scope, 6/min) plus `LIFEPILOT_LIVE_DAILY_LIMIT` (10/day). Two different questions: how fast, and how much |
| Audit logging | `live_transcription_started` is its own event because this is the moment audio leaves the account and there is no job or stored file to infer it from |
| Safe error handling | The provider's text goes to the log; the owner gets a catalogued sentence in their own language |

Two deliberate choices worth naming:

- **A 404 and never a 403** for a recording belonging to somebody else, so
  a stranger learns nothing from the difference.
- **A failed mint counts against the allowance**, because the request
  reached the provider. An allowance that only counted successes would let
  a client in a retry loop hammer a paid endpoint for free.

---

## 11. The defects this phase found

Five, four of them in code written during it and one older.

1. **`live.start` was `@transaction.atomic`, and its own docstring
   promised the opposite.** The function writes a `failed` session row
   when a mint fails so the owner can see where their allowance went — and
   an atomic block rolls that row back on the way out through the raise.
   Documented, tested by nobody, and the kind of thing a person discovers
   by wondering where their allowance went. Caught by reading it back.

2. **A keyless server answered 500 to a finalise.** `live_views` caught
   `encrypted.FieldCryptUnavailable`, which `transcribe._store` catches
   itself and never lets out — it raises `JobFailed` carrying a refusal
   code. Caught by `tests/test_api_live.py`, which is why that test
   asserts the status *and* the code rather than only that nothing was
   stored.

3. **`JobFailed.code` versus `str(JobFailed)`.** The first fix read the
   exception's message, which is its rendered **English sentence**, and
   passed it where a code belongs. The refusal then could not be worded at
   all. Same test caught it one run later.

4. **`django.utils.timezone.utc` does not exist in Django 6.** It was
   removed in Django 5 and this server runs 6.1.3. It sat on the path that
   parses the provider's expiry timestamp — a line that only runs if their
   answer has no `Z` — so it would have waited for a format change to
   crash. Caught by checking the attribute rather than assuming it.

5. **`test_meeting_privacy.py` had two copies of one model-name map**, and
   the second failed with `KeyError: 'SegmentRevision'` instead of naming
   the unclassified columns. **A gate whose own failure is unreadable is a
   gate somebody will be tempted to delete.** One map now, read by both.

Two of my own refusal codes were **deleted** rather than kept:
`meetings.speaker.name.empty` and `…too_long` described rules the
implementation then did not have (an empty name removes the alias; too
long is the generic field refusal). The dead-code gate caught both. A dead
code is worse than a missing one.

---

## 12. Test results, measured

Run on 2026-12-21, on this branch, on SQLite.

```
pytest                               3836 passed, 23 skipped   (4m 28s)
flutter test --exclude-tags golden    3960 passed              (12m 56s)
flutter analyze                       No issues found          (63.6s)
makemigrations --check                No changes detected
```

The Flutter figure is **unchanged** from Phase L, which is the expected
result and worth stating: this phase touched the app in two places (two
ARB keys and one `switch` arm) and added no Dart test. §11 of the
directive says not to start the Flutter implementation, and that figure is
the evidence it was not started.

Before this phase: **3708 passed, 23 skipped**. This phase adds **128**
tests. The 23 skips are unchanged — they are the dialect-dependent tests
that unskip on PostgreSQL, and nothing in this phase is dialect-dependent.

New files:

| File | Tests |
|---|---|
| `tests/test_meeting_status.py` | 30 |
| `tests/test_soniox.py` | 49 |
| `tests/test_api_live.py` | 40 |
| `tests/test_isolation.py` (added) | 6 |
| `tests/test_meeting_privacy.py` (added) | 1 |

**No automated test makes a paid request**, and that is structural: every
test in `test_soniox.py` replaces `urllib.request.urlopen`, the base URL
under test is `fake.invalid` (reserved by RFC 2606, guaranteed not to
resolve), and `test_nothing_here_can_reach_the_real_service` fails the
build if a request escapes to another host.

**Nothing has run against the real Soniox service.** No key was configured
and none was asked for. See §13.

---

## 13. What is not done

1. **Nothing has spoken to Soniox.** Every request is against a fake. The
   shapes came from their documentation on 2026-12-21 and the code is
   wrong in whatever way the documentation is. The first real call is the
   test that matters and it needs an account.
2. **Kiswahili quality is unmeasured** (R16). Their table says `sw`;
   nobody has run Tanzanian meeting audio through it.
3. **The full PostgreSQL suite has not run on this branch.** The nightly
   fires only on `main`, and hours late. It needs a dispatch.
4. **No webhook.** Their async API offers `webhook_url`, which is better
   than polling every three seconds, and it needs a publicly reachable
   callback this deployment does not have.
5. **Live audio is not stored** — §3 above.
6. **No Flutter implementation**, which is §11's instruction. The app was
   touched in exactly two places: two ARB keys and one `switch` arm in
   `event_labels.dart`, because `tests/test_audit.py::TestTheWords` fails
   the build when the server gains an event the app has no sentence for.
   Nothing else in `mobile/` changed.
7. **`recording.description` is in the clear.** Classified deliberately,
   with the title's reasoning: it is the owner's own words about their own
   meeting, and encrypting one while the title beside it is plain would be
   inconsistent rather than safer. It is a judgement call and is recorded
   as one in `tests/test_meeting_privacy.py`.
8. **A finalised transcript is the client's word** — §3 above.
9. **No concurrency ceiling.** Their API has one (and a `/v1/…/concurrency`
   endpoint); nothing here reads it, so a burst of live sessions would be
   refused by them rather than by us. The daily allowance and the throttle
   bound it in practice.
