import 'package:material_ui/material_ui.dart';

/// Every colour in LifePilot Finance.
///
/// Nothing outside this file may declare a `Color`. Feature screens read
/// colours from the theme (`context.colors`, `context.finance`), never from
/// here directly and never as a literal.
///
/// ## Contrast is measured, not assumed
///
/// Every value below was checked against the surface it is used on. The
/// numbers in comments are real WCAG 2.1 contrast ratios, computed during
/// Phase 02 and reproducible with any contrast checker.
///
/// Three colours from the original proposal did not survive that check and
/// were split in two rather than dropped:
///
/// * `#94A3B8` (muted) measures **2.56:1** on white — below even the 3:1
///   non-text floor. It is kept, but only as [textDisabled], where WCAG
///   exempts inactive controls.
/// * `#16A34A` (income) measures **3.30:1** and `#0D9488` (savings)
///   **3.74:1** — fine for a chart bar or an icon, failing for body text.
/// * `#DC2626` (expense) passes on white at 4.83:1 but only reaches 4.41:1 on
///   its own `#FEF2F2` tint, so it too needs a darker text tier.
/// * `#F59E0B` (warning) measures **2.15:1** — it fails even as an icon on
///   white, so it is only ever used as a fill behind dark ink.
///
/// Hence the rule this palette is built on: **a semantic colour has a `mark`
/// value for fills, icons and chart marks, and a separate `*Text` value for
/// anything a user has to read.** Using a mark value as a text colour is a
/// defect, not a style choice.
abstract final class AppColors {
  const AppColors._();

  // ---------------------------------------------------------------- brand

  /// Primary actions, links, focus, the single accent of the app.
  /// 5.17:1 on white — passes AA as text and as a 3:1 non-text mark.
  static const Color primary = Color(0xFF2563EB);

  /// Pressed/hover state and text that must outrank [primary]. 6.70:1.
  static const Color primaryDark = Color(0xFF1D4ED8);

  /// Tinted container behind primary content. Carries [primaryDark] ink.
  static const Color primaryLight = Color(0xFFEFF6FF);

  /// Ink that sits on top of [primary] — e.g. a filled button label. 5.17:1.
  static const Color onPrimary = Color(0xFFFFFFFF);

  // ----------------------------------------------------------- surfaces
  //
  // **Warm, and the warmth is the whole point.** These five were a cool
  // blue-grey ramp (`#F8FAFC`, `#F1F5F9`, `#E2E8F0`, `#CBD5E1`) — every
  // one with blue exceeding red. The reference this design follows is
  // the opposite: sampled across its page and its tiles, red exceeds
  // blue by 8 to 15 points everywhere. A cool ramp under a warm design
  // is the thing that reads as "almost right" and never resolves.
  //
  // ## Same lightness, different hue
  //
  // Each value below has the luminance of the cool one it replaces, to
  // within 0.004, and that constraint is doing real work rather than
  // being tidy. The entire palette — three text tiers, four semantic
  // inks, six accent inks and six accent marks — was measured against
  // the old surfaces. Matching lightness means every one of those
  // ratios survives the change: nothing was re-derived, and nothing had
  // to be.
  //
  // Picked by eye instead, the first attempt landed a few points darker
  // and put five of the six accents at 4.39-4.50 on the background,
  // under the 4.5 floor. The fix was not to darken the accents; it was
  // to stop changing two variables at once.

  /// The app canvas. Deliberately not pure white, so cards lift off it —
  /// and deliberately warm, which is what separates this from a grey UI.
  static const Color background = Color(0xFFFDF9F6);

  /// Card and sheet surface. A hair off pure white and a hair warm, so a
  /// card reads as a clean surface rather than as a hole punched in the
  /// page. 1.039:1 against [background] — the same whisper of separation
  /// white-on-`#F8FAFC` gave (1.046:1), which is as subtle as it can be
  /// and still be seen.
  static const Color surface = Color(0xFFFFFEFD);

  /// A recessed surface: input fills, skeletons, table stripes.
  static const Color surfaceMuted = Color(0xFFF9F4F0);

  /// Hairline borders and dividers. Non-text, decorative.
  static const Color border = Color(0xFFEDE6DF);

  /// A stronger border for focus rings and selected outlines.
  static const Color borderStrong = Color(0xFFDCD3CA);

  // --------------------------------------------------------------- text

