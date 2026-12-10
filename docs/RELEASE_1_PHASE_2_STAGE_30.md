# Release 1, Phase 2 — Stage 30: a refused sign-in leaves a trace

**Status: complete**, and it contains **a reversal of a Phase 1B decision**
— §7 below is the one part of this report to read if you read only one.

---

## 1. How this stage was found

Nothing in the register pointed at it. The question was the one the
translations have been asked since Phase 1 — *is every declared thing ever
used?* — asked of the audit vocabulary instead of the ARB files:

```
declared: 34    written by something: 31
never written: SIGNED_IN, SIGN_IN_REFUSED, ACCOUNT_CREATED
```

Two of those three were a false alarm: `api/authentication.py` writes them
as **string literals** rather than `Event.…` constants, because that module
is imported before `django.setup()` has run and cannot import a model
module. So the real answer was one:

> **`sign_in_refused` was declared in Phase 1B step 7, named in
> `trail.ADDRESS_MATTERS` the same day as one of the two events *where the
> caller's address is the point of the entry* — and written by nothing for
> twenty-three stages.**

A declared event nobody writes is worse than a missing one, for exactly
the reason a dead translation key is: it reads as covered. Somebody
looking at `Event` sees that refused sign-ins are audited. They are not.

---

## 2. What it means in practice

The most security-bearing thing this server does is refuse a **verified**
Google account that is not the owner's. That is not a bad password or a
malformed token — it is somebody who has successfully proved they are
somebody, asking this installation for the owner's ledger, their NIDA
scan and their meeting transcripts.

Before this stage that left: one `log.info` line on the host, and nothing
else. Not in the trail, not in the export, nowhere a person could read.

---

## 3. What was built

`api.authentication.refusal_recorded`, called from the two refusals that
mean *somebody who is not the account holder presented a verified token*:

| Path | Recorded |
|---|---|
| `permitted_to_sign_in` — a verified token for another address | **yes** |
| `AccountConflict` — a second Google identity on an address that is taken | **yes**, and the more alarming of the two |
| `_usable_or_refused` — the owner's own account, locked out | no (§5) |
| an invalid or expired token | no (§5) |
| a wrong static API token | no (§5) |

The entry carries the **caller's address and nothing else**:

- it goes on the **owner's** trail, because the owner is whom it concerns
  and the stranger has no account here;
- the attempted **email is not stored**. `AuditEntry` has no free-text
  column by design, and a stranger's address is a third party's personal
  data this account has no reason to hold;
- nothing is recorded when **no owner account exists yet** — an entry
  belongs to an account, and inventing one would mean a stranger's attempt
  created the owner's row.

### One an hour, per address

A refusal is caused by whoever is calling, so without a ceiling **the
caller decides how long the owner's trail is** — and `trail.for_owner`
returns a hundred entries, so a few thousand attempts would push the
owner's own history out of the record at exactly the moment it mattered.

The same address is therefore recorded at most once an hour, the way
`touch` rewrites `last_seen_at` at most once an hour. The honest cost is
that attempts eleven through a thousand in one hour from one address are
not individually counted.

---

## 4. The gates

| Gate | Where | Broken by | What it said |
|---|---|---|---|
| **every declared event is written by something** | `tests/test_audit.py::TestTheVocabulary` | deleting the new write | *an audit event nothing records: write it where it happens, or name it in NOT_WRITTEN with the reason* |
| **every event a caller names exists** | same | `"sign_in_refuzed"` | *a caller names an event that does not exist: ['sign_in_refuzed']* |
| **the trail cannot be flooded** | `test_a_flood_of_refusals_does_not_fill_the_trail` | removing the ceiling | *assert 5 == 1* |

The first walks every call to `record`, `audited` or `_audit` under
`backend/` with `ast`, taking the first argument whether it is a literal
or an `Event.…` member, so both spellings count. `NOT_WRITTEN` is the
table for an event the product decides not to say; it is empty.

The second matters because of the string spelling: `trail.record` raises
on an unknown event — deliberately, since a caller inventing a vocabulary
would leave a hole shaped like it — so a typo in `authentication.py` would
have been a `ValueError` discovered at somebody's sign-in. It is now a
failed build.

---

## 5. What is deliberately not recorded

**An account that is not usable.** That is the owner's own account after
the purge has begun, and writing to its trail would resurrect a row the
purge has already swept past — leaving an audit entry belonging to an
account that no longer exists.

