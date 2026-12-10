# Notepad

What somebody writes down, and where they keep it. `backend/notes/` is the
code and `backend/api/notes_views.py` is the HTTP; this is why they are
shaped that way.

**Built in Phase 2 Stages 6 and 7.** Folders as a tree, notes, tags,
links to wallet documents, reminders, search that narrows, server-side
drafts — and the app that writes them, with autosave, recovery and the
phone's own alarms. Module B is complete.

---

## It is a notepad and deliberately not a diary

The directive says so in as many words, and a schema is where that promise
is either kept or quietly broken. So:

- there is **no entry date** and no "one note per day" uniqueness;
- there is **no endpoint that means "today's note"**;
- nothing counts a streak, and nothing notices that somebody stopped.

A note has a created time like any row. Somebody who wants a journal can
make a folder and write notes in it, and the product will never ask them to
or mind if they do not.

---

## Where it lives, and why not in the engine

Decision **D67**, the same test the wallet passed: a note attaches
documents, an approved meeting minute will *write* one (Stage 10), and
`src/lifepilot/` is framework-free by Rule 3. The engine keeps money.

What is not in the Django app is the rules:

| Module | Imports Django? | Holds |
|---|---|---|
| `notes/folders.py` | **No** | The tree: cycles, depth, breadcrumbs, names |
| `notes/tags.py` | **No** | What a tag is, and when two are the same one |
| `notes/search.py` | **No** | What the words are. Not how they are matched |
| `notes/reminders.py` | **No** | The window, the four states, what is due |
| `notes/limits.py` | **No** | Every ceiling, with the argument for each |
| `notes/models.py` | Yes | The four tables |

`tests/test_notes.py` is 64 tests and touches no database. That is the point
of the division: the awkward cases here are all *shape*, and shape is better
checked as a table than through three requests.

---

## Four tables

```
folder                  a tree. name, parent, deleted_at
note                    title, body, folder, source, reminder, draft
tag                     per account, matched folded, shown as typed
note_document           the link to a wallet document (D73)
```

`note` reaches tags through Django's own join table and documents through
`note_document`, which is explicit so the link has a time and so attaching
one is an auditable event rather than a row nobody can date.

Ownership: `Folder`, `Note` and `Tag` carry an owner and an `OwnedManager`
with **no unscoped accessor**. `NoteDocument` carries none and reaches one
through its note — §7.1's rule that *"child tables reach their owner through
their parent, so there is one place to get it wrong instead of five."*

---

## The body is stored in the clear, and that is a decision

A document number is encrypted (**D76**) and so is a scan's OCR text
(**D112**). The obvious next step would be a note's body, and it has not
been taken, for one reason:

**the directive asks for search, and a database cannot search what it cannot
read.** This stage's acceptance gate is *"a second search word narrows on
both engines"*. A server that could search encrypted bodies would be a
server that decrypts every note to answer a query — which is a worse
position than this one, not a better one.

What protects a note instead:

- ownership enforced by a manager that cannot be queried without an owner;
- **no note content in the audit trail** (there is no free-text column to
  put it in), in a share payload (notes are not shareable), or in a log;
- transport security, and the same account boundary everything else has.

Decision **D128**. If note bodies must be encrypted, search narrows to the
title and the tags and the gate changes — that is a product trade, recorded
as **R41**, and not a patch.

---

**Stage 15 sharpened this rather than changing it.** Module C's
transcripts are encrypted at rest now, because nothing searches them — and
a note stays readable because the directive asks for search by name. The
two decisions agree: *encrypt what nothing needs to read, and say so about
what something does.*

The consequence worth knowing is that an **approved** set of minutes is
copied into a note (D167), so its text is in the clear here while the
original is encrypted there. Risk R66, and a user action rather than a
server one.

## Folders are a tree, and the tree is checked

Three things can be wrong with a move, and all three are refusals rather
than surprises:

| What | Code |
|---|---|
| A folder inside itself | `notes.folder.cycle` |
| A folder inside one of its own descendants | `notes.folder.cycle` |
| A move that would make the tree too deep | `notes.folder.too_deep` |

The second is the one somebody meets, because it is what dragging does.

**A move is judged by the subtree and not by the folder.** Moving a folder
moves everything under it, so the question is not *how deep is this folder*
but *how deep would its deepest child end up* — `folders.depth_after`.

**Every walk is bounded.** A parent map that somehow holds a cycle stops at
`MAX_FOLDER_DEPTH + 1` steps and gives up rather than looping, because a
request that found bad data must not hang because of it.

### Deleting a folder moves what was in it

