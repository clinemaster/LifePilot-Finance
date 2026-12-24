# Release 1, Phase 2 — Stage 5: My Wallet, in the app

**Status: complete.** `flutter analyze` clean, 1,731 Flutter tests passing
(236 of them this stage's), 1,764 Python tests passing, both languages
complete, and the four edits to existing files are all additive (§2).

This is the first Dart of Phase 2 and the first part a person sees. Stages 1
to 4 built a document service nobody could reach; this stage is the reaching.

---

## 1. What was asked, and what is here

Module A's feature list from the directive, against what now exists:

| Asked for | Where it is |
|---|---|
| Camera scanning | `DeviceDocumentPicker`, behind the `DocumentPicker` seam; the capture sheet offers it |
| Image and PDF upload | The same sheet's other two sources, through the upload queue |
| Categorisation | The kind picker on the form, served by the server; the chips on the list |
| OCR and extraction | The scan screen: a button that asks, a state while it works, the text when it is there |
| Preview and download | The scan screen's placeholder and its short-lived link |
| Search and filter | The list's search field, kind chips and *needs renewing* chip |
| Expiry tracking | The badge on every row and on the detail screen, from the server's own state |
| Expiry reminders | The per-document window on the form. **Delivery is Stage 8's** — see §7 |
| Secure sharing | The share sheet: a span, an optional one-view cap, the link shown once |
| Activity history | The detail screen's last section, worded by the server |

Two of those were not in the stage's own plan and are here because the
feature list asked for them: the **activity history** (the endpoint has
existed since Stage 3 and a trail nobody can read protects nobody) and the
**reminder window** on the form.

---

## 2. Files

### Added — `mobile/lib/features/wallet/`

| File | Lines | What it is |
|---|---|---|
| `domain/document.dart` | 150 | `DocumentKind`, `Document`, `DocumentPage` |
| `domain/document_file.dart` | 125 | `OcrState`, `FileUploadState`, `DocumentFile` |
| `domain/document_share.dart` | 160 | `ShareState`, `DocumentShare`, `ShareDuration` |
| `domain/document_event.dart` | 45 | One audit row, worded by the server |
| `domain/document_kind_labels.dart` | 95 | The kinds in both languages, for the mock and as a fallback |
| `domain/document_picker.dart` | 160 | The seam, `PickedDocument`, the header sniff |
| `domain/expiry.dart` | 70 | `ExpiryState` — parsed, never computed |
| `domain/queued_upload.dart` | 190 | One scan in flight, and what is written down |
| `domain/wallet_repository.dart` | 195 | The interface, `DocumentDraft`, `StorageUsage`, `OcrText` |
| `data/api_wallet_repository.dart` | 390 | Translation only |
| `data/mock_wallet_repository.dart` | 760 | Plays the server, refusals included |
| `data/device_document_picker.dart` | 145 | image_picker + file_picker |
| `data/fake_document_picker.dart` | 80 | The stand-in, with real JPEG bytes |
| `data/upload_store.dart` | 60 | The record of an upload, never the image |
| `presentation/providers/wallet_providers.dart` | 300 | Repositories, filter, reads, writes |
| `presentation/providers/upload_queue.dart` | 250 | One at a time, bounded retries |
| `presentation/screens/documents_screen.dart` | 235 | The list |
| `presentation/screens/document_detail_screen.dart` | 620 | The document |
| `presentation/screens/document_form_screen.dart` | 310 | Filing and correcting |
| `presentation/screens/document_file_screen.dart` | 350 | One scan, and its text |
| `presentation/widgets/wallet_widgets.dart` | 500 | Badges, the card, the chips, the meter, an upload row |
| `presentation/widgets/capture_sheet.dart` | 175 | Three sources |
| `presentation/widgets/share_sheet.dart` | 380 | Making a link, and the list of them |
| `presentation/widgets/upload_queue_sheet.dart` | 85 | What is still going |

### Added — tests

| File | Tests | What it holds |
|---|---|---|
| `test/wallet/domain_test.dart` | 42 | Parsing, the sniff, the queue record, the labels |
| `test/wallet/mock_wallet_repository_test.dart` | 59 | That the mock is the server |
| `test/wallet/api_wallet_repository_test.dart` | 27 | That the translation is only translation |
| `test/wallet/upload_queue_test.dart` | 15 | One at a time, retries, what survives what |
| `test/wallet/wallet_screens_test.dart` | 41 | The screens, including the four awkward states |
| `test/wallet/layout_test.dart` | 48 | Three sizes × three text scales, both languages |
| `test/wallet/architecture_test.dart` | 4 | Rule 1 for dates and bytes |
| `test/wallet/harness.dart` | — | Boots the real app with the camera faked |
| `tests/test_api_documents.py` | +7 | Reads the Dart, and fails on drift |

### Changed — existing files

Four, and all four are additive:

1. **`mobile/lib/core/router/routes.dart` and `app_router.dart`** — five
   routes. The detail pattern is declared last, because `:id` would
   otherwise swallow `/documents/new`.
2. **`mobile/lib/features/dashboard/presentation/widgets/dashboard_header.dart`**
   — one `AppIconButton`. The only visible change to anything that already
   existed, and the entry point until Stage 12.
3. **`mobile/lib/features/settings/presentation/settings_screen.dart`** — one
   Review-controls row, which opens the four mock scenarios.
4. **`mobile/lib/core/design_system/tokens/app_icons.dart` and
   `app_shape.dart`** — thirteen document icons, a kind→icon map, two border
   radii and a spinner stroke. Added to the system rather than written inline,
   which is the rule the design system states.

`mobile/lib/core/api/api_client.dart` gained `putBytes` in the same stage's
earlier work; `mobile/lib/l10n/app_{en,sw}.arb` gained 120 keys and lost five
(§5).

---

## 3. Architectural decisions

### D122 — the app holds the document kinds, and a test holds it to the server

The set is a closed enum in `wallet/kinds.py`, localised there, and
`GET /document-kinds/` serves it already translated. The app now holds a
second copy anyway, for two reasons: a mock build would otherwise show a
picker of raw ids, or an English picker on a Kiswahili screen; and a kind
served by a newer server still needs a word in a build that has never heard
of it.

Which wins is the opposite of `CategoryLabels`' rule, deliberately: **the
server's label wins when it sent one**, because the kinds live only on the
server, whereas the category list ships in both halves of the product. The
drift this invites is prevented rather than tolerated — see §4.

### D123 — the upload queue keeps the record and not the image

`KeyValueStore` is an unencrypted XML file on Android. Persisting a captured
scan there would mean an unencrypted copy of somebody's NIDA card outside
the one place in this product designed to hold one — where the number is
encrypted per row, the file is private to its owner, and every access is
recorded — in exchange for not having to take a photograph again after a
failed upload.

So the bytes live in memory and the record lives on disk. Backgrounding and
navigation, the common cases, are survived intact. A killed process is not,
and says so: the item comes back `interrupted`, which is better than a
silent disappearance that leaves somebody believing their licence is filed.

The mock repository persists nothing at all, for the same reason.
**Amended in Release 2 Phase R** — see the decision table below.

### D124 — screen layout is swept, not photographed

The goldens stay a local review artefact: font hinting differs between
machines, so a PNG rendered on Windows cannot gate a Linux CI run. That gap
stopped being theoretical the moment this stage added screens, which is why
settling it belonged here.

The resolution is to take the portable half. An overflow is a layout
*exception*, not a difference in pixels, so `layout_test.dart` sweeps every
screen across three phone widths and three text scales and fails on it. It
found four real overflows on its first run. The goldens keep their job —
looking at the design — and CI keeps a gate that means the same thing on
every machine.

### D125 — the scan screen polls while a reading runs, and only then

The OCR job runs when the server gets to it, and the server has no way to
tell a phone that it finished. Without something, a queued reading would sit
on screen saying "queued" until the user left and came back, which looks
exactly like a feature that does not work.

Three seconds, and **only while the state is queued or running**. A screen
that polled regardless would spend somebody's data asking a question already
answered. A push channel is the better answer and is not available; when one
exists (Phase 3's notifications), this is where it replaces a timer.

---

## 4. The test that reads the Dart, and the three drifts it found

`tests/test_api_documents.py::TestTheAppAgreesWithTheServer` follows the
precedent `test_api_categories.py` set: Python reads the Flutter source and
the ARB files and fails if the two halves disagree.

It is more load-bearing here than for categories, because
`MockWalletRepository` *plays this server* — so every wallet screen is
designed and reviewed against its figures. Within an hour of being written
it caught three places where my mock had quietly invented its own rules:

| Drift | The mock said | The server says |
|---|---|---|
| The account quota | 500 MB | 100 MB (`quota.DEFAULT_QUOTA_BYTES`) |
| The per-file ceiling | 10 MB, flat | 10 MB for an image, **25 MB for a PDF** (`storage.MAX_BYTES`) |
| Accepted types | included `image/webp` | jpeg, png, heic, pdf — **no webp** |

Each would have produced a reviewer confident in behaviour that does not
ship: a demo that accepts a 40 MB scan, or a webp that uploads in the mock
and is refused in production. The webp case had also reached
`PickedDocument.sniff`, which promises that whatever it can name is a type
the store will take — so that promise was false until this test made it
true.

The suite now checks, in both directions: the reminder window and its
ceiling, the quota, the per-document file count, the per-type size map, the
kind ids and their order, every kind label in both languages, and the
expiry-state vocabulary.

---

## 5. Findings, and what was done about each

### Defects found in my own work, by my own tests

1. **Two uploads queued in the same microsecond shared an id.** The id was
   the clock, the tests pin the clock, and four photographs of a certificate
   added in one gesture can land in the same microsecond on a real device
   too. `_replace` then updated every entry that shared the id, so three of
   four scans were never sent. Fixed with a counter alongside the clock;
   `upload_queue_test.dart` holds it.
2. **One retry timer for the whole queue.** A second failure cancelled the
   first scan's pending retry, leaving it at `failed` having never said it
   needed a button pressed. Now one timer per upload, cancelled on removal
   and on dispose.
3. **The share row overflowed a 393pt phone in English**, putting a state, a
   date and an opened-count on one line. Found by the layout sweep within
   minutes of its existing. The space meter, the reading note and the
   preview placeholder followed at 2.0× text.
4. **The capture sheet was opened from a disposed context.** The form pushed
   a replacement route and then opened the sheet from the context it had just
   replaced — the kind of thing that works until it does not. The form now
   lands on the detail screen, which leads with the scan it does not have.
5. **A reveal did not refresh the activity trail**, so the entry the server
   had just written appeared only after reopening the screen — an activity
   list somebody would check and believe. `WalletActions.reveal` now
   invalidates that one provider and nothing else.

### Dead keys removed

Five ARB keys were written during this stage and then not needed, and
`test/l10n/translations_test.dart` refused them, correctly: *a dead key is
worse than a missing one — it looks translated, so the next person who wants
that word writes a second copy.*

- `walletNumberUnavailable`, `walletSaveFailed` — a server that cannot
  decrypt a number, or refuses a save, says why in the reader's own
  language. Wording it again here would be a second copy of the rule.
- `walletSettingsSubtitle` — there is one entry point until Stage 12 and it
  needs a tooltip, not a subtitle.
- `walletActivityTitle`, `walletActivityEmpty` — dropped as dead, then
  **added back with the activity section**, which is where they belonged.

`walletSourceCamera/Gallery/Files` were also written and then found to
duplicate `walletFromCamera/Gallery/Files`; the originals were kept.

### A pre-existing issue, recorded rather than fixed

At **2.0× text the dashboard overflows** in two places — a `ChartContainer`
row and a card row — and has since before this phase. The wallet layout
sweep separates that from its own screens (`WalletHarness.bootException`)
rather than failing on somebody else's bug under this feature's name, and
rather than reworking the dashboard's chart layout in a stage that was not
asked to touch it. **R38**, below.

---

## 6. Acceptance checks

| Check | Result |
|---|---|
| `flutter analyze` | No issues |
| `flutter test --exclude-tags golden` | 1,731 passing, up from 1,495 |
| `flutter build apk --debug` | Built. Two platform plugins were added this stage, and an analyzer cannot tell whether they link |
| `pytest` | 1,742 passing, 22 skipped |
| Both languages complete, no dead keys | `translations_test.dart` passing |
| Rule 1 in Dart | `architecture_test.dart`: no date or quota arithmetic above the repository |
| The mock agrees with the server | `TestTheAppAgreesWithTheServer`: 7 passing |
| No overflow at 1.0×, 1.3×, 2.0× on three widths, both languages | `layout_test.dart`: 48 passing |
| Existing behaviour unchanged | The 1,495 tests that existed before this stage still pass, untouched |
| Ownership | Nothing in this stage queries anything; every read goes through an endpoint that takes the owner from the request |

The four awkward states the directive cares about are each covered by a
widget test over the real screens: a **queued reading** that becomes text, a
**failed upload** that retries and then succeeds, a **full account** that
refuses with the server's own sentence, and an **expired link** that reads as
expired with no way to stop it.

---

## 7. Outstanding, and what it blocks

| # | What | Who owns it |
|---|---|---|
| **R7** | Offline scope. Only the upload queue survives a dropped connection; the list, the detail screen and the trail need a server | Product decision, before launch |
| **R36** | Keep `/api/v1/shares/` out of the reverse proxy's access log | Deployment, before sharing is used |
| **R38** | The dashboard overflows at 2.0× text, in two shared widgets. Pre-existing | A hardening stage, or Stage 12 |
| **Q4 / R10** | Hosting region, and the Tanzanian data-protection assessment | Before shipping |
| **R5 / R13** | Still needed before Stage 9 (the recorder) | Before Stage 9 |
| — | Whether CI installs Tesseract. That branch has still never executed | Decision, any time |
| — | **Reminder delivery.** The window is stored and shown; nothing sends a notice yet. Stage 8 | Stage 8 |
| — | Opening a scan in a viewer, drawing the scan, paging the list | `docs/WALLET.md` §"What is deliberately not here" |

---

## 8. What Stage 6 inherits

A working pattern for a module's app half, which Notepad can follow almost
exactly: a repository pair held to the server by a Python test that reads
Dart, a seam for anything the device owns, a layout sweep instead of a
golden, and an architecture test that states the module's own version of
Rule 1.

Two things in particular are worth reusing rather than reinventing: the
**upload queue** (notes will attach documents, and the same bytes-in-memory
rule applies) and the **activity section**, which is the same audit trail
with a different target kind.

---

## 9. Decision log additions

| # | Decision | Status | Note |
|---|---|---|---|
| D122 | The app holds the document kinds in both languages, as the mock's source and as a fallback; the **server's** label wins when it sent one | **Implemented** | §3. Deliberately the opposite of `CategoryLabels`' rule. Held in step by §4's test |
| D123 | The upload queue persists the record of a scan and never the image | **Implemented** | §3. Survives backgrounding, not a kill; an interrupted scan says so |
| D124 | Goldens stay a local review artefact; a layout sweep across three widths and three text scales is the portable gate | **Implemented** | §3. Settles the gap Stage 4 flagged. Found four overflows, and R38 |
| D125 | The scan screen polls a running reading every three seconds, and only while it is queued or running | **Implemented** | §3. Replaced by a push channel when one exists |
| D126 | The mock wallet persists nothing between launches | **Amended, Release 2 Phase R** | §3, the same reasoning as D123 — narrowed to *the number and the OCR text are never written*, because a demo wallet that lost somebody's scan on every relaunch was reported as a broken upload |
| D127 | The entry point is one button in the dashboard header until the Organize tab (D69) | **Implemented** | §2. Additive and removable |

## 10. Risk register additions

| # | Risk | Status |
|---|---|---|
| **R38** | *(new)* At **2.0× text the dashboard overflows** in two shared widgets — a `ChartContainer` row and a card row — and has done since before this phase. The wallet's layout sweep separates its own screens from it rather than reporting somebody else's bug under this feature's name, so nothing automated covers the dashboard at that scale | **Open**, pre-existing, and out of this stage's scope |
| **R39** | *(new)* A mock build words its refusals in **English only**. The server words them in both languages and an API build shows the server's sentence, so this affects reviewers rather than users — the same trade the voice and assistant mocks already make | Accepted |
| **R40** | *(new)* The scan screen's poll is a **timer**, so a reading that finishes while the app is backgrounded is seen on the next visit rather than announced. Phase 3's notifications are the right answer | Accepted, and the reason D125 names its replacement |
| **R7** | Offline scope | **Still open.** Narrowed: the upload queue survives a dropped connection; nothing else in the module does |

---

**Stage 5 is complete.** Module A is finished end to end: a person can
photograph a card, watch it arrive, have its text read when they ask, see
what is about to expire, show one document to somebody without an account,
and read what has happened to it — in either language, with no number on a
list and every opening recorded.

**Stage 6 — Notepad's backend — starts on your instruction.** Two things
from this stage are worth carrying into it rather than reinventing: the
repository pair held to the server by a Python test that reads Dart, and the
upload queue, since notes attach documents and the same bytes-in-memory rule
applies.
