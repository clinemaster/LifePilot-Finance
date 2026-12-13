# Release 2, Phase D — the app learns about repeating money

**Status: complete.** The feature somebody can actually use: a list of
schedules, a form to set one up, a detail screen with the three things
that can be done to it, a button that writes what is due — and, for the
transactions it writes, a marker, a notice and somewhere to confirm.

Phases A–C: `docs/RELEASE_2_PHASE_A_AND_B.md`, `docs/RELEASE_2_PHASE_C.md`.

One commit rather than the two the plan sketched, because the halves do
not stand apart: the notice this phase adds says *confirm them once the
money has actually moved*, and shipping that without the gesture would
have been a sentence pointing at nothing.

---

## 1. What this phase delivers

### The feature

`mobile/lib/features/recurring/`, built the way every other feature is:
`domain/` (pure Dart), `data/` (two repositories), `presentation/`.

| Piece | Where |
|---|---|
| The model, two enums, what a catch-up produced | `domain/recurring_schedule.dart` |
| The seam | `domain/recurring_repository.dart` |
| From the server / played locally, four scenarios | `data/` |
| Wiring, and the verbs a screen calls | `presentation/providers/` |
| Four screens, two widgets | `presentation/screens/`, `widgets/` |
| Three routes, a fifth hub row, two icons | `core/router/`, `features/finance/`, `tokens/app_icons.dart` |

### What a generated transaction looks like

- `status` and `scheduleId` on the app's `Transaction`, parsed from the
  wire, carried by `copyWith` and **not editable through it**;
- an **unconfirmed badge** on a transaction row — only on the rows nobody
  has confirmed, because a badge on every recurring row would be noise on
  a list that is mostly recurring;
- **Confirm it moved** on the detail sheet, with the sentence explaining
  why it is not in the figures yet; and the reverse gesture, offered only
  on a row a schedule wrote.

### The notice

Schema **v14** adds one preference channel. `notifications.py` gains a
kind, a channel, a target and **two templates** — and the difference
between those two is the whole point: a schedule the owner called reliable
records money that moved and the notice is *information*; every other
schedule records a forecast and the notice is a *request*. Wording them
identically would bury the ones that need attention.

`services.generate_due` writes the notices itself. That is a deliberate
departure from `sweeps.py`'s *decide nothing* posture: there are two
callers — the app's request and the worker's job — and a caller that
forgot would produce the silent failure, transactions appearing in
somebody's ledger with nothing to tell them. **Whether** a notice is
written is still not decided there: `record_notices` asks the account's
own preference, and a channel that is off writes nothing.

---

## 2. Three decisions worth the space

### Nothing in the app works out when the rent is next due

`nextOccurrence` is a **field**, not a getter. `recurrence.py` decides a
schedule's dates — the anchor rule, month-end clamping, leap years — and a
Dart file that re-derived them would be right about January and wrong
about February while the figure beside it, which comes from the server,
quietly disagreed.

`test/recurring/architecture_test.dart` holds it: no `Duration(days:`, no
`DateTime(y, m + 1, 0)`, no month arithmetic anywhere under
`features/recurring/` — **except** the mock, exempt with its reason,
because it plays the server. Same arrangement as
`test/transactions/architecture_test.dart` for money arithmetic.

### The mock generates into the real transaction repository

A recurring screen claiming three rents while Activity shows none is the
inconsistency `MockBudgetRepository` has a paragraph about. The harness
hands one instance to both providers, so the rows a schedule writes are
the rows every other screen reads.

### The channel defaults to on

The two channels added **off** are the app asking the user for something.
The three added **on** are the app answering, and this is the strongest
case of answering there is: a transaction appeared in somebody's ledger
that they did not type. Defaulting that to silence would mean the product
changing their records without telling them.

---

## 3. What the gates demanded, before any test of mine ran

Four fired the moment the routes existed:

- **`router_test`** — which stack each route hangs in. `/recurring` is a
  branch root and keeps the bottom bar; the form, detail and edit go over
  the shell. It also wanted `/recurring/new` asserted as *not read as an
  id*.
- **`sweep_coverage_test`** — a layout sweep naming all four routes.
- **`screen_accessibility_test`** — both themes, 1.0× and 2.0×, through
  Flutter's own tap-target, label and contrast guidelines.
- **`form_defaults_test`** — the gate written in Stage 54 — wanted
  `recurringNew` swept. The most consequential of the five it now covers:
  a schedule this form invented would not file one wrong row, it would
  write money rows every month until somebody noticed.

`mock_coverage_test`, `broken_reads_test` and `seam_coverage_test` passed
without changes, which is what building to the existing shape should do.
And on the server side, `test_api_notifications.py` holds the new
template, channel, target and default against the app's own files — which
is why the notice could not have shipped in Phase C.

---

## 4. Four things the tests found

### A test that measures the wrong population passes for the wrong reason

Six behaviour tests failed with `Expected: <3>`, `Actual: <630>`.
`MockTransactionRepository` generates a demo history of several hundred
rows when handed no seed, so every assertion about *what the schedule
wrote* was counting the whole ledger.

The fix is better than the bug. `RecurringHarness.generated` reads
`transactions.all.where((one) => one.isRecurring)`, so the tests now
exercise section 5's actual requirement — *identify recurring transactions
separately from manually entered transactions* — rather than working
around the mock. Those six would have gone green the moment somebody
seeded three rows by hand, and stayed green if generation stopped working.

### A repository call awaited in a widget test never completes

This cost the most, and the diagnosis was wrong twice before it was right.

One test reported *did not complete* after ten minutes. First guess:
`Skeleton` calls `_controller.repeat(reverse: true)`, so `pumpAndSettle`
cannot settle while one is mounted — plausible, written up, and **wrong**;
bounded pumps changed nothing. Second guess: orphaned `flutter_tester`
processes from my own killed runs were starving the machine — also wrong;
killing them changed nothing.

