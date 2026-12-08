# Release 1 — Phase 2, Stage 0

## Clearing the cheap blockers

**Repository:** `LifePilot-Finance`
**Implemented:** 2026-12-09
**Authorised scope:** Stage 0 of `RELEASE_1_PHASE_2_INSPECTION.md` §9 — *"a body parser on the
upload view only; a default authenticated throttle; the two stale docstrings; silent token
reissue and one retry on 401 in the app; first CI run (W1); a deployment check for
`count_unassigned` (T13)"*
**Approved:** D67–D78, 2026-12-09

Nothing in this stage is user-visible. It exists so that Stage 1 can route an upload endpoint
into a service that is throttled, documented honestly, and checkable on deployment.

---

## 1. What was delivered

| # | Item | State |
|---|---|---|
| 1 | A default authenticated throttle | **Done.** `api/throttling.py`, wired in `settings.REST_FRAMEWORK` |
| 2 | Silent token reissue and one retry on 401 | **Done.** `api_client.dart`, wired to `AuthRepository.restoreSession` |
| 3 | The two stale docstrings (§1.6 of the inspection) | **Done** |
| 4 | A deployment check for `count_unassigned` (T13) | **Done.** `manage.py backfill_ownership --check` |
| 5 | CI configured to run on this branch (W1) | **Config done; the first run needs a push — see §6** |
| 6 | A body parser on the upload view | **Deferred to Stage 1, deliberately — see §5** |

Two findings came out of doing the work, both in code this stage wrote or touched, and both are
in §3 because they are the part worth reading.

---

## 2. The work

### 2.1 A floor under every endpoint (finding A8)

There was no `DEFAULT_THROTTLE_CLASSES`. `voice` and `assistant` opted in, because each can cost
money per request; **every other endpoint was unthrottled** — the whole ledger, every report,
every write. Tolerable for one authenticated account on a home server, and not for a service
about to grow an upload path and an unauthenticated share endpoint.

`backend/api/throttling.py` is new and small:

- `account_ident(request)` — a 16-character digest of the account's email. Hashed because a
  cache backend is not a place to leave somebody's address lying around; the email rather than
  the primary key because it survives a database restore.
- `source_address(request)` — `REMOTE_ADDR`, and only that. See §3.1.
- `AccountScopedThrottle` — the base, keyed by account and falling back to address.
- `AccountRateThrottle` — `scope = "account"`, the floor.

`LIFEPILOT_DEFAULT_RATE` defaults to **180/min**. The number is chosen so that no person meets
it — a dashboard load is half a dozen requests — while a loop in a client, a scraper walking a
ledger, or a stolen credential being drained all look like hundreds a minute and nothing else
does.

A view with its own `throttle_classes` **replaces** the default rather than adding to it, which
is DRF's semantics and the behaviour wanted: `voice` stays at 30/min and `assistant` at 20/min
whatever the floor says. The consequence, stated rather than discovered: an account's total
possible rate is the floor plus the per-view ceilings, because a voice request counts in the
`voice` bucket and not the `account` one. That is right — the per-view limits exist to bound a
provider bill, not to bound traffic. `test_the_voice_ceiling_is_not_loosened_by_the_default`
pins it.

### 2.2 A 401 no longer loses the request (A13, R8)

`credential_vault.dart` has always been explicit that there is no refresh token: an ID token is
*"reissued by asking Google again rather than by being refreshed here"*, and the app asks once,
at launch. A token lasts about an hour.

For short idempotent reads, a 401 mapped to *"your sign-in has expired"* was honest and cost one
tap. It stops being honest for a request that is expensive to lose — a 10 MB scan over a weak
connection, which Stage 5 is about to start sending.

`ApiClient` now takes an optional `reissueCredential` callback. On a **401** — never a 403, which
is an answer about permission that a new credential would not change — it calls it, and if a
fresh credential arrives, sends the request **once** more. A second 401 is a real one.

