# Release 1 — Phase 2, Stage 3

## Reading a document, and only when somebody asks

**Repository:** `LifePilot-Finance`
**Implemented:** 2026-12-09
**Authorised scope:** Stage 3 of `RELEASE_1_PHASE_2_INSPECTION.md` §9 — *"`LIFEPILOT_OCR_PROVIDER`
seam, the OCR job, `ocr_state` transitions, retry, explicit user trigger"*
**Approved:** D67–D78, 2026-12-09; *"proceed with Stage 3"*, 2026-12-09

The `jobs` contract built in Stage 1 had no customer, and said so in a test. This is the
customer.

---

## 1. What was delivered

| # | Item | State |
|---|---|---|
| 1 | `LIFEPILOT_OCR_PROVIDER` — the fourth provider seam, same shape as the three before it | **Done.** `wallet/ocr.py` |
| 2 | The OCR job: idempotent, owner-scoped, bounded, quiet | **Done.** `@register(Kind.OCR)` |
| 3 | `ocr_state` transitions, and the difference between `failed` and `unsupported` | **Done** |
| 4 | An explicit trigger, and asking again that actually re-runs | **Done.** `POST .../ocr/` |
| 5 | `ocr_result`, one row per file | **Done.** The sixth ORM model |
| 6 | **A hostile file refused before anything opens it** | **Done.** `wallet/inspect_file.py` |
| 7 | The document-level roll-up Stage 2 deferred | **Done.** `ocr.PRECEDENCE` |
| 8 | A daily allowance, counted from the job table | **Done.** `LIFEPILOT_OCR_DAILY_LIMIT` |
| 9 | Five refusal codes, both languages | **Done.** 149 → **154** |
| — | Structured extraction, a PDF of scans, thumbnails | **Deferred with reasons — §5** |

Routes: **46 → 47**. Tests: **1,627 → 1,663**.

---

## 2. The work

### 2.1 Nothing reads a document unless somebody asks

`POST /documents/{id}/files/{file_id}/ocr/` is the only thing that starts a reading.
Confirming an upload does not — and `test_confirming_an_upload_does_not_start_a_reading`
exists purely to say so, asserting both that `ocr_state` stays `none` and that **no job row
was created at all**.

That absence is the directive's *"make expensive AI operations explicit and controllable by the
user"*, and it is a thing to keep absent rather than a feature to add. It is also why the
allowance can be a count of jobs rather than a budget somebody manages: nothing is spent
without a tap.

### 2.2 The seam, and a default that is honest about half of itself

`local` is the only provider, and it does two different things:

| Input | How | Needs |
|---|---|---|
| A PDF with an embedded text layer | `pypdf`, in-process | Nothing beyond `[api]` |
| A photograph | Tesseract via `pytesseract` | **A system package** plus the `[ocr]` extra |

The first path is why the default needs no provisioning at all, and it is genuinely useful: a
great many official documents are text-native PDFs. The second reads a photo of a NIDA card,
and when the binary is missing it says `wallet.ocr.unavailable` — naming the problem rather
than pretending.

That split is a decision rather than a compromise. **A pip extra cannot install a system
binary**, so a provider that claimed it could would be a provider that failed on somebody's
first scan. D75 asked for *"a credential-free local default"* and this is the honest reading of
it: credential-free, in-process for the path that can be, and loud about the path that needs an
`apt install`.

A PDF that is only scans is **not** attempted: rasterising every page needs Poppler as well as
Tesseract, a second system package for a case this stage does not promise. It reports
`unsupported`.

### 2.3 `failed` and `unsupported` are different, and the difference is the point

| Outcome | `ocr_state` | The job |
|---|---|---|
| Text extracted | `done` | **succeeded** |
| Opened, nothing readable in it | `unsupported` | **succeeded** — it did the work, and the answer is "no text" |
| This server cannot read that kind | `failed` | failed, `wallet.ocr.unavailable` |
| Past a render or decompression cap | `failed` | failed, `storage.file.pages.too_many` |
| Anything else went wrong | `failed` | failed, `wallet.ocr.unreadable` |

`unsupported` is a property of the file and retrying will not change it. `failed` is the
server's problem, and installing the missing piece and asking again works. A client that could
not tell them apart would offer a retry that does nothing, or hide one that would work.

**A refused or failed reading never loses the file.** It is somebody's document; not being able
to read it is not a reason to lose it. A test asserts the file is still stored and still
downloadable after a failure.

### 2.4 A hostile file is refused before anything opens it

`wallet/inspect_file.py`, and the order is the whole defence.

A decompression bomb is a small file that is expensive to *open*: a few hundred kilobytes of
PNG can declare 50,000 × 50,000 pixels, and whatever decodes it allocates 2.5 billion of them.
A render bomb is the same trick with pages. Neither is caught by a byte ceiling, because
neither is big.

