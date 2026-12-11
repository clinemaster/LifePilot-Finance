# Release 1, Phase 2 — Stage 31: an audit entry's words, and the screen that reads them

**Status: complete.** One subject, two defects that turned out to be the
same sentence written twice — and a third underneath them.

---

## 1. How it was found

Stage 30 recorded a refused sign-in and left **R76** open: *the owner
learns of it only by requesting a copy of their data.* Looking for where
that screen should go turned up something better:

```
GET /api/v1/account/activity/   exists since Stage 13, documented, read by nothing
GET /api/v1/documents/{id}/activity/   read by the app
GET /api/v1/notes/{id}/activity/       read by nothing
```

Three activity endpoints; the app reads one. And the one it reads, it
reads **wrong**:

> `GET /account/activity/`, in its own reference: *"`event` is the stable
> machine value and `label` is the English. **The app writes the words
> from `event`**, exactly as it does for a notification's template,
> because an entry is written once and read later — possibly after the
> reader has switched language."*

> `DocumentEvent`, in the app: *"`label` arrives from the server already
> written in the reader's language, and this class holds no catalogue of
> event names."*

Both endpoints send `str(audit.Event(value).label)` — a Django enum
label, **English, always**, with no `Accept-Language` anywhere near it.
So the second comment was false, and had been since Stage 4.

---

## 2. Three defects, one cause

| | |
|---|---|
| **R78** *(new, closed here)* | A Kiswahili reader read an **English history** of their own documents — *"Number revealed"*, *"Share link opened"* — on the one screen in the product whose subject is who has been looking at their identity papers. Seven stages. Three files said the opposite, confidently |
| **R76** *(readable half, closed)* | The account's whole trail — sign-ins, refusals, share openings, exports, deletion requests — had **no screen at all** |
| *(unregistered)* | The wallet's **mock** recorded events the server does not have: `number_revealed` where the server writes `document_revealed`, and a `file_stored` row for storing a scan, which nothing audits. Invisible while the label was shown beside it; an English row on a Kiswahili screen the moment the words came from the event |

The cause is the same in all three: **nobody had checked who writes the
words.** The project has a rule for exactly this — *a rule is enforced
once and worded twice* — and an audit entry is its named exception, like
a notification: the server stores the shape, the app writes the words.
One endpoint's documentation said so. Nothing enforced it.

---

## 3. What shipped

### `core/l10n/event_labels.dart`

All thirty-four events, in both languages, beside `CategoryLabels` and
`DateLabels` because three features read them. **This build's word wins**
— the opposite of `DocumentKindLabels`, and for the opposite reason: a
document kind *is* localised on the server, so the server is the
authority on its own set; an audit event is localised nowhere but here.

The server's `label` is the fallback, which is what makes a **newer**
server's event readable rather than blank, and the machine value is the
fallback's fallback — which is what the server itself does.

### The account's history, on a screen

`features/account/presentation/screens/activity_screen.dart`, reached from
Profile & settings → Security & privacy, where somebody goes with the
question the trail answers. Fifty rows, newest first, each with its
sentence, its time, and the address when the server recorded one.

**No filters.** A filter is a way to not see something, and this is the
screen where not seeing something is the failure: the row that matters is
the one the owner does not recognise. The two kinds that carry an address
— a share link opened, a sign-in refused — are marked, and the refusal
gets one sentence of explanation above the list rather than on every row.

### The mock asks the features, as the server does

`MockAccountRepository.activity()` merges a seeded account-level history
with **what the wallet's mock has recorded** (`documentEvents`, the same
seam as Stage 27's `documentBytes`). Without that, revealing a number in a
demo build would appear on the document screen and nowhere else, which is
the behaviour of a history that is not one.

The seeded half includes a **refused sign-in with an address** — Stage 30
built that and nothing in a build without a backend could show it.

---

## 4. The gates

| Gate | Where | Broken by | What it said |
|---|---|---|---|
| **the app has words for every event the server sends** | `tests/test_audit.py::TestTheWords` | deleting one arm of `EventLabels.known` | *an event the server records and the app has no words for: it would reach a Kiswahili screen in English — ['minutes_approved']* |
| **this build's word wins; the label is only the fallback** | same | — | asserts the order inside `EventLabels.of` |
| **the mock writes only events the server has** | `tests/test_api_documents.py::TestTheMockRecordsWhatTheServerRecords` | `number_revealed` | *the mock writes an audit event the server does not have, so a screen is reviewed against a history no account can hold — ['number_revealed']* |
| **the mock's labels are the server's English** | same | — | a mock label that drifts from `Event.label` |
| **the history is in Kiswahili on a Kiswahili screen** | `test/wallet/wallet_screens_test.dart`, `test/account/activity_screen_test.dart` | reverting the wallet row to `event.label` | *Found 0 widgets with text "Namba imeonyeshwa"* |
| **the new payload matches the server's** | `tests/test_app_contract.py` | — | `wireActivityEntry` is compared against a real `/account/activity/` response, names and types (Stages 24, 29) |

