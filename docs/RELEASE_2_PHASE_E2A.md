# Release 2, Phase E2a — categories an account invents for itself

**Status: complete.** The engine, the storage, the API and the contract.
The app half is **E2b** and is not in this stage.

This is the half of §2 that a code-defined list cannot do. The directive
asks for categories *"configurable without application code changes for
every new category"*, and a compiled app cannot be handed a new icon or a
new translation by a configuration file — so the extensible half is a
table and the fixed half stays in code where both sides agree about it.

Proposal: `docs/PROPOSED_RELEASE_2_FINANCE_EXPANSION.md` §2, decision
**Q7** (*additive hybrid*). Phases A–E1: `docs/RELEASE_2_PHASE_A_AND_B.md`,
`_C.md`, `_D.md`, `_E1.md`.

---

## 1. The decision this phase turns on is the id, not the table

A custom category's row is five columns and took ten minutes. The
question that took the thinking was: **what string does a transaction
carry when it is filed under one?**

`categories.label_for` has **ten call sites** — the transaction
serializer, the analytics breakdown, the budget board, the recurring
payload, the assistant's tools, a notification sentence, an insight, the
voice reader — and not one of them can read a database, because
`categories.py` is a value-type module that imports `models` and nothing
else. A row id in the column (`custom:7`, or just `7`) would mean every
one of those ten sites needs the account's list threaded to it, and a site
that forgot would print `Custom:7` to somebody.

So the id is **`custom:` + a slug of the label**:

| | |
|---|---|
| `Shule` | `custom:shule` |
| `Shule ya Juma` | `custom:shule-ya-juma` |
| `Mama's shop` | `custom:mama-s-shop` |
| `!!!` | *refused — there is no id to derive* |

Three things fall out of that, and they are why it is worth the ugliness
of a colon in a column:

- **The account's list is an improvement, not a requirement.**
  `label_for("custom:shule-ya-juma", …)` reads *Shule Ya Juma* through the
  de-slug fallback this function has had since Phase 1 — *"showing that
  string is more use than showing nothing"*. With the list it is exactly
  *Shule ya Juma*. A call site that cannot pass it is **degraded, not
  broken**, which is the property that matters when the eleventh call site
  is written by somebody who has not read the docstring.
- **It cannot collide with a system id**, which are all `[a-z]+`. So
  somebody may name their own category *Food*: it becomes `custom:food`,
  a different category from `food`. (It is refused anyway — see §4.)
- **`is_custom` is a pure function**, so the ARB-key gate, the icon gate
  and the seeded-rule gate skip these ids without knowing an account's
  rows.

The cost is stated rather than hidden: **a custom category can never be
relabelled**, because D386 says an id is never renamed and the id holds
the label. Making a new one is the answer, and there is deliberately no
PATCH endpoint.

---

## 2. Three validation sites, not one

The expensive thing to find was not the ten read sites but the **write**
sites. A category is validated in three places in the engine, each
calling `catalogue.find`, and each would otherwise answer *"that is not a
category"* to an account using its own:

| | |
|---|---|
| a transaction | `services._valid_category` |
| a budget plan | `budgets.validate` |
| a schedule | `recurrence.validate` |

All three now take `custom=`, defaulted to empty so that every existing
caller is unchanged, and the five service functions that write pass the
account's list. The default is not laziness: a caller that leaves it out
is asking *"is this one of the ones we ship?"*, which is a different and
sometimes correct question.

**And a fourth site, at the edge, had to go.**
`TransactionWriteSerializer.validate` checked the category against the
side of the ledger — correct until this phase, and then provably wrong,
because whether `custom:shule` exists depends on **whose** ledger it is
and a serializer cannot answer that without reading the database. The
codebase had already argued this case against itself: the sibling
`TransactionPatchSerializer` overrides that very method to do nothing,
under a docstring reading *"validating it here would mean reading the
database from a serializer"* and *"a rule enforced here and in the engine
would be two copies, and the engine's is the one that cannot be
bypassed"*. So the duplicate is gone and `services._valid_category` is the
one authority. Removing it changed no response except the one that was
wrong.

