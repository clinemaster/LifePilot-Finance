# Release 1, Phase 2 — Stage 24: an inspection, and the seam it found

**Status: complete.** The register had nothing large left, so this stage
went looking for what the register does not know.

Stages 13 to 23 each took the largest open item off a list I had been
keeping. By Stage 24 that list held product decisions, accepted costs,
deployment items and three things blocked on dependencies this project
deliberately does not carry. Continuing down it would have meant doing
the smallest things left while assuming the list was complete.

So: inspect first, then fix what the inspection finds.

---

## 1. What was inspected, and what held

| Surface | Probe | Result |
|---|---|---|
| **Environment** | every `LIFEPILOT_*` the code reads vs. `BACKEND_SETUP.md` | 39 of 41 documented — **two gaps**, §3 |
| **A fresh install** | `migrate`, then all three `--check` commands, then `--policy` | all pass, all exit 0 |
| **The other interface** | the CLI against the server's own database, with Django's tables in it | works; two runners, one file, no interference |
| **Polling** | does the app stop polling now that Stage 18 makes jobs fail sooner? | yes — Stage 17's two new export codes land in the *stop and show the sentence* branch |
| **The app's payloads** | what the app's fixtures expect vs. what the server sends | **no live drift, and nothing watching** — §2 |

Four of five held. The one that did not is the subject of this stage.

---

## 2. The app's idea of the wire was tied to nothing

`mobile/test/api/fake_backend.dart` and the three `api_*_repository_test.dart`
files carry **thirty-four hand-written `wire…` fixtures** — Dart maps
spelling out the JSON each endpoint is believed to answer with.

They were accurate when written. Nothing held them to the server.

Rename a field server-side and every one of those tests keeps passing,
because each is tested against its own fixture. The app then reads `null`,
a screen shows a default, and nothing anywhere says why.

The project guards every neighbouring seam:

| | |
|---|---|
| `test_api_reference.py` | the server against its **documentation** |
| `test_api_documents.py` | the **mock** against the server's thresholds and labels |
| `test_api_recordings.py` | the app's `MeetingCode` against the **refusal catalogue** |
| — | the app's **payload** against the payload |

`tests/test_app_contract.py` is that last row.

### How it works

It builds the real thing: a document, a scan, a share, a note, a folder,
a transaction, a budget, a goal, a recording — and then gives the
recording audio, a transcript and a set of minutes, because those are the
payloads this phase changed most.

Then, for each fixture, it compares.

**The direction that fails is one-way.** Every key a fixture expects must
be a key the server sends; that is what catches a rename. A field the
server *adds* is reported and not failed, because additive is correct and
an app that ignores a new field is also correct.

The report is the interesting half:

```
fields the server sends that no fixture mentions:
  wireDocument: created_at, deleted_at, updated_at
  wireFile: created_at, is_stored
  wireRecording: measured_duration_ms
```

`measured_duration_ms` is Stage 16's field. It landed in the payload eight
stages ago and no fixture ever mentioned it — harmless, because nothing in
the app reads it, and exactly the shape of the thing that would not have
been harmless.

### Every fixture is accounted for

Eleven are compared against real payloads. The other twenty-three are
named in `NOT_COMPARED` with the reason — a derived report that needs a
seeded ledger, an assistant answer that needs a provider — and
`test_every_wire_fixture_is_accounted_for` fails on a thirty-fifth that is
neither. A fixture nobody compares is the one that drifts.

---

## 3. A cross-reference that pointed at nothing

Two settings the code reads were in no environment table:

- `LIFEPILOT_DISPLAY_DIGITS` — how many decimal places the **CLI and the
  dashboard** render. The stopgap for the two retained interfaces that
  still assume two places, so a ledger kept in shillings reads correctly.
- `LIFEPILOT_LANGUAGE` — the CLI's default language.

The first was worse than undocumented.
`PROPOSED_SYSTEM_ARCHITECTURE.md` says:

> *"`LIFEPILOT_DISPLAY_DIGITS` is the stopgap and `BACKEND_SETUP.md` says
> so."*

