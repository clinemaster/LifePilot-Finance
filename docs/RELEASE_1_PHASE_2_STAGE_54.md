# Release 1, Phase 2 — Stage 54: a form that shows one thing and files another

**Status: complete.** No new risk and no defect left to fix — the defect
this stage is about was found and fixed the day before, by **running the
app**. This is the gate that would have caught it, and the sweep that
says the rest of the forms are clean.

---

## 1. Why this stage exists

Two defects turned up in one afternoon of using the app against a real
server, neither reachable from a suite of three thousand tests:

- the wallet's kind picker **displayed** *National ID (NIDA)* and
  **saved** *Other document*;
- the wallet list gave no sign that a document had a note.

The second was a gap in what the screen showed. The first is a **class**:

> A form may decide for somebody, and it may refuse to decide. Either is
> honest. Substituting a *different* decision is not.

It was invisible because **every test that touched that form set the kind
explicitly.** The defect lived in the one path no test took — leaving a
control alone — and that path is the one most people take.

---

## 2. The property

Open a form, touch nothing, press save. Exactly one of two things must
happen:

| | |
|---|---|
| **it files what was on screen** | the stored record agrees with the labels the form was showing |
| **it files nothing** | the form refuses, and says what is missing |

The third outcome — a value nobody chose, stored quietly, different from
the one on screen — is the defect.

Both halves matter. The wallet filed *something* where it could have
refused; a form that invented an amount rather than refusing would fail
this sweep from the other direction, and one of the breaks below is
exactly that.

---

## 3. What it found

**Nothing new**, and that is a result rather than an anticlimax. The
other four forms were already right, and for a reason worth recording:
their selection state is **non-nullable**.

```dart
late TransactionType _type;   // = TransactionType.expense
late BudgetKind _kind;        // = BudgetKind.category
late String _iconKey;
String? _categoryId;          // nullable — and validated, never defaulted
```

A non-nullable field initialised in `initState` has one value, which both
the display and the save read. The wallet's `_kind` was `String?`, and a
nullable field invites two answers to *what does null mean* — the
dropdown answered `ids.first` and the save answered `other`. Where a
field genuinely may be unset, those forms **validate** rather than
substitute.

So the fix the wallet ended at — a non-nullable field holding the value
that is saved — was already the pattern everywhere else. This stage is
what keeps it that way.

---

## 4. The sweep, and why it is explicit

Five forms, one test each, plus a coverage gate over the router's `*New`
routes — the same arrangement as `sweep_coverage_test.dart`, which walks
`Routes` and fails on a screen no layout sweep opens.

A single generic sweep would have been tidier and wrong. *What was on
screen* is a dropdown label in one form, a segmented control in another
and a selector in a third; a reader of all three is a parser, and this
project's record with source-reading gates is that **a parser written by
eye gets written several times** (Stage 47's `exempt` table, Stage 50's
label gate, twice). So the assertions are explicit and the **gate** is
what keeps the set complete.

`noteNew` is exempt, with the reason rather than a shrug: a new note is
an empty body somebody types into, with no picker and no required field,
so there is no default to disagree with.

---

## 5. The gates

Six, each verified by reverting the fix or the rule it holds.

| Gate | Broken by | What it said |
|---|---|---|
| **the document form files the kind it shows** | `kind: 'nida'` at the save | the picker is showing something else |
| **and the level it shows, which is none** | an untouched level becoming `primary` | the stored level was not empty |
| **the transaction form files nothing it was not given** | the refusal replaced by `_minorUnits ??= 0` | an untouched form stored a transaction |
| **the budget form files nothing it was not given** | — | the same shape |
| **the goal form files nothing it was not given** | — | the same shape |
| **every form route is swept, or says why not** | a `reminderNew` route added | the new form is named by nothing |
| **every exemption still names a form** | the exemption pointing at a route that does not exist | *reminderNew no longer exists* |

### Two of my breaks were wrong before two gates were proved

The first attempt at *the transaction form invents an amount* patched the
line **inside** the guard that returns, so the form still refused and the
test still passed — a break that changed nothing. And the first attempt
at the exemption gate renamed the route in `routes.dart`, which failed
the **compile** rather than the test: a red run that proves nothing about
the assertion.

Both were re-aimed until the gate itself failed with its own message.
Worth writing down because it is the recurring lesson of the last six
stages in a new place: **a break that does not fail for the gate's own
reason has not verified the gate.**

---

## 6. Acceptance checks

| Check | Result |
|---|---|
| `flutter analyze` | 0 issues |
| `flutter test --exclude-tags golden` | **3036 passed** (3029 before: 7 new) |
| `pytest` | not run — no Python changed |
| Migrations | none |
| Both languages | no new strings |
| Line endings | LF, no doubled CR |

---

## 7. Architectural decisions

### D356 — A form's selection state is non-nullable

Initialised to the value that is saved, so the display and the save read
one field. Where a choice genuinely may be unset, the form validates and
refuses rather than substituting — which is what the transaction and
budget forms already did.

### D357 — A gate that can only be written as a parser is written as a table instead

Explicit per-form assertions and a coverage gate, rather than one reader
that understands three kinds of control. The parser is the thing that
goes wrong quietly.

---

## 8. Findings

### The suite tested the path nobody takes

Every test that touched the document form set the kind, because a test
that is about *filing a document* naturally says which kind. Nobody wrote
the test for *not choosing*, which is what most people do most of the
time.

> **A default is the most-used value in a form and the least-tested one.**

That generalises past this stage: the same is true of an empty search
box, an unchanged setting, a notification channel nobody switched. Worth
remembering the next time a sweep is written.

### Running it is a different instrument

Three thousand tests, a contract suite comparing 420 fields, layout
sweeps at three text scales, an accessibility sweep over both themes —
and the two defects of the week came from twenty minutes of tapping
through the app against a real server. Neither was a gap in rigour; both
were in the space between what the tests assert and what a person does.

---

## 9. Outstanding

- The sweep presses save and reads the repository. It does not check what
  the **screen** says afterwards — a form that stored the right thing and
  then showed the wrong confirmation would pass. That is a different
  property and probably a different sweep.
- `noteNew` is exempt by argument, not by check. If the notepad ever
  grows a picker, nothing here will notice until somebody re-reads the
  exemption.
- R65, R67, R71, R76 (the notify half), R81, R92 unchanged, and the
  fifteen decisions in `docs/DECISIONS_FOR_THE_OWNER.md` are still the
  gate on the release.

---

## 10. Decision log additions

D356 — a form's selection state is non-nullable.
D357 — a gate that can only be written as a parser is written as a table
instead.

---

## 11. Risk register

### Closed

Nothing newly closed. The defect in this class was fixed the day before
(`e158d69`); this is the check that holds it and the four forms that were
never wrong.

### Added

Nothing.