> **A test found this, not a review.** The engine tests passed — they
> bypass the serializer — and the HTTP test that filed a transaction under
> a custom category got a 400.

---

## 3. Deleting one: refuse with a count, then re-file

Rows point at a category, and the three available answers are not equally
good. `RESTRICT` leaves somebody stuck with a category they no longer
want. Reassigning to `other` silently edits their records, which is what
§7 of the directive is about. So:

1. `DELETE /categories/custom/{id}/` → **400 `category.custom.in_use`**,
   whose sentence carries the count: *"3 of your records are filed under
   Shule. Choose where to move them, then delete it."*
2. `DELETE … {"refile_to": "education"}` → moves every row, then deletes,
   and answers with what moved per table.

A category nothing points at needs no second request.

### The thing the proposal got wrong, and it is the serious one

It described this merge story as being about **transactions and budgets**.
That was written before Phase C existed. Measured against a live schema,
**six** columns hold a category:

| table | |
|---|---|
| `transactions` | counted and re-filed |
| `budget_plans` | counted and re-filed |
| `recurring_schedules` | counted and re-filed — **Phase C, and the one that bites** |
| `categorization_rules` | counted and re-filed |
| `rules` | dead: v10's seed source, read once and never again |
| `budgets` | dead: the table `budget_plans` replaced, and it has no `user_id` at all |

A transaction pointing at a category that no longer exists is a row with
an odd label. An **active schedule** pointing at one goes on writing such
rows, every month, into a category no picker offers — which is Phase E1's
R99 arriving through a different door, and it would have shipped.

So `db.CATEGORY_HOLDERS` is a registry and **the registry is a gate**, in
the shape this project already uses for `uploads.TICKETED` and
`rotation.COLUMNS`: it reads `db.py`'s own CREATE TABLE statements and
fails on a seventh table that carries a category and is classified
nowhere. Reading the source rather than a migrated database means it fails
the day such a table is *written*, not the day somebody migrates.

---

## 4. Five refusals, where the proposal named three

The two it did not name are the ones a form actually needs:
`category.custom.unreadable` (a label with no letters or digits has no id
to be stored under) and `category.custom.too_long`.

`category.custom.duplicate` deliberately does **not** distinguish a clash
with the account's own from a clash with a shipped category. From where
the user is standing, *"you already have a category called Food"* is the
same sentence and the same fix either way, and a second code would only
let the app report which of the product's internals it hit. It compares
**slugs**, and against shipped **labels** as well as shipped ids — so
*Power and water* is taken even though that category's id is `utilities`.

`category.custom.limit` is **thirty per side**, and it is a guess with a
reason in the manner of `queue.STALE_AFTER`. What it protects is not the
table — rows are free — but the *More* sheet somebody has to read and the
merge story, since every category is one more thing that can be deleted
while rows point at it.

**`InvalidCategory` was missing from `errors.FIELD_ERRORS`** and the gate
Phase C added for exactly this caught it: a bad label answered **500**
until it was named there. That is the second time that gate has paid for
itself.

---

## 5. One audit event, not three

Creating or deleting a category of one's own is **not** on the trail, for
the reason a transaction and a budget are not: it changes no record.
Deleting one that rows point at **does** — it rewrites four tables in one
operation, which is the largest bulk edit to somebody's financial records
anywhere outside the account purge.

So `CATEGORY_REFILED` is written when something actually moved, and not
when nothing did. `tests/test_audit.py::TestTheWords` then required a
sentence in the app in both languages, which is `eventCategoryRefiled`.

---

## 6. The gates, and what each one failed for

Five, each verified by breaking it and watching it fail **for its own
reason**:

| Broken on purpose | What failed |
|---|---|
| a table declared with a `category` column, classified nowhere | `AssertionError: ['savings_goals']` — and all ten deletion tests still passed, which is what proves this gate is about *declarations* |
| the registry stops reaching `recurring_schedules` | the schedule is not re-filed: `assert {} == {'recurring_schedules': 1}` |
| the unique index is removed | only the test driving `db.add_custom_category` **directly** fails: `DID NOT RAISE` |
| `own_categories` ignores the owner | one account files under another's category: `DID NOT RAISE` |
| the in-use check is skipped | the deletion orphans rows instead of refusing |