  /// Body copy, headings, and every monetary amount. 17.66:1 — AAA.
  ///
  /// Warm, like every other neutral in the light theme. It was
  /// `#0F172A`, a blue-black, which at this darkness nobody would call
  /// blue — and that is exactly why it sat unnoticed on a warm page
  /// while the borders and shadows around it were corrected.
  static const Color textPrimary = Color(0xFF1C1712);

  /// Labels and supporting copy. AA at any size on **every** surface:
  /// 7.49:1 on [surface], 7.21:1 on [background], 6.91:1 on
  /// [surfaceMuted].
  ///
  /// It was `#64748B` until Phase 2 Stage 39, where its own promise —
  /// *AA at any size* — turned out to have been measured against two of
  /// the three surfaces. On [surfaceMuted] it was **4.34:1**, which is
  /// under the floor, and `surfaceMuted` is where input fills and table
  /// stripes are: a label on a form field was the most common text in
  /// the product and the one pairing nothing had measured.
  ///
  /// `#475569` until the surfaces went warm. At this lightness the hue
  /// is visible — it was a blue-leaning grey — so it is the ink that
  /// most needed to come along.
  static const Color textSecondary = Color(0xFF5B534B);

  /// Captions and metadata. AA at any size: 5.42:1 on [surface], 5.21:1
  /// on [background], 5.00:1 on [surfaceMuted].
  ///
  /// It was `#7C8BA1` and documented as **large text only** (>=18pt) —
  /// and then used at `AppTypography.caption`, which is 12pt, in a
  /// hundred and twenty places. A rule that lives in a doc comment is
  /// not a rule, and the size it reserved the ink for does not occur in
  /// this product, so the exemption was the part that was wrong (Phase 2
  /// Stage 39).
  ///
  /// The **gap** between this tier and [textSecondary] is what the
  /// design depends on, and it has survived two moves now: 1.37:1
  /// originally, 1.40:1 after Stage 39, 1.38:1 since the inks went
  /// warm. Each time both tiers moved together along the same scale.
  static const Color textTertiary = Color(0xFF71685F);

  /// Disabled labels and controls only. 2.55:1 — fails AA by design; WCAG
  /// exempts inactive controls, and nothing essential may rely on it.
  static const Color textDisabled = Color(0xFFA9A097);

  /// Ink on a dark or saturated fill.
  static const Color textOnDark = Color(0xFFFFFFFF);

  // ---------------------------------------------------- finance semantics
  //
  // Money in is green, money out is red, money set aside is teal. Each has a
  // mark value, a readable text value, and a tinted container.

  /// Income fills, chips and chart marks. 3.30:1 — non-text only.
  static const Color income = Color(0xFF16A34A);

  /// Income as text, including amounts. 5.02:1 — AA.
  static const Color incomeText = Color(0xFF15803D);

  /// Tinted container behind income content.
  static const Color incomeSurface = Color(0xFFF0FDF4);

  /// Expense fills, chips and chart marks. 4.83:1.
  static const Color expense = Color(0xFFDC2626);

  /// Expense as text. 6.01:1 on white, and — the reason it is a separate
  /// value — 5.80:1 on [expenseSurface]. The mark red `#DC2626` measures only
  /// 4.41:1 against its own tint, so red-on-red would have failed AA in every
  /// expense badge and over-budget label. Caught by a contrast test, not by
  /// eye.
  static const Color expenseText = Color(0xFFB91C1C);

  /// Tinted container behind expense content.
  static const Color expenseSurface = Color(0xFFFEF2F2);

  /// Savings fills and chart marks. 3.74:1 — non-text only.
  static const Color savings = Color(0xFF0D9488);

  /// Savings as text. 5.47:1 — AA.
  static const Color savingsText = Color(0xFF0F766E);

  /// Tinted container behind savings content.
  static const Color savingsSurface = Color(0xFFF0FDFA);

  // ------------------------------------------------------------- status

  /// Success state (distinct role from [income]: one is money, one is outcome).
  static const Color success = Color(0xFF16A34A);
  static const Color successText = Color(0xFF15803D);
  static const Color successSurface = Color(0xFFF0FDF4);

  /// Warning fill. 2.15:1 — **never an icon or text on white.** Only valid as
  /// a fill with [warningText] on top, or on [warningSurface].
  static const Color warning = Color(0xFFF59E0B);

