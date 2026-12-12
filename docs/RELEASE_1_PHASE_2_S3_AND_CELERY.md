# Release 1, Phase 2 — the two absent seam members

**Status: complete.** `s3` in the storage seam and `celery` in the runner
seam, both written, both tested against fakes, **neither verified against
a real bucket or broker.** That last clause is the whole caveat and it is
in `RELEASE_1_PHASE_2_CLOSE_OUT.md` too.

---

## 1. A correction to something I said

I wrote in the close-out that both of these *wait on Q4*. That was
overstated. Q4 decides the bucket, the region and the broker you
**configure**; the code reads those from settings. What waits on Q4 is
deployment, not implementation — so both were writable all along, and the
honest version is that nobody had written them.

---

## 2. `s3`

| | |
|---|---|
| `storage.S3Storage` | the eight Protocol methods, `boto3` imported lazily |
| `storage._Checked` | the validation that survives streaming |
| five settings | bucket, region, endpoint; broker, queue |
| `pyproject.toml` | `[s3]` and `[celery]` extras |

**What it buys.** `url()` returns a presigned link, so fetching a 10 MB
scan goes from the bucket to the phone and this server is not in the
transfer at all. That is the rule at the top of `docs/STORAGE.md`, and
`local` could only approximate it by streaming through a view — which the
same document names as the thing not to do in production.

**What it deliberately does not change.** Uploading still goes through
`PUT /api/v1/files/upload/{token}/` on both providers. A presigned PUT
would be faster and would let a client write bytes this server never
inspects — and `put` is the only place a file is validated **by its
actual content** rather than its declared type, which the directive asks
for in those words. Moving that check to the confirm step is what a
direct-to-bucket upload needs first, and the reason is written where
somebody will find it rather than left in a commit message.

**How the checks survive streaming.** `_Checked` wraps the incoming
stream; boto3 pulls through it. So the type is checked on the **first
chunk** (`check_contents` never needed more than sixteen bytes), the cap
is enforced on the running total rather than after the object lands, and
the digest and byte count come out of the same pass. A refusal raised
from `read` propagates out of `upload_fileobj`, which aborts the
multipart upload it had begun — which is what keeps `put` atomic over a
key.

**Nothing is guessed.** No bucket is `storage.unconfigured` at the first
call. No credentials are read by this project at all: `boto3` resolves
them from the environment, an instance role or a profile, which is one
fewer place a key can be printed — and nothing in `storage.py` logs
anyway, for the reason Stage 50 settled.

### A bug the fake found

`forget_everything_for` originally carried a continuation token through
its own deletions. The fake's cursor is an **offset**, so deleting the
first page shifted everything and the sweep lost two objects of five —
`assert 3 == 5`.

Real S3 would have been fine: its token encodes the last key returned.
But that is an implementation detail of one store, and relying on it is
exactly the kind of unverifiable assumption this project has been caught
by before. It re-lists the prefix after each batch now: one extra request
per thousand objects, correct under any cursor.

> **A fake that models the awkward case is worth more than a fake that
> models the happy one.** This one paginates and raises boto3's 404 shape
> on purpose, and both choices earned their keep.

---

## 3. `celery`

| | |
|---|---|
| `lifepilot_api/celery_app.py` | the app, and **one** task |
| `jobs.runner.CeleryRunner` | `submit`, through `transaction.on_commit` |

**One task, one line.** `run_job(job_id)` calls `queue.execute(job_id)`
and nothing else, because `queue.py` already decides which job may run,
how many attempts it has had and what its failure means in the reader's
language. A task that carried the kind, the owner or the target would be
a second copy of the contract and a second place to get it wrong.

So every property the queue holds is unchanged, and none of it is
Celery's business: `claim` is a conditional UPDATE, so a redelivered
message is a no-op on the second worker; `beating` keeps a long
transcription from being reclaimed (Stage 44); `end_unending` stops one
that is alive and getting nowhere (Stage 52).

**`task_acks_late=True`**, so a worker killed mid-job leaves the message
to be redelivered rather than swallowing it. The job row is the real
record either way, and `claim` is what makes the redelivery safe.

