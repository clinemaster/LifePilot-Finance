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
| `lifepilot_api/quota.py` | Only for its two aggregates | What is used, what fits, what the payload says |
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

### And a notice says so, since Stage 8

A date on a row that nobody is told about is a filing cabinet, not a
reminder. `backend/lifepilot_api/sweeps.py` reads this table — bounded by
`MAX_REMIND_DAYS` and then asking `expiry.state_of` **per row**, because
the window is per document and a query comparing everything against one
date would be a second copy of this rule — and writes a
`document_expiry` notice through the existing pipeline (decision D68).

Two notices per document at most, and deliberately: the key carries the
state, so *expiring* and *expired* are different things to say and a
licence inside its window for a month is one notice rather than thirty.
The channel defaults **on**, because somebody who filed a document with
an expiry date and a reminder window has already asked.

This is also the first notice in the product that is worth saying
*before* being asked, which is why `manage.py sweep_reminders` exists:
the person whose passport quietly runs out is exactly the person who has
not opened the app in three weeks. It stays optional — the app's own
sync does the same work — and `docs/NOTIFICATIONS.md` §11 is the whole
account.

The quiet wording drops the title. *"Amina's passport expires
tomorrow"* on a lock screen names a person and a document they carry.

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
| Account storage | `LIFEPILOT_STORAGE_QUOTA_BYTES`, 500 MB default | At ticket time, from the declared size |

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
`document_downloaded` (the label reads *Scan link issued*: the entry marks the moment the signed link was handed out, which is the only moment an object store lets this server see), `document_deleted`. The three share events are named and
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

## The app half

Stage 5. Everything above is the server; this is what a person touches.
`mobile/lib/features/wallet/` follows the house layout — `domain/` (pure
Dart), `data/`, `presentation/{providers,screens,widgets}` — and has the two
repositories every feature here has.

### Four screens and three sheets

| Where | What it is for |
|---|---|
| **The list** (`/documents`) | Soonest to expire first, search, kind chips, a *needs renewing* chip, the space meter last |
| **The detail screen** (`/documents/:id`) | The kind, the expiry badge, the masked number with its reveal, the dates, the scans, the links, the history |
| **The form** (`/documents/new`, `/:id/edit`) | Filing and correcting. One screen for both |
| **One scan** (`/:id/files/:fileId`) | The file, and whatever was read out of it |
| *Capture sheet* | Camera, gallery, file — three sources because they are three permissions |
| *Share sheet* | How long, how many views, and the link shown once |
| *Queue sheet* | What is still going up, and what went wrong with what did not |

The way in is **one button in the dashboard header**, until the Organize tab
arrives with Stage 12 (D69). One button rather than a fourth quick action:
the directive asks for dashboards that are not crowded, and a tile per
module is how that promise gets broken.

### Nothing on a screen is computed

`days_until_expiry`, `expiry_state`, the mask, `file_count`, `byte_size`,
`portion_used`, `remaining_bytes` and the rolled-up `ocr_state` all arrive
finished. `test/wallet/architecture_test.dart` fails the build if a Dart
file above the repository subtracts two dates, compares a day count against
a threshold, or divides a byte count — *a Dart file subtracting two dates to
colour an expiry badge is the same defect as one adding two `*Cents`
values*. The exemptions are four, and each names why.

The one thing Dart does work out is a **phrase**: `readableBytes` turns
`3565158` into "3.4 MB", which is a format rather than a derivation, in the
same way `Money` formats an amount.

### The mock plays this server, and is held to it

`MockWalletRepository` reproduces `expiry.py`, `quota.py`,
`fieldcrypt.masked` and `ocr.state_of_document`, so that a build with no
backend has something true to show. That is a second copy of four rules, and
a second copy is a liability unless something keeps it equal — so
`tests/test_api_documents.py::TestTheAppAgreesWithTheServer` reads the Dart
and both ARB files and fails on any drift.

It found three drifts the hour it was written: the mock had a 500 MB quota
against the server's 100 MB, a flat 10 MB per-file ceiling where the server
allows a PDF 25 MB, and it accepted `image/webp`, which the store does not
take at all.

