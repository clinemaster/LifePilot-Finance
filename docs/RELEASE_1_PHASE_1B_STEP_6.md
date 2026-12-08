# Release 1 — Phase 1B, Step 6

## The storage seam, with its local provider

**Repository:** `LifePilot-Finance`
**Implemented:** 2026-12-07
**Authorised scope:** Phase 1B step 6 only — *"the storage seam with its local provider — no
uploads yet, just the seam"* (`RELEASE_1_PHASE_1_REVIEW.md` §14, step 6)
**Decisions honoured:** D16 (the seam and its three rules), D18 (the two-step upload ticket),
D14 / Rule 3 as amended (byte custody lives in `backend/`, never in the engine).

**Steps 7 and 8 have not been started.** No `audit` app, no CI, no documentation sweep of
`API_REFERENCE.md`. **No HTTP endpoint was added** — that is the "no uploads yet" half of the
brief, and §3 says what arrives with Smart Wallet instead.

---

## 1. What was delivered

| | |
|---|---|
| New module | `backend/lifepilot_api/storage.py` (~420 lines) |
| Providers | `local`, complete and credential-free. `s3` **absent rather than stubbed** |
| Refusal codes | **9**, in both languages |
| New tests | **61**, in `tests/test_storage.py` |
| HTTP endpoints added | **0** — the seam only |
| SQLite | **1339 passed, 20 skipped** |
| PostgreSQL | *see §6* |
| Security holes found in my own work | **1**, by my own test — §4 |

---

## 2. Where it lives, and why not in `api/`

`backend/lifepilot_api/storage.py`, beside `database.py`.

The two seams it is modelled on — `api.extraction` and `api.assistant` — live in the `api` app,
and copying that would have been the obvious move. It is wrong here: `api` is the **finance**
app, and `wallet` and `notes` are its siblings in the layout
(`RELEASE_1_PHASE_1_REVIEW.md` §5.1). A service all three import does not belong inside one of
them, or Smart Wallet ends up importing the finance app to store a scan.

`lifepilot_api` is the project package and already holds shared infrastructure of exactly this
kind. One consequence worth recording: the dead-refusal-code test scanned only
`src/lifepilot` and `backend/api`, so the nine new codes read **only** from the project package
registered as orphans. The test now scans `backend/lifepilot_api` too — a widening, not a
weakening: a code read from real code is not dead, and before this the test could not see a
whole package.

---

## 3. What "just the seam" means

Built and tested:

- the Protocol, the `PROVIDERS` map, and a `provider()` factory that **fails loudly** on a name
  it does not know;
- `LocalFileStorage`: ticket, put, open, url, delete, exists, and
  `forget_everything_for(owner)`;
- key generation and the two ownership checks;
- the type allow-list, the size ceilings, and content sniffing;
- signing and verification of fetch and upload links.

**Deliberately absent:**

- **Any URL route.** The view that serves a signed link and the view that receives an upload
  arrive with Smart Wallet (Release 1, Phase 4). This module issues and verifies the tokens
  they will use, which is the part that has to be right before anything is built on it.
- **`s3`.** It is not in `PROVIDERS` at all. A name the server accepted and then failed on
  would break somebody's upload halfway; an unknown name fails on the first call instead. It is
  blocked on **Q4** — hosting and region — which has a data-protection half as well as a
  latency one (review §11.9).
- **Encryption at rest, malware scanning, thumbnails, OCR.** `docs/STORAGE.md` says which of
  these are deployment properties, which are later phases, and which are out of scope entirely
  rather than merely unbuilt.

---

## 4. A security hole my own test caught

The containment check was wrong, and the test that found it is worth stating because the bug is
easy to write and invisible to review.

Keys are `"{owner}/{random}"` and generated here, so `../` cannot be smuggled through a client
string. But a key also arrives from a database row, and a row can be wrong — so
`LocalFileStorage._path` checks the resolved path as well. My first version checked that the
path resolved **inside the storage root**.

That is not enough:

```
key = "4/../9/secret"
```

It starts with `4/`, so the owner-prefix check passes. It resolves to `<root>/9/secret`, which
*is* inside the root — so the check admits it, and account 4 reads a file belonging to account
9. A root-level containment check is exactly the shape that looks correct and is not.

The directory a key may resolve into is **the one named by the owner it claims**. Both checks
now live in `_path`, which is the only place a key becomes a path, and the hostile-key test is
parametrised over seven shapes including that one.

Two smaller corrections from the same review pass:

- I had claimed a fetch URL does not contain the key. It does — Django's signer signs a value,
  it does not hide one. The claim was wrong, not the design: **the key is not the secret**, the
  signature over it is. The docstring and the test now assert forgery and expiry instead of
  secrecy, which are the properties that actually hold.
- A test meant to prove the engine imports nothing about storage was grepping for the *word*
  `storage`, which `db.py` uses about itself ("storage layer"). It now matches imports.

---

## 5. The properties the 61 tests hold

Grouped as the module is, because the grouping is the argument:

**A caller cannot name a file** (9 tests). Keys are generated; two hundred are distinct; the
sentinel owner cannot have one; seven hostile key shapes are refused before touching the
filesystem, and a traversal attempt leaves an existing outside file untouched.

**A key says whose it is** (4). Another account's key is refused on read, write, delete and
URL; a malformed key and somebody else's key give the **same** refusal, because two different
ones would be an oracle — one of them would mean *"that is a real file, just not yours"*.

