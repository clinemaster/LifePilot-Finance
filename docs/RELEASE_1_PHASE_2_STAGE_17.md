# Release 1, Phase 2 — Stage 17: the copy of everything stops being readable

**Status: complete.** The one object in this product that undid the
product's own encryption.

> Every transcript `fieldcrypt` protects in its column, and the full text
> of every scan, written into **one readable JSON file** and left in the
> store for up to a day.

That is risk **R62**, opened by Stage 13 — which built the export — and
accepted there with a reason:

> *"Encrypting it would make it unreadable to the person it is for. The
> mitigations are the short window, the private store and the signed
> link; the residual risk is real and named."*

The reason was sound and its premise was not. "Unreadable to the person it
is for" is only true while the bytes a person receives are **the bytes the
store holds** — which was so, because the link went to the store. This
service has been able to hand over bytes itself since Stage 2, in
`api/files.py`, for every scan in the wallet.

---

## 1. The shape of the fix

| | Before | After |
|---|---|---|
| In the store | readable JSON | `LPSEAL1\n` + one `fieldcrypt` envelope |
| The key | — | `AccountExport.key_id`, beside the storage key |
| The link | the store's own signed URL | `GET /account/export/{token}/`, same signature, same five minutes |
| Opened | never — it was never closed | for one request, for the owner, by this service |
| No field keys | a readable copy | **no copy**, and a code that says why |

Plaintext now exists **in flight and nowhere else**.

---

## 2. Two rules, one of them structural

### There is no artefact content type that means plaintext

`storage.ARTEFACT_BYTES` is the only list this service may write to the
store through. It held `application/json` for four stages, and that is
precisely how the risk came to exist — so the entry is **gone**, replaced
by `application/vnd.lifepilot.sealed`, and `check_contents` refuses
anything on that list not starting with the magic number.

The plaintext path is not merely unused. It is unavailable: the store
refuses it, so no caller can choose it, including a future one who has not
read this document.

### A server that cannot protect it does not keep it

Stage 15's rule, applied to the file that holds every transcript at once.
No keys configured means `JobFailed("account.export.unprotected")` and
nothing written — not a readable copy, and not a half-written one.

---

## 3. The acceptance gate

| Gate | Where it is held |
|---|---|
| **The document is not in the object** | `tests/test_export_privacy.py` plants a sentence in a note, asserts it is **not** in the stored bytes — and then asserts it **is** in the same bytes once opened. Without the second half, every assertion would also pass on an empty file |
| **No artefact type is readable** (gate) | reads `ARTEFACT_BYTES` and fails if anything but the sealed type appears |
| **A keyless server writes nothing** (gate) | the code *and* an empty storage directory |
| **The new power is fenced** (gate) | a real scan, uploaded the ordinary way, with a real valid signature → **404**, not a decryption |
| **What the row promised is what arrived** | the served bytes match `byte_size` and `checksum_sha256` exactly |
| **A dead key is a refusal** | 409 `account.export.unreadable`, not a 500 and not the envelope |
| **Yesterday's unsealed artefact still opens** | the fallback, with the plaintext put back where the object was |

Both structural gates were **verified by reverting the fix**: putting
`application/json` back on the list, and dropping the storage-key filter
from the download, each fails exactly one test and nothing else.

---

## 4. Files