The third is Phase B's lesson applied in advance: *a service guard hides a
storage guard.* `create_custom_category` refuses a duplicate before the
database ever sees one, so every test that goes through the service is
blind to whether the index exists — and the index is what protects a
ledger written by a CLI command, a second writer, or a bug in the
service.

**Four existing gates caught things before any new test ran**, which is
worth recording as the main argument for having them:

- `test_ownership.py` — the purge walk wanted a row in the new table.
- `test_data_rights.py` — the **account export** had to carry it, or an
  export would hand somebody a ledger full of `custom:shule` ids whose
  words were gone (R82's shape).
- `test_api_refusals.py` — `InvalidCategory` absent meant 500.
- `test_api_reference.py` and `test_isolation.py` — the endpoints had to
  be documented, swept for cross-account leakage, and classified with a
  two-account test that actually drives them.

---

## 7. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **3000 passed, 22 skipped** |
| `flutter analyze` | **No issues found** |
| `flutter test --exclude-tags golden` | **3139 passed** |
| Schema | **v15**, one table, one unique index, additive, no backfill |
| New engine tests | **48** in `tests/test_categories_custom.py` |
| Gates verified by breaking | **5 of 5**, each for its own reason |
| Endpoints | 2 new, both documented and swept in both languages |
| Migrations | engine **v15**; Django **audit 0009** (one choice added) |
| Line endings | LF, no doubled CR |

---

## 8. Architectural decisions

**D393** — A custom category's id is `custom:` + a slug of its label, so
every read path can render it without a database. The account's list makes
a label exact; it is not what makes it readable.

**D394** — A custom category is never relabelled (D386 applied: the id
holds the label). There is no PATCH endpoint; making a new one is the
answer.

**D395** — Uniqueness is `(user_id, kind, slug)` as a column and a plain
index, not `lower(label)` as an expression index: the normalisation rule
belongs where the code can also read it, and the slug is the thing that
has to be unique because it is the thing that becomes the id.

**D396** — Deleting a category rows point at refuses with a count, and
re-files only when the user names a destination. Four tables are counted,
`recurring_schedules` among them.

**D397** — A category is validated in the engine and nowhere else. The
transaction serializer's duplicate check is removed, because only the
engine knows whose ledger it is.

**D398** — Custom labels are never translated, and custom categories get
no icon of their own, no keyword rule, and no place in voice extraction.
Each absence is a decision: a user's own word has no translation, the
`?? other` icon arm was already right, a rule nobody wrote should not
guess, and the voice reader infers a side of the ledger from words it
knows.

---

## 9. Risk register

### New

**R104** — *a multi-word custom label is capitalised differently where
the account's list is not loaded.* `Shule ya Juma` reads as *Shule Ya
Juma* through the de-slug fallback. The write paths and the two endpoints
that matter pass the list; a breakdown label in a report may not. It is
cosmetic, it is bounded to multi-word labels, and the alternative —
normalising what somebody typed — was rejected because this product does
not invent words for people.

**R105** — *a label in a non-Latin script cannot be stored.* `slug_for`
keeps `[a-z0-9-]`, so such a label slugs to nothing and is refused with
`category.custom.unreadable`. Acceptable here because both of this
product's languages are Latin-script, and stated because it would not be
acceptable elsewhere.

**R106** — *a custom category has no keyword rules*, so a CSV import never
files into one by itself. Deliberate (nothing should guess what somebody's
own word means), and worth keeping visible because the person who made the
category is the person most likely to expect it.

### Changed

**R95** — unchanged in substance, but E2 gives it the verb it was waiting
for: `db.refile_category` is what a future "re-file everything under
`bills`" would use.

### Unchanged

**R97**, **R100**, **R101**, **R102**, **R103**.

---

## 10. What E2b needs

The app half: a repository and a mock that plays the server, the picker
merging the shipped list with the account's own, a screen to add and
remove one, the two-step delete with its count rendered, and the ARB keys
for all of it. The picker work is mostly done — `offeredFor` already
returns `mine` last and the *More* sheet already scrolls — so the new
surface is the management screen and the re-file dialogue.
