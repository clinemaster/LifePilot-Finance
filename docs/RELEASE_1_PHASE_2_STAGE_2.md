# Release 1 — Phase 2, Stage 2

## Module A, the backend: documents, their scans, and the number on the card

**Repository:** `LifePilot-Finance`
**Implemented:** 2026-12-09
**Authorised scope:** Stage 2 of `RELEASE_1_PHASE_2_INSPECTION.md` §9 — *"`wallet` app,
migrations, CRUD, kinds, files, expiry derived values, quota, audit events, refusal codes in
both languages"*
**Approved:** D67–D78, 2026-12-09; *"proceed with Stage 2"*, 2026-12-09

The first feature in this project that is not about money. Everything before it either computed
a figure from a ledger or built the floor this stands on; this stage stores somebody's identity
documents.

### On the two gates I raised twice before starting

Q4 (hosting and storage region) and R10 (the written Tanzanian data-protection assessment) were
flagged as blocking **before this stage ships**, twice, and were not answered before the
instruction to proceed. Taking the instruction as the decision it is, the work was done — and
the distinction is worth keeping precise rather than treating the gates as closed:

- **Nothing is deployed.** `local` is still the only storage provider; `s3` is still absent from
  the map. No identity document has been stored anywhere but a test's temporary directory.
- **The schema is region-independent.** Q4 decides *where* bytes live and under whose
  jurisdiction, not what columns a document has. Nothing here would be shaped differently by
  either answer.
- **Both gates still stand on shipping**, and §6 keeps them there.

---

## 1. What was delivered

| # | Item | State |
|---|---|---|
| 1 | The `wallet` app: `Document`, `DocumentFile`, migration | **Done.** 790 lines in `backend/wallet/` |
| 2 | The closed kind list, in both languages, served localized | **Done.** `wallet/kinds.py` |
| 3 | Expiry: days remaining, four states, per-document window | **Done.** `wallet/expiry.py`, framework-free |
| 4 | A per-account storage quota, computed and authoritative | **Done.** `wallet/quota.py` |
| 5 | Document number encrypted at rest, masked, revealed with an audit entry | **Done.** `lifepilot_api/fieldcrypt.py` (D76) |
| 6 | Files through the two-step ticket, confirmed against the store | **Done.** `api/documents.py` |
| 7 | Five audit events raised | **Done.** `audit.Event` + a migration |
| 8 | Twelve refusal codes, both languages | **Done.** 137 → **149** |
| 9 | `storage` on `GET /account/`, as Stage 1 promised | **Done.** Additive |
| 10 | The isolation suite extended to every new endpoint | **Done.** +10 tests |
| — | OCR, sharing, page/pixel measuring, `ocr_state` roll-up | **Deferred with reasons — §5** |

Routes: **38 → 46**. Tests: **1,494 → 1,627**.

---

## 2. The work

### 2.1 Where the rules live, and where they do not

Decision D67 said byte custody goes in a Django app and the *rules* go in framework-free modules
beside it. That division is real here rather than aspirational:

| Module | Lines | Imports Django? |
|---|---|---|
| `wallet/kinds.py` | 129 | **No** |
| `wallet/expiry.py` | 152 | **No** |
| `wallet/quota.py` | 172 | Only its two aggregates |
| `wallet/models.py` | 248 | Yes — it is the tables |

The payoff is in the test file: of `tests/test_wallet.py`'s 67 tests, the expiry and kind ones
are tables of cases needing no database, which is how the awkward parts got written down
properly. A document that expires **today is valid today** — that is what an expiry date means
on a card — and a document with **no** expiry date is `unknown` rather than expired, so it does
not sort to the top of a list of things to renew. Both are one line in a parametrised table and
both would have been easy to get wrong inside a view.

### 2.2 The number on the card

The sensitive part of a wallet is not the scan, it is the string identifying a person.
`lifepilot_api/fieldcrypt.py` holds it:

- **Encrypted** with Fernet, key chosen from `LIFEPILOT_FIELD_KEYS`, **newest first**.
- **`last4` stored in the clear**, so a list of twenty documents renders `••••7781` without
  twenty decryptions — and without the full number sitting in the server's memory twenty times
  for a screen that does not show it.
- **A `key_id` on every row**, which is what makes rotation a read and a write rather than a flag
  day. `unreadable_with_current_keys` is how a sweep finds the rows that still need
  re-encrypting before an old key is dropped.

Three API rules, each with a test:

