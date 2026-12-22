# Release 2 Phase Q — Phase 3 completion report

§14 of the AI-Powered Meeting Intelligence directive asks for a complete
implementation summary with actual test results and outstanding issues.
This is it.

**Every figure below was produced by running the command beside it.**
Nothing here is asserted from reading code, and §13's *do not claim tests
passed unless they were actually executed* is honoured by that being the
only kind of claim this file makes.

---

## 1. What was already there, and what this phase added

The directive is written as though summaries, minutes, decisions and
action items are new. **They are not.** Phase 2 Stage 10 built all four:
`Minutes` holds an editable body, `MinutesItem` holds decisions, actions
and risks, each citing the segment it came from, each editable, the set
approvable and exportable.

So §1's *do not create duplicate modules* and §15's prohibitions are
honoured by extension, not by restraint. What follows is what was
genuinely absent.

| § | Was | Now |
|---|---|---|
| **2** | one summary | short **and** detailed, plus topics and points as cited items, plus regenerate |
| **3** | minutes with decisions/actions/risks | …with agenda items and discussion points above them |
| **4** | an item with text and a state | …with a description, a related topic and a **review status** |
| **5** | an action with a name and a due date | …with a **priority** |
| **6** | — | scoped to action items — see §3 of this report |
| **7** | approval writes a note | …plus summary, items and transcript excerpts, with duplicate prevention |
| **8** | a financial assistant | …answering §8's seven meeting questions, in the same conversation |
| **9** | markdown and text | **unchanged** — see §6 of this report |
| **10** | title search | …plus transcript, speakers, summaries, topics, decisions, actions, and four filters |
| **11** | citations, encrypted at rest | …plus a review status, and a redraft that preserves edits |
| **12** | daily allowances | unchanged and reused — see §5 of this report |

---

## 2. Three things the directive assumed that do not exist

These were put to the owner before any code was written, and the answers
shaped the phase.

**There is no Tasks module.** No app, no feature folder, no `class Task`
anywhere in the repository. §6 says *use the existing Tasks database
models, APIs, permissions and UI* and §15 says do not duplicate Tasks —
there was nothing to use or duplicate. The owner chose to **scope §6 to
the action items that already exist** rather than build a Tasks module,
and §3 of this report is what that means in practice.

**There is no subscription system.** `api/account.py`'s own docstring
says so: *"this product bills, no plan exists… It arrives with the
subscription phase."* §12's *if available* resolves to not available. The
owner chose to reuse the daily allowances already in place rather than
build plans.

**No model provider is configured in any seam.** Both the assistant and
the minutes drafter run the in-process default, which is rule-based. The
owner chose **seam only, no cloud provider** — so every §2 and §8
structure is built against the seam and the shipped behaviour is the
extractive one. Which engine may read a room's words remains R5, R13 and
R49, unanswered rather than answered on somebody's behalf.

---

## 3. §6, as scoped

What the directive asks for, and where each piece is:

| §6 asks | Where it is |
|---|---|
| Select action items | the minutes screen lists them under *Action items* |
| Edit task details | the item card's edit field, since Stage 10 |
| Confirm task creation | **confirm/reject**, new in this phase |
| Set a due date | `due_on`, since Stage 10 |
| Assign a priority | **new in this phase** |
| Track task status | `state` — open, done, dropped — since Stage 10 |
| Navigate to the source meeting | the citation line, tappable, since Stage 10 |
| Prevent duplicate task creation | an item is a row of its minutes and cannot be created at all |
| Never create tasks without user confirmation | nothing creates one: a provider extracts, a person confirms |

What is **not** there is a Tasks module — a separate list, reachable from
the bottom bar, holding tasks from any source. That is new product
surface the directive assumes already shipped, and it is the owner's to
ask for.

---

## 4. The decision worth reviewing hardest

**A provider cannot mark its own homework, and that is structural.**

§5 says *if an owner or due date is unclear, request user input instead of
inventing one*. The same argument covers the two columns a draft could
otherwise fill: `priority` and `review`. `minutes.resolve` **discards
both**, so there is no path from a provider to a confirmed item or to an
urgent one.

That is enforced in the rules module, where it is tested as a table, and
again end to end through the API — a deliberate duplication, because the
rule is the point of §11 and a convention a future call site could forget
is not a rule.

**`review` is not `state`.** An action nobody has verified and an action
nobody has started are both `open`. Conflating them would lose exactly
what §11 is about, which is why there are two columns, two vocabularies
with no shared value, and a `counts.unreviewed` figure on every payload.

---

## 5. §12, honestly

What exists and is reused:

- **A daily allowance per expensive operation**, counted from the job
  table rather than from a counter that could drift — ten minutes drafts,
  fifty assistant questions, both settings.
- **A redraft counts against it**, because drafting is the operation that
  hands a whole meeting's words to whatever is configured to read them.
- **Background processing and retries**, which `jobs/queue.py` has had
  since Phase 2 — per-kind stale windows, heartbeats, and a classification
  of which failures are worth retrying.
- **Cost recorded per job**, in segments of transcript, which is what a
  drafting provider is billed for.

What is **not** there:

- **Token tracking.** There is nothing to count tokens for: no provider in
  any seam speaks to a model. The column would be a column of zeroes, and
  a figure that is always zero reads as *free* rather than as
  *unmeasured*.
- **Plans or tiers.** The owner's decision, above.

---

## 6. §9, and why it is unchanged

§9 asks for PDF and DOCX *where existing infrastructure permits*. Taken
at its word, it does not permit it yet, and the honest thing is to say so
rather than ship something that renders.

- **PDF exists, and is statement-shaped.**
  `lifepilot_api/documents.py` writes PDF and XLSX from a `Document` of
  rows with amounts, a currency and totals. Minutes are headings, cited
  sentences and prose. Bending one into the other would produce a
  financial statement layout holding meeting text, with a meaningless
  currency field — which would render, and would be worse than markdown.
- **DOCX does not exist at all.** The writers are PDF and XLSX. DOCX is a
  new dependency and a new extra.
- **D78 is therefore still standing**, for a narrowed reason: not *nobody
  wants a PDF*, but *the renderer this product has is not the renderer
  this document needs.*

What it would take: a minutes-shaped document type beside the
statement-shaped one in `documents.py`, sharing the brand, the fonts and
`available()`; plus `python-docx` behind a `[reports]`-style extra for the
second format. Bounded work, and not work to do in the last hour of a
phase.

Markdown and plain text are unchanged and still cover *transcript,
summary, minutes, decisions, action items* — §9's five contents, in two
of its formats.

---

## 7. What was tested, and the figures

### Run on 2026-12-22

```
pytest                                    3995 passed, 23 skipped
flutter test --exclude-tags golden        4039 passed
flutter analyze                           No issues found
makemigrations --check                    No changes detected
```

**The Flutter count is unchanged from Phase P**, and that is worth a
sentence rather than looking like nothing happened. Two assertions were
*consolidated* as the cards grew: the citation gate became a loop over
each section rather than a single count of three, and the reading-order
test became one list of five. Both are stronger statements than what they
replaced — see §9 below.

### New test files

| File | Tests | What it holds |
|---|---|---|
| `tests/test_meeting_questions.py` | 38 | which of §8's seven questions was asked, as a table in both languages |

### New tests in existing files

- `tests/test_minutes.py` — 17, for the two new kinds, the precedence
  direction, the two fields no provider may set, and the review/state
  distinction.
- `tests/test_api_minutes.py` — 40, across five classes: the two
  summaries, reviewing an item, regenerating a draft, filing a meeting
  into the Notepad, and asking the assistant about a meeting.
- `tests/test_api_recordings.py` — 14, for §10's search and its filter.

### What §13 asked for, and where it is

| §13 asks | Where |
|---|---|
| Meeting summary generation | `TestTheTwoSummaries`, and the drafter's own tests |
| Meeting minutes | `tests/test_api_minutes.py`, since Stage 10 |
| Decision extraction | `TestTheTwoNewKinds`, `TestWhatASentenceAnnouncesItselfAs` |
| Action item extraction | the same, plus `TestFindingWhoIsResponsible` |
| Task creation | §3 of this report — scoped to items, tested as items |
| Duplicate prevention | `test_saving_it_twice_leaves_one_note`, and the redraft tests |
| Notepad integration | `TestSavingAMeetingToTheNotepad` (12) |
| AI meeting assistant | `TestAskingAboutAMeeting` (10) + `test_meeting_questions.py` (38) |
| Transcript references | `test_every_line_of_the_answer_carries_a_timestamp`, and every citation test |
| Exports | unchanged, and the existing export tests still pass |
| User ownership | `tests/test_isolation.py` classifies all three new endpoints |
| AI provider failures | the existing `liar` fixture, and the seam tests |
| Long transcript processing | the ceilings in `RecordingSearch` and `meeting_answers`, tested |

---

## 8. Seven gates fired, and every one was right

Not a single one was wrong, and two of them caught defects I would not
have found by reading:

1. **`OwnedManager` refused an unscoped query.** The first version of the
   search read `Minutes.objects.filter(...)`, which has no unscoped
   queryset — it failed at runtime rather than quietly reading across
   accounts.
2. **The app's vocabulary had to learn the two new kinds**, and
   `TestTheAppAgreesWithTheServer` failed until both the enum and the
   reading order did.
3. **Every text column in `meetings` must be classified** as encrypted or
   deliberately clear, with a reason. Four new ones, and the topic label
   was the one worth a second's thought — short, and a heading, which
   makes it look like metadata. It is not.
4. **The key rotation must reach every cipher.** Three new ones, each
   with a `Column` in the same commit, or an operator drops a key
   believing they are done (R82).
5. **The purge must leave no row behind.** `MeetingNote` is two joins
   from the account in two directions and has an owner column through
   neither — exactly the shape that gate exists for.
6. **Every endpoint must be classified and documented.** Three new paths,
   three entries in `test_isolation.py`, three sections in
   `API_REFERENCE.md`.
7. **The rule modules import no Django.** Two new pure modules, both
   registered.

And a layout sweep found a **48-pixel overflow** at 1.0× on a 320px
phone: a label plus three priority buttons in a `Row` is four intrinsic
children, which is this repository's oldest layout lesson. They are
`Wrap`s now. No screenshot would have caught it.

---

## 9. Defects found in code this phase did not write

Three, all in my own new readers, all found by tests rather than by
reading:

1. **`speaker_in` ate the subject in Kiswahili.** It skipped the first
   word, on the reasoning that every question opens with a capitalised
   *"What"* — true of English, wrong about a language that puts its
   question word at the end. *"Asha Mwinamira alisema nini?"* answered
   about somebody called Mwinamira.
2. **A Kiswahili question got an English answer.** `respond` lets the
   question's language win over the app's setting; the meeting path does
   not go through `respond`, so the rule had to be repeated rather than
   inherited.
3. **A meeting question about a speaker was not recognised**, because the
   word list had *said* and not *say*.

And one correction to a test rather than to code: **three §10 tests were
skipping**, because the transcription fake says *"habari za asubuhi"*,
which is a greeting and not a decision. They seed a transcript that
announces things. A test that skips reads as covered and is not.

---

## 10. Outstanding

1. **§9's PDF and DOCX.** §6 of this report has the detail and what it
   would take. This is the largest single gap.
2. **No Tasks module**, by the owner's decision. §3 of this report.
3. **No model provider**, by the owner's decision. Every §2 and §8
   structure exists and the shipped answers are extractive — which means
   a short summary and a detailed summary both start **empty** and a
   person writes them. That is honest and it is not what somebody reading
   §2 expects.
4. **No token tracking**, because there is nothing to count. §5 of this
   report.
5. **A transcript search decrypts every segment per request.** Bounded at
   fifty meetings and two hundred segments each, and `complete` says when
   a ceiling was reached — but there is no debounce on the field, so a
   client typing fast asks repeatedly.
6. **`MAX_MEETINGS` is twenty for the assistant and fifty for search**,
   and neither figure was measured. They are guesses bounded by what a
   person plausibly has, in the shape this repository's notes warn
   about — *a reclaim window is a guess*.
7. **Kiswahili quality is still unmeasured** (R16), now across three more
   phrase tables.
8. **The app does not yet surface §2's regenerate, §7's save-to-Notepad
   or §10's cross-meeting search.** The server has all three and the data
   layer reads them; the screens for them are not built. §4 and §5's
   review controls **are** on screen, which is what §6 asked for.

Item 8 is the honest boundary of this phase: **the backend is complete
for §§2–8 and §10, and the Flutter work is complete only for §§4–6.**

---

## 11. Production deployment requirements

Nothing new is required, which is a consequence of the owner's three
decisions rather than an accident.

- **Two migrations**, both additive and neither needing a backfill:
  `meetings/0008_phase_q_meeting_intelligence` (four columns, three of
  them encrypted) and `meetings/0009_phase_q_meeting_notes` (one table).
- **No new setting is required.** `LIFEPILOT_MINUTES_DAILY_LIMIT` and
  `LIFEPILOT_ASSISTANT_DAILY_LIMIT` already exist and already default.
- **No new credential**, because no provider was added.
- **`LIFEPILOT_FIELD_KEYS` is now load-bearing for three more columns.**
  A server with no field key already failed to store a transcript; it now
  also fails to store a description, a topic label or a short summary,
  which is the same refusal reaching further.
- **`rotate_field_keys` has three more columns to walk.** An operator
  mid-rotation should finish it before deploying, as always.