So the shape of every function there is *read the header, decide, and only then let anything
else touch the file*. `Image.open` is lazy — it parses the header and leaves the pixels alone,
and nothing in that module calls `load` — and `pypdf` reads the page tree without rendering a
page. **If this ran after OCR, or inside it, the cost would already have been paid**, which is
exactly what a bomb is for.

The limits stay in `lifepilot_api/storage.py` with the other ceilings, so there is one place a
limit is written down. Stage 1 put them there and said the measuring would arrive with OCR;
this is that arrival, and it also fills `page_count`, `pixel_width` and `pixel_height`, which
have been null since Stage 2.

### 2.5 The precedence Stage 2 declined to invent

    running → queued → done → failed → unsupported → none

Anything in flight wins, so a client can show a spinner. Then **`done` above `failed`**, which
is the load-bearing part: if one file was read, there *is* text, and a document reporting "could
not read" while holding text would be wrong in the direction that matters. Eleven cases are
pinned as a table.

---

## 3. Three things the work turned up

### 3.1 The state was written after the work, so a read file reported `queued` for ever

`POST .../ocr/` set `ocr_state = queued` **after** calling `enqueue` — and the `inline` runner
does the work inside `enqueue`. So the handler set `done`, and then the view overwrote it with
`queued`. A file that had been read reported "waiting" permanently.

Eight tests failed on it at once, which is what a deterministic runner buys: with `thread` the
same race exists in a narrower window and would have shown up as a flake, or in production as a
spinner nobody could explain.

`queued` is now written **before** enqueueing, and the row is re-read afterwards rather than
assumed. If enqueueing fails, the previous state is put back — a file marked `queued` with
nothing queued would leave a client waiting for an answer nobody is producing.

### 3.2 "Try again" did not try again

`enqueue` is idempotent, so a second `POST .../ocr/` found the existing job and returned it —
and **nothing re-ran it**. A job with attempts left sits at `queued`, which is correct and
useless on a deployment whose runner has no worker standing by.

The first version of the test for this went through `queue.retry` directly and passed, hiding
the gap: through the endpoint, the user taps "try again" and sees nothing happen. The test now
drives the endpoint, and the endpoint re-submits — `retry` for a failed job, `submit` for a
queued one, and 200 only when a reading is genuinely already in flight.

This also made `queue._submit` public as `queue.submit`, which is Stage 1's queue acquiring the
verb its first real customer needed. The `submit=` keyword on `enqueue` and `retry` is now
`start=`, because a parameter and a function cannot share a name in the same scope.

### 3.3 A test fixture tested the opposite of what it claimed

`a_text_pdf()` built a PDF whose content stream drew text with no `/Resources /Font` entry.
That is valid PDF and `extract_text()` returns **nothing** — so the helper produced a file that
exercised the *no text layer* path while twelve tests claimed to be exercising the other one,
and they all agreed with each other about the wrong thing.

Found because those twelve failed for a reason that did not fit their names. The fixture now
attaches a Type1 font resource, and its docstring says the resource is load-bearing so the next
person does not spend the same half hour.

---

## 4. Verification

| Suite | Stage 2 | Stage 3 | Change |
|---|---|---|---|
| `pytest -q` | 1627 passed, 22 skipped | **1663 passed, 22 skipped** | **+36** |
| `flutter analyze` | No issues found | **No issues found** | — |
| `flutter test --exclude-tags golden` | 1495 passed | **1495 passed** | — (no Dart changed) |

**3,158 tests, all green.**

Two Stage 1 tests were deliberately replaced rather than accommodated:

- `test_nothing_is_registered_by_default` asserted the handler map was **empty** and said in its
  own docstring that Stage 3 was expected to change it. It is now
  `test_the_handlers_are_registered_by_their_app_and_not_by_a_view`, which holds the property
  that mattered all along — the handler is registered by `wallet.apps.ready`, not by the HTTP
  module, because the **worker** has to be able to run it and a worker never imports a view. It
  also asserts OCR is still the *only* one, so transcription's absence stays a decision.
- `test_a_kind_with_no_handler_is_refused` used `Kind.OCR` as its example of an unhandled kind.
  It now uses `TRANSCRIPTION`, which genuinely has no handler until Stage 9.

### The 35 new tests

`tests/test_api_ocr.py`: that confirming does not start a reading; that asking does, and asking
twice is one reading; the **real** text-layer path end to end through the real upload endpoint;
idempotency when the job runs twice, as `reclaim_stale` makes it; a PDF with no text layer as
`unsupported` with a **succeeded** job; a server that cannot read saying so in both languages
and keeping the file; retrying after the server is fixed; an unknown provider failing loudly; a
page cap refused before reading with the limit named in both languages; the measurement filling
Stage 2's null columns; the eleven-case precedence table; and that **nothing logs the text**.

