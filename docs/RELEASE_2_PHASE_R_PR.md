> **This is the pull-request description for Release 2 Phase R, kept for the record.** It is a summary written for a
> reviewer, and it is **not** the authority on anything: `docs/RELEASE_2_PHASE_R.md`
> is the design record, `docs/WALLET.md` §18 is the feature view, and the code is
> the authority over all three. Where this file and a design record disagree, the
> design record is the one that was maintained.

# Both faces of a document, and showing them — Phase R

`release-2/phase-q` → `release-2/phase-n`

**Asked for, in one sentence:** *"let the app upload the ID and document in
the wallet, when a user want to view those document he just click on show
then the document is viewable to the user both sides"*

Two sentences, and they are two features. *Click Show and see it* is a screen
the wallet never had. *Both sides* is the one that needed a column.

```
5e4f0c3  a demo wallet keeps what somebody put in it              ← Phase R, after review
788075e  this description                                         ← Phase R
90df2ef  a scan opens inside the app, and says which face it is   ← Phase R, the app
1a107c8  a scan knows which face of the document it is            ← Phase R, the server
9b73495  the empty minutes state said the same thing twice        ← not Phase R
1d8d1db  Phase Q's pull-request description                       ← not Phase R
```

**Read the bottom two first and separately.** They are small, they predate
this phase, and they are only here because the branch split was never
finished — `release-2/phase-n` still carries Phase Q's four commits, so this
compare is Phase R plus those two leftovers rather than Phase R alone.

**`5e4f0c3` came after the rest had been built, tested and shipped as an
APK**, out of a bug report that turned out not to be a bug. *A demo wallet
that forgets* has a section of its own below, and it is the most interesting
commit here.

**One migration**, additive and needing no backfill:
`wallet/0006_phase_r_scan_side`.

---

## The upload was already built, and this did not touch it

The request says *"let the app upload the ID"*, and the two-step ticket has
done that since Phase 2 Stage 2. What was missing was **which face** a scan
is: a NIDA card was two indistinguishable rows of `822 KB` and `772 KB`, and
nothing anywhere could say which one was the back, or that the back had never
been photographed at all.

So no endpoint was replaced and no table was duplicated. One column, two
derived fields, and a screen.

---

## Blank means nobody said

`sides.UNSTATED` is the **empty string** — not *front by default*, not
*missing*. It is the truth about every scan uploaded before this column
existed and about every scan of something that has no sides, and it is what
makes the migration additive in **meaning** as well as in schema.
`payments.UNSTATED` on `transactions` is the precedent and the consequence is
the same shape: a blank payment method is not cash, and a blank side is not
the front.

**Nothing is inferred from the image.** The worst thing this feature could do
is show somebody the back of their ID labelled as the front, and a guess is
how that happens. So the **edge refuses** a side it does not recognise
(`wallet.scan.side.unknown`, 400, both languages) while `sides.normalised`
stays forgiving about a value already in the column — refuse at the boundary,
tolerate what is stored. The app reads an unknown side as `unstated` for the
same reason in the other direction: a newer server may know a word this build
cannot translate, and the honest rendering of one is *no label*.

---

## The gate that earned its place before it was finished

`sides.TWO_SIDED`'s first draft named **eight kinds and five of them did not
exist** — `national_id`, `voter_id`, `student_id` and two more, guessed from
what a wallet usually holds instead of read from `kinds.ALL`.

Nothing would have failed. A kind that does not exist can never match, so
`asks_for_sides` would have answered false for every document, the capture
screen would never have offered the choice, and no test anywhere would have
said why. **A list of guesses nobody checks is a list that silently does
nothing.** `test_every_two_sided_kind_is_a_real_kind` is the gate, and
`test_the_mock_asks_about_the_same_two_faced_kinds` is its other half —
the app keeps its own copy because the mock plays the server, and a drift
there is invisible twice over.

The list is **advice, not a constraint**: nothing refuses a `back` on a
certificate. A guess hardened into a refusal is a guess somebody has to work
around.

---

## The decision to review hardest: bytes, never a URL

`WalletRepository.scanBytes` answers with a `Uint8List`, and that is two
decisions in one.

It gives the viewer **one code path**. A mock build composes a placeholder,
an API build fetches the signed link, both hand back bytes, so `Image.memory`
is the only widget the screen needs and there is no branch in it.

And it keeps a capability out of a cache. `Image.network` would put somebody's
identity document into Flutter's image cache **keyed by a URL that is itself
the authorisation**. `scanBytesProvider` is `autoDispose` where
`ocrTextProvider` beside it deliberately is not: a few kilobytes of text is
worth keeping while somebody moves around the wallet, and a photograph of a
NIDA card is not. That is D123 on the reading side.

