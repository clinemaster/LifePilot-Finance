# Storing files

How a document, a scan or an audio file is kept, and who may fetch it.
`backend/lifepilot_api/storage.py` is the code; this is why it is shaped that way.

Built in Phase 1B step 6 as a seam with no caller, so that Smart Wallet, Notepad and the
Meeting Recorder would all store bytes the same way rather than three ways. **Phase 2 Stage 1
routed it**: the two endpoints it had been generating URLs for now exist, so a file can be
ticketed, uploaded and fetched. What still has no caller is the *feature* half — no row
records a document yet, and nothing queues OCR; both arrive in Stage 2 and Stage 3.

---


## The three rules

From decision D16, and they are the whole reason this module exists rather than each feature
writing files itself.

**1. Bytes never go in the database.** A row holds metadata and a key. A 4 MB scan in a column
makes every backup, every query plan and every migration worse, and it is the one mistake that
is expensive to undo once a thousand documents are in.

**2. Fetching is a signed, expiring URL.** Never a view streaming bytes through a WSGI worker:
that occupies the worker for the length of the transfer, which on a Tanzanian mobile connection
is a long time to hold one of a handful of workers.

**3. The store is private.** No public-read, ever, on something holding somebody's NIDA card.

---

## One seam, two stores

Shaped like `api.extraction` and `api.assistant`: a Protocol, named classes, a `PROVIDERS` map
and a `provider()` factory that fails loudly on a name it does not know. Which store is in use
is `LIFEPILOT_STORAGE_PROVIDER`, and nothing above this module knows the answer.

| Provider | State | Notes |
|---|---|---|
| `local` | **The default, and complete** | A directory on this machine. No credentials, no account, nothing to provision |
| `s3` | **Not implemented** | The Protocol says what it will have to do. Blocked on Q4 — hosting and region — which has a data-protection half as well as a latency one (`RELEASE_1_PHASE_1_REVIEW.md` §11.9) |

`s3` is **absent from the map rather than stubbed**. A name the server accepted and then failed
on would break somebody's upload; an unknown name fails on the first call instead.

`local` is not a toy. It is what the upload flow is built and reviewed against and what the
tests run on. What it cannot do is survive the machine, which is why a deployment holding real
documents should not use it.

---

## Keys

A key is `"{owner}/{random}"`, 16 random bytes, **generated here and never supplied by a
caller**. Three consequences:

- **No client string reaches the filesystem.** A caller cannot propose a name, so `../` cannot
  be smuggled through one and a filename cannot collide with or overwrite another.
- **The key says whose it is**, so every operation checks the owner it was given against the
  owner in the key. Defence in depth: the primary check is that the caller found the key in a
  row it owns, but a bug there becomes a refusal rather than a cross-account read.
- **Containment is checked against the owner's own directory**, not merely the root. That
  distinction is load-bearing — see below.

### The hole a root-level check leaves

`"4/../9/secret"` starts with `4/`, so it passes the owner-prefix check. It also resolves to
somewhere inside the storage root, so a check that only asks *"is this under the root?"*
admits it — and hands account 4 a file belonging to account 9.

The directory a key may resolve into is the one named by the owner it claims. Both checks are
in `LocalFileStorage._path`, which is the only place a key becomes a path.

---

## What may be stored

| Type | Ceiling | Why |
|---|---|---|
| `image/jpeg`, `image/png`, `image/webp`, `image/heic` | 10 MB | A photograph from a phone |
| `application/pdf` | 25 MB | A scanned multi-page document is legitimately larger |
| `audio/mp4` (m4a), `audio/wav` | 150 MB, **and 90 minutes** | A meeting recording. Added in Phase 2 Stage 1, decision D72 |

Anything else is refused. The list is short on purpose: every format admitted is a parser
somebody has to trust, and a wallet needs photographs and PDFs.

Two formats of audio and no more. m4a is what a device recorder writes; WAV is what an
uploaded recording from anything else is most likely to be. MP3 and Ogg are deliberately
absent until somebody arrives with a file this refuses.

**m4a and HEIC are the same container.** Both are ISO-BMFF — four size bytes, then `ftyp`,
then a brand — so the sniffer tells a photograph from an hour of somebody's meeting by the
brand and nothing else. A test drives exactly that case.

