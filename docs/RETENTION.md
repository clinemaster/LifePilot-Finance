# Retention

What LifePilot keeps, for how long, and what removes it.

Phase 2 Stage 12, answering warning **W2** from
`RELEASE_1_PHASE_2_INSPECTION.md`: *"forever" is a choice, not a default* —
for data that includes addresses.

Until this stage every table in the product grew and nothing shrank. A row
somebody deleted was hidden rather than gone; an upload abandoned between
the ticket and the confirmation left bytes on disk with no row that
admitted to them; an expired share link kept the record of whoever had
opened it; and the audit trail, the one table that holds addresses on
purpose, had no end at all.

Strategy §7 promises deletion. **A retained row is a deletion that did not
happen.**

---

## 1. The policy

| What | Kept for | Setting | Why that long |
|---|---|---|---|
| An abandoned upload | **24 hours** | `LIFEPILOT_RETAIN_ORPHAN_HOURS` | A ticket issued and never used, found by its **row**. Long enough for a client that lost its connection to come back and finish; short enough that bytes nothing can reach do not accumulate |
| **Bytes nothing names** | **24 hours** | `LIFEPILOT_RETAIN_ORPHAN_OBJECT_HOURS` | An object in the store that no row mentions at all — a crash between `store.put` and the row that was going to name it. The row above sweeps a **ticket**; this is the case with no row to start from, which until Phase 2 Stage 53 nothing could find and nothing counted. Same window as the ticket's, and for the same reason: a killed process gets a day to come back |
| Anything soft-deleted | **30 days** | `LIFEPILOT_RETAIN_DELETED_DAYS` | Deleted means deleted, after a month in which somebody who deleted the wrong thing can say so |
| An expired or revoked share | **7 days** | `LIFEPILOT_RETAIN_SHARE_DAYS` | A dead link is already refused on resolution. The row outlives it only so the owner can see that it existed |
| A finished job | **30 days** | `LIFEPILOT_RETAIN_JOB_DAYS` | One row per slow thing. A succeeded job is of no interest once its result is on screen |
| An exported copy | **24 hours** | `LIFEPILOT_RETAIN_EXPORT_HOURS` | A copy of an entire account — every transcript, and the full text of every scan. Sealed in the store since Stage 17 and still the shortest window here: the envelope reduces what a stolen object is worth, and it does not make keeping one for a month a good idea |
| A deletion request | **14 days** | `LIFEPILOT_RETAIN_DELETION_DAYS` | The grace period after somebody asks to be deleted. The account keeps working throughout, so this is how long they have to change their mind — not how long their data survives them |
| An audit entry | **400 days** | `LIFEPILOT_RETAIN_AUDIT_DAYS` | Thirteen months: a full year of *who opened my passport*, plus a month to notice. This is the table W2 is about |

All seven are hours internally, days at the edge, and every one is a
setting because a deployment's answer is not this repository's to give.

**A window of zero means *keep*, not *delete now*.** The ambiguity is
removed deliberately and loudly, because one reading is a deployment
opting out and the other is data loss. Any window at or below zero
disables its sweep, and the report says `disabled`.

---

## 2. What runs it

```bash
python manage.py sweep_retention             # purge, and report
python manage.py sweep_retention --dry-run   # report, purge nothing
python manage.py sweep_retention --policy    # print the windows and exit
python manage.py sweep_retention --check     # fail if the policy is not in force
```

Meant for a daily timer:

```cron
30 3 * * *  cd /srv/lifepilot/backend && python manage.py sweep_retention
```

**Nothing runs it automatically.** No endpoint, no job, no app event. The
same argument as the expensive AI operations: a destructive sweep that
runs because somebody opened the app is a sweep nobody chose. It is also
the most destructive code in the repository, which is an argument for the
entry point being a person at a shell.

**Start with `--dry-run`.** The first run on a database that has never
been swept is the one that removes a year of accumulated rows. The dry run
reports exactly what the real one would touch and touches nothing.

`--check` is the deployment gate, added in Stage 13 for risk **R59**: the
policy is only enforced while somebody runs the timer, and an installation
that never added the cron line keeps everything forever with nothing
anywhere to say so. It asks *what should already be gone and is not*,
allows two days of slack so a deployment whose timer ran last night
passes, and exits non-zero with the counts otherwise. It writes nothing.

The same shape as `backfill_ownership --check`, which is the precedent: a
deployment whose data work never ran should fail the deploy rather than
look fine.

---

## 3. Where it lives, and why there

`backend/lifepilot_api/retention.py` — beside `sweeps.py`, for the same
reason. It reads `wallet`, `notes`, `meetings`, `jobs` and `audit`, so it
cannot live in any one of them; it is not HTTP, so it does not belong in
`api`; and the engine cannot see Django's tables at all (Rule 3).

A policy about what the product keeps is also one thing rather than five,
and somebody should be able to read all of it on one screen. `windows()`
is that screen.

---

## 4. Three properties it holds

**Bytes before rows, always.** A row is the only record of its storage
key: delete the row first and the object behind it can never be found
again. So the sweep deletes the stored object, then the row. The failure
mode of this order is a key with no bytes, which every reader of a file
already survives; the failure mode of the other order is a disk that only
grows.

**A store that cannot delete does not stop the sweep.** One unreachable
object would otherwise keep a year of rows alive. The row stays, the next
run tries again, and the report counts the row but not the file.

**Idempotent.** A second run finds nothing, because everything it touches
it removes.

---

## 5. What it does *not* remove

