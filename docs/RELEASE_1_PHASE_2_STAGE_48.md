# Release 1, Phase 2 — Stage 48: a ceiling reasoned about in a comment and enforced nowhere

**Status: complete.** Risk **R91** raised, its defect fixed. The comment
beside the ceiling had already named the failure it did not prevent.

---

## 1. How it was found

The quota counts bytes in the **store**. The export's ceiling is on the
**whole document**. Nothing governs the text in between — a note body is
capped at 50,000 characters with **no cap on how many notes**, and a
transaction row has no cap at all. So I measured what an export weighs.

| | |
|---|---|
| an account with nothing in it | 2,198 bytes |
| one transaction | **574 bytes** |
| one note at `MAX_BODY_CHARACTERS` | **51,512 bytes** |
| the sealed ceiling | 96 MB |

Which puts the ceiling at about **110,000 transactions** — and sent me
to the comment that chose it:

> *"Ten thousand transactions with their descriptions is a few megabytes
> of JSON, and 64 MB left room for an account with a decade of records
> and a wallet full of OCR text. Sealing adds base64 … so the ceiling on
> the stored object is 96 MB for the same 64 MB of account. **The export
> would otherwise build successfully and be refused on the way into the
> store, which is the worst of both.**"*

Two things are wrong with that, and the author had written both of them
down themselves.

---

## 2. The defect

**Nothing enforced the 64 MB.** The sealed ceiling is checked by
`store.put`, which is the last thing the job does — so a large account
read every row, built the document, rendered it, sealed it, and was then
refused. Three copies of up to 70 MB in a worker's memory, several
seconds of database reads, and a sentence worded for an upload at the
end of it: *"A file may be at most 96 MB."* The person did not choose a
file and cannot make one smaller.

That is precisely "the worst of both", named in the comment that was
meant to avoid it. The 96 MB was chosen *so that* a 64 MB document would
fit; the 64 MB was never written down as a number, so nothing could
check it.

**And the claim was wrong.** "A decade of records" at a thousand
transactions a month is 120,000 rows — about 69 MB at the measured cost,
which does not fit. The comment's own example was over the line.

---

## 3. The fix

`ARTEFACT_PLAINTEXT_BYTES = 64 MB` now exists beside `ARTEFACT_BYTES`,
and `export_job` checks it the moment the document is rendered — the
first point the answer is known and the last before sealing makes a
second copy and `BytesIO` a third. The refusal is
`account.export.too_large`, worded in both languages about the
**account's records** rather than about a file, and final: asking again
cannot make the account smaller.

What that buys, concretely: the store is never asked, the previous day's
copy survives (the property Stage 17 holds for a server with no keys),
and the failure arrives in milliseconds instead of after the work.

What it does not buy: the copy. A large account still cannot export, and
that is R91.

---

## 4. The relation, held two ways

Three numbers in two modules, with nothing holding them together:

```
574 bytes            what a row costs          (measured)
64 MB                what a document may weigh (ARTEFACT_PLAINTEXT_BYTES)
96 MB                what the object may weigh (ARTEFACT_BYTES)
```

- **The ratio**: `96 MB ≥ 64 MB × 4/3`, because a Fernet token is about
  four thirds of what went in. Raising one without the other rebuilds
  the exact failure this stage removed, so the arithmetic the Stage 17
  comment did by hand is now a test.
- **The coverage**: the test **re-measures** the per-row cost on every
  run by building two exports and taking the difference, then asserts
  the ceiling holds at least the hundred thousand rows its comment
  claims. The row format may change; the claim may not quietly stop
  being true.

That second one is the shape Stages 43 and 45 settled on, and this is
the third time it has caught a number and a sentence drifting apart.

---

## 5. The gates

