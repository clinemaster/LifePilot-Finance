# Release 1, Phase 2 — Stage 39: the accessibility suite had never looked at a screen

**Status: complete.** Five defects on shipped screens, in both themes,
behind a green suite.

---

## 1. Scope

`mobile/test/accessibility_test.dart` has held this product's
accessibility promises since Phase 1, and they are real promises: WCAG
relative luminance computed properly, a 48×48 floor on icon buttons, a
screen reader's sentence for an amount, for a loading button, for a
budget card. It is one of the better files in the repository.

Every test in it mounts **one widget** and measures **one pair of
colours**.

So the suite answered *does the design system meet the guidelines?* and
nothing answered *do the screens?* That is the shape of risk **R42**,
where `tests/test_api_refusals.py` asked whether the refusal catalogue
was complete and nothing asked whether the endpoints used it — and that
one survived nineteen stages.

This stage asks the second question: every destination, in both themes,
at 1.0× and 2.0× text, against Flutter's **own** guidelines —
`androidTapTargetGuideline`, `labeledTapTargetGuideline`,
`textContrastGuideline`. Those read the semantics tree of a laid-out
screen, which is what a screen reader reads and what no isolated widget
test can produce.

---

## 2. What it found

### Two things a screen reader could find and not name

| | |
|---|---|
| **the welcome screen's brand mark** | an 88×88 node carrying the developer long-press for the review controls, announced as actionable with no label — the **first** such node on the **first** screen anybody meets. Taken out of the semantics tree: it is a developer gesture, the wordmark beside it carries the name, and announcing a mystery action is worse than not announcing it |
| **a notification settings switch** | announced as *"on, switch"*. `SettingsRow` already merged its semantics for a row that **opens** something; a row whose control **is** the row returned bare, so the title was one node and the switch another. `MergeSemantics` — the treatment a budget card has had since Phase 1 |

### Text below the AA floor on fifteen screens, in both themes

Three ink/surface pairings, and each one is the same mistake:

| theme | ink | on | measured | floor |
|---|---|---|---|---|
| light | `textSecondary` | `surfaceMuted` | **4.34** | 4.5 |
| light | `textTertiary` | every surface | **3.16–3.46** | 4.5 |
| dark | `textTertiary` | `darkSurfaceMuted` | **4.04** | 4.5 |
| dark | `infoText` | its own tint | **4.07** | 4.5 |
| dark | `expenseText` | its own tint | **3.62** | 4.5 |

**`textSecondary`'s own doc comment said *AA at any size*** — measured
against the card and the canvas, and the app has three surfaces.
`surfaceMuted` is where input fills, skeletons and table stripes are, so
a label on a form field was the most common text in the product and the
one pairing nothing had measured. It is now `#475569`: 6.92 at worst.

**`textTertiary` was documented as *large text only* (≥18pt)** and
`accessibility_test.dart` asserted it was *below* 4.5:1 to keep it that
way — then it was used at `AppTypography.caption`, which is 12pt, in
**a hundred and twenty places**. The size the exemption reserved it for
does not occur anywhere in this product. So the exemption was the part
that was wrong, and the ink moved to `#5B6B82`: 4.95 at worst.

**The gap between the tiers is unchanged** — 1.37:1 before, 1.40:1 now.
Both tiers moved one step down the same scale, so the design's
relationships are what they were and only the absolute lightness
changed. `accessibility_test.dart` now holds that, too.

**`infoText` in the dark theme *was* `info`** — `FinanceColors.dark`
passed `AppColors.darkPrimary` to both slots. Every other semantic in
that file has two values for exactly one reason, written down in
`app_colors.dart` beside the red:

> *"The mark red `#DC2626` measures only 4.41:1 against its own tint, so
> red-on-red would have failed AA in every expense badge and
> over-budget label. **Caught by a contrast test, not by eye.**"*

The light palette learned that in Phase 1. The dark palette was never
measured against its own tints at all, so it had the same defect in two
places. `darkInfoText` is new (`#93C5FD`, 5.74 on its tint) and
`darkExpenseText` moved to `#FCA5A5` (5.28).