**And so are WebP and WAV**, which is the same problem a second time: `RIFF`, four size
bytes, then a form type. `RIFF_FORMS` reads the form at offset 8 — so a signature of
`RIFF` alone is evidence of nothing, exactly as `ftyp` is, and AVI, also RIFF, is refused
by not being in that map. WebP was admitted in Release 2 Phase S, and the reason was a
defect rather than a request: the app's file browser had been offering `.webp` while
nothing in the product could name one, so choosing an image it had just presented as
acceptable was refused as *could not be read*.

### Time and shape, as well as size

Three ceilings that are not about bytes, because bytes are not the only way a small file is
expensive:

| Limit | Value | The threat |
|---|---|---|
| Duration | 90 minutes | WAV is uncompressed, so twenty minutes of it can exceed the byte limit while three hours of m4a does not — and transcription is billed by the minute |
| PDF pages | 200 | A render bomb: a few hundred kilobytes can declare fifty thousand pages, and whatever opens it next pays for all of them |
| Image pixels | 50 megapixels | The same trick with dimensions. 50,000 × 50,000 is a tiny PNG and 2.5 billion pixels |

`check_duration`, `check_pages` and `check_dimensions` **take the value rather than
measuring it**: reading an audio length or counting PDF pages needs a decoder this install
does not have and does not need yet. The rule lives here, in one place, and is applied at
the two points that matter — when the ticket is issued, from what the client said, and
again when the value is actually known. The measuring arrives with OCR in Stage 3.

**The declared type is a claim, not evidence.** A client that says `image/jpeg` and sends a zip
is either broken or probing, and the difference does not matter here. So:

- the **type and size are checked when the ticket is issued**, so a client learns before
  spending a minute of somebody's mobile data;
- the **bytes are counted as they land**, because the ticket's size came from the client;
- the **first bytes are sniffed** against the declared type, because at ticket time there were
  no bytes to look at.

A file that fails any of those leaves nothing behind: uploads are written to a `.part` name and
moved into place only once they are whole.

---

## A sealed artefact (Phase 2 Stage 17)

One content type on `ARTEFACT_BYTES` and one magic number, and between
them the rule that **this service cannot write a readable artefact**.

`application/vnd.lifepilot.sealed` is what the account export is stored
as. The bytes are `LPSEAL2\n` followed by a `fieldcrypt` envelope per
**frame** — each one prefixed with its own four-byte big-endian length —
the key id is on the row that names the object, and `check_contents`
refuses anything on that list which does not start with a magic number
it knows. That last part is what makes the rule structural rather than a
convention: the store refuses the plaintext, so no caller can choose it.

**Framed since Phase 2 Stage 49** (risk R91). The Stage 17 format was
`LPSEAL1\n` and one envelope over the whole document, and one Fernet
token needs its whole plaintext in memory — so an artefact could never
be bigger than a worker could hold three copies of, which is why Stage
48 had to *refuse* a large account its copy. Writing, storing, serving
and opening are each one frame at a time now
(`sealed.seal_frames`, `storage.Streamed`, `sealed.opened_stream`).

Both formats open and only the second is written; `rotate_field_keys`
upgrades an old object the next time it walks one. The version digit in
`LPSEAL1` was put there in Stage 17 for exactly this.

**There is one reader, and that is a rule rather than tidiness.**
`sealed.opened_stream` is the only thing that decides what format an
object is in. Before Stage 49 both `sealed.opened` and
`rotation._reseal` stripped `len(SEALED_MAGIC)` bytes and decrypted the
rest, and against a framed object that leaves the first frame's length
prefix glued to the token — where `base64` **discards bytes outside its
alphabet**, so the token survived or did not depending on whether a
length happened to contain a letter, a digit, `-`, `_` or `=`. The
fixtures' 2,198-byte document gave `00 00 0b cc` and opened; an
eleven-byte one gave `00 00 00 78`, and `0x78` is `x`, so it raised.
`tests/test_export_frames.py::test_every_length_prefix_opens` plays
every prefix.

Two consequences worth knowing before adding an artefact:

- **The store's own signed URL cannot deliver it.** An S3 presigned link,
  or `/api/v1/files/{token}/`, serves what is at rest — which is the
  envelope. A sealed artefact needs an endpoint of this service's own that
  opens it, which for the export is
  `GET /api/v1/account/export/{token}/`. That endpoint takes no credential
  (the signature is the capability, as everywhere else here) and therefore
  checks that the key it was handed names an export before it decrypts
  anything.

