# Release 1, Phase 2 — Stage 28: the inbox in a build with no backend

**Status: complete.** The thirteenth mock, twenty stages late — and the
screen nobody had noticed was doing nothing at all.

---

## 1. Scope

**R48**, raised in Stage 8 and the oldest open defect in the app:

> *A mock build shows neither new notice: the inbox is a server feature,
> so a demo build has no notices at all and these two are no exception.
> The settings switches are reviewable; the notices are not.*
> — Stage 8, risk register

The first half was true and understated. The second half was **wrong**,
and finding that out is most of this stage.

`notificationRepositoryProvider` answered **null** without a server, and
every method on `NotificationController` begins `if (repository == null)
return;`. So in the build this project is reviewed in:

| | |
|---|---|
| the inbox | permanently empty — none of the thirteen sentences it can write, in either language |
| **the notification settings** | **inert.** Eight switches, a time picker and a day picker, all calling a controller that returned at once. The switch sprang back, with no error and no explanation |
| a tapped notice | unreachable, so `NoticeDestination` had no way to be looked at |
| a sync | never happened, so the one notice the app deliberately **does not** raise (R45) could not be demonstrated |

That is the whole feature, and it is the only feature in the app with one
repository instead of two — against a rule `CLAUDE.md` has stated since
there were three features.

---

## 2. What was built

### `MockNotificationRepository`

`mobile/lib/features/notifications/data/mock_notification_repository.dart`.
It plays the server, and the important decision is **what it sends**:

> **Templates and params, not sentences.** A notice carries a `template`
> id and its figures; `NoticeWording` writes the words in whichever
> language the reader is in *now*. So the seeds hold template ids,
> numbers and the server's English — exactly as
> `src/lifepilot/notifications.py` does — and **the inbox is reviewable in
> Kiswahili without one translated string living in the mock**.

Thirteen seeded rows: one for each of the twelve templates, plus one with
**no template at all**, which is the fallback a build older than its
server takes and which nothing could previously reach.

The seeds agree with the other mocks, because a notice whose tap landed on
nothing would be worse than no notice: the expiring document is
`MockWalletRepository`'s National ID, twenty-one days out *because that is
what that document says*, and the note reminder is the notepad's *Renew
the licence*.

A sync writes something new each time, rotating through three kinds, and
the third is a note reminder — the one the app records without raising.
**Three pulls, three rows, two notifications**, which is R45's rule made
visible.

### Three scenarios, and the switch

`normal`, `emptyInbox`, `savingFails`, under Profile & settings → Review
controls. The first is what a reviewer could not reach; the second is what
they were stuck with — *a quiet account is a real state and its empty
screen is a real design*, so it keeps a name rather than being deleted;
the third needs a server that answers.

The read-failure state is the **global switch's** (Stage 23), not a
scenario, and this mock takes `readsFail` like every other. It refuses
with the sentence the API repository writes for an unreachable server,
because that is the state being played.

---

## 3. The gates

Three, each verified by breaking it.

| Gate | Where | Broken by |
|---|---|---|
| **A feature that can reach the server can be run without one** | `test/core/mock_coverage_test.dart` | hiding the mock file → `Actual: ['notifications']` |
| **Every sentence the app can write has a seeded notice that shows it** | `test/notifications/inbox_test.dart` | deleting one row → `Actual: Set:['budget_past']` |
| **The mock only plays notices this server can write** | `tests/test_api_notifications.py::...only_plays_notices_this_server_can_write` | inventing a template → `Extra items: 'period_invented'` |

### Why no existing gate caught R48

`test/core/broken_reads_test.dart` asks whether every mock can fail a
read, and it walks **the mocks that exist**. Stage 23 counted *three of
twelve* and the thirteenth feature was not in the denominator, because it
had no mock to count. **A gate that enumerates answers cannot see a
missing question.**

So the new one walks the **features** and asks from the server's side: if
anything under a feature's `data/` holds an `ApiClient`, a reviewer
without a backend has to be able to look at it. Its second half catches
the variant that looks like a fix — a mock written and wired to nothing,
which `notifications` very nearly was, since the provider that selects it
answered null.

The third gate closes the loop the other way round. The chain is now:

```
server TEMPLATES  ⊆  notice_wording.dart  ⊆  the mock's seeded notices
      (tests/test_api_notifications.py)     (test/notifications/inbox_test.dart)
                           ∪
            the mock invents nothing the server cannot send
                  (tests/test_api_notifications.py)
```

---

## 4. What the suite gained

