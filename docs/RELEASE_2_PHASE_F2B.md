# Release 2, Phase F2b — the two spoken-plan screens

The second half of Phase F2, and the last of §1: the screens, the routes,
the way in from each form, and the gates. F2a built everything underneath
them.

With this, §1 of the Release 2 request — *audio and text entry for
budgets and financial goals* — is finished on both sides.

---

## 1. What was built

- **`SpokenEntryScaffold`** and `SpokenEntryKind`: eight of the nine
  stages, shared by all three spoken-entry screens.
- **`SpokenBudgetScreen`** and **`SpokenGoalScreen`**, each a title, a
  set of examples, a manual route and a review card.
- **`VoiceEntryScreen` rebuilt on the scaffold** — 895 lines down to 348,
  with only the transaction review left in it.
- **Routes** `/add/voice/budget` and `/add/voice/goal`, errands over the
  shell.
- **"Say it instead"** on the budget and goal forms, and both forms now
  accept a draft through `extra`.
- **Four mock scenarios** so a review build can reach every state.
- **Budget and goal examples** per language, including the agreeing
  number forms a duration needs.
- **Fifteen ARB keys** in both languages.

---

## 2. One scaffold, because `_Blocked` must not be written twice

Eight stages are identical whatever the sentence was about. The one that
settled the design is **`_Blocked`**: five problems with five different
ways out, and it is the screen somebody sees when the microphone will not
work. Three of its five cases are the only place the app tells them what
to do about it. Writing that three times is how two of the three end up
subtly different.

**Two functions rather than a provider**, which is the one piece of
mechanism worth recording. Riverpod's providers are invariant, so
`NotifierProvider<VoiceController, VoiceSession>` is not a subtype of
`NotifierProvider<SpokenEntryController, VoiceSession>` and will not pass
where one is expected. Generics through eight widgets and a cast in every
screen were the alternatives. A field typed `ProviderListenable<T>` looked
like the clean answer and is not available: **it is not exported from
`flutter_riverpod`**, so holding one would mean importing `src/`. Each
screen closes over its own strongly typed provider and hands back what it
reads.

`flutter analyze` found all seven call sites in the transaction screen
that had to narrow `SpokenDraft` back to `VoiceExtraction`, which is what
made the refactor safe to attempt at all. 461 voice and core tests passed
unchanged immediately afterwards — the refactor is the kind that is only
worth doing when the suite can prove it changed nothing.

---

## 3. This app cannot keep a standing budget (R111)

The server reads *"bajeti ya chakula laki tatu kwa mwezi"* as a budget
that **stands every month** and sends `month: null` for it — that is the
server's D404 and F2a carried it faithfully into `BudgetDraft`.

The app's own `Budget` has **no such idea**. `year` and `month` are
required, `ApiBudgetRepository.create` always sends one, and there is no
`isRecurring` anywhere in `mobile/`. So every budget this app files
belongs to a particular month, and a spoken standing budget *has* to be
narrowed.

Narrowing is forced. Narrowing **silently** is not, and that is the whole
of the decision here:

- the month row shows the month the save will actually use, resolved by
  `_filedUnder` from the same `budgetMonthProvider` the form itself falls
  back to — so the review and the save agree by construction;
- an **"Every month"** label was written, and then deleted: a row that
  says *every month* above a save that files one month is a promise the
  app cannot keep;
- a note underneath says what happened, and only when the sentence asked
  for every month.

**F2a's `BudgetDraft` comment was wrong about this** and has been
corrected in place. It cited `Budget.isRecurring` as already treating a
monthless plan as standing; that property is the *engine's*
`BudgetPlan.isRecurring`, and the Dart class has nothing like it. The
mistake is worth recording rather than quietly fixing: it is exactly the
kind a shared vocabulary across two languages invites, and the comment
read plausibly for a whole phase.

---

## 4. Two defects the tests found, and one false pass

### A button in the footer pushed the save off the screen

The "Say it instead" button went where it reads best — beside the save
button — and **two budget tests failed**: a created budget never
appeared, and a note-cap message never showed. No exception, no failed
tap, nothing in the log.

Measured rather than reasoned: a probe printed the button positions, and
`Create budget`'s text sat at **y = 799.5 in an 800-pixel viewport**. The
footer was already at the bottom edge; one more child pushed the primary
button out of the view, so `tester.tap` hit nothing and the save never
ran.