1. Masked in **every** response by default.
2. Never in a list payload **at all** — a test puts `?reveal=true` on the *list* endpoint to
   prove it is ignored there, because one query string is all it would take to undo the rule.
3. Every reveal is an audit entry, written **only when a number was actually produced**: an entry
   for a reveal that showed nothing would make the trail say something that did not happen.

**No key means no number, and the document is not saved.** The three options were plain text —
the thing encryption is for — a key derived from `SECRET_KEY`, or refusing. The second is worse
than it looks: rotating `SECRET_KEY` is something a deployment should be able to do, and it
would silently destroy every stored number with nothing noticing until somebody asked to see
one. Saving the document *without* its number was also rejected: the client would believe it had
stored one and find out otherwise the day it mattered. A document with no number is unaffected —
the wallet works without a key, it simply cannot keep numbers.

### 2.3 Files, and what confirm is for

The ticket flow from `docs/STORAGE.md`, now with a feature behind it: ticket, PUT straight to the
store with no credential, confirm.

**Confirm measures the file rather than believing the ticket.** The declared `byte_size` came
from the client and the upload endpoint is generic — it knows a storage key and nothing about
this row — so the authoritative size and checksum are derived from what is actually in the
store. That matters because the quota is charged from it: a client could otherwise declare one
megabyte, upload nine, and be billed for one. It costs one extra read of a file that was just
written; an object store answers the same question from metadata, and `s3` will.

A client-supplied checksum is compared against the derived one, which is how it learns its upload
arrived whole. Confirming twice is a 200, not an error — the ordinary consequence of a retry.
Confirming before the bytes arrive is a 409 and leaves the row `ticketed` for the sweep.

### 2.4 What the server computes, and the client therefore cannot get wrong

`days_until_expiry`, `expiry_state`, `kind_label`, `file_count`, `byte_size`, and the whole
`storage` block. Rule 1 generalised, and the reminder window is **per document** — thirty days is
right for a licence and a year for a passport, and the person holding them knows which.

`?expiring_within_days=` **includes what has already expired**, deliberately: somebody asking what
needs renewing this month wants the licence that expired last week more than the one expiring
next month. A filter that hid it would answer a narrower question than the one asked.

`storage` is the arrival Stage 1 promised when it left the field out rather than answering zero.
The test that asserted its **absence** has been replaced by one asserting its shape — the same
property from the other side, so the addition was a decision somebody made rather than a drift.

---

## 3. Three things the work turned up

### 3.1 A file delete could 500, and leave the row behind

Found by a test on Windows and worth keeping everywhere. `FileResponse` holds a file open until
the response has been streamed; a filesystem that will not unlink an open file then makes
`store.delete()` raise `PermissionError`, which is not a `StorageRefused` and so escaped as a
**500** — telling the owner nothing happened while leaving a row they believe is gone.

The fix is not to delete the row anyway: that would leave bytes nothing points at, which is
storage they are charged for and cannot see — the exact thing the method's own docstring says to
avoid. So an unexpected failure now marks the row `orphaned`: it leaves the document, it stops
counting against the quota, and the orphan sweep reconciles the bytes. Orphans are also excluded
from the file list, which they should always have been — a row whose bytes are gone is not a file
the owner has.

On Linux this particular trigger does not fire (unlink succeeds while a handle is open), which is
exactly why it is the sort of thing a single-platform test run never finds.

### 3.2 Eight endpoints, unclassified, caught by Stage 1's own harness

The URL-table test added in Stage 1 failed on the first run of this stage with eight new paths
and no classification — which is precisely what it was built to do. Classifying them forced the
question it exists to force: `/documents/` belongs in the **mechanical sweep** (so
`both_have_records` now creates a document for each of two accounts), the six detail paths belong
in the per-record 404 bucket, and `document-kinds/` holds nobody's records.

Putting them in the 404 bucket then obliged me to write the tests the bucket claims exist — a
classification nothing checks is worse than no classification. Ten isolation tests, including the
one worth naming: **a file id from one account, against a document owned by the caller, must be a
404.** A lookup that filtered only on the file id would have served a signed URL for somebody
else's scan under a document the caller legitimately owns.

### 3.3 `cryptography` was present but not declared

The library was already installed transitively, so everything worked and nothing said why. An
install that resolved dependencies differently would have broken the wallet with an `ImportError`
from a module nobody suspected. Declared now in `[api]` and `[dev]` — and deliberately **not** in
core, because the CLI and the dashboard encrypt nothing and `pip install -e .` still installs
nothing, which the CI job proves.

