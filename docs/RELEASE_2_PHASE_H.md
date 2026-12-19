# Release 2, Phase H — Smart Wallet: scanning, showing, and the Link that went

Four things, and the first two are the same complaint from two directions:
**Smart Wallet could store a document and could not show one**, and
**filing one did not start with the camera**. Then the Link section is
removed from the app, and the list cards across the product are
reorganised.

The directive's own words for what was wrong: *"When a user clicks Show,
open a dedicated document-viewing screen that displays the complete
original document rather than only its metadata or a thumbnail."* There was
no such screen. `document_file_screen.dart` drew an icon and the sentence
*"The scan opens outside LifePilot. Use Open to get a link to it."* — so
looking at your own passport meant a signed URL, a browser, and five
minutes before the link expired.

---

## 1. The viewer (`document_viewer_screen.dart`)

`/documents/:id/view`, an errand over the shell.

### It takes a document, not a file

The front and the back of a card are two rows in `document_file` and **one
thing a person came to look at**, so the route takes a document id and
pages horizontally through every stored file. `?file=` opens on a
particular page, which is how the scan list leads here without losing its
place.

Only **stored** pages are drawn. A ticketed row is a file somebody was
promised and not one they have — risk R94's distinction, applied to
presence rather than to size — so a scan still going up produces
*"This page has not finished sending"* rather than a drawing failure.

### The bytes come through the repository, not through `Image.network`

`WalletRepository.fileBytes` is new, and the reason it exists rather than
handing the signed URL to an `Image` is twofold:

- **A mock build has no server.** `Image.network` over a `mock://` address
  draws a broken-image glyph, which would have left the viewer unreviewable
  in exactly the build this product is reviewed in — the same hole risk R48
  found in the notification inbox.
- **An expired link is an ordinary event, not a rendering failure.** The
  link is a five-minute capability and a document can sit open for ten, so
  being refused is the common case. Through the repository it becomes an
  `ApiFailure` the screen can offer *try again* for; through `Image.network`
  it is a glyph with nothing to say.

