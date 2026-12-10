# Release 1, Phase 2 — Stage 27: the allowance belongs to the account

**Status: complete.** Two risks that turned out to be one thing, and a
third defect sitting between them that nobody had registered.

> Stage 26 was skipped at the user's instruction. The type-comparison
> work it would have done (**R74**) stays open.

---

## 1. One figure, three mistakes

`StorageUsage` and `usage()` lived on `WalletRepository`. That was right
while the wallet was the only thing storing bytes, and wrong from Stage 9
onwards — the same mistake the **server** made and corrected in Stage 14,
when `quota.py` moved out of `wallet/` because an account could hold
150 GB of meetings against a 100 MB allowance while `GET /account/`
reported *2 MB of 100 MB* (R51).

The app had three versions of it:

| | |
|---|---|
| **R63** | `usage()` was the wallet's, though the figure arrives under `storage` on `GET /account/` |
| **unregistered** | the **mock** figure summed documents only, so a reviewer could upload meetings all day and watch the meter not move — Stage 14's behaviour, unreviewable |
| **R64** | the recorder said nothing about running out of room, because asking would have meant reaching into another feature |

R63 was the reason R64 stayed open: the recorder could not ask a question
the wallet owned. So they are one stage.

---

## 2. What moved

| | |
|---|---|
| `features/account/domain/storage_usage.dart` | **new** — `StorageUsage`, moved, plus `recordingCount`, which the server has sent since Stage 14 and nothing read |
| `AccountRightsRepository` → `AccountRepository` | the name was right when it held two data rights and nothing else; the storage figure arrives on the same endpoint and belongs to the same account |
| `usage()` | on the account's repository, api and mock |
| `storageUsageProvider` | on the account's providers |
| `MockWalletRepository.usage()` | became `bytesHeld()` — one feature's own bytes, not the whole figure |
| `MockMeetingsRepository.bytesHeld()` | **new**, the half that was missing |

The mock chain is now wired the way production is: the account asks each
feature for its own bytes and does the arithmetic once, which is what
`lifepilot_api/quota.py` does on the server and what the mock chain
already did for reports, budgets and the dashboard.

---

## 3. The recorder says when it is tight

Shown **only when it matters** — at four fifths, the wallet's own
threshold, so the two screens agree about when *nearly full* starts:

| | |
|---|---|
| Nearly full | *"Storage is nearly full, so a long meeting may not fit."* |
| Full | *"There is no space left, so a recording cannot be saved. Remove a recording or a scan first."* |

**Before capture only.** A warning arriving mid-meeting is noise at the
one moment somebody cannot act on it, and the upload happens after the
recording stops anyway.

**A warning and not a meter**, which is the design decision that kept
R64 open since Stage 14. A permanent figure on this screen is something
nobody needs on the way to pressing one button, and §4 asks for screens
that are not overcrowded. The refusal already names what is left when an
upload is actually refused (Stage 14); this is the half that arrives in
time to do something about it.

No arithmetic crossed into Dart: the screen reads `isNearlyFull` and
`isFull`, both derived from the server's own `portion_used` and
`remaining_bytes`.

---

## 4. The acceptance gate

| Gate | Where it is held |
|---|---|
| **The figure counts recordings** | `test/account/allowance_test.dart`: an empty wallet and one stored recording, and the figure is the recording's |
| **And both together** | the sum is the wallet's bytes plus the recording's, asserted against each part |
| **A deleted recording stops counting** | the difference is exactly one recording |
| **Every figure is the server's** | the api test asserts `portion_used` is taken, not divided |
| **The recorder is quiet when there is room** | and warns at 0.85, and says *no space left* at 1.0, with the stronger sentence replacing the softer one |

### Verified by breaking it

Both halves, as every gate since Stage 16 has been:

| Reverted | What failed |
|---|---|
| `final used = documentBytes() + recordingBytes();` → `documentBytes()` — the exact defect this stage found | all three *without a server* allowance tests |
| the warning block deleted from `_idle` | both recorder warning tests |

The *quiet when there is room* test passed under the second break, which
is right and worth saying: it holds the absence, so only the two
assertions about a sentence appearing can catch a missing sentence.

---

## 5. Architectural decisions

### D255 — The allowance is the account's, in the app as on the server

Stage 14 moved it on the server and left the app alone, because the
server's asymmetry was the one causing the defect. The app's was causing
the *next* one: a feature cannot ask about its own uploads if the question
belongs to a different feature.

### D256 — The mock asks each feature for its own bytes

The alternative — one mock computing the whole figure — is what the
wallet was doing, and it is why the mock meter was wrong. Each mock knows
what it holds; the account sums. That is the server's shape, and a mock
that disagrees with the server is worse than no mock.

### D257 — A warning, not a meter, and only before capture

Covered in §3. The threshold is the wallet's so that two screens cannot
disagree about the same figure.

### D258 — `AccountRightsRepository` was renamed rather than widened quietly

A repository called *rights* that also answers *how much storage is left*
is the same class of mistake as a quota module called *wallet*. The name
moved with the responsibility.

---

## 6. Findings

### The registered defect had an unregistered twin

R63 was written as placement — *"this one is placement, and it wants the
account module's own repository"* (Stage 14). Moving it exposed the
behavioural half: `MockWalletRepository.usage()` summed `_usedBytes()`
over its own held documents and could not see recordings, so **the meter
in every mock build understated by however much audio the account held**.

Nothing in production was wrong. What was wrong is that the behaviour
Stage 14 built could not be reviewed, which is the same class as R72's
nine unreachable error states — and found the same way, by moving
something and looking at what it was actually doing.

### A placement risk is worth re-reading before it is dismissed as tidying

R63 sat open for thirteen stages labelled as placement, and I twice
skipped it on those grounds, including explicitly in Stage 22 (*"moving it
touches an interface and two implementations for no change a user can
see"*). That estimate was wrong on both counts: it took one interface and
two implementations, and the change a user can see is the warning on the
recorder screen that R64 had been waiting on.

---

## 7. Acceptance checks

| Check | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test --exclude-tags golden` | **2379 passed** |
| `pytest` | **2613 passed, 22 skipped** — nothing under `backend/`, `src/` or `tests/` changed, and this confirms it |
| Both languages | two new strings in both ARBs, `test/l10n/translations_test.dart` green, no dead keys |
| Line endings | LF throughout, no doubled CR in any of the 29 touched files |
| Migrations | none |

---

## 8. Outstanding

- **R74** stays open: the contract gate compares key names and not types.
  Stage 26 was skipped.
- **R65, R67, R71** unchanged — one unreproduced, two blocked on
  dependencies this project does not carry.
- **The recorder's warning is not on the recordings list.** Somebody who
  never opens the recorder does not see it; the refusal still catches them
  at the ticket. Worth a sentence somewhere quieter if it ever matters.

---

## 9. Decision log additions

D255 — the allowance is the account's, in the app as on the server.
D256 — the mock asks each feature for its own bytes.
D257 — a warning, not a meter, and only before capture.
D258 — `AccountRightsRepository` was renamed rather than widened quietly.

---

## 10. Risk register

### Closed

**R63** — `StorageUsage` and `usage()` are the account's, and the mock
figure counts every feature that stores bytes.
**R64** — the recorder warns before capture when the account is nearly
full, and says plainly when it is full.

### Added

None.
