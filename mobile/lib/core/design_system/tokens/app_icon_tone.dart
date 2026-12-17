import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';

/// The colour family an icon chip wears.
///
/// ## A tone is not the accent
///
/// `AppAccent` is deliberately **one** colour — "an app with two accents
/// has none, because nothing stands out" — and it is the user's choice.
/// It colours every primary button, link, focus ring and selected state.
///
/// A tone is a different role. It is **wayfinding**: it tells somebody
/// which module a row belongs to at a glance, the way a coloured tab
/// divider does. It is fixed rather than chosen, decorative rather than
/// interactive, and it never colours a control. Both can be true at once
/// for the same reason they are on a phone's own Settings screen: one
/// tint for the things you press, a spectrum for the things you are
/// looking for.
///
/// Tones read their swatches from the accent palette rather than adding
/// colours, which is what means nothing here owes the contrast tests a
/// new measurement.
///
/// ## [brand] is the blue, and the blue is no longer the brand
///
/// That name is historical and the colour behind it is deliberate. The
/// app's accent moved to green; this tone did **not** follow, and must
/// not. A tone is wayfinding — it says which module a row belongs to —
/// so it has to be fixed. Were it to track the accent, choosing orange
/// would paint Money the same orange as [warm], and the hub would stop
/// reading as several things. Renaming it is the honest tidy-up and it
/// is a rename across every call site, so what is written down instead
/// is why it stayed: the swatch is right, the word is stale.
///
/// ## An icon chip carries a mark, never text
///
/// WCAG asks 3:1 of a non-text mark and 4.5:1 of text. Measured on the
/// twelve pairs below, every tone clears 3:1 in both themes and **four
/// do not clear 4.5:1**: red is 4.41 in light, and blue, orange, purple
/// and red are 4.07, 4.14, 4.12 and 3.62 in dark.
///
/// So [AppIconBadge] takes an `IconData` and has no label parameter. That
/// is the API enforcing the measurement rather than a comment asking
/// nicely, and it is the same rule `app_colors.dart` already states as
/// *a mark is never an ink*.
enum AppIconTone {
  /// The brand's own, and the default. Anything without a reason to be
  /// another colour is this one.
  brand,
  growth,
  warm,
  calm,
  creative,
  critical,

  /// Money arriving, money leaving, money set aside.
  ///
  /// These are **not** accent swatches: they read the finance semantics,
  /// which is the whole point. A `MoneyText` colours itself from the sign
  /// of the amount, so an income chip beside an income figure has to be
  /// the same green — an accent green next to a semantic green is two
  /// greens disagreeing on one card.
  ///
  /// That is also why the escape hatch this phase nearly grew was not
  /// built. A badge taking arbitrary colours would let any screen invent
  /// a pairing nothing has measured; three more named tones cannot.
  income,
  expense,
  saving,

  /// No tone: the ground is the muted surface and the ink is the
  /// secondary text colour. For chips that must not claim a meaning.
  neutral;

  /// The glyph's colour on [groundOf]'s deepest stop.
  Color inkOn(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    return switch (this) {
      AppIconTone.brand =>
        dark ? AppColors.accentBlueOnDark : AppColors.accentBlue,
      AppIconTone.growth =>
        dark ? AppColors.accentGreenOnDark : AppColors.accentGreen,
      AppIconTone.warm =>
        dark ? AppColors.accentOrangeOnDark : AppColors.accentOrange,
      AppIconTone.calm =>
        dark ? AppColors.accentTealOnDark : AppColors.accentTeal,
      AppIconTone.creative =>
        dark ? AppColors.accentPurpleOnDark : AppColors.accentPurple,
      AppIconTone.critical =>
        dark ? AppColors.accentRedOnDark : AppColors.accentRed,
      AppIconTone.income =>
        dark ? AppColors.darkIncomeText : AppColors.incomeText,
      AppIconTone.expense =>
        dark ? AppColors.darkExpenseText : AppColors.expenseText,
      AppIconTone.saving =>
        dark ? AppColors.darkSavingsText : AppColors.savingsText,
      AppIconTone.neutral =>
        dark ? AppColors.darkTextSecondary : AppColors.textSecondary,
    };
  }

