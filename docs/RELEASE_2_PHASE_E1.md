# Release 2, Phase E1 — a bigger set of categories

**Status: complete.** Thirty-five categories where there were fifteen,
with every existing id intact, every seeded keyword rule still landing
somewhere a person can pick, and a form whose height did not change —
which took three attempts and is the part of this phase worth reading.

Proposal: `docs/PROPOSED_RELEASE_2_FINANCE_EXPANSION.md` §2.
Phases A–D: `docs/RELEASE_2_PHASE_A_AND_B.md`, `_C.md`, `_D.md`.

**E2 — user-defined categories — is not in this phase.** §2 asks for them
and they need a table, an endpoint, a picker that merges two sources and a
story for deleting one that transactions point at. That is the half this
one makes safe to build on.

---

## 1. The two decisions this needed, and what I did without answers

Both were in the proposal as **Q7** and **Q8**, and neither was answered.
I proceeded, and the reason it was safe to is the same both times: **the
additive path loses nothing, and the alternative cannot be undone.**

### Q7 — how categories are extended

Additively, in code. Every existing id keeps its id; the new ones are added
beside them. An id is **data** — `transactions.category` and
`budget_plans.category` store it — so adding is free and renaming is a
migration.

The directive also asks that categories be *"configurable without
application code changes for every new category"*, which a code-defined
list cannot be: a category needs an id, a label in two languages and an
icon, and a configuration file can supply none of those to a compiled app.
That is what **E2** is for, and the split is the honest reading rather than
a dodge: system categories stay in code where both sides agree about them,
and user-defined ones live in a table with labels that are deliberately
untranslated, because a user's own word has no translation.

### Q8 — `shopping` and `bills`

**`shopping` is kept and offered.** The directive says *"include categories
such as"* — illustrative, not exhaustive — so an extra one is allowed, and
general retail is a real everyday category with five seeded keyword
patterns behind it (Kariakoo, Mlimani City, a *duka*) that nothing else
would carry.

**`bills` is retired, not split.** It is the one id that genuinely maps to
three of the new categories — electricity, internet, subscriptions — and
nothing in a historical row says which. So it stops being *offered* and
goes on being *resolved*: out of every picker, still named everywhere a
stored row is read, still valid on a row that already carries it. That is
risk **R95** answered by declining to take it.

The mechanism is one field and two functions. `Category.retired`;
`for_kind` returns everything, because **validation** reads it and a row
filed under `bills` has to stay editable; `offered` filters, because that
is what a person chooses from. The same pair on the app side as `forType`
and `offeredFor`.

---

## 2. Seven places have to agree about a category

I knew about six. The gate knew about seven.

| | |
|---|---|
| the engine's tuple | `src/lifepilot/categories.py` |
| the app's list | `transaction_category.dart` |
| two ARB files | `app_en.arb`, `app_sw.arb` |
| the app's label switch | `category_labels.dart` |
| the icon map | `tokens/app_icons.dart` |
| **the CLI's and dashboard's words** | **`src/lifepilot/wording.py`** |

The seventh has no translation files of its own, and
`tests/test_api_categories.py` holds every entry in it to the engine's own
label **word for word**. That is what caught it, immediately, on the first
run.

So the taxonomy is written **once**, in one table, and all seven are
generated from it. Drift is the failure this shape exists to prevent, and
the gate already proved it is the right shape by catching the one place the
first pass missed.

---

## 3. The form cannot hold twenty-one, so it holds eight

`category_picker.dart` said the quiet part out loud:

> A grid of labelled icons rather than a dropdown. **The list is short
> enough to show whole**, which means one tap instead of open-scroll-tap.

and `transaction_category.dart` went further:

> A deliberately short list. **Twenty categories look thorough and get used
> as five**, because a person standing at a till will not scroll.

Twenty-one is what this phase brings, which makes that the thing to answer
rather than ignore. Three designs were tried and two were wrong:

1. **Group headings** — everyday, the home, people, what has to be paid.
   Eight headings made every form carrying a picker taller than a phone.
2. **Scrolling the tests to the fields** — a `tapText` helper, then a
   `reveal` helper using `ensureVisible`. Each moved the failures around
   rather than removing them.

Then it was measured instead of reasoned about. The tiles are **92 logical
pixels** wide, so three fit a 393-pixel phone: nine categories was three
rows, twenty-one is **seven**, about four hundred pixels more. A `ListView`
builds its children lazily, so a field pushed past the viewport is not in
the widget tree at all — which is why the failures read *"Found 0 widgets
with text"* rather than *"off screen"*.

So the design changed rather than the tests. The form shows the **first
group for the chosen side of the ledger**, plus whatever the record
already carries, plus a **More** tile that opens the whole list in a
sheet. Eight tiles instead of twenty-one, the height it always had, one
tap for the common case, and the next category anybody adds costs no
height at all.

