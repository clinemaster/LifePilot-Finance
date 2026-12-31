import 'package:material_ui/material_ui.dart';

/// Corner radii.
///
/// Rounded, but not playful: 12 for cards and 12 for buttons reads as modern
/// and calm, where a pill-shaped button reads as consumer-social and a square
/// one reads as enterprise accounting. Both are the wrong register for an app
/// about someone's money.
abstract final class AppRadius {
  const AppRadius._();

  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 28;

  /// Fully rounded — chips, avatars, progress tracks.
  static const double pill = 999;

  // Settled decisions.
  /// Shared with [button] and [input], and `theme_test.dart` holds all
  /// three equal: swapping a component must not change the silhouette
  /// of a screen.
  ///
  /// **14, and all three moved together.** This went 12 -> 14 -> 12
  /// during the density pass, because moving the card alone broke that
  /// invariant for two points nobody would notice. The surface redesign
  /// asks for softer corners across the board, which is a different
  /// request: the whole family rounds, the invariant holds, and a
  /// button inside a card still matches the card.
  static const double card = 14;

  /// The dashboard's two summary cards — the balance ring and the
  /// money-in/money-out pair.
  ///
  /// Curvier than [card] because those two are the first thing on the
  /// screen and read as one group; a softer corner is what separates a
  /// feature tile from the list rows beneath it. Not [pill], which on a
  /// box this size stops reading as a card at all.
  ///
  /// A token rather than a literal at the call site, which is the design
  /// system's first rule: a screen that needs a shape the system lacks
  /// adds it here.
  static const double cardFeature = 24;
  static const double button = card;
  static const double input = card;
  static const double sheet = xxl;
  static const double dialog = lg;
  static const double badge = pill;
  static const double chartBarCap = xs;

  static const BorderRadius cardAll = BorderRadius.all(Radius.circular(card));
  static const BorderRadius cardFeatureAll = BorderRadius.all(
    Radius.circular(cardFeature),
  );

  /// For a small square that is not a card — a kind icon in its tint, a
  /// thumbnail in a row.
  static const BorderRadius smAll = BorderRadius.all(Radius.circular(sm));

  /// For anything shaped like a badge: a chip, a pill, a filter.
  static const BorderRadius badgeAll = BorderRadius.all(Radius.circular(badge));
  static const BorderRadius buttonAll = BorderRadius.all(
    Radius.circular(button),
  );
  static const BorderRadius inputAll = BorderRadius.all(Radius.circular(input));
  static const BorderRadius dialogAll = BorderRadius.all(
    Radius.circular(dialog),
  );

  /// Sheets round only their top corners.
  static const BorderRadius sheetTop = BorderRadius.vertical(
    top: Radius.circular(sheet),
  );

  /// A bar's data end is rounded; its baseline end stays square.
  static const BorderRadius barHorizontal = BorderRadius.horizontal(
    right: Radius.circular(chartBarCap),
  );

  static const BorderRadius barVertical = BorderRadius.vertical(
    top: Radius.circular(chartBarCap),
  );
}

/// Icon sizes. Four steps; resist adding more.
abstract final class AppIconSize {
  const AppIconSize._();

  /// 16 — inline with text.
  static const double sm = 16;

  /// 20 — the default, inside buttons and list rows.
  static const double md = 20;

  /// 24 — app bar and bottom navigation.
  static const double lg = 24;

  /// 32 — inside a category avatar.
  static const double xl = 32;

  /// 48 — the illustration in an empty state.
  static const double huge = 48;
}

/// Stroke widths for borders and chart marks.
abstract final class AppStroke {
  const AppStroke._();

  /// Hairline: borders, gridlines, dividers.
  static const double hairline = 1;

  /// Focus rings and selected outlines.
  static const double focus = 2;

  /// Chart lines. Thin enough to stay calm, thick enough to read.
  static const double chartLine = 2.5;

  /// A small indeterminate spinner, inline in a row.
  static const double spinner = 2;

  /// Progress ring thickness.
  static const double ring = 8;
}
