# Release 1, Phase 2 — Stage 38: the rotation reaches the sealed artefact

**Status: complete.** Risk **R82**, and the gate that could not see it.

---

## 1. Scope

Stage 35 built the step that **finishes** a key rotation: a walk over
every encrypted column, re-encrypting each row the current key did not
write, with a `--check` that exits non-zero while anything is behind.
Its instructions end *"Remove the old key. Only now, and only if step 3
was silent."*

The account export is not a column. It is bytes in the store, sealed by
the same `fieldcrypt` envelope since Stage 17, with its `key_id` on
`accounts.AccountExport` rather than beside a ciphertext — so the walk
went straight past it and `--check` was silent about it.

An operator who followed every instruction exactly could therefore make
**the one object in this product that holds every document number and
every transcript at once** permanently unreadable, and be told they were
done.

---

## 2. What it took

`ARTEFACTS` is the second registry; `rotate` walks it after the columns
and returns the same `Rotated` rows, so the command's report needed no
new shape. Three states a column does not have:

| | |
|---|---|
| **the object is not in the store** | counted `missing`, not touched, and **not** pending — see §4 |
| **the object was never sealed** | an artefact written before Stage 17 is readable JSON; it is re-written sealed, which is the write every other value gets |
| **a write that fails** | replaced **at its own key**, so a failure leaves the object the old key sealed rather than a row pointing at half a file |

That last one made `put` being **atomic over a key** a requirement of the
storage Protocol rather than an accident of the one store that exists.
`LocalFileStorage` has it because it writes to a `.part` name and moves
it into place; an object store's PUT has it already. The alternative —
seal to a new key, then delete the old object — trades a recoverable
failure for an orphan nothing has a row for, which in a store nobody
sweeps is permanent.

The row's `byte_size` and `checksum_sha256` are untouched, because both
describe the **plaintext** and sealing does not change it. The figure the
owner checks their saved file against still matches, and
`test_and_then_the_export_still_downloads_with_the_old_key_gone` asserts
exactly that.

### The order of the two writes

Bytes first, then the row's key id — and the comment says why, because
both orders leave a window and only one of them is harmless. An id is a
hint `decrypt` tries first, not a requirement, so a crash between them
leaves a row naming the old key over bytes the new one sealed, which
still opens. The other order would have the row claim a key that had
sealed nothing, and that one stops opening the moment the old key goes.

The walk closes that window on its next run rather than leaving it for
the life of the row: bytes that are already current with an id that
disagrees get the id corrected.

---

## 3. The gate is what let it live

`tests/test_rotation.py` has had a registry gate since Stage 35, and it
reads the models rather than trusting a list — which is the right shape.
It asks:

> is every `*_cipher` column named in `rotation.COLUMNS`?

That is the shape all six of the things it knew about happened to have.
`AccountExport` has a **`key_id` and no cipher**, so it was invisible to
that question from the moment the export was sealed — not overlooked,
*unaskable*.

The new gate asks about the **key id**, which is the column that actually
means *a field key wrote this*:

> is every `key_id` / `*_key_id` column in our apps reached by `COLUMNS`
> or by `ARTEFACTS`?

Emptying `ARTEFACTS` — the pre-Stage-38 state — fails it with
`['accounts.AccountExport.key_id']`.

---

## 4. One judgement, stated out loud

**A missing object does not hold the rotation open.** `--check` answers
*is it safe to drop the old key?*, and an object that is already gone
cannot be made less readable by dropping anything; no rotation can bring
it back either. Counting it would leave the check failing for ever and
the operator unable to finish — which is the exact trap this command was
written to remove. It is reported loudly and excluded from `pending`.

**An unreachable store is not a missing object.** Only
`storage.file.missing` is forgiven; any other `StorageRefused` and
anything that is not one propagates and fails the command. Reporting an
outage as data loss would tell an operator the opposite of what happened
and then let them drop the key.

---

## 5. The gates

