# Release 1 — Phase 2, Stage 4

## Sharing: the one feature that gives access away

**Repository:** `LifePilot-Finance`
**Implemented:** 2026-12-09
**Authorised scope:** Stage 4 of `RELEASE_1_PHASE_2_INSPECTION.md` §9 — *"tokens hashed and shown
once, mandatory capped expiry, view cap, revoke, the unauthenticated resolve endpoint and its
throttle, document activity"* — plus **R34**, answered by instruction: *"encrypt the text too"*
**Approved:** D67–D78, 2026-12-09; *"encrypt the text too, then proceed with Stage 4"*, 2026-12-09

Module A's backend is complete with this stage. Its Flutter side is Stage 5.

---

## 1. R34, answered first

The Stage 3 report put a question rather than a line in a risk table: `document_number` was
encrypted because the string on a card identifies a person, and `ocr_result.text` — the whole
card as words, containing that same string — was not. The careful column and the careless one
held the same data, which made the careful one decoration.

**Option 1 was chosen: encrypt the text too** (decision **D112**). Same key machinery, same key
id per row, so a rotation stays a read and a write. Three consequences, each accepted
deliberately:

- **`LIFEPILOT_FIELD_KEYS` is now required for OCR**, not only for document numbers. A server
  without one cannot keep a reading: the job fails with `wallet.ocr.unstorable` and the scan is
  left untouched. The alternative was keeping plaintext, which is the thing the decision
  removes.
- **The text cannot be searched by the database.** Nothing searched it before, and a server that
  could search it would be a server that could read every one of them to answer a query.
- **`character_count` stays in the clear**, for the reason `document_number_last4` does: asking
  *is there text, and how much* should not need a key, and a length identifies nobody.

A reading whose key is gone is a **503**, not a 404 — a reader told "there is no text" would stop
asking, while one told the server cannot read it knows somebody can fix that.

### The migration drops a column, and argues for it

`wallet/0003_encrypt_ocr_text.py` removes `text` rather than leaving it empty, and says why in
its own docstring. Rule 4 is additive-only and stands unchanged for the engine's tables; here
two things make the drop the *better* choice:

1. **Nothing is deployed.** The table was created in Stage 2 and written in Stage 3, and Q4 is
   still unanswered, so no database anywhere holds a row of it but a developer's.
2. **Keeping it would keep plaintext.** A column left behind "for safety" would still hold the
   exact text this change exists to protect, in every database that had ever read a document.
   Additive discipline protects somebody's data; here it would preserve a copy of what we are
   protecting it from.

The migration also deletes existing readings and returns their files to `none`, because a row
whose `text` is gone has no ciphertext to migrate *from* — and left alone it would report
`ocr_state = done` with nothing behind it, which is a lie the API would pass on. Asking again is
one tap, and the second answer is encrypted.

---

## 2. Sharing

Seven constraints from `RELEASE_1_PHASE_1_REVIEW.md` §11.5, each implemented rather than
intended, and each with a test:

| Constraint | How |
|---|---|
| Token stored **hashed**, shown **once** | `POST` returns it; nothing afterwards can produce it, and a listing never carries it |
| Expiry **mandatory and server-capped** | An hour to a week. There is no permanent share |
| Identical 404 for every dead link | One function, `_gone`, so there is one answer |
| Metadata and a **short-lived link**, never bytes | The file URL expires in minutes — shorter than the share |
| **Never `document_number`** | The payload has no such field to forget |
| Its own **aggressive throttle** | `LIFEPILOT_SHARE_RATE`, 20/min, keyed by address |
| Every resolution recorded **with its address** | `audit.trail` already treats this event as address-worthy |

### Two exclusions §11.5 could not have listed

- **The OCR text.** It did not exist when that section was written. The text of a NIDA card
  contains the number the payload deliberately omits, so including it would hand over by the
  back door exactly what the front door refuses. A test reads the text as the owner, proving it
  is there, and then asserts it is absent from the share.
