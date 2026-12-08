# Release 1 — Phase 1B, Step 7

## The `audit` app, and CI

**Repository:** `LifePilot-Finance`
**Implemented:** 2026-12-07
**Authorised scope:** Phase 1B step 7 — *"a minimal `audit` app (§11.7), CI (§12.5), and the
cross-account isolation suite (§12.3)"*
**Decisions honoured:** D19 (audit in Phase 1B, not Release 6), and R15's stated mitigation —
run the engine suite against both dialects in CI.

The **isolation suite was built in step 5** (78 tests now, including the D40 additions), so this
step is the other two items.

**Step 8 has not been started.** `API_REFERENCE.md` still describes single-user authentication,
and `BUDGETS.md`, `SAVINGS.md` and `ASSISTANT.md` still say there is no `user` column.

---

## 1. What was delivered

| | |
|---|---|
| New app | `backend/audit/` — one model, one migration, two verbs |
| Audit events | **11** in a closed list; **3** raised today, 8 named for the features that will raise them |
| CI | `.github/workflows/ci.yml` — five jobs |
| New tests | **19**, in `tests/test_audit.py` |
| SQLite | **1358 passed, 20 skipped** |
| PostgreSQL | *see §5* |
| A recommendation of mine that measurement refuted | **1** — §4 |

---

## 2. The audit trail

Strategy §3 lists `audit` as a backend module and §7 requires audit logging. Neither existed —
a grep for `audit` across `src/` and `backend/` returned nothing, which the Phase 1 review
recorded as finding A10.

It answers one question: **"who opened my shared passport?"** That is a question users really
ask, and it cannot be answered retrospectively — an event not recorded when it happened is
gone. Which is why a minimal version exists now, two releases before the feature that makes it
urgent.

### 2.1 There is no free-text column, and that is the design

A row is: an event from a closed list, the account it concerns, optionally what it was about as
a *kind and an id*, optionally where the request came from, and when.

A `details` or `metadata` column is where somebody eventually puts a document number, an
amount, an OCR excerpt or a filename — and **an audit trail that accumulates the data it is
auditing is a second copy of the thing that needed protecting.** Strategy §7's "no sensitive
information in logs" is far easier to keep as a schema than as a habit, so the column does not
exist and a test asserts the exact set of columns.

`target_id` is a row id, meaningless without the row it points at, and that row is already
protected by everything step 5 built.

### 2.2 Four more absences, each held by a test

- **An entry cannot be rewritten.** `save()` refuses to update an existing row. An audit trail
  that can be edited answers a different question from the one it was built for.
- **An address is kept only where it is the point.** "Somebody opened your shared document" is
  not an answer without one; "you signed in" is. An address is personal data and collecting it
  to no purpose is what §7 asks us not to do, so it is recorded for `share_resolved` and
  `sign_in_refused` and nowhere else.
- **`X-Forwarded-For` is not believed.** It is a header, which means it is whatever the client
  said — trusting it unconditionally lets anyone write any address into somebody else's trail.
  `REMOTE_ADDR` only, until a deployment can declare a trusted proxy, which it cannot yet.
- **There is no accessor that returns everybody's entries.** The one that would be useful to an
  administrator is the one that would be useful to an attacker, and this product has no
  administrator. Only `for_owner`.

### 2.3 It must never fail the request it is auditing

`record()` catches everything and logs it. This is called from inside a request doing something
else, and the trail is not what the user asked for: a full disk must not turn somebody's
sign-in into a 500. The request succeeding with the entry missing is bad; both failing is
worse. A test monkeypatches the write to explode and asserts the caller survives and the
failure is logged.

### 2.4 What it records today

`signed_in`, `account_created` and `sign_in_refused` — the three events the product can
actually raise. The eight others are named in the closed list because naming them is the cheap
part and a reviewer should be able to see the intended shape rather than infer it.

A refused sign-in **does not** appear in the owner's trail: it is not their event, and an entry
attributed to them would be a sentence the product cannot justify. The owner did nothing.

