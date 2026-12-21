> **This is the pull-request description for Release 2 Phase M, kept for the record.** It is a summary written for a
> reviewer, and it is **not** the authority on anything: `docs/RELEASE_2_PHASE_M.md`
> is the design record, and the code is the authority over both. Where this
> file and the design record disagree, the design record is the one that was
> maintained.

# Smart Meeting Recorder and Soniox — Phase 1 (backend)

`release-2/phase-m` → `release-2/phase-l`

Branched off Phase L rather than `main` to keep the audit migration
numbering linear (`0013` is Phase L's, `0014` is this one's). **Review
Phase L first** — if that branch changes, this needs a rebase.

---

## Read this first: the module already existed

The directive is written as though the Smart Meeting Recorder is new. It
is not.

`backend/meetings/` has had five tables, a transcription provider seam, a
consent gate, an upload path and encryption at rest since Phase 2 Stage 9,
with 1,267 lines of HTTP over it and 155 tests. Most of §§3, 4, 6, 7 and 8
of the directive was already shipped.

So §1 (*extend, do not duplicate, no parallel architecture*) and §3 (*add
the recorder*) pull against each other. That was put to the owner rather
than guessed, and the answer was **extend**. No table, endpoint or module
is duplicated by this PR.

| Directive asks for | State before this PR |
|---|---|
| Meeting creation, management, history, metadata | **Existed** — `Recording`, full CRUD, owner-scoped |
| Recording uploads, large files, validation, retry | **Existed** — two-step signed ticket (D18), 150 MB, m4a/WAV sniffed |
| Post-meeting transcription | **Existed** — `meetings/transcribe.py` |
| Transcript, timestamped segments, ordering, speaker ids | **Existed** — encrypted since Stage 15 |
| Consent workflow, isolation, audit, rate limits | **Existed** |
| Live transcription | **Absent** — and the backend is WSGI |
| Any cloud provider, in any of seven seams | **Absent**, deliberately (R5/R13) |
| Provisional vs final states | **Absent** |
| Original machine transcript kept beside edits | **Absent** — an edit overwrote it |
| Speaker **names** | **Absent** — the labels existed |
| `description`, `ended_at`, archived, draft/recording | **Absent** |

The right-hand column of the second half is what this PR builds.

---

## What to look at, in order

### 1. `backend/meetings/soniox.py` — the first provider that sends a file away

`transcribe.py` has said since Stage 9 that a cloud provider was
*deliberately absent rather than present and broken*, because which engine
may hear a meeting — and what its terms allow — is **R5 and R13**.

A directive named one, so the gate that pinned `set(PROVIDERS) ==
{"local"}` was **rewritten rather than deleted**. It now pins what it was
really protecting: every name in the map answers with something that can
actually transcribe, nothing is a stub, and the one that sends audio away
discloses it.

Three things to check:

- **The default is still `local`.** Turning a cloud provider on is a
  decision about where a room full of people's voices may go, and a
  default that made it for every deployment would be the thing R5 is
  about.
- **`listen` deletes the upload *and* the transcription in a `finally`.**
  Their files are kept thirty days and must be deleted by the caller, so
  this is a privacy obligation rather than tidiness. A failed deletion is
  logged loudly and swallowed.
- **No words in any log, ever**, and the provider's own error text never
  reaches a client — there is a test that an API key cannot appear in a
  refusal.

R5 and R13 are **narrowed, not closed**. They are questions about a
contract and no code here can answer them.

### 2. `backend/meetings/live.py` — live transcription without ASGI

This backend is WSGI. A relay (app → LifePilot → Soniox) needs ASGI, a
channel layer and a second deployment process, which is the parallel
architecture §1 forbids. So the app streams **directly** to the provider
under a key this server mints:

```
Flutter              LifePilot                  Soniox
  │  POST recordings/{id}/live/                   │
  ├────────────────────►│ POST /v1/auth/temporary-api-key
  │                     ├────────────────────────►│
  │◄────────────────────┤  key + ws url + config  │
  │  wss://stt-rt.soniox.com  (direct)            │
  ├──────────────────────────────────────────────►│
  │  POST live/{id}/finalise/                     │
  ├────────────────────►│ stores the transcript   │
```

Temporary (10 min), single-use, session-capped at the ninety minutes D72
already allows. The server's own key never leaves the server — §5's *never
expose secret credentials in Flutter*, and what the vendor's own guide
tells integrators to do.