- **The owner's notes.** `notes` is where somebody writes "renew before the trip" — an
  annotation to themselves, not for the person they are showing a licence to.

### Four decisions worth the words

**A lifetime outside the cap is refused, not clamped.** A share's lifetime is a decision
somebody is making about another person's access to their identity document. Quietly giving them
a week when they asked for a year answers a question they did not ask.

**A plain SHA-256, not a password hash.** A share token is not a password:
`secrets.token_urlsafe(32)` is 256 bits of randomness, so the attacker's problem is the key
space, not the hash's speed. bcrypt and Argon2 exist to make *low-entropy* secrets expensive to
try, and one here would buy nothing while making every resolution slower.

**The view cap is counted with a conditional `UPDATE`** — the same shape as
`jobs.queue.claim`. Two people opening a one-view link at the same moment produce one success
and one 404. Checking and then incrementing is the version that works until exactly that
happens, and a test drives both calls against one row with no read in between.

**Revoking twice is a 204.** The link is dead either way, and a 409 would make a client that
lost a response afraid to retry the one operation it should never hesitate over.

### The owner sees more than the stranger, on purpose

The owner's listing names the state — `active`, `expired`, `revoked`, `exhausted` — because they
are entitled to know which of their links is which. The stranger's resolution collapses all
four, because *"different responses let someone enumerate which tokens were once real"*. A test
drives all four dead cases and asserts one status **and one sentence** across them.

---

## 3. What the work turned up

### 3.1 Django was logging every share token

The sharpest finding in this stage, and it came from a test that asserted the token stayed out
of the log.

The module's own log line was already clean — *"A share link did not resolve"*, no token. But
**Django's `django.request` logger writes `Not Found: <path>` at WARNING for any 4xx**, and this
endpoint's path *contains the secret*. So every refused share token was being written to the
server log: a log of attempted share tokens, which is a log of share tokens, which is the thing
hashing them in the database was for.

`ShareResolve._gone` now sets `_has_been_logged` — Django's own flag for *this response has been
accounted for* — so the path never reaches the log.

**And the part code cannot fix:** a reverse proxy's access log records every path, including the
ones that **succeed**. That is an operational requirement, now stated in `docs/WALLET.md` and in
the contract: keep `/api/v1/shares/` out of the access log, or log it without the path. A log of
share links is a set of working share links until they expire.

This is the sharper version of R29 from Stage 1, which worried about signed *file* URLs in logs.
Those expire in five minutes; a share link lasts up to a week.

### 3.2 The isolation harness, for the third stage running

Three new routes, unclassified, caught on the first run. Classifying them forced the tests the
classification claims exist — including the one that matters most here: **Amina creates a link,
and Juma must not be able to revoke it by naming its id under a document he owns.** A lookup
filtered only on the share id would have let him kill somebody else's share.

### 3.3 A deleted document takes its links with it

Not a bug found, but a property that had to be chosen: the resolve query joins through a
document filtered on `deleted_at`, so soft-deleting a document kills every link to it
immediately. The alternative — a share that outlives the deletion — would make a soft delete a
soft delete of *the owner's view only*, which is not what somebody means when they delete a
passport scan.

---

## 4. Verification

| Suite | Stage 3 | Stage 4 | Change |
|---|---|---|---|
| `pytest -q` | 1663 passed, 22 skipped | **1735 passed, 22 skipped** | **+72** |
| `flutter analyze` | No issues found | **No issues found** | — |
| `flutter test --exclude-tags golden` | 1495 passed | **1495 passed** | — (no Dart changed) |

**3,230 tests, all green.** Routes **47 → 50**; refusal codes **154 → 158**.

### The 72 new tests

