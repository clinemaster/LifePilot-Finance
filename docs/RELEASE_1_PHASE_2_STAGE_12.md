# Release 1, Phase 2 — Stage 12: navigation and hardening

**Status: complete.** The last stage of the twelve in
`RELEASE_1_PHASE_2_INSPECTION.md` §9, and the one with no new feature in
it: a navigation bar that makes room for what Phase 2 built, and four
pieces of hardening that the eleven stages before it each left to this
one.

Two sentences carry it:

> **A branch decides which stack a screen hangs in, not what it is
> called.** Four tabs where there were five, and not one path changed.

> **"Forever" is a choice, not a default.** Every table in this product
> grew and nothing shrank; `manage.py sweep_retention` is what makes
> strategy §7's promise of deletion true.

---

## 1. The acceptance gate, met

| Gate | Where it is held |
|---|---|
| **Every existing deep link still works** | `mobile/test/core/router_test.dart` reads `routes.dart` for every route constant, resolves each one against the real router, and asserts which stack it hangs in. A route added later fails the test by name until somebody classifies it |
| **The contract describes what the server serves and nothing it does not** | `tests/test_api_reference.py`, in both directions: 72 served paths against the document, and every table row and heading in the document against the URL table. Two endpoints are exempt because the contract describes them as **not built** — and a third test fails if either is ever built while the contract still says so |

Plus the two every stage in this phase carries:

| | |
|---|---|
| **Nothing crosses accounts** | unchanged, and the retention sweep is the one piece of work in the product that crosses them **on purpose** — through `across_accounts`, spelled out at every call site, with a test that drives two owners' rows through it |
| **Both languages** | eight new keys in both ARBs for the Finance hub; `test/l10n/translations_test.dart` unchanged and passing |

---

## 2. Files

### Navigation — the app

| File | What changed |
|---|---|
| `core/router/routes.dart` | `finance` added; `organize` moved up beside the tabs. **No existing constant's value changed** |
| `core/router/app_router.dart` | five branches became four; the three finance sections and the three module lists moved **into** branches |
| `features/shell/presentation/main_shell.dart` | four destinations |
| `features/finance/presentation/screens/finance_screen.dart` | **new**, 132 lines — the hub |
| `core/widgets/app_navigation.dart` | `HubRow` lifted out of the Organize hub so both hubs share one row; `AppTopBar` stopped drawing a back arrow that cannot work |
| `core/design_system/tokens/app_icons.dart` | `AppIcons.finance` |
| `features/dashboard/presentation/widgets/dashboard_header.dart` | the Organize button removed — the tab replaces it |
| `transactions_screen.dart`, `budgets_screen.dart`, `goals_screen.dart` | `showBack: true`: they are sections of a hub now, not tab roots |
| `features/organize/.../organize_screen.dart` | unchanged in behaviour; its `_Module` is now `HubRow` |
| `l10n/app_{en,sw}.arb` | `navFinance`, `financeSubtitle`, four `finance*Why`, two plural counts; `organizeSubtitle` corrected — it still said *documents and notes* three stages after the recorder arrived |

### Hardening — the server

| File | What |
|---|---|
| `lifepilot_api/retention.py` | **new**, 381 lines — the whole policy on one screen |
| `jobs/management/commands/sweep_retention.py` | **new**, 92 lines — `--dry-run`, `--policy` |
| `lifepilot_api/settings.py` | `LIFEPILOT_UPLOAD_RATE`, and the five retention windows |
| `api/files.py` | `FileUploadThrottle`, separate from the download scope |

### Tests

| File | Tests |
|---|---|
| `mobile/test/core/router_test.dart` | **new**, 8 — the deep-link gate |
| `tests/test_retention.py` | **new**, 25 |
| `tests/test_performance.py` | **new**, 5 — a list endpoint is constant in its rows |
| `tests/test_api_reference.py` | **new**, 4 — the contract, both directions |
| `tests/test_api_throttling.py` | +6 — every endpoint has a ceiling, every rate is claimed, uploads are capped harder than downloads |
| eight existing Flutter suites | updated for the new bar — see §4 |