**An invalid, expired or unsigned token.** There is no verified identity
to attribute it to and nothing to attribute it *for*; the log line is the
right place for noise that any port scanner produces.

**A wrong static API token.** That path returns `None` on purpose rather
than refusing, because the Google token the app sends passes through it on
every request — recording there would file a refused sign-in for every
successful one.

---

## 6. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2625 passed, 22 skipped** |
| `flutter test` | not run — nothing under `mobile/` changed |
| Migrations | **none.** `sign_in_refused` has been in the column's choices since `audit/0001_initial` |
| Both languages | no new strings: an audit entry has no words |
| Retention | already covered — audit entries go after thirteen months |
| Line endings | LF, no doubled CR |

---

## 7. The reversal, which is yours to overrule

Phase 1B step 7 did not merely forget to write this event. It wrote a test
saying it must never be written:

> **`test_a_refused_sign_in_leaves_no_entry_for_the_owner`**
> *"A stranger's attempt must not appear in the owner's trail. It is not
> their event, and an entry attributed to them would be a sentence the
> product cannot justify — the owner did nothing."*

I have reversed that, and the argument is:

1. **The trail is not a record of the owner's actions.** `share_resolved`
   — *somebody else opened a document you shared* — is on the owner's
   trail with the caller's address, and has been since the same step. The
   two events sit in the same `ADDRESS_MATTERS` frozenset. One was
   implemented; the other was given a test forbidding it. **Two halves of
   one decision disagreed with each other for twenty-three stages.**
2. **The test passed for a reason it did not state.** It never created an
   owner account, so nothing was written because there was no trail to
   write to — not because of the rule it claimed to hold. The case it was
   named after had never run.
3. **It is the event a person most wants.** Every bank app in the world
   shows *recent sign-in attempts*; this product holds somebody's identity
   documents.

What survives from step 7's decision is the half that was right, and it is
now its own test: the attempted **email is not kept**.

If you disagree, the revert is small and self-contained: delete
`refusal_recorded` and its two call sites, and name `sign_in_refused` in
`TestTheVocabulary.NOT_WRITTEN` with the reason. Say the word.

---

## 8. Findings

### A test can be the thing that is wrong

Twenty-three stages of this project have treated a failing gate as
evidence of a defect in the code. This one was the other way round: the
code was missing a write *because* a test said it must not happen, and the
test was both unargued against its own precedent and passing by accident.
A gate is a claim, and a claim can be false.

### Three events looked missing; one was

The sweep that found this reported `SIGNED_IN` and `ACCOUNT_CREATED` as
unwritten too, because it looked for `Event.…`. They are written, as
strings, for a documented reason. **A gate that reads one spelling reports
the other as absent** — which is why the one that shipped reads both, and
why its message names the event rather than the file.

---

## 9. Decision log additions

D267 — a refused sign-in is recorded on the owner's trail, with the
address and nothing else. Reverses step 7's rule; see §7.
D268 — one entry per address per hour, because the caller decides how many
refusals happen.
D269 — the audit vocabulary is held to the dead-key rule: every declared
event is written, and every written event is declared.
D270 — a locked-out account, an invalid token and a static-token mismatch
are deliberately not recorded, each for its own reason (§5).

---

## 10. Risk register

### Closed

**None of the open items** — this stage's defect was not on the register,
which is itself worth noting: nothing had asked the vocabulary question.

### Added

| | What | Why it is not fixed here |
|---|---|---|
| **R76** | A refused sign-in is recorded and the owner learns of it **only by requesting a copy of their data**. There is no notice, no screen, nothing on the dashboard | Telling somebody *"a stranger tried to open your account"* is a notice, which means a notice kind, a template in both languages, a settings channel and an app screen — a stage of its own. It is also a product decision: whether you want to be interrupted for it |
| **R77** | `document_downloaded` is recorded when the signed link is **issued**, not when the bytes are fetched — `api/files.py` serves them with no entry. The name promises more than the event means | Defensible as it stands (the capability's issuance is the auditable act, and a signed URL may be fetched by a store or a browser), but either the name or the event should move |

### Unchanged

R65, R67, R71, R75; and the product decisions R5, R7, R13, R16, R36, R41,
R52, R53, R58, R66, R68, Q4.