A folder is a container, and tidying a container should not take what was in
it. So deleting one:

1. moves its child folders up to its own parent,
2. moves its notes up to the same place,
3. and then marks the folder itself deleted.

The alternatives were both worse: refusing to delete a folder that is not
empty makes somebody empty it by hand to do the thing they asked for, and
deleting the contents loses a page of somebody's writing because they
tidied.

---

## Search narrows, on both engines

Every term must appear, in the title **or** the body. Typing a second word
is what somebody does when the first gave too much back, so a second word
*narrows*; OR-ing would hand them more results for typing more, which reads
as the feature being broken.

```
GET /api/v1/notes/?search=bajeti mkutano
```

### Why `LIKE` and not a full-text index

Three reasons, in order of weight.

1. **Two engines.** PostgreSQL has `tsvector`, SQLite has FTS5, and neither
   is the other. Rule 4's *"same engine, same SQL"* would be broken by a
   search that only narrows properly on the server.
2. **Two languages.** English stemming applied to Kiswahili is worse than
   none: *mkutano* and *mikutano* are one word to a reader and two to an
   English stemmer, which would hide the second while claiming to help.
3. **Scale.** A person's notes are hundreds of rows. A sequential `LIKE`
   over a few hundred short texts is nothing, and the index this does not
   need is the index nobody has to migrate.

If that stops being true, the replacement is a `tsvector` column on
PostgreSQL with `LIKE` kept for SQLite — a `dialect.py`-shaped problem, and
the reason the matching is **not** written into `notes/search.py`.

### What is the same on both, and what is not

`icontains` is `ILIKE` on PostgreSQL and `LIKE` on SQLite. For ASCII — which
is all of English and all of Kiswahili — the two fold case identically, so
every word this product will be asked to find behaves the same way. A
language with diacritics would find them disagreeing, and that is written
here rather than discovered later.

Two things a client can rely on: a `%` or a `_` in a search is a
**character**, not a pattern (Django escapes them), and a deleted note is
not found.

---

## Tags: matched folded, shown as typed

Is `Work` the same tag as `work`? Yes — matching is on the casefolded form,
which is also what the uniqueness constraint uses, so the two cannot both
exist and then disagree about which notes are tagged.

What is *shown* is the spelling it was first created with, because somebody
who typed `NSSF` meant `NSSF`.

Tags are **per account**: two people may both have `work`, and neither can
tell that the other does.

A submitted list is cleaned rather than refused — blanks dropped, duplicates
folded, `#` and `,` stripped, truncated at ten. A client that sends eleven
has a UI problem; the person typing has a note to save. The one refusal is
the per-account ceiling (`notes.tag.too_many`), and only a **new** tag can
hit it.

---

## Attachments are wallet documents and nothing else

Decision **D73**. One upload path, one OCR path, one quota. A second
attachment table would have been a second of each, and the first bug would
have been a file counting against nobody's storage.

```
POST /api/v1/notes/{id}/documents/      {"document_id": 12}
DELETE /api/v1/notes/{id}/documents/12/
```

**Two ownership questions are asked, not one.** The note must be the
caller's and so must the document: a note of mine pointing at a document of
somebody else's would be a leak with a legitimate-looking row behind it.

An attachment payload carries a name, a kind and an expiry state — and
**no document number, not even the mask**. A note showing an attachment does
not need one, and sending it would put a number in a payload that did not
ask for one (`RELEASE_1_PHASE_1_REVIEW.md` §8.4).

Detaching does nothing to the document. A note is a place a document is
mentioned, not a place it lives.

---

## Drafts: the cheap half of autosave

Decision **D74**. The client keeps a local draft, which is what survives a
dead battery; the server keeps one, which is what survives a new device.

```
PUT    /api/v1/notes/{id}/draft/     {"title": "...", "body": "..."}
DELETE /api/v1/notes/{id}/draft/
```

Four things about it, each load-bearing:

- **A draft is not the body.** `draft_body` is what somebody was typing and
  `body` is what they saved. Autosaving straight into `body` would make
  recovery impossible, because there would be nothing left to recover *to*.
- **It does not touch `updated_at`.** A list ordered by what was touched
  last must not reshuffle itself every three seconds while somebody types.
- **It is not audited.** A draft save is a keystroke batch, and recording
  those would bury every entry that means something under entries that mean
  "still typing".
- **An emptied draft is still a draft.** Somebody who selected everything
  and deleted it has made a change worth recovering, which is why
  `has_draft` reads the timestamp and not the text.

