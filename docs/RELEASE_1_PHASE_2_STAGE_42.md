# Release 1, Phase 2 — Stage 42: the two endpoints partition the store

**Status: complete.** Risk **R85**. Four avenues probed, three of them
clean, and the clean ones are most of what this stage learned.

---

## 1. Scope

Stage 41 ended by naming its own gap: the capability surface had been
checked for *who may call it* and only one of its four endpoints had
been checked for **state**. This stage checked the other three.

| Probed | Result |
|---|---|
| `shares/{token}/` — does a dead share still answer? | **correct**, see §2 |
| soft deletes — what still returns a row in the bin? | **correct**, see §3 |
| `files/{token}/` — does one object's token open another? | **defect**, §4 |
| the export endpoint, the other direction | correct — Stage 17 holds |

---

## 2. The share endpoint was already right

It is described in `docs/WALLET.md` as the most security-bearing thing
in the product, and the code earns that. The query filters
`document__deleted_at__isnull=True`, so a deleted document's share is
gone; `shares.state_of` covers expiry, revocation and view exhaustion;
the view counter is a **conditional UPDATE**, so two strangers racing
for the last view is a loss rather than an over-run; and every dead
state returns one answer through one function, so nobody can learn which
tokens were once real.

The file links it hands a stranger expire in minutes rather than lasting
as long as the share, and the docstring says why: *"a stranger who keeps
the URL from a page they loaded cannot use it tomorrow."*

Nothing to do. Recorded because *checked and correct* is a different
statement from *not checked*, and only one of them is worth writing
down.

## 3. Soft delete is a bin, and it says so

A soft-deleted document, note, folder and recording are all still
returned by their **detail** endpoints and all still appear in the
account export — which looks alarming in a sweep and is right. Soft
delete here is a bin the owner can restore from, so the lists exclude
them, the details keep them, and **every payload reports `deleted_at`**,
so no client has to guess. The export includes them because they are
still data the account holds, with the same marker.

What a sweep of endpoints cannot tell you is which of those is a leak,
and the answer came from reading the payloads rather than from the
sweep.

---

## 4. The defect

`GET /api/v1/files/{token}/` served **anything** a valid signature
named. The account export's own download token, pasted onto that path
instead of `account/export/{token}/`, returned:

```
account/export/{token}/   200   4666 bytes   (the plaintext, opened)
files/{token}/            200   6316 bytes   (the sealed envelope)
```

and the audit trail recorded `export_downloaded` **once** — for the
first. The second wrote nothing.

**Not a plaintext leak.** The object is sealed and `fieldcrypt` keys do
not travel with it, so what `files/` handed over was bytes nobody can
read. That is why this is low severity, and also why it is strange:
there is no good reason for this service to serve an envelope it is the
only thing capable of opening.

**What it actually was: a copy of somebody's data leaving unrecorded.**
`export_downloaded` means *a copy of everything you hold left this
server*, it is written in one place, and there were two ways out.

### The shape of it

Stage 17 fenced `account/export/{token}/` against a key that is not an
export, and wrote that down as the reason an unauthenticated endpoint
that **decrypts** is defensible. It drew half a line. The other half —
`files/` must not serve an artefact — was never drawn, so the two
endpoints overlapped instead of partitioning.

### The fix

`files/{token}/` refuses a key that an **artefact** claims, through
`uploads.is_an_artefact` — against the registry Stage 41 built for a
different question (*may this key still receive bytes?*). Asked of the
registry rather than of `AccountExport` by name, so an artefact added
later is fenced out the day it exists rather than the day somebody
remembers.

The direction matters and I got it wrong first; §6 is that.

The refusal is `storage.file.missing` and not a new code. The sentence
is true from that endpoint's point of view — there is no *file* at that
key — and a code meaning *there is an artefact here* would tell a caller
something about a key this endpoint has no business describing.

---

## 5. The gates

| Gate | Broken by | What it said |
|---|---|---|
| **the export is not served by `files/`** | the fence removed | *assert 200 == 404* |
| **the trail is not bypassed** | the same | *the bytes did not leave* |
| **and a real scan still is** | — | the property the fence must not break: this is how a scan, a meeting's audio and a **share**'s images are fetched |

---

## 6. Three mistakes of my own

**I nearly recorded a false "no defect".** My first three attempts to
test this all returned 404 and all for reasons in the probe, not the
product: the token *contains a slash* (the key is `{owner}/{random}`, and
the route uses `<path:token>`), so splitting on `/` mangled the
signature; then the trailing slash came along with it; then I had the
scan route wrong. A probe that is broken in the direction of *"looks
secure"* is the most expensive kind, because it ends the investigation.

What saved it was noticing that the refusal code was
`storage.link.invalid` — *the signature did not verify* — which is not
what a deliberate fence would say. **A refusal is evidence about the
mechanism, not just about the outcome**, and reading the code rather
than the status is what turned three false negatives into the finding.