---

## 5. Acceptance checks

| Check | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test --exclude-tags golden` | **2427 passed** |
| `pytest` | **2629 passed, 22 skipped** |
| Both languages | **40 new strings in both ARBs** — 34 events and 6 for the screen; `walletActivityFrom` renamed to `activityFrom` rather than copied, since two screens now say it |
| Migrations | none — no server change at all |
| Line endings | LF, no doubled CR |

The full Dart run's wall clock reads ninety-three minutes, of which
eighty-six are two gaps in the middle: the machine slept at four in the
morning. The same suite ran in 8:12 an hour earlier. Nothing to do with
the code, and worth writing down so the number is not read as a
regression.

The router's own gate caught the new route being unclassified
(`test/core/router_test.dart`), which is D69's table doing its job.

---

## 6. Architectural decisions

### D271 — The app words an audit event; the server's label is the fallback

The named exception to *a rule is worded once at the edge*: an entry is
written once and read later, possibly in another language. Already true
for a notification, already documented for this endpoint, now true in the
code.

### D272 — `EventLabels` lives in `core/l10n/`

Three features read audit events — the wallet's document history, the
account's trail, and the notepad's when it gets a screen. A label map
read by three features is `core/l10n/`'s, which is the rule
`CategoryLabels` already follows.

### D273 — The mock's history is assembled from the features

One history, as the server keeps one. The account sums bytes the same way
(D256), and for the same reason: a copy held in one place stops being
true the moment a reviewer does something somewhere else.

### D274 — No filters on the activity screen

Covered in §3. The row that matters is the one you were not looking for.

---

## 7. Findings

### A confident comment is not evidence

Three files stated that the server localises an audit label: the domain
class, the screen that rendered it, and the mock that wrote one. None of
them was true, and the agreement between them is exactly why it survived
— a reader checking one found it confirmed by the next. The endpoint's
own documentation said the opposite in plain words and nobody had read
both.

### A tolerant display hides a wrong contract, again

Stage 29 found six fixtures describing an id as a string because every
repository stringifies whatever arrives. This is the same shape one layer
up: a screen that shows *whatever sentence the server sent* cannot tell a
translated sentence from an English one, so the defect was invisible to
every test that checked the row was **present**. The two-language sweeps
are over screens whose words the app owns; this row's words belonged to
nobody, so no sweep covered it.

### The mock drifted in the one way the gates did not cover

`tests/test_api_documents.py` has held the wallet's mock to the server's
thresholds, limits and kind labels since Stage 4. It never held its
**audit vocabulary**, so two invented events sat there for seven stages.
A mock is held to the server rule by rule, and a rule nobody names is a
rule nobody holds.

---

## 8. Outstanding

- **`GET /notes/{id}/activity/` is still read by nothing.** A note's own
  history has no screen; the account's trail now carries note events, so
  the gap is smaller than it was. **R79.**
- **R76 is half closed.** The owner can now *read* that a sign-in was
  refused; nothing *tells* them. A notice needs a notice kind, a template
  in both languages, a settings channel and a product decision about
  being interrupted.
- **R77** unchanged: `document_downloaded` fires when the link is issued,
  and the app now words it *"Scan opened"* — which is what the event
  means to a reader and still not quite what the server records.
- R65, R67, R71, R75 unchanged.

---

## 9. Decision log additions

D271 — the app words an audit event; the server's label is the fallback.
D272 — `EventLabels` lives in `core/l10n/`.
D273 — the mock's history is assembled from the features.
D274 — no filters on the activity screen.

---

## 10. Risk register

### Closed

**R78** *(raised and closed in this stage)* — the app writes an audit
event's words, so a Kiswahili reader reads a Kiswahili history.
**R76 (readable half)** — the account's trail has a screen, reached from
Security & privacy, and a refused sign-in is visible on it with the
address beside it.

### Added

| | What | Why it is not fixed here |
|---|---|---|
| **R79** | A note's own history (`GET /notes/{id}/activity/`) is read by nothing, the way the account's was until this stage | The note editor is the busiest screen in the notepad and a history section on it is a design question, not a wiring one. The events are not lost: they are on the account's trail |