Saving the note clears the draft. It has its own throttle scope
(`LIFEPILOT_DRAFT_RATE`, 120/min) because decision **D79** says a per-view
ceiling replaces the floor rather than stacking with it — without one,
somebody typing for ten minutes would spend a third of their whole request
allowance on autosaves and find the rest of the app refusing them.

---

## Reminders are stored here and delivered by the pipeline

`remind_at` and `reminded_at`, decision **D68**: the notification pipeline
does the delivering, as new templates, and nothing in this app knows
anything about how a notice reaches a phone.

Delivered since Phase 2 Stage 8. `backend/lifepilot_api/sweeps.py` reads
`remind_at IS NOT NULL AND remind_at <= now AND reminded_at IS NULL`,
writes a `note_reminder` notice through `services.record_notices`, and
sets `reminded_at` with a conditional `UPDATE`. `reminded_at` is set
**only when the notice was actually written**: marking a note whose
channel the user switched off would be the quietest possible data loss —
a reminder somebody set, silently consumed by a sweep that was never
allowed to say anything about it. See `docs/NOTIFICATIONS.md` §11.

What this stage decides:

- **A reminder in the past is refused**, with two minutes of grace — a
  client composing "in one minute" over a slow connection would otherwise be
  refused for arriving late, which is technically right and useless.
- **Two years is the ceiling**, the same `wallet.expiry.MAX_REMIND_DAYS`
  uses, so the two features do not disagree about how far ahead is sensible.
- **The state comes down the wire**: `none`, `scheduled`, `due`, `sent`. A
  client comparing a timestamp against its own clock is a client that
  disagrees with the server about whether a reminder has arrived.
- **Moving a reminder that already fired lets it fire again**, because that
  is what moving it means.

---

## Every derived figure is the server's

Rule 1 generalised, exactly as for the wallet: `excerpt`,
`character_count`, `note_count`, `child_count`, `document_count`,
`reminder_state`, `days_until_reminder`, `depth` and `path` are all produced
in `api/notes_views.py`.

### A list carries an excerpt and not a body

Fifty notes with full bodies is a payload measured in hundreds of
kilobytes, most of it never shown — a list draws two lines per row. So a
list sends the first 200 characters, cut at a word, plus
`character_count`; the detail endpoint sends the body.

The cost is that a client cannot fill a cache from one list request, which
matters to **R7** (offline) and is written here rather than discovered
later.

---

## What a note keeps exactly as typed

Both `body` and `draft_body` are stored **verbatim** — `trim_whitespace` is
off. Two trailing spaces are a line break in Markdown, and a draft that
loses the space somebody has just typed fights the person typing it. A
title *is* trimmed, because a leading space in a name is a mistake.

A note with nothing in either field is refused (`notes.note.empty`), and
"nothing" means after stripping: a body of three spaces is an empty note.

---

## Every refusal, in both languages

| Code | When |
|---|---|
| `notes.folder.unknown` | A folder that is not yours, or not there |
| `notes.folder.name.required` | A name that is blank or only spaces |
| `notes.folder.cycle` | A folder moved inside itself or its own child |
| `notes.folder.too_deep` | A tree past `MAX_FOLDER_DEPTH` |
| `notes.folder.too_many` | Past `MAX_FOLDERS_PER_ACCOUNT` |
| `notes.note.unknown` | A note that is not yours, or not there |
| `notes.note.empty` | No title and nothing written |
| `notes.note.too_long` | A body past `MAX_BODY_CHARACTERS` |
| `notes.note.source.unknown` | A `?source=` that is neither value |
| `notes.tag.too_many` | A new tag past `MAX_TAGS_PER_ACCOUNT` |
| `notes.document.too_many` | Past `MAX_DOCUMENTS_PER_NOTE` |
| `notes.reminder.past` | A reminder for a moment that has gone |
| `notes.reminder.too_far` | A reminder past `MAX_REMINDER_DAYS` |

A document that is not yours is refused with the **wallet's** own code,
`wallet.document.unknown`: it is the wallet's record that is missing and the
sentence is already written.

### DRF's own refusals are in both languages too, here

A view that returns `form.errors` skips the exception handler, and the
handler is what turns DRF's `required` and `blank` into this project's
catalogue. `api/notes_views._read` raises instead and passes the language
into the form, so a client asking in Kiswahili is not told *"This field may
not be blank."* in English.

**This is not true everywhere yet.** `api/documents.py` returns
`form.errors` directly, so a DRF-level field error there answers in English.
Recorded as **R42**; the fix is one line per call site and belongs in a
stage that is allowed to touch Stage 2's code.

---

## The ceilings, and why each one exists