**`transaction.on_commit` rather than a bare `delay`.** A worker that
takes the message before the row is visible finds nothing and does
nothing, and the job then waits for a timer. `ATOMIC_REQUESTS` is off
today, so the callback fires immediately and this is a no-op — and it is
correct the day somebody wraps a view in `atomic`, which is the point of
writing it now rather than after the incident.

**No default broker.** `LIFEPILOT_CELERY_BROKER` is unset or it refuses,
for the reason `LIFEPILOT_SECRET_KEY` has no default: a guessed
`localhost` makes a misconfigured production server look healthy while
every job waits in a queue nobody drains.

**And `run_jobs --reclaim-only` stays on a timer.** A broker redelivers a
message its worker never acknowledged; it cannot know about a job whose
worker was killed between claiming the row and finishing it. That row is
`reclaim_stale`'s, and always was.

---

## 4. The gates

Eleven, each verified by reverting the fix it holds.

| Gate | Broken by |
|---|---|
| a bucket is refused, never guessed | a default bucket name |
| the bytes are checked against their declared type | the content check dropped |
| the cap is enforced **while** streaming | the running-total check dropped |
| another account's key is refused | `check_owner` dropped from `url()` |
| a missing key is a refusal, not a crash | boto3's error allowed through |
| listing pages through everything | the continuation token ignored |
| forgetting an account deletes all of it | the cursor carried through deletions |
| a link goes to the store, not this server | `url()` pointing at `files/` |
| nothing is sent before the transaction commits | a bare `delay` |
| an unconfigured broker refuses | the `None` check removed |
| the task only runs the job | the task doing arithmetic |

Plus two **Protocol-completeness** gates, one per seam: `Protocol` is not
enforced at runtime for a class that does not inherit it, and none of
these do — so a method added to either Protocol now fails the build until
every provider has it.

### Three existing tests asserted the absence

`test_s3_is_absent_rather_than_stubbed`,
`test_celery_is_absent_rather_than_stubbed`, and
`test_an_unknown_runner_fails_loudly` — which used `celery` as its
example of an unknown name.

The first two were protecting a principle, not a fact: *a name this
server accepts and cannot honour would lose somebody's work.* They now
hold that principle where it still bites — a configured provider with no
bucket, and a configured runner with no broker, each refusing **with a
code** rather than half-working. The third needed a name nobody will
implement; using one that was merely unbuilt meant it stopped testing the
unknown case the day it was built.

> **A test that asserts an absence expires when the absence does.** Write
> what the absence was protecting, and it survives being built.

---

## 5. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2751 passed, 22 skipped** (2726 before: 25 new) |
| `boto3` / `celery` installed here | **neither** — which is the real proof the lazy imports work: the whole suite runs against code referencing both with neither on disk |
| `pip install -e .` | still `dependencies = []` |
| Migrations | none |
| Line endings | LF, no doubled CR |

---

## 6. Architectural decisions

### D353 — A seam member is written when it works, not when it deploys

Both of these were absent because a question about *where this runs* was
read as a question about *how this works*. The second never depended on
the first.

### D354 — A validation that cannot move stays, and the faster path waits

A presigned PUT is the better upload shape and arrives only when content
validation has somewhere else to live. Shipping the speed and dropping
the check would have been a silent trade against the directive.

### D355 — A provider does not depend on one store's cursor semantics

Re-listing after each delete costs one request per thousand objects and
is correct whether the cursor is a key or an offset.

---

## 7. Outstanding

- **Neither has met the real thing.** One scan up, one link fetched, one
  job run by a worker in another process — the close-out has the exact
  commands. Nothing in this project can do it for you.
- **Bucket policy is deployment, not code**: block public access, enable
  server-side encryption, and add a lifecycle rule aborting incomplete
  multipart uploads after a day (the object store's equivalent of the
  `.part` wreckage the local provider now cleans up itself). Written into
  `docs/BACKEND_SETUP.md`.
- A presigned **PUT** is the one real performance gap left in the upload
  path, and §6's D354 says what it needs first.
- `holdings` on S3 answers from `list_objects_v2` metadata, so the Stage
  53 sweep reads no objects — good, and it does mean a nightly sweep is
  one request per thousand objects per account.