### The two endpoints partition the store

Phase 2 Stage 42, risk **R85**, and it was only half drawn until then.
Stage 17 fenced `account/export/{token}/` against a key that is *not* an
export. Nothing fenced `files/{token}/` against a key that *is* one — it
served anything a valid signature named, so the export's own download
token, pasted onto the other path, returned **200 and 6316 bytes** of
sealed artefact.

The bytes are worth nothing without a field key, so this was never a
plaintext leak. What it was: **a copy of somebody's data leaving
unrecorded.** `export_downloaded` is written by the export endpoint and
by nothing else, and the trail's whole claim is that it says when a copy
of everything an account holds left this server.

`files/{token}/` now serves a key only if a **ticketed** table claims it
— `lifepilot_api/uploads.py`, the registry Stage 41 built for a
different question. Asked of the registry rather than of `AccountExport`
by name, so an artefact added later is fenced out the day it exists. The
refusal is `storage.file.missing`, which is true from that endpoint's
point of view and tells a caller nothing about what else might be at
that key.
- **There are two size limits, and both are enforced.** A Fernet token is
  about four thirds of what went in, so `ARTEFACT_PLAINTEXT_BYTES`
  (256 MB since Stage 49, 64 MB before it) bounds the document and
  `ARTEFACT_BYTES` (384 MB) bounds the object it seals into. Until Phase 2 Stage 48 only the second existed —
  and the comment beside it had described the consequence exactly:
  *"the export would otherwise build successfully and be refused on the
  way into the store, which is the worst of both."* Nothing enforced the
  first, so that is what happened. `export_job` checks the document the
  moment it is rendered, which is the first point the answer is known and
  the last before sealing makes a second copy and `BytesIO` a third.
  `tests/test_export_size.py` holds the ratio between the two numbers, so
  raising one without the other cannot bring the old failure back.

### What one copy actually holds

Measured in Stage 48 by building real exports: **574 bytes** per
transaction, **51,512** for a note at `notes.limits.MAX_BODY_CHARACTERS`,
2,198 for an account with nothing in it. So the 64 MB ceiling held about
**110,000 transactions** or **1,300 full-size notes**, and the 256 MB one
holds about **467,000** and **5,200**.

The old comment said the ceiling *"left room for an account with a decade
of records"*. A decade at a thousand transactions a month is 120,000 rows
— **more than it holds**. The claim has been replaced by the measurement,
and `tests/test_export_size.py` re-measures it on every run: the row
format may change, the claim may not quietly stop being true.

Neither of the things that fill it is charged for. The quota counts bytes
in the **store**; a note body and a transaction row live in the database,
and `notes.limits` caps a note at 50,000 characters with no cap on how
many. So this ceiling is the only thing bounding them, which is why
**R91** — a copy that does not have to fit in one object — was the real
answer rather than a larger number.

**What the ceiling is for, after Stage 49.** It is no longer about
memory: nothing holds the document whole. What bounds a copy now is
`export.build`, which materialises every row as Python objects before any
of them are rendered — so the number says *how much of somebody's account
a worker can assemble*, and 256 MB of JSON is a few hundred thousand
transactions. Going past that wants the document built incrementally too,
which is **R92**.
- **It has to be reachable by the key rotation** (Phase 2 Stage 38, risk
  **R82**). An artefact is sealed with a field key, so the key that
  sealed it has to be retirable — and for three stages the export's was
  not: `rotate_field_keys` walked every encrypted *column*, the export is
  bytes with its key id on a row, and nothing connected them. Add an
  entry to `rotation.ARTEFACTS` with the artefact, and
  `tests/test_rotation.py` will fail the build until you do.

### `put` is atomic over a key

A requirement of the Protocol since Stage 38, rather than an accident of
the one store that exists: a reader sees the old bytes or the new ones
and never part of both. `LocalFileStorage` has it because it writes to a
`.part` name and moves it into place, and unlinks that name on **any**
exception; an object store's PUT has it already.

The reason has changed since Stage 38, and the change is worth knowing.
That stage re-sealed an artefact *at its own key* and relied on this. A
framed object is re-sealed by reading and writing in one pass, and that
cannot be done at one key: moving a staging file over a file the same
process still has open is refused outright on Windows (measured in Stage
49, not assumed). So `rotate_field_keys` now writes to a **new** key and
moves the row —

    put(new key) -> save(storage_key, key_id) -> delete(old key)

