# Release 1 — Phase 1B, Step 8

## Documentation corrected, and Phase 1B closed

**Repository:** `LifePilot-Finance`
**Implemented:** 2026-12-07
**Authorised scope:** Phase 1B step 8 — *"`API_REFERENCE.md` §Authentication, `BUDGETS.md`,
`SAVINGS.md`, `ASSISTANT.md`, and the D4 row"*

This is the last step of Phase 1B. §6 is a consolidated view of what the eight steps built and
what is still open, because eight reports is a lot to reconstruct a position from.

---

## 1. The principle, which decided most of the work

Three kinds of document say "LifePilot is single-user", and they need three different
treatments. Getting this wrong in either direction is the easy mistake: rewrite everything and
you destroy the record of why decisions were made; mark everything superseded and a reader
cannot tell which pages describe the code.

| Kind | Treatment | Why |
|---|---|---|
| **Describes what exists** — `API_REFERENCE.md`, `BUDGETS.md`, `SAVINGS.md`, `ASSISTANT.md`, `NOTIFICATIONS.md` | **Corrected** | A reader trusts these to be true now. A wrong one is worse than a missing one |
| **Records a decision made at a time** — `API_DESIGN_PROPOSAL.md`, `PHASE_1_PROJECT_ASSESSMENT.md`, `EXISTING_*.md`, `PROPOSED_SYSTEM_ARCHITECTURE.md` | **Marked superseded; reasoning left intact** | The value is *why* it was decided. Rewriting it would make the project look as though it had always planned this, and the reversal is the interesting part |
| **My own step reports** | **Left alone** | Each is dated and says what was true then. Editing them to agree with later steps would turn a trail into a summary |

The `RELEASE_1_PHASE_1_REVIEW.md` §5 table listed six places the single-user assumption was
asserted. A survey found **twenty**, across eleven files.

---

## 2. Corrected: the docs that describe the code

### `API_REFERENCE.md` — the contract, and so the canonical statement

The old paragraph said authentication and authorisation were the same step and that there was
*"no `owner` column and no per-row scoping, because there is nobody else to scope against."*
Replaced with two sections:

- **Authentication and authorisation are two steps now.** A token resolves to an account; which
  records it may see is decided in the engine, where ownership is a required argument. The
  consequence a client notices is stated plainly: **another account's record is a 404, never a
  403**, because a 403 would confirm it exists.
- **One account per installation.** `LIFEPILOT_OWNER_EMAIL` still admits one, and that is a
  *configuration* rather than a property of the schema — decision D50. What a client must do
  about any of it: nothing. No request body carries a user id and none may.

`What this version does not have` now says there are **no account endpoints and no file
endpoints**, and that both absences are deliberate. A contract describing endpoints the server
does not serve would be worse than a short one.

### `BUDGETS.md`, `SAVINGS.md` — "there is no `user` column"

There is one. Both now say so, and say that it is a *required argument* rather than a filter —
the distinction that makes a forgotten scope raise instead of returning somebody else's
records. `SAVINGS.md` also gains the thing a reader of that schema needs: a movement carries no
owner and is reached through its goal, so the query joins.

### `ASSISTANT.md` §7 — "User isolation"

Rewritten, and it is the one that earned more than a correction. The assistant's tool dispatch
calls its tools **through a variable** — `tool(conn, …)` over a registry — so no search for a
function name finds those call sites. That is now in the document, because it is the clearest
argument in the codebase for why ownership is a required argument: had it been an optional
filter, the assistant would have been the one surface that quietly answered about somebody
else's money.

### `NOTIFICATIONS.md` — preferences

Two changes. The push-notification trade-off said *"for a single-user product on a home
server"*; it now says *"for one account on a home server"*, which is both accurate and still
the argument it was making. And §7 gains **Preferences are per account**: the original table
held one row for the whole installation, so the first person to turn a channel off turned it
off for everybody — invisible with one account, and somebody else changing your settings with
two.

---

## 3. Marked superseded: the records

A dated banner at the head of `API_DESIGN_PROPOSAL.md`, `PHASE_1_PROJECT_ASSESSMENT.md`,
`EXISTING_FEATURES_INVENTORY.md` and `EXISTING_DATABASE_ASSESSMENT.md`, saying what was
reversed and where the current state is. Their bodies are untouched.

**The D4 row**, which step 8's brief names explicitly, now reads *reopened and resolved* rather
than *closed*, and points at the migration that performed the identity work it said was
unnecessary. Two more rows in that file got notes: the write-volume row said to revisit SQLite
*"only if genuine multi-user concurrency is introduced"* — which happened — and the
category-FK recommendation rested partly on the ledger being single-user, so the clause is
marked while the recommendation stands on its other grounds.

`PROPOSED_SYSTEM_ARCHITECTURE.md` got **targeted** markers rather than a banner, deliberately:
`CLAUDE.md` cites its §3 rules as binding, and a blanket "superseded" note would undermine the
part that is still correct. Five rows marked — Postgres, `user_id`, authorization, the
multi-user scope-creep risk, and the Google-Sign-In row — plus an amendment note under **Rule
3**, which now permits a database driver as an optional extra.

---

## 4. Verification

