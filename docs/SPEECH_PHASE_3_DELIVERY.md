# Phase 3 completion report — voice-driven life management

> §14's report. `docs/SPEECH_ENGINE.md` §13 is the architecture it describes;
> Phases 1 and 2 have their own reports beside this one. Measured on
> 2026-12-26.
>
> **Phase 3 stops here and waits for review.** §14's last line.

---

## 1. Implementation summary

§2's three stages, kept apart:

| Stage | Built when | What it is |
|---|---|---|
| **A** recognition | Phases 1–2 | the shared Soniox engine, a session, the dictation sheet |
| **B** interpretation | **this phase** | `intent.py`, `when.py`, `spoken_notes.py` and one endpoint |
| **C** confirmation | already existed | the review screens, which were reused rather than rebuilt |

Stage B is the only new one, and that is the honest shape of this phase:
asking *which part of LifePilot a sentence is about* was the missing
question. Everything after it — reading an amount, a category, a date,
reviewing it, confirming it, saving it through the real API — has worked
since Release 2 Phase F.

**Stage C has no new screen, deliberately.** §1 forbids duplicating modules,
and a transaction, a budget and a goal already have a spoken review screen
while a note already has an editor showing a title, a body and a reminder.
A confirmation screen of this feature's own would have been a second note
form to keep in step with the first.

## 2. Backend changes

**Three engine modules**, all pure — no Django, no clock, no database:

- `src/lifepilot/intent.py` — which module a sentence belongs to, by a
  precedence that is the whole module.
- `src/lifepilot/when.py` — a **forward**-looking date and time reader.
- `src/lifepilot/spoken_notes.py` — a sentence as a note or a reminder.

**One endpoint**, `POST /api/v1/voice/interpret/`, which dispatches to the
three extraction readers rather than being a fourth. It answers with their
payloads plus `intent`, so an existing client handles it unchanged.

Nothing else on the server changed. No provider, no seam, no allowance, no
throttle scope: `interpret` creates nothing and reads nothing, so it spends
no allowance of its own and rides the `voice` scope with its siblings.

## 3. Flutter changes

- `features/voice/domain/interpreted.dart` — the reading as one value.
- `interpret` on both voice repositories, with the budget and goal payload
  mappers **factored out** of their endpoints so both callers share one.
- `SpokenNoteButton` in the Notepad: dictate → interpret → the note editor,
  seeded.
- `AppSnackbar.offer` — the info tone with an action, which the design
  system did not have.
- **The account's currency is now sent** with every spoken sentence.

## 4. Database changes

**None.** No table, no column, no migration. A sentence is read and thrown
away; what is stored is the record the user confirms, through the API they
would have used by hand.

## 5. API changes

One endpoint added (`POST /voice/interpret/`) and one request field now
populated by the app (`currency`, which the server has accepted since
Release 2 Phase L). Nothing removed, nothing renamed, no response shape
changed — the money readings come back exactly as the three existing
endpoints send them.

## 6. Supported voice workflows

| Workflow | State | Where it is proved |
|---|---|---|
| Voice → expense / income | works | `test_api_interpret.py`, Phase F's suites |
| Voice → budget | works | `test_api_interpret.py` |
| Voice → goal | works | `test_api_interpret.py` |
| Voice → note | works | `test_api_interpret.py`, `spoken_note_test.dart` |
| Voice → reminder | works | the same, plus `test_when.py` |
| Voice → AI question (routed) | works | `test_api_interpret.py` |
| Voice → AI question (asked) | **shipped in Phase 2** | the mic on the assistant's composer |
| Dictation into any field | shipped in Phase 2 | `dictation_field_test.dart` |

**What "works" means here**: the sentence is transcribed, the intent is
read, the fields are extracted, and a confirmation screen shows them before
anything is saved. Each is tested at the level it was built — the readings
by corpus, the dispatch over HTTP, the routing in the app.

**What is not claimed**: that a real microphone, a real socket and a real
provider produce these sentences end to end. No test speaks. See §11.

## 7. Language support, and verified limitations

English and Kiswahili throughout, and the corpora are the evidence rather
than the claim: 40 sentences in `tests/test_intent.py` and 10 in
`tests/test_spoken_notes.py`, interleaved so a change that helps one
language and breaks the other fails next to the case it broke.

Two Kiswahili-specific things are handled and were **wrong first**:

- **The clock counts from dawn.** *Saa nne asubuhi* is ten in the morning,
  not four. The first version of `when.py` read it as four **and the test
  asserted four**, because the same mistake was made twice an hour apart by
  somebody who knew better.
- ***Kiasi gani* is interrogative anywhere**, not only at the start, and is
  matched as a pair because `kiasi` alone means *amount* — *"kiasi cha elfu
  kumi"* is "about ten thousand" and asks nothing.

**Not verified**: recognition accuracy on real Tanzanian speech. R16 stands
exactly where Phase 1 left it — a vendor's language table is a claim about
coverage, not a measurement, and nobody here has made one.