It also refuses the way the server refuses, as `ApiRejected` — the same
exception an API build raises, so a screen has one failure surface rather
than two. Those sentences are English only: the server words refusals in
both languages, this path has no server, and that is the trade the voice and
assistant mocks already make.

### The camera is a seam

`DocumentPicker` is an interface with `DeviceDocumentPicker` (image_picker
for the camera and the gallery, file_picker for a PDF) and
`FakeDocumentPicker` — the same shape `SpeechService` has for the
microphone, and for the same reason: every behaviour worth testing lives in
what the app does with what it was handed. A permission refused, a pick
cancelled, bytes that cannot be read and a phone with no camera are all
reachable from a widget test because of it.

Two details worth knowing:

- **A photograph is downscaled on the way in** — 2,400px on the long edge at
  JPEG 85, which is roughly 200dpi across a card: what Tesseract wants, and
  usually under a megabyte instead of five.
- **The type comes from the bytes**, by the same header-first sniff
  `inspect_file.measure` uses, never from the file name. Its promise is that
  whatever it can name is a type the store accepts — which is why it
  deliberately does not recognise a webp.

### The upload queue, and what it keeps

Capture hands bytes to a queue that sends them one at a time, retries twice
(two seconds, then six) and then waits for a person. A refusal is never
retried — the server judged the file, not the connection — and that
distinction is the whole reason `UploadState` has both `failed` and
`refused`.

**The image is never written down.** The queue persists the *record* of a
scan to `KeyValueStore` and holds the bytes in memory only, so:

- backgrounding and navigation do not touch an upload in flight, which is
  the common case and the one worth engineering for;
- a killed process loses the bytes and comes back with the item marked
  `interrupted`, which says take it again.

The alternative — writing an unencrypted copy of somebody's identity
document into app storage, so that a failed upload could be retried without
taking the photograph again — would put a NIDA card outside the one place in
this product that is designed to hold one. Decision **D123**.

For the same reason the mock wallet wrote nothing down at all until
Release 2 Phase R, when that was **narrowed rather than kept**: it now keeps
its records so a demo document survives the app closing, and still never
writes the **number** or the OCR **text** — a reviewer who types their real
number into a demo build does not find it in `shared_preferences`
afterwards, which was always the point. `wallet_store.dart` carries the
reasoning and D126 is the decision it amends.

### The reveal is an event on this side too

The detail screen shows `••••3456` and says, *before* the button is pressed,
that showing the number is recorded. It asks only when somebody asks, never
on build; it holds the revealed document in widget state and drops it when
the screen goes; and it invalidates the activity trail afterwards, so the
entry the server has just written is visible without reopening anything.

There is no `revealAll`, and the list shows no number at all — not even a
mask. A list of cards showing the last four digits of nine identity
documents is a screenshot worth stealing.

### Reading is a button, and the screen follows the job along

OCR is the expensive operation the directive says must stay explicit, so
nothing starts one on its own. While a reading is queued or running, the
scan screen asks again every three seconds and stops as soon as it is
neither: the server runs the job when it gets to it and has no way to tell a
phone that it has finished, and without that poll a queued reading would sit
on screen until somebody left and came back.

`failed` offers another go. `unsupported` does not, because asking again
would be refused in the same words.

### Layout is checked rather than photographed

`test/wallet/layout_test.dart` sweeps every wallet screen across three phone
sizes and three text scales — 1.0, 1.3 and 2.0, which is what Android's
font-size setting actually offers — and fails on the layout exception. It
does portably the job a screenshot would have done: a PNG rendered on one
machine and compared on another fails over font hinting, which is why the
goldens are tagged `golden` and excluded from CI.

It earned its place immediately, finding four overflows: the share row, the
space meter, the reading note and the preview placeholder.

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
- **Rendering a PDF.** Narrowed from *drawing the scan*, which stopped
  being true in Release 2 Phase R: a photograph now opens **inside** the app
  (§18 below), and a PDF is the one case left where the old sentence holds —
  there is no renderer here, so the viewer shows what it is and offers the
  link out to something that can open it. The same shape as D78 on the
  server, where PDF minutes waited for a renderer that was statement-shaped.
