# Release 2, Phase F1 — spoken budgets and goals, the engine and the wire

Phase F of `PROPOSED_RELEASE_2_FINANCE_EXPANSION.md` §7: *"F1
`voice.extract_budget` / `extract_goal`, duration parsing in both
languages, the two endpoints."* The app side is F2 and is not started.

This finishes §1 of the request — *audio and text entry for budgets and
financial goals* — on the server. §2 closed in Phase E2b; §3/§4 closed in
Phase C/D.

---

## 1. What was built

- **`voice.extract_budget` and `voice.extract_goal`**, beside the
  transaction reader in the same module, over the same amount reader,
  currency reader, category map and language detector.
- **`_opening`**, the preamble all three now share — text checks,
  tokenising, language, currency, and the currency warning worded in the
  language the sentence was spoken in.
- **Duration reading in both word orders**, including the Kiswahili
  noun-class agreeing number forms.
- **`recurrence.plus_months`**, made public so the clamping rule is
  imported rather than copied.
- **`extraction.validate_budget` / `validate_goal`**, the untrusted-output
  re-checks, and the seam's `ExtractionProvider` Protocol extended to
  three readers.
- **`POST /api/v1/voice/budgets/extract/` and `…/goals/extract/`**, on a
  shared base class so the throttle, the date, the language, the
  provider's unavailability and the logging discipline exist once.
- **Five refusal codes** in both languages: `voice.ask.name`,
  `voice.ask.target`, `voice.ask.deadline`, `voice.ask.month`,
  `voice.deadline.too_far`.
- **`tests/test_api_voice_plans.py`** — 114 tests.

No schema change, no new table, no new seam, no ORM model, no new
dependency. `pip install -e .` still installs nothing.

---

## 2. R101, measured before the feature was written

The proposal said a rule reader probably cannot name a savings goal, and
said the risk was **reasoned** rather than measured — adding that it
*would be measured in Phase F before the feature was written*, because a
risk about a reader's behaviour has to be run before it is written down.
That is the lesson of R90 and R83 from the last release, and it was
honoured here rather than quoted.

Forty sentences somebody would actually say, in both languages, with the
name a person would expect **written down before the extractor was**.

| | Exactly right | Approximately | Wrong |
|---|---|---|---|
| First corpus, 26 sentences | 22 | 0 | 4 |
| Adversarial, 14 more | 11 | 3 | 0 |
| After the fix, all 40 | 37 | 3 | 0 |

**The adversarial half matters more than the first half.** Writing both a
corpus and the extractor that passes it proves nothing, so the second
fourteen were written *against* the reader — markers before the amount,
no amount at all, a duration inside the name, two purposes in one
sentence — and run without touching it.

Three findings, all of them in the code now:

**One defect caused all four first-run failures.** *ya* is structural in
front of an amount (*akiba **ya** milioni mbili*) and part of the phrase
inside a name (*ada **ya** shule*); a filler list applied anywhere in the
sentence cannot tell those apart. Trimming the **edges only** took 22 to
26. `_NOT_A_NAME` says so where it is defined.

**Every approximation is one trailing filler word** — "a car, maybe",
"data bundles every", "nyumba mitano" — and never a wrong name. That
distinction is what makes the feature shippable: a trailing word is one
tap, a wrong name is a record somebody saves without looking twice.

**The name is never invented**, which is now a test over the whole
corpus rather than a claim.

### What the measurement changed about the design

**Q10's answer is *prefill and mark*, with one refinement.** A name that
was found is reported as **placed**, not as **uncertain** — the middle
level `confidence_for` has had since Phase 1 for a category that came out
as `other`: *put somewhere, but only because nothing else fitted*.
Marking it uncertain would make `is_ready` false for every goal there
could ever be, which is a property no client could use. A goal's
`overall` confidence is therefore **never `high`**, which is honest
rather than modest.

---

## 3. Three defects the measurement found in shipped code

None of these are new. All three were in the transaction reader, reached
by the shipped endpoint, and found only because the goal reader was run
over real sentences.

### A digit does not multiply the scale after it — **"5 million" was 1,000,005**

`_amount_in` committed a written number straight to the total instead of
to the accumulator, so a scale word after it found an empty accumulator
and stood alone.

