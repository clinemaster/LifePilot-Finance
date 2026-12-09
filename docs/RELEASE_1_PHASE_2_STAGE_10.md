# Release 1, Phase 2 — Stage 10: minutes, approval and export

**Status: complete.** 2,421 Python tests passing (215 of them this stage's:
139 in `tests/test_minutes.py`, 71 in `tests/test_api_minutes.py`, 5 in
`tests/test_isolation.py`), 2,004 Flutter tests unchanged and passing, both
languages complete.

A transcript becomes minutes somebody checks and signs. Decisions, action
items and open concerns — **each one pointing at the sentence it came
from** — a body the reviewer writes, an approval that files the result in
the Notepad, and a file they can keep.

The whole stage turns on one sentence, which is the assistant's own rule
grown up:

> **A provider may summarise segments it was given, and every extracted
> item points at one.**

---

## 1. The acceptance gate, met

| Gate | Where it is held |
|---|---|
| **Every generated item cites a segment** | `tests/test_minutes.py::TestEveryItemCitesASegment` — twelve tests on `minutes.resolve`, including index 400 of a 12-segment meeting, a negative index, `True` (an integer in Python), and a provider whose good items survive its invented ones. `tests/test_api_minutes.py` then drives a **fabricating provider** through the real path and asserts its two bad items never reach a row |
| **Approval is idempotent** | `TestApproval::test_approving_twice_returns_the_same_note` — 201 then 200, the same `note_id`, and **one** note in the Notepad |
| **An approved minute appears in Notepad** | `test_the_approved_minutes_appear_in_the_notepad` — asserted through `GET /notes/`, because *appears* is about what somebody can see, not about a database row |

Plus the two every stage in this phase carries:

| | |
|---|---|
| **Nothing crosses accounts** | `tests/test_isolation.py` — five tests, including *my* minutes with *their* item id, and both accounts approving so that each notepad holds only its own meeting |
| **Both languages** | 15 refusal codes and 18 export headings, each with a sentence in both; `test_phrases.py` and `test_api_refusals.py` enforce it, and the Kiswahili cue list is asserted **not** to be a copy of the English one |

---

## 2. Files

### Added — `backend/meetings/`

| File | Lines | What it is |
|---|---|---|
| `minutes.py` | 375 | What minutes are, and the citation gate. No Django |
| `cues.py` | 250 | How a sentence announces itself, in both languages. No Django |
| `export.py` | 328 | The record as a file. No Django |
| `draft.py` | 414 | The sixth provider seam, and the `Kind.MINUTES` handler |
| `migrations/0002_minutes.py` | — | Two tables, two indexes |

### Added — elsewhere

| File | Lines | What it is |
|---|---|---|
| `backend/api/minutes_views.py` | 799 | Five endpoints |
| `tests/test_minutes.py` | 789 | 139 tests, no database |
| `tests/test_api_minutes.py` | 1,229 | 71 tests over HTTP |

### Changed

| File | What changed |
|---|---|
| `backend/meetings/models.py` | `Minutes`, `MinutesItem`; the docstring now says five tables |
| `backend/meetings/apps.py` | Registers both handlers |
| `src/lifepilot/refusals.py` | 15 `meetings.minutes.*` and `meetings.export.*` codes |
| `src/lifepilot/phrases.py` | 18 export headings; the docstring admits a third interface |
| `backend/audit/models.py` | Four events, and `0005_minutes_events` |
| `backend/lifepilot_api/settings.py` | The minutes provider and its daily limit |
| `backend/api/urls.py` | Five paths |
| `tests/test_isolation.py` | Five tests, and the new paths classified |
| `tests/test_jobs.py` | The unhandled-kind example moved to `EXPORT`; the map now expects four |
| `tests/test_phrases.py` | The dead-phrase scan reads `backend/meetings/` |
| `tests/test_meetings.py` | Its architecture test now delegates to the stricter one (§4) |
| `docs/MEETINGS.md` | §12–17 |
| `docs/API_REFERENCE.md`, `docs/BACKEND_SETUP.md`, `CLAUDE.md` | The endpoints, two settings, six seams |

Nothing existing changed behaviour.

---

## 3. Architectural decisions

### D160 — An item is a sentence **and** a citation, or it is nothing

`minutes.resolve` takes a provider's items and returns the ones that cite
a real segment, plus a count of the ones that did not. Three layers, and
the last one is the database:

| | |
|---|---|
| `minutes.resolve` | drops a bad citation before anything is written |
| `MinutesItem.source_segment` | `NOT NULL`, no default — nothing can write a row without one |
| `on_delete=PROTECT` | a cited segment cannot be deleted while the item exists |

