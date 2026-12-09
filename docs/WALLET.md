# Smart Wallet

A document somebody keeps, and the scans that are it. `backend/wallet/` is the
code and `backend/api/documents.py` is the HTTP; this is why they are shaped
that way.

**Built in Phase 2 Stages 2 to 4.** Documents, the closed kind list, files
through the two-step ticket, expiry, a per-account quota, an audit trail per
document, reading a document's text, and **sharing one with somebody who has
no account**. Module A's backend is complete; its Flutter side is Stage 5.

---

## Where it lives, and why not in the engine

Decision **D67**. A document *is* a file: it needs storage, it needs OCR, and
`src/lifepilot/` is framework-free by Rule 3 and can do none of that. So the
tables are a Django app, which makes `wallet.Document`,
`wallet.DocumentFile` and `wallet.OcrResult` the fourth, fifth and sixth ORM
models in a project whose rule used to be *"two ORM tables, and only two"*. That rule is now stated as a
principle rather than a count (`CLAUDE.md`): the ORM holds identity, custody
and operational state, and **never a financial record**.

What is *not* in the Django app is the rules:

| Module | Imports Django? | Holds |
|---|---|---|
| `wallet/kinds.py` | **No** | The closed kind list, in both languages |
| `wallet/expiry.py` | **No** | Days remaining, the four states, the window clamp |
| `wallet/inspect_file.py` | **No** | How much work a file would be, and the caps |
| `wallet/quota.py` | Only for its two aggregates | What is used, what fits, what the payload says |
| `wallet/ocr.py` | Only for the job and the rows | The reading seam, the handler, the precedence |
| `wallet/shares.py` | **No** | Tokens, the lifetime cap, the four states |
| `wallet/models.py` | Yes | The three tables |

The framework-free modules are the ones whose awkward cases are worth testing
as a table rather than through a view, which is the whole point of the
division — `tests/test_wallet.py` is 67 tests and needs no database for most
of them.

---

## Four tables

```
document
  owner, kind, title
  document_number_cipher / _last4 / _key_id      -- see below
  issuing_authority, issued_on, expires_on
  remind_days_before
  notes
  created_at / updated_at / deleted_at

document_file
  document (no owner of its own)
  storage_key, content_type, byte_size
  page_count, pixel_width, pixel_height          -- filled when it is read
  checksum_sha256
  upload_state, ocr_state
  created_at

ocr_result
  document_file (one to one, no owner of its own)
  text_cipher / text_key_id, character_count
  language, confidence, provider
  created_at

document_share
  document (no owner of its own)
  token_hash                    -- the token itself is never stored
  expires_at                    -- NOT NULL. There is no permanent share
  max_views, view_count, revoked_at
  created_at
```

**One result per file.** A second reading of the same file would be a second
answer to one question, and the job checks for this row rather than trusting
a state — which is what makes re-running it free.

**A file is separate from its document** because a licence has a front and a
back, and a renewed copy beside the old one. Collapsing them would mean a
second row for a second photograph of the same licence, with the expiry date
written twice and two places for it to disagree.

**A file carries no owner.** It reaches one through its document, which is
§7.1's advice: *"child tables reach their owner through their parent, so there
is one place to get it wrong instead of five."* Every file query goes through
a document the caller already owns.

**Bytes are not in the database.** `storage_key` points at whatever
`LIFEPILOT_STORAGE_PROVIDER` keeps — rule 1 of `docs/STORAGE.md`.

---

## The number is the sensitive part

Not the scan: the string on the card. Decision **D76**, from
`RELEASE_1_PHASE_1_REVIEW.md` §11.4.

| Column | Holds | Why |
|---|---|---|
| `document_number_cipher` | The number, encrypted | A database dump, a backup or a stray `SELECT` yields nothing readable |
| `document_number_last4` | Four digits, in the clear | So a list of twenty documents renders `••••7781` **without decrypting anything** |
| `document_number_key_id` | Which key encrypted it | Rotation is a read and a write, not a flag day |

Three rules the API keeps:

- **Masked by default, in every response.** `?reveal=true` on the detail
  endpoint is the only way to the full value.
- **Never in a list payload at all**, not even with `?reveal=true` — *"a
  number that appears in every list payload is a number in every client
  cache."* A test drives the query string against the list to prove it.
- **Every reveal is an audit entry.** Recorded only when a number was
  actually produced: an entry for a reveal that showed nothing would make the
  trail say something that did not happen.

`has_number` travels separately from the mask, so a client can offer the
reveal without parsing bullets, and so a server with no key can say *there is
a number here and this server cannot show it*.

### No key means no number, and the document is not saved

`LIFEPILOT_FIELD_KEYS` unset is a **503** on a create that carries a number,
and the document is not stored at all. The three options were plain text —
the thing encryption is for — a key derived from `SECRET_KEY`, or refusing.
The second is worse than it looks: rotating `SECRET_KEY`, which a deployment
should be able to do, would silently destroy every stored number and nothing
would notice until somebody asked to see one.

