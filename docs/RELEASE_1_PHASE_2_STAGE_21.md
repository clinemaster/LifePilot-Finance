# Release 1, Phase 2 — Stage 21: a link you can actually open

**Status: complete.** A promise that could only be collected by hand.

> Strategy §7 promises somebody a copy of everything they own. The only
> way to collect it was to **read a signed URL off the screen**, find a
> browser, and finish inside the five minutes before the capability
> expired.

That is risk **R56**, open since Stage 11 with the note *"needs a path, a
permission and a plugin"*. Three screens shared the shape — a copy of your
data, a document's scan, a meeting's audio — and all three showed the link
as `SelectableText`.

The wallet said so in its own comment:

> *"Copied rather than launched. **Opening a URL needs a plugin this app
> does not carry yet**, and handing somebody a link they can paste is
> better than a button that silently does nothing."*

Fourth stage running where the code named the missing piece and the
condition for closing it. R50 said *"the day a provider reports one"*; R62
said *"it would be unreadable to the person it is for"*; R55 said *"a
player is a platform capability"*; this one said *"a plugin this app does
not carry yet"*.

---

## 1. What it does not do

Stage 11 chose to **show** these links rather than open them, and gave a
reason worth keeping: *"a signed expiring URL is a capability, and handing
it to a browser is the user's decision."* A capability in a browser is a
capability in that browser's history.

So the link stays on screen and the opening is offered **beside** it. A
button somebody presses *is* the user's decision; what was missing was a
way to make it in one tap rather than by transcribing a token.

And a **share** link still only copies, because that one is for giving to
somebody else — opening it yourself is not what it is for.

---

## 2. The sixth seam

`LinkOpener`, with `DeviceLinkOpener` over `url_launcher` and
`FakeLinkOpener` for tests and mock builds. The first seam in `core/`
rather than in a feature, because three features need it.

`LaunchMode.externalApplication` — the browser, not a web view inside this
app. A web view would put somebody's identity document inside the app's own
process and screenshots, and the point of handing the link over is that the
thing which saves files does the saving.

### `openLink` has three outcomes, not one

| | What happens | What is said |
|---|---|---|
| The browser takes it | it opens | **nothing** — the browser arriving on top of the app is the feedback, and a snackbar under it talks to nobody |
| Nothing opens links | the clipboard takes it | *"Nothing here could open that link, so we copied it instead."* |
| The clipboard fails too | nothing | *"Nothing on this phone could open that link."* |

The middle row is the behaviour the wallet already had, kept as the
fallback it should always have been. A phone with no `https` handler is not
hypothetical: a stripped-down Android build, or a work profile.

---

## 3. The acceptance gate

| Gate | Where it is held |
|---|---|
| **The link shown is the link opened** | `data_rights_test.dart` asks for a copy, taps Open, and compares against the URL the controller holds. A button that opened anything else would hand over the wrong file |
| **A phone that cannot open it is told** (gate) | the fallback, with a clipboard double that records what it was given |
| **A clipboard that fails is also told** (gate) | the defect this suite found — see below |
| **Nothing but the seam imports the plugin** (gate) | a walk over `lib/`, so there is one door and a test can stand in front of it |
| **Both languages** | the Kiswahili fallback sentence, on the same path |

---

## 4. Files

| File | What |
|---|---|
| `core/platform/link_opener.dart` | **new** — the seam, the device half, the fake, the provider |
| `core/platform/open_link.dart` | **new** — one function, three outcomes |
| `wallet/.../document_file_screen.dart` | a scan's download opens; the clipboard is the fallback |
| `settings/.../security_privacy_screen.dart` | **R56**: an Open button beside the export link |
| `meetings/.../recording_detail_screen.dart` | the audio link dialogue gained an Open action |
| `l10n/app_{en,sw}.arb` | three strings added, one orphaned key removed, both languages |
| `test/core/link_opener_test.dart` | **new**, 7 tests including two gates |
| `test/settings/{harness,data_rights_test}.dart` | the fake on the harness, and R56's own case |
| `pubspec.yaml`, `CLAUDE.md` | the dependency and its justification |

---

## 5. Architectural decisions

### D239 — Opening is offered beside the link, not instead of it