- **Zooming beyond the file.** `InteractiveViewer` scales what arrived. A
  scan photographed at 480p does not become readable by being magnified, and
  nothing here sharpens one.
- **Offline.** R7 is still open. The list, the detail screen and the trail
  all need a server; only the upload queue survives a connection dropping.
- **Paging the list.** The server offers `next_offset` and the app reads it,
  but nothing asks for a second page yet: twenty documents is more than most
  people hold, and an endless scroll with nothing to scroll is a cost with
  no user.


---

## §18 Both faces of a card, and showing them

Release 2 Phase R. Two halves, and the smaller one is the server's: a `side`
column on `wallet_documentfile` (`wallet/0006_phase_r_scan_side`), the
vocabulary in `wallet/sides.py`, and two derived fields on a document's
payload. The app's half is a screen.

### A side is a fact somebody stated, never one inferred

`sides.UNSTATED` is the empty string and it means **nobody said** — not
*front by default* and not *missing*. Every scan uploaded before this column
existed was uploaded by a client that was never asked, which is what makes
the migration additive in meaning as well as in schema and why it carries no
backfill. `payments.UNSTATED` is the precedent and the same sentence applies:
a blank method is not cash, and a blank side is not the front.

Nothing is read from the image. An ID whose back was photographed and filed
as a front is this feature's worst outcome, and a guess is how that happens,
so the **edge refuses** a side it does not recognise — `wallet.scan.side.
unknown`, worded in both languages — while `sides.normalised` stays forgiving
for a value already in the column.

### Which kinds have two faces is advice, and it is one list

`sides.TWO_SIDED` names five — NIDA, NSSF, a driving licence, a staff ID, an
insurance card — and `asks_for_sides` is what reaches the client, because
*which documents are cards* is a list and a second copy of it in Dart would
disagree the day a kind is added. It is **not a constraint**: nothing refuses
a `back` on a certificate. A guess hardened into a refusal is a guess
somebody has to work around.

The first draft of that list named eight kinds and **five of them did not
exist**, guessed from what a wallet usually holds rather than read from
`kinds.ALL`. Nothing would have failed: a kind that cannot match simply makes
`asks_for_sides` false everywhere, the capture screen never offers the
choice, and no test anywhere says why. `tests/test_wallet_sides.py` is the
gate, and `tests/test_api_documents.py` holds the app's copy equal to it.

### *The back has not been added yet*

`missing_sides` is computed in `_counts`, in the same pass as the OCR state,
so the list and the detail screen both have it for no extra query. Two rules:
an **unlabelled** scan counts for nothing (three photographs nobody labelled
are not a front and a back), and a document nobody asks about is missing
nothing. The list is empty both for a certificate and for a card that has
both faces, which is the same answer to a screen — there is nothing left to
ask for — and a screen that needs to tell those apart reads `asks_for_sides`.

### Showing it: bytes, never a URL

`ScanViewerScreen` is a page per stored scan, pageable, with the side as a
badge and the counter in the bar. `WalletRepository.scanBytes` is what feeds
it, and it hands back a `Uint8List` rather than a link for two reasons
pointing the same way.

**One code path.** A mock build has no server and composes a placeholder; an
API build fetches the signed link. Both answer with bytes, so `Image.memory`
is the only widget the screen needs and there is no branch in it.

**Where a signed URL would otherwise end up.** `Image.network` would put
somebody's identity document into Flutter's image cache, keyed by a URL that
is itself a capability. `scanBytesProvider` is `autoDispose` instead — unlike
`ocrTextProvider` beside it — so a NIDA photograph leaves memory when the
screen closes. That is D123 on the reading side.

`ApiClient.fetchBytes` is `putBytes`' reading half and carries **no
credential**: the signed token is the authorisation, and with the `s3`
provider the address is an absolute URL to a bucket, so a bearer header would
send this account's Google ID token to somebody else's server.

### The placeholder is composed, not rasterised