Saving the document *without* the number was also considered and rejected: the
client would believe it had stored one, and find out otherwise the day
somebody needs it.

A document with **no** number is unaffected. The wallet works without a key;
it just cannot keep numbers.

---

## Kinds are a closed enum in code

NIDA, NSSF, passport, driving licence, staff ID, academic certificate,
professional certificate, insurance, other. In `wallet/kinds.py`, in both
languages, served by `GET /api/v1/document-kinds/` with the label already in
the reader's language — exactly as `/categories/` serves transaction
categories.

Not a table, for the two reasons §7.3 gives: the set ships with the
application and must be the same on both sides, and **it has to be
localizable**, which a database string is not.

A kind is never removed. A document filed under one would be left pointing at
a label nothing can produce, so `label_for` falls back to the stored id made
readable — a kindness to the reader and not an excuse to delete.

---

## Expiry is computed on the server

Rule 1 generalised: *"a Dart file subtracting two dates to colour an expiry
badge is the same defect as one adding two `*Cents` values."* So
`days_until_expiry` and `expiry_state` come down the wire, and the app picks a
colour for a state it was handed.

| State | When |
|---|---|
| `unknown` | No expiry date. A birth certificate does not expire, and must not sort to the top of a list of things to renew |
| `valid` | Outside its reminder window |
| `expiring_soon` | Inside it, **including today** — a card that expires today is valid today |
| `expired` | The date has passed. `days_until_expiry` goes negative and keeps its sign |

The window is **per document** (`remind_days_before`, default 30, capped at
730), because thirty days is right for a licence and a year is right for a
passport, and the person holding them knows which.

`?expiring_within_days=30` **includes what has already expired**, deliberately:
somebody asking what needs renewing in the next month wants the licence that
expired last week more than the one expiring next month.

`?today=` is accepted everywhere it matters, because a phone in Dar es Salaam
just past midnight is on tomorrow's date relative to UTC.

---

## Files: ticket, PUT, confirm

The flow from `docs/STORAGE.md`, now with a feature behind it:

```
1. POST /documents/{id}/files/            -> a ticket: file id, upload URL, ceiling, expiry
2. PUT  <upload_url>                      -> the bytes, straight to the store, no credential
3. POST /documents/{id}/files/{fid}/confirm/  -> the row becomes real
```

**Confirm measures the file rather than believing the client.** The ticket's
`byte_size` came from the client and the upload endpoint is generic — it knows
a storage key and nothing about this row — so the authoritative size and
checksum are derived from what is actually in the store. That matters because
the quota is charged from it: a client could otherwise declare one megabyte,
upload nine, and be billed for one. It costs one extra read of a file that was
just written; an object store answers the same question from metadata, and the
`s3` provider will.

A client-supplied `checksum_sha256` is compared against the derived one, which
is how it learns its upload arrived whole.

**Confirming twice is not an error** — the ordinary consequence of a retry.
**Confirming before the bytes arrive is a 409**, and the row stays `ticketed`
so the orphan sweep can deal with it.

### Ceilings

| Limit | Value | Enforced |
|---|---|---|
| Per-file size and type | `docs/STORAGE.md` | At ticket time *and* as the bytes land |
| Files per document | 10 | At ticket time |
| Account storage | `LIFEPILOT_STORAGE_QUOTA_BYTES`, 100 MB default | At ticket time, from the declared size |

The quota counts **stored** bytes on documents that are not in the bin. A
ticket is a promise, not a file, and a deleted document stops counting
immediately — otherwise deleting something would fail to free anything, which
is the sort of thing that makes a quota feel arbitrary.

### Deleting a file is hard, deleting a document is soft

A document is soft-deleted (`deleted_at`), because §7.1 asks for one wherever
a user can lose something they may want back: *"someone who deletes their
passport scan by mistake has a worse day than someone who cannot find it."*
`?include_deleted=true` is how a recovery screen finds it, and a deleted
document is still readable by id so that screen can show what it is about to
bring back.

A **file** is removed outright, bytes first. If the store cannot let go of the
bytes — a download still streaming, a filesystem that will not unlink an open
file — the row is marked `orphaned` rather than deleted: it leaves the
document and the quota, and the sweep reconciles the bytes. The two wrong
answers there were a 500, which tells the owner nothing happened, and deleting
the row anyway, which would leave bytes nothing points at.

---

## Every document has its own history

`GET /documents/{id}/activity/`, over `audit.AuditEntry` filtered to this
account **and** this document. Five events are raised as of this stage:
`document_created`, `document_updated`, `document_revealed`,
`document_downloaded`, `document_deleted`. The three share events are named and
still unraised.