— and what atomicity buys is still load-bearing, for the **export job**:
the ceiling is checked as the document goes into the store, so
`account.export.too_large` is raised from inside the generator `put` is
pulling, and the staging file goes with it. Which is also why the job now
writes the new copy *before* removing the old one. Stage 48's property —
*a previous copy survives a refusal* — would otherwise have been lost to
the streaming, and it is worth more than the few seconds in which two
copies overlap.

---

## The `s3` provider

Written in the Phase 2 close-out, thirteen stages after the Protocol
described it. Q4 decides the bucket and the region you configure; it never
decided how this works, which is why it could be written first.

**What it buys.** `url()` returns a presigned link, so fetching a 10 MB
scan goes from the bucket to the phone and this server is not in the
transfer. That is the rule at the top of this document, and `local` could
only approximate it by streaming through a view — which the same document
names as the thing not to do in production.

**What it deliberately does not change.** Uploading still goes through
`PUT /api/v1/files/upload/{token}/` on both providers. A presigned PUT
would be faster and would let a client write bytes this server never
inspects, and `put` is the only place a file is validated **by its actual
content** rather than its declared type — which the directive asks for in
those words. Moving that check to the confirm step is what a
direct-to-bucket upload needs first.

**How the checks survive streaming.** `_Checked` wraps the incoming
stream and boto3 pulls through it, so the first chunk is validated against
the declared type, the running total is checked against the cap, and the
digest and byte count come out of the same pass. A refusal raises
mid-transfer and `upload_fileobj` aborts the multipart upload, which is
what keeps `put` atomic over a key.

**One thing the fake taught.** `forget_everything_for` re-lists the prefix
after each batch rather than carrying a continuation token through its own
deletions. S3's token encodes the last key returned, so paging while
deleting would be safe *there* — but a store whose cursor is an offset
skips what you removed, and a strict fake proved it by losing two objects
of five. One extra request per thousand, correct under any cursor.

**What is not verified.** No test has spoken to an object store. The fake
in `tests/test_s3_storage.py` implements the eight calls from the shapes
boto3 documents, which holds this provider's logic and cannot hold that
AWS agrees. One manual upload-and-fetch against a real bucket is what
closes that.

---

## The store can be asked what it holds

`holdings(owner_id)` was added to the Protocol in Phase 2 Stage 53 (risk
**R93**), and the gap it filled is worth stating plainly: for thirteen
stages this seam could put, open, sign, delete and forget-everything, and
could not be **asked what it contained**. Every reader started from a
database row, so an object with no row was unreachable by anything except
account deletion.

It yields `Held(key, byte_size, written_at)`, an iterator because a bucket
is not a list that fits in a worker, and `written_at` is the field that
makes the one caller possible: the only safe way to tell an orphan from a
write that is a millisecond from its row is how old it is. The key it
yields is one `delete` accepts.

`lifepilot_api/retention.py`'s `orphan_objects` sweep is the only caller,
and `docs/RETENTION.md` has the three properties that make it safe.

---

## Links

`django.core.signing.TimestampSigner`, salted `lifepilot.storage`. Constant-time comparison, an
expiry that is checked rather than merely encoded, no new dependency, and a salt that stops a
token signed elsewhere in the project being replayed here.

**A link is a capability, not a secret.** The token carries the key in plain sight — Django's
signer signs a value, it does not hide one — and that is fine, because the key is not the
secret. What grants access is a signature that cannot be produced without `SECRET_KEY` and
stops being honoured after five minutes. Anyone holding the URL can fetch the file until it
expires, which is exactly what a share link is, and why the expiry is short.

Expiry and tampering are told apart, because they mean different things to a reader: one means
*open it again*, the other means *this did not come from us*.

---

## The upload ticket

Two steps, so bytes never pass through the API (decision D18):

```
1. the client asks        → a ticket: key, upload URL, method, ceiling, expiry
2. the client PUTs bytes  → straight to the store
3. the client confirms    → the row is written, OCR is queued
```

The local provider's upload URL points at its own endpoint, so the client flow is identical in
development and production and the mock repositories in the Flutter app stay honest.

