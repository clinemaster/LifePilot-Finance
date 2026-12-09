# Release 1, Phase 2 — Stage 13: data rights

**Status: complete.** The first stage past the roadmap's twelve, and the
one the roadmap kept pointing at: strategy §7's data rights, which
`backend/api/account.py` has described as *"both real features rather than
endpoints"* since Stage 1 and which every stage since has had a reason to
leave alone.

Two rights, and one of them cannot be taken back:

> **A copy of everything you own**, as one JSON document, built in a job
> because it reads every table the account has.

> **Deletion that destroys everything** — in both of this service's
> databases, which is the half Django's cascade cannot reach.

Plus the two loose ends Stage 12 named: **R59** (nothing noticed when the
retention timer was never installed) and **R54** (the dashboard overflowed
at large text, found from three screens away by Module C's sweep).

---

## 1. The acceptance gate

Stage 13 is not on the inspection's roadmap, so it has no gate written for
it in advance. These are the ones it set itself, and each is a test that
fails loudly rather than a claim:

| Gate | Where it is held |
|---|---|
| **An export is complete** | `tests/test_data_rights.py` walks `db.OWNED_TABLES` rather than sampling, so an engine table added later must appear in the document. The ORM half is asserted row by row against an account built through the API |
| **An export reaches nothing of anybody else** | `tests/test_isolation.py::test_an_account_export_holds_nothing_of_anybody_else` — two full accounts, and the word *Juma* must not appear anywhere in Amina's copy. The worst leak available in this product, because every other endpoint hands over one kind of row and this one hands over all of them |
| **A purge reaches both runners** | `test_the_purge_reaches_the_ledger_that_django_cannot` — there is no foreign key from a transaction to `accounts_user`, so the cascade stops at the ORM. `tests/test_ownership.py` additionally walks the schema and fails if a table carrying `user_id` is missing from `forget_owner`'s report |
| **A purge touches one account** | `test_purging_one_account_leaves_the_other_untouched`, in both databases. There is no undo for getting this wrong |
| **Deletion is survivable until it is not** | The account stays usable for the whole grace window, the request is idempotent, and `POST /account/restore/` takes it back — asserted on the server and again through the screen |
| **The policy is enforced, or the deploy fails** | `sweep_retention --check` (R59), with two days of slack so a deployment whose timer ran last night passes |
| **The dashboard fits** | `mobile/test/dashboard/layout_test.dart` — 18 cases, three sizes × three text scales. Checked to bite: reverting one of the two fixes fails it (§4) |

Plus the two every stage in this phase carries: nothing crosses accounts
(above), and both languages — 35 new app strings and 5 new refusal codes,
each in English and Kiswahili.

---

## 2. Files

### The engine

| File | What |
|---|---|
| `src/lifepilot/db.py` | `forget_owner`, and the two table groups a purge needs that ownership did not: `OWNED_THROUGH` (rows that reach their owner through a parent) and `BEFORE_OWNERSHIP` (the two pre-v10 tables with no owner at all) |
| `src/lifepilot/refusals.py` | five new codes, both languages |

### The server

| File | What |
|---|---|
| `backend/lifepilot_api/export.py` | **new**, 406 lines — the document |
| `backend/lifepilot_api/export_job.py` | **new**, 132 lines — `@register(Kind.EXPORT)` |
| `backend/lifepilot_api/retention.py` | `purge_account`, the `exports` and `accounts` sweeps, `window_for`, `cutoff_from`, `overdue` |
| `backend/lifepilot_api/storage.py` | `ARTEFACT_BYTES` and `limits()`, separating what the server may write from what a client may upload; `forget_everything_for` promoted into the Protocol |
| `backend/accounts/models.py` | `deletion_requested_at`, `is_leaving`, and `AccountExport` |
| `backend/accounts/migrations/000{2,3}_*.py` | both additive |
| `backend/api/account.py` | `DELETE /account/`, `POST /account/restore/`, `POST`/`GET /account/export/`, and `deletion` on the profile |
| `backend/audit/models.py` | `export_downloaded`, `deletion_cancelled`; the two §7 events stop being *"not yet raised"* |
| `backend/jobs/apps.py` | registers the export handler beside the sweep |
| `backend/jobs/management/commands/sweep_retention.py` | `--check` |

### The app

| File | What |
|---|---|
| `features/account/domain/data_rights.dart` | **new**, 116 lines — `DeletionRequest`, `ExportCopy`, `AccountCode`, the repository |
| `features/account/data/api_account_repository.dart` | **new**, 95 lines — translation only |
| `features/account/data/mock_account_repository.dart` | **new**, 148 lines — four scenarios |
| `features/account/presentation/providers/account_providers.dart` | **new**, 268 lines — one controller for both rights, polling while a copy is built |
| `features/settings/.../security_privacy_screen.dart` | the two placeholder rows became real; a pending deletion is visible on arrival |
| `features/settings/presentation/settings_screen.dart` | *Data rights* in Review controls, so the four mock scenarios can be seen from a build (§4) |
| `core/api/api_client.dart` | `deleteJson`, for the one `DELETE` whose answer is a payload |
| `dashboard/.../budget_overview_section.dart`, `trend_chart_section.dart` | R54: two `Row`s became `Wrap`s |
| `l10n/app_{en,sw}.arb` | 35 keys added, 11 retired (§4) |

### Tests

| File | Tests |
|---|---|
| `tests/test_data_rights.py` | **new**, 35 |
| `mobile/test/settings/data_rights_test.dart` | **new**, 13 |
| `mobile/test/dashboard/layout_test.dart` | **new**, 18 |
| `mobile/test/api/api_account_repository_test.dart` | **new**, 11 — the translation, including the `DELETE` that answers with a payload |
| `tests/test_ownership.py` | +7 — the purge, walked against the schema |
| `tests/test_isolation.py` | +3 — the export and the purge across two accounts |
| `tests/test_retention.py` | +5 — the deployment check |
| `tests/test_jobs.py` | 2 rewritten (§4) |
| `mobile/test/api/fake_backend.dart` | a described `DELETE` may answer with a body, which only `DELETE /account/` does |

---

## 3. Architectural decisions

### D195 — Two deletion columns, because an account that cannot sign in cannot change its mind

`accounts.User` has had `deleted_at` since step 3, with a comment saying
the purge is separate *"so that a request made by mistake is recoverable"*.
It was not: `is_usable` is false the moment `deleted_at` is set, so the
one person who could cancel was the only one locked out. Recoverable meant
*email an administrator*, and this product has no administrator.

So `deletion_requested_at` is the grace window and leaves the account
fully usable; `deleted_at` keeps its meaning and is set by the purge as it
begins. The alternative — letting a `deleted_at` account sign in — would
have weakened a security-bearing gate that exists and is tested, to fix a
problem a nullable column solves.

### D196 — `DELETE /account/` destroys nothing

It opens a fourteen-day window (`LIFEPILOT_RETAIN_DELETION_DAYS`) and
answers **202**. Strategy §7 promises deletion, not instant deletion, and
the grace period is the entire safety property of the feature.

Idempotent: asking twice returns the same window rather than restarting
it, so a retried request cannot quietly extend somebody's deadline.

### D197 — The purge is a retention sweep, not an endpoint

It runs from `sweep_retention`, beside the other six windows, because it
*is* a retention window — the one whose subject is an account rather than
a row. That also means it inherits everything Stage 12 built: `--dry-run`,
the window-of-zero rule, the report, and the property that a run which
dies part-way is finished by the next one.

### D198 — `db.forget_owner` exists because Django's cascade cannot reach the ledger

The step most likely to have been missed, and the reason the gate has a
test of its own. There is **no foreign key** from a transaction to
`accounts_user` — two migration runners over one database, which is Rule
4's price — so deleting the account row takes the ORM rows and leaves
every transaction, budget, goal, conversation and notice behind, owned by
an id that resolves to nobody: invisible to every scoped query,
undeletable through any interface, still on disk.

`OWNED_THROUGH` names the two child tables that reach their owner through
a parent, because a purge that walked only `OWNED_TABLES` would delete a
goal and keep its movements. `BEFORE_OWNERSHIP` names the two tables that
carry no owner at all, and they are cleared **only** when the account
being forgotten is the file's last one — where there is nobody else they
could belong to.

### D199 — An export is the API's own shapes, concatenated

`document_payload`, `note_payload`, `recording_payload`, `minutes_payload`
and the rest are the functions the endpoints use, so an export of a
document is the document the API would have served. A second serialisation
layer for the same rows is how two descriptions of one thing drift apart.

Where the engine has no public payload function its dataclasses are dumped
as records instead, because an export is a **row dump** and not a report.

### D200 — No derived figures, and no bytes

**No report, no budget board, no savings rate.** Every one is computed
from rows that are in the file (Rule 1), and a figure written into a
document goes stale — somebody reading it next year should get the same
answer from it that the server would, which is only true of the rows.

**No scans and no audio.** They are named, measured, checksummed and given
the path that serves them. A hundred megabytes of base64 inside a JSON
document is a file nothing can open.

### D201 — The export is a job, and one a day

It reads every table the account owns, which is the directive's
*long-running tasks must not block API requests* exactly. `Kind.EXPORT`
was named in Stage 1 and had no handler until now; it is registered by
`jobs.apps`, beside the sweep, because it reads six apps and owns no
feature.

The idempotency key is `export:<date>`, so asking twice is one job. A copy
of an entire account is the most expensive read in the product and the
most sensitive object it writes; a fresh one per tap would be both bills
at once.

### D202 — What the server may write is not what a client may upload

The export artefact is `application/json`, which the store's allow-list
does not contain — and widening `MAX_BYTES` to let it through would have
widened the **document ticket** at the same time, because they share that
table. That is Stage 9's jpeg-as-audio finding in a new place.

So `ARTEFACT_BYTES` is separate, `declared_type` takes the allow-list to
check against (defaulting to the client's), and only `put` passes the
wider one. `check_contents` learned one artefact rule — the first
non-space byte of a document this service wrote is `{` — because
*validated by content* and *trusted because we wrote it* are different
things, and the second is how a server-only path stops being one.

### D203 — The artefact lives for a day

It holds document numbers and whole transcripts in plain text, which makes
it the most sensitive single object the product produces. So: stored
privately through the seam, reached only by a signed expiring URL,
**warned about in its own header in both languages**, warned about again
in the app before the link is shown, and removed by the retention policy
after twenty-four hours. There is deliberately no way to ask for longer.

### D204 — Asking for a copy and fetching one are two audit events

`export_requested` and `export_downloaded`. A copy of everything leaving
is a different act from asking for one, and *when was a copy of everything
taken* is a question its owner may want answered later.

The purge still writes nothing to the trail (D192), and the trail is the
last thing it deletes.

### D205 — `sweep_retention --check` asks what is overdue, not whether it ran

R59's fix. The obvious implementation — a marker row saying when the sweep
last ran — answers a proxy question. What matters is whether the policy is
*in force*, so the check runs the sweep as a dry run with every cutoff
pushed back two days and fails if anything is still there.

The slack is the part that makes it usable: between a cutoff and the
nightly run, rows are legitimately due, and a check that failed every
morning would be switched off within a week.

---

## 4. Findings, and what was done about each

### The model's own comment had been wrong since step 3

*"The purge is a separate job, so that a request made by mistake is
recoverable for as long as the retention window allows."* — and the same
class made `is_usable` false the moment `deleted_at` was set. Nobody had
noticed because nothing set the column. D195.

### Stage 12's three gates caught Stage 13 immediately

`test_every_endpoint_the_server_serves_is_described` and
`test_the_not_yet_endpoints_still_say_not_yet` both failed on the first
full run after the endpoints landed — the contract still said the export
and the deletion did not exist — and `test_isolation.py`'s URL walk failed
until the two new paths were classified.

That is three tests written one stage ago doing exactly what they were for,
and it is the strongest argument in this report for the class-of-mistake
suites.

### `LIMITS` snapshotted a mutable table

The first version of the artefact allow-list was
`LIMITS = {**MAX_BYTES, **ARTEFACT_BYTES}` at module level. One test
failed: `test_an_upload_past_the_ceiling_is_refused_and_leaves_nothing`
lowers `MAX_BYTES` to prove the ceiling is enforced as bytes land, and a
snapshot does not see it. Now a function, with the reason written where
the next person will read it.

### The jobs suite had been naming unbuilt features for four stages

`test_a_kind_with_no_handler_is_refused` used `Kind.EXPORT` as its
example, and its docstring said what to do when that acquired a handler:
*"register a throwaway kind for the test rather than delete the
property"*. There is no unbuilt kind left, so the test now unregisters a
real handler for its own length — which is closer to the failure it
protects against (a half-deployed worker) than naming an unbuilt feature
ever was.

### Eleven app strings became dead, and the dead-key test found them

The placeholders — *Nothing is written or sent today*, *Nothing was
deleted* — were honest from Stage 5 to Stage 12 and are lies now that the
endpoints exist. Retired in both languages, along with the three
`settings_test.dart` tests that asserted them; `data_rights_test.dart`
holds the properties those tests were protecting, including that backing
out of the confirmation asks the server for nothing.

One of the eleven was mine: `accountCopySize`, added and never used. A
copy of 180 KB rendered as *0 MB*, and the honest fix was to stop showing
a size rather than invent a unit.

### R54: two dashboard rows, and the sweep that should have found them

*TSh 45,000 left* beside *across 6 categories*, and the chart legend's two
items. Both `Row`s with unflexible children; both now `Wrap`s, because
ellipsis on a figure is worse than a second line.

The sweep is the real fix. Every module added in Phase 2 brought one and
the screens that predate them never got one — so the first screen of the
app was the only part whose layout nothing checked, and Module C's harness
found it by accident from three screens away. **The new sweep was checked
to bite**: reverting the legend fix fails it with the same 20-pixel
overflow Stage 11 reported.

### R59: a policy nobody was running looked exactly like a policy being obeyed

Closed by `--check`. D205.

### Module C's mock scenarios cannot be selected from a build

`CLAUDE.md` says a mock needs a scenario for every state a screen can
show, chosen from Review controls under Profile & settings. The wallet's
and the notepad's are there. **Module C's seven are not** — Stage 11 wrote
them and never wired the picker — and this stage's four were about to go
the same way.

The four are wired (*Data rights* in Review controls), because leaving my
own unreachable while writing a risk about somebody else's would be the
weaker half of the choice. Module C's seven are **R61**: they want seven
translated labels and a reviewer looking at Module C, and the picker they
need is now sitting next to a working example of it.

---

## 5. Acceptance checks

| Check | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test --exclude-tags golden` | **2,343 passing** |
| `pytest` | **2,527 passing**, 22 skipped |
| Migrations | two, both additive and nullable (`accounts` 0002 and 0003); no engine migration — `forget_owner` adds no schema |
| Both languages | 35 app keys and 5 refusal codes, each in both; the dead-key test passes |
| The app agrees with the server | the grace window and the four refusal codes, read from the Dart by `tests/test_data_rights.py` |

---

## 6. Outstanding

- **R61** — the mock scenarios for Module C and for data rights cannot be
  selected from a build, only from a test.
- **An export cannot be saved to the phone.** The link is shown; writing a
  file needs a path, a permission and a plugin — the same R56 the minutes
  export has.
- **No export of the audio or the scans themselves.** The document names
  them and gives the path that serves them (D200).
- **Dismissed notices are not exported**, because the reader that lists
  them leaves them out. Defensible and worth stating.
- **The purge is not resumable mid-table.** It runs in one pass per
  account; a failure part-way leaves the account locked and the next run
  finishes it, which is the design — but a very large account on a slow
  disk has no progress to show anybody.

### What a reviewer should push on

- **The grace window is fourteen days because fourteen days is
  defensible, not because anything derived it.** A jurisdiction may have a
  number. So might a lawyer looking at R13.
- **The export holds document numbers in plain text.** That is the point
  of portability and it is also the one object in this product worth
  stealing. The warnings, the signed link and the one-day window are the
  mitigations; whether they are enough is a judgement, not a test.
- **Run the purge against a copy of real data before trusting it.** Every
  test here builds its own account; none of them has a decade of
  somebody's records in it.

---

## 7. Decision log additions

D195 — two deletion columns, because an account that cannot sign in cannot change its mind.
D196 — `DELETE /account/` destroys nothing; it opens a window.
D197 — the purge is a retention sweep, not an endpoint.
D198 — `db.forget_owner` exists because Django's cascade cannot reach the ledger.
D199 — an export is the API's own shapes, concatenated.
D200 — no derived figures in an export, and no bytes.
D201 — the export is a job, and one a day.
D202 — what the server may write is not what a client may upload.
D203 — the artefact lives for a day.
D204 — asking for a copy and fetching one are two audit events.
D205 — the deployment check asks what is overdue, not whether the sweep ran.

---

## 8. Risk register additions

| | What | Why it is not fixed here |
|---|---|---|
| **R61** | **Module C's** seven mock scenarios are reachable from tests but not from Review controls, so a reviewer cannot see the states they produce. Stage 11's debt, not this stage's — the four added here are wired | Seven translated labels, and it wants whoever is reviewing Module C |
| **R62** | The export artefact is plain text at rest for up to a day, holding document numbers that are encrypted in the database | Encrypting it would make it unreadable to the person it is for. The mitigations are the short window, the private store and the signed link; the residual risk is real and named |

### Closed by this stage

**R54** — the dashboard's overflow at large text, and the missing sweep.
**R59** — nothing noticed when the retention timer was never installed.
**R60** — the export and the account deletion are built.