  /// Warning as text or icon. 5.02:1 — AA.
  static const Color warningText = Color(0xFFB45309);
  static const Color warningSurface = Color(0xFFFFFBEB);

  /// Error — same hue as expense, different role.
  static const Color error = Color(0xFFDC2626);
  static const Color errorText = Color(0xFFB91C1C);
  static const Color errorSurface = Color(0xFFFEF2F2);

  /// Neutral/informational.
  static const Color info = Color(0xFF2563EB);
  static const Color infoText = Color(0xFF1D4ED8);
  static const Color infoSurface = Color(0xFFEFF6FF);

  // ----------------------------------------------------------- accents
  //
  // The app's accent, as a choice: six named colours, each family
  // carrying **six** slots rather than five. The sixth exists because
  // this palette had to answer a question the old one did not.
  //
  // ## Why there is a `Mark` as well as a colour
  //
  // The six hues arrived specified by name and by hex. Measured against
  // white, four do not clear 4.5:1 — Emerald Green 4.48, Rose Pink 3.97,
  // Teal 4.13, and Sunset Orange **3.00**, which misses even the 3:1 a
  // non-text mark needs. `primary` is an ink as much as a fill: white
  // ink sits on it in every filled button and it is the colour of every
  // link, so shipping those values as `accentX` would have put button
  // labels and links under AA across the whole app.
  //
  // So each family splits the way the finance semantics above already
  // split. **`Mark` is the specified hue** — the balance ring and its
  // glow, a chart series, a progress bar, an indicator: anything
  // carrying no words — and `accentX` is a step darker, derived to clear
  // 4.5:1. Five of the six marks are the exact specified value; only the
  // orange moved, and by one step (#E87525 -> #E57425), to clear 3:1.
  // Orange keeps its exact specified value in the dark theme, where it
  // measures 4.88:1 and needs no help.
  //
  // ## The ground that binds is the tint, not white
  //
  // `accentX` is derived against `accentXTint` rather than against
  // white, and that is the lesson the red above already records in its
  // own words. Deriving against white first produced six colours that
  // passed on white and then measured **4.07-4.19** on their own tints —
  // which is where every selected chip, badge and filled container puts
  // them. The validator caught it; nobody's eye would have.
  //
  // `accent_contrast_test.dart` recomputes every figure here and fails
  // the build under its floor, so none of this depends on the comments
  // staying true.

  /// Emerald Green — the LifePilot default.
  /// Mark #168A20 as specified; ink clears 4.5:1 on its own tint.
  static const Color accentGreen = Color(0xFF15831E);
  static const Color accentGreenMark = Color(0xFF168A20);
  static const Color accentGreenDark = Color(0xFF12711A);
  static const Color accentGreenTint = Color(0xFFF1F8F2);
  static const Color accentGreenOnDark = Color(0xFF45A24D);
  static const Color accentGreenDarkTint = Color(0xFF062709);

  /// Ocean Blue — and the hue the neutral palette was built around.
  /// Mark #1976D2 as specified; ink clears 4.5:1 on its own tint.
  static const Color accentBlue = Color(0xFF1872CC);
  static const Color accentBlueMark = Color(0xFF1976D2);
  static const Color accentBlueDark = Color(0xFF1563B1);
  static const Color accentBlueTint = Color(0xFFF1F7FC);
  static const Color accentBlueOnDark = Color(0xFF4993DB);
  static const Color accentBlueDarkTint = Color(0xFF07213B);

  /// Royal Purple — the only one of the six that needed no darkening at all.
  /// Mark #7546B8 as specified; ink clears 4.5:1 on its own tint.
  static const Color accentPurple = Color(0xFF7546B8);
  static const Color accentPurpleMark = Color(0xFF7546B8);
  static const Color accentPurpleDark = Color(0xFF633B9C);
  static const Color accentPurpleTint = Color(0xFFF7F4FB);
  static const Color accentPurpleOnDark = Color(0xFFA080CE);
  static const Color accentPurpleDarkTint = Color(0xFF211434);

  /// Sunset Orange — the one whose specified value cannot carry text.
  /// Mark #E87525 as specified; ink clears 4.5:1 on its own tint.
  static const Color accentOrange = Color(0xFFB35A1D);
  static const Color accentOrangeMark = Color(0xFFE57425);
  static const Color accentOrangeDark = Color(0xFF9C4E19);
  static const Color accentOrangeTint = Color(0xFFFEF7F2);
  static const Color accentOrangeOnDark = Color(0xFFE87525);
  static const Color accentOrangeDarkTint = Color(0xFF41210A);