| | |
|---|---|
| `test/notifications/inbox_test.dart` | 18 — the seeds, the counts, read and dismiss, the settings merge, both unreachable scenarios, and the sync that raises two of three |
| `test/notifications/screens_test.dart` | 8 — the inbox in English and in Kiswahili, the empty state, the read failure, and the settings switches that did nothing |
| `test/notifications/harness.dart` | boots the app on either screen with a recording handset |
| `test/dashboard/dashboard_screen_test.dart` | **the badge**, which needed a running backend until now |
| `tests/test_api_notifications.py` | 1 — the mock plays nothing the server cannot send |

---

## 5. One thing it changed that was not asked for

Fourteen harnesses that boot `LifePilotApp` suddenly had an inbox. Nine
tests failed, in three files, in two different ways — and both were the
new behaviour being correct:

- the dashboard's bell **grew a badge**, so `byTooltip('Notifications')`
  found nothing: the tooltip is *Notifications, 4 unread* when something
  is waiting;
- the welcome and relaunch tests ended **holding a timer**, because the
  mock's default delay is 200 ms and nothing had asked those tests to
  wait for an inbox.

The fix keeps the old premise where it belongs: `test/notifications/quiet_inbox.dart`
is the inbox a harness about something *else* boots with — the quiet
account, with no delay — and every app harness now overrides the
repository with it, the way it already overrides every other repository it
is not testing. The dashboard's takes a scenario, because the bell lives
on that screen, and that is what made the badge testable.

**No `lib/` behaviour was reverted to keep a test green.** A build with no
backend now opens with notices in the inbox and a badge on the bell, which
is the stage's point.

---

## 6. Architectural decisions

### D259 — The inbox gets the second repository every other feature has

The Stage 8 argument — *the events are the server's to find, so a demo
build should not invent alerts* — was half right, and the wrong half cost
three screens. A mock that plays the server is not an invention; it is the
same thing the wallet, the notepad and the recorder each have.

### D260 — The mock sends templates, not sentences

The alternative is a mock holding thirteen English sentences, which would
make the inbox *look* reviewable while hiding the one behaviour that
needed looking at: that a notice is written in the language of whoever
reads it, not of whoever wrote it.

### D261 — The quiet account keeps a name

`emptyInbox` is what a build with no backend used to show always. It is
also a real state for a real account, and its screen is a real design, so
it stays reachable deliberately rather than by accident.

### D262 — A harness about something else boots quiet

One helper, fourteen call sites, and the reason written down once: an
inbox with three unread notices changes what the bell says on every screen
that has one, so a test about budgets would be partly a test about
notifications.

---

## 7. Findings

### A register entry can be wrong in the direction that hides work

R48 said the notices were unreviewable and the switches were fine. The
switches were the worse half: a notice nobody can see is a gap, while a
**switch that silently does nothing** is a screen that lies. It had been
that way since Stage 8 and no test touched it, because the only tests over
that screen used a live fake backend, where the repository is not null.

### Twelve was never the denominator

Stage 23's *three of twelve* and Stage 22's *ten of twelve* were both
counting mocks. The number that mattered was **thirteen features**, and
the gap between the two counts is exactly the defect this stage closed.
Both earlier numbers were accurate about what they measured and silent
about what they did not — which is the second time in six stages that a
count has been the thing worth re-reading (Stage 23 corrected Stage 22's).

---

## 8. Acceptance checks

| Check | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test --exclude-tags golden` | **2409 passed** |
| `pytest` | **2614 passed, 22 skipped** |
| Both languages | four new Review-controls strings in both ARBs, no dead keys; the inbox asserted in Kiswahili |
| Line endings | LF throughout, no doubled CR |
| Migrations | none — nothing under `backend/` or `src/` changed except one test |

---

## 9. Outstanding

- **R74** stays open: the app-contract gate compares key names, not
  types. Stage 26 was skipped at the user's instruction.
- **R65, R67, R71** unchanged.
- The inbox mock keeps nothing between launches, like every other mock
  here: dismissing a notice in a demo build and relaunching brings it
  back. Deliberate, and the same choice `MockWalletRepository` made.
- `app.dart` syncs on launch, so a reviewer's first look at a mock build
  already has one more notice than the seeds. Realistic, and now written
  down in the dashboard's badge test rather than discovered.

---

## 10. Decision log additions

D259 — the inbox gets the second repository every other feature has.
D260 — the mock sends templates, not sentences.
D261 — the quiet account keeps a name.
D262 — a harness about something else boots quiet.

---

## 11. Risk register

### Closed

**R48** — a build with no backend shows the inbox, every sentence it can
write, the badge on the bell, the tap that opens a notice, and a
settings screen whose switches work. Held by three gates, one of which
exists because the old ones counted answers instead of questions.

### Added

None.
