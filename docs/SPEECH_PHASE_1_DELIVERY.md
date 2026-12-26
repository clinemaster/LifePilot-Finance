# Phase 1 completion report — the shared speech recognition engine

> §15's report. `docs/SPEECH_PHASE_1_ASSESSMENT.md` is the architecture
> assessment §3 asked for and `docs/SPEECH_ENGINE.md` is the feature view;
> this is what was built, measured on 2026-12-26 against `main` at `788532e`.

**Phase 2 has not been started.** §14's last line, honoured.

---

## 1. Existing architecture discovered

The finding that shapes everything below: **most of what §4 and §5 describe
was already built and shipped.** §3's warning is *do not assume an earlier
planned feature has been implemented*, and here the opposite was true.

- **Soniox has been integrated since Release 2 Phase M** —
  `backend/meetings/soniox.py`, 629 lines: the REST client, temporary-key
  minting, the async upload-poll-fetch-delete flow, retry policy, timeouts.
  Re-verified against `docs.soniox.com` today; every endpoint, field and
  model name still current, none invented.
- **Live transcription works today** for meetings:
  `POST /recordings/{id}/live/` mints a key, the device streams directly,
  `POST /live/{id}/finalise/` stores the transcript. Five `LiveState` values,
  an audit event, a daily allowance, a throttle scope and an expiry sweep.
- **Seven provider seams**, all one shape. **Two microphone seams** in the app
  (`SpeechService` for dictation, `AudioRecorder` for meetings), neither
  borrowing the other's permission.
- **Token grouping exists** and is careful: `segments.from_soniox` turns
  subword tokens into addressable segments, already honouring `is_final`.
- **No subscription system**; what exists is daily allowances counted from
  rows plus per-scope throttles. Reused rather than invented.

What was genuinely missing: a session that is **not** a meeting
(`LiveSession.recording` is a non-null FK, so a dictation could not be
represented at all), four of §6's eight states, a transcript **event** model
with reconciliation, and a provider-independent entry point a finance screen
could use without importing the meeting recorder.

## 2. Existing components reused

Nothing was duplicated. In order of how much it saved:

| Reused | Instead of |
|---|---|
| `meetings.soniox.Client` | a second HTTP client, retry policy and key minting |
| `meetings.segments.from_soniox` | a second token grouper — which would have been a *different* one |
| `meetings.languages` | a second language vocabulary |
| `lifepilot_api.fieldcrypt` + the rotation registry | a second envelope |
| `lifepilot_api.ownership.OwnedManager` | per-view filtering |
| `api.serializers.validated` / `api.errors` | a second refusal path, in English |
| `api.throttling.AccountScopedThrottle` | a second throttle base |
| `audit.Event.LIVE_TRANSCRIPTION_STARTED` | a new audit event (which would have needed Flutter words) |
| the row-counted daily allowance pattern | a usage table |
| `jobs.Kind.TRANSCRIPTION` + `POST /recordings/{id}/transcribe/` | a second post-recording path |

## 3. Files created and modified

**Created** (10 source, 2 test, 3 doc):

```
backend/speech/__init__.py
backend/speech/apps.py
backend/speech/models.py        SpeechSession, TranscriptEvent
backend/speech/sessions.py      the lifecycle
backend/speech/events.py        reconciliation — no Django
backend/speech/engine.py        the Protocol, the map, provider()
backend/speech/providers.py     Soniox, over the existing client
backend/speech/stored.py        sealing an event's text
backend/speech/migrations/0001_initial.py
backend/api/speech_views.py     the HTTP surface
tests/test_speech_events.py
tests/test_api_speech.py
docs/SPEECH_PHASE_1_ASSESSMENT.md
docs/SPEECH_ENGINE.md
docs/SPEECH_PHASE_1_DELIVERY.md
```

**Modified** — every one of them a registry a new app has to join:

| File | Why |
|---|---|
| `lifepilot_api/settings.py` | `INSTALLED_APPS`, three settings, a throttle rate |
| `api/urls.py` | six routes |
| `api/throttling.py` | the `speech` scope |
| `src/lifepilot/refusals.py` | seven refusal codes, both languages |
| `lifepilot_api/rotation.py` | the encrypted column, registered with the table |
| `lifepilot_api/retention.py` | a window and a sweep |
| `jobs/.../run_jobs.py` | the expiry sweep |
| `CLAUDE.md`, `docs/API_REFERENCE.md`, `docs/BACKEND_SETUP.md` | the contract and the setup table |
| `tests/conftest.py` + four test files | see below |

