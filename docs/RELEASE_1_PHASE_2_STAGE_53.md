# Release 1, Phase 2 — Stage 53: bytes nothing names

**Status: complete.** Risk **R93** closed, and wider than it was written:
not only the key rotation's crash window, but every object whose row was
never written — invisible to the quota, to the whole retention policy, and
to any question anybody could ask the store.

---

## 1. How it was found

R93 was raised by Stage 49 as a small note about one crash window. Before
building anything I asked who else notices, by storing 4,102 bytes of a
scan the way a `put` does and then asking everything that might care:

| Asked | Answer |
|---|---|
| the store | **1 file, 4,102 bytes** |
| `quota.used_by(owner)` | **0 bytes** |
| every window in the retention policy | **0 rows** |
| the file, after a full `sweep()` | **still there** |
| can the Protocol enumerate? | **no** — there is no such method |

So the risk was not one crash window. **Every sweep in the policy starts
from a row**, which means an object with no row is reachable by nothing —
and the Protocol could not even be asked what it held, so it was not
findable by hand either.

The only thing that ever removed such an object was
`forget_everything_for`: account deletion, which deletes a prefix without
consulting any row. Somebody's identity document could sit in a private
store, uncounted and unfindable, for the life of the account.

### The policy's own prose had claimed this case

The `orphan_uploads` window said:

> *"A ticket issued and never used. The bytes may be there with no row
> that admits to them, **which is the one kind of stored file nothing else
> can ever find**."*

The second sentence is true and the sweep under it starts from
`DocumentFile.objects.filter(upload_state=...)`. A key with **no row** was
never in its reach. That text has been corrected to say what it does.

---

## 2. What was built

| | |
|---|---|
| `storage.Held` + `StorageProvider.holdings(owner_id)` | the store can be asked what it holds |
| `uploads.named_keys()` | every key any table in the product names |
| `retention._orphan_objects` + the eighth window | the sweep, 24 hours |
| `retention.overdue()` | now reads `files` as well as `rows` |

`holdings` yields `Held(key, byte_size, written_at)` — an iterator because
a bucket is not a list that fits in a worker, and `written_at` because the
only safe way to tell an orphan from a write that is a millisecond from
its row is how old it is. The key it yields is one `delete` accepts.

---

## 3. The dangerous one

This is the only sweep in the file that decides what to delete by **not**
finding something. Every other reads a row that says *delete me*; a
mistake there leaves rows behind. A mistake here deletes somebody's
scans a day after they arrive.

Three properties make it safe, each with a test that fails when broken:

1. **The spared set comes from the registries.** `uploads.named_keys()`
   reads `TICKETED` and `NEVER_TICKETED` rather than a list of its own.
   Stage 41's gate already fails the build on a `storage_key` column
   neither registry names; this stage adds the other direction — a row in
   **every** registered table, whose key must appear in the set. Between
   them: every column registered, every registered table read.
2. **Across accounts and across soft deletion.** `across_accounts` is a
   plain manager, so a deleted-but-not-purged recording still names its
   key. Had this sweep taken those bytes first, `soft_deleted` would later
   find a row whose object is gone — and the owner, inside the month they
   have to change their mind, could not get it back.
3. **The window is not optional.** `put` returns before its row is
   written, so there is always a moment in which a perfectly good upload
   has no row.

A staging file (`<name>.part`, which is how `put` is made atomic) is not
an object and `holdings` leaves it out: no key names it, `delete` cannot
remove it, and reporting one would describe a write in flight as an
orphan.

---

## 4. The gates

Eight, each verified by reverting the fix it holds.

| Gate | Broken by | What it said |
|---|---|---|
| **an object a row names is never swept** | the `key in named` check removed | *a key a row names was deleted* |
| **a soft-deleted row's bytes are not an orphan** | the same | its object was taken before its row |
| **a young object is never an orphan** | the window check removed | the live upload was swept |
| **every registered table is read** | a label changed in `TICKETED` | the registry and the test's rows disagree |
| **…** | `named_keys` reading one registry | *meetings.Recording is registered and not read* |
| **a staging file is not an object** | `.part` included in `holdings` | the sweep removed a write in progress |
| **the deployment check sees them** | `overdue` reading only `rows` | `orphan_objects` absent from the report |
| **a dry run removes nothing** | the `dry_run` guard removed | the file was gone |
| **the sweep is wired into the policy** | the `_SWEEPS` entry removed | nothing swept the orphan |

