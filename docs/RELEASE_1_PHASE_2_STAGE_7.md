# Release 1, Phase 2 — Stage 7: Notepad in the app

**Status: complete.** `flutter analyze` clean, 1,975 Flutter tests passing
(244 of them this stage's: 1,731 before it), 1,934 Python tests passing, both languages
complete, and Module B is finished end to end.

The editor with autosave and recovery, the folder tree, tags, attached
documents, reminders that actually ring, and the hub that both modules are
now reached through.

---

## 1. The acceptance gate, met

| Gate | Where it is held |
|---|---|
| **A draft survives a process kill** | `test/notes/editor_test.dart`'s *"a draft that survives a process kill"* group — a container types and is disposed, a second one over the same `KeyValueStore` finds what was typed and **offers** it. `notes_screens_test.dart` does the same through the screens |
| **A reminder fires** | `test/notes/reminders_test.dart` — the alarm is asked for, for the moment it names, with words already written; a cleared one stops ringing; one already sent is not asked for again |
| **Both languages complete** | `translations_test.dart` (no dead keys, no mismatched placeholders) plus Kiswahili groups in the screen and layout suites |

---

## 2. Files

### Added — `mobile/lib/features/notes/`

| File | Lines | What it is |
|---|---|---|
| `domain/note.dart` | 215 | `Note`, `NoteSource`, `ServerDraft`, `NotePage` |
| `domain/folder.dart` | 150 | `Folder` and `FolderTree` — grouping, not arithmetic |
| `domain/note_draft.dart` | 135 | The local draft, and the argument for keeping one |
| `domain/reminder_state.dart` | 65 | Four states, parsed and worded |
| `domain/note_attachment.dart` | 50 | What a note knows about a document, which is less |
| `domain/note_tag.dart` | 20 | |
| `domain/notes_repository.dart` | 230 | The interface, `NoteEdit`, `FolderEdit`, `NoteQuery` |
| `data/api_notes_repository.dart` | 320 | Translation only |
| `data/mock_notes_repository.dart` | 790 | Plays the server, refusals included |
| `data/draft_store.dart` | 60 | One key per note, and one for the note with no id |
| `presentation/providers/notes_providers.dart` | 210 | Repository, query, list, tree, tags, actions |
| `presentation/providers/note_editor.dart` | 450 | Autosave, recovery, saving, the state machine |
| `presentation/providers/note_reminders.dart` | 125 | Keeping the phone's alarms in step |
| `presentation/screens/notes_screen.dart` | 340 | The list |
| `presentation/screens/note_editor_screen.dart` | 560 | The editor |
| `presentation/screens/folders_screen.dart` | 390 | The tree |
| `presentation/widgets/notes_widgets.dart` | 480 | Cards, badges, folder rows, the tag field, the banner |
| `presentation/widgets/folder_sheet.dart` | 155 | Choosing a folder — for a note or for a folder |
| `presentation/widgets/reminder_sheet.dart` | 240 | Three quick answers and a picker |
| `presentation/widgets/attach_sheet.dart` | 175 | A wallet document, from the wallet's own list |
| `features/organize/.../organize_screen.dart` | 165 | The hub |

### Added — tests

| File | Tests | What it holds |
|---|---|---|
| `test/notes/domain_test.dart` | 37 | Parsing, the tree, the draft, what is sent |
| `test/notes/mock_notes_repository_test.dart` | 56 | That the mock is the server |
| `test/notes/api_notes_repository_test.dart` | 25 | That the translation is only translation |
| `test/notes/editor_test.dart` | 25 | Autosave, recovery, saving, the kill |
| `test/notes/reminders_test.dart` | 12 | That a reminder reaches the phone, and only once |
| `test/notes/notes_screens_test.dart` | 33 | The screens, in both languages |
| `test/notes/layout_test.dart` | 51 | Three widths × three text scales × two languages |
| `test/notes/architecture_test.dart` | 5 | Rule 1, tag folding, and where a body may be written |
| `test/notes/harness.dart` | — | The real app, with the phone recorded rather than rung |
| `tests/test_api_notes.py` | +5 | Reads the Dart, and fails on drift |

### Changed — existing files

| File | What, and why it is additive |
|---|---|
| `core/widgets/app_feedback.dart` | **`AppDialog.prompt`** — see §4 |
| `core/widgets/app_inputs.dart` | `AppTextField.onSubmitted`, so a one-field dialogue saves on Enter |
| `core/design_system/tokens/app_icons.dart` | Eight notepad icons |
| `core/api/api_client.dart` | `put`, for the one endpoint that replaces rather than merges |
| `core/router/routes.dart`, `app_router.dart` | Five routes |
| `features/notifications/domain/device_notifier.dart` | `scheduleNoteReminders`, `cancelNoteReminders`, `NoteReminder` |
| `features/notifications/data/local_device_notifier.dart` | One-off alarms in their own id range |
| `features/notifications/domain/notice_destination.dart` | A tapped note or document reminder opens the thing it is about |
| `features/dashboard/.../dashboard_header.dart` | The wallet button became the hub's button (§3, D137) |
| `features/settings/.../settings_screen.dart` | Four Review controls |
| `test/api/live_notifications_test.dart` | `RecordingNotifier` extracted to `test/api/recording_notifier.dart` so two suites share one fake |
| `test/wallet/wallet_screens_test.dart` | The *"way in"* test now goes through the hub |

---

## 3. Architectural decisions

### D136 — the local draft may hold a note's body

Stage 5 refused to put a scan of a NIDA card in `KeyValueStore` (D123),
and this is the same store, so the difference has to be argued rather than
assumed.

It is **what the server does with the same data**. A document number is
encrypted at rest and a scan is private to its owner, so a plaintext copy
on the phone would be a downgrade from what the product promises. A note's
body is deliberately in the clear on the server (D128, so that search can
work), so a local draft is the same posture — and what it buys is
somebody's unsaved writing surviving the system reclaiming the app.

`architecture_test.dart` holds `draft_store.dart` as the only file in the
feature that writes to the store, so that argument stays about one file.
If D128 is reversed, this moves with it.

### D137 — the Organize hub, now, rather than a header icon per module

D69 gives this an **Organize tab** in Stage 12. Stage 7 needed an entry
point before that, and the choice was a second header icon or a hub.

Two icons in a dashboard header is already a lot and three is a toolbar,
so Stage 5's wallet button became the hub's. The cost is one extra tap to
the wallet, paid back in Stage 12 when the hub becomes a tab — which is a
router change rather than new UI, because the screen the tab needs now
exists.

### D138 — a note reminder is the phone's alarm, and the server's notice later

D68 routes note reminders through the notification pipeline (Stage 8).
That is not the same thing as an alarm, and both are wanted: the alarm is
what rings at the moment, the pipeline is what leaves a record in the
inbox and what reaches somebody whose phone was off.

So `DeviceNotifier` gained one-off reminders beside the weekly nudges it
already had, in their own id range, **replacing rather than adding** on
every reconcile. The words are written when the alarm is set, because an
alarm has already left by the time it fires — the one place a note
reminder differs from an inbox notice, which the server stores as a shape
and the app words on reading.

**R45** is the other half: Stage 8 must make sure the two do not say the
same thing twice. Its gate already asks for exactly that.

### D139 — one editor, not a family of them

Riverpod's `family` would key a controller per note id and keep them all
alive — three timers and three drafts for somebody flicking between notes.
`VoiceController` has the same shape for the same reason: one microphone,
one session.

So the screen calls `open(id)` and opening the note already open does
nothing. That last part is load-bearing: a rebuild must not reset what
somebody has typed, and `build` runs on every keystroke.

### D140 — recovery is offered, never applied

The alternative — opening a note with the abandoned draft silently in
place — is the one way this feature could lose work. So the banner shows
what was kept and two choices, the fields show the draft while the offer
stands (so somebody who ignores the banner and carries on typing keeps
their work), and a draft identical to the note is not offered at all.

---

## 4. Findings, and what was done about each

### A disposed controller and a 99,438-pixel overflow

The folders screen needed a name, and the first version hand-rolled an
`AlertDialog` with a `TextEditingController` beside it. Two things went
wrong, and a widget test found both:

- the controller was disposed while the dialog was still animating out —
  *"A TextEditingController was used after being disposed"*, followed by a
  cascade of framework assertions;
- the field inside an unbounded `content` overflowed by **99,438 pixels**.

Both are lifecycle and layout, which is what a component is for. Fixed by
adding **`AppDialog.prompt`** to the design system, which the next feature
that needs a name now inherits, with `AppTextField.onSubmitted` so Enter
saves.

### The list's error state could not be reached in a mock build

Found by writing a test whose premise was wrong: `savingFails` breaks
writes, so a test asserting *"a failed reconcile leaves the alarms alone"*
quietly passed through the success path.

The honest fix was a `loadingFails` scenario, because **every list in this
app has an error state and nothing in a build with no server could reach
one** — the wallet has the same gap, recorded as **R46**.

### Three test problems worth naming, because each is a trap

1. **The editor has three text fields**, not two: a title, a body, and the
   one that adds a tag. `find.byType(TextField).last` is the tag field,
   which made four tests assert about typing that never happened.
2. **A `ListView` does not build what nobody scrolled to.** `find.text`
   cannot see a Save button below the fold, and `ensureVisible` throws on
   a widget that is not in the tree at all. Dragging the `ListView` by
   name builds it; `ensureVisible` then makes it hittable, because *built*
   and *visible* are different things — the button sat at y=870 on an
   851-high screen.
3. **`find.byType(Scrollable).last` is the multiline field's own scroll
   view**, not the editor's, so dragging it does nothing.

### An ICU branch that reads as a placeholder

`{count, plural, =1{Tomorrow} other{In {count} days}}` fails
`translations_test.dart`: a branch whose whole content is one word looks
exactly like `{placeholder}` to its scan. The scan is right to be strict —
a real `{Tomorrow}` would be a typo nobody would notice — so the wording
changed to *"In one day"*.

### Two keys that were not dead, only unused

`folderMoveToTop` and `folderDepthReached` were flagged as read by
nothing, and the cause was the screens being wrong rather than the keys
being surplus. The folder sheet's top row said *"No folder"* when moving a
**folder** — which is calling a folder's own place nothing — and the
menu simply omitted "new subfolder" at the depth ceiling with no reason
given. Both now say what they mean.

Two keys really were surplus (`folderSaveFailed`, `noteTagCount`) and were
removed, because a dead key looks translated.

---

## 5. Acceptance checks

| Check | Result |
|---|---|
| `flutter analyze` | No issues |
| `flutter test --exclude-tags golden` | 1,975 passing, up from 1,731 |
| `flutter build apk --debug` | Built. The notifier is platform code, and an analyzer cannot tell whether a plugin call links |
| `pytest` | 1,934 passing, 22 skipped |
| The mock agrees with the server | `TestTheAppAgreesWithTheServer`: 5 passing — every ceiling, the excerpt, the page size, the reminder vocabulary, both sources, and that `source` is never sent |
| Rule 1 in Dart | `architecture_test.dart`: no reminder, excerpt or tree arithmetic above the repository |
| No overflow at 1.0×, 1.3×, 2.0× on three widths, both languages | `layout_test.dart`: 51 passing |
| Both languages, no dead keys | `translations_test.dart` passing |
| Existing behaviour unchanged | The 1,731 tests from before this stage still pass; the one that changed is named in §2 and changed because the entry point moved |

---

## 6. Outstanding, and what it blocks

| # | What | Who owns it |
|---|---|---|
| **R45** | *(new)* A note reminder rings **twice** once Stage 8 lands, unless Stage 8 reconciles its notice against the phone's alarm. Its own gate says *"a notice appears once and not twice"* | **Stage 8** |
| **R46** | *(new)* The wallet's list error state is still unreachable in a mock build; the notepad's now has a Review control. One scenario, in `MockWalletRepository` | A hardening stage |
| **R47** | *(new)* A note reminder's words are written when the alarm is set, so an alarm scheduled before a language change fires in the old language until something reschedules it. Rescheduling happens on any list change, so it corrects itself | Accepted |
| **R41** | Note bodies unencrypted at rest, so search can work. D136 now depends on it | **A product decision, yours** |
| **R42** | `api/documents.py` answers DRF field refusals in English | A stage allowed to touch Stage 2's code |
| **R7** | Offline. Only the local draft survives a dropped connection | Still open |
| **R36** | Keep `/api/v1/shares/` out of the proxy access log | Deployment |
| **R38** | The dashboard overflows at 2.0× text | A hardening stage |
| **Q4 / R10** | Hosting region, and the data-protection assessment | Before shipping |
| **R5 / R13** | Before Stage 9 | Before Stage 9 |

---

## 7. Decision log additions

| # | Decision | Status | Note |
|---|---|---|---|
| D136 | The local draft may hold a note's body, because the server holds it in the clear too | **Implemented** | §3. Depends on D128 |
| D137 | An Organize hub now; the wallet is reached through it | **Implemented** | §3. Becomes D69's tab in Stage 12 |
| D138 | A note reminder is a one-off phone alarm, replacing rather than adding | **Implemented** | §3. Creates R45 |
| D139 | One editor controller, opened by the screen, idempotent for the same note | **Implemented** | §3 |
| D140 | A recovered draft is offered and never applied | **Implemented** | §3 |
| D141 | `AppDialog.prompt` and `AppTextField.onSubmitted` join the design system | **Implemented** | §4 |
| D142 | A mock gets a scenario for a failing **read**, so a list's error state is reviewable | **Implemented** | §4. Creates R46 for the wallet |

---

## 8. Risk register additions

| # | Risk | Status |
|---|---|---|
| **R45** | *(new)* Double-notifying once Stage 8's pipeline sends a notice for a reminder the phone already rang for | **Open, and Stage 8's to close** |
| **R46** | *(new)* The wallet's mock cannot fail a read, so its list error state is unreviewable | Open |
| **R47** | *(new)* An alarm's words are fixed when it is scheduled, so a language change does not re-word pending alarms until the next reconcile | Accepted |

---

**Stage 7 is complete, and Module B with it.** Somebody can write a note,
keep typing while the app is killed and get it back, file it, tag it,
attach a document from their wallet, be reminded about it by their phone,
find it by searching, put it in the bin and take it out again — in either
language, with every figure on every screen the server's.

**Stage 8 — cross-module reminders — starts on your instruction.** It owns
R45 as part of its own gate, and it is the first stage in this phase to
touch the engine's schema: `src/lifepilot/db.py` v11 for two preference
channels, the expiry and reminder sweeps, and three notification templates
the app already has a pattern for wording.