**`LiveSession` has no column for the minted key and must never have
one.** A row holding one would turn a database read into provider
credentials. There is a test that walks every text column on the row to
prove it is nowhere.

### 3. `backend/meetings/status.py` — seven statuses, no seventh column

§4 asks for draft/recording/uploading/processing/completed/failed/archived.
All seven are **derived** from the three state columns that already hold
facts — `positions.event_for`'s argument from Phase J, because a second
source of truth could say `completed` over a recording whose audio never
arrived.

Only two things are columns, because only two are underivable:
`archived_at` (the owner's filing decision) and `capture_state` (a draft
and a meeting being recorded look identical to a server — both have
consent, no bytes, no ticket).

`tests/test_meeting_status.py` crosses **all 432 combinations**, and
asserts both that each answers a known status and that every declared
status is reachable.

### 4. `backend/meetings/revisions.py` — a sentence now has a history

`PATCH .../segments/{index}/` used to overwrite the words and set
`is_edited`, so the product could say *somebody changed this* and not what
it used to say. Revision zero is the machine's, written **lazily** on the
first edit.

Not a `JSONField` of versions. The deciding reason: `rotate_field_keys`
walks `*_cipher`/`*key_id` **columns**, and a JSON list would have been
skipped by every key rotation — silently making every previous version of
every sentence unreadable the day somebody dropped an old key.

### 5. `SpeakerAlias` — naming a voice is not identifying one

`limits.MAX_SPEAKER_LABEL` has refused voice matching since Stage 9: *a
voice is biometric data, and matching one to a person is a different
product with a different assessment behind it.* That is unchanged.

This is the owner writing *Asha* over the provider's `1` — a fact they
already had. Nothing is inferred, the name is encrypted, and an alias is
scoped to **one recording**, because the provider numbers voices per
session and carrying a name across would be exactly the matching this
product refuses to do.

---

## Soniox, verified rather than assumed

Checked **2026-12-21** against `docs.soniox.com`. §5 says not to invent
parameters; every name in the code came from a page.

| Thing | Value |
|---|---|
| Base / socket | `https://api.soniox.com` · `wss://stt-rt.soniox.com/transcribe-websocket` |
| Async flow | `POST /v1/files` → `POST /v1/transcriptions` → poll → `/transcript` → delete both |
| Models | `stt-async-v6`, `stt-rt-v6` (**v5 retires 2027-02-01**) |
| Token | `text`, `start_ms`, `end_ms`, `confidence`, `is_final`, `speaker`, `language` |
| Diarization | `enable_speaker_diarization`; ≤15 speakers; async materially more accurate |
| **Kiswahili** | **`sw`, officially supported** |
| Limits | 300-min file cap; 10 GB; **files must be deleted by the caller** |

Two findings changed the design:

- **Their WebSocket `api_key` start field is refused from 15 January
  2027.** Under a month away. `start_payload` tells the client to use the
  `Authorization` header or the protocols list instead of leaving the app
  to break in February.
- **`audio_url` needs a publicly reachable URL**, which this product's
  private store deliberately does not offer. So the bytes are uploaded —
  slower, and the only one of the two that is honest about who can reach
  the audio.

---

## Schema

Two Django migrations, both additive, both **generated** (Phase L's
lesson: `makemigrations --check` rejects a hand-written one).

`meetings/0006_phase_m_recorder` — `description` (`""`), `ended_at`
(`NULL`), `archived_at` (`NULL`), `capture_state` (`captured`),
`transcriptsegment.is_final` (`True`), plus `SegmentRevision`,
`SpeakerAlias`, `LiveSession`.

`audit/0014_phase_m_recorder_events` — `live_transcription_started`,
`speaker_named`.

Every default is what is **already true** of existing rows, which is what
makes these additive in meaning as well as in schema. No engine
migration; the finance schema is untouched at v20.

---

## Security (§8)

- A 404 and never a 403 across accounts, so a stranger learns nothing from
  the difference.
- All six new endpoints driven as **two accounts** in
  `tests/test_isolation.py`. The two that matter most: minting a key
  against another account's recording, and finalising words into another
  account's transcript.
- `LIFEPILOT_SONIOX_API_KEY` has no default; never logged, never returned,
  never stored.
