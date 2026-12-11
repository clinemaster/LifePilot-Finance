# Release 1, Phase 2 — Stage 32: the sweep reaches the rest of the app

**Status: complete.** Nine overflows on seven shipped screens, every one
of them at a text size a person can actually choose.

---

## 1. Scope

Decision **D124** (Stage 5) settled how this project checks that a row
fits: not a screenshot — font hinting differs between machines — but a
**sweep across three phone widths and three text scales**, failing on the
layout exception. It found four overflows the day it was written, and
risk R38 besides.

Then it was written **per feature, by the stage that built the feature**.
So:

| Swept across widths **and** text scales | Not swept at any text scale |
|---|---|
| the wallet, the notepad, the recorder, the dashboard | transactions, budgets, goals, reports, the assistant, the whole settings tree, the inbox, the notification settings, the activity screen |

`test/l10n/kiswahili_layout_test.dart` did cover twenty-one of those
screens in the **longer language** — at one text size. And the settings
tree had two widths at one text size. So the axis that actually causes an
overflow was crossed for four features out of fourteen.

Stage 31's notification harness found the first of these by accident: it
is the only harness that overrides nothing financial, and twelve of its
cases were failing on an exception the **dashboard** had thrown.

---

## 2. What the sweep found

Nine, on seven screens. All but one are the same mistake.

| Screen | Overflow | The widget |
|---|---|---|
| the dashboard's budget card | up to 141px → | `StatusIndicator` beside an `Expanded` title |
| the notification inbox | 68–154px → | *Mark all read* as a **text action in the bar**, beside a back button and an icon |
| the transactions filter chips | → | the chip's own label, in a chip that is half a phone wide |
| a budget card's status chip (two rows) | → | the chip, twice |
| a goal's progress row | → | the trailing chip, or the *time to go* caption |
| a report's category slice | → | the amount |
| the budget form's period field | → | the words *every month* beside a month and a year |
| the annual report | 27px ↓ | **two fixed-height loading skeletons** in a box 397px tall |

### One shape, seven times

> A `Row` with one `Expanded` child and one **intrinsic** child overflows
> as soon as the intrinsic one is wider than the row.

`Expanded` takes what is left *after* the intrinsic child has asked for
its natural width — so a status chip, a money figure or a caption that is
wider than the whole row pushes the row over, however much the title
beside it is willing to give up.

The fix is `Flexible` on the other child, and it works because the
widgets involved **already know how to shrink**: `StatusIndicator` has a
`Flexible` and an ellipsis inside it, and `MoneyText` is a `FittedBox`.
They were simply never given a bounded width to shrink into.

Not a width threshold: Stage 13 tried one of those and got it wrong by
eleven pixels.

### The amount is the exception

A truncated amount is a **wrong** amount, so the report slice's figure is
not ellipsized — `MoneyText` is a `FittedBox`, so a bounded width makes
it scale the glyphs down instead. That is the only thing that can happen
to money on a narrow row without lying about it.

### And one that is not a Row at all

The annual report's loading skeleton is two fixed-height boxes and a gap:
424 logical pixels, in whatever the bar and the year stepper leave, which
at 2.0× on a 320pt phone is 397. It stands in for a scrolling list, so it
now scrolls like one.

---

## 3. The gates

| Gate | Cases |
|---|---|
`test/l10n/kiswahili_layout_test.dart` | twenty-one screens × two widths × **three text scales** (was one) |
`test/settings/layout_test.dart` | **new** — the hub and its six destinations × three widths × three scales, a Kiswahili pass, and the activity list with an IPv6 address at every size |
`test/notifications/layout_test.dart` | **new** — the inbox and the notification settings, both languages, three widths × three scales, plus the empty inbox at 2.0× |
`test/reports/layout_test.dart` | **new** — an **empty** report and an empty year at 2.0×, which the Kiswahili sweep cannot reach because its harness seeds a ledger |
`test/dashboard/layout_test.dart` | **the app's own data**: the app with nothing seeded, two months, both languages, 2.0× |

Verified by breaking two of the fixes: reverting the transactions chip
failed three Kiswahili cases, and reverting the annual report's skeleton
failed two.

### The sweep that swept its own seed

Every harness in this project overrides the repositories it tests, each
with a seeded ledger and a pinned clock. The dashboard's sweep passed at
2.0× for nine stages on **November 2026**, and the same card overflowed
in **December 2026**, because the mock generates a month's activity from
the clock and the budget status it computes decides how wide the widest
label is: *Close to limit* is wider than *On track*.