| Check | Result |
|---|---|
| SQLite suite | **1358 passed, 20 skipped** |
| Live docs still claiming single-user | **None** — audited by grep across the ten docs that describe the code |
| The one claim I added that cites a test | Verified: `test_the_owner_is_never_taken_from_the_request` posts `user`, `user_id` and `owner` and proves nothing changes |

No code changed in this step, so the suite is a regression check rather than a proof of
anything new. The claim-checking is the part that mattered: writing *"which a test asserts"*
into a contract without opening the test is how a document becomes confidently wrong.

---

## 5. Files

### Modified

| File | Change |
|---|---|
| `docs/API_REFERENCE.md` | §Authentication rewritten; *What this version does not have* extended |
| `docs/BUDGETS.md`, `docs/SAVINGS.md` | The `user` column paragraphs |
| `docs/ASSISTANT.md` | §7 rewritten |
| `docs/NOTIFICATIONS.md` | The trade-off wording; a new *Preferences are per account* |
| `docs/API_DESIGN_PROPOSAL.md`, `docs/PHASE_1_PROJECT_ASSESSMENT.md`, `docs/EXISTING_FEATURES_INVENTORY.md`, `docs/EXISTING_DATABASE_ASSESSMENT.md` | Superseded banners; the D4 row and two others |
| `docs/PROPOSED_SYSTEM_ARCHITECTURE.md` | Five row markers and a Rule 3 amendment note |

No source file, no test, no Dart. The pre-existing uncommitted
`network_security_config.xml` change is unmodified.

---

## 6. Phase 1B, closed

Eight steps. What was a single-user finance tracker is now multi-user underneath, on two
database engines, with identity, ownership, an audit trail, a storage seam and CI.

| Step | Delivered |
|---|---|
| 1 | 15 stray SQL call sites catalogued; the two in `web.py` collected |
| 2 | The dialect seam. **Two real defects found**: PostgreSQL's 32-bit `INTEGER` (TSh 2.1 bn ceiling) and `SUM` returning `numeric` |
| 3 | `accounts`, the user model, sign-in creating accounts. **A silent Django trap**: `override_settings(DATABASES=…)` re-points nothing |
| 4 | `user_id` on six tables + the backfill. **Six single-user constraints found**, two fixed |
| 5 | Ownership threaded through 89 functions; 67 isolation tests. **The indirect tool dispatch** no name-based search can find |
| 5a | D40 — the three remaining constraints. **Three defects in my own migrations** |
| 6 | The storage seam. **A containment hole my own test caught** (`4/../9/secret`) |
| 7 | `audit` and CI. **A recommendation of mine refuted by measurement** |
| 8 | The documentation |

Test count: **1120 → 1358** on SQLite, with every original test still passing.

### What is still open

Nothing blocks the next phase, but these should not be lost:

| # | Item | Needed by |
|---|---|---|
| **Q4** | **Production hosting and storage region.** Also a data-protection question, not only latency | **Blocks Phase 4** — no `s3` provider without it |
| **R5** | The unit-cost model behind TZS 5,000–10,000/month, against OCR, transcription, AI and storage per user | **Before Release 2 commits to transcription** |
| **R10** | A written Tanzanian data-protection assessment, including cross-border transfer | Before launch |
| **R13** | Meeting-recording consent | Before Release 2 |
| T13 | A deployment check: a non-zero `count_unassigned` means the backfill has not run and the ledger will read empty | Before the next deployment |
| W1 | **CI has never run.** Every command in it is verified locally; the runner configuration is not | First push |
| W2 | A retention policy for audit entries. "Forever" is a choice, not a default, for data that includes addresses | Before launch |
| V1, V5 | The `s3` provider; a per-account storage quota | Phase 4 |
| — | A PostgreSQL run against the newest code. Steps 1–5a each have one; steps 6–8 changed no SQL, and the run covering them was interrupted twice | Next convenient moment |

### What did not change, and was worth protecting

- **`pip install -e .` installs nothing.** Proven in a clean virtual environment, and now a CI
  job. After five steps that added Django, an ORM, psycopg and a storage seam, this was the
  claim most at risk of having quietly broken.
- **Rule 1 holds.** No ORM model for a transaction, a budget or a goal. Every figure still comes
  from `lifepilot.services` over `lifepilot.db`.
- **Rule 4 holds.** Ten schema versions, every one additive. Nothing dropped, nothing renamed,
  no column's type changed.
- **Both languages are still complete**, and still enforced by tests that fail on a key in one
  language, a blank string, Kiswahili copied from the English, or a key nothing reads.

---

## 7. Decision log additions

| # | Decision | Status | Note |
|---|---|---|---|
| D64 | Docs are corrected, marked superseded, or left alone, by what kind of document they are | **Implemented** | §1. Rewriting a record destroys the reasoning; banner-marking a live doc hides the truth |
| D65 | `PROPOSED_SYSTEM_ARCHITECTURE.md` gets row-level markers, not a banner | **Implemented** | §3. Its §3 rules are still binding and a blanket note would undermine them |
| D66 | `API_REFERENCE.md` §Authentication is the canonical statement of the ownership model; feature docs point at it | **Implemented** | §2 |