### Documentation

`docs/RETENTION.md` (**new**), `BACKEND_SETUP.md` (the third timer and
seven new settings), `STORAGE.md` (bytes before rows), `API_REFERENCE.md`
(the two file rates), `CLAUDE.md` (the four tabs, the two rules that come
out of them, and the retention command with the three things to know
before running it).

---

## 3. Architectural decisions

### D184 — Four tabs: Home, Finance, Organize, Assistant

D69's recommendation, implemented. The bar held five destinations and all
five were finance; Phase 2 added a wallet, a notepad and a meeting
recorder, and `AppBottomNav`'s own docstring says three to five — beyond
five the targets get too narrow for a thumb and the labels truncate.

Order: Home first because it is where somebody lands, the Assistant last
because it is the one you go to with a question rather than a task, and
Finance before Organize because this is a finance app that gained a
wallet rather than the other way round.

### D185 — A branch holds roots; errands go over the shell

The rule that made the move cheap. A **list** is a destination: it keeps
the bottom bar, and the branch remembers it. A form, an editor, the
recorder, a single scan, a transcript, a set of minutes is an **errand**:
it wants the whole screen and a keyboard, and a bar underneath it is
somewhere to lose a tap.

It also keeps the route order unchanged. `/documents/new` and
`/documents/:id` are both real paths and the literal one must be matched
first, or *add a document* opens a document called "new". Both are still
in the same list, in the same order — which they would not have been if
the detail screens had moved into the branch and the forms had stayed
out.

### D186 — The sections are pushed, not switched to

Each Finance row **pushes** its section onto the branch rather than
replacing it, which is what gives the section a back arrow to the hub.
`go` would have made the section the branch's root, and somebody who
tapped Budgets could then only leave by pressing the tab they were
already on.

The cost D69 named and accepted stands: those three screens had a
navigation stack each and share one now, so *open a budget, press back*
lands on the Finance hub rather than on the tab you came from. Switching
tabs and coming back still returns to the budget — two levels deep, which
`navigation_test.dart` asserts, because the point of folding three tabs
into one would be lost if it did not.

### D187 — A back arrow that cannot work is not drawn

`AppTopBar.showBack` used to draw the arrow unconditionally and call
`maybePop`, which does nothing at the root of a branch. That was already
true before this stage — a deep link to `/documents` has always shown a
dead arrow — and the move made it common enough to fix: the arrow appears
when something can actually be popped, or when the screen passed an
`onBack` of its own and is saying it knows where back goes without a
stack.

### D188 — Writing bytes is capped harder than reading them

The throttle review's one real finding. `LIFEPILOT_FILES_RATE` was chosen
in Stage 1, when the largest thing anybody could upload was a 10 MB scan.
Stage 9 raised the per-request ceiling to 150 MB for ninety minutes of
audio — so the same 60/min quietly went from permitting 600 MB a minute to
permitting 9 GB, which is not a decision anybody took.

Uploads now have their own scope at 20/min, which is still far more than a
person produces: a document is a handful of scans and a meeting is one
file. The test asserts the **relationship** rather than the numbers, so
either may move and the property cannot.

What should bound the total is the storage quota, not a request rate — and
audio does not count against it yet, which is **R51**. Until it does, this
rate is doing work it should not have to.

### D189 — The retention policy is one module, not five

`lifepilot_api/retention.py`, beside `sweeps.py`, for the same reasons: it
reads five apps so it cannot live in one of them, it is not HTTP so it
does not belong in `api`, and the engine cannot see Django's tables at all
(Rule 3). A policy about what the product keeps is also one thing rather
than five, and `windows()` is all of it on one screen.

### D190 — A window of zero means *keep*

