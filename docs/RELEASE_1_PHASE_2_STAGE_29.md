# Release 1, Phase 2 — Stage 29: the types on the wire, and Rule 2 where it is stated

**Status: complete.** The contract gate compared names; now it compares
types — and the first run found that six fixtures had been describing a
record's id as the wrong thing since the stage each was written.

> This is the work Stage 26 would have done. It was skipped on
> instruction then; nothing else open is larger.

---

## 1. Scope

**R74**, raised in Stage 25:

> *`tests/test_app_contract.py` compares the key **names** a fixture
> expects against the payload the server really sends. It does not
> compare types.*

Two things follow from that, and the second is the one that matters.

A **rename** is caught today: the app reads `null`, the gate fails, a
screen would have shown its empty state. A **type change** is not, and it
fails more quietly — `amount_minor` arriving as `"12500"` or `125.0`
leaves `_int(value)` returning its fallback, so the figure on the screen
is **zero** and nothing anywhere says why.

Which makes this stage about Rule 2 as much as about the gate:

> **Integer minor units cross every boundary** — storage, domain, JSON,
> Dart. Never float, never `Decimal`, never a formatted string as the
> only representation.
> — `CLAUDE.md`, architectural rule 2

The JSON boundary is this payload. Before this stage it was checked by
**two hand-written assertions**: one row in `test_api_transactions.py`
and one point in `test_api_reports.py`. Two fields, of two payloads, out
of thirty-two.

---

## 2. Reading a type out of a fixture

The fixtures are Dart, so the types have to be inferred from the source.
Three sources, in the order they are tried:

| | |
|---|---|
| **a literal** | `'nida'`, `2048`, `true`, `null`, `[…]`, `{…}` |
| **a parameter** | `String id`, `int? daysUntilExpiry`, `List<Map<String, Object?>>? recent` — the signature declares it |
| **a local `final`** | `rows`, `ratio`, `done` — typed from the expression assigned to them |

Plus enough expression reading to cover what these files actually
contain: `a ?? b`, `condition ? a : b` (the arms must agree), a
comparison (always a bool), `.length` / `.round()` /
`.toIso8601String()`, arithmetic between numbers, a null-aware element
(`'recent': ?recent`), and a call to another fixture (a map).

**All 315 values in the four fixture files are read.** `UNTYPED` — the
table that would name any that are not — is empty, and stays in the file
for the reason `NOT_COMPARED` does: an expression too clever to read is
allowed, it just has to be written down. `test_every_value_this_suite_cannot_type_is_named`
fails on one that is not.

The comparison itself has one trap worth naming: **`bool` is checked
before `int`**, because in Python `True` *is* an `int`, so an int test
would accept a boolean and a count that turned into a flag would pass.

---

## 3. What the first run found

Seven fields, in six fixtures:

| Fixture | The app's fixture said | The server sends |
|---|---|---|
| `wireDocument.id` | `String` | `int` (`document.pk`) |
| `wireFile.id` | `String` | `int` (`stored.pk`) |
| `wireNote.id` | `String` | `int` |
| `wireFolder.id` | `String` | `int` |
| `wireRecording.id` | `String` | `int` |
| `wireMinutes.id`, `.recording_id` | `String` | `int` |

**Nothing was broken**, and that is the finding. Every repository reads
an id as `'${row['id']}'`, so a number arrives and is stringified — the
app's models keep ids as Dart strings on purpose, so a future identifier
that is not a number still fits. The tolerance is why six fixtures could
describe a contract the server has never honoured, through the stage that
wrote each of them, while `wireTransaction` beside them had `int id = 1`
right from the start.

What it cost is fidelity: **every repository test in those four files was
reviewed against a payload shape that does not ship.** A repository that
one day read `row['id'] as String` would have passed every test here and
crashed on the first real response.

The fixtures now say `int`, and the seventy-four tests over them pass
unchanged — which is the proof that the app's tolerance is real rather
than assumed.

---

## 4. Rule 2, enforced where it is stated

Two new gates, one per side of the wire:

- **the server's side** — every `*_minor` and `*_cents` value in every
  payload this suite builds, walked to any depth through lists and nested
  objects, must be an integer or `null` (a month with no records is
  `null`, not zero);
- **the app's side** — no fixture may spell an amount as a double or a
  string. A fixture is what every repository test is reviewed against, so
  a fixture with `'amount_minor': '12500'` in it would teach the next
  person the wrong contract even while the server was right.