  /// Rose Pink — new in this palette.
  /// Mark #D94D78 as specified; ink clears 4.5:1 on its own tint.
  static const Color accentPink = Color(0xFFC1446B);
  static const Color accentPinkMark = Color(0xFFD94D78);
  static const Color accentPinkDark = Color(0xFFA73B5D);
  static const Color accentPinkTint = Color(0xFFFDF4F7);
  static const Color accentPinkOnDark = Color(0xFFDF688C);
  static const Color accentPinkDarkTint = Color(0xFF3D1622);

  /// Teal — distinct from the savings teal, which is a semantic.
  /// Mark #008C83 as specified; ink clears 4.5:1 on its own tint.
  static const Color accentTeal = Color(0xFF007F77);
  static const Color accentTealMark = Color(0xFF008C83);
  static const Color accentTealDark = Color(0xFF006E68);
  static const Color accentTealTint = Color(0xFFF0F8F8);
  static const Color accentTealOnDark = Color(0xFF299F97);
  static const Color accentTealDarkTint = Color(0xFF002725);

  /// Red — **not an offered accent.** It is the swatch `AppIconTone.critical`
  /// wears, and it stays because a tone is fixed wayfinding rather than the
  /// user's choice. Rose Pink replaced red in the picker; nothing replaced
  /// red as the colour of something going wrong.
  static const Color accentRed = Color(0xFFDC2626);
  static const Color accentRedDark = Color(0xFFB91C1C);
  static const Color accentRedTint = Color(0xFFFEF2F2);
  static const Color accentRedOnDark = Color(0xFFF87171);
  static const Color accentRedDarkTint = Color(0xFF7F1D1D);

  // ------------------------------------------------------ tinted canvas
  //
  // A settings or profile screen reads as a quieter place than the
  // dashboard, and a flat `background` behind white cards gives the rows
  // almost nothing to sit against. These three steps are a wash of the
  // brand hue rather than a new colour: the lightest is barely off-white,
  // and the cards keep their full-strength `surface` on top, so nothing
  // that carries text changes contrast at all.
  //
  // **These are the blue ones, and they are now the fallback rather than
  // what ships.** "A wash of the brand hue" is a rule, and spelling a
  // rule as three constants only works while the hue is fixed — the
  // accent is chosen from six, so `AppAccent.canvasTop` and its two
  // neighbours derive the wash from whichever is in force, and
  // `AppTheme` overrides these. They stay because `context.finance`
  // falls back to `FinanceColors.light` outside a theme, and because
  // they are what the derivation was calibrated against.

  /// Top of the tinted canvas — the lightest step.
  static const Color canvasTintTop = Color(0xFFEFF5FE);

  /// Bottom of the tinted canvas.
  static const Color canvasTintBottom = Color(0xFFDCE9FB);

  /// The decorative circles washed over the canvas.
  ///
  /// A low-opacity brand blue rather than white: white over an already
  /// pale blue is invisible, and the circles are the one part of this
  /// that is meant to be seen. Still only a wash — nothing is drawn on
  /// top of them, so the opacity is a free choice.
  static const Color canvasBloom = Color(0x2E93B4F2);

  /// Dark-theme canvas steps. Chosen for the dark surface rather than
  /// darkened from the light ones, so the cards still read as raised.
  static const Color darkCanvasTintTop = Color(0xFF111A2B);
  static const Color darkCanvasTintBottom = Color(0xFF0B1220);
  static const Color darkCanvasBloom = Color(0x14FFFFFF);

  // ------------------------------------------------------- chart palettes
  //
  // Validated, not chosen by eye. Each list below passed a six-check audit
  // (lightness band, chroma floor, colour-vision-deficiency separation,
  // normal-vision separation, and >=3:1 contrast against its surface) in the
  // ordering given. The ORDER is part of the safety: slots are assigned in
  // sequence and never shuffled or cycled.