The signed expiring URL is unchanged — `downloadUrl` still issues it,
`ApiClient.getBytes` still carries **no credential** when fetching it (the
read half of `putBytes`'s argument), and nothing anywhere holds a permanent
address for a scan. What changed is who performs the GET.

The bytes live in `documentPageBytesProvider`, which is `autoDispose`:
leaving the screen drops them. **Decision D123 applied to reading**, which
this screen is the first thing in the app to do.

### Zoom, rotation and fit

`InteractiveViewer` is the zoom — the framework's, not a package's; pinch,
pan and double-tap over an `Image.memory` is what it does, and a dependency
for it would be weight for nothing.

Rotation is a `RotatedBox` and therefore **layout, not pixels**: no
re-encode, no quality lost, no second copy of a NIDA card in memory. It
swaps the child's intrinsic dimensions, so a page turned sideways is fitted
sideways and nothing is cropped. It is a **view** state and is deliberately
not saved — the file in the store is what the scanner rectified, and a
viewer must not quietly become an editor of it.

*Fit to screen* is both a double-tap and a control in the app bar. The
gesture is the one people try first and the one nobody can see; the button
is for everybody else. That is why the `TransformationController` lives on
the **screen** and not on the page: the bar resets the zoom of whatever is
on screen, and a page cannot be asked from above.

### PDFs

`pdfrx`, which is the one thing here that needs a renderer: it pages, zooms
and scrolls within the file, so a multi-page PDF navigates inside the page
this screen gives it. Its own error banner is replaced, because an English
sentence from a package on a Kiswahili screen is risk R78's defect arriving
through a dependency.

### What the accessibility sweep caught, twice

`labeledTapTargetGuideline` reported *a tappable image with no name*. The
first fix — a `Semantics` wrapper over the `GestureDetector` — **did not
work and looked like it had**: those are two nodes, so the annotation went
on one and the tap action on the other, and the guideline reported the same
complaint about the same node. `MergeSemantics` makes the subtree one node,
which is where a label and an action have to be together.

---

## 2. Scanning into the wallet (`document_scan_screen.dart`)

`/documents/scan`, four steps on one screen: the kind, the pages, the
details, the confirmation.

Filing a document used to be: open a form, name it, save it, open the
document you just made, press *Add a scan*, pick a source, wait. A scan was
something you attached to a record that already existed, so the obvious act
— *point the phone at my licence and keep it* — was six steps and did not
start with the camera.

**No path changed.** `/documents/new` is the form it always was; it is
simply no longer what the wallet's primary button points at. That is the
arrangement Phase G made for a transaction, for the same reason.

### The scanner is a seam, and it is ML Kit

`DocumentPicker.scan({pageLimit})` is new beside `pick`, returning one
`PickedDocument` per page. It is not a fourth `DocumentSource`: the three
sources answer *where did one file come from*, and this is a session that
finds the edges of a card, rectifies it and comes back with several pages in
order.

`DeviceDocumentPicker` opens **Google ML Kit's document scanner**
(`google_mlkit_document_scanner`), which is the honest answer to §4 of the
directive. Boundary detection, automatic capture when the frame settles,
perspective correction, shadow and glare flattening, crop, rotate, retake,
reorder and delete over the captured set — that is computer vision, on the
device, with no network call and no account. Writing it in Dart over a raw
camera preview is not the small undertaking it sounds like, and nothing in
this app would have been better for the attempt.

Three things about the integration are worth knowing:

- **JPEG and not PDF**, though the scanner offers both. A *page* is what the
  wallet stores, what OCR reads and what the viewer draws; a PDF would hand
  back one opaque file whose pages this app could then neither reorder nor
  remove.
- **Cancelling arrives as an exception.** The plugin reports everything on
  one error code and distinguishes in the message, backing out included, so
  `scan` reads the message and returns an empty list. Treating it as a
  failure would show somebody an error for changing their mind, which is the
  one thing `pick`'s contract is careful about.
- **The scanner's page files are read into memory and deleted.** It writes
  each page into the app's cache, which is exactly the unencrypted copy of
  somebody's identity document D123 keeps out of this app's storage. The
  same bargain `DeviceAudioRecorder` strikes with the recording plugin's
  temporary file.

A device whose Play Services module never installed raises
`PickBlocker.noScanner` — a state and not an assumption — and the screen
answers it by saying the camera still works rather than by failing.

### The session holds the pages, and nothing writes them down

`ScanController` owns an immutable `ScanSession`. The pages are
`ScannedPage`s: bytes in memory, a local id so they can be removed and
reordered, and a cheap FNV-1a fingerprint so the same page is not added
twice.

The fingerprint is **a guard, not a gate**, and deliberately not a checksum:
the question is *did the scanner hand back the page I already have*, which
happens when somebody taps *Add a page* and scans the side they already did.
Nothing adversarial is involved, and a `crypto` dependency for a comparison
inside one session would be the wrong trade. The server's
`checksum_sha256` is the one that has to be a checksum, and it is computed
where it matters: in the store, over what actually landed.

A process killed mid-review loses the pages. That is the cost
`QueuedUpload` already accepts, for the same reason, and the scanner is
quick.

### Duplicate documents needed no new idea

`POST /api/v1/documents/` now takes an `idempotency_key`, and
`wallet.Document` carries it (migration `0006`, additive, no backfill). The
mechanism is `services.create_transaction`'s, which has taken one since
Phase 1 for exactly this case: a save whose reply was lost to a dropped
connection and pressed again.

Three things about it:

- **The lookup comes before every refusal.** A retry is not a new request to
  validate; it is the same one arriving twice, and the answer is the row.
  **200, not 201** — `POST /transactions/` draws the same distinction.
- **The key is minted once per session** and kept across retries, so the
  impatient second tap is stopped by `isWorking` and the one that matters —
  the retry after a timeout — is stopped by the key.
- **Uniqueness is per owner and skips the blank.** Two phones can mint the
  same clock-derived key and must not collide on each other's accounts; and
  every row filed before this phase holds `""`, which a global `unique=True`
  would have made an integrity error. `tests/test_isolation.py` holds both.

### The pages go through the upload queue

Not awaited by the save. The queue sends them one at a time, retries a lost
connection twice, survives the screen going away, and says so when a page is
refused — all of which already exists and none of which a save button should
reimplement. So the confirmation is honest about what has happened: the
document is filed, and the pages are on their way.

### What the layout gates caught

A **two-pixel** change to the kind tile — a `ConstrainedBox` taking it from
46 to the 48pt touch-target floor — pushed *Open the scanner* past the fold,
and a `ListView` builds lazily, so the button was **absent from the widget
tree** rather than merely off screen. That is D418's measurement arriving
again, and the test that caught it reported a missing widget three steps
away from the cause. The buttons now live outside the scroll view.

And the step indicator was an **action** in the app bar, where at 2.0x text
an unconstrained `Text` squeezed the title to **1.3** of 320 points. No
overflow and no exception, so every layout sweep passed and only the
contrast guideline noticed — by sampling a node too narrow to hold a glyph
and reporting 1.00:1. That is the assistant's usage badge, defect for
defect, and `AppTopBar` has had a `subtitle` all along.

---

## 3. The Link functionality, removed from the app

*Links you have made* sat between the scans and the activity on the detail
screen, with *Create link* under it. Gone, along with `share_sheet.dart`,
`document_share.dart`, the repository's three share methods, and 23 ARB keys
in both languages — a dead ARB key is worse than a missing one, so they
could not simply be left.

**The server's half is untouched**, which is what the directive asks for:
`backend/api/shares.py`, the `wallet_documentshare` table, the retention
sweep that removes dead links, the public `/api/v1/shares/{token}/`
resolver and the three `share_*` audit events all still exist. So a link
somebody made before this change still resolves, still expires on its own,
and still appears on the activity trail below when a stranger opens it.
Which is the point of keeping the trail: the one thing an owner can no
longer do from the app is make another.

`EventLabels` keeps all three sentences in both languages, because
`tests/test_audit.py::TestTheWords` is right to insist — the events are the
server's to record, and a Kiswahili reader must not meet an English history
of their own documents (risk R78).

---

## 4. The cards

A density pass had already been taken at the **token** level: `cardPadding`
12, `cardGap` 8, `sectionGap` 20, and `sm` vertical padding on the shared
list rows. What remained was the per-card reorganisation, which is the half
the directive is explicit about: *"Do not simply shrink every component
proportionally. Reorganize card content intelligently."*

Measured before and after with a throwaway probe over fourteen
destinations, at 393x851:

| | before | after |
|---|---|---|
| the finance hub | 556 | 516 |
| the organize hub | 318 | 258 |
| documents | 556 | 466 |
| notes | 384 | 312 |
| recordings | 294 | 258 |
| goals | 593 | 569 |
| **all fourteen** | **9,330** | **9,008** |

What changed, and why each is a reorganisation rather than a shrink:

- **`HubRow`** — the badge goes from `lg` (48) to `md` (40), which is what
  that token's own doc comment has always said it is for: *"the default, for
  hub rows and settings"*. `lg` is 48 because it is the minimum touch
  target, and that matters for a badge that **is** the control; here the
  whole card is the target. And the count moves from a third line of its own
  to beside the name — it is the one fact on the row that changes, so it
  belongs where the eye already is.
- **`DocumentCard`** — the expiry badge moves onto the kind line in its
  compact form. This one **loses** something and the trade is stated:
  *Expired 47 days ago* becomes *Expired*, and the sentence is one tap away
  on the detail screen, which draws the non-compact badge. 90 points across
  six rows is a seventh row on a phone, and the list's whole ordering is
  justified by the state rather than by the number of days.
- **`NoteCard`** — the excerpt goes from two lines to one, which is the rule
  `DocumentCard`'s own note line already followed: a hint that there are
  words and roughly what they are, with the note one tap away.
- **The meeting row** — a hand-rolled 44x44 square with a literal
  `size: 22` glyph becomes `AppIconBadge`. Two numbers invented in a feature
  widget, which is the thing `AppIconSize` exists to prevent.
- **`GoalCard`** — tighter gaps around the progress bar, which is half of a
  statement its caption completes.

**What was deliberately not touched**, and why:

- **The dashboard** (1,774 points over eight cards). Its cards are the
  balance ring and two charts, and shrinking a visualisation is not
  compaction. It also has in-flight work in the tree.
- **The container cards** — the budget list (546), a settings group (404),
  the year comparison's table (698). Their height *is* their content; the
  rows inside them already took the previous pass's `sm` padding.
- **`CategoryIcon` on the goal and budget rows.** Tried at `AppIconSize.lg`
  and reverted: that parameter is the **circle**, not the glyph (the default
  is 40 and the glyph is half of it), so `lg` would have drawn a 24pt circle
  around a 12pt icon — four points bought for an icon nobody can read. The
  measurement said the row's height was set by its two lines of text anyway.

---

## What is not done

- **No test has driven the ML Kit scanner.** It is a platform plugin behind
  a seam, so `flutter test` reaches `FakeDocumentPicker` and never the
  device half — which is the arrangement every other device capability has,
  and the same gap `docs/RELEASE_1_PHASE_2_CLOSE_OUT.md` records for the
  `s3` storage provider. What is verified is that the Android build links
  it: `flutter build apk --debug` succeeds with both new plugins.
- **No test has rendered a real PDF.** `pdfrx` loads `pdfium` natively, and
  a widget test has no engine for it; the viewer's PDF branch is reached
  only on a device. Its failure path is this app's own error state, which is
  tested.
- **Rotation is not persisted**, by design (see above). Somebody who wants a
  page stored the other way up re-scans it, which the scanner's own editor
  does before the upload.
- **The scan session does not survive the process being killed.** D123's
  cost, stated.

---

## Seen on a device

`docs/screenshots/` holds nine captures from an Android 14 emulator at
1080x2340 (density 440, so 393x851 logical), driven through the whole
workflow:

| | |
|---|---|
| `01-wallet-list-compact.png` | The list: five documents and the space meter on one screen, with *Show* on every card that has a page |
| `02..05-scan-step*.png` | The four steps — kind, pages, details, saved |
| `06-viewer-page1.png` | The viewer, fitted |
| `07-viewer-rotated-page2.png` | The second side of a card, turned a quarter |
| `08-viewer-from-scan.png` | *Show the document*, straight from step 4 |
| `09-organize-hub-compact.png` | The hub rows with the count beside the name |

Two things were found by looking rather than by a test, and both are
recorded above where they were fixed: the viewer drew the page at its
intrinsic size inside a loose `Center`, and `DocumentCard` truncated its
kind label — which is what made the duplication with the title visible.
A screenshot you do not open proves nothing, and neither does a layout
sweep: a picture that is too small overflows nothing.