| File | Tests | What they hold |
|---|---|---|
| `tests/test_api_shares.py` | 38 | The token shown once and stored nowhere; expiry refused rather than clamped, in both languages; what a stranger sees and the five things they never see; **all four dead cases answering identically**; the view cap and the race on it; the owner's four states; revoking twice; create/resolve/revoke all recorded, with an address on the resolve and none on the owner's own actions; the throttle being stricter than the floor |
| `tests/test_wallet.py` | +27 | Tokens long, random and not what is stored; the lifetime table including every refusal; the nine-case state table with **revoked before expired**; views-left never negative |
| `tests/test_api_ocr.py` | +5 | The ciphertext holding no readable text; `character_count` readable without a key; no key meaning nothing is kept; a key rotated away as a 503 rather than a 404; the text surviving a rotation |
| `tests/test_isolation.py` | +2 | Shares neither listed, made nor revoked across accounts; the share-id cross-join |

### Security check

This is the stage where that check matters most, so it is itemised:

- **Can a stranger reach the number?** No, in any form — the value, the mask and the OCR text
  are all absent from the payload, each with its own test.
- **Can a stranger learn anything about the account?** No email, no id, nothing about its other
  documents; a test asserts the owner's address does not appear anywhere in the response.
- **Can a dead token be told from a never-existent one?** No — one status and one sentence
  across four cases.
- **Can the view cap be exceeded?** No; the increment is a conditional `UPDATE` and a test
  drives the race.
- **Can one account touch another's shares?** No; 404 on all three owner endpoints and on the
  cross-join.
- **Does a token reach a log?** Not from this application any more (§3.1). From a proxy, yes —
  stated as a deployment requirement.
- **Is the resolve endpoint rate-limited?** Yes, by address, at the strictest rate in the
  service, and a test asserts it is stricter than the floor.
- **Does revoking actually work?** Immediately, and a test resolves the link afterwards.

---

## 5. What was deliberately not done

| Not done | Why |
|---|---|
| **A QR code** | The payload gives a `path`; rendering it is the app's, in Stage 5. A server generating a PNG of a URL is a server rendering images for no reason |
| **A share of several documents at once** | A link is to one document. The feature people ask for is "show this landlord my licence", and a bundle makes every question about scope harder for no clear gain |
| **A share with a password** | Two secrets where one will do, and the second would be the weak one — a human-chosen word in front of a 256-bit token |
| **Notifying the owner when a link is opened** | The event is recorded and visible in the activity trail. A push notification needs the cross-module work in Stage 8, and that is where it belongs |
| **An expiry sweep for dead shares** | The index exists; the sweep is Stage 8 with the others. A dead row costs nothing and already resolves to a 404 |
| **Share analytics beyond `view_count`** | Who opened it, from where, and when is already in the audit trail, which is the right place for it and not a second table |

---

## 6. Outstanding, and what needs you

| # | Item | Needed from |
|---|---|---|
| — | **Keep `/api/v1/shares/` out of the access log.** The one requirement in this stage that code cannot enforce (§3.1) | Whoever deploys this |
| **Q4** | Production hosting and storage region. Still open, and now holding a schema that stores identity documents **and** shares them | A decision |
| **R10** | A written Tanzanian data-protection assessment — sharper again now that a third party can be given access | Before this ships |
| **R5** | The unit-cost model | Before Stage 9 |
| **R13** | Meeting-recording consent | Before Stage 9 |
| — | The Tesseract path still has never been executed (Stage 3 §6) | A judgement about CI |
| — | The goldens are still unchecked by anything automated | Before Stage 5 |

### Risks

| # | Risk | State |
|---|---|---|
| **R36** | *(new)* **A share link in a proxy access log is a working share link** until it expires — up to a week. The application no longer logs one; a proxy will unless configured not to. Mitigated by documentation and by short lifetimes; genuinely closed only by a deployment that does it | **Open, and operational** |
| **R37** | *(new)* A share hands over a **signed file URL**, which is itself a capability for five minutes and is not revoked when the share is. Somebody who opened a link legitimately and kept the URL has five more minutes after revocation. Accepted: the alternative is per-share signing keys, which is real complexity for five minutes of exposure | Accepted |
| **R34** | OCR text stored unencrypted | **Closed** by §1 (D112) |
| **R30** | A lost field key makes stored numbers unreadable | **Wider now**: it makes stored *text* unreadable too. `unreadable_with_current_keys` still exists for a rotation sweep that does not |
| **R10** | Data-protection non-compliance | **Sharper.** The product can now give a third party access to an identity document |