Plus one isolation test: another account's text can be neither requested nor read.

### The refusal scan got stronger on the way

`test_api_refusals.py` flagged `wallet.ocr.unavailable` as a dead catalogue entry, for the dull
reason that its scan did not read `backend/wallet`. Fixing that, the scan also learned the four
refusal classes added since it was written — `StorageRefused`, `JobFailed`, `OcrUnavailable`,
`FieldCryptUnavailable` — which each take their code as the **first** argument rather than the
second. So every code those raise is now checked against the catalogue, which it was not before.

### Security check

- **Does anything log the text?** No, and a test proves it: a document whose text contains a
  number and a name leaves neither anywhere in the log. The log line carries a provider, a
  duration and a character count.
- **Can one account read another's text?** No — the handler finds its file through
  `job.owner_id`, so a job carrying somebody else's `target_id` finds nothing, and both OCR
  endpoints 404.
- **Can a hostile file exhaust the server?** The caps are checked from headers before anything
  decodes, and Tesseract is called with a timeout.
- **Can OCR be driven as a denial of service?** It is user-initiated only, throttled by the
  default rate, and bounded by a daily allowance.
- **Does a failure lose anything?** No. The file is kept and the row's state says whether asking
  again is worth it.

---

## 5. What was deliberately not done

| Not done | Why |
|---|---|
| **Structured extraction** — a number or a date read *out of* the text | *"OCR and information extraction"* is two features. This one produces the text; parsing it into fields is the second, and it must never write to a document on its own — the same rule voice extraction follows. Nothing in this stage parses anything |
| **A PDF of scans** | Rasterising every page needs Poppler as well as Tesseract: a second system package for a case this stage does not promise. Reported `unsupported` rather than attempted badly |
| **Thumbnails** | Named in the review as asynchronous Phase 4 work. The job machinery is now here for it |
| **Indexing the OCR text for search** | The search reaches the title, the authority and the notes. Indexing document text is a real feature with a real cost, and it is not in this stage's scope |
| **A cloud OCR provider** | Absent from the map rather than stubbed — the same decision as `s3` and `celery`. It would also need R5's cost model and an answer about whether a document may leave the country |
| **Exercising Tesseract in the suite** | Neither this machine nor CI has the binary, and installing a system package into CI to test somebody else's OCR engine would be testing Tesseract rather than this code. §6 records it as a verification gap |

---

## 6. Outstanding, and what needs you

| # | Item | Needed from |
|---|---|---|
| — | **The Tesseract path has never been executed.** Everything around it is tested — the seam, the unavailable branch, the states, the caps — and the branch that actually calls `pytesseract` is not. A reviewer with `apt install tesseract-ocr` can exercise it in one command; CI cannot without installing a system package | A judgement about whether CI should |
| **Q4** | Production hosting and storage region | **Still open**, and now it also decides whether a document may leave the country to be read by a cloud engine |
| **R10** | A written Tanzanian data-protection assessment | Before this ships |
| **R5** | The unit-cost model | Before a cloud OCR provider, and before Stage 9 |
| **R13** | Meeting-recording consent | Before Stage 9 |
| — | **An orphan and purge sweep** | Stage 8. The states and the delete path feed it; nothing runs it |
| — | The goldens are still unchecked by anything automated | Before Stage 5 |

### Risks this stage opened or changed

| # | Risk | State |
|---|---|---|
| **R33** | *(new)* The default provider reads text-layer PDFs and **not photographs**, on a server with no Tesseract — which is most servers until somebody installs it. A user photographing a NIDA card gets `wallet.ocr.unavailable`, which is honest and still a disappointment. Mitigated by saying so in `docs/BACKEND_SETUP.md` and `docs/WALLET.md`; the real answer is an install step in whatever deployment Q4 produces | Accepted, documented |
| **R34** | **Closed 2026-12-09: option 1 chosen — encrypt the text too (D112).** See `RELEASE_1_PHASE_2_STAGE_4.md` §1 for what that changed. The rest of this row is the question as it stood. *(new)* `ocr_result.text` is stored **unencrypted**, and the text of a NIDA card contains the number that `document_number` is encrypted to protect. That is a real inconsistency: the careful column and the careless one hold the same string. Encrypting it would make the text unsearchable and unreadable without a key, which is a design decision rather than a patch | **Open, and the most important thing in this report.** See below |
| **R35** | *(new)* Tesseract runs in the worker process. A per-job timeout bounds it; a memory limit does not exist, and a worker that OOMs takes its process with it. `reclaim_stale` recovers the job | Accepted for `thread`; a requirement on whatever runs `celery` |
| **R9** | Storage abuse and runaway cost | **Mitigated further.** OCR is user-initiated, throttled, and bounded daily |

