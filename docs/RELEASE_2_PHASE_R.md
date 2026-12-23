# Release 2 Phase R — Both faces of a document, and showing them

**Asked for:** *"let the app upload the ID and document in the wallet, when a
user want to view those document he just click on show then the document is
viewable to the user both sides"*

Two sentences, and they are two features. The second — *click Show and see
it* — is a screen the wallet never had. The first, *both sides*, is the one
that needed a column: until this phase a scan was a scan, so an ID card was
two indistinguishable rows of `2.1 MB` and nothing could say which one was
the back or that the back was missing.

The upload itself was **already built** (Phase 2 Stage 2, the two-step ticket)
and this phase did not touch it. What it added is which face a scan is, and
what to do with that.

---

## 1. What shipped

**Server** (commit `1a107c8`)

| | |
|---|---|
| `backend/wallet/sides.py` | the vocabulary and the rules, framework-free |
| `wallet/0006_phase_r_scan_side` | `DocumentFile.side`, additive, no backfill |
| `backend/api/documents.py` | `side` on the ticket and the payload; `asks_for_sides` and `missing_sides` on a document |
| `src/lifepilot/refusals.py` | `wallet.scan.side.unknown`, both languages |
| `tests/test_wallet_sides.py` | 28 tests, including the gate below |
| `tests/test_api_documents.py` | 10 endpoint tests, and two cross-language gates |

**App**

| | |
|---|---|
| `domain/document_file.dart` | `ScanSide` — the app's copy of the vocabulary |
| `domain/document.dart` | `asksForSides`, `missingSides`, `isMissingASide` |
| `domain/wallet_repository.dart` | `scanBytes`, and `side` on `upload` |
| `core/api/api_client.dart` | `fetchBytes` — `putBytes`' reading half |
| `data/scan_placeholder.dart` | a PNG composed byte by byte |
| `screens/scan_viewer_screen.dart` | the viewer |
| `widgets/capture_sheet.dart` | *Which side is this?*, in front of the camera |
| `test/wallet/scan_sides_test.dart` | 23 tests |

`docs/WALLET.md` §18 is the feature view. Everything below is why.

---

## 2. Blank means nobody said

`sides.UNSTATED` is the empty string. Not *front by default*, not *missing*:
every scan uploaded before this column existed was uploaded by a client that
was never asked, and that is a true statement about those rows rather than a
gap in them. It is what makes the migration additive **in meaning** as well
as in schema, which is v13's own test, and `payments.UNSTATED` is the
precedent — a blank payment method is not cash.

Nothing is inferred from the image. The worst thing this feature could do is
show somebody the back of their ID labelled as the front, and a guess is how
that happens. So the **edge refuses** a side it does not recognise
(`wallet.scan.side.unknown`, 400, worded in both languages) while
`sides.normalised` stays forgiving about a value already in the column — the
same division as everywhere else: refuse at the boundary, tolerate what is
stored.

The app reads an unknown side as `unstated` for the same reason in the other
direction: a newer server may know a word this build cannot translate, and
the honest rendering of one is *no label*.

---

## 3. The list of two-faced kinds, and the gate that saved it

`sides.TWO_SIDED` names five kinds. The first draft named **eight, and five
of them did not exist** — `national_id`, `voter_id`, `student_id` and two
more, guessed from what a wallet usually holds rather than read from
`kinds.ALL`.

Nothing would have failed. A kind that does not exist can never match, so
`asks_for_sides` would have answered false for every document, the capture
screen would never have offered the choice, and no test anywhere would have
said why. **A list of guesses nobody checks is a list that silently does
nothing**, and
`test_every_two_sided_kind_is_a_real_kind` exists because of it.

The app keeps its own copy (`MockWalletRepository.twoSidedKinds`) because the
mock plays the server, and
`test_the_mock_asks_about_the_same_two_faced_kinds` holds the two equal. A
drift there is invisible twice over: a kind only the Dart has offers *Front /
Back* for a certificate in the build every wallet screen is reviewed in, and
a kind only the server has is a card whose back nobody is ever asked for.

The list is **advice, not a constraint**. Nothing refuses a `back` on a
certificate: a guess hardened into a refusal is a guess somebody has to work
around.

---

## 4. Bytes, not a URL

`WalletRepository.scanBytes` returns a `Uint8List`. Two reasons, pointing the
same way.

**One code path.** A mock build has no server to fetch from and an API build
has a signed link; both answer with bytes, so `Image.memory` is the only
widget the viewer needs and the screen has no branch in it.

**Where a signed URL would otherwise end up.** `Image.network` would put
somebody's identity document into Flutter's image cache, keyed by a URL that
is itself a capability. `scanBytesProvider` is `autoDispose` — deliberately
unlike `ocrTextProvider` beside it, because a few kilobytes of text is worth
keeping while somebody moves around the wallet and a photograph of a NIDA
card is not. D123 on the reading side.

`ApiClient.fetchBytes` carries **no credential**, which is `putBytes`'
argument unchanged: the signed token *is* the authorisation, both receiving
endpoints take none, and with the `s3` provider the address is an absolute
URL to a bucket — a bearer header would hand this account's Google ID token
to a server that is not this account's.

---

## 5. The defect that shaped the mock

The placeholder started as twelve obvious lines: a `PictureRecorder`, a
`Canvas`, the document's title and kind written on a card with
`ParagraphBuilder`, then `toImage().toByteData(png)`. It worked in a plain
`test()` and hung **nine layout sweeps**.

