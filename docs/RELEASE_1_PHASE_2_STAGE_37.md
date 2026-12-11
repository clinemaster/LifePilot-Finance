# Release 1, Phase 2 — Stage 37: the contract gate reads the maps inside the maps

**Status: complete.** Risk **R75**, and the eighth member of a family
Stage 29 found seven of.

---

## 1. Scope

The app's idea of a payload is held to the payload by
`tests/test_app_contract.py`: Stage 24 compared the **names** a fixture
expects, Stage 29 added the **types**. Both stopped at the top level.

Fifty-six of the fixtures' fields are a map or a list, and what was
inside them was compared by **nothing**. A recording's `transcript`, a
report's `metrics`, a notice's `params`, a page's rows: every field they
hold could have disagreed with the server in name and in type, and every
gate stayed green.

---

## 2. What it took

`Shape` replaces a bare kind string: a type, plus the fields inside a map
literal, plus the shape of a list's first element, plus the name of a
fixture a value defers to (`'totals': wireTotals(...)`).

`_walk` compares one level of a fixture against one level of a payload
and recurses — into a map, and into the **first element of a list of
maps**, which is where a page's rows are. One walk serves the name gate
and the type gate, so the tree is not built twice.

| | before | after |
|---|---|---|
| fields the gate can see | 315 | **420** (99 of them nested) |
| values compared by type | ~250 | **364** |

---

## 3. What it found

### `wireRecording.transcript.id` — `String`, where the server sends `int`

Stage 29 corrected six fixtures that spelled a record's id as a string
and found seven such fields. This is the eighth, one level down, and it
survived that stage for exactly the reason R75 names: the gate could not
see inside a nested map.

Nothing was broken in production — every repository reads an id as
`'${row['id']}'`, which is what let the first seven hide too.

### A nested map can be invisible because the *payload* says nothing

The first run of the nested walk passed, which was suspicious. It passed
because `records` captured the recording from its **create** response,
where `transcript` and `minutes` are `null` — and a null says nothing
about a shape, so the walk correctly skipped it.

The fixture describes a recording that **has** been transcribed and
written up, so the payload it is compared against has to be one too. The
fixture now reads the recording back after the transcript and the minutes
exist, and asserts both are there before comparing — otherwise the gate
would be green over two maps it never looked at.

That is the stage's lesson, and it is the same one as Stages 32 and 34
from a third direction: **a comparison is only as good as the row it is
given.**

### One field that genuinely has no shape

`wireNotice.params` carries `{category, percent}` — a budget notice's
params — and the notice `records` builds is a document expiry, whose
params are `{title, kind, days}`. Both are correct; they are different
templates.

It is classified in `VARIES`, with the reason and with where the real
contract *is* held: `tests/test_api_notifications.py` reads
`notice_wording.dart` against `notifications.TEMPLATES`, and
`mobile/test/notifications/inbox_test.dart` fails if a template has no
seeded notice. The table is for a field with no fixed shape — not for one
nobody wants to compare.

---

## 4. A gate that had gone vacuous

`test_every_value_this_suite_cannot_type_is_named` asked
`if kind is None` over a fixture's fields. Once a field became a `Shape`,
`shape is None` was never true and the test passed over everything.

It now walks the tree and reads `shape.kind`, and the near-miss is
written into the helper it uses, because this file is full of warnings
about exactly that mistake. It immediately found two values it could not
type — `wireReport.period.days`, a `Duration` getter plus one — so the
parser learned `.inDays` and its five siblings.

---

## 5. The gates

| Gate | Broken by | What it said |
|---|---|---|
| **nested names** | `'language'` → `'tongue'` inside `transcript` | *wireRecording expects 'transcript.tongue'; the payload has none* |
| **nested types** | `'segment_count': 412` → `'412'` | *wireRecording.transcript.segment_count: the app reads str, the server sends int* |
| **a fixture used inside another is compared** | — | new: a nested delegate (`'totals': wireTotals(...)`) must itself be in `COMPARED` or `NOT_COMPARED`, which was invisible before |
| **nothing is untypeable in silence** | — | now walks the tree, and cannot pass by finding nothing |
| **amounts, at any depth** | — | `_amounts_in` recurses, so a `*_minor` inside a nested map is held to Rule 2 |

---

## 6. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2645 passed, 22 skipped** |
| `flutter test --exclude-tags golden` | **2781 passed** — unchanged, which is the point: one fixture value corrected, no behaviour touched |
| `flutter analyze` | not run — no `lib/` file changed; one test fixture did |
| Migrations | none |
| Line endings | LF, no doubled CR |

---

## 7. Architectural decisions

### D293 — A fixture's shape is a tree, and the gate walks it

Stopping at the top level was never a decision, only the first version.
The tree is what the fixtures have always been.

### D294 — A list is compared through its first element

A page's rows are the shape that matters, and comparing every row would
check the same keys N times. The first row is where drift shows.

### D295 — `VARIES` is for a field with no fixed shape

Exactly one field in the product qualifies, and the entry says where its
real contract is held instead. A table like this is a liability if it
becomes a place to put inconvenient fields, so it names the alternative.

### D296 — A payload compared must be one the fixture describes

A create response has nulls where a detail response has maps. The fixture
says *transcribed and written up*; the payload it is held to now says the
same, and the fixture asserts that before comparing.

---

## 8. Findings

### Three stages, one sentence

Stage 32: a sweep is only as good as the data it seeded. Stage 34: a
fixture called *everything* has to mean it. Stage 37: a comparison is
only as good as the row it is given — and the row it was given had two
nulls where the interesting shapes live.

All three were green checks over the wrong input, and all three were
found by making the check reach further rather than by anything failing.

### The gate that stopped asking

A test whose subject changed type under it kept passing — and would have
kept passing for ever, reporting nothing. The two things that saved it
were running it immediately after the type change and reading its result
rather than its exit code. Worth repeating: **when a test's input type
changes, the test is a suspect.**

---

## 9. Outstanding

- The walk compares a list's **first** element. A payload whose rows
  differ in shape — none exist today — would be compared on one of them.
- A nested map whose payload value is `null` in the compared record is
  still skipped, which is right; what the stage added is the discipline
  of asserting the record has one. Three fixtures reach nested maps that
  the `records` payloads happen to fill; a fourth added later could be
  silently skipped again.
- R65, R67, R71, R76 (the notify half), R81, R82 unchanged.

---

## 10. Decision log additions

D293 — a fixture's shape is a tree, and the gate walks it.
D294 — a list is compared through its first element.
D295 — `VARIES` is for a field with no fixed shape.
D296 — a payload compared must be one the fixture describes.

---

## 11. Risk register

### Closed

**R75** — the name gate and the type gate read a fixture's nested maps
and its lists' rows, 420 fields in all, and found a nested id of the
wrong type on the first run.

### Added

None.