`BACKEND_SETUP.md` had never mentioned it. **A cross-reference nothing
checks is a claim, not a reference** — and this project has now found that
same shape three times (Stage 16's allowance figure, Stage 17's account of
what the export holds, Stage 22's count of mocks).

Both settings are documented, the claim is corrected, and
`test_api_reference.py` gained a gate: every `LIFEPILOT_*` the code reads
appears in `BACKEND_SETUP.md`, and every one documented there is still
read. One test-only setting is named as the exception.

---

## 4. The acceptance gate

| Gate | Verified by |
|---|---|
| **A renamed field fails the build** | renaming `expiry_state` → `state` in `document_payload`; the test names the fixture and the key |
| **An undocumented setting fails the build** | deleting the row just added; the test names the setting |
| **A new fixture must be classified** | the accounting test, which failed on `wireMinutes` and `wireSegment` until they were compared |

---

## 5. Files

| | |
|---|---|
| `tests/test_app_contract.py` | **new**, 3 tests over 11 real payloads |
| `tests/test_api_reference.py` | the settings gate |
| `docs/BACKEND_SETUP.md` | two settings |
| `docs/PROPOSED_SYSTEM_ARCHITECTURE.md` | the corrected claim |
| `CLAUDE.md` | the new seam |

No production code changed. This stage adds checks and documentation.

---

## 6. Architectural decisions

### D249 — The app's fixtures are held to real payloads, built through the API

The alternative — a generated fixture file — was rejected because a
generated fixture is not a statement of what the app *expects*. The value
of a hand-written fixture is that somebody wrote down what the screen
needs; the gap was that nobody checked it. So the fixtures stay
hand-written and a test builds the payload beside them.

### D250 — The failing direction is one-way

Fixture ⊆ payload fails; payload ⊄ fixture is printed. A server that adds
a field has broken nothing, and failing on it would make every additive
change a two-repository edit.

### D251 — Every fixture is compared or classified

The table is the gate's teeth. Without it, the suite would hold eleven
fixtures and silently ignore twenty-three, which is the shape of a check
that looks thorough.

---

## 7. Findings

### My parser read the next fixture's keys and it looked like a drift

The first version found `wireGoal` "expecting" five keys the server does
not send. It was a parser bug: `wireGoal` has a **block body** that
computes a ratio before returning its map, so the scan looking for `=> {`
walked past it into `wireMovement` and reported *that* map's keys.

The fix was six lines. What is worth keeping is the two minutes spent
believing the output: a new check's first finding is more likely to be the
check's own defect than the codebase's, and the way to tell is to go and
read the thing it is accusing.

### A transcript of pleasantries drafts to nothing

Building a real minutes payload needed a transcript the extractive drafter
would actually find decisions in. Three polite lines produced *"nothing in
this recording reads as a decision or an action"* — the correct answer
(R52, stated since Stage 10) and not a payload.

The suite now uses the same five lines `test_api_minutes.py` does. Worth
noting because it is the second time this stage that a test needed real
behaviour rather than plausible-looking input.

### The inspection's value was mostly in what it did not find

Four of five surfaces held, and the fresh-install probe in particular —
migrate, three deployment checks, the CLI over the same database — is the
first time this install path has been run end to end since the three new
modules arrived. Finding nothing there is the point of looking.

---

## 8. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2613 passed, 22 skipped** (2609 before) |
| `flutter analyze` / `flutter test` | **not run and not needed** — no Dart changed |
| Fresh install | `migrate` + `backfill_ownership --check` + `sweep_retention --check` + `encrypt_meeting_text --check`, all exit 0 |
| Both gates | verified by breaking each |

---

## 9. Outstanding

- **Twenty-three fixtures are classified, not compared.** Each needs
  something the suite would otherwise not need; the reasons are in the
  table and any of them could be promoted later.
- **The contract gate runs against SQLite only**, like the rest of the
  suite; the nightly PostgreSQL run covers it too.
- **R63, R64, R65, R67, R71** remain, all small or blocked, unchanged.

---

## 10. Decision log additions

D249 — the app's fixtures are held to real payloads, built through the API.
D250 — the failing direction is one-way.
D251 — every fixture is compared or classified.

---

## 11. Risk register

### Added

| | What | Why it is not fixed here |
|---|---|---|
| **R73** | Twenty-three of thirty-four wire fixtures are classified rather than compared, so a rename in a report, an assistant answer or a notice payload would still pass unnoticed | Each wants a seeded ledger or a provider stub. They are named with reasons rather than left implicit, and the eleven compared are the ones carrying somebody's own records |

### Closed

Nothing was open that this stage closed. The two documentation gaps it
found were fixed in the same stage rather than registered.
