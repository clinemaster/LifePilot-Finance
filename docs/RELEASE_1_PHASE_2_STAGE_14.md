# Release 1, Phase 2 — Stage 14: the allowance tells the truth

**Status: complete.** One defect, its consequences, and the two things that
turned out to be the same mistake in different places.

> **An account could hold 150 GB of meetings against a 100 MB allowance,
> and the app would report *2 MB of 100 MB* while it did.**

That is risk **R51**, carried since Stage 9 and written down twice without
being fixed. It was worse than *recordings are not charged for*: the limit
was unenforced **and the meter was wrong**, which a client cannot tell
apart — somebody reading *98 MB free* and then being refused is being told
two contradictory true things.

---

## 1. What was actually wrong

`wallet/quota.py` summed `DocumentFile` and nothing else. Three separate
consequences followed, and only the first is obvious:

1. **`GET /recordings/{id}/audio/` never consulted the quota.** It checked
   the content type, the duration and the per-file ceiling. A thousand
   tickets for 150 MB each were all issued.
2. **`GET /account/` under-reported.** `used_bytes` was the wallet's figure
   wearing the account's name.
3. **The module was in the wrong place to fix.** Summing recordings means
   reading `meetings` from `wallet`, which is exactly what
   `lifepilot_api/sweeps.py` was created to prevent.

The third is the interesting one, because it is why the first two sat there
for five stages: the fix was not reachable without moving something.

---

## 2. The acceptance gate

| Gate | Where it is held |
|---|---|
| **Every feature that stores bytes is charged for, or exempt with a reason** | `tests/test_quota.py::test_every_model_that_stores_bytes_is_accounted_for` reflects over the project's models, finds the ones carrying both `storage_key` and `byte_size`, and fails on one that is neither. **This is the test that would have caught R51 in Stage 9**, the day `Recording` was created with both fields |
| **A recording that will not fit is refused before any bytes move** | At ticket time, with the megabytes left in the sentence, in both languages |
| **One allowance, one rule, one code** | The wallet and the recorder refuse with the same code and the same sentence; asserted on the wire and in the source |
| **Freeing space frees space** | A recording in the bin stops counting, like a document in the bin already did |
| **The meter matches reality** | `used_bytes` spans both features, `recording_count` travels beside `document_count`, and the app's meter names what it is counting |

---

## 3. Files

### Moved

| From | To | Why |
|---|---|---|
| `backend/wallet/quota.py` | `backend/lifepilot_api/quota.py` | It reads two apps now. The fourth module in that package to arrive for this reason, after `sweeps`, `retention` and `export` |
| (the rest of it) | `backend/wallet/limits.py` | `MAX_FILES_PER_DOCUMENT` is a rule about a document's shape, not about the account's storage. Named to match `notes/limits.py` and `meetings/limits.py` |
| `tests/test_wallet.py` (50 lines) | `tests/test_quota.py` | The arithmetic tests moved with the module they test |

### Changed

| File | What |
|---|---|
| `backend/api/recordings.py` | the audio ticket consults the allowance, **before** the duration — a meeting that will not fit is a reason to free space, where a ninety-one-minute one is a reason to record less |
| `backend/api/account.py` | `recording_count` on the storage block |
| `backend/api/documents.py` | the renamed code, and `limits` for the per-document ceiling |
| `src/lifepilot/refusals.py` | `wallet.quota.exceeded` → `storage.quota.exceeded`, same sentence in both languages |
| `mobile/.../wallet_widgets.dart` | the meter carries a line saying what it counts — *Documents and recordings* — under the bar rather than in the title, because the title is also the semantic label |
| `mobile/.../mock_meetings_repository.dart` | `MockMeetingsScenario.outOfSpace`, refusing at the ticket like the server |
| `mobile/.../settings_screen.dart` | **R61 closed**: Module C's eight scenarios are selectable from Review controls |
| `l10n/app_{en,sw}.arb` | 11 keys, both languages |

### Tests

| File | Tests |
|---|---|
| `tests/test_quota.py` | **new**, 24 — the arithmetic, the sum across features, the refusal, and the reflection gate |
| `mobile/test/meetings/mock_meetings_repository_test.dart` | +1 — the mock refuses at the ticket with the server's code |
| `tests/test_api_account.py`, `tests/test_notes.py`, `tests/test_api_documents.py` | updated for the move and the new field |

---

## 4. Architectural decisions

### D206 — The quota is the account's, so it lives where cross-feature reads live

`wallet/quota.py` was right for twelve stages and stopped being right when
Module C started storing bytes. The alternative — `wallet` importing
`meetings` — is the dependency `lifepilot_api/sweeps.py` was created to
avoid in Stage 8, and the precedent is now four modules deep.

The general rule, which is the part worth keeping: **a read that needs two
features is the signal to move it**, not to add an import.

### D207 — One rule, one code, and the namespace says whose rule it is

`wallet.quota.exceeded` became `storage.quota.exceeded`. The sentence did
not change; the name did, because a meetings endpoint refusing with the
wallet's code would be one rule wearing another feature's name — and
because the allowance is the **store's**, which is where its siblings
already live (`storage.file.too_large`, `storage.file.empty`,
`storage.file.duration.too_long`).

This is wire-visible. Nothing in the app matches on it — `MeetingCode`
names the four codes the screens act on and this is not one of them, since
*there is not enough space* needs a sentence rather than a different
screen — so the rename costs a client nothing. `tests/test_api_refusals.py`
and the dead-phrase scan both pass, which is what makes that claim
checkable rather than hopeful.