**The call sites were already right.** Twenty widgets ask for
`finance.infoText`; there was simply nothing different behind it. Three
asked for a **mark** instead — the transcription chip, the recorder's
consent hint, the budget form's kind tiles — and those are fixed to the
ink, which is what the tokens say.

### A screen's own name, squeezed to 18.8 pixels

At 2.0× text on a 320pt phone, the assistant's app bar measured:

```
title "Assistant"   16.0 → 34.8     (18.8 pt)
usage badge         50.8 → 204.0   (153.2 pt)
two icon buttons   212.0 → 308.0    (96.0 pt)
```

A child of an `AppBar`'s `actions` is unconstrained, so a badge showing
`20/20` took **half the bar** and the screen's name ellipsised to
nothing. No overflow, no exception — so every layout sweep passed, and
the only reason this surfaced is that the contrast guideline sampled a
node 18.8pt wide, found uniform background, and reported a ratio of
**1.00**.

The badge is capped at 72pt and has lost its icon, which said
*assistant* on the assistant's own screen and was a third of the width.
The title now gets 100pt. A figure somebody can open a screen for is
worth less than the name of the screen they are on.

---

## 3. One harness defect, worth naming

The notification settings screen asks the tray for its permission in
`initState`, and the real `DeviceNotifier` is a platform channel with
nothing behind it in a test. `L10nHarness` had not overridden that seam,
so the Kiswahili sweep has been opening that screen against a **failed
platform call** for seven stages — reviewing a screen in a state nobody
chose.

**Why nothing reported it** is the part worth keeping. The channel
answers *after the test body ends*: the sweep's
`expect(tester.takeException(), isNull)` had already run and passed, and
an error that lands later is reported by nothing. The accessibility
sweep drains time before it finishes — `pump(1s)` then `pumpAndSettle`,
for an unrelated reason — and that is the only reason it surfaced. I
first wrote this up as `takeException` swallowing the exception, which
is wrong: reverting the harness leaves the Kiswahili sweep **green**.

The seams exist precisely so a test need not reach a device, so the
override belongs in the harness and is there now. The general case —
*nothing in this suite notices a late async error, and no gate says a
test may not reach a device seam* — is bigger than this stage and is
written down as **R83**.

---

## 4. The gates

| Gate | Broken by | What it said |
|---|---|---|
| **the matrix** (computed) | `infoText: darkPrimary` | *dark info ink on info surface: expected > 4.5, actual 4.07* |
| **the sweep** (measured) | the same | *a new budget (dark, 1.0x text) has text under the WCAG AA floor … 4.07 for a font size of 12.0* |
| **unlabelled controls** | `MergeSemantics` removed | *notification settings has something tappable a screen reader cannot name … [hasToggledState, isToggled]* |
| | `excludeFromSemantics: false` | *the welcome screen … SemanticsNode#5(…88.0), actions: [longPress]* |
| **route coverage** | `Routes.folders` deleted from the table | *a destination nothing checks for contrast, tap targets or screen-reader labels … ['folders']* |

The first two are the same defect caught two ways, which is the design:
the matrix is arithmetic over the palette and runs in milliseconds; the
sweep is the empirical half and catches a pairing the palette does not
know it has.

---

## 5. Acceptance checks