| File | What |
|---|---|
| `backend/lifepilot_api/sealed.py` | **new**, 136 lines — `seal`, `opened`, `is_sealed`, and why there is no fallback on the way in |
| `backend/lifepilot_api/storage.py` | `SEALED_MAGIC`; the artefact type is sealed and 96 MB; `check_contents` checks the envelope |
| `backend/lifepilot_api/export_job.py` | seals before writing, refuses by code, records the plaintext's figures |
| `backend/accounts/models.py` | `key_id`, and what `byte_size`/`checksum_sha256` describe |
| `backend/accounts/migrations/0004_export_key_id.py` | **new**, additive |
| `backend/api/account.py` | `AccountExportDownload`; the link points here; the audit event moved |
| `backend/api/urls.py` | the route, declared after the bare path |
| `src/lifepilot/refusals.py` | `account.export.unprotected`, `account.export.unreadable`, both languages |
| `tests/test_export_privacy.py` | **new**, 13 tests |
| `tests/test_isolation.py`, `tests/test_data_rights.py` | the new URL classified; the artefact read through `opened` |
| `mobile/.../mock_account_repository.dart` + its test | the URL shape the server now issues |
| `CLAUDE.md`, `docs/{API_REFERENCE,STORAGE,RETENTION}.md`, `export.py` | the contract, the file format, and what the artefact actually holds |

---

## 5. Architectural decisions

### D222 — The artefact is sealed, and no artefact type means plaintext

Sealing the export alone would have been a fix for today. Removing the
readable type is a fix for the next artefact somebody adds, and the
difference costs one line.

A sealed object also **announces itself**: a magic number means *is this
file encrypted?* is answerable from the bytes, by a reader with no row and
no key. Every other type this store validates is recognised that way
(`SIGNATURES`), and the alternative — recognising a Fernet token by its
base64 — would have put crypto internals in the storage layer.

### D223 — A sealed artefact cannot be delivered by the store

This is the decision that makes the rest possible, and it reverses a
sentence from Stage 2: *fetching is a signed expiring URL rather than a
view streaming through a WSGI worker*. That rule exists for **media** —
scans, audio, the things that are large and numerous — and the export is
one JSON document, once a day, for one person.

So the link goes to this service. The capability is unchanged:
`storage.sign_key` over the same key, honoured for the same five minutes,
openable in a browser, which is the only way anybody gets the file today
(**R56**).

### D224 — The endpoint that decrypts may open only an export

A new power arrived here: an endpoint with no credential that decrypts.
It is defensible only with a fence, and the fence is that the owner comes
from **inside** the signed key and the row is then looked up by that owner
and that key together.

`FileDownload` was deliberately not taught to do this. One
unauthenticated view that opens envelopes for any key it is handed a
signature for is a different thing entirely from one that opens an
account's own copy of its own data.

### D225 — The row describes the plaintext, not the object

`byte_size` and `checksum_sha256` are what the owner receives, so that a
person can check the file they saved. The object in the store is about a
third larger — base64 — and nobody will ever see it.

### D226 — The audit event moved to where the bytes leave

`EXPORT_DOWNLOADED` was recorded when the link was handed out, because
that was the last moment this service was involved. Now the file passes
through, so the event means what it is called: asking where the copy is
leaves no row, and fetching it does.

A deliberate change to existing behaviour, recorded here rather than
quietly made, and the test says why in its own docstring.

### D227 — No backfill command, for the first time

Stage 15 needed `encrypt_meeting_text` because a transcript written before
it is kept for ever. An export **lives a day**, so the oldest unsealed
artefact any install can have will be gone a day after deploying this.
`sealed.opened` returns bytes carrying no magic number unchanged, and that
fallback is the whole migration.

---

## 6. Findings

### The risk entry was wrong about what leaked, and I wrote it

R62 said the artefact held *"document numbers that are encrypted in the
database"*. It does not: `export.build` calls `document_payload` **without
`reveal`**, so a number arrives masked to its last four. What is readable
in the file is every transcript segment, every set of minutes, every note
body, and — through `ocr_payload` — the **full text of every scan**.

Which makes the risk substantively right by a different route, because the
text of a NIDA card *is* the number on it. That is exactly D112's argument
for encrypting the OCR column, and it means the leak was real while the
sentence describing it was not.