`scan_placeholder.dart` writes a PNG byte by byte — IHDR, stored deflate
blocks, CRC32 — where the obvious version was a `Canvas` and
`toImage().toByteData(png)`.

The reason is worth keeping, because it cost nine failing sweeps first. **A
widget test's fake clock never completes an engine future.** `Picture.
toImage`, `Image.toByteData` and `decodeImageFromPixels` are all completed by
the rasterizer rather than by a timer inside `FakeAsync`, so a screen whose
content came from one never settled: `test/wallet/layout_test.dart` and
`test/core/screen_accessibility_test.dart` open every destination and wait,
and the viewer answered `pumpAndSettle timed out` at every size while saying
nothing about why. Measured with a probe — twenty frames over a second of
fake time, future still pending, where the same call in a plain `test()`
returns in milliseconds.

What settles a screen is the **bytes arriving**, not the picture
appearing. A PNG composed in pure Dart completes under the fake clock, so the
viewer leaves its loading state and the sweeps can measure it —
`Image.memory` still does not resolve there (measured: unresolved, zero size,
until `tester.runAsync`), so a widget test lays this screen out around an
image with no size, which is all those gates need.

The front and the back are drawn with different layouts so paging between
them visibly does something, and there are **no words on the image**:
composing glyphs by hand is a font renderer, and the words a reviewer needs
are on the screen around it as real widgets in the reader's language, where
the layout sweeps and the contrast gate can see them.

**One `PageController`, made in `initState` and never replaced.** The
obvious version built it on the first frame that had the file list so it
could take `initialPage`, which left the `PageView` swapping from its own
internal controller to that one — and a `PageView` whose controller changes
identity keeps a scroll position the new controller does not own. The symptom
was the feature silently not working: two scans, *1 of 2*, and no gesture
moving it. Found on a phone, by nothing else.

**Panning is off until somebody zooms in**, which is right on its own terms —
at 1x the image is `BoxFit.contain` and there is nothing to pan to. It is
*not* what fixed the swipe, though it was the first and very plausible guess;
see `docs/RELEASE_2_PHASE_R.md` §7 for why that matters more than the fix.

### Asking at capture, not afterwards

`CaptureSheet` puts *Which side is this?* **in front of** the source picker,
so the camera opens knowing what it is being pointed at. Asking afterwards
works and is worse: the photograph is taken, the person has moved on, and the
answer becomes a form to fill in. The missing face is offered first and says
*Not uploaded*, which is a hint and not a restriction — a second photograph
of the front is a thing people do when the first one was blurred.

The side is **persisted with the queued record** (`QueuedUpload.side`), and
that matters because the bytes deliberately are not (D123): a queue that came
back from a killed process having forgotten it was going to be the back is a
queue that asks for the wrong photograph.

## §19 Every image the wallet takes, and the PDFs it draws

Release 2 Phase S. One content type added to the storage seam, a ninth device
seam in the app, no migration and no endpoint.

### The list of what a person may choose is the list of what the upload carries

They were two lists, and they disagreed. `DeviceDocumentPicker` offered
`.webp` from the file browser — under a comment explaining that the list exists
*"so the browser itself greys out the files the server would refuse"* — while
`PickedDocument.sniff` carried an explicit comment declining to recognise one,
and `storage.MAX_BYTES` had no entry for the type. Choosing a WebP therefore
got as far as the sniff, came back empty, and was refused as
`PickBlocker.unreadable`: **could not be read**, about an image the browser had
just presented as acceptable.

Either half would have fixed it. Accepting the type is the half that does not
take a format away from somebody who has one, so `image/webp` is now in
`SIGNATURES`, in `MAX_BYTES` at a photograph's ten megabytes, in
`inspect_file.IMAGES` so its dimensions are measured before anything decodes
it, in `PickedDocument.accepted`, and in the mock's `maxFileBytes`.

`tests/test_wallet_formats.py` holds those four copies equal — the fifth, the
mock's, was already held by `tests/test_api_documents.py`, which is why the
demo build's ceilings never drifted while the half deciding whether a file
could be chosen at all did.

### RIFF is a container, not a format

A WebP picture and a WAV recording open with the same four bytes. So a
signature cannot be matched on the header: `RIFF_FORMS` reads the **form type**
at offset 8, which is the shape `HEIC_BRANDS` and `AUDIO_BRANDS` already had
for ISO-BMFF — the same container problem, one row down the table. AVI is also
RIFF, and both halves still refuse it.

Nothing about this moves the authority. `check_contents` refuses a WebP
declared as a PNG exactly as it did before; what the app's copy of the sniff
buys is a refusal at the moment of **choosing** rather than at the end of an
upload.

### A PDF is drawn here now

For two phases it was not: `scan_viewer_screen.dart` showed
*the scan opens outside LifePilot* and a link, because the app had no
renderer. It has one, behind `PdfRenderer` — `DevicePdfRenderer` over `pdfx`,
which renders through `android.graphics.pdf.PdfRenderer` and PDFKit. The
platform's own stack, so no native library is fetched at build time; and only
its rendering API, because a screen here is built from the design system.

**The seam hands back bytes**, which is §18's *bytes, never a URL* applied one
layer further in: a page is encoded image bytes whoever produced it, so
`Image.memory` stays the only widget and the PDF branch is laid out by the code
the photograph branch is.

**Nothing is rendered on open.** A ninety-page scan rasterised up front is
ninety bitmaps nobody asked for, so the widget showing a page is what renders
it. That laziness is most of the handling a large PDF gets; the rest is
`DevicePdfRenderer.maxWidth`, because the thing that has to be bounded is the
**bitmap asked for** rather than the file. Renders are serialised too —
`PdfPage.close`'s own documentation says Android will not render two at once.

**The pager is vertical.** The scans are paged horizontally by the screen
above, and two pagers on one axis are two claims on the same drag. It carries
buttons as well as the swipe, because a swipe is the quick way and a screen
reader cannot make one reliably.

### The apology is the fallback rather than the answer

`walletPreviewUnavailable` and its *Open* button are still reached, and the
rule for which failures reach them is backend Stage 18's on this side of the
wire — *try again* is offered only where it would do something. A platform
with no PDF stack and bytes that will not parse both read the same answer next
time, so those get the link out. A render that **failed** gets a retry,
because the next attempt may ask for fewer pixels. A read that failed before
any renderer saw the bytes is not a PDF failure at all and is not worded as
one.

### The fake is for the clock, not only for the channel

This is the sharpest of the device seams, and the reason is not that a widget
test has no platform. **A rasterizer's future never completes under
`FakeAsync`.** A screen waiting on one never leaves its loading state, and the
layout and accessibility sweeps open *every* destination and wait for each to
settle — so one such screen hangs the gates that review every screen, with
`pumpAndSettle timed out` pointing at the test. Phase R measured that; §18's
*the placeholder is composed, not rasterised* carries the account.

So `FakePdfRenderer` composes its pages in pure Dart, through
`ScanPlaceholder.forPdfPage`.

### And a mock build keeps the real renderer

The way it keeps the real camera, for the same reason: drawing somebody's
document is the thing being reviewed. So `MockWalletRepository.scanBytes`
hands over a **genuine** PDF for a PDF — `PdfPlaceholder`, written byte by
byte: a catalogue, a page tree, a Helvetica font, a content stream of drawing
operators per page, and a cross-reference table of real byte offsets. It says
*Page 2 of 3* on the page, which is what makes a pager that is not moving
visible as one that is not moving.

Bytes that merely claimed to be a PDF would put every seeded PDF in a demo
build into an error state, and a reviewer cannot tell that from a broken
feature.

### `ref.onDispose` comes before the await

`pdfDocumentProvider` registers its close callback **first**, before the bytes
are fetched and before the document is opened. The obvious order — open, then
register — has two faults in the window somebody navigates away in while a
page is loading: `onDispose` against an already-disposed ref **throws**, so the
provider fails with a `StateError` about Riverpod rather than anything about a
document, and the open still lands, leaving a platform handle nothing holds a
reference to.