**Dropped, not flagged.** A flagged item still appears in the minutes, and
a reader scanning a list does not read flags — they read items. The only
version of *every item cites a segment* a reader can rely on is the one
where an item that does not, is not there.

`True` is specifically not a citation of segment 1, though it is an
integer in Python. That is the same class of bug as Stage 9's
`consent.given` reading `1` as yes, and it is guarded the same way and for
the same reason: a confident wrong reference in front of a reader is worse
than an absent one.

**`PROTECT`** is for a future that does not exist yet — nothing deletes a
segment today. It is there so that if something ever does, the database
refuses to leave a citation pointing at nothing, rather than somebody
finding it in a review screen.

### D161 — Nothing may add an item by hand

`PATCH /minutes/{id}/` edits items. It cannot create one.

A hand-added item would be the one row in the minutes with nothing behind
it, and **a reader cannot tell by looking which rows are evidenced**. The
gate has to be absolute to be worth anything. Somebody who wants to add
something writes it in the body, which is markdown, freely editable, and
obviously a person's own words.

### D162 — `uncited` is counted, logged, and not shown

*How often a provider fabricates a citation* is the single number that
decides whether it is fit to use, and a number nobody records is a
question nobody can answer. So it is on `Drafted` and in the log line.

It is **not** in the payload: the user has no action to take about it, and
a field saying *"two of this model's claims were invented"* would be the
server asking the reader to audit the provider.

### D163 — The default drafter is extractive, and writes no prose

`local` picks the sentences that announce themselves — `cues.py`, both
languages — labels them, and cites the segment each one *is*.

Weaker than a model summarising a meeting, and real: the same bargain
every other default in this project makes. It is also **the only kind of
draft whose citations cannot be wrong**, because an extractive item is a
segment — which makes it the provider the gate can be tested against
honestly.

What it misses is written down rather than hidden: a decision reached by
everybody nodding is one no cue phrase can see. The honest claim is *the
minutes it drafts are a start*.

**The body is left empty on purpose.** A paragraph saying *"this meeting
produced three decisions"* is true and useless; the provider can find what
was said, and only somebody who was there can say what the meeting was
about. An empty body is also what makes the review screen obviously a
draft.

### D164 — An action outranks a decision, which makes a loose cue dangerous

*"We agreed Juma will send the quotation by Friday"* is both, and it is an
**action**: the decision is in the body either way, and an action with
nobody assigned is the thing that gets forgotten.

Which means a loose cue does not merely add a wrong item — it **relabels a
right one**. `"is to"` was in the action list and had to go (§4).

### D165 — `risk` is a kind, and `dropped` is a state

A meeting whose minutes record four decisions and no unresolved concerns
is a meeting nobody will revisit, and the thing left hanging is usually
the thing worth finding later.

`dropped` is a state rather than a deletion for the mirror reason: an
action somebody decided not to do is part of the record, and an item that
vanished would leave the minutes saying the thing was never raised.

### D166 — A responsible name is a name, never an account

*"Juma"* in a meeting is a name somebody said. Being wrong about **which
Juma** in a document people act on is worse than leaving it as written —
the same reason `speaker_label` is `S1` and never a person.

The local provider finds one only after an explicit marker and takes the
capitalised words after it. There is deliberately **no fallback to the
speaker** and no guess from the first capitalised word, which would make
*"Friday"* the responsible party. A reviewer who sees a blank fills it in
from the citation in one tap.

### D167 — Approval writes a note, and the Notepad is the right place

Decision D73 settled that the Notepad is where somebody's own writing
lives, and minutes are writing somebody has now taken responsibility for.
A separate *approved minutes* list would be a second inbox for documents,
searchable by different rules and reached from a different screen — and
the one thing a person wants to do with approved minutes is find them
later, which the Notepad already does.

`notes.models.Source.MINUTES` was named in Stage 6 for exactly this.

The note body is the **export** renderer's Markdown, so a note and a
downloaded file cannot drift: two renderers would be two documents.

**Approved minutes are read-only and never re-drafted.** A note has been
made from them and people may have acted on it. Deleting the note does not
undo the approval — `approved_at` and `note` are separate columns because
the approval happened either way.

### D168 — `Minutes` carries an owner column, unlike `Transcript`

Which looks like the duplication §7.1 warns about. It is not: approval
files a row **in another feature**, so the one question this row must
answer without a join is *whose note would this become*. Answering that
through two foreign keys at the moment of writing a third table's row is
how a record ends up filed under the wrong person.

### D169 — An exported file is the third interface on `phrases.py`

Markdown and plain text (D78 — a PDF needs a rendering dependency). The
headings come from the catalogue the CLI and the dashboard use, because an
exported file **has no translation files of its own**, which is the reason
the mechanism was built the way it was: *one module serves a DRF view, a
`print()`, an HTML template* — and now a file somebody keeps.