So the last group of the dashboard sweep pumps the app with **nothing
seeded** — the clock, a session, a quiet inbox, and the app's own mocks
deciding what a demo build holds — in two months and both languages. That
is the accident Stage 31 had, written down.

---

## 4. Two changes I made and then removed

Both are in the report because the removals are the point.

**An ellipsis on every screen title.** The first overflow looked like a
title problem, so `AppTopBar` got `maxLines: 1` and `TextOverflow.ellipsis`
on its title and subtitle. Then the sweeps passed without it: the bar's
**actions** were the defect, not its title. A change to a widget every
screen uses, with no case that needs it, is a guess — and this project has
already paid for one of those (the 260px breakpoint, Stage 13). Removed.

**`ScrollableCenter`**, a shared widget for *centred when there is room,
scrollable when there is not*. Three screens put an `EmptyState` inside a
`Center` inside an `Expanded`, which is the shape that overflowed on the
annual report — except that the empty states **fit**, at 2.0× on a 320pt
phone, with and without it. So it went, and the two cases that proved it
stayed as `test/reports/layout_test.dart`.

---

## 5. Acceptance checks

| Check | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test --exclude-tags golden` | **2639 passed** (2427 before this stage: 212 new sweep cases) |
| `pytest` | **not run** — nothing under `backend/`, `src/` or `tests/` changed |
| Both languages | no new strings; the Kiswahili sweep is where most of the findings came from |
| Migrations | none |
| Line endings | LF, no doubled CR |

---

## 6. Architectural decisions

### D275 — The sweep is the app's, not a feature's

Three widths × three text scales × both languages, over every screen,
rather than over whichever features a stage happened to write a sweep
for. The per-feature files stay — they seed the content their screens
need — and the l10n sweep is the one that has to reach everything.

### D276 — `Flexible`, never a width threshold

A row that can overflow has two flexible children. The widgets that end
up in those rows already shrink; what they need is a bounded width, not a
breakpoint that guesses where to switch layouts.

### D277 — An amount shrinks; it never truncates

`MoneyText` scales down inside a bounded width. Ellipsizing a figure
would change what it says.

### D278 — One sweep runs on nothing seeded

Because a harness that chooses the data chooses which labels get drawn,
and the widest label is the one that overflows.

---

## 7. Findings

### A green sweep is a statement about the data it seeded

This is the stage's real finding, and it generalises past layout: the
dashboard's sweep was green at 2.0× across three widths for nine stages
while the screen it swept could overflow by 141 pixels. Nothing was wrong
with the sweep's axes — the axes were right. What was wrong is that a
sweep can only see the content it causes to exist, and every harness in
this project exists to control that content.

The same sentence was true of Stage 28's unreachable error states and
Stage 31's unread payload field. A test is evidence about exactly the
state it builds.

### The defect was found by the harness that overrode the least

Stage 31 added a notification harness that overrides no financial
repository, because it had no reason to. That is why it drew the app's
own December and failed twelve ways. **The most informative harness is
the one that stubs the least**, and this project has been writing the
opposite for thirty stages because determinism is easier that way.

---

## 8. Outstanding

- The sweep asserts on the **layout exception**, so it catches a row that
  cannot fit and not a row that fits badly — a label ellipsized to three
  characters passes. That is the honest limit of a portable check, and
  the goldens are still the review artefact for how a screen looks.
- Nine screens remain unswept at any text scale: the transcript, the
  minutes, a goal's detail and its three forms, a budget edit, a
  transaction edit, and the showcase. Each needs its feature's harness to
  seed a record to open. **R80.**
- R65, R67, R71, R75, R76 (the notify half), R77, R79 unchanged.

---

## 9. Decision log additions

D275 — the sweep is the app's, not a feature's.
D276 — `Flexible`, never a width threshold.
D277 — an amount shrinks; it never truncates.
D278 — one sweep runs on nothing seeded.

---

## 10. Risk register

### Closed

**R38's remainder** — the dashboard's budget card was still able to
overflow at 2.0×, nine stages after R38 was recorded as verified. It was
verified against one month of seeded data.

### Added

| | What | Why it is not fixed here |
|---|---|---|
| **R80** | Nine screens are still unswept at any text scale, all of them ones that need a seeded record to open: the transcript, the minutes, a goal's detail and forms, the edit forms, the showcase | Each needs its feature's harness to build the record first, which is a sweep per harness rather than one more loop — and this stage already fixed nine overflows on seven screens, which is enough change to review at once |
