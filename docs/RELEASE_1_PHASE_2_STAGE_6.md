# Release 1, Phase 2 — Stage 6: Notepad's backend

**Status: complete.** 1,929 Python tests passing (187 of them this
stage's), 22 skipped, both languages complete, `manage.py check` clean, and
nothing that existed before this stage changed except four additive edits
named in §2.

Module B's backend. Folders as a tree, notes, tags, links to wallet
documents, reminders, search that narrows, and the server half of autosave.

---

## 1. The acceptance gate, met

The roadmap set three conditions for this stage. Each has a test named after
it:

| Gate | Where it is held |
|---|---|
| **Folder cycle refused** | `test_api_notes.py::TestFolderCycles` — a folder inside itself, inside its own child, inside a grandchild, and the tree left untouched after each refusal. `test_notes.py::TestCycles` holds the same rule without a database |
| **A second search word narrows on both engines** | `test_api_notes.py::TestSearch::test_a_second_word_narrows`. **Both engines were run**, not deferred: every HTTP test passes against PostgreSQL 17 as well as SQLite, and so do the 122 isolation tests, and `tests/test_notes.py` and `tests/test_api_notes.py` are now in `ci.yml`'s PostgreSQL job for the two reasons that put the wallet there — `icontains` is `ILIKE` on one engine and `LIKE` on the other, and the reminder ordering asks for nulls last |
| **Soft delete hides without destroying** | `TestDeletingANote::test_it_hides_without_destroying` plus the restore, and `TestDeletingAFolder` for the harder half — a folder whose contents **move up** rather than going with it |

---

## 2. Files

### Added — `backend/notes/`

| File | Lines | What it is |
|---|---|---|
| `limits.py` | 94 | Every ceiling, with the argument for each |
| `folders.py` | 183 | The tree: cycles, depth, subtree height, breadcrumbs |
| `tags.py` | 95 | What a tag is, and when two are the same one |
| `search.py` | 94 | What the words are. Deliberately not how they match |
| `reminders.py` | 99 | The window, the four states, what is due |
| `models.py` | 340 | `Folder`, `Note`, `Tag`, `NoteDocument` |
| `apps.py`, `migrations/0001_initial.py` | 70 | |

Five of the seven import no Django — decision D67's division, and
`test_notes.py::TestTheRulesImportNoFramework` is what keeps it true.

### Added — elsewhere

| File | What |
|---|---|
| `backend/api/notes_views.py` | 1,201 lines. Eleven endpoints, every derived figure, and one place that reads a form |
| `tests/test_notes.py` | 64 tests, no database |
| `tests/test_api_notes.py` | 106 tests over HTTP |
| `docs/NOTES.md` | The feature's design record |

### Changed — existing files

Four, all additive:

1. **`backend/audit/models.py`** + `audit/migrations/0003` — nine events:
   four for a note, two for an attachment, three for a folder. A draft save
   is deliberately **not** among them.
2. **`src/lifepilot/refusals.py`** — thirteen `notes.*` codes in both
   languages.
3. **`backend/api/urls.py`** and **`lifepilot_api/settings.py`** — eleven
   paths, the `notes` app, and `LIFEPILOT_DRAFT_RATE`.
4. **`tests/test_isolation.py`** and **`tests/test_api_refusals.py`** — the
   two reflection suites, taught about the new endpoints, the new models and
   the new rule modules. Both **failed first**, which is what they are for.

`CLAUDE.md`, `docs/API_REFERENCE.md` and `docs/BACKEND_SETUP.md` describe
what is now there.

---

## 3. Architectural decisions

### D128 — a note's body is stored in the clear

The wallet encrypts a document number (D76) and a scan's OCR text (D112).
The instinct says encrypt a note too, and the instinct is wrong here for one
reason: **the directive asks for search**, this stage's gate is *"a second
search word narrows"*, and a database cannot search what it cannot read.

The alternative is not "encrypted and searchable". It is a server that
decrypts every note in an account to answer every query — more exposure
than storing them readable, not less, and slower.

What protects a note instead: a manager with no unscoped accessor, no note
content anywhere in the audit trail (there is no free-text column to put it
in), no shareable note at all, and the same account boundary as everything
else.

**R41** records the trade: if note bodies must be encrypted, search narrows
to the title and the tags, and the gate changes. That is a product decision,
and it is yours rather than mine.

### D129 — deleting a folder moves what was in it

Three options, and the other two are worse:

- *Refuse to delete a folder that is not empty* — makes somebody empty it by
  hand to do the thing they asked for.
- *Delete the contents too* — loses a page of somebody's writing because
  they tidied.
- **Move the children up one level, then soft-delete the folder.** A folder
  is a container, and tidying a container should not take what was in it.

### D130 — a draft is a separate pair of columns, not the body

Decision D74 said *"a local draft plus a cheap `PUT /notes/{id}/draft/`"*;
this is what the server half turned out to need.

`draft_title`/`draft_body`/`draft_saved_at` beside `title`/`body`, because
autosaving into `body` would make recovery impossible — there would be
nothing left to recover *to*. Three consequences, each deliberate:

- the draft endpoint **does not touch `updated_at`**, so a list ordered by
  what was touched last does not reshuffle every three seconds while
  somebody types;
- it writes **no audit entry**, because a keystroke batch would bury every
  entry that means something;
- `has_draft` reads the timestamp and not the text, so **an emptied draft is
  still a draft** — somebody who selected everything and deleted it has made
  a change worth recovering.

### D131 — autosave gets its own throttle scope

`LIFEPILOT_DRAFT_RATE`, 120/min. Decision D79 says a per-view ceiling
*replaces* the default floor rather than stacking with it, which is what
makes this worth declaring: without it, ten minutes of typing would spend a
third of the account's whole 180/min allowance on drafts and the rest of the
app would start refusing them.

### D132 — the matching rule is not in the rule module

`notes/search.py` decides **what the words are** and says, in one sentence,
what matching them means. The `Q` objects live in the view.

That looks like the wrong split until the reason is stated: the matching is
the part that will change when PostgreSQL gets a `tsvector` column and
SQLite keeps `LIKE`. That is a `dialect.py`-shaped problem, and putting it
in a framework-free module would be putting a dialect decision somewhere
that cannot see the dialect.

### D133 — no full-text index, and no stemming

Three reasons, in order of weight: two engines (PostgreSQL's `tsvector` and
SQLite's FTS5 are not each other, and Rule 4 wants the same SQL on both);
two languages (English stemming applied to Kiswahili hides *mikutano* while
claiming to help); and scale (a person's notes are hundreds of rows).

---

## 4. Findings, and what was done about each

### A localization gap, found by writing one test

`POST /folders/` with a blank name answered **"This field may not be
blank."** in English to a client that asked in Kiswahili.

The cause is not a missing translation — the catalogue has `field.blank` in
both languages. It is that a view which returns `Response(form.errors)`
**skips the exception handler**, and the handler is what maps DRF's codes
onto this project's catalogue. A view that *raises* is worded correctly,
which is why `/transactions/` has always answered in Kiswahili and this did
not.

Fixed here by `api/notes_views._read`, which is the one place a form is
built: it passes the language into the form's context — `Refusing` needs it
for the three refusals only a form can word — and raises instead of
returning. Four tests hold it, including the one that proves a length limit
says its number *in Kiswahili*.

**The same gap is still open in `api/documents.py`**, which returns
`form.errors` directly. It is recorded as **R42** rather than fixed: the
change is one line per call site and it belongs in a stage that is allowed
to touch Stage 2's code. The wallet's own refusals are unaffected — those
are checked in the view and worded from the catalogue.

### A ceiling that nothing enforced

`MAX_TAGS_PER_ACCOUNT` was declared with an argument for its existence and
no code reading it, which makes it a comment rather than a limit. Now
enforced with `notes.tag.too_many`, and only a **new** tag can hit it —
reusing one that already exists is always allowed, whatever the total.

### A reverse accessor that collided with a text column

`Note.documents` wanted `related_name="notes"`, and `wallet.Document`
already has a `notes` field — the owner's free text *about* the document.
Two meanings of the same short word; the accessor gave way and is
`document.in_notes`. Django's own system check caught it before any
migration existed, which is the system check earning its place.

### A test that was wrong about its own fixture

`test_a_move_is_judged_by_the_whole_subtree` built a six-deep chain whose
ids collided with the sample tree's, so the merged map was five levels deep
instead of nine and the assertion failed against correct code. Rewritten
with ids of its own. Worth recording because the failure looked exactly like
a bug in `folders.depth_after`, and was not.

### Kiswahili: a note is a *dokezo*

The first draft of the refusals called a note a *wazo* — an idea or a
thought, which is not what a written note is. Corrected before anything
else was built on the word, since Stage 7's ARB strings will follow it.

---

## 5. What the reflection suites demanded

Both failed first, and both failing is the point of having them.

- **`test_isolation.py`** listed all eleven new paths as unclassified until
  each was put in a bucket: three swept by the list test, eight driven as
  two accounts by seventeen new tests at the end of the file. The model walk
  needed nothing — it already included `"notes"` in its app tuple, so the
  four new models were checked for a scoped manager the moment they existed.
- **`test_api_refusals.py`**'s dead-entry scan would have called the new
  codes unused, because the rule modules name some of them as constants
  (`folders.CYCLE`, `reminders.TOO_FAR`) and nothing was reading
  `backend/notes`. Added to both scans.

The seventeen isolation tests include the one this stage made possible for
the first time: **a note of mine cannot be given a document of somebody
else's**. That is the only place in the product where two features meet, and
the only place where two ownership questions have to be asked rather than
one.

---

## 6. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | 1,929 passing, 22 skipped (was 1,742) |
| `pytest` on **PostgreSQL 17** | 102/102 then 106/106 for `test_api_notes.py`, and 186/186 for `test_notes.py` + `test_isolation.py` together. The search, the nulls-last ordering, the folded-tag constraint and the `LIKE`-wildcard escaping all behave the same on both |
| `manage.py check` | No issues |
| `manage.py makemigrations --check` | Nothing further to generate |
| Both languages complete, no dead codes | `test_api_refusals.py`, `test_phrases.py` passing |
| Folder cycle refused | §1 |
| A second search word narrows | §1 |
| Soft delete hides without destroying | §1 |
| Rule 5 in the ORM | `test_isolation.py`: four new models, all `OwnedManager`, both manager names |
| Cross-account | 404 on every note and folder verb; a folder, a note and a document each cannot be reached, filed into, moved under or attached across accounts |
| No content in the audit trail | A title and a body are absent from the history of the note they belong to |
| Existing behaviour unchanged | The 1,742 tests that existed before this stage still pass |

---

## 7. Outstanding, and what it blocks

| # | What | Who owns it |
|---|---|---|
| **R41** | *(new)* A note's body is **not encrypted at rest**, so search can work. If that is the wrong trade, search narrows to the title and tags | **A product decision, yours** |
| **R42** | *(new)* `api/documents.py` returns `form.errors` directly, so a DRF-level field refusal answers in English whatever `Accept-Language` asked. One line per call site | A stage allowed to touch Stage 2's code |
| **R43** | *(new)* `icontains` folds case for ASCII on SQLite and by locale on PostgreSQL. English and Kiswahili are ASCII so the two agree today; a language with diacritics would find them disagreeing | Accepted, documented in `docs/NOTES.md` |
| **R44** | *(new)* Nothing purges a soft-deleted note or folder. The wallet has the same gap; both need the same scheduled job, and it belongs where the bytes are removed | Open, and shared with Module A |
| **R7** | Offline. A list carries an excerpt and not a body, so a client cannot fill a cache from one request | Still open |
| **R36** | Keep `/api/v1/shares/` out of the proxy access log | Deployment |
| **R38** | The dashboard overflows at 2.0× text | A hardening stage |
| **Q4 / R10** | Hosting region, and the data-protection assessment | Before shipping |
| **R5 / R13** | Before Stage 9 | Before Stage 9 |

---

## 8. Decision log additions

| # | Decision | Status | Note |
|---|---|---|---|
| D128 | A note's body is stored in the clear, so that search can narrow | **Implemented** | §3. Creates R41 |
| D129 | Deleting a folder moves its notes and child folders up, then soft-deletes it | **Implemented** | §3 |
| D130 | A draft is its own pair of columns; it does not touch `updated_at` and is not audited | **Implemented** | §3. Implements D74's server half |
| D131 | Autosave has its own throttle scope | **Implemented** | §3, following D79 |
| D132 | `notes/search.py` decides the terms; the view decides the matching | **Implemented** | §3 |
| D133 | `LIKE` over title and body, no full-text index, no stemming | **Implemented** | §3 |
| D134 | A form is read in one place, with the language in its context and DRF's refusals raised rather than returned | **Implemented** | §4. Exposes R42 |
| D135 | Attaching the same document twice answers 200 rather than refusing; detaching something already detached answers 204 | **Implemented** | A retry after a dropped connection should not meet a refusal for having succeeded |

---

## 9. Risk register additions

| # | Risk | Status |
|---|---|---|
| **R41** | *(new)* Note bodies unencrypted at rest, deliberately, so the search the directive asks for can work. The exposure is a database read; the alternative is decrypting every note per query | **Open as a product question** |
| **R42** | *(new)* DRF-level field refusals in `api/documents.py` answer in English regardless of `Accept-Language`. Small, real, and in code this stage was not asked to touch | **Open** |
| **R43** | *(new)* Case folding in search differs between the engines for non-ASCII text | Accepted |
| **R44** | *(new)* No purge for soft-deleted notes, folders or documents | **Open**, shared with Module A |

---

**Stage 6 is complete.** A person's folders, notes, tags, attachments,
reminders and drafts all exist on the server, every endpoint 404s across
accounts, every refusal is written in both languages, and the search
narrows on both engines.

**Stage 7 — Notepad in the app — starts on your instruction.** The editor
with autosave and recovery, the folder tree, tags, attached documents and
reminders. Stage 5's shape carries over almost unchanged: a repository pair
held to this server by a Python test that reads the Dart, a layout sweep
instead of a golden, and an architecture test for this module's own version
of Rule 1 — which here means `excerpt`, `reminder_state`, `depth` and
`note_count` never being worked out in Dart.
