# Release 1, Phase 2 — Stage 25: all thirty-four, and a gate that was lying

**Status: complete.** Stage 24 compared eleven fixtures and classified
twenty-three. This stage compares all thirty-four — and found that the
gate it shipped last week had been answering confidently about three
fixtures it had never read.

---

## 1. The classification was a cost estimate, and it was wrong

Stage 24 left twenty-three fixtures in `NOT_COMPARED`, each with a reason
of the form *"needs a seeded ledger"* or *"needs a provider stub"*.

Both turned out to be cheaper than that reads:

- **The ledger** is the four rows the suite already created. A
  transaction, a budget, a goal and a contribution are enough for a
  report, a category breakdown, a budget board, a savings board, a
  dashboard, a movement page and a trend point.
- **The providers need no stub.** `LIFEPILOT_ASSISTANT_PROVIDER` and
  `LIFEPILOT_EXTRACTION_PROVIDER` both default to a rule-based engine
  that runs in process and needs no credential — which is decision D24's
  whole point and something the estimate forgot.
- **The notices need no sweep by hand.** The document the suite creates
  expired in October, so `POST /notifications/sync/` produces one.

Thirty-two fixtures are now compared against a real payload. The other
two have **no shape of their own**: `wireExpiryNotice` and
`wireNoteReminderNotice` are a `wireNotice` with particular words in
them, so the suite checks the only thing worth checking — that the
fixture they delegate to is itself compared.

`NOT_COMPARED` is empty, and kept, because the next unreachable payload
should have somewhere to be named.

---

## 2. The gate had been reading the wrong fixtures

Stage 24's parser found a fixture's map by searching **forward** from the
declaration for `=> {`. Three fixtures have no such thing:

| | |
|---|---|
| `wireExpiryNotice` | `=> wireNotice(…)` — delegates |
| `wireNoteReminderNotice` | the same |
| `wireConversation` | `final payload = <String, Object?>{…}` then `return payload` |

For all three the search ran past the fixture and into the **next one**,
and reported that one's keys. The accounting test still passed, because
every name was accounted for; it was the key sets that were fiction.
`wireConversation` was recorded as having a message's four keys, and both
notice fixtures as having the notification settings' five.

Nothing was wrong in the app or the server, and nothing was being falsely
reported as correct — all eleven *compared* fixtures had real maps. But
it would have become a false pass the moment one of those three was
promoted, which is exactly what this stage does.

The parser now bounds its search at the next declaration, knows the three
body shapes, and **raises on a fixture with no map of its own** rather
than guessing. A check that answers about something it did not read is
worse than no check, because it is reported as a pass.

---

## 3. One fixture served two payloads

`wireReport` stood in for both `/dashboard/summary/` and
`/reports/summary/`. Those differ:

| | dashboard | report |
|---|---|---|
| `recent` | **yes** | no |
| `previous_period` | no | **yes** |

The app reads neither field, so nothing was broken — and nothing was
checkable either, which is the part worth fixing. `wireReportSummary` is
new, spelled out rather than derived from its sibling, and the report
repository's tests now use it.

**Spelled out on purpose.** The first version computed itself from
`wireReport` and removed a key, which the parser cannot read — and
deriving one fixture from another is how two payloads came to share one
shape in the first place.

---

## 4. The acceptance gate

| Gate | Verified by |
|---|---|
| **A rename in a nested payload fails** | renaming `share` → `portion` in a category slice; the suite names `wireSlice` and the key |
| **A delegating fixture must delegate to a compared one** | the new `DELEGATES` check |
| **A fixture with no readable map raises** | the parser, which is how the three above were found |
| **Every fixture is accounted for** | thirty-two compared, two delegating, `NOT_COMPARED` empty |

---

## 5. Files

