# Release 2, Phase E2b — the app half of a category you invent

**Status: complete.** E2a built the table, the engine and the API; this is
the half somebody can see. With it, §2 of the directive is answered:
*"Allow users to define custom categories"*, and *"configurable without
application code changes for every new category"*.

E2a: `docs/RELEASE_2_PHASE_E2A.md`. Earlier phases: `_A_AND_B.md`, `_C.md`,
`_D.md`, `_E1.md`.

---

## 1. Five places had to learn, and one provider taught them

The shipped list is compiled into the app, which is what lets a picker
draw itself with no backend at all. An account's own arrive over the wire,
so five call sites needed them:

| | |
|---|---|
| the transaction form's picker | `category_picker.dart` |
| the budget form's own picker | `budget_form_screen.dart` |
| the schedule form | `recurring_form_screen.dart` |
| the filter sheet | `transaction_filter_sheet.dart` |
| the form's type switch | `transaction_form_screen.dart` |

They **watch a provider** rather than taking a parameter, and that is the
decision rather than the shortcut: the account's own are empty on the first
frame and arrive on the next, so a widget that rebuilds when they land is
better than five screens each remembering to pass them down — and the two
pickers are reached from three different forms, so a parameter would have
to be threaded through all three.

`accountCategoriesProvider` **swallows a failed read and answers an empty
list.** The only provider in the feature that does, deliberately: the
shipped list is compiled in, so a failed read costs the account's own and
leaves a form that still offers thirty-five, which is a complete and
usable state. A form that refused to draw because a *supplementary* list
was unavailable would be worse for the person holding the phone.

The screen that **manages** them does not use that provider. It watches
the repository directly, so a failure there is one somebody can see and
retry — which is where an error state belongs, on the screen the read is
for. That is also what satisfies `broken_reads_test.dart` honestly rather
than by exemption.

## 2. An account's own are in the sheet, not on the form

`mine` is the **last** group, so the *More* sheet is where they live
(D393). That is not an oversight: the form shows only its first group
because twenty-one tiles did not fit (D391, Phase E1), and if `mine` came
first an account's own would push the everyday ones off every form **one
category at a time** — the height problem returning by instalments.

The one being edited is always on the form, because the picker shows the
current selection whatever group it is in (D392). So the cost is two taps
to choose one, and the benefit is that the form's height never changes
again.

## 3. The two-step delete, on screen

A category nothing points at goes on the first tap. One with records under
it comes back refused, and then:

1. the **server's own sentence** is shown — *"3 of your records are filed
   under Shule. Choose where to move them, then delete it."* — in the
   reader's language, with the count already in it;
2. a sheet offers every destination on that side **except the one going
   away**;
3. choosing one moves the records and says how many moved.

**Nothing parses the count out of the sentence.** A field-keyed refusal
sends the sentence and not the code, and reading a number back out of
prose would be the second copy of the catalogue that `MeetingCode`'s
docstring exists to prevent — in two languages, which is how the meetings
module got it wrong first. It does not need to: a bare delete has exactly
**one** refusal, so the meaning comes from *which request was refused*.

---

## 4. Four things found by running it

### A mock that reproduces a server rule now has a test that says so

`MockCategoryRepository` plays the server's refusals, which means it
reproduces the slug, the prefix, the group and both ceilings. The
project's rule is explicit about this — *"a mock quietly disagreeing with
the server is worse than no mock, because every screen is then reviewed
against behaviour that does not ship"* — so
`tests/test_api_categories.py::TestTheMockAgreesAboutCustomCategories`
holds all four to the engine. The **sentences** are deliberately not
compared: those come from `refusals.py` in the reader's language, and a
mock inventing Kiswahili would be inventing a translation.

### The contract gate could not see the new fixture, twice over

`wireCustomCategory` was invisible to `tests/test_app_contract.py` for two
independent reasons, and only one was mine:

- **Mine.** It was declared `Map<String, dynamic>` where every other
  fixture says `Map<String, Object?>`, and the gate's pattern reads the
  second.