| Limit | Value | Because |
|---|---|---|
| `MAX_TITLE` | 160 | The same as a document's, so the two features agree what a name is |
| `MAX_BODY_CHARACTERS` | 50,000 | ~8,000 words. Longer than any minutes; stops a note being a blob store |
| `MAX_TAGS_PER_NOTE` | 10 | Thirty tags is a note nobody can find by any of them |
| `MAX_TAG_LENGTH` | 40 | A tag is a word, not a sentence |
| `MAX_TAGS_PER_ACCOUNT` | 200 | The tag list is an endpoint; ten thousand is a list nobody can use |
| `MAX_DOCUMENTS_PER_NOTE` | 10 | The same as files per document — it answers the same question |
| `MAX_FOLDER_NAME` | 80 | |
| `MAX_FOLDER_DEPTH` | 8 | Deeper than anybody files anything, and a sidebar has to indent it |
| `MAX_FOLDERS_PER_ACCOUNT` | 200 | |
| `MAX_SEARCH_TERMS` | 6 | Every term is another `LIKE` over two columns |
| `MAX_REMINDER_DAYS` | 730 | Two years, the wallet's number |

---

## The app half

Stage 7. Everything above is the server; this is what a person touches.
`mobile/lib/features/notes/` follows the house layout and has the two
repositories every feature here has.

### Three screens, three sheets, and a hub

| Where | What it is for |
|---|---|
| **The hub** (`/organize`) | My Wallet and Notepad, with how much is in each |
| **The list** (`/notes`) | What was touched last, search, four filters, the account's tags |
| **The editor** (`/notes/new`, `/notes/:id`) | Writing, autosave, recovery, folder, tags, reminder, attachments |
| **The folders** (`/folders`) | The tree: new, rename, move, delete |
| *Folder sheet* | Choosing where a note — or a folder — goes |
| *Reminder sheet* | Three quick answers and a picker |
| *Attach sheet* | A wallet document, from the wallet's own list |

### Why a hub, and why the wallet moved behind it

Decision **D69** gives this an **Organize tab** in Stage 12. Until then it
is one button in the dashboard header, and the alternative was a header
icon per module — two is already a lot, three is a toolbar, and the
directive asks for dashboards that are not crowded.

So Stage 5's wallet button became the hub's button. One extra tap for the
wallet, and Stage 12 takes it back by promoting the hub to a tab, which is
a router change rather than new UI. Decision **D137**.

### Nothing on a screen is computed

`excerpt`, `character_count`, `document_count`, `reminder_state`,
`days_until_reminder`, a folder's `depth`, its `path` and its counts all
arrive finished. `test/notes/architecture_test.dart` fails the build if a
Dart file above the repository decides a reminder is due, cuts an excerpt
or counts a tree — *a client that disagrees with the server about whether
a reminder has arrived is a client that nags at the wrong time*.

It also holds two rules of its own: **nothing in the app folds a tag for
display** (matched folded and shown as first typed is the server's rule,
and an app that lowered one would show `nssf` to somebody who typed
`NSSF`), and **`draft_store.dart` is the only file that writes a note down
on the phone** — see D136 below.

### Autosave, and the recovery that makes it safe

Decision **D74** asked for a local draft and a cheap server one. What they
survive is different, which is why there are two:

| | Written after | Survives |
|---|---|---|
| **Local** (`KeyValueStore`) | 0.6s of silence | the process being killed, the battery dying, no signal |
| **Server** (`PUT /notes/{id}/draft/`) | 3s of silence | a new phone |

The local one also covers the case the server cannot: a note with no id
yet, where everything typed before the first save exists only on the phone.

**On opening, whichever is found is _offered_ and never applied.** The
banner shows what was kept and two choices — keep typing, or go back to
the saved note. Replacing what somebody saved with what they abandoned is
the one way this feature could lose work, and a draft identical to the
note is not offered at all, which is what a save followed by one more
autosave produces.

The editor is a state machine for that reason: `opening`, `settled`,
`dirty`, `saving`, `failed`, `gone`. **`failed` keeps what was typed** and
shows the server's own sentence, which is the state the whole arrangement
exists for.

### Why the local draft is allowed to hold a body

Stage 5 refused to put a scan of a NIDA card in `KeyValueStore`
(decision D123) and this is the same store, so the difference has to be
stated rather than assumed.

It is what the server does with the same data. A document number is
encrypted at rest and a scan is private to its owner, so a plaintext copy
on the phone would be a **downgrade** from what the product promises. A
note's body is deliberately in the clear on the server (**D128**, so that
search can work), so a local draft is the *same* posture — and what it
buys is somebody's unsaved writing surviving a crash.