- `LiveSessionThrottle` (6/min) plus `LIFEPILOT_LIVE_DAILY_LIMIT` (10/day).
  A **failed** mint counts, because the request reached the provider.
- `live_transcription_started` is its own audit event because it is the
  moment audio leaves the account and there is no job or stored file to
  infer it from. The `speaker_named` entry holds the recording and **not**
  the name.

---

## Test results — actually executed

```
pytest                               3836 passed, 23 skipped   (4m 53s)   [+128]
flutter test --exclude-tags golden    3960 passed              (12m 56s)
flutter analyze                       No issues found
makemigrations --check                No changes detected
```

The Flutter figure is **unchanged**, which is the point: §11 says not to
start the Flutter implementation, and that number is the evidence it was
not started. The app was touched in exactly two places — two ARB keys and
one `switch` arm in `event_labels.dart` — because
`test_audit.py::TestTheWords` fails the build when the server gains an
event the app has no sentence for.

**No automated test makes a paid request**, structurally: every test
replaces `urllib.request.urlopen`, the base URL under test is
`fake.invalid` (RFC 2606, guaranteed not to resolve), and one test fails
the build if a request escapes to any other host.

**Dependencies added: none.** The client is stdlib `urllib`, following
`api/authentication.py`'s precedent.

---

## Defects found (five, four of them mine)

1. **`live.start` was `@transaction.atomic` and its own docstring promised
   the opposite.** It writes a `failed` session so the owner can see where
   their allowance went — and an atomic block rolls that back on the way
   out through the raise. Documented, tested by nobody, and the kind of
   thing a person discovers by wondering where their allowance went.
2. **A keyless server answered 500 to a finalise.** The view caught
   `FieldCryptUnavailable`, which `transcribe._store` catches itself; it
   raises `JobFailed` carrying a refusal code.
3. **Then it read `str(exception)`** — the rendered English sentence —
   where `.code` was wanted, so the refusal could not be worded at all.
4. **`django.utils.timezone.utc` does not exist in Django 6.** Removed in
   Django 5; this server runs 6.1.3. It sat on the branch that parses the
   provider's expiry if their timestamp ever lacks a `Z`, so it would have
   waited for a format change to crash.
5. **`test_meeting_privacy.py` had two copies of one model-name map**, and
   the second failed with `KeyError: 'SegmentRevision'` instead of naming
   the unclassified columns. *A gate whose own failure is unreadable is a
   gate somebody will be tempted to delete.*

Two refusal codes I wrote were **deleted** rather than kept
(`meetings.speaker.name.empty`, `…too_long`): they described rules the
implementation then did not have. The dead-code gate caught both. A dead
code is worse than a missing one.

---

## What is not done

1. **Nothing has spoken to the real Soniox service.** Every request is
   against a fake. The shapes came from their documentation and the code
   is wrong in whatever way the documentation is. No key was configured
   and none was asked for. **The first real call is the test that
   matters.**
2. **Kiswahili quality is unmeasured** (R16, still open). Their table says
   `sw`; nobody has run Tanzanian meeting audio through it. A vendor's
   language list is a claim about coverage, not a measurement of accuracy.
3. **The full PostgreSQL suite has not run on this branch.** The nightly
   fires only on `main`, and six hours late when it does. It needs a
   dispatch.
4. **No webhook.** Their async API offers `webhook_url`, which is better
   than polling every three seconds, and it needs a publicly reachable
   callback this deployment does not have.
5. **Live audio is not stored.** A live meeting exists as a transcript
   only, unless the client also uploads the file. Inherent in the direct
   stream.
6. **A finalised transcript is the client's word.** The same parser,
   filter and ceilings apply as to an uploaded one, but nothing proves the
   words came from Soniox. The owner can already edit every segment by
   hand, so this grants no new authority — it is still worth knowing.
7. **`recording.description` is in the clear**, classified deliberately
   with the title's reasoning and recorded as a judgement call in
   `tests/test_meeting_privacy.py`.
8. **No concurrency ceiling.** Their API has one; nothing here reads it,
   so a burst would be refused by them rather than by us. The daily
   allowance and the throttle bound it in practice.
9. **No Flutter implementation** — §11.

`docs/RELEASE_2_PHASE_M.md` is the full design record and §10's completion
report. `docs/MEETINGS.md` §19 is the feature view; §7's title changed,
because it read *"the cloud provider that is not there"* for fifty stages
and stopped being true.