> **Three attempts to absorb a layout cost somewhere else all failed, and
> each failure said the same thing: the form cannot hold twenty-one.**

## 4. Six things found by running it

### Retiring a category means re-pointing the rules that fed it

Probing the keyword matcher after the change: `LUKU token` → `bills`.
`Vodacom bundle` → `bills`. `Bima ya gari` → `bills`. A **retired**
category — so every new account's first CSV import would have been filed
under something no picker offers.

Appending new rules could not fix it: `match_rule` breaks ties on insertion
order and the twenty existing patterns come first. So they were
**re-pointed in place** — five to `utilities`, thirteen to `internet`, two
to `insurance` — which is what retiring `bills` always meant.

This paragraph used to end *"a test now asserts that no seeded rule points
at anything unoffered"*, and no such test existed. There is one now
(§5), `transfers` excepted by design.

### An id shared across both sides of the ledger costs the voice reader a signal

`business` as an expense category looked tidy — `other` already lives on
both sides, and `find` is scoped by kind. It broke
`tests/test_api_voice.py`: *"Mauzo ya leo elfu hamsini"* stopped being read
as income at all, because `_category_either_side` cannot infer a side from
a word that means a category on **both**.

So the expense side got its own id, `trade`. One test, one real sentence,
and the tidier design was the wrong one.

### The budget form has a picker of its own, and it was offering a retired category

Changing the shared `CategoryPicker` fixed the transaction form and did
nothing for budgets, because `budget_form_screen.dart` carries a private
`_CategoryPicker` — chips rather than tiles. It was still calling
`forType`, the **unfiltered** list, so after `bills` was retired the
budget form was the one picker in the app still offering it.

Two pickers is a pre-existing duplication and replacing one with the other
would have changed a shipped screen's design, so both were fixed in place.
Worth knowing before the next change to either.

### Hard-coding the group name left the income picker empty

The first version of the fix showed the `everyday` group. `everyday` is an
**expense** group; income's first group is `earned`. So the income picker
rendered nothing but the More tile, and three tests said so.

The fix is to take the first group from the list the server gave rather
than naming one, which is the same instinct as the groups being the
server's in the first place.

### `retired` means no longer offered, never no longer resolved

`test/voice/voice_flow_test.dart` dictates a bill and expects `Bills` on
the form. It failed, and it was right to: the new picker was built from
the **offered** list alone, so a transaction or budget filed under `bills`
opened with *nothing selected* — and a save from that state would have
silently re-filed somebody's history.

D387 had already drawn the distinction and §1 of this document states it;
the picker had quietly kept only half of it. Both pickers now walk the
unfiltered list and admit a category on two conditions — it is in the
first group and not retired, **or** it is what this record already
carries. The sheet still offers only what is offered.

### Sixty-five tests asserting "Food" were not sixty-five tests to update

The first pass used the directive's own phrasings as labels — *Food and
groceries*, *Clothing and personal care* — and sixty-five Dart assertions
failed on them.

That is the codebase stating what its labels are for. They are *"named in
everyday words rather than accounting ones"*, they go on small grid tiles,
and they land inside sentences: *Food budget reached* reads; *Food and
groceries budget reached* does not. §2 asks for the categories to **exist**
and its phrasings describe what each one covers.

So the labels are short and the nine that existed keep exactly the words
they had. Sixty-five assertions went back to passing untouched, and five
Python ones I had already "fixed" were reverted.

> **A wall of failing assertions is sometimes a design review.**

---

## 5. The gates, and what each one failed for

Six, each verified by breaking it and watching it fail **for its own
reason**. Three of them did not exist when this phase first reported
itself done, and one of those three the document already claimed:

| Broken on purpose | What failed |
|---|---|
| a seeded rule points at `bills` again | `assert not ['bills']` |
| one category loses its icon entry | `no icon for ['health']` |
| two offered categories share an icon | `one icon for several offered: {'transport': ['health', 'transport']}` |
| the budget picker drops the retired clause | the edit form cannot show `Bills` |
| the transaction picker drops it | the dictated bill cannot show `Bills` |
| the form shows all twenty-one again | `Gift` is on the form, so there is no *More* |

Two of those gates are new in this pass and both were written because
something had been **claimed rather than held**:

- **`test_no_seeded_rule_files_into_a_category_nobody_can_pick`.** §4 of
  this document said *"a test now asserts that no seeded rule points at
  anything unoffered"*. It did not. The property had been established by
  probing the matcher by hand, and then written up as though a test held
  it. A claimed gate is worse than a missing one, because the next person
  reads the document and stops checking.
- **`test_every_category_has_an_icon`.** Of the seven places that have to
  agree, six were held by `tests/test_api_categories.py` and the **icon
  map** was not — and `AppIcons.forCategory` falls back to the generic
  icon rather than raising, so a category added without one looks
  deliberate. Twenty-one arrived at once, from a generator that was run
  twice. It also fails when two *offered* categories share an icon, which
  is the same defect from the other side: the grid's whole affordance is
  that the picture tells them apart.