| Check | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test --exclude-tags golden` | **2985 passed** (2781 before: 204 new: 176 screen cases and 16 onboarding ones across two themes and two text sizes, 3 gates, and the token matrix now reporting 9 tests instead of 4) |
| `pytest` | not run — nothing under `backend/`, `src/` or `tests/` changed |
| Both languages | no new strings; one icon removed from a badge |
| Migrations | none |
| Line endings | LF, no doubled CR |

The new file takes about six minutes, which is the honest cost of
booting the app 200 times. It is the same trade Stage 32 made for the
layout sweeps and for the same reason: these are the defects that only
appear on a laid-out screen.

---

## 6. Architectural decisions

### D302 — The accessibility matrix is named by slot and run over every palette

`FinanceColors.light` and `FinanceColors.dark` have the same slots, so
the pairs are written once and crossed with both. A token that changes,
or a theme that is added, is covered without anybody remembering to add
a pair.

### D303 — Every text ink is AA at any size, on every surface

The *large text only* exemption is gone. An ink whose documented safe
size does not occur in the product is a trap, and 120 call sites fell
into it. `textDisabled` remains the one exemption, because WCAG exempts
inactive controls and the token says so.

### D304 — A mark is never an ink, in either theme

Stated in Phase 1 for the light palette and now enforced for both, by
computation and on the screens.

### D305 — In an app bar, the screen's name outranks a status badge

A child of `actions` is unconstrained, and an unconstrained badge takes
the title's room. A control keeps its place; a figure gives way.

### D306 — A device seam is overridden in the harness, not in a test

A sweep that reaches a platform channel and swallows the exception is a
sweep that is not testing what it says.

---

## 7. Findings

### A suite can be rigorous about the wrong subject

This is not the familiar *nobody wrote the test* finding.
`accessibility_test.dart` is careful work: it implements WCAG 2.1
luminance from the spec, it reasons about large-text floors, it knows
why a mark and an ink are different values. And it never once laid out a
screen.

> **Rigour about a component is not coverage of a product.**

Every one of the five defects needed a *laid-out screen in a theme at a
text size* to exist at all: a colour pairing the palette does not know
it has, a semantics node that only appears when two widgets sit beside
each other, a badge that only overflows when it is unconstrained by an
app bar.

### A rule in a doc comment is not a rule

`textTertiary` carried its own restriction — *large text only, never use
for body copy* — in prose, and the test's `reason` string repeated it.
Nothing could enforce it, the size it reserved the ink for does not
exist in this product, and 120 call sites ignored it. The same sentence
as Stage 34's `PROTECT`, Stage 37's vacuous gate, and Stage 38's
registry: the project keeps finding that **the written-down version of a
rule is the version that decays.**

### The lesson was already in the file

`app_colors.dart` explains, beside the red, that an ink must be measured
against **its own tint** — and ends *"Caught by a contrast test, not by
eye."* The dark palette has five tints and that had been checked for
none of them. A lesson recorded in one place is not a lesson applied in
the next.

---

## 8. Outstanding

- The sweep is **one width**. Contrast does not vary with width, but a
  tap target can; three widths are the layout sweeps' axis and this file
  deliberately does not repeat them.
- `textContrastGuideline` samples the two commonest colours in a node's
  rect, so text over a **gradient** or an image is approximate. The
  canvas tints are the only gradients here and no text sits on them.
- The badge cap is a fixed 72pt. It is a size cap on a two-number badge,
  not a layout breakpoint, but it is a constant and a longer badge
  elsewhere would want its own.
- **R81 is unchanged and still the user's call**: at 2.0× the welcome
  screen's button sits below the fold. The screen scrolls, so it is
  reachable; a probe written for this stage confirmed that **no**
  `AppButton` anywhere in the app is unreachable, and that no screen has
  two primary actions.
- R65, R67, R71, R76 (the notify half) unchanged.

---

## 9. Decision log additions

D302 — the accessibility matrix is named by slot and run over every palette.
D303 — every text ink is AA at any size, on every surface.
D304 — a mark is never an ink, in either theme.
D305 — in an app bar, the screen's name outranks a status badge.
D306 — a device seam is overridden in the harness, not in a test.

---

## 10. Risk register

### Closed

**R81's generalisation** — not R81 itself, which is a design question,
but the question behind it: *is anything on these screens unreachable or
unreadable?* It is now asked of every destination, in both themes, at
two text sizes, on every run.

### Added

**R83** — two halves of one hole. No gate says **a test may not resolve
a device seam to its device implementation**: six seams exist for that
reason, the shared harnesses override two, and a screen reached through
the app's own wiring gets whatever the `--dart-define` default is. And
an **async error raised after a test body ends is reported by nothing**,
which is why the first half went unnoticed for seven stages — a passing
test and a test whose platform call failed a moment later are
indistinguishable. Found by this stage and deliberately not fixed in
it.