`ApiClient.fetchBytes` is `putBytes`' reading half and carries **no
credential**, for that method's own reason — under the `s3` provider the
address is an absolute URL to a bucket, not this server, so a bearer header
would hand this account's Google ID token to somebody else.

The honest cost: the whole scan is in memory while it is on screen, where a
URL would have streamed. For one card-sized image, against putting it in a
shared cache, that is the trade this phase chose.

---

## The placeholder is composed, not rasterised

`scan_placeholder.dart` writes a PNG byte by byte — IHDR, stored deflate
blocks, Adler-32, CRC-32 — where the obvious version was a `Canvas` and
`toImage().toByteData(png)`. **That version hung nine layout sweeps.**

A widget test's fake clock never completes an engine future. `testWidgets`
runs its body inside `FakeAsync`, and `Picture.toImage`, `Image.toByteData`
and `decodeImageFromPixels` are completed by the rasterizer rather than by a
timer in that zone. Measured rather than reasoned: twenty frames over a
second of fake time, future still pending, where the same call in a plain
`test()` returns in milliseconds.

The cost is not one test. `test/wallet/layout_test.dart` and
`test/core/screen_accessibility_test.dart` open **every** destination and wait
for it to settle, so a screen whose content never arrives hangs the gates that
review every screen — and all nine failures said only `pumpAndSettle timed
out`, which points at the test rather than at the cause.

What settles a screen is the **bytes arriving**, not the picture appearing.
`Image.memory` does not resolve under that clock either — unresolved,
`pixels: null`, zero size, until `tester.runAsync` — which matters twice,
because an image with no size also claims no gestures.

**No words are drawn on the image.** Composing glyphs by hand is a font
renderer, and the words a reviewer needs — which face, how big, which face is
missing — are on the screen around it as real widgets in the reader's own
language, where the layout sweeps and the contrast gate can see them. The
front and the back are drawn with different layouts, so paging between them
visibly does something.

---

## Asking which face, before the camera opens

*Which side is this?* comes **in front of** the source picker, so the camera
opens knowing what it is pointed at. Asking afterwards also works and is
worse: the photograph is taken, the person has moved on, and the answer
becomes a form to fill in. Asked only where the **server** says the question
has an answer, and the missing face is offered first and labelled *Not
uploaded* — an order and a hint, never a restriction, because a second
photograph of the front is what somebody does when the first was blurred.

`QueuedUpload.side` is **persisted** with the rest of the record, and that is
load-bearing *because* the bytes deliberately are not (D123): a queue that
came back from a killed process having forgotten it was going to be the back
is a queue asking for the wrong photograph.

---

## Two things I got wrong, and re-measured

Both are in the design record in full. They are here because a reviewer
should know the shape of them.

**The viewer could not be swiped.** Two scans, *1 of 2*, no gesture moving
it, no error, no exception, every test passing. The first diagnosis was that
`InteractiveViewer` was eating the horizontal drag — plausible, consistent
with the symptom, and **false**: panning was gated on zoom, the app rebuilt,
and it still would not swipe. The cause was the **`PageController`**, built on
the first frame that had the file list so it could take `initialPage`, which
left the `PageView` swapping from its own internal controller to a different
one and keeping a scroll position the new one does not own. Nothing says so;
it simply stops scrolling. One controller in `initState` now, the starting
page applied with `jumpToPage`. Panning is still gated on zoom because it is
right on its own terms, and not because it fixed anything.

**"Image decoding is fine under the fake clock" is false**, and I had written
it into four files before measuring it. See above for what is actually true.

The lesson this phase adds to Phase N's: *a plausible cause that is not
re-measured after the fix is a guess that gets written down.*

Both of those were mine. A third thing turned out to be wrong after review
and was nobody's mistake — an inherited decision (D126) that read correctly
on paper and not in somebody's hands, because **a demo build that forgets
everything looks exactly like a feature that does not work**. It has a
section of its own below.

---

## What the gates said

- **Three gates fired on the new route** and all three were right: the router
  test wanted it classified, the sweep-coverage gate wanted a sweep to open
  it, and the accessibility gate wanted it checked in both themes at 2.0×
  text. All three are now satisfied by name rather than by exemption.
- **Seven existing capture tests broke honestly.** They seed a NIDA card and
  now meet the side question first. Reseeded with a certificate — each is
  about a source, a refusal or the queue, not about faces — with a comment
  saying so.