| Gate | Broken by | What it said |
|---|---|---|
| **everything a field key writes is reached** | `ARTEFACTS = ()` | *something a field key wrote that the rotation does not reach … ['accounts.AccountExport.key_id']* |
| **the export survives the rotation** | the artefact walk writing nothing | *This copy can no longer be opened. Please ask…* — R82 in the owner's own words |
| **R62 holds through a re-seal** | `sealed.seal(body)` → `body.encode()` | `StorageRefused: This file is not the kind of file it says it is` — Stage 17's magic-number check refuses it, so the rotation **cannot** write a readable export even by mistake, and `put` left nothing behind |
| **rule 1, over bytes** | — | an artefact no key opens is counted and byte-for-byte untouched; the old key still opens it |
| **the stale-id window** | — | bytes current, id disagreeing: corrected, object not rewritten |

---

## 6. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2655 passed, 22 skipped** (2645 before: 10 new) |
| `flutter` | not run — no Dart file changed |
| Migrations | none; `makemigrations --check` still clean (no model changed) |
| Line endings | LF, no doubled CR |

---

## 7. Architectural decisions

### D297 — A key's reach is a registry, and the registry is read from the models

`COLUMNS` for a ciphertext beside its key id, `ARTEFACTS` for bytes in
the store. What makes them safe is not that they are lists but that a
test reads `apps.get_models()` and fails on a key id neither reaches.

### D298 — `put` is atomic over a key

Promoted from an implementation detail to a Protocol requirement, because
the rotation now overwrites an artefact in place and the alternative
leaks an object nothing has a row for.

### D299 — A row's size and checksum describe the plaintext, through a rotation too

They already did (Stage 17). Re-sealing is the first operation that could
have broken it, and the test that would notice is the download.

### D300 — Bytes before the id

Of the two windows, the one where the row names a key that sealed nothing
is the one that loses the file.

### D301 — Already gone is not pending; unreachable is

A `--check` that can never go quiet is a rotation that can never be
finished, which is the defect Stage 35 existed to fix.

---

## 8. Findings

### A gate can be blind by construction

This is the third time in four stages that the green check was the
problem rather than the code — Stage 34's fixture called *everything*
that was not, Stage 37's comparison against a payload full of nulls, and
now a registry gate that asked about the shape its first six members
happened to share. The pattern is sharper here, though, and worth stating
on its own:

> **A gate written from the examples in front of it encodes what they
> have in common, not what the rule is.**

Six ciphers with six key ids; the gate asked about the cipher. The rule
was always *a field key wrote this*, and only the key id says so. R82 was
raised in Stage 35 as a known gap and still took three stages, because
every run of the suite in between agreed with the belief that the
registry was complete.

### The structural fix from twenty-one stages ago did its job

Breaking the re-seal so it wrote plaintext did not produce a readable
export — the store refused the bytes, because `ARTEFACT_BYTES` has no
type that means readable and `check_contents` requires the envelope's
magic number. Stage 17 wrote that *"the store refuses the plaintext, so
no caller can choose it"*, and this stage was the first new caller since.
It held without being told about.

---

## 9. Outstanding

- `ARTEFACTS` has one entry and the walk is written for one row per
  account. An install with a very large number of artefacts would read
  each object into memory once; the export's ceiling is 96 MB and the
  retention window is a day, so this is a note rather than a limit.
- The command's per-line report says *"row(s) to re-encrypt"* for an
  artefact too. Accurate (each artefact **is** one row) and slightly
  flat.
- A re-seal is not idempotent in the store's eyes: the object's bytes
  change on every rotation even though the document does not, so a
  backup system that de-duplicates by content will see a new object. No
  install has one.
- R65, R67, R71, R76 (the notify half), R81 unchanged.

---

## 10. Decision log additions

D297 — a key's reach is a registry, and the registry is read from the models.
D298 — `put` is atomic over a key.
D299 — a row's size and checksum describe the plaintext, through a rotation too.
D300 — bytes before the id.
D301 — already gone is not pending; unreachable is.

---

## 11. Risk register

### Closed

**R82** — `rotate_field_keys` re-seals the account export with the
current key, the gate reads key ids rather than ciphers so the next
sealed object cannot be forgotten, and the export still downloads with
the old key dropped — which is the assertion that says it.

### Added

None.
