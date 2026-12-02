import 'package:material_ui/material_ui.dart';

import '../tokens/app_colors.dart';

/// Which colour the app's single accent is.
///
/// ## One accent, chosen
///
/// The accent is the colour of every primary button, link, focus ring
/// and selected state. It is deliberately *one* colour: an app with two
/// accents has none, because nothing stands out. This lets the user pick
/// which one, not how many.
///
/// ## Why the swatches are not all the same step
///
/// `primary` doubles as a text colour, and contrast is symmetric — the
/// same measurement covers "accent as text on white" and "white ink on
/// accent". Green, orange and teal fail 4.5:1 at the step the blue uses,
/// so they sit one step darker. See `app_colors.dart` for the measured
/// figures and `test/core/accent_contrast_test.dart` for the check that
/// keeps them honest.
///
/// ## Selection is never colour alone
///
/// The picker marks the chosen swatch with a tick, not by colour, so
/// somebody who cannot tell the green circle from the teal one can still
/// see which is on. That is WCAG 1.4.1, and it is the reason a row of
/// coloured circles is an acceptable control at all.
enum AppAccent {
  blue,
  green,
  orange,
  teal,
  purple,
  red;

  /// What the stored value looks like. Named rather than indexed, so
  /// reordering this enum cannot silently change somebody's setting.
  String get id => name;

  static AppAccent fromId(String? id) => AppAccent.values.firstWhere(
    (accent) => accent.id == id,
    orElse: () => AppAccent.blue,
  );

  /// The default, and the colour the rest of the palette was built
  /// around.
  static const AppAccent initial = AppAccent.blue;

  /// The mark and fill colour in the light theme. Also the text colour,
  /// which is why it has to clear 4.5:1 on white.
  Color get color => switch (this) {
    AppAccent.blue => AppColors.accentBlue,
    AppAccent.green => AppColors.accentGreen,
    AppAccent.orange => AppColors.accentOrange,
    AppAccent.teal => AppColors.accentTeal,
    AppAccent.purple => AppColors.accentPurple,
    AppAccent.red => AppColors.accentRed,
  };

  /// Pressed and hover, and text that has to outrank [color].
  Color get dark => switch (this) {
    AppAccent.blue => AppColors.accentBlueDark,
    AppAccent.green => AppColors.accentGreenDark,
    AppAccent.orange => AppColors.accentOrangeDark,
    AppAccent.teal => AppColors.accentTealDark,
    AppAccent.purple => AppColors.accentPurpleDark,
    AppAccent.red => AppColors.accentRedDark,
  };

  /// The pale container behind accented content, carrying [dark] ink.
  Color get tint => switch (this) {
    AppAccent.blue => AppColors.accentBlueTint,
    AppAccent.green => AppColors.accentGreenTint,
    AppAccent.orange => AppColors.accentOrangeTint,
    AppAccent.teal => AppColors.accentTealTint,
    AppAccent.purple => AppColors.accentPurpleTint,
    AppAccent.red => AppColors.accentRedTint,
  };

  /// The dark theme's accent. Chosen for the dark surface rather than
  /// lightened from [color], which is the same choice the rest of the
  /// dark palette makes.
  Color get onDark => switch (this) {
    AppAccent.blue => AppColors.accentBlueOnDark,
    AppAccent.green => AppColors.accentGreenOnDark,
    AppAccent.orange => AppColors.accentOrangeOnDark,
    AppAccent.teal => AppColors.accentTealOnDark,
    AppAccent.purple => AppColors.accentPurpleOnDark,
    AppAccent.red => AppColors.accentRedOnDark,
  };

  /// The dark theme's accented container.
  Color get darkTint => switch (this) {
    AppAccent.blue => AppColors.accentBlueDarkTint,
    AppAccent.green => AppColors.accentGreenDarkTint,
    AppAccent.orange => AppColors.accentOrangeDarkTint,
    AppAccent.teal => AppColors.accentTealDarkTint,
    AppAccent.purple => AppColors.accentPurpleDarkTint,
    AppAccent.red => AppColors.accentRedDarkTint,
  };
}