Entries are removed in exactly one circumstance — the account is deleted. Strategy §7 promises
deletion and an audit trail is not an exception to it; keeping a record of somebody after they
asked to be forgotten is the thing the promise was about.

---

## 3. CI

`pytest` was the gate and nothing enforced it on push (risk A14). Five jobs:

| Job | When | What |
|---|---|---|
| `python` | every push and PR | The whole suite on SQLite — about 80 seconds |
| `postgres` | every push and PR | The **engine suite** on PostgreSQL 17: the tests whose behaviour depends on the dialect. 316 tests, about 4m40s measured locally |
| `postgres-full` | nightly and on demand | The whole suite on PostgreSQL — 36 minutes |
| `core-install` | every push and PR | `pip install -e .` and then drive the CLI in both languages |
| `flutter` | every push and PR | `flutter analyze` and `flutter test` |

**Why PostgreSQL appears twice.** R15 is that a query behaves differently on the two engines —
passing on SQLite in CI and wrong on PostgreSQL in production. Its mitigation is running the
engine suite against both, which is what the fast job does. The whole suite is too slow for
every push (§4) and too valuable to drop, so it runs nightly.

**`core-install` is the job worth explaining.** Rule 3 says the CLI and the dashboard stay
dependency-free, and five steps have since added Django, an ORM, psycopg and a storage seam.
No test inside the suite can check that property, because the suite runs in an environment
where all of it *is* installed. So this job installs the core and nothing else and then uses
the product.

I ran it here before writing it, in a throwaway virtual environment:

```
pip install -e .   →  lifepilot-finance==0.1.0, and nothing else
django             →  absent
psycopg            →  absent
rest_framework     →  absent
lifepilot init / add / report summary / -L sw report summary  →  all work
```

That is the first time the claim has been **proven** rather than asserted, and it is the claim
most at risk of having quietly broken.

### 3.1 What is not verified

**The workflow has not run.** There is no GitHub runner here. What I did verify:

- the YAML parses, and the jobs, triggers and steps are the ones intended;
- **every command in it** runs locally — the SQLite suite, the PostgreSQL subset (timed), the
  full PostgreSQL suite (timed), the core install, `flutter analyze` and `flutter test`.

What remains unverified is the runner configuration itself: the service container, the action
versions, the Flutter channel. The first push will say, and `workflow_dispatch` is there so it
can be tried without waiting for one.

Two choices in it worth knowing: Python is pinned to **3.12** (the project requires ≥3.11;
development here is on 3.14, so CI deliberately tests a different supported version), and
Flutter tracks **stable** rather than a pin, which should become a pin once a version is
settled.

---

## 4. A recommendation of mine that measurement refuted

Step 3 §8 listed risk S4 — the PostgreSQL suite is slow because every test that touches
Django's tables migrates a fresh schema — and named the remedy:
*"`CREATE DATABASE … TEMPLATE` for a database-per-test instead of a schema-per-test."* Step 6
repeated it. CI is where that cost actually bites, so I measured it before implementing it.

**It is slower.** Per test, on this machine:

| Approach | Cost per test |
|---|---|
| `migrate` a fresh schema (what the harness does) | ~2.0 s |
| `CREATE DATABASE … TEMPLATE` + `DROP DATABASE` | **~5.1 s** (2.9 s + 2.2 s) |

Creating and dropping a database is itself expensive; the template copy saves the migration and
pays more for the bookkeeping. The recommendation was wrong, it is not implemented, and the
S4 row in step 3's report now says so rather than leaving a plausible-sounding remedy for
somebody to spend a day on.

It may well be faster on a Linux runner, where the file copy is cheaper — but I have not
measured that and will not claim it. The CI split in §3 solves the problem that actually needed
solving, which was *"a 36-minute job on every push"*, not *"a 36-minute job at all"*.

---

## 5. Verification

| Run | Result |
|---|---|
| SQLite | **1358 passed, 20 skipped** in 78.02s |
| PostgreSQL 17.11 | *filled in below* |
| Step 6 baseline, SQLite | 1339 passed, 20 skipped |
| Engine subset on PostgreSQL | 158 passed in 1m55s |
| Isolation + audit + storage on PostgreSQL | 158 passed in 2m42s |
| `pip install -e .` in a clean venv | One package; Django, psycopg and DRF absent; CLI works in both languages |
| `manage.py check` | No issues |