A three-step probe localised it: the step with **no widget interaction at
all** was the one that hung. `testWidgets` runs inside a fake clock, and
every mock in this project delays by `Duration.zero` so its loading state
is real — so a `Future.delayed` fires only when the binding pumps.
`await repository.thing()` in a widget test therefore waits for a timer
that will never run.

> **It reads like a deadlock and it is a missing pump.**

`tester.runAsync` runs the body outside the fake clock: the same test
passes in one second. `RecurringHarness.directly` names the helper where
the next person will look, and the file that needed it says why.

### `Bad state: Too many elements`

`scrollTo` targeted `find.descendant(of: ListView, matching: Scrollable)`
— narrowed in Stage 53 from `find.byType(Scrollable).last`, which had
matched a text field's internal scroller. On a **form** that is not enough
either: the fields sit inside the list and bring their own scrollers.
`.first` names the list's own, because tree order puts it there.

### A deep link to the form would have crashed on save

The form called `context.pop()` after saving. Reached from the list that
is fine; reached by a **deep link** there is nothing to pop and
`GoRouter.pop` throws. It now falls back to `context.go(Routes.recurring)`.

Found because the harness navigates with `go` — the same situation as a
deep link, which is why that is worth keeping rather than working around.

---

## 5. Acceptance checks

| Check | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test --exclude-tags golden` | **3137 passed** (3036 before: 101 new) |
| `pytest` | **2945 passed**, 22 skipped (2939 before: 6 new) |
| Migration | **v14**, additive, no backfill |
| Both languages | **81** new keys in each (68 + 7 + 6), four ICU plurals |
| Layout | 3 widths × 3 scales × 6 screens, plus 9 Kiswahili cases |
| Line endings | LF, no doubled CR |

### What the suites had to say

Thirteen Flutter failures on the first full run, in three groups, and only
one of them was a defect.

**Two gates wanted the rest of the destinations.** The accessibility sweep
takes four routes, not the two I had named, and the detail and edit ones
need an id the mock seeds.

**One tapped a button below the fold** — the same thing that bit the
recurring tests twice. A schedule form has more fields than a phone has
height.

**Ten counted the seeded inbox**, which grew by two. The first instinct
was to update ten assertions; the better fix was to make the two seeds
**read** and **oldest**, which left every unread and ordering assertion
alone and reduced it to four totals and one channel count. They exist
because `inbox_test.dart` fails the build on a template the app can word
that no seeded notice shows — not because anybody's unread badge should
carry them.

And one that was a defect in the seed rather than in a test: the two
notices were inserted **before** the budget block, and the inbox renders in
list order, so two budget rows were pushed out of the visible area. Moved
to the end, where their dates already said they belonged.

On the Python side the one failure was the gate doing exactly its job:
`test_the_two_sides_start_with_the_same_switches_on` caught the new
channel missing from the app's own defaults.

### Six tests the notice did not have

The first full run came back at **2939 passed — the same figure as Phase
C**, which is how it surfaced that D2 had added no Python test at all. The
notice had been verified by a throwaway probe and by nothing that would
run again. Six now hold it: that generating tells the owner, that the two
templates are chosen by what the rows actually are, that the quiet wording
names neither the schedule nor the amount, that a run which wrote nothing
says nothing, that a later run reaching further is a new notice, and that
a channel switched off writes none while still recording the transactions.

Each verified by breaking it — and the first attempt at the template break
failed for the wrong reason, because the direction I inverted was asserted
by a different test than the one I selected.

---

## 6. Architectural decisions

**D375** — `nextOccurrence` is a field the server fills, never something
the app derives. Held by an architecture test with one exemption.

**D376** — The recurring mock generates into the real transaction
repository.

**D377** — `/recurring` is a branch root; the form, detail and edit go
over the shell.

**D378** — `Transaction.copyWith` carries `status` and `scheduleId` and
cannot change them.

**D379** — The recurring harness starts with an empty ledger.

**D380** — Generation writes its own notices. Two callers, and a caller
that forgot would be the silent failure.

**D381** — Two notice templates, split on whether the reader has to do
anything.

**D382** — The `recurring_generated` channel defaults to **on**.

**D383** — The unconfirmed marker appears only on unconfirmed rows. Once
confirmed, how a row got there is history rather than a warning.

**D384** — A form that saves falls back to a route when there is nothing
to pop.

---

## 7. Findings

### Three wrong diagnoses before the right one

`Skeleton.repeat`, then machine load, then the fake clock. The first two
were plausible readings of the same symptom and both were **testable** —
which is the only reason they did not survive. The pattern worth keeping:
*a symptom that admits several explanations is a reason to build a probe,
not to pick the likeliest one.* The probe took one file and three minutes;
the two guesses before it took the best part of an hour.

### The gates knew the shape of the feature before it existed

Four fired on the routes alone and between them specified the layout
sweep, the accessibility sweep, the router classification and the form's
save behaviour. Three more on the server side are the reason the notice
waited for this phase rather than shipping half-done in C.

---

## 8. What is left in Release 2

- **Phase E** — categories. Still blocked on **Q7** and **Q8**: the list
  the directive gives is not a superset of the one in use, and splitting
  `bills` is a data change rather than a list edit (**R95**, **R99**).
- **Phase F** — spoken budgets and goals. **Q10**, and **R101** to be
  measured before it is built.
- Unchanged: **R97** (no scheduler — catch-up only until Q4), **R100**
  (a catch-up remainder is reported but not chased), **R102** (the client
  idempotency-key namespace is not owner-scoped).