A download is its own event rather than being folded into a reveal, because
the number and the image are different things to lose and an owner asking
*"what has been taken out of my wallet"* means both.

There is **no free-text column** to leak — `audit/models.py` explains why that
absence is the design — so a history carries an event, a time, and sometimes
an address. Never a title, and never a number. A test asserts exactly that.

---

## What a client must not do

- **Compute an expiry badge.** `expiry_state` is given.
- **Sum `byte_size` against a quota.** The `storage` block on `GET /account/`
  is computed and authoritative, because *"a client that decides locally
  whether a feature is paid for is a client that can be edited."*
- **Parse the mask.** `has_number` is the flag; `••••7781` is for showing.
- **Send a `user_id`.** The account comes from the credential. Another
  account's document is a **404**, never a 403.

---

## Reading a document

`POST /documents/{id}/files/{file_id}/ocr/` and nothing else ever starts a
reading. **Confirming an upload does not**, and that absence is the whole of
how expensive work stays under the owner's control — a trigger that has to be
pulled rather than a setting that can be forgotten. A test exists purely to
say so, and will fail the day somebody makes confirm queue a job.

The work happens in the `jobs` queue, so the request answers **202** with a
job rather than holding the connection open for however long reading takes.
Asking twice is one reading: the idempotency key is derived from the work, so
a second request submits the job that already exists rather than reading the
same file twice.

### The engine, and what it needs

`LIFEPILOT_OCR_PROVIDER`, default `local`, and `local` does two different
things:

| Input | How | Needs |
|---|---|---|
| A PDF with an embedded text layer | `pypdf`, in-process | Nothing beyond `[api]` |
| A photograph | Tesseract via `pytesseract` | **A system package** — `apt install tesseract-ocr` — plus the `[ocr]` extra |

The first path is why the default needs no provisioning at all, and a great
many official documents are text-native PDFs. The second reads a photo of a
NIDA card, and when the binary is missing it says `wallet.ocr.unavailable`
rather than pretending: a pip extra cannot install a system binary, and a
provider that claimed it could would be a provider that failed on somebody's
first scan.

A PDF that is only scans is **not** attempted: rasterising every page needs
Poppler as well as Tesseract, a second system package for a case this stage
does not promise. It reports `unsupported`, which is honest.

### The five states, and which of them is worth acting on

| `ocr_state` | Means | Retrying? |
|---|---|---|
| `none` | Nobody has asked | — |
| `queued` / `running` | In the queue, or being read | Wait. `GET` answers **409** with `Retry-After` |
| `done` | There is text. `GET` returns it | — |
| `unsupported` | It was opened and holds nothing readable | **No.** Asking again will not change it |
| `failed` | Something went wrong, or this server cannot read that kind | **Yes**, and `POST` again does it |

The difference between the last two is the one worth getting right.
`unsupported` is a property of the file; `failed` is the server's problem, and
installing the missing piece and asking again works. A job that finds nothing
readable **succeeds** — it did the work, and the answer is "no text".

**A refused or failed reading never loses the file.** It is somebody's
document; not being able to read it is not a reason to lose it.

### A document's state, when its files disagree

Stage 2 declined to answer *"two files, one read and one failed"* and said
Stage 3 would. The answer is an order (`wallet/ocr.py`, `PRECEDENCE`):

    running → queued → done → failed → unsupported → none

Anything in flight wins, so a client can show a spinner. Then **`done` above
`failed`**, which is the load-bearing part: if one file was read, there *is*
text, and a document reporting "could not read" while holding text would be
wrong in the direction that matters.

### A hostile file is refused before anything opens it

A decompression bomb is a small file that is expensive to *open*: a few
hundred kilobytes of PNG can declare 50,000 × 50,000 pixels. A render bomb is
the same trick with pages.

So `wallet/inspect_file.py` runs **first**, reads a header, and refuses past
the caps in `docs/STORAGE.md` before anything decodes a pixel or renders a
page. `Image.open` is lazy and `pypdf` reads the page tree without rendering,
which is what makes asking cheap and asking *first* possible. If this ran
after OCR the cost would already have been paid, which is what a bomb is for.

It also fills `page_count`, `pixel_width` and `pixel_height`, which have
existed and been null since Stage 2.

### The text is encrypted, like the number

Decision **D112**, taken 2026-12-09 in answer to risk R34 from the Stage 3
report. `document_number` was encrypted because the string on the card
identifies a person — and the OCR text of that same card contains that same
string, so storing one carefully and the other in the clear made the careful
one decoration.

Same key machinery (`LIFEPILOT_FIELD_KEYS`), same key id per row so a
rotation is a read and a write. Three consequences, each accepted:

- **A field key is now required for OCR**, not only for document numbers. A
  server without one cannot keep a reading, and the job fails with
  `wallet.ocr.unstorable` rather than keeping plaintext.