  /// Series colours for bars and lines, where a mark only ever sits beside
  /// its immediate neighbours.
  ///
  /// Audited on `#FFFFFF`: worst adjacent pair CVD ΔE **11.3** (target >=8),
  /// normal-vision ΔE **23.4** (floor >=15). All six slots clear 3:1.
  static const List<Color> chartSeries = [
    Color(0xFF2563EB), // 1 blue   — brand primary
    Color(0xFFEA580C), // 2 orange
    Color(0xFF0891B2), // 3 cyan
    Color(0xFF9333EA), // 4 purple
    Color(0xFFDB2777), // 5 pink
    Color(0xFF65A30D), // 6 lime
  ];

  /// Series colours for a donut or pie, where **every** segment is compared
  /// with every other.
  ///
  /// Hard-capped at three. With all pairs in play, blue and purple measure
  /// CVD ΔE **1.3** apart under deuteranopia — indistinguishable — and no
  /// ordering of six hues clears the floor. These three audited at CVD ΔE
  /// **14.7** / normal-vision **16.3**.
  ///
  /// A breakdown with more than three parts belongs in a bar chart, or folds
  /// its tail into "Other". Do not extend this list to make a chart fit.
  static const List<Color> chartSeriesAllPairs = [
    Color(0xFF2563EB),
    Color(0xFFEA580C),
    Color(0xFF0891B2),
  ];

  /// Dark-theme series steps. Not a lightening of the light palette — these
  /// were re-stepped for a dark surface and audited against `#1E293B`:
  /// worst adjacent CVD ΔE **11.5**, normal-vision ΔE **19.2**.
  static const List<Color> chartSeriesDark = [
    Color(0xFF3B82F6),
    Color(0xFFEA580C),
    Color(0xFF0891B2),
    Color(0xFFA855F7),
    Color(0xFFEC4899),
    Color(0xFF65A30D),
  ];

  /// Single-hue ramp, light to dark, for magnitude (heatmaps, intensity).
  /// Never use a rainbow for magnitude.
  static const List<Color> chartSequential = [
    Color(0xFFDBEAFE),
    Color(0xFFBFDBFE),
    Color(0xFF93C5FD),
    Color(0xFF60A5FA),
    Color(0xFF3B82F6),
    Color(0xFF2563EB),
    Color(0xFF1D4ED8),
  ];

  /// Context series: last period, target, or baseline. Deliberately
  /// chroma-free — it is context, not a competing series, so it must not
  /// look like one. Warm, because chroma-free in a warm theme means warm
  /// grey; it was `#94A3B8`, a cool one.
  ///
  /// **3.32:1 on [surface]**, 3.20 on [background], 3.06 on
  /// [surfaceMuted]. It was `#94A3B8` and then `#A9A097`, both of which
  /// measured **2.55** — under the 3:1 WCAG 1.4.11 asks of a non-text
  /// mark, and this is a mark: `FinanceColors.series` folds every
  /// overflow series into it, so it is drawn as data and not only as
  /// chrome.
  ///
  /// This is the *lightest* warm grey that clears the floor on all
  /// three grounds, which is the property to preserve. Going darker
  /// buys nothing and costs the quietness the role depends on — the
  /// first attempt at this landed on `#6C635A` at 5.84:1, darker than
  /// two of the six series colours it exists to sit behind.
  ///
  /// ## Why it may now out-contrast a series without competing
  ///
  /// At 3.32 it is above `lime` (3.07), the weakest series slot, and
  /// that is fine: **what makes this read as context is the absence of
  /// hue, not faintness.** Chroma 18 against 150-222 for the series.
  /// A grey line among coloured ones is background whatever its
  /// luminance, and a contrast comparison was the wrong axis to judge
  /// it on.
  ///
  /// `lime` sitting at 3.07 is its own marginal case, left untouched
  /// here: the series palette is ordered by a colour-vision audit, and
  /// moving a slot means re-running it.
  ///
  /// It no longer shares a value with [textDisabled]. They were the
  /// same colour by coincidence and have opposite requirements — one is
  /// WCAG-exempt for inactive controls, the other must clear 3:1 — so
  /// the coincidence was a trap, the same shape as the chart chrome
  /// that silently aliased the surface ramp.
  static const Color chartContext = Color(0xFF948B82);