- **The gate's.** `FIXTURE_FILES` was a hand-written list of **four
  paths**, so a fixture in a fifth file was invisible however it was
  declared — including to the test whose whole job is to fail on a fixture
  nothing compares.

That is the shape `mock_coverage_test.dart` already warns about: *"three
of twelve counted twelve, and the thirteenth was not in the
denominator."* The list is now discovered by walking `mobile/test/` for
files that declare a fixture, with an assertion that the walk found
something — because a glob that matched nothing would make every test in
that file pass by finding no work. Five files, **37 fixtures**.

### `?` in a path becomes `%3F`

The repository appended `?refile_to=…` to the path it handed
`ApiClient.deleteJson`. `_url` builds the URI from the path, so the
question mark was percent-encoded **into** the path: the request went to
`/categories/custom/4/%3Frefile_to=education` and the server saw no
parameter at all. Caught by the one assertion in the repository test that
looked at the URI rather than at the answer.

`deleteJson` now takes a `query` map, the way `get` always has.

### The destination sheet overflowed, and the route sweep could not have caught it

Twenty-one destinations in a bottom sheet. Three attempts, each measured:

| | |
|---|---|
| a plain `Column` | overflowed by **909px** |
| a `ListView` bounded to half the screen | still overflowed — **12px** at 320×568, **680px** at 2.0x text |
| the whole body in a `SingleChildScrollView` | fits everywhere |

The second is the interesting failure: the bound was right about the list
and wrong about the box, because the refusal sentence above it is part of
the same column and gets taller with the text scale. So nothing in that
sheet is measured against the screen any more.

And the sweep that found it is new. `test/transactions/layout_test.dart`
opens `/categories` at three widths and three text scales and **never
opens this sheet**, because it is behind two taps and a refusal — so the
four shapes are swept in `categories_test.dart` instead.

> **A sweep that stops at routes stops short of the UI behind a refusal.**

---

## 5. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **3003 passed, 22 skipped** |
| `flutter analyze` | **No issues found** |
| `flutter test --exclude-tags golden` | **3177 passed** |
| New Dart tests | **14** screen + sheet sweeps, **11** repository |
| Gates verified by breaking | **3 of 3**, each for its own reason |
| Both languages | **11 new keys** in each, one an ICU plural |
| Accessibility | the new screen passes both themes at 1.0x and 2.0x |
| Line endings | LF, no doubled CR |

### The three gates, and what each failed for

| Broken on purpose | What failed |
|---|---|
| the fixture claims `category_id` | *"the app reads a field the server does not send"* |
| the mock's label ceiling drifts to 40 | `assert int(label.group(1)) == categories.MAX_LABEL` |
| the picker stops watching the provider | `Shule` is in no sheet: `Found 0 widgets` |

---

## 6. Architectural decisions

**D399** — The account's own categories reach every picker through a
provider, not a parameter. Five call sites, three forms, and a list that
is empty on the first frame.

**D400** — `accountCategoriesProvider` answers an empty list when the read
fails. The shipped list is compiled in, so a picker degrades to
thirty-five categories rather than to an error; the managing screen keeps
the error state, because that is the screen the read is for.

**D401** — The sheet that asks where records should go scrolls as one
column, with no height measured against the screen.

---

## 7. Risk register

### New

**R107** — *the account's own categories are fetched once per app run.*
`accountCategoriesProvider` is a `FutureProvider` invalidated when this
app changes one. A category added on another device appears after a
restart. Acceptable because the product is single-user by configuration
(D50); worth revisiting the day registration opens.

### Closed

**R106** — *a custom category has no keyword rules*, raised in E2a as a
thing to keep visible. Still true and now **visible to the user**: the
managing screen says an account's own appear in every picker, which is the
honest scope — they are chosen, never guessed.

### Unchanged

**R95**, **R97**, **R100**–**R105**.

---

## 8. What is left in §2

Nothing. §1 (audio for budgets and goals) is **Phase F**, and the owner
decisions **Q4**, **Q8**, **Q10**, **Q11** and **Q12** are still open.