**The test-file changes are a fix, not bookkeeping.** Five gates in four
files each carried their own copy of
`("accounts", "audit", "jobs", "wallet", "notes", "meetings")` — the app list
they walk to check that every model is owner-managed, purged, rotated and
ticketed. Each copy was right when written and **silently excluded the next
app**: a model in `speech` would have been unmanaged, unpurged, unrotated and
unticketed with four green tests over it. `tests/conftest.our_apps()` derives
the list from Django's registry instead, so the next app is covered the day
somebody adds it. A sixth copy in `test_api_refusals.py` listed *folders*,
and a code raised from an unlisted app read as **dead** — that gate's own
failure mode was reporting a live refusal as an orphan.

## 4. Database migrations

**One**, generated rather than hand-written (`makemigrations`, per
`CLAUDE.md`'s own rule): `speech/0001_initial.py` — two tables, four indexes,
one unique constraint. `makemigrations --check` reports nothing outstanding.

No existing table was altered and no data migration was needed. The
`meetings` tables are untouched.

## 5. API endpoints

**Six routes, nine operations**, all under `/api/v1/speech/`, all
`IsAccountOwner`, all scoped so that somebody else's session is a 404:

```
POST   speech/sessions/                create a session (no credential)
GET    speech/sessions/                this account's sessions
GET    speech/sessions/{id}/           status
PATCH  speech/sessions/{id}/           report active/interrupted/failed/cancelled
POST   speech/sessions/{id}/start/     mint a credential — answers with it once
POST   speech/sessions/{id}/events/    a frame in; counts out
GET    speech/sessions/{id}/events/    the events, and the settled text
POST   speech/sessions/{id}/finish/    end it, and return the finalised text
GET    speech/usage/                   availability and today's allowance
```

`docs/API_REFERENCE.md` has the payloads. Post-recording transcription is
the existing `POST /recordings/{id}/transcribe/`, deliberately not
duplicated.

## 6. Soniox integration approach

An **adapter over the client that already exists**. `speech/providers.py`
implements the new Protocol by calling `meetings.soniox.Client`, so there is
one place that knows the provider's HTTP shape, one retry policy and one set
of documented names.

Everything above the adapter speaks in `events.Heard`. `heard_from` is the
only thing in the stack that understands a token — which is what makes §4's
*do not couple the global voice-input interface to Soniox-specific classes* a
property of the code rather than a promise.

Two documented features the recorder does not use are used here:
**`enable_endpoint_detection`** for dictation (it finalises when speech
stops, which is the difference between a settled four-second sentence and a
provisional one that never settles) and diarization **off** for dictation
(one person is not two people).

## 7. Language support

`en`, `sw`, `mixed` and `unknown`, from `meetings/languages.py` — four
values, not two, because meetings here are held in both at once. `unknown` is
the **default**, so the common Kiswahili case is not the one needing
configuration, and both `mixed` and `unknown` are sent to the engine as *no
hint*, with language identification on. A hint and a finding are stored
separately and allowed to disagree. **Nothing is translated.**

Kiswahili being listed by the provider is not Kiswahili being good; nobody
here has measured its accuracy on Tanzanian meeting audio. **R16 is
narrowed, not closed.**

## 8. Security implementation

- **The permanent key never leaves the server.** Clients get a temporary,
  single-use, session-capped credential, minted per session, returned once.
- **There is no credential column**, in either table, and the test asserts
  that no field whose name contains `key` exists beyond `text_key_id`.
- **Nothing is logged but counts.** Two tests: one that the `start/` line
  carries the session id and never the key (it is written on every session),
  one that storing words logs no words.
- **A provider's own error text never reaches the owner** — tested with a
  message containing an organisation id.
- **What was said is encrypted at rest**, and a server with no field keys
  **refuses** (`speech.transcript.unstorable`, 503) rather than storing
  plaintext. Registered in the key-rotation walk in the same commit as the
  table.
- **Ownership** through `OwnedManager` with no unscoped accessor; six
  cross-account tests drive every path as two accounts.
- **Retention**: a finished session and its events are kept seven days; an
  open one is never swept at any age.
- **Account deletion takes both tables**, proven by the purge gate.
- **No business record is created**, tested rather than asserted in prose.

## 9. Automated test results

```
pytest                     4123 passed, 23 skipped   (4m 11s, SQLite)
```

Baseline before this phase was *4035 passed, 23 skipped*, so **88 tests were
added** and nothing existing was changed to make it pass. The 23 skips are
unchanged — they are the PostgreSQL-only tests, and this phase added no
dialect-dependent test.

Where they are:

| File | Tests | What they hold |
|---|---|---|
| `tests/test_api_speech.py` | 58 | the endpoints, eight states, the credential, both languages, logs |
| `tests/test_speech_events.py` | 23 | the five reconciliation rules, as a table, with no database |
| `tests/test_isolation.py` | 7 | every path driven as two accounts |
| `tests/test_purge_coverage.py` | a row in each table | deletion reaches them, with no new test |

58 + 23 + 7 is the 88, and the seventh isolation case is worth naming: six
are tests written by hand and the seventh is
`test_no_endpoint_shows_one_account_anothers_records[/api/v1/speech/sessions/]`,
which appeared by adding one line to `READ_ENDPOINTS`. That parametrised
sweep is the gate that drives every list endpoint as two accounts, so
classifying the new one did not merely satisfy a checklist — it put the
endpoint under a test that was already written.

§12's list, each to a test: session creation, session ownership, English,
Kiswahili, automatic detection, provisional events, final events, ordering,
duplicate prevention, connection failures, interruptions, reconnection,
provider errors, unauthorized access.

**No test reaches a network.** The provider is mocked at `temporary_key` and
the base URL points at a host that does not resolve, so a mistake fails
rather than bills.

**Three defects were found and fixed**, all three worth recording:

- **Two speakers talking over each other lost a line.** The reconciliation
  advanced its watermark while walking a frame, so the first speaker's
  *"Ndiyo"* at 0–400ms made the second speaker's *"Ndiyo"* across the same
  moment look like a revision of settled audio. It is not a revision —
  nothing had settled when the frame arrived — and overlapping speech is
  ordinary in a meeting. There are now two watermarks and the difference
  between them is written down.
- **The explanation for a failure was rolled back by the transaction meant
  to protect the write.** `record` carried `@transaction.atomic` over the
  whole function, and its no-field-keys branch writes
  `transcription_state = failed` so the owner can see *why* their words were
  not kept — a write the block then undid on the way out through the raise.
  That is `meetings/live.py`'s defect in a new place, and the same shape:
  documented behaviour, no test, discovered by somebody wondering where
  their words went. The transaction now starts below the refusals, around
  the write that genuinely is one fact, and a test asserts the state
  survives. Found by re-reading the function rather than by a failing test,
  which is why it is listed here: nothing in the suite would have caught it.
- **Two tests asserted a token shape the provider does not send.** Soniox
  puts the spacing inside the token (`"Habari"`, `" yako"`) and groups
  subwords positionally, so fixtures written as bare words produced
  `"Habariyako"`. The tests were wrong, not the code — but the helper now
  says so, because the next person to write a fixture would have made the
  same assumption.

## 10. Outstanding issues

- **Two session tables for now.** The recorder keeps `meetings.LiveSession`;
  converging it is Phase 2's first item. Not done here because
  `session_payload`'s state vocabulary is a contract the shipped Flutter app
  reads, and a backend its own client cannot read would be worse than the
  overlap. The duplication is of the row, not the logic. See
  `docs/SPEECH_ENGINE.md` §10.
- **The one import that points the wrong way.** `speech` → `meetings.soniox`.
  Non-cyclic today because nothing in `meetings` imports `speech`; it inverts
  when the client moves with the recorder in Phase 2.
- **No Flutter work**, by design. Global voice input still uses the device
  recogniser; wiring the app to this engine is Phase 2.
- **Nothing has spoken to the live socket.** The credential path is tested
  against a mock. What no test here can establish is that a real client can
  open a real stream with the config this server builds — that needs a key, a
  device and a meeting, and it is the first thing to do with one.
- **The PostgreSQL run was not done locally.** No local server; the suite's
  23 dialect-dependent tests skip and the nightly `pytest (PostgreSQL,
  everything)` job is what covers the new migration against a freshly
  migrated schema. Nothing in this phase is dialect-specific — two tables,
  standard field types, one unique constraint.
- **R16 narrowed, not closed** (Kiswahili accuracy unmeasured). **R5 and R13
  unchanged**: which engine may hear a room is a question about a contract,
  not about code, and this phase adds no provider that was not already
  assessed.
- **One refusal is retryable and the rest are not.** `speech.events.raced`
  reaches a client whose frame lost a race for a sequence number to another
  frame — the uniqueness constraint doing its job — and answers **409**
  rather than 400, because the request was not wrong and the right response
  is to send it again. It is unlikely rather than impossible: one phone
  streaming one session cannot produce it, and a retry of the *same* frame is
  dropped as a duplicate long before it reaches the write. Driven in a test
  by making the write raise, because a test that cannot dispatch the
  condition it is about asserts nothing — Phase N's lesson, in a third shape.
- **`speech.session.state.refused` is the only refusal with a parameter**
  (`{state}`) and it reaches a client that sent an illegal transition —
  which a correct client never does. It is worded in both languages anyway,
  because a refusal nobody can read is the failure that catalogue exists to
  prevent.
