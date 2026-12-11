# Release 1, Phase 2 — Stage 33: every screen is swept, and a gate says so

**Status: complete.** The other half of Stage 32, plus the check that
stops this gap coming back a fourth time.

---

## 1. Scope

**R80**, raised at the end of Stage 32: nine screens were still unswept
at any text scale. The real number was **fifteen** — the gate found six
the register had missed, including the Finance hub and all four
pre-account screens.

Stage 32 fixed nine overflows by pointing existing axes at screens nobody
had pointed them at. That is the third time this project has found a
whole class of gap by accident:

| | |
|---|---|
| Stage 23 | nine mocks could not fail a read → `broken_reads_test.dart` |
| Stage 28 | a feature had no mock at all → `mock_coverage_test.dart` |
| Stage 32 | ten features had no text-scale sweep → **this stage** |

Each time the fix was a gate that asks the question nobody had been
remembering to ask. So this stage's deliverable is the gate, and the
sweeps are what it takes to make it pass.

---

## 2. The gate

`test/core/sweep_coverage_test.dart` walks `Routes` — the closed list of
destinations that `router_test.dart` already holds the router to — and
fails on one no sweep opens. Four tests:

| | |
|---|---|
| **every route is opened by a sweep** | or named in a table, with a reason |
| **every exemption still names a route** | the half that rots |
| **every navigated screen names a file that exists** | the other half that rots |
| **every `layout_test` crosses text scales** | a sweep at one text size is what this project had, and it was green |

Three tables rather than one, because there are three honest answers:

- `exempt` — **not a screen** (`onboardingPrefix` is a path prefix) or a
  screen no user reaches (the design-system gallery, behind a long-press
  on the brand mark);
- `reached` — opened by **navigating**, naming the file and how. The
  transcript and the minutes are there: `test/meetings/layout_test.dart`
  taps *Transcribe* and then *Read the transcript*, which is how a person
  gets there and which exercises the states in between. A gate that
  insisted on a route constant would have made that test worse;
- everything else — named by a sweep.

**It caught itself on its first run.** The fourth test reported
`test/meetings/layout_test.dart` as having no text-scale axis, because it
hands a scale to its harness instead of setting the platform value. Both
spellings are real; the gate now reads both, and the false positive is in
its comments.

---

## 3. The fifteen

| Screen | Where it is swept now |
|---|---|
| the **Finance hub** | the Kiswahili sweep — the Organize hub was covered by the notepad's file and this one by nothing |
| a goal, its edit form, adding to it, taking from it | **`test/savings/layout_test.dart`** (new) |
| a budget's edit form, a new budget of each kind | **`test/budgets/layout_test.dart`** (new) |
| a transaction's edit form, a new expense, a new income | **`test/transactions/layout_test.dart`** (new) |
| the welcome screen and the three onboarding steps | **`test/onboarding/layout_test.dart`** (new) |

Three harnesses gained a `locale` and one gained a `route`, so these
sweeps could ask for the longer language and open a form directly. The
onboarding one walks the flow, because each of its screens is a step and
the step before it has to be completed first.

---

## 4. What it found

### One overflow

The budget form's **category chips**: a `Wrap` line is as wide as the
screen, and *Burudani* at 2.0× text is wider than that with an icon
beside it — 5.6 pixels over on a 393pt phone, 39 on a narrow one. Fixed
the way Stage 32 fixed seven of these: `Flexible` on the label, so the
icon carries the category when the word has to give way, and the whole
label still reaches a screen reader through the `Semantics` above it.

### And one thing that is not an overflow

At 2.0× text, the welcome screen's only button sits **268 logical pixels
below the fold**. The screen scrolls — it raises no exception, which is
what the sweep checks — so somebody can still sign in, but the first
thing a person with large text sees is a screen with no visible way
forward.

That is a design question rather than a defect, and it is **R81**. What
this stage did was make the tests honest about it: the onboarding harness
now scrolls to a button before tapping it, which is what a person does.

---

## 5. Acceptance checks

| Check | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test --exclude-tags golden` | **2772 passed** (2639 before: 133 new sweep cases) |
| `pytest` | **not run** — nothing under `backend/`, `src/` or `tests/` changed |
| The gate | passes, and fails naming `finance` when the hub is taken out of the Kiswahili sweep |
| Both languages | no new strings; three harnesses can now ask for Kiswahili |
| Migrations | none |
| Line endings | LF, no doubled CR |

---

## 6. Architectural decisions

### D279 — Sweep coverage is a gate, not a habit

Three stages in a row have found a class of gap by accident. The pattern
is settled now: when a rule is honoured by remembering, write the test
that walks the closed list and fails on the member nobody handled.

### D280 — Navigating to a screen counts, and says so

A sweep that taps its way to the transcript covers more than one that
jumps to the route. The gate accepts that, in a table that names the file
— so the claim is checkable and the better test survives.

### D281 — A harness that cannot change language cannot sweep

Kiswahili is where most of Stage 32's findings came from, and three
harnesses could not ask for it. They can now.

---

## 7. Findings

### The register undercounted, and the gate did not

R80 said nine screens. The gate said fifteen, and the six it added were
the ones nobody thinks of as screens: a hub behind a tab, a form opened
with a query parameter, and the four screens before an account exists.
**A hand-written list of what is missing is itself a thing that can be
incomplete** — which is the same lesson as Stage 28's *twelve was never
the denominator*, arriving from a different direction.

### Writing the gate found the gate's own blind spot

The fourth test failed on a correct sweep, because it only knew one way
of setting a text scale. A gate is code, and the first thing to do with
it is disbelieve it once.

---

## 8. Outstanding

- The sweep still asserts on the **layout exception** only: a label
  ellipsized to three characters passes. The goldens remain the review
  artefact for how a screen looks.
- **R81** — at 2.0× text the welcome screen's only button is below the
  fold. Reachable, scrollable, and still the first impression a person
  with large text gets.
- R65, R67, R71, R75, R76 (the notify half), R77, R79 unchanged.

---

## 9. Decision log additions

D279 — sweep coverage is a gate, not a habit.
D280 — navigating to a screen counts, and says so.
D281 — a harness that cannot change language cannot sweep.

---

## 10. Risk register

### Closed

**R80** — every destination in `Routes` is swept at three widths and
three text scales, or named with a reason, and a gate fails the build on
the next one that is not.

### Added

| | What | Why it is not fixed here |
|---|---|---|
| **R81** | At 2.0× text the welcome screen's only button is 268 logical pixels below the fold. The screen scrolls, so it is reachable | It is a design question — a sticky footer, a shorter promise, or nothing — and the screen in question is the one a first impression is made on. Worth deciding rather than patching inside a sweep stage |