The decision this extends is still in force. Showing the capability and
offering to hand it over are compatible; replacing the first with the
second would have quietly reversed somebody else's reasoning.

### D240 — The seam lives in `core/`, not in a feature

The other five seams belong to the feature that needs them — the
microphone to meetings, the camera to the wallet. This one is needed by
three features, so putting it in any one of them would make the other two
import across a feature boundary.

### D241 — A mock build uses the fake

The same choice Stage 19 made for the player, for the same reason: the
links a mock repository hands back name nothing, so opening a browser on
one would show a reviewer an error page from their own browser rather than
anything about this app.

### D242 — The fallback has its own sentence, and so does its failure

Three outcomes, three answers — because *we put it on your clipboard* and
*this phone cannot open it* ask for different next steps, and silence asks
for nothing at all.

---

## 6. Findings

### The fallback was silent, and the test is what noticed

The first version of `openLink` copied to the clipboard without guarding
it. In a widget test the clipboard channel is unhandled, the write threw
into an async gap, and **the snackbar never appeared** — the open had
already failed by design, so the person got no answer whatsoever.

That is the exact failure mode the fallback exists to prevent, and it was
shipped-shaped: on a device with no clipboard service the behaviour would
have been the same. The guard, the third sentence and the clipboard double
all came out of one failing assertion.

Worth generalising: **a fallback needs its own fallback tested.** The path
that runs when something has already gone wrong is the path nobody
exercises by accident.

### A clipboard assertion needs a clipboard

`find.text(…)` passing is not evidence that anything was copied. The
double records what the platform was handed, so the test asserts *the link
that was shown was the link that was copied* rather than *a sentence
appeared*.

### The dead-key gate caught the string this stage orphaned

`walletLinkCopied` — *"Link copied. It works for a few minutes."* — was
the wallet's own sentence for the clipboard path. Replacing that path with
`openLink`, which carries its own, left the key translated and unread, and
`test/l10n/translations_test.dart` failed the build for it.

The key is deleted in both languages. The rule it enforces is worth
restating because this is the first time it has fired on a *removal*
rather than an addition: **a dead key is worse than a missing one — it
looks translated, so the next person who wants that word writes a second
copy.**

### Two imports of the same name

`material_ui` re-exports `GlobalMaterialLocalizations`, so adding
`flutter_localizations` to a test made the name ambiguous and the `const`
list stopped being constant. `app.dart` has imported only `material_ui`
all along — worth knowing before copying a `MaterialApp` into a test.

---

## 7. Acceptance checks

| Check | Result |
|---|---|
| `flutter analyze` | **0 issues** |
| `flutter test --exclude-tags golden` | **2368 passed** (2360 before this stage) |
| `pytest` | **not run and not needed** — nothing under `backend/`, `src/` or `tests/` changed |
| Both languages | three new strings, no dead keys, `l10n_missing.json` empty |
| Migrations | none |
| Gates verified | the plugin-import gate and both fallback gates fail when the behaviour they hold is removed |

**Not verified on a device.** `flutter test` cannot load a platform plugin,
so `DeviceLinkOpener` is exercised only by the analyzer — the position every
device half in this app is in, and the reason the seam exists.

---

## 8. Outstanding

- **The app still cannot *share* a file**, only hand over a link. Sharing
  the bytes needs the file on the device, which for a document holding a
  NIDA number is decision D123's problem rather than a missing plugin.
- **Opening hands the capability to the browser**, which may keep it in
  history. Bounded by the five-minute expiry, and now a decision somebody
  makes with a tap rather than by pasting — but it is a real transfer and
  it is why the link is still shown rather than only opened.
- **A share link still only copies.** Deliberate.

---

## 9. Decision log additions

D239 — opening is offered beside the link, not instead of it.
D240 — the seam lives in `core/`, not in a feature.
D241 — a mock build uses the fake.
D242 — the fallback has its own sentence, and so does its failure.

---

## 10. Risk register

### Closed

**R56** — a copy of your data, a scan and a meeting's audio can each be
opened from the screen that offers them, with the clipboard as a fallback
and a sentence for the phone that can do neither.

The narrow part of R56 that remains is *sharing a file*, which is listed
under Outstanding rather than kept as a risk: it is a feature nobody has
asked for, not an exposure.

### Added

None.
