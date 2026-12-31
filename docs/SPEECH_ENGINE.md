# The shared speech recognition engine

> Phase 1 of the shared speech-to-text directive. `docs/SPEECH_PHASE_1_ASSESSMENT.md`
> is the architecture assessment §3 asked for and the record of what was
> already built; this is the feature view. `docs/MEETINGS.md` §19 is the
> meeting recorder's own live transcription, which predates this and is
> **not** replaced by it — see §10 below.

> ## Status: no provider ships, and the app does not use this
>
> Recognition moved **on-device** after this was written. The phone
> recognises speech itself — `core/speech/` in the Flutter app — so:
>
> - `LIFEPILOT_SPEECH_PROVIDER` defaults to **empty**, `PROVIDERS` is
>   empty, and a server answers `speech.unavailable`.
> - The one provider this seam had sent audio to a vendor and was
>   removed, along with `meetings/live.py` and the live endpoints.
> - Notepad dictation and the meeting recorder both run locally now.
>   Neither calls this.
>
> **The tables, the lifecycle and the HTTP surface are kept**, and the
> rules below still describe them accurately: a row per request, a daily
> allowance, finalised events that are never rewritten, text sealed at
> rest. `tests/speech_provider.py` registers a stub so those rules stay
> tested — writing it found two members missing from the Protocol and a
> constant stranded in the provider file.
>
> What follows is the design record. Read it for **why the seam is shaped
> as it is**, not as a description of something a deployment runs today.

A reusable speech recognition capability: a session, the events it
produced, a provider-independent interface, and six routes carrying nine
operations. Two
features will use it — global voice input and the meeting recorder — and
in Phase 1 exactly one of them does.

---

## 1. Where it lives

```
backend/speech/
  models.py     SpeechSession, TranscriptEvent, three closed vocabularies
  sessions.py   the lifecycle: start, report, record, complete, expire
  events.py     reconciliation — no Django, no provider, tested as a table
  engine.py     the Protocol, the PROVIDERS map (empty), provider()
  stored.py     the one place an event's text is sealed and opened
backend/api/speech_views.py   the HTTP surface
```

Its own Django app rather than part of `meetings`, because a capability
two features need does not belong inside one of them — `quota.py`'s rule,
which this product learned by having `wallet/quota.py` count one feature's
bytes for twelve stages (R51) and `StorageUsage` sit on `WalletRepository`
for twenty-seven (R63). The assessment's §4 is the full argument.

**It performs no HTTP of its own.** The Soniox client, its retry policy,
its timeout, its status classification and its *never log the key* rule
are `meetings/soniox.py`'s, verified against the documentation in Release 2
Phase M and re-checked on 2026-12-26. `speech/providers.py` calls it. Token
grouping is `meetings/segments.from_soniox`, and language hints are
`meetings/languages.py` — all three reused rather than copied.

## 2. A session

One row per time somebody asked for speech recognition.

| Field | What it holds |
|---|---|
| `session_type` | `voice_input` or `meeting_recording` |
| `state` | one of eight, below |
| `transcription_state` | whether there is text, which is a different question |
| `provider` | which engine was asked. Never a key, a URL or a model |
| `language_hint` | what the owner said: `en`, `sw`, `mixed`, `unknown` |
| `detected_language` | what the engine found. Allowed to disagree |
| `client_reference_id` | an opaque id tying this row to the engine's usage log |
| `expires_at` | when the issued credential stops working |
| `created_at` / `started_at` / `ended_at` | the three moments |
| `claimed_audio_ms` | how much audio the client **says** it streamed |
| `credential_count` / `interruption_count` | how many keys, how many drops |
| `event_count` / `final_event_count` | how much was heard, how much settled |
| `failure_code` | a refusal code, worded at the edge |

**There is no credential column and there must never be one.** The
temporary key is handed to the client once and written down nowhere: a
column holding one would turn a single database read into provider
credentials and undo every property that makes a short-lived key safe to
hand to a phone.

