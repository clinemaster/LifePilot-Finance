# Smart Wallet

A document somebody keeps, and the scans that are it. `backend/wallet/` is the
code and `backend/api/documents.py` is the HTTP; this is why they are shaped
that way.

**Built in Phase 2 Stage 2.** What exists: documents, the closed kind list,
files through the two-step ticket, expiry, a per-account quota, and an audit
trail per document. What does not exist yet: **OCR** (Stage 3) and **sharing**
(Stage 4). Neither is stubbed — `ocr_state` sits at `none` because nothing has
been asked to read anything, and there are no share endpoints at all.

---

## Where it lives, and why not in the engine

Decision **D67**. A document *is* a file: it needs storage, it needs OCR, and
`src/lifepilot/` is framework-free by Rule 3 and can do none of that. So the
tables are a Django app, which makes `wallet.Document` and
`wallet.DocumentFile` the fourth and fifth ORM models in a project whose rule
used to be *"two ORM tables, and only two"*. That rule is now stated as a
principle rather than a count (`CLAUDE.md`): the ORM holds identity, custody
and operational state, and **never a financial record**.

What is *not* in the Django app is the rules:

| Module | Imports Django? | Holds |
|---|---|---|
| `wallet/kinds.py` | **No** | The closed kind list, in both languages |
| `wallet/expiry.py` | **No** | Days remaining, the four states, the window clamp |
| `wallet/quota.py` | Only for the two aggregates | What is used, what fits, what the payload says |
| `wallet/models.py` | Yes | The two tables |

The two framework-free modules are the ones whose awkward cases are worth
testing as a table rather than through a view, which is the whole point of
the division — `tests/test_wallet.py` is 67 tests and needs no database for
most of them.

---

## Two tables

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
  page_count, pixel_width, pixel_height          -- filled in Stage 3
  checksum_sha256
  upload_state, ocr_state
  created_at
```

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

## What is deliberately not here

- **OCR.** The column exists and sits at `none`. Confirming an upload does
  **not** start it — asking for it will, in Stage 3, which is how expensive
  work stays under the user's control: an absence rather than a setting.
- **Sharing.** Stage 4. No tokens, no endpoints, no table.
- **A document-level `ocr_state` roll-up.** It would have to invent a rule for
  "two files, one read and one failed". Stage 3 is where that question first
  has an answer worth giving.
- **Page counts and pixel dimensions.** The columns and the limits exist
  (`docs/STORAGE.md`); the measuring needs a PDF and image library, which
  arrives with OCR.
- **Thumbnails.** Phase 4's, and asynchronous.
- **Searching the number.** It is encrypted, and a server that could search it
  would be a server that could read every one of them to answer a query. The
  search reaches the title, the issuing authority and the notes.