Plus `a window of zero keeps them`, which is W2's rule for the newest and
least reversible sweep.

### A gate from twelve stages ago caught the new setting

`tests/test_api_reference.py::test_every_setting_the_code_reads_is_documented`
failed on `LIFEPILOT_RETAIN_ORPHAN_OBJECT_HOURS`: a window an operator can
set and `BACKEND_SETUP.md` did not mention. Documented now, including that
zero keeps them for ever like every other window here — which is exactly
the thing somebody would need to know and would not guess.

### And a mistake worth recording

My first version of these tests added a fixture called `store` — and this
file already had one, yielding the storage module. Mine replaced it for
**five existing tests**, which failed with *'APIClient' object has no
attribute 'provider'*.

> **A fixture name is shared namespace**, as much as a function name is.
> The failure was loud this time; a fixture that shadowed one with a
> compatible shape would simply have changed what five tests were
> testing.

---

## 5. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2725 passed, 22 skipped** (2715 before: 10 new) |
| `pytest`, first attempt | 2724 passed, **1 failed** — the settings-documentation gate, below |
| `flutter` | not run — no Dart changed |
| Migrations | none |
| Both languages | no new refusal |
| Line endings | LF, no doubled CR |

---

## 6. Architectural decisions

### D350 — A store must be able to say what it holds

Five verbs that all start from a key, and none that enumerates, is a store
whose contents can only be known through the database. The two can
disagree, and the direction that has no reader is the one that
accumulates.

### D351 — A sweep that deletes by absence reads one registry

Not a list of tables of its own. The registry is already held complete by
a gate, and a second list is a second thing to forget.

### D352 — An object younger than the window is never an orphan

Because `put` returns before its row exists. The window is the only thing
separating an abandoned object from a healthy one mid-flight.

---

## 7. Findings

### "Nothing else can ever find it" was a true sentence under the wrong sweep

The prose that described this gap most precisely was sitting in the policy
as the justification for a different window. It is the third stage running
where the defect was already written down — Stage 48's *"the worst of
both"*, Stage 49's version digit, and now this — and the pattern is
specific enough to use: **when a comment explains why something would be
bad, check that the thing it names is the thing being prevented.**

### The quota was lying in the owner's favour, which is still lying

`quota.used_by` sums rows, so orphaned bytes are free. That is pleasant
for the account and wrong for the figure, and the same arithmetic is what
`GET /account/` shows. R51 (Stage 14) was the same shape — a figure that
counted one feature's bytes and called it the total.

---

## 8. Outstanding

- **A stale staging file is still a leak.** A killed `put` can leave
  `<name>.part` behind, and nothing removes it: no key names it, so
  `delete` cannot, and `holdings` deliberately does not report it. Bounded
  at one file per killed write, and it belongs to the local provider
  rather than to the policy — an object store has no such artefact.
- The sweep lists **every account's** prefix on every run. One `listSync`
  per account is nothing locally and is a paid API call per thousand
  objects on S3, which is worth knowing before that provider is written.
- `quota` still counts rows, so an orphan inside its window is not
  charged. Correct, and worth stating: the figure is a day out of date in
  the owner's favour at worst.
- R65, R67, R71, R76 (the notify half), R81, R92 unchanged.

---

## 9. Decision log additions

D350 — a store must be able to say what it holds.
D351 — a sweep that deletes by absence reads one registry.
D352 — an object younger than the window is never an orphan.

---

## 10. Risk register

### Closed

**R93** — bytes with no row are now found, counted in a report, and
removed after a day, by a sweep whose spared set is the registry the build
already holds complete. Wider than the entry: it covered the rotation's
crash window, and the defect was every writer's.

### Added

Nothing. The staging-file leak in §8 is noted there rather than raised: it
is one file per killed process, in one provider, and the fix belongs with
that provider.
