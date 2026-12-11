# Release 1, Phase 2 — Stage 36: a note's history, and an event that said the wrong moment

**Status: complete.** Two register items and one type that existed twice.

---

## 1. Scope

**R79** — the server has three activity endpoints and the app read two.
A document's history has been on its detail screen since Stage 4, the
account's since Stage 31, and `GET /notes/{id}/activity/` has answered
since **Stage 6** with nothing asking it.

**R77** — `document_downloaded`'s label said *"Document file
downloaded"*, and the entry is written when the server hands out a
**signed URL**.

---

## 2. One type, not three

Adding the third reader of the trail was the moment to stop copying it.
`DocumentEvent` (Stage 4) and `AccountEvent` (Stage 31) were two classes
over the same four columns of `audit_auditentry`.

| | |
|---|---|
| `core/audit/trail_event.dart` | the one definition; `DocumentEvent` and `AccountEvent` are **typedefs** for it, so each feature still says the name that reads best where it is used |
| `core/audit/trail_event_row.dart` | the row: an icon for the kind, the sentence in the reader's language, the time, the address when there is one. Used by the account's screen and the note's |

The wallet's row keeps its own layout — it puts the address beside the
time rather than under the sentence, which fits a narrower card — and
that is written down in the shared widget rather than left as a
difference somebody has to notice.

**The consolidation found a leftover.** `TrailEvent.isReveal` is
`event == 'document_revealed'`; the old `DocumentEvent.isReveal` was
`event.contains('revealed')`. One fixture in
`test/wallet/api_wallet_repository_test.dart` was still feeding it
`number_revealed` — the invented value Stage 31 fixed in the **mock** and
missed here — with a **Kiswahili** label beside it and a comment saying
*"the sentence is the server's, in the language it was asked for."* That
is R78's false belief, third copy. The fixture now sends what the server
sends.

---

## 3. A note's history

On the editor, below the attachments and above the save button: the
section a person reads rather than fills in.

- `NotesRepository.activity(noteId)`, in both repositories.
- The mock **records** as the server does — created, changed, deleted,
  restored, attached, detached — with the server's own event values, and
  the first seeded note carries a history so the section has something
  true to show in a build with no backend.
- The error branch says what went wrong rather than showing an empty
  card: *nothing happened* and *we could not ask* are different
  sentences.

### Why a note, specifically

It is the one record in this product somebody edits repeatedly, so *when
did I change this* is its own question — and because a note can be
attached to a document that is then shared, *what happened to it* is not
always something the owner did.

---

## 4. The event that named the wrong moment

`documents.py` records `document_downloaded` when it issues the signed
URL. The fetch that follows goes straight to the store: with the local
provider it reaches `api/files.py` a moment later and **could** have been
recorded there; with an object store it never touches this server at all.

So **issuing is the only moment any deployment can record**, and the
label was the half that had to change — not the moment. It and its twin
now read:

| Event | was | is |
|---|---|---|
| `document_downloaded` | Document file downloaded | **Scan link issued** |
| `recording_downloaded` | Recording audio downloaded | **Audio link issued** |

In both languages, and in `audit.Event`'s own labels for a server with no
app attached. **The value in the column is untouched** — renaming it
would split one event across two spellings and leave every existing row
needing a second translation for no gain. `audit/0007` alters the
`choices`, and its SQL is `-- (no-op)`.

There is also a case for the issuing being the better moment anyway: a
signed link is five minutes of access to somebody's identity document,
and the capability is the thing worth recording.

---

## 5. The gates

| Gate | Broken by | What it said |
|---|---|---|
| **the notepad's mock writes only events the server has** | `note_undeleted` | *the notepad's mock writes an audit event the server does not have … ['note_undeleted']* |
| **and one for everything the server audits about a note** | — | the other direction, which the wallet's gate does not ask: a mock that recorded four of six would show a history with holes, and a reviewer reads a gap as *nothing happened* |
| **every event has words in both languages** (Stage 31) | — | still green with the two new labels |
| **no dead ARB key** | — | **caught me**: `noteHistoryFailed`, added and then not used because the failure is worded through `apiMessage`. Deleted |

---

## 6. Acceptance checks

| Check | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test --exclude-tags golden` | **2781 passed** (2772 before: 9 new) |
| `pytest` | **2645 passed, 22 skipped** |
| Migrations | one, `audit/0007`, SQL `-- (no-op)` |
| Both languages | three new strings (two used, one deleted by the gate), two labels reworded |
| Line endings | LF, no doubled CR |

---

## 7. Architectural decisions

### D289 — One trail-event type, two names

A typedef per feature keeps the name that reads best at the call site and
leaves one definition to maintain. The third copy was the signal.

### D290 — The shared row is the account's shape

Icon, sentence, address under it, time at the end. The wallet's row keeps
its own because its card is narrower, and the reason is in the file.

### D291 — An event's label names the moment it is recorded

Where the moment cannot be moved — an object store's fetch never reaches
this server — the name is what changes.

### D292 — The event **value** is never renamed for wording

It would split one event across two spellings, and every row already
written would need the second one translated too.

---

## 8. Findings

### A belief that was false lives in more than one place

Stage 31 found three files asserting that the server localises an audit
label, and fixed them. This stage found a **fourth**, in a test fixture,
with a Kiswahili string the server has never sent — and it only surfaced
because consolidating the type made `isReveal` stricter.

A wrong idea that has been written down four times is not a typo; the
only reliable way out is a check that reads both sides, which is why the
mock-vocabulary gates exist and why this stage wrote the notepad's at the
same time as the mock it guards.

### The dead-key gate is still earning its place

I added `noteHistoryFailed`, then worded the failure through the shared
`apiMessage` helper, and the gate failed the build. That is the fourth
time a Phase 1 gate has caught Phase 2 work in the act.

---

## 9. Outstanding

- The history section's **own** error state is not covered by a widget
  test: *Break every read* is all-or-nothing, so with it on the note
  fails to load too and the editor is an error screen with no section
  inside it. Covered one layer down, where a single call can be made to
  fail, and the reason is written in the test file.
- A **folder** has no history section; the server audits
  `folder_created`, `folder_updated` and `folder_deleted`, and the
  account's trail carries them. Not a screen anybody has asked for.
- R65, R67, R71, R75, R76 (the notify half), R81, R82 unchanged.

---

## 10. Decision log additions

D289 — one trail-event type, two names.
D290 — the shared row is the account's shape.
D291 — an event's label names the moment it is recorded.
D292 — the event value is never renamed for wording.

---

## 11. Risk register

### Closed

**R79** — a note's own history is on the note editor, in both languages,
with the mock recording what the server records.
**R77** — `document_downloaded` and `recording_downloaded` say *link
issued*, which is the moment they are written at and the only moment an
object store lets this server see.

### Added

None.