The two readings are "this deployment has decided not to purge" and
"destroy everything in this table". Nothing should rest on which way a
reader guesses, so a window at or below zero disables its sweep, the
report says `disabled`, and a test holds it.

### D191 — Bytes before rows, and a failed delete does not stop the sweep

A row is the only record of its storage key: delete the row first and the
object behind it can never be found again. So the object goes, then the
row. The failure mode of this order is a key with no bytes, which every
reader of a file already survives; the failure mode of the other order is
a disk that only grows.

And a store that cannot delete leaves the row for the next run rather than
aborting — one unreachable object would otherwise keep a year of rows
alive.

### D192 — The retention sweep writes nothing to the audit trail

The decision most likely to be questioned, so the argument is in three
places (the module, `RETENTION.md` §6, and a test that asserts the
absence).

Deleting somebody's document is sensitive and §3 of the directive asks for
a record of one — and that record exists: `document_deleted` was written
when the user asked. What the sweep does is the **completion** of that
deletion, weeks later, by a timer. An entry per purged row would be a copy
of what was purged, growing the one table whose growth this policy exists
to bound; an entry recording the purge of an audit entry would be
circular.

The record of a run is the run's own report and one `INFO` line with
counts and no content.

### D193 — Nothing triggers the retention sweep automatically

No endpoint, no job, no app event. The same argument as the expensive AI
operations, and stronger: a destructive sweep that runs because somebody
opened the app is a sweep nobody chose. It is also the most destructive
code in the repository, which is an argument for the entry point being a
person at a shell.

The honest cost is **R59**: an installation that never adds the cron line
keeps everything forever and nothing notices.

### D194 — The account purge waits for account deletion

§7.3 of the inspection lists an account purge beside the five sweeps
built here. It is not built, because `DELETE /account/` is not built:
`User.deleted_at` exists and nothing sets it. A purge for a deletion
nobody can request is a destructive sweep with no trigger and no test
that means anything.

`POST /account/export/` and `DELETE /account/` are strategy §7's data
rights, they are a feature each rather than an endpoint, and they want a
stage of their own.

---

## 4. Findings, and what was done about each

### Twenty tests encoded the old navigation, and two of them were weaker than they looked

Expected, and the reason the gate is *every deep link still works* rather
than *every test still passes*: a test that taps **Activity** in the bottom
bar has to change when Activity stops being in the bottom bar.

Two were worth more than a mechanical update. `bottom navigation Activity
opens its own screen` tapped the bar label and then asserted
`find.text('Activity')` — which matched **the bar label it had just
tapped**, because the transactions screen's own title is *Transactions*.
It would have passed whether or not anything navigated. The same mistake
sat in `View all on recent activity opens the Activity tab`. Both now
assert the screen's heading.

The rest became `openFinanceSection(tester, 'Budgets')`, a helper that
taps the bar by its **ancestor** rather than its label — because the
Finance hub's own title says *Finance* too, and tapping a title does
nothing at all.

### The Organize hub's subtitle had been wrong for a stage and a half

*"Your documents and your notes, in one place."* — written in Stage 7, and
the recorder arrived in Stage 11 as the hub's third row. Nothing failed:
the string was alive, translated, and lying. Corrected in both languages.

A dead key has a test. A **stale** one does not, and that is worth
remembering before writing the next prose string that enumerates things.

### The throttle review found one number that had moved under its own rate

§3, D188. The review's other outcome is the part that keeps: nothing
asserted that an endpoint has a ceiling at all. The floor arrives by doing
nothing, which is the right default and exactly why nobody would notice
the one view that set `throttle_classes = []`. Three tests now walk the
URL table and the throttle classes, and a fourth checks that no configured
rate is dead.

### The performance pass found nothing to fix, which is the finding