Twenty-four amount fields exist across the fixtures, and the wire walk
finds more than that, because it descends into the per-currency totals
and the rows inside a page. Both gates refuse to pass vacuously: each
asserts it actually found something to check.

---

## 5. The gates, each verified by breaking it

| Gate | Broken by | What it said |
|---|---|---|
| types match | `'file_count': 2` → `'2'` | *wireDocument.file_count: the app reads str, the server sends int (0)* |
| every value is readable | `'byte_size': somethingClever(2048)` | *a fixture value whose type nothing can read … name it in UNTYPED with a reason* |
| amounts are integers on the wire | `"amount_minor": float(plan.amount)` in `api/budgets.py` | *wireBudget.amount_minor is float (200000.0)*, and the board row beside it |
| amounts are integers in the fixtures | `'income_minor': 1900000.0` | *wireTotals.income_minor is written as double* |

The third is worth noting: breaking the **server** produced two failures,
one for the budget payload and one for the same amount nested inside the
board — which is the depth-first walk doing its job rather than checking
the top level and stopping.

---

## 6. Architectural decisions

### D263 — Types come out of the fixtures, not out of a schema

The alternative was to declare the expected type of every field somewhere
— a schema beside the fixtures. That is a third copy of the contract, and
a third thing to keep in step. The fixture already states the type by
being Dart; reading it is strictly less to maintain, and the cost is a
hundred lines of expression reading in one test file.

### D264 — An unreadable value is named, never skipped

A gate that silently ignores what it cannot parse reports a clean run
over a subset nobody can see. Stage 24's own defect was exactly that
shape — a parser that answered confidently about fixtures it had not read
— so `UNTYPED` exists before it is needed.

### D265 — The fixtures were corrected to the server, not the server to the fixtures

The ids are numbers because they are primary keys, and the app wants
strings because an id should not have to be a number forever. Both are
right; only the fixture was wrong, and `wireTransaction` had already
settled which way round that goes.

### D266 — Rule 2 is checked at the boundary, in both directions

The rule names four boundaries and the JSON one had two spot-checks.
Walking every payload this suite already builds costs nothing extra and
covers all of them.

---

## 7. Findings

### A tolerant reader hides a wrong contract indefinitely

`'${row['id']}'` accepts a string, a number, a bool and a map. That
tolerance is good behaviour at the edge of a network and it is also why
six fixtures were wrong for twenty-odd stages with every test green. The
general shape: **the more forgiving the reader, the less the test tells
you about the sender** — which is the argument for holding fixtures to
real payloads rather than to the app's ability to cope.

### The sibling that was right all along

`wireTransaction` sat in the same file as four of the wrong ones with
`int id = 1`. Nothing compared fixtures to each other, so one being right
did nothing for the others. Consistency between hand-written fixtures is
not evidence of anything until something reads them both.

---

## 8. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2618 passed, 22 skipped** |
| `flutter test --exclude-tags golden` | **2409 passed** |
| `flutter analyze` | not run — no `lib/` file changed; three test files and one Python test did |
| Values typed | **315 of 315**, `UNTYPED` empty |
| Both languages | no new strings |
| Migrations | none |

---

## 9. Outstanding

- The type gate reads **top-level** values only, as the name gate always
  has. A nested object's fields are compared when a fixture for that
  object is itself compared (`wireSegment`, `wireSlice`, `wireNotice`),
  which covers most of them — but a one-off nested map inside a fixture
  is still unchecked. **Added as R75.**
- The amount walk recognises a money field by its **name** (`*_minor`,
  `*_cents`). A field holding minor units under some other name would be
  missed; there are none today, and `test_api_reference.py` holds the
  payload's documented field list, so a new one arrives with a name
  somebody chose on purpose.
- R65, R67, R71 unchanged.

---

## 10. Decision log additions

D263 — types come out of the fixtures, not out of a schema.
D264 — an unreadable value is named, never skipped.
D265 — the fixtures were corrected to the server, not the other way.
D266 — Rule 2 is checked at the boundary, in both directions.

---

## 11. Risk register

### Closed

**R74** — the contract gate compares the type of every value as well as
its name, and found six fixtures describing an id as a string that the
server has always sent as a number.

### Added

| | What | Why it is not fixed here |
|---|---|---|
| **R75** | The name and type gates read a fixture's **top-level** fields. A map written inline inside a fixture, rather than as a fixture of its own, is compared by neither | The fix is to require that any nested map becomes its own `wire…` — a refactor of the fixtures rather than of the gate, and worth doing deliberately rather than as a footnote to this one |
