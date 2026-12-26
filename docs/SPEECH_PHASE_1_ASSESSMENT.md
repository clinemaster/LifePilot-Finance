# Architecture assessment — the shared speech-to-text engine, Phase 1

> §3 of the directive asks for this **before** any file is modified, and §3's
> last line is the reason it is worth reading rather than skimming: *do not
> assume that an earlier planned feature has already been implemented.* The
> finding of this assessment is the mirror image of that warning. Most of
> what §4 and §5 describe **is already built and shipped**, and the parts
> that are not are not the parts the directive spends its words on.

Measured on 2026-12-26 against `main` at `788532e`, with the suite green
(*4035 passed, 23 skipped*, 5m 08s on SQLite).

---

## 1. What was inspected, and what was found

§3's twelve items, each answered from the code rather than from a design
record.

| # | Asked | Found |
|---|---|---|
| 1 | Flutter project structure | `mobile/lib/features/*` feature-first, `domain/`+`data/`+`presentation/{providers,screens,widgets}`; Riverpod, go_router, hand-written repositories over `core/api/api_client.dart`. Four bottom-bar tabs as branches of one `StatefulShellRoute`. |
| 2 | Django backend structure | `backend/` with five apps — `accounts`, `audit`, `jobs`, `wallet`, `notes`, `meetings` — plus `api/` (HTTP only) and `lifepilot_api/` (cross-feature reads that are not HTTP). The financial engine is `src/lifepilot/`, standard library only. |
| 3 | Authentication and user models | Google ID token verified in `api/authentication.py`, resolving to `accounts.User`. `LIFEPILOT_OWNER_EMAIL` admits one address (D50). `IsAccountOwner` is the only permission class. |
| 4 | API client and networking | `api/urls.py` under `/api/v1/`; `mobile/lib/core/api/api_client.dart` on `package:http`. |
| 5 | Riverpod providers | Per feature under `presentation/providers/`; every device capability behind a seam chosen by `--dart-define`. |
| 6 | Audio recording / microphone | **Two** seams, deliberately separate: `SpeechService` (dictating a transaction) and `AudioRecorder` (recording a meeting). Neither borrows the other's permission. |
| 7 | Smart Meeting Recorder | Five tables since Phase 2 Stage 9, nine migrations, consent gate, upload path, transcription job, minutes, search, export. **Live transcription shipped in Release 2 Phase M/N.** |
| 8 | File upload and storage | `lifepilot_api/storage.py`, two providers (`local`, `s3`), ticketed uploads, signed expiring reads, keys generated server-side. |
| 9 | Background processing | `jobs.ProcessingJob` + `jobs/queue.py`; six kinds; `inline`/`thread`/`celery` runners; heartbeats, reclaim windows, classified failures. |
| 10 | AI and provider abstraction | **Seven seams**, all the same shape: Protocol, named classes, `PROVIDERS` map, `provider()` factory that fails loudly. Transcription is one of them (`meetings/transcribe.py`). |
| 11 | Subscription and usage management | No subscription system. What exists is **daily allowances counted from rows** (`_sessions_today`, `_transcriptions_today`) plus per-scope throttles, and a storage quota (`lifepilot_api/quota.py`). |
| 12 | Database models and migrations | Two runners over one database across disjoint tables: the engine's own (`src/lifepilot/db.py`, schema v20) and Django's. |

## 2. Soniox is already integrated, and it was verified again today

`backend/meetings/soniox.py` (629 lines) has been the first cloud provider in
any of this project's seams since Release 2 Phase M. §5 says to consult the
current documentation and not to invent endpoints, so every name it uses was
re-checked against `docs.soniox.com` on **2026-12-26**:

| Thing | In the code | Documentation today |
|---|---|---|
| Temporary key | `POST /v1/auth/temporary-api-key` | same |
| Key fields | `usage_type: transcribe_websocket`, `expires_in_seconds`, `single_use`, `max_session_duration_seconds`, `client_reference_id` | same, all documented |
| Real-time socket | `wss://stt-rt.soniox.com/transcribe-websocket` | same |
| Real-time model | `stt-rt-v6` | `stt-rt-v6` current, `stt-rt-v5` still listed |
| Async model | `stt-async-v6` | current |
| Async flow | `POST /v1/files` → `POST /v1/transcriptions` → poll → `GET .../transcript` → delete both | same |
| Token fields | `text`, `start_ms`, `end_ms`, `confidence`, `is_final`, `speaker`, `language` | same |
| Kiswahili | `sw` | supported, 60+ languages |
| End of audio | empty **text** frame | same |
| `api_key` in the start message | refused from 15 Jan 2027, so the key travels in the header | same |

Nothing in the existing integration is out of date, and nothing in it was
invented. **Two documented features are not used yet** and both matter to
this directive:

- **`enable_endpoint_detection`** — the model finalises tokens when speech
  stops. A ninety-minute meeting does not want it; a four-second *"nimelipia
  umeme elfu ishirini"* does, because it is the difference between a
  finalised sentence and a provisional one that never settles.
- **`{"type": "finalize"}`** — forces pending tokens to settle. The way a
  short session ends promptly rather than waiting for a timeout.

## 3. What is genuinely missing

Everything below is absent today, and together it is the whole of Phase 1.