---

## 7. Files

### Added

| File | Lines |
|---|---|
| `backend/wallet/shares.py` | 176 — framework-free: tokens, the cap, the four states |
| `backend/api/shares.py` | 392 — four endpoints, one of them unauthenticated |
| `backend/wallet/migrations/0003_encrypt_ocr_text.py` | The R34 migration, with its argument |
| `backend/wallet/migrations/0004_document_share.py` | — |
| `tests/test_api_shares.py` | 38 tests |
| `docs/RELEASE_1_PHASE_2_STAGE_4.md` | This report |

### Modified

| File | Change |
|---|---|
| `backend/wallet/models.py` | `OcrResult` encrypted; `DocumentShare` |
| `backend/wallet/ocr.py` | Encrypts before storing; `text_of` decrypts |
| `backend/api/documents.py` | Decrypts a reading; a missing key is a 503 |
| `backend/api/urls.py` | Three routes |
| `backend/lifepilot_api/settings.py` | `LIFEPILOT_SHARE_RATE` and the `shares` scope |
| `src/lifepilot/refusals.py` | Four codes, both languages |
| `tests/test_wallet.py`, `tests/test_api_ocr.py`, `tests/test_isolation.py` | 34 tests |
| `.github/workflows/ci.yml` | `test_api_shares` on the PostgreSQL job |
| `CLAUDE.md`, `docs/WALLET.md`, `docs/API_REFERENCE.md`, `docs/BACKEND_SETUP.md` | Sharing, and the encryption of the text |
| `docs/RELEASE_1_PHASE_2_STAGE_3.md` | A dated note closing R34 |

No change to the engine's schema and none to the finance tables.

---

## 8. Decision log additions

| # | Decision | Status | Note |
|---|---|---|---|
| D112 | The OCR text is encrypted with the same machinery as a document number; `character_count` stays in the clear | **Implemented** | §1. Closes R34. Makes a field key required for OCR |
| D113 | The migration that did it **drops** the plaintext column rather than leaving it | **Implemented** | §1. Argued in the migration's own docstring; not a precedent for the finance tables |
| D114 | A share token is `secrets.token_urlsafe(32)`, stored as a plain SHA-256, returned once | **Implemented** | §2 |
| D115 | Expiry is mandatory, capped at a week, and a value outside the range is refused rather than clamped | **Implemented** | §2 |
| D116 | Every dead link — expired, revoked, exhausted, deleted document, never-existed — is one 404 with one sentence | **Implemented** | §2 |
| D117 | The share payload excludes the number in every form, the OCR text, the owner's notes and everything about the account | **Implemented** | §2 |
| D118 | A view is counted with a conditional `UPDATE`, so the cap holds under a race | **Implemented** | §2 |
| D119 | Revoking twice is a 204 | **Implemented** | §2 |
| D120 | Soft-deleting a document kills every link to it immediately | **Implemented** | §3.3 |
| D121 | The resolve endpoint's 404 is kept out of Django's request log; the proxy's access log is a deployment requirement | **Implemented** (half) | §3.1. Creates R36 |

**Stage 4 is complete.** Every endpoint 404s across accounts, every dead link answers
identically, no payload carries a document number or its text, and both languages are complete
and test-enforced.

**Module A's backend is finished.** Stage 5 — the Flutter side: capture, an upload queue that
survives backgrounding, the document list and detail, expiry badges, the reveal, the share
sheet, and goldens for the states that are hard to reach — starts on your instruction. It is the
first stage in this phase that writes Dart, and the first that will show any of this to a
person.