Decision **D136**. If D128 is ever reversed, this moves with it.

### A reminder is the phone's job

`DeviceNotifier` gained `scheduleNoteReminders`, beside the weekly nudges
it already had, because a reminder is a moment somebody chose and
**nothing has happened** to trigger — and a server cannot ring a phone
about something that has not happened.

- **Replaces, never adds.** Every reconcile hands over the whole list, so
  a reminder that was moved or cleared stops ringing without anybody
  remembering to cancel it. The alarms live in their own id range, so this
  cannot disturb the weekly ones.
- **Only `scheduled` and `due`.** A reminder already sent is not scheduled
  again; one whose moment passed while the phone was off still is, once.
- **It asks the phone what it can do, and never prompts.** A permission
  dialogue raised by a background reconcile is a dialogue nobody asked
  for — `prepare` lives in the sheet where somebody chooses a reminder.
- **A failure leaves the alarms alone.** A phone that forgot its reminders
  because a request timed out is worse than one briefly out of date.
- **The words are written when the alarm is set**, because an alarm has
  already left by the time it fires. That is the one place a note reminder
  differs from an inbox notice, which the server stores as a shape and the
  app words on reading (`docs/NOTIFICATIONS.md` §5).

Decision **D138**, and **R45** — now closed. Stage 8 added the server's
own notice for the same reminder, and the app does not raise it:
`NoticeKind.alreadyRang` is true for exactly that one kind, and the sync
handler does not even ask the phone whether it could show it. The alarm
rings; the server records. Two more things followed from giving it a
channel on the settings screen: switching `note_reminders` off cancels
the alarms as well as stopping the record, and the channel is
deliberately *not* `isDeviceScheduled`, because that flag is for the two
nudges that fire at a daily time the user picked once.

### What the design system gained

`AppDialog.prompt`, because the folders screen needed a name and
hand-rolled an `AlertDialog` first. That version disposed its controller
while the dialog was still animating out — *"A TextEditingController was
used after being disposed"* — and put a text field in an unbounded box,
which overflowed by ninety-nine thousand pixels. Both are lifecycle and
layout, which is what a component is for; `AppTextField` gained
`onSubmitted` with it, so a one-field dialogue saves on Enter.

Also eight icons (`note`, `folder`, `folderOpen`, `tag`, `reminder`,
`bin`, `restore`, `organize`) and one string the app had needed for a
while and never named (`actionMore`).

### Layout is checked rather than photographed

`test/notes/layout_test.dart`, the same sweep the wallet got (**D124**):
three phone widths × three text scales × both languages, failing on the
layout exception. The recovery banner has its own group, because it has
the longest words in the app — two sentences and two buttons — and
Kiswahili runs about a third longer before any scaling applies.

### The mock plays this server, and is held to it

`MockNotesRepository` reproduces the excerpt, the reminder states, the
tree, the tag folding and every refusal, so a build with no backend has
something true to show.
`tests/test_api_notes.py::TestTheAppAgreesWithTheServer` reads the Dart and
fails on drift — every ceiling, the excerpt length, the page size, the
reminder vocabulary, both note sources, and that the app never sends
`source`.

Four Review controls, under Profile & settings, for the states that cannot
be reached by using the app: a draft waiting to be recovered, a save that
fails, a load that fails, and everything working.

---

## What is deliberately not here

- **A diary.** See the top of this file. It is the one feature this module
  is defined by *not* having.
- **Encrypted bodies.** D128 above, with the trade stated.
- **Full-text search, stemming and ranking.** The three reasons are above.
- **Sharing a note.** A document can be shared with somebody who has no
  account (Stage 4); a note cannot, and nothing in this stage prepares for
  it. Sharing somebody's private writing is a different product decision
  from sharing a licence they were asked to show.
- **Rich text.** A body is text. Markdown is a client's choice about how to
  draw it, which is why the whitespace is kept exactly.
- **Note-to-note links.** Worth having, and not asked for.
- **Hard deletes and a purge.** The wallet's purge sweep is not written
  either; both need the same scheduled job, and it belongs where the bytes
  are removed.
- **Rich text.** A body is text, and the whitespace is kept exactly so a
  client may draw Markdown if it likes. Nothing in the app does yet.
- **Paging the list.** The server offers `next_offset` and the app reads
  it; nothing asks for a second page, and the list says how many there are
  instead. Fifty notes is more than a screen and less than a problem.
- **Offline.** R7 again. The local draft is the one thing that survives a
  dropped connection; the list, the editor and the tree all need a server.
- **A note shared with somebody.** Still deliberately absent — see above.