It is not an edge case. **A phone's speech recogniser transcribes a
spoken numeral as a digit**, so "five million" arrives at this server as
`5 million` — the shape the feature actually receives. The suite had
asked for spelled-out words (*five million*) and for bare digits
(*12,500*), and never for the mixture.

Fixed by accumulating, which also makes "elfu 20" and "laki 4" correct
for the first time.

### Scales do not stack — **"elfu mia tano" was 1,500**

A second bare scale closed the first instead of multiplying into it, so
*elfu mia tano* read as a thousand plus five hundred rather than as five
hundred thousand. Now a **smaller** scale nests into the one in hand;
same-or-larger still means the first stood alone, and two groups joined
by *na* are still two groups, because the joiner's lookahead settles
those.

### Twelve spoken words pointed at a retired category

Phase E retired `bills` from the picker and, per its own rule, re-pointed
the seeded keyword rules in `categorize.py` that fed it.
`voice._CATEGORY_WORDS` is a **second keyword map over the same
taxonomy** and was missed. So for two phases somebody who said *"nimelipia
umeme elfu kumi"* was shown `bills` — a category **no picker offers** —
on the one screen whose entire purpose is to be corrected before saving.

Re-pointed to `categorize.py`'s destinations word for word, because two
keyword maps disagreeing about the same word is the defect rather than a
near miss. `test_every_spoken_category_is_one_a_picker_offers` is the
class rather than the case: it reads the map against `categories.offered`
and fails on any destination a user could not pick, whichever id is
retired next.

The two tests that had pinned `bills` were the half that was wrong.

---

## 4. The ordering that holds the whole thing up

**A span leaves the sentence before anything else is read.** A duration
is made of numbers, and the amount reader sums the number groups it
finds, so "two million for a car within 12 months" came back as
**2,000,012** shillings. The same ordering is what makes the name
readable, because *kwa* marks both a purpose and a span.

Two further guards exist because a span word is not always a span:

- **`_qualified_month`** — *mwezi huu* names a month, and is not one
  month of duration. Shared with `_month_in` rather than written twice,
  since one of them calling it a month while the other called it a
  duration is how the amount came apart.
- **`_run_before`'s scale check** — a number sitting on a scale word
  belongs to the amount. In *"laki nne mwezi huu"* the *nne* multiplies
  the laki; taken as the month's count it read a four hundred thousand
  shilling budget as one hundred thousand.

**Both guards protect that sentence, and each is necessary for a
different one** — which is why breaking either alone left the tests
passing. See §6.

---

## 5. Decisions

**D402** — a goal's name is **placed**, never certain, and never
invented. Measured over forty sentences before the feature was written
(§2). A sentence that named nothing leaves it empty and asks; a name that
was found comes back at `medium`, so a goal's overall confidence is never
`high`.

**D403** — `budget_type` is never null. A sentence that named no category
is a category budget whose category has still to be chosen, which is a
marked field and a picker, not a third kind of budget.

**D404** — silence about a month means a **standing** budget, and silence
about a deadline is **not uncertainty**. Both follow what the engine
already treats as the default (`BudgetPlan.is_recurring`,
`SavingsGoal.target_date`), so the reader agrees with the record rather
than with itself.

**D405** — a span that says *how often* produces no date. "50,000 every
month" is a rhythm; it still has to leave the words before the amount is
read, and it is still not a deadline.

**D406** — **a value the save endpoint would refuse never reaches the
review screen.** The user confirms what they were shown, so a name past
`savings.MAX_NAME` is cut and marked and a deadline past
`savings.MAX_YEARS_AHEAD` is cleared and explained — in the reader *and*
again in the seam, because a provider could be a model.

**D407** — one `ExtractionProvider`, three readers. Not three seams: a
budget sentence and a transaction sentence differ in what they describe
and not at all in how they are heard, and the proposal's own §9 forbids a
second voice pipeline.

**D408** — Kiswahili's agreeing number forms (*mmoja*, *miwili*,
*minane*) are an **addition** to the amount tables, not a correction.
A shilling takes *mbili*; a year takes *miwili*. Keeping them apart is
what stops a duration vocabulary leaking into a money one.

---

## 6. Every gate verified by breaking it