- **A live record.** Every soft-delete query filters on `deleted_at`, and
  `tests/test_retention.py` asserts the neighbour of every purged row is
  untouched.
- **A stored file, however old.** Age is not the test; `upload_state` is.
  A confirmed scan is somebody's document.
- **A recording that has audio.** Only one that never received any — and
  then only after the orphan window, because a killed process deserves a
  day to come back.
- **A queued or running job.** Terminal states only. A queued job older
  than the window is either waiting for a worker that is coming back or
  evidence that one is not, and deleting it would hide the second case.
- **An account inside its grace window.** Everything it owns stays, and
  the account keeps working: `DELETE /account/` opens a fourteen-day
  window, not a deletion. Only when the window closes does
  `purge_account` run.

### The account purge (Stage 13)

The last sweep, and the only irreversible one. When a deletion request
falls out of its window, `retention.purge_account` deletes **everything**,
in this order and for these reasons:

1. **`deleted_at` first**, which locks the account out — nothing can be
   written while the rows are going, and a purge that dies part-way leaves
   an account that cannot be used rather than one half gone and still
   answering. The next run finishes it.
2. **Bytes before rows**, everywhere, for the reason in §4.
3. **The ORM's tables** — documents, recordings, notes, folders, tags,
   jobs, exports. Children cascade; listing them here would be a second
   copy of the schema.
4. **The engine's tables**, through `db.forget_owner`. This is the step
   nothing else in the product needs and the one most likely to have been
   forgotten: there is **no foreign key** from a transaction to
   `accounts_user` — two migration runners over one database (Rule 4) — so
   Django's cascade stops at the ORM and the whole ledger would be left
   behind, owned by an id that resolves to nobody. Invisible,
   undeletable, still on disk.
5. **The store's own sweep** for keys nothing had a row for.
6. **The audit trail**, last of the rows: it is the record of what
   happened to the account and outlives everything except the account.
7. **The account row.**

`tests/test_isolation.py` holds the property that matters most about it:
purging one account leaves the other untouched, in both databases.

---

## 6. It writes nothing to the audit trail

Deliberately, and this is the decision most likely to be questioned.

Deleting somebody's document is a sensitive operation and §3 of the
directive asks for an audit record of one — and that record already
exists: `document_deleted` was written when the user asked for it. What
happens here is the **completion** of that deletion, weeks later, by a
timer.

An entry per purged row would be a copy of what was purged, growing the
one table whose growth this policy exists to bound. An entry recording the
purge of an audit entry would be circular.

So the record of a run is the run's own report: the operator's output, and
one `INFO` log line with counts and no content. If an installation needs
more than that, the right answer is to keep the command's output, not to
write rows into the table being trimmed.

---

## 7. What is logged

Counts and kinds. Never a title, never a storage key, never an address —
the same rule `sweep_reminders` follows, and it matters more here: every
row this command touches is one somebody wanted gone.

---

## 8. Open

- ~~R59~~ — closed in Stage 13 by `--check`, above. A deployment can now
  be made to fail rather than quietly keeping everything.
- ~~The account purge~~ — built in Stage 13, above.
- **Q4** still decides where this deploys, which decides whether the
  timer is cron, a systemd timer, or Celery beat.

---

## The one sweep that deletes by not finding something

`orphan_objects` (Phase 2 Stage 53, risk **R93**) is unlike every other
entry above, and it is worth knowing why before changing anything near
it.

Every other sweep starts from a **row** that says *delete me* — a ticket
in `ticketed` state, a `deleted_at` in the past, an export from
yesterday — and removes that row's bytes with it. This one starts from
the **store** and removes what no row mentions. So being wrong about
what is named does not produce a failure; it produces a deletion.

What was wrong before it existed: an object whose row was never written
— a crash between `store.put` and the `create` that was about to name it,
in the export job (Stage 13) or the key rotation (Stage 49) — was
reachable by nothing at all. Measured with 4,102 bytes of a scan:

| Asked | Answer |
|---|---|
| `quota.used_by(owner)` | **0 bytes** — it sums rows |
| every window in this policy | **0 rows** — each starts from one |
| `storage.provider()` | could not be **asked**: the Protocol had no way to enumerate |

So somebody's identity document could sit in a private store, uncounted
and unfindable, for the life of the account. Only
`forget_everything_for` — account deletion, which deletes a prefix
without consulting any row — would ever have removed it.

Three things make it safe, and all three have a test that fails when
broken:

1. **The set of named keys comes from the registries, not from a list of
   its own.** `uploads.named_keys()` reads `TICKETED` and
   `NEVER_TICKETED`, and `tests/test_uploads.py` already fails the build
   on a `storage_key` column neither registry accounts for (Stage 41).
   `tests/test_retention.py` holds the other direction: a row in every
   registered table, and its key must appear in the set.
2. **Across accounts and across soft deletion.** `across_accounts` is a
   plain manager, so a deleted-but-not-purged recording still names its
   key. If this sweep took those bytes first, `soft_deleted` would later
   find a row whose object is gone — and the owner, inside the month they
   have to change their mind, could not get it back.
3. **The window is not optional.** `put` returns before its row is
   written, so there is always a moment in which a perfectly good upload
   has no row. An object younger than the cutoff is never an orphan,
   however unnamed.

A staging file (`<name>.part`, which is how `LocalFileStorage` makes
`put` atomic) is not an object and is left out by `holdings`: no key
names it, `delete` cannot remove it, and reporting one would describe a
write in flight as an orphan.
