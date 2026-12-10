# Release 1, Phase 2 — Stage 15: what a meeting says

**Status: complete.** One risk, carried for six stages, closed.

> **The transcript was stored in the clear** — every word anybody in the
> room happened to say, including the things they would not have written
> down.

That is **R49**. `CLAUDE.md` has said it plainly since Stage 9: *"a
transcript is stored in the clear, by the same argument as a note's body —
and that is a bigger exposure than a note."*

The argument was wrong, and that is the interesting part of this stage.

---

## 1. Why the argument was wrong

A note's body is readable on purpose (**D128**): the directive asks for
search, a database cannot search what it cannot read, and a server that
could search encrypted notes would be one that decrypts every note to
answer a query. That is a real trade and the notepad makes it knowingly.

**Nothing searches a transcript.** `docs/MEETINGS.md` §8 says so, twice:
the server searches titles only, and the app does not search transcripts
either. The decision was taken in Stage 9 and documented as deliberate.

So the thing that justified plaintext in one module had no counterpart in
the other, and the sentence in `CLAUDE.md` was carrying a comparison that
did not hold. Six stages of *by the same argument as a note's body* was
six stages of inherited reasoning nobody re-derived.

---

## 2. What changed

Four columns hold what was said or concluded, and all four are encrypted
with the envelope a document number has used since Stage 2:

| What | Column | Was |
|---|---|---|
| Every segment of the transcript | `TranscriptSegment.text_cipher` | `text` |
| The reviewer's own summary | `Minutes.body_cipher` | `body` |
| Every extracted statement | `MinutesItem.text_cipher` | `text` |
| Every responsible name | `MinutesItem.responsible_cipher` | `responsible_name` |

The plaintext columns stay, empty, because Rule 4 does not drop a column —
and because they are the fallback that makes the change additive.

---

## 3. The acceptance gate

| Gate | Where it is held |
|---|---|
| **The text is not in the database** | `tests/test_meeting_privacy.py` asserts against the **raw column**, not the API. An endpoint that decrypts correctly proves nothing about what somebody holding the database file can read |
| **It reads back exactly** | Including a minutes body's layout, which Stage 10 made a point of keeping — see §5 for what that caught |
| **A server with no key keeps nothing** | The transcription job fails with `meetings.transcript.unstorable`, worded in both languages. The third time this product has given that answer |
| **Every text column is classified** | The gate, and **the test that would have caught R49 in Stage 9**: it walks the `meetings` models for text columns and fails on one that is neither encrypted nor named with a reason |
| **An old row still reads** | The fallback, asserted by putting a row back the way Stage 9 wrote it. Without this the release would have made every existing transcript unreadable — a worse failure than the one it fixes |
| **The old rows can be migrated** | `manage.py encrypt_meeting_text`, with `--dry-run` and a `--check` that fails a deployment while plaintext is left |

---

## 4. Files

| File | What |
|---|---|
| `backend/meetings/encrypted.py` | **new**, 142 lines — the one place that decides when a transcript is decrypted. Four named readers, because each field is a different kind of sensitive |
| `backend/meetings/models.py` | eight cipher/key columns; the plaintext four become `blank=True` |
| `backend/meetings/migrations/0003_encrypted_text.py` | **new**, additive |
| `backend/meetings/transcribe.py` | segments are sealed before `bulk_create`, and a missing key fails the job |
| `backend/meetings/draft.py` | the body, the statements and the names are sealed; the drafter reads segments through `encrypted.said` |
| `backend/api/recordings.py` | the segment payload and the segment edit |
| `backend/api/minutes_views.py` | six sites: two payloads, the citation, two edits, the note the approval writes, and the export |
| `backend/lifepilot_api/fieldcrypt.py` | `encrypt(..., normalise=False)` — see §5 |
| `backend/meetings/management/commands/encrypt_meeting_text.py` | **new**, 174 lines |
| `src/lifepilot/refusals.py` | `meetings.transcript.unstorable`, both languages |
| `tests/test_meeting_privacy.py` | **new**, 581 lines, 17 tests |
| `tests/test_api_minutes.py`, `tests/test_api_recordings.py` | their store fixtures configure a field key, as the wallet's have since Stage 2 |
| `tests/test_minutes.py` | `encrypted.py` classified in the framework-free walk — see §6 |
| `CLAUDE.md`, `docs/{MEETINGS,NOTES,BACKEND_SETUP}.md` | the rule, the command, and the one place it leaks on purpose |

---

## 5. Findings

### A security primitive was reformatting a document

`fieldcrypt.encrypt` did `str(value).strip()`. Correct for what it was
written for — nobody means a different licence by typing a space after it
— and wrong for a **minutes body**, where Stage 10 deliberately keeps the
layout exactly as typed and has a test named
`test_the_bodys_layout_is_kept_exactly` to say so.

That test failed, which is the system working: a stage five releases ago
left behind the assertion that caught this one. `encrypt` now takes
`normalise`, defaulting to the behaviour the wallet has always had, and
the meetings caller passes `False` with the reason written at the call
site.

**A value and a document are different things**, and a module that
encrypts both has to be told which it is holding.

### The transcript test helper was accepting failures

`POST /transcribe/` answers **202** whether or not the job it queues
succeeds — the failure lives on the job row, which is the whole design of
the queue. So a helper that only checked the status handed back a
recording with no transcript, and the real assertion failed three calls
later with `KeyError: 'minutes'`.

It now asserts the transcript exists. Worth recording because the same
shape is in other suites: *the request succeeded* and *the work succeeded*
are different claims in this product by design.

### Every meetings test needed a key it never needed before

Expected, and it is the behaviour change: `LIFEPILOT_FIELD_KEYS` was
required for the wallet from Stage 2 and is required for Module C from
this one. A deployment with no key can no longer transcribe — which is
the point, and is why it is in `BACKEND_SETUP.md` rather than only here.