Both buttons moved **inside the scrolling form**, which is where the
transaction form has always had its own. The comment at each site says
what the measurement was, because the next person to put something in
that footer will be one child away from the same silence.

### A seeded mock made an assertion pass for the wrong reason

`firstWhere((goal) => goal.target.minorUnits == 2000000)` found the
**seeded demo goal**, whose target is also 2,000,000, and asserted the
spoken name against it. The test failed loudly here — *expected contains
'gari', actual 'emergency fund'* — but the shape is the one that passes
quietly: had the seed's name happened to match, nothing would have been
checked.

`added(before, after, idOf)` is the fix and the general form: identify a
saved record by **what was not there before**, never by a figure a demo
row might share.

---

## 5. Decisions

**D413** — eight stages are shared and the review is not.
`SpokenEntryKind` carries the eight differences; the microphone life
cycle and `_Blocked`'s five cases exist once.

**D414** — the scaffold takes a session reader and a controller getter,
not a provider. Riverpod invariance and `ProviderListenable` not being
exported both point the same way (§2).

**D415** — both plan screens **save directly when every field the save
needs is there**, and open the form when something is missing. The same
two paths as a transaction, for the same reason: somebody who spoke a
budget to be quick should not be sent to a form to retype it, and a save
that would be refused should not be offered.

**D416** — a *placed* goal name does not block the save. It is flagged in
a line under the row and the button still works. Blocking would make
`isReadyToSave` false for every goal there could be, which is a property
no screen could use.

**D417** — a spoken standing budget is narrowed to one month, shown as
that month, and explained (§3).

**D418** — "Say it instead" lives **inside** each form's scrolling
content, not beside its save button (§4).

---

## 6. Tests and gates

`flutter analyze`: 0 issues.

`flutter test`: **3264 passed** (3224 before). `pytest`: 3117 passed, 22
skipped, unchanged.

New: `test/voice/spoken_plans_test.dart`, **20 tests**, covering only what
differs from the transaction flow — the shared stages are
`voice_flow_test.dart`'s, and running them per kind would be testing the
scaffold three times.

**Eleven gates, each verified by breaking it, and the first pass missed
one.** Hard-coding `_filedUnder`'s fallback to January 2020 changed
nothing, because every other budget test speaks *"mwezi huu"* — the
sentence names a month, so the fallback never ran. The case it decides is
the **standing** one, which is R111's actual behaviour and was the thing
least covered. *and files it under the month the app is showing* closes
it, and 11 of 11 now catch their break.

Gates that fired and were satisfied:

| Gate | What it wanted |
|---|---|
| `router_test` | each route classified — both are errands over the shell |
| `sweep_coverage_test` | a layout sweep opens each destination |
| `kiswahili_layout_test` | 12 new cases: 2 screens × 3 text scales × 2 widths |
| `screen_accessibility_test` | 8 new cases: 2 screens × 2 themes × 2 text scales |
| `broken_reads_test` | the voice exemption reworded for three readings |
| `translations_test` | both languages, no dead keys |

**No overflow on the first accessibility run**, which every previous
screen-adding stage has had. Not luck: the review cards are built from
`ExtractedRow` and `AppCard`, which already shrink inside the width they
are given, and the two states that could grow — blocked and error — got a
`SingleChildScrollView` while they were being moved into the scaffold.
The recording stage's status line got a `Flexible` for the shape CLAUDE.md
names: a `Row` with one `Expanded` child and one intrinsic child.

One ARB key was written and then **deleted before it shipped**:
`voiceEveryMonth`. See §3 — the honest version of that row is the month
it will use.

---

## 7. Risks

### New

**R111** — *the app cannot represent a standing budget.* The server reads
one and the app files a month. Visible rather than silent (§3), and the
gap is in `Budget`, not in this phase — closing it means a nullable month
on the model, the repository and the form, which is its own change.

### Updated

**R110** — *the mock's readings are one language behind the server's.*
Now partly visible: the mock scenarios are the sentences a review build
hears, and they are read by the Dart reader rather than the Python one.
Still no test holds the two vocabularies to each other.

### Unchanged

**R95**, **R97**, **R99**, **R100**, **R102**–**R109**.

---

## 8. What is left in Release 2

Nothing in §1–§5. The owner decisions **Q4**, **Q8**, **Q9**, **Q11** and
**Q12** are still open; **Q6**, **Q7** and **Q10** are answered and built.
