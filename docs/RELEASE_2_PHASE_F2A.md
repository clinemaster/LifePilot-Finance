# Release 2, Phase F2a — the app's side of a spoken budget or goal

Phase F2 of `PROPOSED_RELEASE_2_FINANCE_EXPANSION.md` is *"the two
screens, reusing `VoiceSession` unchanged"*. This is the half underneath
them: the domain types, one controller for three kinds of sentence, both
repositories, the mock, and the contract gate. **No screen and no route**
— those are F2b.

Split for the same reason Phase D was split into D1 and D2: this half is
independently green and gates nothing until there is a screen, so landing
it separately keeps the screen work from being reviewed alongside a
refactor of the microphone controller.

---

## 1. What was built

- **`SpokenDraft`**, the interface `VoiceSession` now holds, and
  `SpokenBudget` / `SpokenGoal` beside `VoiceExtraction`.
- **`BudgetDraft` and `GoalDraft`**, each in the feature whose record it
  drafts, matching `TransactionDraft`.
- **`VoiceField` gains `name`, `target`, `deadline`, `month`** — one enum
  across all three kinds of sentence, matching the server's one `_ASKED`
  catalogue.
- **`SpokenEntryController`**, the shared base, with `VoiceController`,
  `SpokenBudgetController` and `SpokenGoalController` over it.
- **`VoiceRepository` reads three kinds of sentence**, implemented in both
  the API repository and the mock.
- **`wireSpokenBudget` and `wireSpokenGoal`**, compared against the real
  payloads by `tests/test_app_contract.py`.
- **Four ARB keys** in both languages.

---

## 2. One controller, because a second microphone is the risk

`VoiceController` was 394 lines and only three of them were about a
transaction. Everything else — asking for permission, the one-second
silence check that refuses to let a recogniser guess at silence, the
ticker, re-reading a corrected transcript, the double-tap guard, closing
the microphone on dispose — is identical whatever the sentence was about.

So `readSentence` is abstract and is **one line in each of the three
subclasses**, and the microphone life cycle exists once. That is not
tidiness: a second copy of it is a second place a microphone can be left
open behind a screen that has forgotten about it, which is the worst
thing this feature could do.

**Three providers, not a family keyed on the kind.** The state a
controller holds is a microphone and a half-finished record; one instance
serving two screens would carry a spoken budget into the goal screen the
moment somebody backed out of one and into the other.

**The session holds a `SpokenDraft`, and the screens narrow.** The
transaction review screen is the one that asked for a transaction, so it
is the one entitled to say so — `extraction is! VoiceExtraction` renders
nothing rather than throwing, because no state produces a mismatch and a
screen is not the place to prove it. `flutter analyze` found all seven
call sites that had to make that choice, which is what made this safe to
do at all.

---

## 3. The `bills` regression, a third time

Phase F1 found `voice._CATEGORY_WORDS` still pointing twelve words at
`bills` after Phase E retired that id. **There is a third map**, and it
had the same ten:
`TranscriptReader.categoryWords`, the Dart reader the mock plays the
server with. `bills` is `retired: true` in the app's own catalogue, so a
review build filed somebody's electricity bill under a category **no
picker could show back** — on the one screen whose entire purpose is to be
corrected before saving.

Three maps over one taxonomy, and Phase E's rule — *retiring an id means
re-pointing the keyword rules that fed it* — was honoured in exactly one
of them:

| Map | What it files | Re-pointed |
|---|---|---|
| `categorize.py`'s seeded rules | an imported description | Phase E |
| `voice._CATEGORY_WORDS` | a spoken sentence, on the server | Phase F1 |
| `TranscriptReader.categoryWords` | a spoken sentence, in the app | **this phase** |

Both halves now have a gate, and each is the class rather than the case.
`tests/test_api_voice_plans.py` reads the Python map against
`categories.offered`; `test/voice/transcript_reader_test.dart` reads the
Dart map against `TransactionCategories` and fails on a destination that
is missing **or retired**. The map was made public for that, with a
docstring saying why.

Two shipped tests had pinned the old answer and were the half that was
wrong: `voice_flow_test.dart` expected the form to show **"Bills"** after
a sentence about *umeme*, and the reader test expected the id. Both now
say *Power and water*.

And one word was simply missing: `usafiri`, the ordinary word for
transport, which the Python map has and this one did not. Added rather
than worked around, because the sentence it broke is one somebody would
actually say.

---

## 4. Decisions

**D409** — `VoiceSession` holds a `SpokenDraft`, and one controller
serves three kinds of sentence. The microphone life cycle is written
once; `readSentence` is the only difference.