---

## 4. Verification

| Suite | Stage 1 | Stage 2 | Change |
|---|---|---|---|
| `pytest -q` | 1494 passed, 22 skipped | **1627 passed, 22 skipped** | **+133** |
| `flutter analyze` | No issues found | **No issues found** | — |
| `flutter test --exclude-tags golden` | 1495 passed | **1495 passed** | — (no Dart changed) |

**3,122 tests, all green.** Every pre-existing test still passes; one Stage 1 test was replaced
by its mirror image (§2.4) and said so in its own docstring.

### The 133 new tests

| File | Tests | What they hold |
|---|---|---|
| `tests/test_wallet.py` | 67 | Both languages for every kind, with no copies; the expiry table including today, the boundary and the clamp; the quota arithmetic; the whole of field encryption — round trip, rotation, a dropped key, an unreadable row, and what `last4` keeps in the clear |
| `tests/test_api_documents.py` | 55 | Create and refuse; the number masked, listed, revealed and cleared; the derived figures; every filter and ordering; soft delete and recovery; the file flow end to end through the **real** upload endpoint; the ceilings; the per-document history |
| `tests/test_isolation.py` | +10 | Every new endpoint as two accounts, the cross-join on file ids, and that a search or an expiry filter cannot reach across accounts |
| `tests/test_api_account.py` | +1 | `storage` arrived, and `entitlements` still has not |

### Security check

No scanner is configured; what was done is a read of this stage's own surface.

- **Can a number leak through a list?** No. Masked always, and `?reveal=true` on the list is
  ignored — tested directly.
- **Can one account reach another's document, file, history or signed URL?** No; all 404, held by
  ten isolation tests including the file-id cross-join.
- **Does the audit trail accumulate what it audits?** No. There is no free-text column, and a
  test asserts a history containing a revealed number carries neither the number nor the title.
- **Is the quota gameable by lying about a size?** No — confirm measures the stored bytes (§2.3).
- **Can a client write a storage key?** No. Keys are generated server-side; the client never
  sends one, and the ticket is the only way a row gets one.
- **Does anything new log content?** No. The file views log refusal codes without keys; nothing
  logs a title, a number, or OCR text (there is none yet).

---

## 5. What was deliberately not done

| Not done | Why, and when |
|---|---|
| **OCR** | Stage 3. `ocr_state` exists and sits at `none`, and **confirming an upload does not start it** — asking will. That absence is how expensive work stays under the user's control, and it is a thing to keep absent rather than a feature to add |
| **Sharing** | Stage 4. No table, no tokens, no endpoints. The three share audit events stay named and unraised |
| **A document-level `ocr_state`** | It would have to invent a rule for "two files, one read and one failed". Stage 3 is where that question first has an answer worth giving; until then `ocr_state` is on the file, where it is true |
| **Measuring page counts and pixel dimensions** | The columns and the limits exist (Stage 1); the measuring needs Pillow and pypdf, which arrive with OCR — the first stage where anything can violate them |
| **`entitlements` on the account** | Nothing bills and no plan exists, so `{"ocr": false}` would be false because the feature is unbuilt rather than unpaid-for — a distinction a client cannot see and would cache |
| **An orphan sweep** | The states and the index exist and the delete path now feeds it. The scheduled job belongs with the other sweeps in Stage 8, and until then an orphan costs a little disk and is invisible to its owner |
| **Searching the number** | It is encrypted, and a server that could search it would be a server that could read every one of them to answer a query. Search reaches the title, the authority and the notes |

---

## 6. Outstanding, and what needs you

| # | Item | Needed from |
|---|---|---|
| **Q4** | **Production hosting and storage region.** Still open, and now it is holding real schema: this stage can store an identity document and only `local` can hold it. No `s3` provider without an answer | A decision |
| **R10** | **A written Tanzanian data-protection assessment**, including cross-border transfer | Before this ships |
| **R5** | The unit-cost model behind TZS 5,000–10,000/month | Before Stage 9 |
| **R13** | Meeting-recording consent | Before Stage 9 |
| **R7** | Whether offline access to documents is in Release 1 scope | Stage 5 |
| — | **Key management for `LIFEPILOT_FIELD_KEYS`.** The rotation *mechanism* is built and tested; where the key actually lives in a deployment, and who can read it, is a hosting decision tangled with Q4 | With Q4 |
| — | **The goldens are still unchecked by anything automated.** Noted in Stage 1; Stage 5 adds wallet screens whose review depends on them | Before Stage 5 |