**A widget test's fake clock never completes an engine future.** `testWidgets`
runs its body inside `FakeAsync`; `Picture.toImage`, `Image.toByteData` and
`decodeImageFromPixels` are completed by the rasterizer rather than by a
timer in that zone. Measured rather than reasoned — a probe pumped twenty
frames over a second of fake time and the future was still pending, where the
same call outside `testWidgets` returns in milliseconds.

What that costs is not one test. `test/wallet/layout_test.dart` and
`test/core/screen_accessibility_test.dart` open every destination and wait for
it to settle, so a screen whose content never arrives **hangs the gates that
review every screen** — and all nine failures said only `pumpAndSettle timed
out`, which points at the test rather than at the cause.

What settles a screen is the **bytes arriving**, not the picture
appearing — and that distinction is the fix. A PNG composed in pure Dart
completes under the fake clock, so the viewer leaves its loading state and
every sweep can measure it: `scan_placeholder.dart` writes IHDR, stored
deflate blocks, Adler-32 and CRC-32, synchronously, with no dependency and no
engine.

An earlier draft of this section claimed *image decoding is fine under the
same clock*. It is not, and the claim was written down four times before it
was measured: `Image.memory` is `unresolved` with `pixels: null` and a zero
size after a simulated second of pumping, and resolves only inside
`tester.runAsync`. So a widget test lays this screen out around an image that
has no size — which is all the sweeps need, and which is why the test that
proves these bytes are a real PNG checks the **signature** rather than
looking at a picture.

Two consequences worth stating. The front and the back are drawn with
**different layouts** — a portrait block and lines, against small print and a
signature strip — so paging between them visibly does something, which is the
behaviour the viewer exists for. And there are **no words on the image**:
composing glyphs by hand is a font renderer, and the words a reviewer needs —
which face, how big, which face is still missing — are on the screen around
it as real widgets in the reader's own language, where the layout sweeps and
the contrast gate can see them.

---

## 6. Asking at capture, not afterwards

*Which side is this?* comes **before** the source picker, so the camera opens
knowing what it is being pointed at. Asking afterwards also works and is
worse: the photograph is taken, the person has moved on, and the answer
becomes a form to fill in rather than part of taking it. It is asked only
where `asksForSides` says the question has an answer.

The missing face is offered first and labelled *Not uploaded* — an order and
a hint, never a restriction, because a second photograph of the front is what
somebody does when the first one was blurred.

`QueuedUpload.side` is **persisted** with the rest of the record, and that is
load-bearing precisely because the bytes are not (D123): a queue that came
back from a killed process having forgotten it was going to be the back is a
queue asking for the wrong photograph.

---

## 7. The defect only a phone could show, and the wrong diagnosis first

**The viewer could not be swiped.** Two scans, the counter reading *1 of 2*,
and no gesture moved it — no error, no exception, and every test passing. It
surfaced in the first minute of using the screen and in none of the gates,
which open it, measure it and move on.

The first diagnosis was wrong, and that is the part worth keeping. An
`InteractiveViewer` wraps each page; a pan is a horizontal drag and so is
paging; the inner widget wins. Plausible, consistent with the symptom, and
**false** — panning was gated on zoom, the app was rebuilt, and the screen
still would not swipe. One rebuild, one screenshot, and a theory that would
otherwise have been written up as the cause.

The cause was the **`PageController`**. It was built on the first frame that
had the file list, so that it could take `initialPage` — which means the
`PageView` spent its first frames with a **null** controller, using its own
internal one, and then had a different controller handed to it. The view
stays attached to a scroll position the new controller does not own, and
nothing anywhere says so: it simply stops scrolling. One controller is now
made in `initState` and never replaced, and where to open is applied with
`jumpToPage` in a post-frame callback. Measured the same way the wrong answer
was: rebuild, swipe, *2 of 2*.

**Panning is still gated on zoom**, because it is right on its own terms and
not because it fixed anything.

**No gesture test can hold any of this**, which is why the one that ships
asserts the flag instead. `tester.fling` on the `PageView` dispatches at its
own render object and walks past everything in front of it; flinging at the
image does no better, because under the fake clock the image is unresolved
and claims nothing; and resolving it with `runAsync` still hands a fast
horizontal drag to the `PageView`. All three were tried with the defect
deliberately restored and all three passed. A test that cannot fail is worse
than no test.

Phase N's lesson in a new shape — *a test that replaces the suspect code
cannot find a fault in it* — plus one of this phase's own: **a plausible
cause that is not re-measured after the fix is a guess that gets written
down.**

---

## 8. What is deliberately not here

- **No PDF renderer.** The viewer shows a PDF for what it is and offers the
  link out. `docs/WALLET.md`'s *"drawing the scan"* entry is narrowed to this
  one case rather than deleted — the same shape as D78 on the server, where
  PDF minutes waited for a renderer that was statement-shaped.
- **No sharpening, and no zoom beyond the file.** `InteractiveViewer` scales
  what arrived; a scan photographed at 480p does not become readable by being
  magnified.
- **No rotation, crop or retouch.** Editing somebody's identity document is a
  different feature with a different risk, and a viewer that can alter what
  it shows is not a viewer.
- **No thumbnail on the list.** Still Phase 4's, and still asynchronous: a
  list of twenty documents is twenty fetches of somebody's identity papers,
  and the viewer's `autoDispose` argument runs the other way on a screen
  people scroll past.
- **Nothing is read from the image to decide a side.** §2.
- **No third face.** A passport is a booklet whose photographed page is the
  data page, and `TWO_SIDED` deliberately leaves it out.