A heading is prose and is translated. The body, the items and the
transcript are never touched: translating an action item would be
rewriting what somebody said.

**The transcript is off by default.** An export is the document somebody
forwards, and ninety minutes of verbatim speech attached to a one-page
summary is how other people's words end up in an email thread nobody meant
to send them to.

### D170 — There is no endpoint that drafts and approves at once

The directive asks for *review-and-approve*, and what that means in
practice is that nothing a model wrote becomes a record until a person has
read it. A client that wants one call is a client that wants to skip the
reading. Guarded by a test that reads the URL table, the same way Stage
9 guards the absence of a start-recording endpoint.

### D171 — The minutes job costs **segments**, not minutes of audio

A transcription provider reads the recording and is billed by its length.
A drafting provider reads the **transcript**, so its length is what it is
billed for: ninety minutes of two people talking fast costs more to
summarise than ninety minutes of silence, and the cost column should say
so.

---

## 4. Findings, and what was done about each

**`?format=` was DRF's, not ours.** `URL_FORMAT_OVERRIDE` defaults to
`"format"`, so DRF read the query parameter before the view ran and raised
**404** for anything that is not one of its renderers. `?format=pdf`
answered *"that recording does not exist"* — a worse answer than the
refusal the endpoint exists to give — and `?format=json` quietly selected
DRF's JSON renderer and never reached the view at all. Caught by a
parametrised test expecting 400 for five unsupported formats and getting
404 for four of them.

Fixed with a content-negotiation class **on that one view**. Turning the
setting off globally would change how every other endpoint negotiates, and
the export is the only view in the product that answers with a raw
`HttpResponse` and uses no renderer, so there is nothing for negotiation
to decide.

**An item edit with no `id` was a 500.** The inner form was built with
`partial=True`, which made `id` optional — and `id` is not a field being
changed, it is the key saying *which row*, so `changes["id"]` raised
`KeyError`. Every other field on that form is already optional, so
partial was doing nothing except removing the one requirement that
matters. It is also how a client would have discovered that items cannot
be created: by crashing the server rather than by being told.

**`"is to"` relabelled decisions as actions.** *"The decision is to proceed
in January"* came out as an action, because `"is to"` was in the action cue
list and an action outranks a decision (D164). A cue that fires on ordinary
sentence construction is not a cue. Removed, with the reasoning next to
the list, and that is the finding this stage's cue tests existed to
produce.

**A code assembled at runtime is invisible to the dead-phrase scan.** The
export built its kind headings as `f"meetings.export.{kind}s"`, and four
item labels sat inside single-quoted f-strings where the scan — which
looks for a **double-quoted** literal — could not see them. `phrases.py`
says this out loud and the test caught it anyway. Now a `HEADINGS` map and
four labels pulled out to their own statements.

**The dead-phrase scan did not read the new app**, the same gap Stage 9
found in the refusal scan. `backend/meetings` added.

**The Stage 9 architecture test broke on a new module.** It listed the
modules allowed to import Django, so adding `draft.py` failed it — and the
Stage 10 version is stricter (it asserts *which* modules were checked, so a
rule module nobody notices fails it too). The Stage 9 one now delegates,
because a property held in two places is a property that will be held
differently.

**Two test expectations were simply wrong**, and both are worth recording
because they were wrong in opposite directions. A citation timestamp was
asserted as `2:34` when the sentence was nine seconds in — a copied
literal. And a single job failure was assumed terminal, when a failed job
with attempts left goes back to `queued`: there is no *retrying* state, so
the honest answer to *"are my minutes ready?"* is still *wait*. That one
became two tests, one for each state.

**An empty `?format=` is an absent value, not an unrecognised one**, so it
takes the default — the same line `languages.normalised` draws. Decided
rather than discovered, when the parametrised refusal list included `""`.

---

## 5. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2,421 passed**, 22 skipped |
| `manage.py check` | 0 issues |
| `manage.py makemigrations --check` | no changes pending |
| `flutter analyze` / `flutter test` | unchanged by this stage |
| Both languages, no dead keys | `test_phrases.py` (now reading `backend/meetings/`), `test_api_refusals.py` |
| Cross-account isolation | every new path classified; five new tests, including the cross-feature write |
| No content in logs | `TestWhatIsNeverWrittenDown` — no minutes, no transcript, no title, and no free-text audit column |
| Rule 3 (no framework in the rules) | `test_minutes.py` walks `backend/meetings/*.py` and names the seven modules that must stay framework-free |

Not run this stage: the PostgreSQL pass. The two new tables are Django's
runner's, so **no engine migration and `SCHEMA_VERSION` untouched** — the
same position as Stage 9, and it should still run before shipping.

---