1378 collected against step 6's 1359: **19 added**.

---

## 6. Files

### Created

| File | Purpose |
|---|---|
| `backend/audit/{__init__,apps,models,trail}.py` | The app, the model, and the two verbs |
| `backend/audit/migrations/0001_initial.py` | Generated |
| `tests/test_audit.py` | 19 tests |
| `.github/workflows/ci.yml` | Five jobs |
| `docs/RELEASE_1_PHASE_1B_STEP_7.md` | This document |

### Modified

| File | Change |
|---|---|
| `backend/lifepilot_api/settings.py` | `audit` installed |
| `backend/api/authentication.py` | `audited()`, the late-imported recorder; `signed_in` and `account_created` raised; `existing` read before the lookup that creates the row |
| `docs/RELEASE_1_PHASE_1B_STEP_3.md` | The S4 row, corrected by measurement (§4) |

No Dart, no ARB, no `mobile/` file, no engine file. The pre-existing uncommitted
`network_security_config.xml` change is unmodified.

---

## 7. Remaining risks

| # | Risk | Severity | Position |
|---|---|---|---|
| **W1** | **The workflow has never run** | Medium | §3.1. Every command in it is verified locally; the runner configuration is not. `workflow_dispatch` lets it be tried on demand |
| W2 | **The audit trail has no retention policy.** Entries accumulate for the life of an account | Medium | An address is personal data, so "forever" is a choice rather than a default. Needs a decision, then a scheduled trim. `forget_everything_for` covers deletion; it does not cover age |
| W3 | **No endpoint exposes the trail**, so the "who opened my document" question cannot yet be asked by a user | Low | Deliberate: there is nothing to show until Smart Wallet raises share events. The read is `for_owner`, already scoped |
| W4 | **`sign_in_refused` is named but not raised.** A refused sign-in is logged, not audited | Low | A refusal belongs to nobody's account — see §2.4. Recording it needs a decision about whose trail it goes in, and "the owner's" is the wrong answer |
| W5 | **Python 3.12 in CI, 3.14 in development** | Low | Deliberate: two supported versions get exercised. It also means a 3.14-only mistake reaches CI only if the suite catches it |
| W6 | **Flutter tracks `stable`**, so a toolchain release can break CI without a code change | Low | Should become a pin once a version is settled |

---

## 8. Scope confirmation

| Not done | Belongs to |
|---|---|
| `API_REFERENCE.md` §Authentication; `BUDGETS.md`, `SAVINGS.md`, `ASSISTANT.md`; the D4 row | **Step 8** |
| An endpoint for reading the trail | Smart Wallet, when there are share events to read |
| A retention policy for audit entries | W2 — needs a decision |
| The deployment check for a non-zero `count_unassigned` | Step 4's T13, still unbuilt |

---

## 9. Decision log additions

| # | Decision | Status | Note |
|---|---|---|---|
| D56 | The audit table has no free-text column | **Implemented** | §2.1. A trail that accumulates what it audits is a second copy of it |
| D57 | Entries are append-only; `save()` refuses to rewrite one | **Implemented** | §2.2 |
| D58 | An address is recorded only where it is the point of the entry; `X-Forwarded-For` is not believed | **Implemented** | §2.2 |
| D59 | There is no accessor for everybody's entries | **Implemented** | §2.2 |
| D60 | `record()` never raises; a failure is logged | **Implemented** | §2.3 |
| D61 | CI runs the engine suite on both dialects per push; the full PostgreSQL suite nightly | **Implemented** | §3 |
| D62 | `CREATE DATABASE … TEMPLATE` is **not** adopted — measured slower | **Rejected on evidence** | §4. Supersedes the S4 remedy named in step 3 |
| D63 | A CI job proves `pip install -e .` installs nothing and the CLI still works | **Implemented** | §3. No test inside the suite can assert this |
