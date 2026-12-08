# Release 1 — Phase 2, Stage 1

## Foundations: background work, bytes, accounts, and Rule 5 in the ORM

**Repository:** `LifePilot-Finance`
**Implemented:** 2026-12-09
**Authorised scope:** Stage 1 of `RELEASE_1_PHASE_2_INSPECTION.md` §9 — *"`jobs` app + the
runner seam + `inline`/`thread` runners; `files/upload` and `files/{token}` routed to the
storage seam; audio types, duration ceiling and bomb caps added to the seam; `account`
endpoints; `OwnedManager`; the isolation harness extended by reflection to ORM models and the
URL table"*
**Approved:** D67–D78, 2026-12-09

Nothing in this stage is user-visible either. It is the floor Stages 2–11 stand on: every
feature after this one stores bytes through the same two endpoints, queues slow work through
the same contract, and is held to the same ownership property by the same reflection-driven
test.

---

## 1. What was delivered

| # | Item | State |
|---|---|---|
| 1 | `OwnedManager` — Rule 5 carried into the ORM | **Done.** `lifepilot_api/ownership.py` |
| 2 | The `jobs` app: model, registry, queue verbs, worker command | **Done.** 1,054 lines in `backend/jobs/` |
| 3 | The runner seam — `inline`, `thread`, and `celery` deliberately absent | **Done.** `jobs/runner.py` |
| 4 | The two file endpoints the storage seam has been pointing at since step 6 | **Done.** `api/files.py` |
| 5 | Audio types, a duration ceiling, and render-bomb caps on the seam | **Done.** `lifepilot_api/storage.py` |
| 6 | `GET`/`PATCH /account/` and `GET /account/activity/` | **Done.** `api/account.py` |
| 7 | The isolation harness, extended by reflection to models **and** the URL table | **Done.** +14 tests |
| 8 | A body parser on the upload view (Stage 0's deferred item, finding A9) | **Done.** Per-view, never global |
| — | `POST /account/export/`, `DELETE /account/`, storage usage, entitlements | **Deferred with reasons — §5** |

Routes: **31 → 38**. Refusal codes: **125 → 137**, every one in both languages. Tests:
**1,392 → 1,494**.

---

## 2. The work

### 2.1 `OwnedManager`, which is the most important thing here

The inspection called this *"the most important design point"* in it, and risk **R20**. In the
engine, ownership is a required keyword argument and a forgotten scope is a `TypeError` across
1,494 tests. In the ORM, `Document.objects.filter(id=pk)` with the owner forgotten compiles,
runs, and returns somebody else's identity document — the exact failure Rule 5 was written to
remove, reintroduced by the one layer that could not obey it.

So `OwnedManager` **has no unscoped accessor at all**. `objects.get_queryset()` raises
`UnscopedQuery`, and the only ways to rows are:

```python
ProcessingJob.objects.owned_by(user)          # read
ProcessingJob.objects.create_for(user, ...)   # write
ProcessingJob.across_accounts.filter(...)     # deliberate, and visible
```

Three things worth stating about the shape:

- **The escape hatch exists because it must.** A worker claims the oldest queued job belonging
  to *anybody* — that is its entire function — and an account purge deletes rows the account
  can no longer see. `across_accounts` is named to be noticed: it appears in a diff, it appears
  in a grep, and a reviewer seeing it asks why. What it must never be is the *obvious* way to
  write a query, and `objects` raising is what buys that.
- **The sentinel is refused on both sides.** `owner_pk` rejects `None`, `0` and anything
  non-positive, mirroring `lifepilot.db.validated_owner`, so the engine and the ORM agree about
  what is not an account. Zero is what migration v9 wrote into rows belonging to nobody, and a
  query scoped to it would return exactly those.
- **`create_for` exists for the write half.** `objects.create(...)` would take the owner like
  any other field, which means it can be left out — and a row owned by nobody, or with a
  nullable column by everybody, is the same bug one step earlier.

### 2.2 The job contract, before its first customer

`ProcessingJob` is one table for every slow thing — OCR, transcription, AI minutes, exports,
scheduled sweeps — so the directive's *"provide processing status and failure recovery"* is one
implementation and `GET /jobs/{id}/` means the same thing whatever is running.

**No handler is registered**, and `test_nothing_is_registered_by_default` asserts it. Stage 3
is expected to change that test, which is the point: "no handlers yet" is a decision somebody
revisits rather than a fact nobody notices.

The five properties, each with a test rather than a comment:

| Property | How |
|---|---|
| **Idempotent** | `enqueue` is keyed from the work, so asking twice returns the first job. `claim` is a conditional UPDATE: two workers racing produce one winner and one no-op, on both engines, without a lock |
| **Owner-scoped** | Every read goes through `objects.owned_by`. The two that do not — `claim`, `reclaim_stale` — are the worker's and say so |
| **User-initiated** | Nothing queues work on its own. Confirming an upload does not start OCR; asking for OCR does. An **absence**, which is a thing to keep absent rather than a feature to add |
| **Bounded** | `max_attempts`; a failure with attempts left returns to `queued`; `reclaim_stale` returns jobs a dead process stranded in `running` |
| **Quiet** | Ids, states, counts, times. No content, and no column to put any in |

`failure_code` is a refusal code, so a transcription that failed last night is read this
morning in whatever language the reader has since chosen.

### 2.3 The runner seam, and why Celery is still absent

D15 chose Celery *"decided now, installed at Phase 4"*. Phase 4 is here and Q4 — where this
deploys — is still open; there is no Redis anywhere. D70 settles it the way this project
settles everything replaceable: a Protocol, named classes, a `PROVIDERS` map, and a factory
that fails loudly.

`inline` runs the job inside the request, which is why the suite has no sleeps in it. `thread`
is the development and home-server answer and needs no broker. `celery` is **absent from the
map rather than stubbed**, exactly as `s3` is — a name the server accepted and then could not
honour would lose somebody's work.

`ThreadRunner.submit` returns the thread. That is not a test hook bolted on: the Protocol says
a runner returns something to wait on *where it has one*, so a test joins instead of sleeping
and a future Celery runner returns its own handle.

### 2.4 Bytes, finally routed

`PUT /api/v1/files/upload/{token}/` and `GET /api/v1/files/{token}/`. The storage seam has been
issuing both URLs since Phase 1B step 6 with neither of them existing.

**Neither takes a credential**, and the argument is worth keeping: a storage token is a
*capability* — it names one key, it cannot be produced without `SECRET_KEY`, and it expires in
five minutes — which is exactly what an S3 presigned URL is. In production the client PUTs
bytes straight to the object store, which has never heard of a LifePilot session; if the local
provider demanded a bearer token and S3 did not, the Flutter upload path would differ between
development and production, which is the thing the two-step ticket (D18) exists to prevent.
Both views carry their own stricter throttle, because an unauthenticated endpoint that moves
bytes is the one an attacker would hammer.

Two judgements inside:

- **The download answers `application/octet-stream`, always**, with `attachment` and `nosniff`.
  This endpoint knows a key and not what the bytes mean; guessing a type from a sniff on an
  unauthenticated response is how a stored file becomes a stored script. The feature that owns
  the row knows the type and will say so on its own endpoint.
- **A ticket authorises writing one key, not a type.** The ticket is stateless, so a client
  could ticket for a JPEG and upload a PDF. Harmless and stated rather than left to be
  discovered: the bytes are still sniffed against the request's own `Content-Type`, so nothing
  outside the allow-list is stored, and the row is written at confirm time from what landed.

**Finding A9 is closed**, and in the shape the inspection insisted on: `RawStream` is on
`FileUpload` and `DEFAULT_PARSER_CLASSES` is still `JSONParser` alone — a test asserts both.
The parser hands the view the stream rather than the body, because `request.body` would be a
150 MB allocation per concurrent upload, which is a denial of service with a polite name.

### 2.5 The seam learns about audio, time and shape

Decision D72: **m4a and WAV only**, 150 MB and **90 minutes**. Two formats because every format
admitted is a parser somebody has to trust.

m4a and HEIC are the same ISO-BMFF container, so the sniffer now tells a photograph from an
hour of somebody's meeting by the brand and nothing else — and a test drives exactly that
confusion.

`check_duration`, `check_pages` and `check_dimensions` **take the value rather than measuring
it**. Reading an audio length or counting PDF pages needs a decoder this install does not have
and does not need yet, and adding Pillow and pypdf now to enforce a limit nothing can yet
violate would buy nothing. The *rule* lives in one place; the measuring arrives with OCR in
Stage 3, which is also when the limits first have something to refuse.

### 2.6 The account can finally be read

`accounts.User` has carried the onboarding profile since step 3 — *"so that signing in on a
second device restores what was chosen on the first"* — and nothing could read it. Now it can,
and `GET /account/activity/` is the read side of an audit trail written to since step 7 and
never readable. *"Who opened my shared passport?"* is the question that trail exists for, and a
trail nobody can read answers nobody's question.

`email` is deliberately not writable: the address is the identifier and it comes from a
verified token, so a client that could change it could point the account at somebody else's
address and it would then answer to a credential it was never issued.

One design choice worth recording. The first version translated event labels through eleven
`audit.event.*` refusal codes looked up by a name built at runtime — which is exactly what
`CLAUDE.md` warns against, because a code assembled from a variable is invisible to the test
that proves every code exists in both languages. Replaced with the **notifications pattern**:
the server sends `event` (the machine value) and `label` (the English), and the app writes the
Kiswahili. Zero new codes, and consistent with how every other written-once-read-later string
in this product works.

### 2.7 The isolation harness stops being a list

`READ_ENDPOINTS` was hand-written, and the inspection named that *"the version of this test
that rots"*. Two reflection-driven tests now sit beside it:

- **Over the models.** Every model of ours with an `owner` foreign key must use `OwnedManager`
  and must name an unscoped manager in **both** `base_manager_name` and
  `default_manager_name`. A model added later is covered without anybody remembering.
  `audit.AuditEntry` is the one exemption and is listed by name, so the exemption is visible in
  a diff rather than accidental.
- **Over the URL table.** Every path in `api/urls.py` must be classified: swept by the
  cross-account read test, checked by a per-record 404 test, or exempt **with a stated reason**.
  A new endpoint fails the suite until somebody decides which it is. The reverse test catches a
  stale entry, because a stale exemption is an endpoint nobody is checking.

---

## 3. Five things the work turned up

All five were found by the tests or by reading my own diff, and all five were in code written
in this stage.

### 3.1 The job key was a single-user constraint — the third of its kind

`idempotency_key` was `unique=True` on the column. Two accounts each asking about their own
document 7 both derive `ocr:document_file:7`, so the second account's insert violated the
constraint and became **a 500 for the account that had done nothing**. The scoped lookup in
`enqueue` could not see the other account's row, so it tried to insert and lost.

This is the same mistake, for the third time in this project:

| Where | Constraint | Fixed by |
|---|---|---|
| `rules` | `UNIQUE(pattern, category)` | Schema v10 (D40) |
| `notification_prefs` | `CHECK (id = 1)` | Schema v10 (D40) |
| `transactions` | `fingerprint UNIQUE` | The owner folded into the hash |
| **`jobs_processingjob`** | **`idempotency_key UNIQUE`** | **`UniqueConstraint(owner, idempotency_key)`** |

A uniqueness rule written without the owner describes a world with one user in it, and writing
one is apparently the default state of mind even two stages after fixing three of them. The
model's docstring now says so, beside the column, which is the only place somebody adding the
next unique constraint will be reading.

Caught by `test_two_accounts_asking_for_the_same_target_get_their_own_jobs`, which existed
before the bug did.

### 3.2 The storage seam had been generating URLs that could never route

`<str:token>` matches no slashes. A storage token **contains one** — the key is
`{owner}/{random}` and the signer puts it in the token in plain sight — so every URL
`LocalFileStorage.ticket` and `.url` had produced since step 6 would have 404'd.

Invisible for two phases because nothing routed them: the seam was built, reviewed, documented
and tested, and the one property no test could hold was that its output was reachable. The fix
is `path:`, with upload declared first so its longer pattern wins. A test now asserts that a
token carrying a slash routes, which is the property that was missing rather than the fix.

### 3.3 DRF hands a view a dict, not a stream, when a request has no body

`RawStream` returns the stream — except DRF does not call a parser at all for a bodyless
request and substitutes an empty mapping. That reached `LocalFileStorage.put` as a dict and
became a 500 on `stream.read`, for the case easiest to produce by accident: a PUT with nothing
in it. An empty body is now refused as `storage.file.empty` before the store sees it.

### 3.4 `OwnedManager` needed `default_manager_name` as well, and `user.jobs` found it

`base_manager_name` covers `refresh_from_db` and the deletion collector. It does **not** cover
related accessors: `user.jobs.all()` is built from the related model's *default* manager, so it
inherited the raising queryset — absurd for an accessor scoped to one user by construction.
Found by a smoke test, not by reading Django's source, and both Meta lines are now pinned by
the reflection test and written down in `ownership.py` so the next model does not find them the
same way.

### 3.5 A throttle scope with no rate is a 500, not a misconfiguration warning

`FileTransferThrottle` declared `scope = "files"` and nothing added the rate, so every upload
answered 500 with `ImproperlyConfigured`. Caught immediately by the file tests; worth recording
because it is the failure mode of a per-view throttle in general, and Stages 3, 4 and 9 each
add one.

**A process note.** A patch script of mine wrote one em-dash in cp1252, leaving `jobs/queue.py`
invalid UTF-8 and unimportable. Caught by an encoding audit before the commit, and every file
this stage touched has since been checked. The lesson is dull and worth the line: tooling that
edits source must say `encoding="utf-8"`.

---

## 4. Verification

| Suite | Stage 0 | Stage 1 | Change |
|---|---|---|---|
| `pytest -q` | 1392 passed, 22 skipped | **1494 passed, 22 skipped** | **+102** |
| `flutter analyze` | No issues found | **No issues found** | — |
| `flutter test` | 1506 passed | **1506 passed** | — (no Dart changed) |

**3,000 tests, all green.** Every pre-existing test still passes unmodified; one test of mine
was corrected after it asserted a count instead of the property it was about (§4.1).

### The 102 new tests

| File | Tests | What they hold |
|---|---|---|
| `tests/test_jobs.py` | 41 | The contract: idempotency, the claim race, failure and attempts, retry semantics, reclaiming a stranded job, the runner seam, the registry, the worker command |
| `tests/test_api_files.py` | 23 | The round trip, every permitted type including both audio formats, a lie about a type, m4a mistaken for a photograph, the ceiling leaving no `.part`, dead links, what the download refuses to say, and the parser being per-view |
| `tests/test_api_account.py` | 24 | The profile, the fields that are absent on purpose, the email that cannot be changed, each refusal in both languages, and the activity trail's shape |
| `tests/test_isolation.py` | +14 | The ORM half by reflection, the URL table by reflection, and the new endpoints over HTTP as two accounts |

### 4.1 One test of mine was wrong

`test_an_activity_trail_holds_only_the_callers_own_events` asserted `len(rows) <= 2` and failed
at 3, because every authenticated request records a sign-in. The count was never the property —
isolation was — so it now counts each account's rows against the table and asserts that the
table holds somebody else's as well, so an unscoped read would be visible rather than
coincidentally equal.

### Security check

No scanner is configured. What was done is a read of this stage's own surface, which produced
§3.1, §3.2 and §3.4. The questions asked and their answers:

- **Can the unauthenticated file endpoints be pointed at another account's bytes?** No. A token
  names a key, a key names its owner, and `LocalFileStorage._path` checks the resolved path is
  inside *that owner's* directory — including `9/../4/...`, which a test now drives through
  HTTP as well as through the seam.
- **Can a job be read or retried across accounts?** No; both are 404, held by the isolation
  suite.
- **Does anything new log content?** No. Job logs carry ids, kinds and codes; the file views log
  a refusal code without the key, because a key names an account and a file.
- **Does the activity trail leak anything?** It carries no content column to leak, and
  `source_address` is absent for sign-ins by design.

---

## 5. What was deliberately not done

| Not done | Why, and when |
|---|---|
| **`POST /account/export/`** and **`DELETE /account/`** | Both are strategy §7 data rights and both are features rather than endpoints: an export has to contain something and a purge has to know every table holding a person's records. Neither is true until the wallet, notes and meetings tables exist. The audit events (`export_requested`, `deletion_requested`) remain named and unraised |
| **`storage` and `entitlements`** on the account payload | Nothing to compute them from until `document_file` exists. A field that always answers zero is worse than an absent one — a client caches it, renders a quota meter at 0%, and nobody notices it is a placeholder. A test asserts their absence so Stage 2 adds them deliberately |
| **Measuring** page counts and pixel dimensions | The limits and the checks exist; the measuring needs Pillow and pypdf, which arrive with OCR in Stage 3 — the first stage where anything can violate them |
| **Any job handler** | OCR is Stage 3. A test asserts the registry is empty, so this stays a decision rather than a drift |
| **A per-account fair queue** | `next_queued` is oldest-first across accounts. Fair queueing is a better answer and is not needed while registration admits one account; noted here rather than built |

---

## 6. Outstanding, and what needs you

| # | Item | Needed from |
|---|---|---|
| ~~**W1**~~ | **CI has now run — and caught something on its first attempt.** See §6.1 | **Closed 2026-12-09** |
| ~~—~~ | ~~A PostgreSQL run against this code~~ | **Closed 2026-12-09.** The CI PostgreSQL job passed, including `test_jobs.py` and `test_api_files.py`, so `claim`'s conditional UPDATE and its `F()` increment behave on both engines. R15's concern, discharged for this stage |
| **Q4** | Production hosting and storage region | Blocks Stage 2's schema and the `s3` provider; also blocks `celery` |
| **R5** | The unit-cost model behind TZS 5,000–10,000/month | Blocks Stage 9 |
| **R10** | A written Tanzanian data-protection assessment | Before Stage 2 ships |
| **R13** | Meeting-recording consent | Before Stage 9 |
| **R7** | Whether offline access to documents and notes is in scope | Stage 5 |

### 6.1 W1, closed, and what it found first

The remote was repointed to `clinemaster/LifePilot-Finance` on 2026-12-09 and both branches
pushed, which triggered the workflow configured in Stage 0. **The first CI run in this
project's history was red**, and the thing it caught is the thing W1 was logged for: *"every
command in it is verified locally; the runner configuration is not."*

| Job | Result |
|---|---|
| `pytest (SQLite)` | **success** |
| `pytest (PostgreSQL, engine suite)` | **success** — including the two new files |
| `pip install -e . installs nothing` | **success** |
| `flutter analyze and test` | **failure**, at `flutter test` |
| `pytest (PostgreSQL, everything)` | skipped — nightly only, by design |

Nothing was wrong with the app. `flutter analyze` passed on the runner and so did 1,495 of the
1,506 Dart tests. The eleven that could not are the **golden tests**, which compare pixels
against PNGs rendered on a developer's Windows machine — and
`test/golden/showcase_golden_test.dart` has said since Phase 19 that they are
*"platform-sensitive (font hinting differs between machines)"* and *"intended for local review
rather than as a cross-platform CI gate"*. They carry `@Tags(['golden'])` for exactly that
reason. The job ran plain `flutter test`, which runs tagged tests too, so the one thing the tag
existed for did not happen.

Fixed by `flutter test --exclude-tags golden`, verified locally (1,495 pass, which is
1,506 − 11) and then on the runner:

| Job | Run 1 (`fdc3da4`) | Run 2 (`d864da5`) |
|---|---|---|
| `pytest (SQLite)` | success | **success** |
| `pytest (PostgreSQL, engine suite)` | success | **success** |
| `pip install -e . installs nothing` | success | **success** |
| `flutter analyze and test` | **failure** | **success** |
| `pytest (PostgreSQL, everything)` | skipped | skipped — nightly, by design |

**Run 2 is green.** CI is now a real gate rather than a file nobody had executed.

Two things worth being straight about:

- **The job's logs need admin rights** (the API returns 403 anonymously), so the diagnosis
  came from the step that failed, the test file's own docstring, and reproducing the tag
  behaviour locally — not from reading the runner's output. **The next run settled it:** with
  the tag excluded, `flutter analyze and test` passed, so the goldens were the whole of it and
  nothing else was failing underneath.
- **Nothing automated now checks the goldens.** That is the existing decision rather than a new
  one; making them a real gate needs a Linux-generated baseline and a font setup that does not
  vary by machine, which is work rather than a flag. Worth scheduling before Stage 5 adds
  screens whose review depends on them.

### Risks this stage opened or closed

| # | Risk | State |
|---|---|---|
| **R20** | The ORM reintroduces the silent-scope failure Rule 5 removed | **Mitigated** by §2.1 and §2.7. Not closed: the mitigation holds only while every new model uses the manager, which is what the reflection test is for |
| **R27** | *(new)* `across_accounts` is a real escape hatch, and a feature author under time pressure will reach for it. The reflection test cannot catch a *scoped* model being read unscoped through it | Accepted, and mitigated by naming: it is conspicuous in a diff and in a grep. Worth a review-checklist line before Stage 2 |
| **R28** | *(new)* The `thread` runner loses in-flight work on restart, and `reclaim_stale`'s window is 20 minutes. A user who asked for OCR and restarted the server waits up to 20 minutes for a retry | Accepted for development and the home server. `run_jobs --reclaim-only` on a frequent timer shortens it; `celery` removes it |
| **R29** | *(new)* The two file endpoints are unauthenticated by design. If a signed URL is logged by a proxy, it is a usable capability for five minutes | Accepted — it is the S3 model, and TLS protects it in transit. Worth stating in the deployment notes: these URLs must not be written to access logs with query strings intact |
| **A9** | No endpoint can receive bytes | **Closed**, per-view |
| **A5 / V1** | No object storage *routed* | **Half closed.** The flow works against `local`; `s3` still waits on Q4 |

---

## 7. Files

### Added

| File | Lines | Why |
|---|---|---|
| `backend/lifepilot_api/ownership.py` | 160 | `OwnedManager`, `owner_pk`, `UnscopedQuery` |
| `backend/jobs/` | 1,054 | `models`, `registry`, `queue`, `runner`, `apps`, the migration, `run_jobs` |
| `backend/api/files.py` | 247 | The two byte endpoints and the per-view parser |
| `backend/api/jobs_views.py` | 187 | List, detail, retry |
| `backend/api/account.py` | 219 | Profile and activity |
| `tests/test_jobs.py` · `test_api_files.py` · `test_api_account.py` | — | 88 tests |
| `docs/RELEASE_1_PHASE_2_STAGE_1.md` | — | This report |

### Modified

| File | Change |
|---|---|
| `backend/lifepilot_api/settings.py` | `jobs` installed; `LIFEPILOT_JOB_RUNNER`; `LIFEPILOT_FILES_RATE` and the `files` scope |
| `backend/lifepilot_api/storage.py` | Audio types and brands; `MAX_DURATION_MS`, `MAX_PDF_PAGES`, `MAX_IMAGE_PIXELS`; `check_duration`, `check_pages`, `check_dimensions`; the sniffer tells m4a from HEIC |
| `backend/api/urls.py` | Seven routes, `path:` for tokens, and a docstring that no longer claims six endpoints |
| `src/lifepilot/refusals.py` | Twelve codes, both languages |
| `tests/test_isolation.py` | The ORM and URL-table reflection, and the new endpoints |
| `tests/test_api_refusals.py` | `backend/jobs` added to both source scans |
| `.github/workflows/ci.yml` | `test_jobs` and `test_api_files` on the PostgreSQL job |
| `CLAUDE.md` | *What the ORM may hold* replaces *Two ORM tables, and only two*; the ownership rule; `run_jobs` |
| `docs/API_REFERENCE.md` | The four new endpoint sections; *What this version does not have* corrected |
| `docs/STORAGE.md` | The seam is routed; audio; the three non-byte ceilings; what routing turned up |
| `docs/BACKEND_SETUP.md` | Three ORM tables rather than one; the two new variables |

No change to the engine's schema, no migration to the finance tables, and no Dart.

---

## 8. Decision log additions

| # | Decision | Status | Note |
|---|---|---|---|
| D84 | Owner-holding ORM models use `OwnedManager`, which has no unscoped accessor; crossing accounts goes through `across_accounts` | **Implemented** | §2.1. Mitigates R20, creates R27 |
| D85 | A model using it names the unscoped manager in both `base_manager_name` and `default_manager_name` | **Implemented** | §3.4 |
| D86 | `jobs.ProcessingJob` is the third ORM model; the rule is restated as a principle rather than a count | **Implemented** | §2.2. `CLAUDE.md` updated |
| D87 | Uniqueness on an owned ORM table is per account, never per table | **Implemented** | §3.1. The fourth instance of that mistake in this project |
| D88 | Storage tokens route with `path:`, not `str:` | **Implemented** | §3.2 |
| D89 | The file endpoints take no credential; the signed token is the capability | **Implemented** | §2.4. Creates R29 |
| D90 | The raw download never guesses a Content-Type | **Implemented** | §2.4 |
| D91 | Ceiling *rules* live in the seam; the *measuring* arrives with the stage that can violate them | **Implemented** | §2.5 |
| D92 | The activity trail sends `event` + English `label`; the app writes the words | **Implemented** | §2.6. The notifications pattern, and it avoids eleven runtime-assembled codes |
| D93 | Every path in `api/urls.py` must be classified by the isolation suite | **Implemented** | §2.7 |

**Stage 1 is complete and its acceptance gate is met**: a file round-trips through a routed
endpoint, a job runs, retries and fails into a worded code, and the isolation suite fails if a
model is added without a scoped manager. W1 and the PostgreSQL run — the two checks that needed
a runner rather than a change — are both discharged (§6.1), and the workflow is green once the
golden tags are excluded.

Stage 2 — the `wallet` app, documents, kinds, files, expiry, quota and audit events — starts on
your instruction, and **Q4 and R10 should be answered before it ships a schema that identity
documents land in.**