The cost is an orphan when a client abandons between 2 and 3, which is what `upload_state` and
a scheduled sweep are for (`RELEASE_1_PHASE_1_REVIEW.md` §7.3). **Phase 2 Stage 12 built that
sweep**: `manage.py sweep_retention` removes a ticket nobody used after a day, bytes first —
see `docs/RETENTION.md`.

### A ticket is spent at step 3

Phase 2 Stage 41, risk **R84**. Step 2 may be repeated — a client whose connection drops half
way sends the bytes again, and that retry has to keep working — but **once step 3 has run, the
token is finished**. `lifepilot_api/uploads.py` asks the key's own row before any bytes are
read, and a PUT that arrives afterwards is refused `409 storage.upload.closed`.

Until that stage it was accepted, and the object was replaced while the row kept every figure
step 3 had taken from the first upload. Measured: a scan confirmed at 22 bytes with checksum
`d20f6ffd…` replaced by 382 different bytes, the row unchanged — so the checksum an owner
verifies a download against, the byte size the quota counts, the page count, the dimensions
and (once OCR had run) the **text** all described a file that was gone. And a recording
confirmed at `measured_duration_ms = 60000` replaced by a **three-hour** file, which is the
serious one: Stage 16 exists to make that figure something read from the file rather than
claimed by the uploader, and D72's ninety-minute ceiling is enforced against it.

It is not a cross-account hole — `storage.owner_of` takes the owner from inside the key — and
the token is a five-minute capability normally held only by the owner's own client. It is an
integrity hole, against the oldest rule here: **a row holds metadata and a key, and the
metadata has to describe what the key points at.**

The row is the state, so nothing new is stored: there is no token blacklist to sweep and no
second source of truth about a file that could disagree with the file's own row.

---

## Configuration

| Variable | Required | Meaning |
|---|---|---|
| `LIFEPILOT_STORAGE_PROVIDER` | no | `local` by default. An unknown name is refused rather than defaulted |
| `LIFEPILOT_STORAGE_ROOT` | no | Where `local` keeps files. `data/files/` by default, and **git-ignored** — a photograph of somebody's NIDA card is no more committable than their transactions |

Files are written `0600` in `0700` directories: a document should not be world-readable even on
a machine only one person uses.

---

## Deleting

`forget_everything_for(owner_id)` removes an account's whole directory. Strategy §7 promises
deletion, which has to mean the bytes are gone rather than merely unreferenced — a row deleted
while its file stays is a deletion that did not happen.

**And a file deleted while its row stays is worse**, which is why the retention sweep goes in
that order: a row is the only record of its storage key, so removing the row first strands the
object beyond anything's reach. `lifepilot_api.retention` deletes the object, then the row,
and a store that cannot delete leaves the row for the next run rather than stopping the sweep
(`docs/RETENTION.md` §4).

`delete` returning `False` is therefore not an error anywhere: the object may already be gone,
and the only thing a caller does with the answer is count it.

---

## What is deliberately not here

- **Encryption at rest.** A property of the store and the deployment. `local` relies on the
  filesystem; `s3` will set it on the bucket. Named in `RELEASE_1_PHASE_1_REVIEW.md` §11.4 as a
  launch requirement.
- **Malware scanning.** Out of scope, and stated so rather than implied. See §11.6 of the
  review for the threats that *are* handled here.
- **Any HTTP endpoint.** ~~Step 6 is the seam. The views arrive with Smart Wallet.~~
  **Both exist as of Phase 2 Stage 1** — `PUT /api/v1/files/upload/{token}/` and
  `GET /api/v1/files/{token}/`, in `backend/api/files.py`. Neither takes a credential: the
  signed token *is* the capability, which is what keeps the client's upload path identical
  against this store and against an object store that has never heard of a LifePilot
  session.

  Two things turned up when they were finally routed. The URL pattern needs `path:` and not
  `str:`, because a token **contains a slash** — the key is `{owner}/{random}` and the signer
  puts it in the token in plain sight — so every URL this module had been generating since
  step 6 would have 404'd. And DRF hands a view an empty mapping rather than a stream when a
  request has no body, which reached `put()` as a dict; an empty upload is now refused as
  `storage.file.empty` before the store sees it.
- **Image or PDF processing.** Thumbnails, page counts and OCR are Phase 4's, and they are
  asynchronous (decision D15) because they are slow and must be idempotent.