## 8. Security measures

Nothing new was needed, which is itself the report: every path added here
goes through the existing ownership, authentication and refusal machinery,
and `interpret` holds no data at all.

- **Ownership**: `IsAccountOwner`, and the endpoint is classified in
  `tests/test_isolation.py` as *creates nothing, stores nothing* — which the
  gate now checks it is.
- **No meeting transcript reaches an external AI provider.** §2 and §7 are
  explicit, and this phase adds no provider to any seam: the assistant's is
  still unimplemented, the minutes drafter is still the local extractive
  one, and `interpret` never calls either. R5, R13 and R49 are unchanged.
- **A question is routed, not answered.** `interpret` hands the sentence
  back; the assistant answers it through its own endpoint, with its own
  permissions. A test asserts the assistant's provider is never constructed
  from `interpret`.
- **Nothing is logged.** The three readers log nothing at all, and
  `api/voice.py`'s existing rule — never the transcription, never the
  extracted amount — covers the new view.

## 9. Usage controls

Reused, per §11, and none added:

- the `voice` throttle scope, shared with the three readers;
- the daily speech-session allowances from Phase 1, counted per session
  type;
- the dictation ceiling (two minutes) and the meeting ceiling (ninety).

**Speech-recognition cost and AI-interpretation cost stay distinguishable**
because they are two endpoints with two allowances: `interpret` is free of
provider cost — it is a word-list reader in Python — and the assistant's
allowance is spent only when somebody actually asks it something.

## 10. Automated test results

```
pytest                               4249 passed, 23 skipped   (3m 18s)
flutter analyze                      No issues found
flutter test --exclude-tags golden   4150 passed          (11m 00s)
```

New this phase: **103** engine tests (`test_intent.py` 52, `test_when.py` 26,
`test_spoken_notes.py` 25), **23** endpoint tests
(`test_api_interpret.py`), **18** Flutter routing tests
(`spoken_note_test.dart`) and one more in
`api_voice_repository_test.dart` for the currency.

**Three defects were found by these tests and one by re-reading:**

- **The Swahili clock**, above — found by re-reading a docstring against its
  own test.
- **Three cue gaps**, found by the corpus: §6's *"complete my research
  proposal by March"* carried no goal word, §5's *"create a task to…"*
  carried no reminder word, and *"nimelipa kiasi gani"* read as a
  transaction because the interrogative was at the end.
- **A gate a comment could trip**: the first version of *the spending words
  are not copied* searched the module's source text and failed on its own
  docstring, which cites the word while explaining why it does not list it.

## 11. Outstanding issues

- **Nothing has spoken end to end.** Every test mocks recognition, per §12,
  and the provider's socket has never been opened from a field by a real
  device. This is Phase 1's and Phase 2's limitation unchanged, and it is
  the first thing to do with a key and a phone.
- **There is no Tasks module**, so §5 is scoped to note reminders by the
  owner's decision, recorded in this session. A spoken task becomes a note
  with `remind_at`; there is no task list, no *done* state and no priority.
  §6's *"help me plan my weekly activities"* has no destination at all and
  is **not** implemented.
- **§9's voice history has no screen.** `GET /speech/sessions/` lists
  sessions with timestamps, state, language and counts — the data §9 asks
  for — and no screen shows it; *source module* is not recorded at all,
  which would need an additive column.
- **One app path, not six.** Speaking a note works from the Notepad. The
  other intents are *routed* from there — the app says what it heard and
  offers the right screen — but there is no single "speak anything" entry
  point on the dashboard; a user still chooses the module first for money.
- **Duplicate prevention for notes is the Notepad's**, which has none of its
  own: §4 asks for it and what exists is that nothing is created until
  somebody saves, so a repeated sentence makes a second note exactly as a
  repeated tap would. Not a regression, and not the guarantee §4 asks for.
- **`features/voice` imports `features/meetings`** for two device seams,
  unchanged from Phase 2 and still wanting those seams in `core/`.

## 12. Production readiness assessment

**Not ready to deploy, and the reasons are specific rather than general.**

What is ready: the engine modules and the endpoint are tested, the ownership
and refusal paths are the existing ones, no migration is pending, and both
suites pass.

What is not:

1. **No provider key has ever been used.** Soniox is configured by an
   environment variable that is unset in every environment this code has run
   in. Until a key is set and a real session streams, the integration is
   verified against mocks only — which §14 forbids calling *working*.
2. **No PostgreSQL run** against Phase 3. Nothing here is dialect-specific
   (no table, no query), but the nightly is what proves that, and it has not
   run on this branch — `on.push` is `branches: [main]`.
3. **Kiswahili accuracy is unmeasured** on real speech (R16).
4. **Paid services are not activated**, per §14, and nothing in this phase
   turns one on: the default transcription provider is still `local` and the
   default assistant provider is still the in-process one.

The honest summary: this phase is **reviewable and mergeable**, and a
production deployment needs a key, a measured Kiswahili sample, and a
nightly run — in that order.