**`claimed_audio_ms` is named for the claim it is.** The audio goes from
the device straight to the engine, so this server never sees it. The
figure a bill is checked against is the provider's own usage log, keyed on
`client_reference_id`. `duration_ms` beside it is computed from two
timestamps this server wrote itself, and when the two disagree the second
is the fact.

### The eight states

```
created ──▶ connecting ──▶ active ──▶ completed
   │            │            │   ▲         
   │            │            ▼   │         
   │            └──────▶ interrupted ──▶ reconnecting ──┐
   │                         │                │         │
   └──────────▶ failed ◀─────┴────────────────┘         │
               cancelled ◀───────────────────────────────┘
```

`TRANSITIONS` in `sessions.py` is the machine on one screen, spelled out
rather than inferred, because the rules are not uniform: an interrupted
session may be reconnected and a failed one may not.

Two refusals come out of it:

- **A settled session never reopens.** `completed`, `failed` and
  `cancelled` are terminal, so a late frame from a client that did not
  notice cannot add words to a transcript somebody has already been
  handed.
- **A client may not say `completed`.** That is what `finish/` means and it
  has a transcript behind it. Phase M's rule, kept.

**`cancelled` is not `failed`.** Somebody thinking better of a dictation is
the ordinary case, and filing it under *things that went wrong* would make
the failure count meaningless. The expiry sweep writes `cancelled` too, for
the same reason: an app killed mid-sentence is ordinary.

## 3. An event

§7's transcript event. `sequence` is contiguous from zero within a session,
assigned by `events.reconcile` and **never by a client** — a client that
chose its own could skip, repeat or reorder them, and the sequence is the
thing a consumer reconciles against. `UniqueConstraint(session, sequence)`
is duplicate prevention in the schema, so a race between two frames cannot
produce two rows at one position whatever the application layer believes.

### The five rules of reconciliation

`backend/speech/events.py`, and all five are held by
`tests/test_speech_events.py` as a table:

1. **A final event is immutable.** Once a sequence carries settled text,
   nothing replaces it — not a later frame, not a revision, not the same
   words twice.
2. **Provisional events are the tail, and the tail is replaced whole.**
   Every provisional row is retired on each frame and the new tail written
   in its place. This is what stops the duplication a naive append
   produces.
3. **Sequence numbers are assigned here.**
4. **Order is by the audio, not by arrival.**
5. **Nothing empty is stored.**

**Two watermarks, and the difference between them was a defect.** The mark
that protects settled text is where the *already stored* settled audio
ends. An earlier version advanced one mark as it walked the frame, which
meant two people talking over each other lost a line: the first speaker's
*"Ndiyo"* at 0–400ms moved the mark, and the second speaker's *"Ndiyo"*
across the same moment was dropped as a revision. It is not a revision —
nothing had settled when the frame arrived — and overlapping speech is
ordinary in a meeting. Found by the test that now holds it.

**A frame that loses a race is refused, not dropped.** Two frames
reconciling against the same state both claim a sequence and the uniqueness
constraint refuses the second; the client gets **409
`speech.events.raced`** and sends it again, which works because the next
reconciliation reads the row the other frame wrote. A 400 would tell it the
opposite — that there is something to fix about what it sent.

**Comparison happens on the plaintext.** `_as_events` decrypts, and
*compare the ciphertexts instead* is the obvious optimisation that would
silently disable rule 1: Fernet is randomised, so the same sentence sealed
twice is two different byte strings and no duplicate would ever match.

### What is encrypted, and why

`text_cipher` / `text_key_id`, through the same `fieldcrypt` envelope a
document number has used since Phase 2 Stage 2. Read it through
`speech/stored.py` and never off the model.

A note's body is in the clear on the server by design (D128) because the
product **searches** notes and a database cannot search what it cannot
read. Nothing searches a speech event, so the exception does not apply and
what is left is somebody's own words in a column. A server with no field
keys **refuses** rather than storing plaintext:
`speech.transcript.unstorable`, 503.