| Gate | Broken by | What it said |
|---|---|---|
| **a copy too large is refused before sealing** | the check removed | *assert '' == 'account.export.too_large'* |
| **nothing is sealed or stored when it is refused** | the same | *the store was asked for something* |
| **a previous copy survives a refusal** | the same | *the previous copy was taken away* |
| **the sealed ceiling holds a full document** | plaintext raised to 90 MB | *94371840 bytes of document seals to about 125829120, and the object ceiling is 100663296 — so a document inside its own limit would be refused by the store* |
| **the ceiling covers the records it claims** | — | re-measures per-row cost against the documented hundred thousand |
| **the sentence is in both languages** | — | and carries the number |

### And a gate from eight stages ago caught me

`tests/test_jobs.py::test_every_job_failure_is_classified` (Stage 18)
failed on my new raise site: *"a job failure nobody has said is worth
retrying or not"*. It is classified now, as **final**, with the reason —
another attempt is a second read of every row for the same answer, and a
human retry stays allowed for when the ceiling moves. That gate has now
caught three stages' work, which is the whole argument for writing the
table instead of the comment.

---

## 6. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2689 passed, 22 skipped** (2683 before: 6 new) |
| `flutter` | not run — no Dart file changed |
| Migrations | none |
| Both languages | one new refusal, with its number |
| Line endings | LF, no doubled CR |

---

## 7. Architectural decisions

### D335 — A ceiling that is reasoned about is written down as a number

The 64 MB existed in prose for thirty-one stages and could not be
checked. Prose cannot fail.

### D336 — A refusal is worded for the person who receives it

`storage.file.too_large` is true and useless to somebody who did not
choose a file. An export's refusal talks about their records.

### D337 — The check happens at the first moment the answer is known

Which here is also the last moment before the copies, so the earliest
honest refusal is the cheapest one.

---

## 8. Findings

### The comment knew

This is the second stage running where the defect was described, in
advance and accurately, in the comment attached to the thing that had
it. Stage 45's transcription timeout said *"twenty minutes … assumes a
machine with some acceleration"*. This one said *"the worst of both"*.
Both were careful, honest notes by somebody who had understood the
problem — and neither could fail.

> **A comment that states a consequence is a test that has not been
> written.**

Worth being concrete about what that implies: when a docstring in this
codebase explains why a number is safe, that explanation is the
specification for a gate, and the absence of the gate is the finding.

### Two unbounded inputs and one bounded output

The quota governs the store. Nothing governs note bodies or transaction
rows, and the export has to carry all of them in one object. A ceiling
is the wrong instrument for that — it refuses the person whose data it
is — which is why R91 is about the shape of the copy rather than about
the number.

---

## 9. Outstanding

- **R91.** A copy that does not have to fit in one object: streaming the
  document to the store, or a copy per year. Sealing is one Fernet
  envelope over the whole blob, so either changes the artefact format and
  `GET /account/export/{token}/` with it. That is its own stage and it
  is the one that keeps strategy §7's promise for everybody.
- The three copies in memory are reduced by one on the refusal path and
  unchanged on the success path. A 60 MB export still peaks at about
  180 MB in a worker.
- `storage.check_size` cannot be used for artefact types at all: it
  reads `MAX_BYTES` directly, and an artefact type is in
  `ARTEFACT_BYTES`. Harmless today because nothing calls it that way,
  and worth knowing before somebody tries.
- R65, R67, R71, R76 (the notify half), R81, R83's second half, R87, R90
  unchanged.

---

## 10. Decision log additions

D335 — a ceiling that is reasoned about is written down as a number.
D336 — a refusal is worded for the person who receives it.
D337 — the check happens at the first moment the answer is known.

---

## 11. Risk register

### Closed

Nothing closed outright. The **defect** R91 describes is fixed: a copy
too large to hold is refused in milliseconds, with a sentence about the
account's records, before anything is sealed or stored, and without
taking away the copy from the day before.

### Added

**R91** — an account can hold more than one copy can carry, and the
things that fill it are not charged for. The ceiling refuses the person
whose data it is. The answer is a copy that does not have to fit in one
object.