Found by a test asserting on the bytes.
`test_the_object_in_the_store_is_not_readable` was first written to grep
for the number — and the number is not in the plaintext either, which the
*other* test proved when it asserted the served document contains it and
failed. So the assertion would have passed on an unsealed file, happily,
for the wrong reason. **An assertion that cannot fail is how a wrong
sentence survives four stages**, which is why the test now greps for a
note body and asserts the opposite on the opened bytes.

### A risk accepted with a reason needs re-reading when the reason changes

R62's acceptance rested on *the link goes to the store*. That was a fact
about the delivery mechanism, not about encryption, and the mechanism had
an alternative sitting in `api/files.py` for fifteen stages.

Worth generalising, because this is the second stage in a row where the
work was already described in the codebase and nobody had re-read the
condition attached to it: Stage 16's duration said *"the day a provider
reports one"*, and this one said *"it would be unreadable to the person it
is for"*. **The register's own reasons are the list of things to check
again.**

### Four gates caught the work, as designed

- `test_api_reference.py` — the new endpoint was not in the contract.
- `test_isolation.py::test_every_endpoint_is_classified` — the new URL was
  not classified as scoped or not.
- two `test_isolation.py` export tests and `test_data_rights.py` — read the
  artefact as JSON, which is the sealing working.
- `mobile/test/settings/data_rights_test.dart` — asserted on the old URL
  prefix, so the mock and the server could not drift apart silently.

That last one is the mock-fidelity rule earning its keep in the direction
it was written for: the server's URL shape changed, and the app's stand-in
could not keep the old one quietly.

---

## 7. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2599 passed, 22 skipped** — green after four failures on the way, every one a gate |
| `flutter analyze` | **0 issues** |
| `flutter test` (account + data rights) | **24 passed** |
| `makemigrations --check` | clean |
| Migrations | one, additive, `blank=True` with a default |
| Both languages | two new codes, worded in both, neither a copy of the other |
| Gates verified by reverting | two, each failing exactly one test |

---

## 8. Outstanding

- **The file is plaintext once it is downloaded**, which is the point of
  an export and is what the document's own bilingual header warns about.
  Nothing here changes that, and nothing should.
- **The link is still a capability.** Anybody holding it within five
  minutes can fetch the copy, exactly as before this stage. What changed
  is what sits at rest at the other end of it.
- **R56 is still open** — the app shows the link as selectable text and
  cannot save a file itself.
- **The export still masks the document number** it promises (**R68**).
- **A job that failed with attempts remaining reads as *pending*** to the
  client, and on the `inline` runner nothing will retry it (**R69**). Not
  specific to the export; the same is true of OCR on a server with no
  Tesseract.

---

## 9. Decision log additions

D222 — the artefact is sealed, and no artefact type means plaintext.
D223 — a sealed artefact cannot be delivered by the store's own link.
D224 — the endpoint that decrypts may open only an export.
D225 — the row describes the plaintext, not the object.
D226 — the audit event moved to where the bytes leave.
D227 — no backfill command: the artefact lives a day, and the fallback is
the migration.

---

## 10. Risk register

### Closed

**R62** — the export artefact is sealed at rest, the only thing that can
open it is a request this service serves for the owner, and a server that
cannot seal it writes nothing at all.

### Added

| | What | Why it is not fixed here |
|---|---|---|
| **R68** | The export's header promises *"your document numbers"* and the document field is masked to its last four; the full value is in the file only by way of a scan's OCR text. A portability gap, not a leak | One argument to `document_payload` — and it changes **what somebody's copy of their own data contains**, which is a product decision rather than a defect to patch. Sealing removes the reason it was ever withheld, so the answer is probably *reveal it*; it should be answered deliberately |
| **R69** | A job that fails with attempts remaining goes back to `queued`, so `GET /account/export/` reports *still being prepared* while carrying a failure code — and on the `inline` runner nothing ever retries it | The queue's generic policy, shared by every kind, and changing it is a change to OCR, transcription and minutes as well. Out of this stage's scope deliberately: a retry policy that distinguishes *permanent* from *transient* failures is its own piece of work |