Seventeen breaks, each applied to the shipped code with the test run
against it and the file restored byte for byte afterwards. **Five were
missed on the first pass**, and each miss was a real hole:

- **Two budget span tests could not see the ordering break**, because
  neither of their sentences has a *number* inside its span — "mwezi huu"
  is guarded out and "a month" counts nothing. Added a sentence where the
  six is in the words.
- **The two span guards masked each other.** Each alone is enough for
  *"laki nne mwezi huu"*, so breaking either left it passing. Added one
  sentence per guard: bare digits before *mwezi huu* for the month guard,
  and a genuine duration straight after a scale-bound number for the other.
- **Two reader properties were masked by the seam**, which cuts a long
  name and clears a too-far date as well — deliberately, since it does not
  trust a provider. Breaking the *reader's* half changed nothing an HTTP
  test could see, so `TestTheReaderItself` checks them where they live.

After those five, **17 of 17 catch their break.**

### And a note on how the breaking was done

The first harness restored a file by **reversing** the replacement, and
one break replaced a line with the empty string. `str.replace("", old)`
inserts the text between **every character**: it turned the 61 KB
`voice.py` into 2.1 MB.

Recovered arithmetically — the insertion is deterministic, so splitting
on the inserted string and rejoining gives the original back — rather
than with `git checkout`, which takes HEAD and would have discarded the
whole phase. The harness now restores by writing the saved bytes back and
refuses an empty replacement outright, because an empty replacement is a
deletion rather than a break.

---

## 7. Tests

`pytest`: **3117 passed, 22 skipped** (3003 before this phase). 114 new,
all in `tests/test_api_voice_plans.py`:

- both corpora as parametrised tables, 13 budget and 13 goal sentences;
- `TestASpanIsNotAnAmount` and `TestDigitsAndScales`, the regressions;
- `TestDurations`, both word orders, the agreeing forms, the month-end
  clamp, a rhythm, silence, and a vague deadline;
- `TestTheName`, including *never invented* over the whole corpus;
- `TestProviderOutputIsUntrusted`, fourteen invented values;
- `TestSavingIsASeparateRequest`, which round-trips each extraction into
  `/budgets/` and `/savings-goals/` — this is what holds the payload's
  field names to the write endpoints', since a review screen posts what
  it was handed;
- two whole-corpus tests that push every extraction through
  `budgets.validate` and `savings.validate_goal`, which is D406 as a
  property rather than as a case.

Nothing in `mobile/` changed, so `flutter analyze` and `flutter test`
were not re-run.

---

## 8. Risks

### Closed

**R101** — *a rule reader cannot reliably extract a goal's name from free
speech.* Measured (§2): 37 of 40 exact, 3 approximate by one trailing
word, 0 wrong, 0 invented. Closed as **mitigated rather than refuted** —
the reader is imprecise and the design says so in the payload, which is
what D402 exists for.

### New

**R108** — *the two keyword maps can drift again.*
`voice._CATEGORY_WORDS` and `categorize.py`'s seeded rules are two maps
over one taxonomy, and §3 is what that costs. The new gate catches a
destination **no picker offers**; it does **not** catch the two maps
sending the same word to two different offered categories. Measured as
the honest limit of the gate rather than claimed as closed.

**R109** — *a budget's month vocabulary is two phrases.* *This* and
*next* only, so "bajeti ya Machi" is read as a standing budget rather
than refused. Degraded, not wrong — the form has a month picker — and
D404 is why silence and a named month land in the same place.

### Unchanged

**R95**, **R97**, **R99**, **R100**, **R102**–**R107**.

---

## 9. What is left in §1

The app. **Phase F2**: the two review screens reusing `VoiceSession`
unchanged, the "speak instead" button on the budget and goal forms
matching `transaction_form_screen.dart:307`, both repositories with their
mocks, the `wire…` fixtures for the two new payloads, and the five
coverage gates — `sweep_coverage`, `mock_coverage`, `broken_reads`,
`seam_coverage` and `screen_accessibility`, the last of which should be
expected to find an overflow or two on its first run.

Owner decisions **Q4**, **Q8**, **Q9**, **Q11** and **Q12** remain open.
**Q10** is answered by D402.