**And the first fence was drawn in the wrong direction.** I wrote it as
*`files/` serves a key only if a **ticketed** table claims it* — which
reads as the stricter rule, and broke **six tests** in
`tests/test_api_files.py`. That file exists to drive the seam's own flow
— ticket, PUT, fetch — **without a feature**: the storage endpoints were
built and reviewed a stage before any row recorded a document, and that
independence is its whole point. My rule had quietly made the endpoints
unusable except through the wallet or the recorder.

It was also the wrong rule on its own terms. `files/` is a byte
endpoint; what it must refuse is the one thing another endpoint owns,
not everything it cannot vouch for. It asks `is_an_artefact(key)` now,
against the same registry, and `NEVER_TICKETED` carries the model and
the column so it can be queried rather than only read. Coverage is
unchanged, because `tests/test_uploads.py` already fails the build on a
`storage_key` table in neither list — so there is no third option for a
future artefact to fall into.

**Caught by running the full suite before committing**, which is the one
process change Stage 40 was worth. A subset of the four suites I thought
were affected would have been green.

**And the trail test was vacuous.** `assert after == before` passes for
an unrecorded fetch that *succeeds* just as well as for one that is
refused — so written on its own it was green with the fence removed. It
asserts the 404 first now, and the comment says why. That is Stage 37's
lesson in miniature, caught here by breaking the fence rather than by
reading, which is the whole reason this project breaks its gates.

---

## 7. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2664 passed, 22 skipped** (2661 before: 3 new). Second attempt — the first fence failed six tests, §6 |
| `flutter` | not run — no Dart file changed |
| Migrations | none |
| Both languages | no new refusal — an existing code is reused, deliberately |
| Line endings | LF, no doubled CR |

---

## 8. Architectural decisions

### D317 — A byte endpoint refuses what another endpoint owns, not everything it cannot vouch for

The direction of a fence matters. *Serve only what a feature claims* and
*refuse what an artefact claims* sound equivalent and are not: the first
makes the storage seam depend on the features it was built to be
independent of.

### D314 — The two unauthenticated download endpoints partition the store

One serves a feature's files, the other serves artefacts. Neither serves
both. Half of this was Stage 17's; the other half is enforced now.

### D315 — The partition is asked of the registry, not of a model name

`uploads.TICKETED` already enumerates what a feature stores. Naming
`AccountExport` in `files.py` would have fenced out today's artefact and
not tomorrow's.

### D316 — A fence reuses an existing refusal when the existing one is true

`storage.file.missing` says there is no file at that key, which is
exactly what is the case. A new code would have been a more precise
description of something this endpoint should not describe.

---

## 9. Findings

### Three of four avenues were clean, and that is the result

The share endpoint, the soft-delete surface and the export's own fence
are all correct, several of them thoughtfully so. A stage that reports
*nothing found* three times and *one thing found* once is a more honest
account of this codebase than one that finds a defect everywhere it
looks — and the three clean answers are now written down, which they
were not before.

### A capability model answers "who" and is silent about "what and when"

This is the second stage running to find a defect in the gap a signed
URL leaves. Stage 41: *for how long is this token good?* — until the
file is confirmed, now. Stage 42: *what may this token name?* — only a
feature's file, now. The pattern is worth stating:

> **A signature proves a request came from us. It says nothing about
> what the thing it names is, or what state that thing is in.**

Both halves need an owner, and in both cases the owner turned out to be
a registry in `lifepilot_api/` rather than a check at the edge.

---

## 10. Outstanding

- ~~`files/{token}/` serves any feature file of the owner's, so a token
  minted for a scan will fetch a recording's audio.~~ **Wrong, and
  corrected in Stage 43**: a token is a signature over *one key*, so it
  names one object and cannot be pointed at another. What is generic is
  the *endpoint*, not the capability. Stage 43 also checked the premise
  underneath — that nothing signs a key a caller chose — because
  `FileDownload` derives the owner **from the key** and then checks the
  key against it, which is circular, leaving the signature as the only
  authority. `ticket()` takes no key at all (it calls
  `new_key(request.user.pk)` itself) and `url()` checks the key against
  the **row's** owner, so there is no path by which a caller influences
  what gets signed.
- A soft-deleted document's scan still downloads for the remaining life
  of a link issued before the delete. Five minutes, by the same
  capability reasoning stated everywhere else.
- R65, R67, R71, R76 (the notify half), R81, R83's second half unchanged.

---

## 11. Decision log additions

D314 — the two unauthenticated download endpoints partition the store.
D317 — a byte endpoint refuses what another endpoint owns, not everything it cannot vouch for.
D315 — the partition is asked of the registry, not of a model name.
D316 — a fence reuses an existing refusal when the existing one is true.

---

## 12. Risk register

### Closed

**R85** — `files/{token}/` serves a key only if a feature claims it, so
the export's bytes leave by the one path that opens them and records
that it did.

### Added

None.