Three properties worth naming:

- **The request is a closure, not a built request.** It already re-read the credential on every
  invocation (a property with its own test since Phase 12), so the retry carries the new token
  without the retry code knowing anything about credentials.
- **One reissue, not six.** The dashboard fires half a dozen requests at once, so one expired
  credential produces half a dozen simultaneous 401s. `_reissuing` holds the in-flight future;
  whoever arrives first starts it and the rest await the same answer.
- **The callback is Google-free.** `api_client.dart` learns nothing about sign-in; the provider
  wires `restoreSession() == SessionRestore.refreshed`, read lazily inside the callback so a
  build that never sees a 401 never constructs the sign-in provider. A mock build answers
  `needsUser`, which is a refusal to retry rather than a pretence of having refreshed something.

### 2.3 The deployment check (T13)

`manage.py backfill_ownership --check` writes the same report as `--dry-run` and then **exits
non-zero** if any row is still at `UNASSIGNED_OWNER`.

The failure it guards against is silent and total. A ledger upgraded past migration v9 whose
backfill never ran has every row owned by nobody; every query scoped to a real account matches
none of them; and the owner opens the app to **an empty ledger**. Nothing errors, nothing is
lost, and the person holding the phone cannot tell that apart from their data being gone.

It reads only, and deliberately works **without a configured owner** — a gate has to run on the
deployment most likely to need it, which is the one that has not finished being configured. It
does not create the owner account the way a real run does; `test_the_check_changes_nothing`
pins that, because a check with a side effect is not a check.

### 2.4 Two docstrings that had stopped being true

- `backend/api/views.py` said *"Nothing filters by user, because there is one user."* Untrue
  since step 5 — the same file passes `owner_id=request.user.pk` in five places. Replaced with
  what is actually true, including why the scoping is in the engine and not in a queryset filter
  beside the view.
- `backend/lifepilot_api/settings.py` justified `LIFEPILOT_OWNER_EMAIL` with decision D4
  (*"LifePilot is a single-user product"*), which D11 reversed. Replaced with D50: the schema is
  multi-user, the gate is a registration policy, and an allow-list goes in one function.

---

## 3. What came out of doing it

### 3.1 The throttle I wrote was bypassable, by a header

Caught reviewing my own change before reporting it, and it is the finding that mattered.

DRF's `BaseThrottle.get_ident` — the obvious fallback for a caller with no account — returns the
request's **`X-Forwarded-For` header verbatim** when `NUM_PROXIES` is unset. It is unset here,
because no deployment has described its proxy. A header is whatever the client said, so anyone
rotating it gets a fresh bucket per request and **no limit at all**.

That would have been invisible today — `/health/` is the only unauthenticated endpoint and it
returns four booleans — and it would have mattered a great deal at Stage 4, where
`GET /shares/{token}/` is unauthenticated, is the most exposed surface in the product, and is
designed to carry *the strictest throttle in it*.

So `source_address` reads `REMOTE_ADDR` and nothing else. This is not a new judgement:
`audit.trail.address_of` already refuses the same header, for the same reason, in almost the same
words — *"trusting it unconditionally lets anyone write any address into somebody's audit
trail"* — and the two now agree. A deployment behind a proxy has to say so explicitly.

The failure modes are not symmetric, which is what settles it: being wrong this way makes every
anonymous caller behind one proxy share a bucket, which over-throttles; being wrong the other way
makes the throttle in front of a public share link do nothing.

`test_an_anonymous_caller_cannot_buy_a_fresh_allowance_with_a_header` rotates the header across
three requests and expects the third to be refused.

### 3.2 A settings override that changes the setting and nothing else

The first version of the throttle tests overrode `REST_FRAMEWORK` to lower the rate. Each test
passed alone and four failed together, at rates they had not asked for.