### Two edits wrote a cipher nobody saved

`save(update_fields=["text", "is_edited"])`. The cipher columns were set
on the instance and left out of the list, so the edit answered **200**,
persisted an empty plaintext column, and lost the correction. Twice — once
on a segment and once on a minutes item, because I made the same mistake
in both places and only the second one had a test that noticed.

`update_fields` is an optimisation that silently narrows a write, and
adding a column to a model means finding every list that should now
mention it. There is no check for that, which is worth knowing: the thing
that caught it was `tests/test_isolation.py` asserting that a corrected
segment reads back as corrected.

### A missing key was a 500, not a refusal

The three edit endpoints called `encrypted.write` outside any `try`, so a
server with no field key answered **500** where the wallet answers with a
worded sentence. Found by the isolation suite, which configures no key
because it is about scoping.

Now a **503** with `meetings.transcript.unstorable` — the same code the
job fails with, because it is the same incapacity — and the fixtures that
edit configure a key, which is also what a real deployment does.

### The approved note is the honest limit of this stage

Approving minutes writes them into the Notepad (**D167**), and a note's
body is readable so it can be searched. So an approved set exists twice:
encrypted in `meetings`, in the clear in `notes`.

That is not an oversight and it is not fixable inside this stage. The
choice is **encrypt note bodies and lose search** or **accept that
approving minutes files a readable copy**, and the second is at least a
user action with a visible consequence — the approval sheet says the
minutes will be saved to notes.

It is **R66**, and it is a decision for the user rather than a defect for
me to resolve quietly. §7 says what I would do.

---

## 6. Architectural decisions

### D211 — What a meeting says is encrypted at rest

Four columns, one envelope, the wallet's. The argument that kept them
readable was a comparison to notes that did not hold (§1).

### D212 — One module decides when a transcript is decrypted

`meetings/encrypted.py`, with four named readers rather than one generic
`text_of(row, field)`: the call sites read better for it, and *what was
said*, *what a reviewer concluded*, *what the engine extracted* and *whose
name is on an action* are four different kinds of sensitive.

Nothing reads `segment.text` directly any more, and a reviewer can check
that by grepping for the column name.

### D213 — `encrypted.py` is listed as framework-touching, though it looks clean

`tests/test_minutes.py` walks `backend/meetings/*.py` and asserts the rule
modules import no Django. `encrypted.py` passes that textually — it
imports `lifepilot_api.fieldcrypt` — and `fieldcrypt` reads a Django
setting for the keys.

So it is listed with `models.py`, `transcribe.py` and `draft.py` as a
module that may touch the framework. **A check something passes on a
technicality is worse than one it fails**, because the next reader trusts
it.

### D214 — A server with no key keeps no transcript

The job fails, worded. Not a plaintext fallback, and not a silent skip:
the same answer the document-number and OCR paths give, which makes it
three for three rather than a special case.

### D215 — The plaintext columns stay, and a command empties them

Rule 4 does not drop a column, and the fallback is what makes the
migration additive. The cost is that an **unmigrated database looks and
behaves exactly like a migrated one** — every reader falls back silently —
so `encrypt_meeting_text --check` exists to make the difference visible to
a deployment. Without it, Stage 15 stops the exposure growing and never
closes it.

### D216 — `encrypt` learned the difference between a value and a document

§5. `normalise=True` by default, so every existing caller is unchanged.

---

## 7. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2,557 passing**, 22 skipped (17 of them this stage) |
| `flutter analyze` / `flutter test` | **unchanged** — the app sees the same payloads it always did, which is the point of encrypting at rest rather than end to end |
| Migrations | one, additive. On SQLite Django rebuilds the two tables per added column (its strategy for a `NOT NULL` blob), which is correct and slow on a large install; on PostgreSQL it is eight `ADD COLUMN`s |
| Both languages | one new refusal, in both |

---

## 8. Outstanding

- **R66** — an approved set of minutes is copied into a note in the clear.
  **My recommendation:** leave notes readable and say so in the approval
  sheet, because search is the notepad's reason to exist and a user who
  files a copy somewhere searchable has chosen that. Changing it means
  choosing between the two, and that is a product decision.
- **End-to-end encryption is still absent**, and this stage does not move
  toward it: the server decrypts to serve, and must, because the drafting
  provider reads the whole transcript. R5 and R13 are where that lives.
- **The export** contains transcripts in the clear, deliberately — it is
  the owner's own copy of their own data (D200), warned about in its own
  header, and removed within a day (R62).
- **`character_count` is still in the clear**, like the wallet's. A length
  identifies nobody, and a caller asking *is there a transcript, and how
  long* should not need a key.
- The **audio itself** is not encrypted at rest. That is the storage
  layer's question rather than a column's, named in `docs/STORAGE.md` as a
  launch requirement for the deployment to answer.

---

## 9. Decision log additions

D211 — what a meeting says is encrypted at rest.
D212 — one module decides when a transcript is decrypted.
D213 — `encrypted.py` is listed as framework-touching, though it looks clean.
D214 — a server with no key keeps no transcript.
D215 — the plaintext columns stay, and a command empties them.
D216 — `encrypt` learned the difference between a value and a document.

---

## 10. Risk register

### Closed

**R49** — the transcript, the minutes, the extracted statements and the
responsible names are encrypted at rest, and a walk over the models fails
on a text column nobody has classified.

### Added

| | What | Why it is not fixed here |
|---|---|---|
| **R66** | An approved set of minutes is copied into a note, whose body is in the clear so it can be searched | The two choices are *encrypt notes and lose search* or *accept a readable copy of an approved document*. A product decision, with my recommendation in §8 |