### Risks this stage opened or changed

| # | Risk | State |
|---|---|---|
| **R30** | *(new)* A lost or rotated-away field key makes stored numbers unreadable **for good**. The scans are unaffected, and `has_number` still reports honestly, but the number is gone. `unreadable_with_current_keys` exists so a sweep can find rows before a key is dropped — there is no sweep yet, so for now the discipline is "do not drop a key" | Accepted, and the reason key management is listed above |
| **R31** | *(new)* `document_number_last4` is **in the clear by design**. Four digits of an identity number is not an identifier on its own, and the alternative is decrypting twenty rows to draw a list. Stated so it is a decision rather than an oversight | Accepted |
| **R32** | *(new)* Confirm re-reads the stored file to measure it. On `local` that is a disk read of something just written; on a slow network store it would be a second transfer. `s3` must answer from object metadata instead | Accepted for `local`; a requirement on the `s3` provider |
| **R9** | Storage abuse and runaway cost | **Mitigated.** Per-file ceilings, ten files per document, an account quota checked at ticket time, and bytes counted as they land |
| **R10** | Data-protection non-compliance | **Sharper now.** A schema that holds identity documents exists |

---

## 7. Files

### Added

| File | Lines |
|---|---|
| `backend/wallet/` — `models`, `kinds`, `expiry`, `quota`, `apps`, the migration | 790 |
| `backend/api/documents.py` | 893 |
| `backend/lifepilot_api/fieldcrypt.py` | 234 |
| `tests/test_wallet.py` · `tests/test_api_documents.py` | 122 tests |
| `docs/WALLET.md` | The feature's own record, per the repo's convention |
| `docs/RELEASE_1_PHASE_2_STAGE_2.md` | This report |

### Modified

| File | Change |
|---|---|
| `pyproject.toml` | `cryptography` in `[api]` and `[dev]`, never in core |
| `backend/lifepilot_api/settings.py` | `wallet` installed; `LIFEPILOT_FIELD_KEYS`; `LIFEPILOT_STORAGE_QUOTA_BYTES` |
| `backend/api/urls.py` | Eight routes |
| `backend/api/account.py` | The `storage` block |
| `backend/audit/models.py`, `backend/audit/trail.py` | Two new events; `for_target` |
| `src/lifepilot/refusals.py` | Twelve codes, both languages |
| `tests/test_isolation.py` | The wallet classified and driven as two accounts |
| `tests/test_api_account.py` | The absence test becomes a presence test |
| `.github/workflows/ci.yml` | The wallet tests on the PostgreSQL job — its list orders by a **nullable** date, and `NULL` sorts differently on the two engines |
| `CLAUDE.md`, `docs/API_REFERENCE.md`, `docs/BACKEND_SETUP.md` | The wallet, the contract, the two settings |

No change to the engine's schema and no change to the finance tables.

---

## 8. Decision log additions

| # | Decision | Status | Note |
|---|---|---|---|
| D94 | A document number is Fernet-encrypted with a key id per row; `last4` is kept in the clear | **Implemented** | §2.2. Creates R30 and R31 |
| D95 | No field key means a document carrying a number is **not saved**, with a 503 naming the problem | **Implemented** | §2.2 |
| D96 | Confirm measures the stored file; the ticket's figures are never trusted for the quota | **Implemented** | §2.3. Creates R32 |
| D97 | Kinds are a closed enum in code with both languages, served localized | **Implemented** | §2.1 |
| D98 | The reminder window is per document, clamped to 730 days | **Implemented** | §2.1 |
| D99 | `?expiring_within_days=` includes what has already expired | **Implemented** | §2.4 |
| D100 | A document is soft-deleted and readable by id afterwards; a file is removed outright, bytes first | **Implemented** | §2.3 |
| D101 | A file whose bytes the store will not release becomes `orphaned`, never a 500 and never a deleted row | **Implemented** | §3.1 |
| D102 | `ocr_state` lives on the file, not the document, until a roll-up rule is worth having | **Implemented** | §5 |

**Stage 2 is complete and its acceptance gate is met**: every endpoint 404s for a second account,
`days_until_expiry` and `expiry_state` come from the server, and both languages are complete and
test-enforced.

Stage 3 — the OCR seam, the job, `ocr_state` transitions, retry, and the explicit user trigger —
starts on your instruction. **Q4 and R10 are now holding a schema that can store an identity
document**, which is the situation they were logged to prevent arriving unanswered.
