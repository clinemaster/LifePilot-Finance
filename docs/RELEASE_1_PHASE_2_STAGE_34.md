# Release 1, Phase 2 — Stage 34: an account that had written up a meeting could not leave

**Status: complete.** One character of a model field, twenty-four stages
old, and it broke the two most consequential operations in the product.

---

## 1. What was wrong

```
django.db.models.deletion.ProtectedError:
  Cannot delete some instances of model 'Recording' because they are
  referenced through protected foreign keys: 'Transcript.recording'.
  {<MinutesItem: decision #1>}
```

`MinutesItem.source_segment` has been `on_delete=PROTECT` since Stage 10,
to hold the rule the minutes rest on: *every extracted item points at the
segment it came from, and a citation may not end up pointing at nothing.*

Django's `PROTECT` raises **even when the citing row is itself being
deleted in the same operation**. Deleting a recording cascades to its
transcript, the transcript's segments, the minutes and the items — so the
items were on their way out, and `PROTECT` refused anyway. That is
precisely the case `RESTRICT` exists for, and it is the one the field's
own docstring always described.

### Two things it stopped

| | |
|---|---|
| **An account could not be deleted** | `retention.purge_account` raised, so anybody who had ever drafted minutes could not leave. Strategy §7's whole point, and Stage 13's *"leaving is built"*, were false for that account |
| **The retention sweep died** | `sweep_retention` raised on the first soft-deleted recording with minutes — and with it went the orphan uploads, the share expiry, the finished jobs and the audit window **for every account on the server**, every night |

The second is the worse one. `DELETE /api/v1/recordings/{id}` is a soft
delete, so a user saw their meeting disappear and nothing failed; the
crash waited a month for the sweep, in a timer nobody watches, and took
the product's whole data lifecycle with it.

---

## 2. The fix

`on_delete=models.RESTRICT`, and `meetings/0005_citation_restrict`.

`RESTRICT` means *not while it is cited, **unless** the citation is going
too*. Stage 10's rule survives intact — a segment deleted on its own,
with an item pointing at it, is still refused, which
`tests/test_api_minutes.py` asserts as it always did (the exception class
changed from `ProtectedError` to `RestrictedError`, and that test now
explains the difference).

**The migration's SQL is `-- (no-op)`.** `on_delete` is Python-level, so
nothing in the schema moves: no drop, no type change, no rename, which is
architectural rule 4 satisfied by construction rather than by care.

---

## 3. Why nothing caught it

There was a purge test. `tests/test_isolation.py::test_purging_one_account_leaves_the_other_untouched`
builds *"one of each row"* for two accounts and purges one of them — and
it passed, because it builds its rows **through the API**, and the API
cannot draft minutes without a transcript, which needs a transcription
provider.

So the three tables that mattered were never in *"one of each"*. The test
was right about what it tested and silent about what it did not, which is
the same sentence as Stage 32's green sweep and Stage 28's absent mock.

### The gate

`tests/test_purge_coverage.py`, and it is the shape this project keeps
arriving at: walk the closed list, fail on the member nobody handled.

| | |
|---|---|
| **one row in every table of ours** | all seventeen models in `accounts`, `audit`, `jobs`, `wallet`, `notes`, `meetings` — through the API where it reaches, through the ORM where it does not |
| **and then none** | `apps.get_models()` after the purge, failing on anything with rows left, with a `KEPT` table for a deliberate survivor (empty) |
| **the vacuity half** | every table must be **occupied before** the purge, with a `NOT_BUILT` table for anything unreachable (empty) — because *no rows afterwards* also passes if nothing was ever created |
| **the rule still holds** | a cited segment deleted on its own is still refused |

Plus two in `tests/test_retention.py`: a soft-deleted meeting with
minutes **is** swept, and a live one is left alone.

Verified by putting `PROTECT` back: the purge gate fails with the
`ProtectedError` above, and so does the sweep test.

---

## 4. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2634 passed, 22 skipped** |
| `tests/test_migrations.py` | 38 passed — including *the ORM has no migration waiting to be written* (Stage 16) and the upgrade from the previous version's database |
| `sqlmigrate meetings 0005` | `-- (no-op)` |
| `flutter test` | not run — nothing under `mobile/` changed |
| Migrations | one, additive by rule 4's definition and empty in SQL |
| Line endings | LF, no doubled CR |

---

## 5. Architectural decisions

### D282 — A citation is `RESTRICT`, not `PROTECT`

The rule is *a citation may not end up pointing at nothing*, not *a
segment is immortal*. `RESTRICT` is that rule; `PROTECT` is that rule
plus an accident.

### D283 — Deletion completeness is a gate over the model list

The purge deletes parents and trusts the cascades, which is right — the
alternative is a second copy of the schema. What makes it safe is a test
that walks `apps.get_models()` rather than a list somebody maintains.

### D284 — A fixture called *everything* has to mean it

"One of each row" meant one of each *endpoint*. The gate's fixture
reaches past the API where it has to, because what is being tested is
the schema, not the surface.

---

## 6. Findings

### The worst defects are the ones with no user-facing symptom

A soft delete succeeded, the screen updated, nothing failed. The failure
was a month later in a timer, in a function that had already been
described in `CLAUDE.md` as *the most destructive code in the
repository* — and the destruction it was asked for would simply not
happen, for every account, after one account recorded one meeting and
pressed *Draft the minutes*.

### `PROTECT` versus `RESTRICT` is not a style choice

Django added `RESTRICT` in 3.0 for exactly this distinction and the docs
say so in one sentence. Stage 10 reached for the better-known name,
documented the behaviour it wanted, and got a different one — and every
test written afterwards asserted the behaviour on a *segment*, never on
the recording above it.

### Three stages, one shape

Stage 32 (a green sweep over seeded data), Stage 33 (a register that
undercounted), Stage 34 (a fixture called *everything* that was not). All
three were a check that was correct about what it measured and silent
about the rest, and all three were closed by walking a closed list.

---

## 7. Outstanding

- The gate purges **one** account. The cross-account purge test still
  covers *one leaves, one stays*, and the two together are what make the
  deletion safe; a future model with no owner and no cascade could still
  be shared between accounts in a way neither test would notice.
- R65, R67, R71, R75, R76 (the notify half), R77, R79, R81 unchanged.

---

## 8. Decision log additions

D282 — a citation is `RESTRICT`, not `PROTECT`.
D283 — deletion completeness is a gate over the model list.
D284 — a fixture called *everything* has to mean it.

---

## 9. Risk register

### Closed

**(unregistered)** — an account that had drafted minutes could not be
deleted, and the retention sweep died on the first soft-deleted recording
with minutes. Found by reading the schema's `on_delete` settings looking
for something else.

### Added

None.