**What may be stored** (10). The four allowed types round-trip; five others are refused; a PDF
may be larger than a photograph; a file over the ceiling is refused *with the limit in the
sentence*; a stream that is longer than the ticket claimed is stopped as the bytes land, with
nothing left behind.

**The declared type is a claim, not evidence** (8). The bytes are sniffed; a zip renamed to
`.jpg` is refused; a real PNG declared as JPEG is refused; `ftyp` alone is not accepted as HEIC
because it is any ISO-BMFF file including video containers.

**A failed transfer leaves nothing** (2). Uploads are written to a `.part` name and moved into
place only when whole — including when the stream itself raises mid-transfer.

**Links** (5). Round-trip; tampering refused; expiry refused *distinctly* from tampering,
because one means "open it again" and the other means "this did not come from us"; a token
signed elsewhere in the project cannot be replayed here, because the signer is salted.

**Tickets** (4), **reading, deleting and forgetting** (4), **and the layering** (2) — including
one asserting `src/lifepilot/` imports nothing from storage, Django or a client library, which
is Rule 3 and the thing that keeps `pip install -e .` dependency-free.

---

## 6. Verification

| Run | Result |
|---|---|
| SQLite | **1339 passed, 20 skipped** in 132.65s |
| PostgreSQL 17.11 | *filled in below* |
| Step 5a baseline, SQLite | 1278 passed, 20 skipped |
| `manage.py check` | No issues |
| `data/files/` is git-ignored | Confirmed with `git check-ignore` on a real file |

1359 collected against step 5a's 1298: **61 added**.

**The storage seam touches no database.** It uses the filesystem and Django's signer, so the
PostgreSQL run proves nothing about it that the SQLite run does not — what the PostgreSQL run
is for here is confirming that nothing else regressed.

---

## 7. Files

### Created

| File | Purpose |
|---|---|
| `backend/lifepilot_api/storage.py` | The seam and the local provider |
| `tests/test_storage.py` | 61 tests |
| `docs/STORAGE.md` | How it works and how to configure it |
| `docs/RELEASE_1_PHASE_1B_STEP_6.md` | This document |

### Modified

| File | Change |
|---|---|
| `src/lifepilot/refusals.py` | 9 `storage.*` codes, English and Kiswahili |
| `backend/lifepilot_api/settings.py` | `LIFEPILOT_STORAGE_PROVIDER`, `LIFEPILOT_STORAGE_ROOT` |
| `.gitignore` | `data/files/` — a whole directory rather than a list of extensions, because a format nobody anticipated is still somebody's document |
| `docs/BACKEND_SETUP.md` | Two rows in the environment table |
| `tests/test_api_refusals.py` | The dead-code scan reaches `backend/lifepilot_api` (§2) |

No Dart, no ARB, no `mobile/` file. No engine file other than `refusals.py`, which holds words
rather than behaviour. The pre-existing uncommitted `network_security_config.xml` change is
unmodified.

---

## 8. Remaining risks

| # | Risk | Severity | Position |
|---|---|---|---|
| **V1** | **No `s3` provider**, so nothing can be stored durably in a deployment | **High for Phase 4**, none now | Blocked on Q4. The Protocol fixes the contract, so writing it is a self-contained job once the region is chosen |
| V2 | **Encryption at rest is unimplemented.** `local` relies on the filesystem | Medium at launch | A bucket property for `s3`; a launch requirement in review §11.4 |
| V3 | **Orphaned objects** when a client abandons between the PUT and the confirm | Low–Medium | By design (D18); needs `upload_state` and a sweep, both Phase 4 |
| V4 | **Sniffing reads only the first bytes.** A valid JPEG header on a file whose later content is hostile passes | Low | Correct for what this layer promises — it is not a virus scanner, and `docs/STORAGE.md` says so rather than implying otherwise. Page-count and pixel-dimension caps, which bound decompression bombs, are Phase 4's |
| V5 | **No per-account quota.** The ceilings are per file | Medium for Phase 4 | Strategy §5 makes quota a paid-plan boundary; it needs the `document` table to count against |
| V6 | `local` cannot survive the machine, and nothing stops a deployment using it | Medium | Documented in `STORAGE.md`; a startup warning when `local` is configured with `DEBUG` off would be cheap and is not built |

---

## 9. Scope confirmation

| Not done | Belongs to |
|---|---|
| Any upload or download endpoint | Release 1, Phase 4 (Smart Wallet) |
| The `s3` provider | Blocked on Q4 |
| `document` / `document_file` tables, OCR, thumbnails, quotas | Phase 2 onward |
| `audit`, CI, the isolation suite in CI | Step 7 |
| `API_REFERENCE.md` §Authentication; `BUDGETS.md`, `SAVINGS.md`, `ASSISTANT.md`; the D4 row | Step 8 |

Nothing in the Flutter app knows storage exists, and nothing should until there is an endpoint
to call.

---

## 10. Decision log additions

| # | Decision | Status | Note |
|---|---|---|---|
| D51 | The storage seam lives in `lifepilot_api`, not in the `api` app | **Implemented** | §2. `wallet` and `notes` must not import the finance app to store a file |
| D52 | Keys are generated by the seam and carry their owner; containment is checked against the **owner's** directory | **Implemented** | §4. A root-level check hands one account another's file |
| D53 | A fetch link is a signed capability, not a secret envelope | **Implemented** | §4. Forgery and expiry are the properties; the key is not secret |
| D54 | Four content types, sniffed on arrival; declared type never trusted | **Implemented** | §5 |
| D55 | `s3` is absent from `PROVIDERS` until it exists | **Implemented** | §3. A stub would fail on somebody's upload instead of at configuration |