**R34 deserves a decision rather than a line in a table.** `document_number` is encrypted
because the string on the card identifies a person; `ocr_result.text` is the whole card as
words, and almost certainly contains that same string. Three options, none free:

1. **Encrypt the text too**, with the same key machinery. Loses nothing today (nothing searches
   it) and costs a decryption per read.
2. **Leave it**, and treat the OCR text as being at the same protection level as the scan
   itself — which is defensible, because the bytes in the store are not encrypted at rest
   either until the deployment does it.
3. **Do not store the text at all**, and return it once to the client that asked.

Option 2 is what is implemented, and it is only coherent *if* the deployment encrypts at rest —
which is Q4's half of the bargain and still unanswered. I would rather you chose than have it
settle by default.

> **Answered 2026-12-09: option 1.** The text is encrypted with the same key machinery, which
> makes `LIFEPILOT_FIELD_KEYS` required for OCR as well as for document numbers. The migration
> that did it (`wallet/0003_encrypt_ocr_text.py`) drops the plaintext column rather than leaving
> it, and argues why in its own docstring.

---

## 7. Files

### Added

| File | Lines |
|---|---|
| `backend/wallet/ocr.py` | 413 |
| `backend/wallet/inspect_file.py` | 158 |
| `backend/wallet/migrations/0002_ocrresult.py` | — |
| `tests/test_api_ocr.py` | 35 tests |
| `docs/RELEASE_1_PHASE_2_STAGE_3.md` | This report |

### Modified

| File | Change |
|---|---|
| `pyproject.toml` | `pypdf` and `Pillow` in `[api]` and `[dev]`; a new `[ocr]` extra for `pytesseract` |
| `backend/wallet/models.py` | `OcrResult` |
| `backend/wallet/apps.py` | `ready()` registers the handler |
| `backend/api/documents.py` | The two OCR endpoints; the roll-up in the payload; the state-ordering fix |
| `backend/api/urls.py` | One route |
| `backend/jobs/queue.py` | `submit` is public; `submit=` → `start=` |
| `backend/lifepilot_api/settings.py` | `LIFEPILOT_OCR_PROVIDER`, `LIFEPILOT_OCR_DAILY_LIMIT` |
| `src/lifepilot/refusals.py` | Five codes, both languages |
| `tests/test_jobs.py` | Two tests replaced as their docstrings predicted |
| `tests/test_api_refusals.py` | The scan reads `backend/wallet` and knows four more refusal classes |
| `tests/test_isolation.py` | The OCR endpoint classified and driven as two accounts |
| `.github/workflows/ci.yml` | `test_api_ocr` on the PostgreSQL job |
| `CLAUDE.md`, `docs/WALLET.md`, `docs/API_REFERENCE.md`, `docs/BACKEND_SETUP.md` | Reading a document |

No change to the engine's schema and none to the finance tables.

---

## 8. Decision log additions

| # | Decision | Status | Note |
|---|---|---|---|
| D103 | OCR is user-initiated only; confirming an upload never starts one | **Implemented** | §2.1, with a test whose whole job is to say so |
| D104 | `local` reads a PDF text layer in-process and a photograph with Tesseract, and is loud when the binary is absent | **Implemented** | §2.2. Creates R33 |
| D105 | `unsupported` means the file; `failed` means the server. A job that finds no text **succeeds** | **Implemented** | §2.3 |
| D106 | A file is measured from its header **before** anything decodes it | **Implemented** | §2.4 |
| D107 | A document's OCR state is a precedence over its files', with `done` above `failed` | **Implemented** | §2.5 |
| D108 | `ocr_state` is written before enqueueing and re-read after | **Implemented** | §3.1 |
| D109 | Asking again re-submits the existing job rather than returning a row nothing will run | **Implemented** | §3.2. Made `queue.submit` public |
| D110 | OCR text is stored unencrypted, at the same protection level as the scan | **Implemented, and questioned** | §6, R34. Coherent only if the deployment encrypts at rest |
| D111 | A cloud OCR provider is absent from the map rather than stubbed | **Implemented** | Same decision as `s3` and `celery` |

**Stage 3 is complete and its acceptance gate is met**: re-running a job produces one result and
not two, a failure sets the state and keeps the file, and a hostile PDF is refused before OCR.

Stage 4 — document sharing: hashed tokens shown once, mandatory capped expiry, a view cap,
revocation, the unauthenticated resolve endpoint and its throttle — starts on your instruction.
It is **the most security-bearing stage in this module**, because it is the one feature that
deliberately gives a third party access, and **R34 above should be decided before it**: a share
that hands over a document would hand over its text too.