`rest_framework.throttling.SimpleRateThrottle` binds
`THROTTLE_RATES = api_settings.DEFAULT_THROTTLE_RATES` as a **class attribute, evaluated once
when the module is imported** — and DRF imports a throttle class lazily, on the first request
that needs it. So the rate every throttle reads froze to whatever the settings said at that
moment, which was inside the first test's override, and every later override changed the setting
and nothing a throttle consults.

The tests now patch the attribute the throttle actually reads. The reasoning is in the
`throttled` fixture's docstring, because the next person to reach for `override_settings` here
deserves to find it written down rather than spend an afternoon on it.

**This affects no deployment.** A setting read once at import is exactly right for a process that
reads its configuration at startup; `LIFEPILOT_DEFAULT_RATE` takes effect on restart, like every
other setting in this service.

---

## 4. Verification

| Suite | Before (`1820b41`) | After | Change |
|---|---|---|---|
| `pytest -q` | 1375 passed, 22 skipped | **1392 passed, 22 skipped** | +17 |
| `flutter analyze` | No issues found | **No issues found** | — |
| `flutter test` | 1497 passed | **1506 passed** | +9 |

**2,898 tests, all green.** Every pre-existing test still passes unmodified; nothing was adjusted
to accommodate this stage.

### The 26 new tests

**`tests/test_api_throttling.py` (12)** — a plain endpoint has a ceiling; the refusal says how
long to wait; the refusal is in the reader's language (asserted on the Kiswahili, because the
English of `throttled.wait` is deliberately word-for-word DRF's own and so proves nothing); a
write is throttled too; an anonymous caller is counted by address; an account and an anonymous
caller have separate allowances; the cache key names no address; an anonymous request has no
account identity; one account shares one bucket across four endpoints; the voice ceiling is not
loosened by the floor; **the header bypass is closed**; a request with no address still keys to
something.

**`tests/test_ownership.py` (+5)** — the check fails when records belong to nobody; passes once
the backfill has run; passes on a fresh ledger; changes nothing, including not creating the owner
account; works without a configured owner.

**`mobile/test/api/api_client_test.dart` (+9)** — reissued once and sent again; the second attempt
carries the new credential; retried only once so a real 401 still reaches the user; not retried
when the provider cannot reissue; not retried when a reissue throws; not reissued for a 403; one
reissue for several simultaneous 401s; a write is replayed in full, body and all; a client with no
provider behind it does not retry.

### Security check

No automated scanner is configured, and none was added in this stage. What was done instead was
a read of the stage's own attack surface, which produced §3.1. The other three questions asked
and their answers: the retry cannot loop (one attempt, guarded by a local); nothing in the retry
path logs a credential or a URL; and the reissue cannot be driven from outside, because it fires
only on a 401 from our own server and is de-duplicated while in flight.

---

## 5. What was deliberately not done

**The multipart/body parser.** Stage 0's scope named *"a body parser on the upload view only"* —
and there is no upload view until Stage 1 creates it. `DEFAULT_PARSER_CLASSES` is therefore still
`JSONParser` alone, which is the correct state: finding A9 is that no endpoint can receive bytes,
and the fix is a parser **on one view**, not a service that accepts multipart everywhere
including on endpoints with no reason to.

Adding it globally now to tick the item would have been the exact mistake the inspection warned
against. It moves to Stage 1, beside the view it belongs to.

---

## 6. Outstanding, and what needs you

| # | Item | Needed from |
|---|---|---|
| **W1** | **CI has still never run.** The workflow now triggers on pushes to `release-1/**` as well as `main`, so the next push to this branch runs it — but no push has happened, because committing and pushing was not in this stage's instruction. Every command in the workflow is verified locally; the runner configuration is not | A push, or a PR, or a `workflow_dispatch` |
| — | **These changes are uncommitted.** 11 files modified, 3 added | Your word to commit |
| **Q4** | Production hosting and storage region | Blocks Stage 2 and Stage 9 |
| **R5** | The unit-cost model behind TZS 5,000–10,000/month | Blocks Stage 9 |
| **R10** | A written Tanzanian data-protection assessment | Before Stage 2 ships |
| **R13** | Meeting-recording consent | Before Stage 9 |
| **R7** | Whether offline access to documents and notes is in scope | Stage 5 |

