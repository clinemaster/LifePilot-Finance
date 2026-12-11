# Release 1, Phase 2 — Stage 35: a key rotation you can finish

**Status: complete.** The mechanism was built in Stage 2 and documented as
the reason the design is not a one-liner. The step that finishes it did
not exist.

---

## 1. What was missing

`fieldcrypt`'s own docstring, from Stage 2:

> *"Because rotation is the whole reason this is not a one-liner. A key
> that can never be replaced is a key that will eventually have to be, in
> a hurry, over rows nobody can read. So every ciphertext records **which
> key encrypted it**, `LIFEPILOT_FIELD_KEYS` can name several, and
> re-encrypting a row is a read and a write rather than a migration with a
> flag day. … Dropping a key from the list is what makes the rows it
> encrypted unreadable, which is a thing to do deliberately after
> re-encrypting them and never by accident —
> `unreadable_with_current_keys` is how a sweep finds the rows that still
> need it."*

Every sentence of that is implemented except the last clause. There was no
sweep. `unreadable_with_current_keys` had **one caller, in a test**, for
thirty-three stages.

So rotation was a thing an operator could *start*:

| | |
|---|---|
| add a key | works — new rows take it immediately |
| re-encrypt the old rows | **nothing did this** |
| drop the old key | makes six columns unreadable, for ever |

Six columns: a document number, the text read off a scan, what somebody
said in a meeting, a reviewer's summary, each decision or action, and who
an action was given to. The only safe move available was to keep every
key for ever — which is the situation the design exists to avoid.

---

## 2. What shipped

### `lifepilot_api/rotation.py`

The walk, in the package where reads that cross features live (beside
`retention.py`, `export.py`, `quota.py`, `sweeps.py`) because it reads the
wallet and the recorder and belongs to neither.

`COLUMNS` is the registry: every encrypted column, with the model, the
cipher field, the key-id field and a plain-English description used in the
report. Two rules the walk will not break:

1. **It never writes a row it could not read.** A row no configured key
   opens is counted as `unreadable` and left byte-for-byte alone. That row
   means a key was dropped too early, and the recovery — put the key
   back — stays available only while nothing has overwritten it.
2. **One row, one save.** A run interrupted half way leaves the half it
   finished on the new key and the rest on the old one, and every row
   readable throughout. That is what makes it safe to run on a live
   server.

### `manage.py rotate_field_keys`

In `jobs/`, where `sweep_retention` and `sweep_reminders` live, for the
same reason. `--dry-run` reports and changes nothing; `--check` exits
non-zero while any row is behind, which is the gate before dropping a key
and the same shape as `backfill_ownership --check`.

The documented order, which the command's own docstring states:

```
1. add the new key FIRST in LIFEPILOT_FIELD_KEYS, keeping the old one
2. manage.py rotate_field_keys
3. manage.py rotate_field_keys --check     ← must be silent
4. remove the old key
```

### `fieldcrypt.written_by_current`

The exact question the walk has to ask, and the one the module did not
offer: *did the current key write these bytes?* Answered by decrypting
with that key alone, because — as `unreadable_with_current_keys`' own
docstring says — **a row's `key_id` can name a key that is still
configured while its bytes were written by another one.** An id is a
hint; the bytes are the fact.

The first version of the walk compared ids instead, and the tests caught
it: a row written as `k2` during one rotation and read back under a
configuration that calls the same material `k1` is on the current key, and
an id comparison says it is not.

---

## 3. The gates

| Gate | Broken by | What it said |
|---|---|---|
| **every encrypted column is in the registry** | deleting one `Column` | *an encrypted column the rotation does not know about: add it to `rotation.COLUMNS`* |
| **the registry names nothing that does not exist** | — | reads the models for both field names |
| **a new key leaves the old rows behind until it is run** | — | `--check` reports *6 row(s) were not written by the current key … Do not drop a key yet* |
| **and then the old key can be dropped** | — | with the old key gone, every column still reads |
| **a row no key can read is reported and left alone** | writing `""` for an unreadable row | *assert 6 == 0* |
| **running it twice changes nothing the second time** | — | the second pass rotates zero and counts six as current |

