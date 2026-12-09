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
| An abandoned upload | **24 hours** | `LIFEPILOT_RETAIN_ORPHAN_HOURS` | A ticket issued and never used. Long enough for a client that lost its connection to come back and finish; short enough that bytes nothing can reach do not accumulate |
| Anything soft-deleted | **30 days** | `LIFEPILOT_RETAIN_DELETED_DAYS` | Deleted means deleted, after a month in which somebody who deleted the wrong thing can say so |
| An expired or revoked share | **7 days** | `LIFEPILOT_RETAIN_SHARE_DAYS` | A dead link is already refused on resolution. The row outlives it only so the owner can see that it existed |
| A finished job | **30 days** | `LIFEPILOT_RETAIN_JOB_DAYS` | One row per slow thing. A succeeded job is of no interest once its result is on screen |
| An audit entry | **400 days** | `LIFEPILOT_RETAIN_AUDIT_DAYS` | Thirteen months: a full year of *who opened my passport*, plus a month to notice. This is the table W2 is about |

All five are hours internally, days at the edge, and every one is a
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
- **An account.** `DELETE /account/` and `POST /account/export/` are
  strategy §7's data rights and are still unbuilt; `User.deleted_at`
  exists and nothing sets it. The account purge in §7.3 of the inspection
  belongs with them, not here.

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

- **R59** — the policy is enforced only when the timer is installed. A
  deployment that never adds the cron line keeps everything forever, and
  nothing in the product notices. The deployment check (`T13`'s
  precedent) would be the place to say so.
- **The account purge** waits for account deletion to exist (§5).
- **Q4** still decides where this deploys, which decides whether the
  timer is cron, a systemd timer, or Celery beat.