  /// The chip's ground, deepest stop first — the one the measurement in
  /// this file's doc comment is against.
  Color groundOf(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    return switch (this) {
      AppIconTone.brand =>
        dark ? AppColors.accentBlueDarkTint : AppColors.accentBlueTint,
      AppIconTone.growth =>
        dark ? AppColors.accentGreenDarkTint : AppColors.accentGreenTint,
      AppIconTone.warm =>
        dark ? AppColors.accentOrangeDarkTint : AppColors.accentOrangeTint,
      AppIconTone.calm =>
        dark ? AppColors.accentTealDarkTint : AppColors.accentTealTint,
      AppIconTone.creative =>
        dark ? AppColors.accentPurpleDarkTint : AppColors.accentPurpleTint,
      AppIconTone.critical =>
        dark ? AppColors.accentRedDarkTint : AppColors.accentRedTint,
      AppIconTone.income =>
        dark ? AppColors.darkIncomeSurface : AppColors.incomeSurface,
      AppIconTone.expense =>
        dark ? AppColors.darkExpenseSurface : AppColors.expenseSurface,
      AppIconTone.saving =>
        dark ? AppColors.darkSavingsSurface : AppColors.savingsSurface,
      AppIconTone.neutral =>
        dark ? AppColors.darkSurfaceMuted : AppColors.surfaceMuted,
    };
  }

  /// The chip's gradient, as two stops.
  ///
  /// ## The gradient only ever moves the ground *away* from the ink
  ///
  /// That rule is the whole of why this is safe, and it was measured
  /// rather than assumed. A gradient that deepens the ground *towards*
  /// the ink eats contrast: blending the tint 14% toward the ink puts
  /// red-on-dark at **2.99:1**, under the 3:1 floor, and 10% leaves only
  /// 3.18:1. So the second stop goes the other way — towards white in
  /// the light theme and towards black in the dark one, both of which
  /// are *away* from the ink in their theme.
  ///
  /// The consequence is the useful part: [groundOf] is the worst stop,
  /// so the twelve measured ratios are a **floor** for the whole chip
  /// rather than a figure that only holds at one end of it.
  LinearGradient gradientOn(Brightness brightness) {
    final ground = groundOf(brightness);
    final away = brightness == Brightness.dark
        ? Color.lerp(ground, const Color(0xFF000000), _awayFromInk)!
        : Color.lerp(ground, const Color(0xFFFFFFFF), _awayFromInk)!;

    return LinearGradient(
      // Light from above, which is the convention every physical surface
      // has trained people on — so the stop that is *away from the ink*
      // leads in both themes. In the light theme that reads as a
      // highlight on the top edge; in the dark one as the chip receding
      // into the card, which is the same lighting told the other way
      // round.
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [away, ground],
    );
  }

  /// How far the lighter stop travels. Small on purpose: the tints are
  /// already pale, so half-way to white is a shift somebody feels rather
  /// than sees, which is what "subtle" has to mean on a 20px chip.
  static const double _awayFromInk = 0.5;

  /// Which tone a module wears.
  ///
  /// One map rather than a tone named at each call site, so the spread
  /// of colour across the app is a thing somebody can read in one place
  /// and judge. Money keeps the blue; the three Organize modules take
  /// three different families so the hub reads as three things.
  static const Map<String, AppIconTone> byModule = {
    'home': AppIconTone.brand,
    'finance': AppIconTone.brand,
    'transactions': AppIconTone.brand,
    'budgets': AppIconTone.warm,
    'goals': AppIconTone.growth,
    'reports': AppIconTone.calm,
    'recurring': AppIconTone.warm,
    'assistant': AppIconTone.creative,
    'documents': AppIconTone.brand,
    'notes': AppIconTone.warm,
    'recordings': AppIconTone.creative,
    'notifications': AppIconTone.calm,
    'settings': AppIconTone.neutral,
  };

  static AppIconTone forModule(String module) =>
      byModule[module.trim().toLowerCase()] ?? AppIconTone.brand;

  /// Which tone a **category group** wears.
  ///
  /// Keyed on the group rather than on the category, which is the whole
  /// reason this is defensible: thirty-five categories would be
  /// thirty-five arbitrary colour choices, and nine groups are the
  /// structure the picker already sorts by. The colour therefore carries
  /// information somebody is navigating with rather than decoration.
  ///
  /// ## Why a repeat is not a collision
  ///
  /// A picker shows **one side of the ledger at a time**, so the four
  /// expense groups are never on screen with the three income ones.
  /// `everyday` and `mine` share the blue and are never adjacent —
  /// `mine` is last in `GROUPS`, deliberately — and each side reads as a
  /// set of distinct colours.
  static const Map<String, AppIconTone> byCategoryGroup = {
    // Expenses.
    'everyday': AppIconTone.brand,
    'home': AppIconTone.calm,
    'people': AppIconTone.creative,
    'obligations': AppIconTone.warm,
    // Income.
    'earned': AppIconTone.growth,
    'assets': AppIconTone.calm,
    'support': AppIconTone.creative,
    // Both sides.
    'other': AppIconTone.neutral,
    'mine': AppIconTone.brand,
  };

  /// The tone for a category's group, falling back to the one that
  /// claims nothing rather than to a colour it has not earned.
  static AppIconTone forCategoryGroup(String group) =>
      byCategoryGroup[group.trim().toLowerCase()] ?? AppIconTone.neutral;
}