| | |
|---|---|
| `tests/test_app_contract.py` | the parser rewritten; eleven payloads become thirty-four comparisons; accessors for the nested half |
| `mobile/test/api/fake_backend.dart` | `wireReportSummary`, spelled out |
| `mobile/test/api/api_report_repository_test.dart` | twelve sites point at it |
| `CLAUDE.md` | all thirty-four, and the rule that a fixture spells its map out |

No production code changed, in either language.

---

## 6. Architectural decisions

### D252 — A fixture spells its map out

A fixture that assembles itself cannot be read by anything but Dart, and
its value was never the assembling — it is that somebody wrote down what
the screen expects. Two concrete costs of the alternative are in this
stage: a parser that could not read `wireConversation`, and two payloads
that shared one fixture for a year.

### D253 — The table holds an accessor, not a key

Half the fixtures are nested. Comparing `wireSlice` against the report
that contains it would have passed — the report has more keys than the
slice — and proved nothing. An accessor says *which object*, so a nested
fixture is held to a nested payload.

### D254 — A delegating fixture is checked for what it is

It has no shape, so there is nothing to compare. The question it raises
is whether the thing it delegates to is compared, and that is the
assertion.

---

## 7. Findings

### My own gate was the defect this stage found

Covered in §2, and worth stating as a rule: **a new check's first
findings deserve more suspicion than the code**. Stage 24 ended with that
lesson from a parser bug that looked like a drift; Stage 25 opened by
finding the same parser had been silently wrong about three fixtures the
whole time.

What made it survive a stage is that it failed *quietly in the right
direction*: a fixture given the wrong key set still passed the accounting
test, and the comparison only ran on fixtures whose maps it had read
correctly. A check can be wrong in a way that produces no failures at
all, and then the only way to notice is to extend it.

### Two payloads needed real behaviour, not plausible input

The same lesson as Stage 24's silent drafter, twice more:

- *"How much did I spend on food?"* answers in prose and carries **no
  insights**, so `wireInsight` had nothing to compare against. The
  question had to be one the rule-based engine answers with a breakdown.
- `insights[0]["rows"]` is empty — the headline insight carries no rows
  and the breakdown beside it does. The accessor looks for the first
  insight that has rows and says so if none does.

### The window parameters are not what they look like

`/reports/summary/?month=2026-11` answers **200 with an empty
breakdown** rather than refusing an unknown window, so the first version
reached `categories[0]` of nothing. The endpoint wants `period` and
`anchor`, which `test_api_reports.py` has always used.

Not a defect — a window nobody asked for is a reasonable thing to answer
emptily — but worth knowing that an empty payload from this endpoint can
mean *you asked wrongly*.

---

## 8. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2613 passed, 22 skipped** — the same count as Stage 24: this stage added comparisons inside existing tests, not new ones |
| `flutter analyze` | **0 issues** |
| `flutter test --exclude-tags golden` | **2374 passed** — run in full because `fake_backend.dart` is shared by every API test |
| The gate, broken on purpose | a nested rename, caught and named |

---

## 9. Outstanding

- **The comparison is of keys, not types.** A field that changed from an
  int to a string would pass. Worth knowing; catching it means reading
  the Dart parse site rather than the fixture, which is a different
  gate.
- **One payload per shape.** The suite compares one document, one note,
  one recording — not a soft-deleted one, not an empty list. Those are
  their own suites' business.

---

## 10. Decision log additions

D252 — a fixture spells its map out.
D253 — the table holds an accessor, not a key.
D254 — a delegating fixture is checked for what it is.

---

## 11. Risk register

### Closed

**R73** — all thirty-four wire fixtures are held to the server: thirty-two
against a real payload, two through the fixture they delegate to.

### Added

| | What | Why it is not fixed here |
|---|---|---|
| **R74** | The contract gate compares key **names** and not types, so a field whose type changed — an int that became a string, a list that became an object — would pass it | Types live at the Dart parse site, not in the fixture: the app's `_int(body['x'])` coerces, which is what makes the app tolerant and the gate blind. Catching it means comparing against the repository's parse calls, which is a different piece of work and a bigger one |