Two Flutter tests are new as well — the *More* sheet (nothing else takes
that path) and a budget under a retired category — and three existing
ones moved to a category the form shows, which is the honest edit: none of
them was about the category it happened to name, and one of them named
`Bills`, which this phase deliberately removed from every picker.

### And one mistake worth writing down

The first round of breaking restored each file with `git checkout`. That
does not mean *undo my break*; it means *take HEAD*. Both files were
carrying **uncommitted** Phase E work, so it threw that away — 52 keyword
rules and 41 lines of icon map — and the gate then failed unbroken, for a
reason that had nothing to do with the break. It was recovered by
re-running the generators, and the figures were re-measured afterwards to
prove it (166 rules, 45 icon entries, no strays, nothing missing).

> **Never restore a deliberate break with `git checkout` while the work
> being verified is uncommitted.** Reverse the edit instead — a break
> script that takes `break` and `restore` cannot make that mistake.

The second lesson is smaller and cost two runs: a grep for `^E ` finds
nothing in pytest's coloured output, because the line starts with an
escape sequence. The first "verification" of the shared-icon half looked
like a pass.

## 6. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2947 passed, 22 skipped** |
| `flutter analyze` | **No issues found** |
| `flutter test --exclude-tags golden` | **3139 passed** |
| Categories | **22 expense** (21 offered, `bills` retired), **13 income** |
| Ids renamed or split | **none** |
| Seeded keyword rules | 114 → **166**; 21 re-pointed; none land unoffered |
| Both languages | **21 new keys in each** — 19 categories, plus *More* and the sheet's title; none removed |
| Migrations | **none** — the list is code, not a table |
| Line endings | LF, no doubled CR |
| Gates verified by breaking | **6 of 6**, each failing for its own reason (§5) |

---

## 7. Architectural decisions

**D385** — The taxonomy is written once and the seven places that must
agree are generated from it.

**D386** — An id is never renamed and never split. A label is a
translation and may change freely.

**D387** — `retired` separates *offered* from *resolved*. Validation reads
the unfiltered list so a row under a retired category stays editable.

**D388** — `shopping` is kept: the directive's list is illustrative.

**D389** — A category id is never shared across both sides of the ledger
except `other`. Sharing costs the voice reader its side-inference.

**D390** — Category labels are short everyday words. The directive's
phrasings describe coverage, not display.

**D391** — A form's picker shows the **first group** for the chosen side
of the ledger plus a *More* sheet, rather than the whole list. Group
headings on the form were tried and reverted: eight of them made every
form carrying a picker taller than a phone. The group is taken from the
list rather than named, because `everyday` exists only for expenses.

**D392** — A retired category is shown when it **is** the current
selection. `retired` separates offered from resolved (D387), and a form
that cannot display what a record already carries re-files it on save.

---

## 8. Risk register

### Closed

**R99** — *new categories start with no keyword rules.* 52 patterns added
and 21 re-pointed, with a check that none points at an unoffered category.

### Changed

**R95** — *the category list is not a superset.* No longer a risk about
data loss, because nothing was split or renamed, and narrower again since
D392: a transaction or budget filed under `bills` is named everywhere it
is read **and shows its own category while it is being edited**, so
nothing re-files it by accident. What remains is only this: **an account
with history carries a category it cannot newly choose**, and there is no
way to re-file a batch of them. That is E2's deletion story, which needs
the same verb.

### New

**R103** — *there are two category pickers.* The transaction form has
`category_picker.dart`; the budget form has a private `_CategoryPicker` of
its own, with chips instead of tiles. Phase E had to fix each of them
separately — the first pass fixed one and shipped the other **still
offering a retired category** — and a third form would inherit neither
fix. Not merged here because the two render differently and unifying them
would redesign a shipped screen, which is beyond this phase's scope. The
cheap mitigation is in place and worth stating exactly: the **resolved**
half is held directly on both sides — `voice_flow_test.dart` for the
transaction form, a new `budget_crud_test.dart` case for the budget form,
and each was verified by breaking it. The **offered** half is held
directly only on the transaction form, by the *More* test; on the budget
form it is held by consequence, because six existing tests fail when that
form grows past the phone. Good enough to catch the regression that
actually happened, and not the same thing as a gate.

### Unchanged

**R97**, **R100**, **R101**, **R102**.

---

## 9. What E2 needs

A `custom_categories` table (engine, additive), endpoints under
`/categories/custom/`, a picker that merges the system list with the
account's own, and the question the first pass of this proposal flagged:
**what happens to the rows pointing at a custom category somebody
deletes.** Refusing with a count and offering to re-file is the shape that
does not lose anything.