- **The text cannot be searched by the database.** Nothing searched it before,
  and a server that could search it would be a server that could read every
  one of them to answer a query.
- **`character_count` stays in the clear**, for the reason
  `document_number_last4` does: asking *is there text, and how much* should
  not need a key, and a length identifies nobody.

A reading whose key is gone is a **503**, not a 404 — a reader told "there is
no text" would stop asking, while one told the server cannot read it knows
somebody can fix that.

### What the text is, and is not

It is what was read, truncated at 200,000 characters, and **nothing is parsed
out of it**. *"OCR and information extraction"* is two
features: this one produces the text, and reading a document *number* out of
it is a later, separate thing — one that must never write to a document on
its own, for the same reason voice extraction only ever suggests.

`language` is what the text was read **as**, which is not the interface
language: a Kiswahili speaker may photograph an English certificate, and §10
is explicit that the UI must not assume the two agree.

**Nothing logs the text.** A log line carries a provider, a duration and a
character count. A test asserts that reading a document whose text contains a
number leaves neither the number nor the name anywhere in the log.

### The allowance

`LIFEPILOT_OCR_DAILY_LIMIT`, 50 by default, counted from the job table rather
than a column somebody has to keep — the same shape as the assistant's daily
limit. A cost ceiling, not a product tier. Nothing is spent without a tap, so
it bounds a loop in a client rather than a person.

---

## Sharing one document with somebody who has no account

The one feature in this product that **deliberately gives access away**, and
`RELEASE_1_PHASE_1_REVIEW.md` §11.5 calls it *"the security-bearing part of
Smart Wallet"* for that reason. `GET /api/v1/shares/{token}/` takes no
credential, because the person opening it is a landlord or a clerk.

Seven constraints make that defensible, and each has a test:

| Constraint | How |
|---|---|
| The token is stored **hashed** and shown **once** | `POST` returns it; nothing afterwards can produce it, and a listing never carries it |
| Expiry is **mandatory and capped** | An hour to a week. There is no permanent share, and a lifetime outside the range is **refused rather than clamped** |
| Every dead link is dead **the same way** | Expired, revoked, exhausted, belonging to a deleted document, and never-existed are **one 404 with one sentence** |
| Metadata and a **short-lived link**, never the bytes | The file URL expires in minutes, which is shorter than the share |
| **Never `document_number`** | The payload has no such field to forget — not the value, and not the mask |
| Its own **aggressive throttle** | `LIFEPILOT_SHARE_RATE`, 20/min, keyed by address |
| Every resolution **recorded with its address** | *"Somebody opened your shared document"* is not an answer without one |

### Two more exclusions §11.5 could not have listed

- **The OCR text.** It did not exist when that section was written. The text
  of a NIDA card contains the number the payload deliberately omits, so
  including it would hand over by the back door exactly what the front door
  refuses.
- **The owner's notes.** `notes` is where somebody writes "renew before the
  trip" — for themselves, not for the person they are showing a licence to.

### Why a plain SHA-256 and not a password hash

A share token is not a password. `secrets.token_urlsafe(32)` is 256 bits of
randomness, so the attacker's problem is the key space and not the hash's
speed. bcrypt and Argon2 exist to make *low-entropy* secrets expensive to
try; one here would buy nothing and make every resolution slower.

### The view cap is counted atomically

A conditional `UPDATE`, the same shape as `jobs.queue.claim`: two people
opening a one-view link at the same moment produce one success and one 404.
Checking and then incrementing is the version that works until exactly that
happens.

### The owner sees more than the stranger, on purpose

The owner's listing names the state — `active`, `expired`, `revoked`,
`exhausted` — because they are entitled to know which of their links is
which. The stranger's resolution collapses all four, because *"different
responses let someone enumerate which tokens were once real"*.

### A deployment requirement this code cannot enforce

**This endpoint's URL contains the secret**, which is unlike every other URL
in the service. Django's own request logger would have written every refused
token into the log, and `ShareResolve._gone` stops it — but a **reverse
proxy's access log records every path, including the ones that succeed**.

A deployment must therefore keep `/api/v1/shares/` out of its access log, or
log it without the path. Nothing in this repository can do that for you, and
a log of share links is a set of working share links until they expire.

---

## What is deliberately not here
- **Reading a document *number* out of OCR text.** The text is produced and
  left alone. Parsing it into fields is a separate feature, and it must never
  write to a document on its own.
- **A PDF of scans.** Needs Poppler as well as Tesseract. Reported
  `unsupported` rather than attempted badly.
- **Thumbnails.** Phase 4's, and asynchronous.
- **Searching the number, or the OCR text.** The number is encrypted, and a
  server that could search it would be a server that could read every one of
  them to answer a query. The text is not indexed yet either; the search
  reaches the title, the issuing authority and the notes.