`speech.TranscriptEvent` is registered in `lifepilot_api/rotation.py` in
the same commit that creates the table, which is the whole of R82's lesson:
a column a field key writes and the rotation cannot see is a column the
operator drops a key out from under while `--check` reports that every row
is current.

## 4. The provider seam

The **eighth** in this project, and shaped like the seven before it: a
Protocol, named classes, a `PROVIDERS` map, a `provider()` that fails
loudly rather than quietly falling back.

```python
class SpeechProvider(Protocol):
    name: str
    sends_audio_offsite: bool
    supports_realtime: bool
    transcribes_files: bool
    detects_language: bool

    def configured(self) -> bool: ...
    def credential(self, *, ceiling_seconds: int, reference: str) -> dict: ...
    def stream_config(self, *, language: str | None, session_type: str) -> dict: ...
    def websocket_url(self) -> str: ...
    def reference(self) -> str: ...
    def heard_from(self, payload: object) -> list[Heard]: ...
```

**`heard_from` is the one place a provider's wire format is understood.**
Everything above it — the lifecycle, the views, the reconciliation —
speaks in `events.Heard`, which is what makes §4's *do not couple the
global voice-input interface to Soniox-specific classes* a property of the
code rather than a promise. The payload stops at the adapter.

**This seam arranges recognition; it does not perform it.** It takes no
bytes. Transcribing a file that already exists is the other seam
(`meetings/transcribe.py`, since Phase 2 Stage 9), and `transcribes_files`
is how a caller asks whether the same engine can do both — so a later
phase can route a post-recording transcription without this module
learning what a file is.

**There is no in-process option**, which is the honest difference from the
transcription seam: a whisper CLI can transcribe a file on this machine,
and nothing in-process can hand a phone a socket to stream into. A server
with nothing configured answers `speech.unavailable` — *you can still type
what you wanted to say*.

### What the two session types ask for

§6 says not to mix them, and `stream_config` is where that stops being a
slogan:

| | `voice_input` | `meeting_recording` |
|---|---|---|
| `enable_speaker_diarization` | **off** | on |
| `enable_endpoint_detection` | **on** | off |
| `enable_language_identification` | on | on |
| ceiling | 120 seconds | `storage.MAX_DURATION_MS` (D72's 90 minutes) |
| daily allowance | `LIFEPILOT_VOICE_SESSION_DAILY_LIMIT` (50) | `LIFEPILOT_LIVE_DAILY_LIMIT` (10) |

Diarization is for meetings because one person dictating an expense is not
two people. Endpoint detection is for dictation because for four seconds of
*"nimelipia umeme elfu ishirini"* it is the difference between a settled
sentence and a provisional one that never settles — nothing more is coming.

## 5. The credential

`POST /speech/sessions/{id}/start/` is the only endpoint in this module
that answers with something a client can authenticate elsewhere with. It is
throttled on its own scope, charged against a daily allowance, audited, and
the key is never written down.

Three documented properties, all from the provider's own API:

- **Temporary** — ten minutes, so a key copied off a phone stops working.
- **Single use** — it opens one connection, so a lifted key cannot be used
  beside the owner's own session.
- **Session capped** — dropped at *this product's* ceiling, not the
  provider's maximum, so a phone left streaming in somebody's pocket cannot
  bill indefinitely.

The server's own key never leaves the server, which is §5's *never place
permanent provider secrets in Flutter* and what Soniox's own guide says in
the same words.

**Why the audio does not come through this server.** The obvious design is
a relay — app to LifePilot to the engine — and it is the wrong trade here
for a reason about this deployment rather than about taste: the backend is
WSGI, and a relay needs ASGI, an ASGI server, a channel layer and a second
process in every deployment. `meetings/live.py` sets this out at length and
the reasoning is unchanged. What is given up is stated rather than hidden:
**this server never holds the live audio**, so a session's words arrive
from a client, and this server cannot prove they came from the engine
rather than from a client that made them up. The owner is the only person
who can write to their own transcript, and they can already edit it.

## 6. The endpoints

All under `/api/v1/`, all `IsAccountOwner`, all scoped with
`SpeechSession.objects.owned_by` — so somebody else's session is a **404
and not a 403**.

| Method | Path | What it does |
|---|---|---|
| `POST` | `speech/sessions/` | Create a session. No credential. |
| `GET` | `speech/sessions/` | This account's sessions, newest first. `?session_type=` narrows. |
| `GET` | `speech/sessions/{id}/` | One session's status (§9). |
| `PATCH` | `speech/sessions/{id}/` | Report `active`, `interrupted`, `failed` or `cancelled`. |
| `POST` | `speech/sessions/{id}/start/` | Mint a credential. Answers with it **once**. |
| `POST` | `speech/sessions/{id}/events/` | A frame of the engine's output. Answers with counts. |
| `GET` | `speech/sessions/{id}/events/` | The transcript events, and the settled `text`. |
| `POST` | `speech/sessions/{id}/finish/` | End it, with an optional last frame. Answers with the text. |
| `GET` | `speech/usage/` | Whether speech is available, and today's allowance. |

**Creating and starting are two requests**, because §6 asks for a `created`
state and because a row that exists before the provider is called is what
makes a failed credential *visible* to the person whose allowance paid for
it.

**Recovering from an interruption is `start/` again.** There is no resume
endpoint: a provider cannot reattach to a socket that has gone, so the
honest operation is the same one — a second credential, counted, with the
session moving to `reconnecting` and every settled word still there.

**A last frame and the ending are one request.** Two would let them be sent
apart, which is how a session ends up `completed` with its final sentence
missing.

**Post-recording transcription already exists** and is not duplicated here:
`POST /recordings/{id}/transcribe/` with `jobs.Kind.TRANSCRIPTION`, since
Phase 2 Stage 9.

## 7. Languages

Four hints, not two, from `meetings/languages.py`:

| Hint | What it means | What the engine is told |
|---|---|---|
| `en` | English throughout | `language_hints: ["en"]` |
| `sw` | Kiswahili throughout | `language_hints: ["sw"]` |
| `mixed` | Both, switching — the ordinary case here | nothing |
| `unknown` | Nobody said (the **default**) | nothing |

Omitting the key is how an engine is told to detect; sending `"mixed"`
would be sending a language code that is not one. A model told *this is
English* transcribes Kiswahili as confident nonsense, which is the worst of
the available failures — wrong and plausible.

The default is `unknown` and not `en`, so the common Kiswahili case is not
the one that needs configuring. **Nothing is translated**: what is stored is
what was said, in the language it was said in.

**Kiswahili being supported is not Kiswahili being good**, and that
sentence survived the move on-device almost word for word. It used to be
about a vendor listing `sw` with nobody having measured it. It is now
about the phone: Android's on-device recogniser lists Kiswahili on some
builds and not others, `LanguageSupport` reports **installed / absent /
unknown** rather than a boolean, and nobody here has measured accuracy on
Tanzanian speech. Live meeting transcription has no Kiswahili model at
all — the only published one is 650 MB and was judged too large to ship
untested. Risk R16 is narrowed, not closed.

## 8. Configuration

| Variable | Default | What it does |
|---|---|---|
| `LIFEPILOT_SPEECH_PROVIDER` | *(empty)* | Which engine arranges a session. **Nothing is implemented**; a server with nothing set answers `speech.unavailable`. |
| `LIFEPILOT_VOICE_SESSION_DAILY_LIMIT` | `50` | Dictations per account per day. |
| `LIFEPILOT_LIVE_DAILY_LIMIT` | `10` | Meeting sessions per account per day. |
| `LIFEPILOT_SPEECH_RATE` | `20/min` | The burst ceiling, as its own throttle scope. |
| `LIFEPILOT_FIELD_KEYS` | — | Required to store what was said. |
| `LIFEPILOT_RETAIN_SPEECH_DAYS` | `7` | How long a finished session is kept. |

A provider is resolved on every call rather than captured at import, so a
deployment that configures one needs no restart.

## 9. Privacy, retention and what is logged

- **Nothing is logged but counts.** The provider, how many events, how many
  settled, how long. Never a word, never a credential, in any line. Two
  tests hold it, and the one on `start/` matters most because that line is
  written on every single session.
- **A refusal carries a code, not the provider's text.** Their words are
  English and written for an engineer.
- **A finished session is kept seven days**, which is the second-shortest
  window in the retention policy. The row holds *what somebody said*, the
  caller was handed that text when the session ended, and a second copy
  afterwards serves nobody. A session still open is never swept at any age
  — `sessions.expire_stale` closes those, and a row removed while somebody
  was still streaming into it would be a transcript vanishing mid-sentence.
- **Deleting an account takes both tables.** Through the owner's own
  cascade, and `tests/test_purge_coverage.py` puts a row in each and fails
  if either survives.
- **Nothing is transmitted to an AI provider.** Speech recognition and
  interpretation are separate capabilities; this authorisation covers the
  first. The assistant and the minutes drafter are untouched.
- **Consent for meetings is unchanged.** `Recording.consent_acknowledged_at`
  is `NOT NULL` with no default and remains the gate for anything that
  records a room. A `meeting_recording` session type exists in the
  vocabulary and has no recording behind it until Phase 2, which is §10.

## 10. What Phase 1 deliberately does not do

- **No Flutter work.** §10 asks that the backend be *prepared*; the app
  keeps using `SpeechService` (the device recogniser) for dictation and
  `TranscriptionStream` for meetings, exactly as shipped.
- **No business records**, no AI interpretation, no second extraction
  path. The engine returns text.
- **The meeting recorder is not migrated.** It keeps `meetings.LiveSession`,
  because `session_payload`'s state vocabulary is a shipped contract that
  the Flutter app, `tests/test_app_contract.py` and `MeetingCode` all read.
  Changing `requested`/`streaming`/`finished` to
  `created`/`active`/`completed` is an **app** change, and shipping a
  backend its own client cannot read would be worse than the overlap.

  So for a time there are two session tables, and that is named rather than
  hidden. What keeps it small is that the duplication is **of the row, not
  of the logic**: both paths mint through the same client, parse with the
  same grouper, resolve language through the same module, and count against
  the same per-account allowance.

**The convergence happened by subtraction.** This proposed moving the
recorder onto `SpeechSession` and the provider client into `speech/`.
What actually resolved it was recognition moving on-device: the provider
is gone, `meetings/live.py` is gone, nothing mints a live session, and
`LiveSession` is exactly the read-only historical table this anticipated
— Rule 4 does not drop a table. The recorder posts its transcript to
`POST /recordings/{id}/transcript/` instead.

## 11. Testing

```bash
pytest tests/test_speech_events.py    # the reconciliation table, no database
pytest tests/test_api_speech.py       # the endpoints, the states, the credential
pytest tests/test_isolation.py -k speech   # two accounts, every path
pytest tests/test_purge_coverage.py   # deleting an account takes both tables
pytest tests/test_rotation.py         # the encrypted column is reachable by a rotation
```

**No test reaches a network.** The provider is mocked at `temporary_key`,
which is where `tests/test_api_live.py` mocks it and for the same reason:
what these tests are about is the endpoint around it. The base URL points
at a host that does not resolve, so a mistake fails rather than bills.

---

## 12. The app half

Phase 2. `docs/SPEECH_PHASE_2_DELIVERY.md` is that phase's report; this is
where the app's side of the engine lives.

```
features/voice/
  domain/dictation.dart          the state, the phases, and `joinDictation`
  domain/speech_session.dart     the server's models
  domain/speech_repository.dart  four requests: capability, create, start, finish
  data/api_speech_repository.dart
  data/mock_speech_repository.dart
  presentation/providers/dictation.dart   the microphone, the socket, the words
  presentation/widgets/dictation_sheet.dart   the component, and the button
```

**It is not the spoken-entry flow beside it.** `VoiceSession` and
`SpokenEntryController` dictate a *whole record* through the device's own
recogniser and hand the sentence to an extractor; this dictates *text into a
field* through the shared engine. Two states with one purpose would have
been one state doing neither job well — and a dictation that could hold a
draft is a dictation somebody eventually wires straight into a save, which
is the separation §5 of both directives insists on.

### Three requests, however long somebody talks

Create, start, finish. The words go straight to the provider over the socket
the server mints a key for, so the only traffic to LifePilot is the
session's bookends. `POST .../events/` exists for a client that wants the
transcript stored as it arrives; a field dictation does not — the user is
standing there reading it.

### The order in `DictationController.start` is the whole class

1. **What this server can do**, before anything opens.
2. **Permission**, before a session is created, so a refusal spends none.
3. **The session and the credential**, before the microphone.
4. **The socket, then the microphone** — a microphone opened first is a
   recording with nowhere to go.

`LiveTranscriptionController`'s order, for its reasons. Two rules from that
class are kept verbatim because both were paid for: **pause withholds the
chunks** rather than pausing the subscription (which buffers, so resuming
would send the paused seconds in a burst and bill for them), and **nothing
reads a `Ref` in a life-cycle hook** (the recorder is held in `build`).

### What the component guarantees

- **Nothing is erased on start.** The field's text is passed in, never
  reached for; append is the default and *replace* appears only once there
  is a transcript.
- **The listening indicator is `phase.isCapturing` and nothing else**, so a
  blocked microphone cannot draw one.
- **Provisional words are never inserted**, and are drawn outside the
  editable field so they cannot be usefully corrected.
- **A failure keeps the words.** A dropped stream or an unreachable server
  leaves the transcript on screen and insertable.

### Where the microphone is, and where it is not

Beside: a transaction's description, merchant and notes; a note's title and
body; a goal's name and note; a budget's note; a repeating entry's name and
note; a meeting's title and description; the assistant's question.

Never: an amount, a date, a dropdown, a repeating interval, a document
number or issuing authority, a profile name, a category name, a tag. §3 asks
for that absence as plainly as it asks for the rest, and
`test/voice/dictation_field_test.dart` asserts it of the amount field.

### Nothing waits on the microphone handle

`_release` cancels the audio subscription and **lets go** of the platform's
discard. Awaiting it deadlocked `stop()`: `_release` is reachable from
stopping, from a stream error and from disposal, and two of those can run at
once — a probe showed the discard entered twice with the first continuation
never resuming, leaving the sheet on *Finishing…* with the transcript
already in hand.

---

## 13. Voice-driven life management

Phase 3. `docs/SPEECH_PHASE_3_DELIVERY.md` is that phase's report.

§2 asks for three stages kept apart, and they are three layers:

| Stage | What it does | Where |
|---|---|---|
| **A** recognition | audio → text | `speech/`, Phases 1–2 |
| **B** interpretation | text → intent + fields | `intent.py`, `when.py`, `spoken_notes.py`, `voice.py` |
| **C** confirmation | fields → a record somebody confirmed | the screens that already exist |

Stage C has **no new screen**, deliberately: a transaction, a budget and a
goal already have a spoken review screen, and a note already has an editor
that shows a title, a body and a reminder and saves through the Notepad's
own API. A screen of this feature's own would have been a second note form
to keep in step with the first.

### Which part of LifePilot a sentence is about

`src/lifepilot/intent.py`, and the whole module is a precedence:

    question > reminder > note > goal > budget > transaction

Four steps of that order exist because of a sentence that is wrong without
them:

- *"How much did I spend this month?"* carries `spend`. Read as a
  transaction it opens a form asking somebody to confirm an expense they
  were asking about.
- *"Remind me to pay the rent on Monday"* carries `pay`. Read as a
  transaction it **files money nobody has spent yet**, which §3 forbids
  outright.
- *"Create a note about my budget"* carries `budget`. Read as a budget it
  changes what the app calls overspending.
- *"Add a goal to save for a car"* carries both a saving word and, in
  Kiswahili, a budget one. A goal is the more specific.

This is Phase Q's D462 in a new place — when two cues fire, the one whose
mistake is worse loses.

**A question is recognised by how a sentence opens**, because speech has no
punctuation. The marker has to be in the first four words, or it is
somebody using the words in passing: *"I spent twenty thousand, which is
not how much I meant"* is not a question. Kiswahili's own interrogatives are
the exception — *kiasi gani* is interrogative wherever it appears, and is
matched as a **pair**, because `kiasi` alone means *amount*.

**Nothing is guessed.** A sentence with no cue comes back as `intent: null`
and the app offers the choice in a tap. Reading it as the commonest intent
would cost somebody a form to cancel.

**The spending words are not copied.** The transaction cue is read out of
`voice._SPENT | voice._RECEIVED` at import, because a second list of
spending words is a second answer to *is this an expense*.

### When a reminder fires

`src/lifepilot/when.py` is a **forward**-looking date and time reader, and
that direction is why it is not a branch in `voice._date_in`: that one reads
the date of money already spent and says in its own code that *"a date in
the future is a misheard date, not a plan"*. Every weekday name is in its
vague list, because *"on Monday"* about a payment means the Monday that has
gone.

Two things are reported rather than resolved, which is §5's *ask the user to
clarify*:

- **A bare hour.** *"At ten"* is ten in the morning or ten at night, so it
  comes back with `meridiem` and the screen asks.
- **A weekday with no week.** *"Monday"* on a Monday is today or in seven
  days; the next one that is not today is assumed, and `next_week` says so.

**Kiswahili counts hours from dawn.** *Saa nne asubuhi* is **ten** in the
morning, not four: the Swahili clock starts at sunrise, so its hour N is
N + 6. The introducing word says which reckoning is in use — `saa` for one,
`at` for the other. This was wrong in the first version of the module *and
in the test that passed over it*, which asserted 04:00 for the same reason
the reader produced it.

### A note, and a reminder

`src/lifepilot/spoken_notes.py`. **The body is every word that was said and
the title is a shortening of it** — §4's *title and content extraction* read
the way that loses nothing. So *"Create a note about the new business idea"*
becomes a title of *"The new business idea"* over a body of the whole
sentence, which looks redundant and is honest: the user edits either, and
nothing has been deleted to make room for a guess.

**A reminder is a note with a time on it**, which is the owner's decision for
this phase: there is no Tasks module, §1 forbids duplicating one that does
not exist, and `Note.remind_at` carries four of §5's five fields. The fifth,
**priority, is absent rather than invented** — a number stored nowhere would
show on a confirmation screen and then vanish.

### `POST /api/v1/voice/interpret/`

One sentence in; the intent and the reading for that intent out. It
**dispatches** to the three extraction readers rather than being a fourth,
so a client that already handles `/voice/transactions/extract/` handles this
too — which is what makes the review screens reusable instead of rewritten.

A question comes back **unanswered**, with the sentence: the assistant
answers questions, through its own endpoint, with its own permissions and
its own allowance. §11 asks that speech-recognition cost and AI
interpretation cost stay distinguishable, and two endpoints is how that is
kept honest. `interpret` never calls the assistant, and a test holds it.

### The currency, which was wrong

§3 says *do not assume all spoken amounts are in TZS; use the user's
selected currency unless the user explicitly specifies another.* The server
has taken a `currency` since Release 2 Phase L and **the app never sent
one**, so a Kenyan account's *"I spent forty five thousand"* came back as
TZS 45,000. The app now sends the profile's code on every extraction, and
what a sentence names still wins over it.