- **No gesture test can hold the swipe fix.** Three were written and all three
  passed with the defect deliberately restored: `fling` at the `PageView`
  dispatches at its own render object; the image is unresolved under the fake
  clock and claims nothing; resolving it with `runAsync` still loses the arena
  to a fast horizontal drag. A test that cannot fail is worse than no test, so
  the one that ships asserts the flag and was checked by breaking it.

---

## A second defect only a phone could show

*"I have attempted to upload the document, but it does not appear in the
system after the upload is completed."*

Reported against the APK built from `788075e`, and **it was not an upload
defect.** Reproduced on a device: the scan stored correctly, appeared
immediately as a row carrying its side badge, and was gone after a restart.

That build has no `API_BASE_URL`, so every repository is a mock — and
`MockWalletRepository` deliberately kept nothing between launches (D126), for
D123's reason: a reviewer who types their real NIDA number into a demo build
should not find it in `shared_preferences` afterwards. That argument is right
about the number and wrong about everything else, because **from outside, a
demo wallet that forgets is indistinguishable from an upload that failed.**

So D126 is reversed, narrowly, on the owner's decision after the trade was
put to them. `wallet_store.dart` keeps the documents, their scans **with
which face each one is**, the links and the trail. It still never writes:

- **the document number**;
- **the OCR text**, on the same list for the reason that settles it — the
  text of a card contains the number (D76, D112);
- **a share token**, because that one *is* the capability, which is why the
  server stores it hashed and shows it once.

The outcome D123 exists to prevent therefore still cannot happen. A restored
document asks for its number again, which is the honest state rather than a
silent blank.

**Why 796 passing tests did not catch it:** every wallet test builds its own
repository and **none ever restarted one**, so a mock that discarded
everything on relaunch was invisible to the suite by construction — not
missed, unreachable. `wallet_store_test.dart` is the shape that reaches it:
build a **second** repository over the same store, which is what a relaunch
is. Eight tests — three on what survives, three on what must never be written
down, one on a build with no store, one on unreadable state seeding a working
demo rather than opening to an error.

One sharp edge fell out of it immediately: passing `seed: const []` gave a
repository that threw `Cannot add to an unmodifiable list` on the first
`create`. The seed list is copied now.

Verified the way the defect was found rather than only in a test: add a Back
scan, `am force-stop`, relaunch — the scan is still listed with its badge,
and the sentence beneath has become *"The front has not been added yet"*,
which it can only say by having read the side back off disk.

---

## The figures

| | |
|---|---|
| Phase R's four commits | 3,692 insertions — 574 server, 2,388 app, 253 this description, 477 persistence. The whole compare is 3,780; the rest is the two leftovers |
| Migrations | one, additive, no backfill |
| New endpoints | none |
| Python tests added | 28 (`test_wallet_sides.py`) + 12 (`test_api_documents.py`, incl. two cross-language gates) |
| Dart tests added | 31 — 23 in `scan_sides_test.dart`, 8 in `wallet_store_test.dart` |
| `flutter analyze` | 0 issues |
| `flutter test test/wallet/ test/core/` | 804 passed |
| `pytest` | 4,035 passed, 23 skipped |
| On a device | driven end to end on an emulator — Show, the card, the counter, *the back has not been added yet*, paging to 2 of 2 |

---

## What is not done

- **No PDF renderer.** The viewer shows a PDF for what it is and offers the
  link out. `docs/WALLET.md`'s *"drawing the scan"* entry is narrowed to this
  one case rather than deleted — the same shape as D78 on the server.
- **No sharpening, and no zoom beyond the file.** `InteractiveViewer` scales
  what arrived.
- **No rotation, crop or retouch.** Editing somebody's identity document is a
  different feature with a different risk, and a viewer that can alter what it
  shows is not a viewer.
- **No thumbnail on the list.** Still Phase 4's: a list of twenty documents
  would be twenty fetches of somebody's identity papers, and the viewer's
  `autoDispose` argument runs the other way on a screen people scroll past.
- **No third face.** A passport is a booklet whose photographed page is the
  data page, and `TWO_SIDED` deliberately leaves it out.
- **Kiswahili quality is still unmeasured** (R16), now across eleven more
  keys.

---

## Deployment

One additive migration and nothing else. No new setting, no new credential,
no new dependency, no new endpoint. A server that has not run
`wallet/0006_phase_r_scan_side` answers exactly as it did before; a client
that never sends `side` is a client every scan of which reads *nobody said*,
which is what it means.