Every list endpoint already avoids the N+1 — `_counts` for the wallet in
Stage 2, `select_related`/`prefetch_related` for the notepad in Stage 6,
`_transcripts_for` in Stage 9, `_minutes_for` in Stage 11. Each stage was
careful separately and **nothing held it**, which is how the next one
would have been the exception.

`tests/test_performance.py` compares the query count for a page of one
against a page of six. It asserts the shape and not the number, because
the number is allowed to change and pinning it would make every honest
change look like a regression.

One case was deleted rather than kept: a transactions test would have
watched Django's connection, which the engine's SQL never touches, and so
would have passed whatever the endpoint did. A vacuous test reads as
coverage, which is worse than an absent one. The module says so.

### The first draft of the contract audit accused the document falsely

Ten endpoints looked undocumented and all ten were documented — in tables
that drop the `/api/v1` prefix, in headings that carry a query string, in
a fenced block rather than backticks. The audit was wrong, not the
contract.

That is why the test ended up asymmetric: *is it mentioned anywhere* for
one direction, and *only table rows and headings* for the other, where a
sentence explaining that `/withdrawals/` has the same shape as its
neighbour is prose rather than a claim.

---

## 5. Acceptance checks

| Check | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test --exclude-tags golden` | **2,304 passing** |
| `pytest` | **2,477 passing**, 22 skipped (40 of them this stage) |
| Every route resolves, in the stack the table says | `test/core/router_test.dart`, 8 tests |
| The contract matches the URL table | `tests/test_api_reference.py`, 4 tests |
| Every endpoint has a ceiling | `tests/test_api_throttling.py`, 24 tests |
| Retention | `tests/test_retention.py`, 25 tests |
| Migrations | none this stage |

---

## 6. Outstanding

### What this stage leaves

- **R59** — the retention policy is enforced only when the timer is
  installed. A deployment that never adds the cron line keeps everything
  forever, and nothing in the product says so. `backfill_ownership
  --check` is the precedent for a deployment check that refuses rather
  than hopes.
- **The account purge**, with account deletion (D194).
- **R51** — audio still does not count against the storage quota, which
  is why an upload rate is standing in for a byte budget (D188).
- The dashboard's own overflow at large text, **R54** from Stage 11, is
  still open. It is the first screen in the app and the only module
  without a layout sweep.

### What a reviewer should push on

- **The finance back-stack collapse** is the one behaviour change in the
  app. It was D69's named cost, it is accepted deliberately, and it is
  worth five minutes on a phone before taking my word for it.
- **The retention windows are defaults, not recommendations.** Thirty days
  for a deleted document and thirteen months for an audit entry are
  defensible, not derived. A jurisdiction may have an answer; R13's
  question about recording consent is the same shape.
- **Run `sweep_retention --dry-run` on anything that matters** before the
  real thing. The first run removes everything that accumulated before
  the policy existed.

---

## 7. Decision log additions

D184 — four tabs: Home, Finance, Organize, Assistant.
D185 — a branch holds roots; errands go over the shell.
D186 — the finance sections are pushed, not switched to.
D187 — a back arrow that cannot work is not drawn.
D188 — writing bytes is capped harder than reading them.
D189 — the retention policy is one module, not five.
D190 — a retention window of zero means *keep*.
D191 — bytes before rows, and a failed delete does not stop the sweep.
D192 — the retention sweep writes nothing to the audit trail.
D193 — nothing triggers the retention sweep automatically.
D194 — the account purge waits for account deletion.

---

## 8. Risk register additions

| | What | Why it is not fixed here |
|---|---|---|
| **R59** | The retention policy does nothing until somebody installs the timer, and nothing in the product notices that it has not been installed | A deployment check is the right answer (`backfill_ownership --check` is the precedent) and belongs with whatever answers Q4 about where this deploys |
| **R60** | `POST /account/export/` and `DELETE /account/` — strategy §7's data rights — are still unbuilt, and the account purge waits on them | A feature each, and the second destroys an account irreversibly. D194 |