## 6. Outstanding, and what it blocks

| | | |
|---|---|---|
| **R5** | Unit economics. This stage makes drafting cost *measurable* (segments) and does not answer it | **Before Module C ships** |
| **R13** | Recording consent for people who are not the user | **Before Module C ships** |
| **R16** | Kiswahili long-form transcription quality — and now Kiswahili **cue coverage** as well: the cue list is a guess at how meetings in this market announce themselves, and real audio is the only thing that can check it | **Before Stage 11 is worth building** |
| **R49** | A transcript is stored in the clear — and now so are the minutes drawn from it | Same assessment as R10 |
| **R52** | *(new)* The extractive drafter will miss decisions nobody announced. Stated in the docs; a real exposure to a user's expectations | Accepted, and the reason a model provider is wanted |
| **R53** | *(new)* `responsible_name` is matched by capitalisation, which is an English-and-Kiswahili-shaped assumption about names | Accepted |
| **PostgreSQL** | The new suites have not run on the second engine from this machine | Before shipping |
| **CI** | Still unverified from here — `gh` is not authenticated | Open |
| **R41, R42, R7, R36, R38, R46, R48, R50, R51** | Unchanged | Open |

### What a reviewer should push on

- **The extractive drafter is a cue-phrase matcher, and its recall is
  unmeasured.** Every test in this stage feeds it sentences that announce
  themselves, because that is what it is for — so the suite proves it finds
  what it looks for and says nothing about how much of a real meeting it
  misses. R52 and R16 are the same question asked twice.
- **`minutes.resolve` trusts `segment_count`.** The gate checks an index
  against a count the caller passed, and the caller is `draft.py`, which
  passes the length of the list it just read. That is correct today and it
  is a contract held by convention rather than by the type system.
- **Approval renders the note once, at approval time.** Editing the note
  afterwards does not change the minutes, and editing the minutes is
  refused after approval — so the two can only diverge by somebody editing
  the note, which is allowed and probably right. It is worth deciding
  deliberately rather than inheriting.

---

## 7. Decision log additions

| # | Decision | Status | Note |
|---|---|---|---|
| D160 | An item is a sentence **and** a citation; bad citations are dropped, not flagged | **Implemented** | §3 |
| D161 | Nothing may add an item by hand | **Implemented** | §3 |
| D162 | `uncited` is counted and logged, never shown | **Implemented** | §3 |
| D163 | The default drafter is extractive and writes no prose | **Implemented** | §3 |
| D164 | An action outranks a decision | **Implemented** | §3, §4 |
| D165 | `risk` is a kind; `dropped` is a state, not a deletion | **Implemented** | §3 |
| D166 | A responsible name is a name as spoken, never an account | **Implemented** | §3 |
| D167 | Approval writes a note in the Notepad, and is idempotent | **Implemented** | §3 |
| D168 | `Minutes` carries an owner column because approval writes across features | **Implemented** | §3 |
| D169 | An exported file is the third interface on `phrases.py`; the transcript is opt-in | **Implemented** | §3 |
| D170 | No endpoint drafts and approves in one call | **Implemented** | §3 |
| D171 | A draft costs segments of transcript, not minutes of audio | **Implemented** | §3 |

---

## 8. Risk register additions

| # | Risk | Status |
|---|---|---|
| **R52** | *(new)* The extractive drafter misses anything a meeting did not announce in words. A user who expects *minutes* and gets *the sentences that said "we agreed"* will be disappointed, and the gap is invisible from the output | Accepted and documented; the reason a model provider is wanted, which is R5/R13/R49 |
| **R53** | *(new)* `responsible_in` finds a name by capitalisation after a marker phrase. That works for English and Kiswahili as written here and is an assumption about names, not a rule about them | Accepted |
| **R16** | Kiswahili long-form quality — now also cue coverage | **Still the thing that decides whether Stage 11 is worth building** |
| **R49** | A transcript in the clear — now minutes too | Open, yours |

---

**Stage 10 is complete, and Module C's backend with it.** A meeting can be
recorded with consent, transcribed, drafted into decisions and actions that
each point at the sentence they came from, corrected by the person who was
there, signed off once, filed in the Notepad where they will be found
again, and exported as a file in either language. Nothing a model claimed
reaches the record without evidence behind it, nothing crosses accounts,
and nothing reaches a log.

**Stage 11 — Module C in the app — starts on your instruction**, and it is
the first stage in this phase whose value depends on an answer nobody has
yet: **R16**. The recorder, the transcript editor and the minutes review
screen are all buildable; whether a Kiswahili meeting comes back as a
usable transcript, and whether the cue list finds what a real meeting
says, are questions only real audio answers. Building the screens first is
defensible — they are needed either way — but worth doing with that open.