  /// Chart chrome — gridlines, the axis, and the unfilled part of a
  /// track. Structure, not data.
  ///
  /// **These are the surface ramp wearing different names**, and that
  /// is why they had to move with it. Before the surfaces went warm,
  /// `chartGrid` was `#E2E8F0` — [border] exactly — `chartAxis` was
  /// `#CBD5E1`, which was [borderStrong] exactly, and `chartTrack` was
  /// `#F1F5F9`, [surfaceMuted] exactly. Three aliases nobody had
  /// written down as aliases, so warming the ramp left them behind.
  ///
  /// It showed on the device before it showed anywhere else: the
  /// balance ring's unfilled arc was 3,316 pixels of cool blue-grey
  /// sitting on a warm card. No test could have caught it — every
  /// contrast pairing still passed, because being the wrong *hue* is
  /// not being the wrong *luminance*.
  ///
  /// They now point at the ramp rather than repeating its values, so
  /// the next change to a surface reaches the charts for free.
  static const Color chartGrid = border;
  static const Color chartAxis = borderStrong;
  static const Color chartTrack = surfaceMuted;

  // ------------------------------------------------------ dark foundation
  //
  // Enough for a working dark theme; not yet a shipped mode. Values were
  // picked for the dark surface rather than inverted from light.

  static const Color darkBackground = Color(0xFF0F172A);
  static const Color darkSurface = Color(0xFF1E293B);
  static const Color darkSurfaceMuted = Color(0xFF334155);
  static const Color darkBorder = Color(0xFF334155);
  static const Color darkBorderStrong = Color(0xFF475569);

  /// 15.8:1 on [darkSurface].
  static const Color darkTextPrimary = Color(0xFFF8FAFC);

  /// 7.0:1 on [darkSurface].
  static const Color darkTextSecondary = Color(0xFFCBD5E1);

  /// 4.6:1 on [darkSurface].
  /// 8.59:1 on [darkBackground], 7.04:1 on [darkSurface], and — the
  /// pairing that moved it off `#94A3B8` in Stage 39 — **4.98:1** on
  /// [darkSurfaceMuted], where it measured 4.04:1 before. The dark
  /// palette had the same defect as the light one and in the same
  /// place: the recessed surface nobody had measured an ink against.
  static const Color darkTextTertiary = Color(0xFFA8B5C7);
  static const Color darkTextDisabled = Color(0xFF64748B);

  static const Color darkPrimary = Color(0xFF60A5FA);
  static const Color darkPrimaryLight = Color(0xFF1E3A8A);

  /// Informational text on [darkPrimaryLight]. 5.74:1 on that tint,
  /// 8.11:1 on [darkSurface], 9.90:1 on [darkBackground].
  ///
  /// Added in Phase 2 Stage 39, because the dark theme had no such
  /// value: `FinanceColors.dark` gave `info` **and** `infoText` the same
  /// `darkPrimary`, so every informational note, selected chip and
  /// selected tile in the product drew the mark colour on the mark's own
  /// tint at 4.07:1. Every other semantic in this file has a separate
  /// text value for exactly that reason, and the call sites were already
  /// asking for `infoText` — there was simply nothing different behind
  /// it.
  static const Color darkInfoText = Color(0xFF93C5FD);

  static const Color darkIncome = Color(0xFF22C55E);
  static const Color darkIncomeText = Color(0xFF4ADE80);
  static const Color darkIncomeSurface = Color(0xFF14532D);

  static const Color darkExpense = Color(0xFFEF4444);

  /// 7.71:1 on [darkSurface] and — the pairing Stage 39 added, and the
  /// one that moved it off `#F87171` — **5.28:1 on
  /// [darkExpenseSurface]**, its own tint, where it measured 3.62:1. The
  /// light palette learned this for red in Phase 1 and wrote it down
  /// above; the dark palette had not been measured against its own
  /// tints at all.
  static const Color darkExpenseText = Color(0xFFFCA5A5);
  static const Color darkExpenseSurface = Color(0xFF7F1D1D);

  static const Color darkSavings = Color(0xFF14B8A6);
  static const Color darkSavingsText = Color(0xFF2DD4BF);
  static const Color darkSavingsSurface = Color(0xFF134E4A);

  static const Color darkWarning = Color(0xFFF59E0B);
  static const Color darkWarningText = Color(0xFFFBBF24);
  static const Color darkWarningSurface = Color(0xFF78350F);

  static const Color darkChartGrid = Color(0xFF334155);
  static const Color darkChartAxis = Color(0xFF475569);
  static const Color darkChartTrack = Color(0xFF334155);
  static const Color darkChartContext = Color(0xFF64748B);
}