### Risks this stage opened or changed

| # | Risk | Note |
|---|---|---|
| **R25** | *(new)* A deployment behind a reverse proxy will throttle every anonymous caller as one, because `REMOTE_ADDR` is then the proxy. **Accepted** — it over-throttles rather than under-throttles (§3.1) — but the proxy configuration has to be described before the share endpoint ships in Stage 4, and `audit.trail.address_of` needs the same configuration at the same time |
| **R26** | *(new)* The 401 retry doubles a request in the worst case. Bounded at one extra attempt per call, and only on a status that means the credential expired; no endpoint in the product is non-idempotent in a way a replay would damage, because a replayed create is caught by the transaction fingerprint |
| **R8** | ID token expiry mid-upload | **Closed** by §2.2, two stages before the uploads it was logged against |
| **A8** | Most endpoints unthrottled | **Closed** by §2.1 |
| **T13** | No deployment check for unowned rows | **Closed** by §2.3 |

---

## 7. Files

### Added

| File | Why |
|---|---|
| `backend/api/throttling.py` | The default throttle, the account key, and the address rule |
| `tests/test_api_throttling.py` | 12 tests |
| `docs/RELEASE_1_PHASE_2_STAGE_0.md` | This report |

### Modified

| File | Change |
|---|---|
| `backend/lifepilot_api/settings.py` | `LIFEPILOT_DEFAULT_RATE`; `DEFAULT_THROTTLE_CLASSES` and the `account` rate; the `LIFEPILOT_OWNER_EMAIL` comment |
| `backend/api/views.py` | The module docstring |
| `backend/accounts/management/commands/backfill_ownership.py` | `--check`, and why a deployment wants it |
| `mobile/lib/core/api/api_client.dart` | `reissueCredential`; `_send` split into `_attempt` and `_resultOf`; the provider wiring |
| `mobile/test/api/fake_backend.dart` | `reissueCredential` on both client helpers |
| `mobile/test/api/api_client_test.dart` | 9 tests |
| `tests/test_ownership.py` | 5 tests |
| `.github/workflows/ci.yml` | Pushes to `release-1/**` run CI |
| `docs/API_REFERENCE.md` | *A 429 can come from any endpoint* |
| `docs/BACKEND_SETUP.md` | `LIFEPILOT_DEFAULT_RATE` |
| `CLAUDE.md` | `backfill_ownership --check` |

No schema change, no migration, no change to the engine, and no change to any existing test.

---

## 8. Decision log additions

| # | Decision | Status | Note |
|---|---|---|---|
| D79 | A default authenticated throttle under every endpoint; per-view ceilings replace it rather than stack | **Implemented** | §2.1. Closes A8 |
| D80 | A throttle's anonymous key is `REMOTE_ADDR`, never `X-Forwarded-For`, until a deployment describes its proxy | **Implemented** | §3.1. Agrees with `audit.trail.address_of`. Creates R25 |
| D81 | A 401 triggers one silent reissue and one retry; a 403 never does | **Implemented** | §2.2. Closes R8 |
| D82 | `backfill_ownership --check` is the deployment gate, and reads without needing a configured owner | **Implemented** | §2.3. Closes T13 |
| D83 | The upload view's body parser lands with the view, not before it | **Implemented** (as an omission) | §5. A9 stays open until Stage 1 |

**Stage 0 is complete and its acceptance gate is met except for W1**, which needs a push rather
than a change. Stage 1 — the `jobs` app, the job runner seam, the two file endpoints, the account
endpoints, `OwnedManager` and the extended isolation harness — starts on your instruction.