1. **A session that is not a meeting.** `meetings.LiveSession.recording` is a
   non-null foreign key, so a short voice-input session **cannot be
   represented at all**. This is the single largest gap and the reason §6
   exists.
2. **The four missing statuses.** `LiveState` has five values —
   `requested`, `streaming`, `finished`, `failed`, `expired` — against §6's
   eight. `connecting`, `interrupted`, `reconnecting` and `cancelled` have
   nowhere to be recorded, which is also why §4's *recover from interruption*
   has no row to write to.
3. **A transcript event model.** §7 asks for events with sequence numbers and
   provisional/final reconciliation. What exists is `TranscriptSegment`,
   which stores **settled text only**, under a `Transcript` that belongs to a
   `Recording`. Provisional tokens live in the Flutter app's memory
   (`HeardSoFar`) and are stored nowhere. There is no sequence number a
   client can reconcile against and no duplicate prevention in the schema.
4. **A provider-independent entry point for voice input.** The transcription
   seam's Protocol is `transcribe(path) -> Transcribed` — an uploaded file.
   Live transcription is arranged by `meetings/live.py`, which takes a
   `Recording`. A finance screen cannot ask for speech recognition without
   importing the meeting recorder, which is risk R51 and R63 exactly: a read
   that two features need living inside one of them.
5. **Endpoints for a voice session** (§9), and a way to get **finalised text
   back** (§10).

What is **not** missing, and must not be rebuilt: the provider, the key
minting, the token parser, the language hints, ownership, audit, throttles,
allowances, storage, the job queue, and the Flutter socket seam.

## 4. Where the new capability goes, and why there

A new Django app, **`backend/speech/`**, holding the shared session, the
transcript events, and the provider-independent interface.

**Not in `meetings/`**, and that is the load-bearing decision. This product
has made the opposite choice twice and paid for it twice: `wallet/quota.py`
counted one feature's bytes for twelve stages while the recorder stored
150 GB past the allowance (R51), and `StorageUsage` sat on
`WalletRepository` so the recorder would have had to reach into another
feature to ask about its own uploads (R63). The rule that came out of both is
written in `CLAUDE.md`: **a read that needs two features moves to where both
can see it.** Global voice input is a second feature by definition — §1's
item A is *throughout LifePilot*.

**Not in `lifepilot_api/`** either, because that package deliberately holds
no tables, and §6 and §7 are tables.

The dependency direction in Phase 1 is `speech` → `meetings.soniox`,
`meetings.segments`, `meetings.languages`, and **nothing in the other
direction**. So there is no cycle today. Those three modules are leaves —
the client, the token grouper and four language constants — and importing
them is what *reuse* means here; copying them would be the duplication §14
forbids. When the recorder migrates onto the shared session (Phase 2), the
client moves to `speech/` with it and the direction inverts cleanly.

```
speech/
  models.py      SpeechSession, TranscriptEvent, the two closed vocabularies
  sessions.py    the lifecycle — eight states and the legal moves between them
  events.py      reconciliation, ordering, duplicate prevention — no Django
  engine.py      the Protocol, the PROVIDERS map, provider()
  providers.py   Soniox, over meetings.soniox's verified client
  stored.py      the one place an event's text is sealed and opened
api/speech_views.py   the HTTP surface, scoped by IsAccountOwner as everything is
```

## 5. The one overlap, named rather than hidden

After this phase there are, for a time, **two session tables**: the new
`speech.SpeechSession` and the recorder's existing `meetings.LiveSession`.
§14 forbids duplicating services, so this is stated plainly rather than
left for a reviewer to find.

The recorder is **not** migrated in Phase 1 because `session_payload`'s
state vocabulary is a shipped contract: `mobile/.../meetings_repository.dart`
reads those values, `tests/test_app_contract.py` holds the payload's shape
against the app's fixtures, and `MeetingCode` names refusal codes from it.
Changing `requested`/`streaming`/`finished` to `created`/`active`/`completed`
is therefore an **app** change, and the app is Phase 2's half of this work.
Migrating it here would mean shipping a backend whose own Flutter client
cannot read it.

What keeps the overlap small is that the duplication is **of the row, not of
the logic**: both paths mint keys through the same `meetings.soniox.Client`,
parse tokens through the same `segments.from_soniox`, resolve language
through the same `languages.for_provider`, and bill against the same
per-account daily counting. The convergence is written down at the end of
`docs/SPEECH_ENGINE.md` as the first item of Phase 2.

## 6. What Phase 1 deliberately does not touch

- **No Flutter work.** §10 says *prepare the backend*; §1's global voice
  input and §14's prohibition on business records put the app's half in a
  later phase. The app keeps using `SpeechService` (the device recogniser)
  for dictation and `TranscriptionStream` for meetings, exactly as shipped.
- **No AI summarisation**, no business records, no new job kind. Post-
  recording transcription already has an endpoint and a job
  (`POST /recordings/{id}/transcribe/`, `Kind.TRANSCRIPTION`); §9's item is
  satisfied by what exists and a second one would be the duplication §14
  names.
- **No change to the meeting recorder's live path**, for §5 above.
- **No new audit event.** `LIVE_TRANSCRIPTION_STARTED` is true of a voice
  session as well, and a new name would have to be worded in both languages
  in the server's closed list *and* in `mobile/lib/core/l10n/event_labels.dart`
  — a Flutter change this phase is not making.