**D410** — one `VoiceRepository` with three readings, mirroring the
server's one seam with three readers. Three repositories would have been
three copies of the refusal mapping, the device's date and the
Kiswahili unreachable sentence — and that last one is the half this
project treats a missing copy of as worse than no translation.

**D411** — `SpokenGoal.nameWasPlaced` is read from the server's
`confidence.name`, never inferred from the name being non-empty. The app
does no reasoning of its own about how sure a reading is, which is the
same rule `uncertain` has followed since Phase 17.

**D412** — a placed name does not block the save. It marks the field; the
button still works. Marking it uncertain instead would make
`isReadyToSave` false for every goal there could ever be.

---

## 5. Tests

`flutter analyze`: 0 issues. `flutter test`: **3224 passed** (3176
before), with the goldens excluded as CI excludes them. `pytest`: 3117
passed, 22 skipped — unchanged in count, since the contract gate gained
two comparisons rather than two tests.

New:

- `test/api/api_spoken_plan_repository_test.dart` — 19 tests. The three
  properties that differ from the transaction reader's mapping are each
  one of them: `month: null` stays null, `target_date: null` is never
  filled in with today, and *placed* is read rather than guessed.
- `test/voice/transcript_reader_test.dart` — 29 more, covering the mock's
  two readings plus the retired-category gate (46 tests before, 75 after).
- `tests/test_app_contract.py` builds both new payloads and compares both
  fixtures against them, names and types, to any depth.

The contract gate caught one thing worth keeping: `wireSpokenBudget`'s
`month` defaulted to `null`, and **a null default tells a type gate
nothing**. Rather than name it in `UNTYPED`, the default became a month
string — the server does send one — and the null case is held explicitly
by the repository test. A fixture exists to describe the payload's shape,
and a field whose type nothing can read describes nothing.

### And breaking it found a hole in the gate itself

Ten breaks, each applied to the shipped code and restored byte for byte.
Nine were caught at once. The tenth — *a fixture names a key the server
does not send* — **passed**, and the reason is the shape of defect this
whole suite exists not to be.

`_fields_in` matched a fixture's keys with `[a-z_][a-z0-9_]*`, so a key
containing a capital was **skipped rather than reported**. Renaming
`target_minor` to `targetMinor` did not make the fixture disagree with the
payload; it made the field vanish from the fixture's parsed shape, and a
field nothing parses is a field nothing compares. Measured: the nested
`goal` map went from five children to four and all seven tests stayed
green.

The pattern now accepts capitals, which makes the mis-cased key surface
as what it is — *expects `targetMinor`; the payload has none*. Every key
on this wire is snake_case, so an uppercase one is always a mistake; a map
genuinely keyed by something else goes in `VARIES`, which is what that
table has been for since Stage 37.

Worth stating plainly: this hole predates the phase and had nothing to do
with budgets or goals. It was found because the gate was broken on
purpose, and it would not have been found by adding fixtures to it.

---

## 6. Risks

### Updated

**R108** — *the keyword maps can drift again.* Raised in F1 naming
**two** maps; there are **three**, and the third had the same defect. Both
gates now read a map against its own catalogue. Still not caught: two maps
sending the same word to two *different* offered categories. That is the
honest limit of both gates rather than something claimed closed.

### New

**R110** — *the mock's two readings are one language behind the
server's, and nothing holds them to each other.* The mock reader has
always been deliberately smaller — its own docstring says *"fewer words,
no currency handling, and no written dates, but the same shape of
answer"* — and the two new readings inherit that. What is **not** checked
is where they claim to agree: no test reads the Dart span vocabulary
against the Python one, the way `tests/test_api_documents.py` reads the
wallet's mock against the server's thresholds. A review build can
therefore show a budget the server would have read differently. Stated
rather than fixed, because the fix belongs with F2b's screens — that is
where a disagreement becomes visible.

### Unchanged

**R95**, **R97**, **R99**, **R100**, **R102**–**R107**, **R109**.

---

## 7. What is left in §1

**Phase F2b**: the two review screens over the shared stage scaffolding,
the routes `/add/voice/budget` and `/add/voice/goal` as errands over the
shell, the "speak instead" buttons on the budget and goal forms matching
`transaction_form_screen.dart:307`, the mock scenarios, and the coverage
gates — `sweep_coverage`, `form_defaults`, `screen_accessibility` and the
Kiswahili layout sweep. Expect an overflow or two on the first
accessibility run; every stage that has added a screen has had them.