### D208 — An exported copy is not charged for

The one stored object the **server** produced rather than the account, and
it is deleted within a day by the retention policy. Charging for it would
mean asking for a copy of your own data reduced the space you have to keep
that data in, and strategy §7 is a right rather than a purchase.

Named in `quota.UNCHARGED` with its reason, so the reflection gate can tell
an exemption from an oversight.

### D209 — The allowance is checked before the duration

Both are cheap at ticket time and expensive after an upload, so the order
is about which refusal somebody can act on: *there is not enough space* is
a reason to delete something, and *this is too long* is a reason to record
less. The first is the one worth hearing first.

### D210 — The limit did not change when recordings started spending it

At the recorder's own 32 kbps, a ninety-minute meeting is about 21 MB — so
a hundred megabytes is about **five meetings**, or seven hours of audio,
with nothing else in the account. An account that records will meet the
ceiling far sooner than one that keeps documents.

(My first draft of this said *two hours*, which was a guess. Five meetings
is the arithmetic, and the difference matters because it is the figure the
product decision rests on.)

Raising it is a product decision about what this costs to run (**R5**), and
the honest interim position is a limit that is enforced rather than one
that is generous and fictional.

---

## 5. Findings

### The reflection gate is the finding

R51 existed because nothing anywhere said *this model stores bytes and the
quota has not heard of it*. `Recording` was created in Stage 9 with a
`storage_key` and a `byte_size`, the quota kept summing one table, and
every test passed — because every test asserted what the quota *did*, and
none asserted what it *covered*.

`test_every_model_that_stores_bytes_is_accounted_for` is the test that
would have failed the day `Recording` was written. It joins the suites in
`CLAUDE.md`'s list that catch a class of mistake rather than a case, and it
is the only artefact of this stage that will matter in five stages' time.

### Two tests moved rather than being rewritten

The quota's arithmetic tests were in `test_wallet.py`. Tests belong beside
what they test, so they moved with the module — and `test_wallet.py`'s
docstring now says where they went and why, because a reader who remembers
them being there deserves better than silence.

### R61 closed on the way past

Module C's seven mock scenarios had been unreachable from a build since
Stage 11; this stage added an eighth (*the account is out of space*), and
adding an unreachable state to a pile of unreachable states was not a
defensible way to leave it. The picker is eight labels in two languages and
sits beside the two that already existed.

---

## 6. Acceptance checks

| Check | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test --exclude-tags golden` | **2,344 passing** (at `-j 2`; see R65) |
| `pytest` | **2,540 passing**, 22 skipped (24 of them this stage) |
| Migrations | **none** — the quota is derived, so there is nothing to store |
| Both languages | 11 app keys and the renamed refusal, each in both |

---

## 7. Outstanding

- **R5** — whether a hundred megabytes is the right allowance now that five
  meetings fill it. A product question, and the one this stage makes
  unavoidable rather than answers.
- **R63** (new) — `usage()` still hangs off the **wallet's** repository in
  the app, which is the same asymmetry on the client that this stage fixed
  on the server: an account-wide figure fetched through one feature. It is
  not wrong, only oddly placed, and moving it means touching both
  repositories and their tests.
- **R64** (new) — the recorder has no meter. The refusal names the
  megabytes left, which is actionable, but somebody cannot see the
  allowance filling up from the screen where they fill it.
- The **per-account recording ceiling** (1,000) and the storage allowance
  now overlap: an account hits the bytes long before the count. Harmless,
  and worth knowing before somebody reads the count as the real limit.
- **R65** (new) — the Flutter suite is at the edge of this machine. A full
  run with default concurrency died part-way through
  `test/notes/layout_test.dart` once in this stage, reporting its remaining
  48 cases as *did not complete* while the counter kept advancing — the
  signature of an isolate dying rather than a test timing out. The same
  file passes alone in 56 seconds and the whole suite passes at `-j 2`.
  Four layout sweeps now render the app at nine size-and-scale
  combinations each, which is the growth that did it. Not a defect in the
  app, and not something to leave unsaid: CI runs this suite too, and a
  flake that looks like 48 failures is a flake somebody will spend a
  morning on.

---

## 8. Decision log additions

D206 — the quota is the account's, so it lives where cross-feature reads live.
D207 — one rule, one code, and the namespace says whose rule it is.
D208 — an exported copy is not charged for.
D209 — the allowance is checked before the duration.
D210 — the limit did not change when recordings started spending it.

---

## 9. Risk register

### Closed

**R51** — recording audio is charged against the storage allowance, the
allowance is enforced at the audio ticket, and the figure the app shows
spans both features.

**R61** — Module C's mock scenarios are selectable from Review controls.

### Added

| | What | Why it is not fixed here |
|---|---|---|
| **R65** | A full Flutter run with default concurrency can lose a whole test file to a dying isolate | Diagnosed, not fixed: the suite passes at `-j 2` and the file passes alone. Lowering CI concurrency is the cheap mitigation; finding which sweep is heaviest is the real fix |
| **R63** | `usage()` is on the wallet's repository in the app, though the figure is the account's | The server-side asymmetry was the one causing the defect; this one is placement, and it wants the account module's own repository |
| **R64** | The recorder shows no storage meter | The refusal names what is left, which is the actionable half. A meter on that screen needs a design decision about where it goes without crowding it |