The registry gate is the one that matters most in a year's time: a column
missing from it is a column the rotation skips **in silence**, and the
operator drops the old key believing they are done.

---

## 4. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2643 passed, 22 skipped** (9 new) |
| `tests/test_api_reference.py` | 5 passed — the settings the code reads are all documented |
| Migrations | **none.** Rotation is a read and a write, which is the point |
| `flutter test` | not run — nothing under `mobile/` changed |
| Line endings | LF, no doubled CR |

---

## 5. Architectural decisions

### D285 — The rotation walk lives in `lifepilot_api/`, the command in `jobs/`

The rule this package already states: *a read that needs two features
goes here.* The console's half goes where the other operator-facing
sweeps are.

### D286 — The registry is a list, and a test holds it to the models

The alternative — deriving the columns from field names ending in
`_cipher` — would need no registry and would also silently pick up a
column whose key id is spelled differently, or miss one that is not
named that way. The list says what is true; the test says the list is
complete.

### D287 — A row that cannot be read is never written

The only outcome that is irreversible, and therefore the one rule with a
test of its own.

### D288 — *Did the current key write this?* is answered by decrypting

Not by comparing ids, for the reason the module had already written down
about ids and had not acted on.

---

## 6. Findings

### A docstring can describe a feature that does not exist

Stage 2 wrote four paragraphs about rotation, named the helper a sweep
would use, and shipped everything except the sweep. Every stage since read
that docstring and believed rotation worked — I did, until I grepped for
the helper's callers and found one, in a test.

**The grep worth repeating:** for every function whose docstring says what
it is *for*, who calls it?

### The key order is a convention worth testing against

My first version of the command told operators to add the new key *at the
end* of `LIFEPILOT_FIELD_KEYS`. The product's convention, stated in
`docs/BACKEND_SETUP.md` and implemented in `fieldcrypt._configured`, is
**newest first**. The tests failed in a way that made no sense until I
read the setting's own documentation — which is the cheap version of an
operator discovering it during a key compromise.

---

## 7. Outstanding

- **The sealed export is not rotated.** `AccountExport` records a
  `key_id`, but its bytes are an object in the store rather than a column,
  so re-sealing means rewriting the object. It is the shortest-lived row
  in the product — the retention policy removes it after a day — so the
  honest answer is that a rotation waits a day rather than touching it.
  **R82**, with that reasoning.
- The walk reads and writes row by row in one process. At this product's
  scale (one account, a few hundred rows) that is right; a deployment with
  a very large wallet would want batching, and would notice.
- R65, R67, R71, R75, R76 (the notify half), R77, R79, R81 unchanged.

---

## 8. Decision log additions

D285 — the rotation walk lives in `lifepilot_api/`, the command in `jobs/`.
D286 — the registry is a list, and a test holds it to the models.
D287 — a row that cannot be read is never written.
D288 — *did the current key write this?* is answered by decrypting.

---

## 9. Risk register

### Closed

**(unregistered)** — a field key could be added but never retired, because
nothing re-encrypted the rows the old key wrote. Found by grepping for the
callers of a helper whose docstring said what it was for.

### Added

| | What | Why it is not fixed here |
|---|---|---|
| **R82** | A sealed account export keeps its `key_id` and its bytes in the store, so `rotate_field_keys` does not re-seal it. A rotation that dropped the old key within a day of an export being built would leave that one object unreadable | The export is removed by the retention policy after a day, and it is a copy of data the account still holds. Re-sealing means reading the object, decrypting, re-encrypting and writing it back — a byte operation in a command that is otherwise purely about columns. Worth doing deliberately, with the store's failure modes in view |
