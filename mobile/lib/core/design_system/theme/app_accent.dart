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
  green,
  blue,
  purple,
  orange,
  pink,
  teal;

  /// What the stored value looks like. Named rather than indexed, so
  /// reordering this enum cannot silently change somebody's setting.
  String get id => name;

  static AppAccent fromId(String? id) => AppAccent.values.firstWhere(
    (accent) => accent.id == id,
    orElse: () => initial,
  );

  /// The default.
  ///
  /// **Green since the brand moved**, and the sentence this used to
  /// carry — *"the colour the rest of the palette was built around"* —
  /// is the part that needed correcting rather than deleting. The
  /// palette *was* built around the blue, and three things still carry
  /// that and are right to: [AppColors.info] is blue because
  /// informational is not brand, `AppIconTone.brand` is blue because a
  /// tone is wayfinding rather than the accent, and the chart series
  /// opens on blue because its ordering was audited for colour-vision
  /// separation in that order and is not a brand decision.
  ///
  /// What moved is the accent — every button, link, focus ring and
  /// selected state — and it moved by changing this one line, which is
  /// what the accent mechanism was built to make possible. Blue is
  /// still in the picker, so this is a default rather than a removal.
  ///
  /// The step is [AppColors.accentGreen] (#15803D, 5.02:1 on white) and
  /// not the brighter green of a bank's logo. That is forced rather
  /// than preferred: `primary` doubles as a text colour and white ink
  /// sits on it in every filled button, so it has to clear 4.5:1 both
  /// ways. A vivid green measures about 2.6:1 and cannot carry white
  /// text at all.
  static const AppAccent initial = AppAccent.green;

  /// The **mark**: the accent's specified hue, for anything carrying no
  /// words — the balance ring and its glow, a chart series, a progress
  /// bar, an indicator.
  ///
  /// Separate from [color] because four of the six specified hues do not
  /// clear 4.5:1 on white and one does not clear 3:1; `app_colors.dart`
  /// has the measurements. Using this where text is involved is the
  /// defect that split applies to prevent, which is why [AppIconBadge]
  /// takes no label and why `color` is what every button reads.
  ///
  /// ## It is validated against the card, not against every ground
  ///
  /// The 3:1 these clear is measured on `surface` — white, or the dark
  /// card — which is where the balance ring is drawn. **It is not a
  /// licence to use the mark anywhere.** `AppProgressBar` was the
  /// obvious next candidate and was measured before it was changed:
  /// against `chartTrack`, the recessed grey a bar sits in, Sunset
  /// Orange comes out at **2.80:1** and misses the floor. The other
  /// five clear it, which is exactly the shape of a bug that ships —
  /// right for the default accent, wrong for one choice in the picker.
  ///
  /// So progress bars stay on `colors.primary`, which is the accent
  /// too, just the half that is dark enough for any ground. Measure
  /// before moving anything else onto the mark.
  Color get mark => switch (this) {
    AppAccent.green => AppColors.accentGreenMark,
    AppAccent.blue => AppColors.accentBlueMark,
    AppAccent.purple => AppColors.accentPurpleMark,
    AppAccent.orange => AppColors.accentOrangeMark,
    AppAccent.pink => AppColors.accentPinkMark,
    AppAccent.teal => AppColors.accentTealMark,
  };

  /// The mark for the dark theme. The light mark is tuned against white
  /// and is too deep to read on a charcoal card.
  Color get markOnDark => onDark;

  /// The mark and fill colour in the light theme. Also the text colour,
  /// which is why it has to clear 4.5:1 on white.
  Color get color => switch (this) {
    AppAccent.green => AppColors.accentGreen,
    AppAccent.blue => AppColors.accentBlue,
    AppAccent.purple => AppColors.accentPurple,
    AppAccent.orange => AppColors.accentOrange,
    AppAccent.pink => AppColors.accentPink,
    AppAccent.teal => AppColors.accentTeal,
  };

  /// Pressed and hover, and text that has to outrank [color].
  Color get dark => switch (this) {
    AppAccent.green => AppColors.accentGreenDark,
    AppAccent.blue => AppColors.accentBlueDark,
    AppAccent.purple => AppColors.accentPurpleDark,
    AppAccent.orange => AppColors.accentOrangeDark,
    AppAccent.pink => AppColors.accentPinkDark,
    AppAccent.teal => AppColors.accentTealDark,
  };

  /// The pale container behind accented content, carrying [dark] ink.
  Color get tint => switch (this) {
    AppAccent.green => AppColors.accentGreenTint,
    AppAccent.blue => AppColors.accentBlueTint,
    AppAccent.purple => AppColors.accentPurpleTint,
    AppAccent.orange => AppColors.accentOrangeTint,
    AppAccent.pink => AppColors.accentPinkTint,
    AppAccent.teal => AppColors.accentTealTint,
  };

  /// The dark theme's accent. Chosen for the dark surface rather than
  /// lightened from [color], which is the same choice the rest of the
  /// dark palette makes.
  Color get onDark => switch (this) {
    AppAccent.green => AppColors.accentGreenOnDark,
    AppAccent.blue => AppColors.accentBlueOnDark,
    AppAccent.purple => AppColors.accentPurpleOnDark,
    AppAccent.orange => AppColors.accentOrangeOnDark,
    AppAccent.pink => AppColors.accentPinkOnDark,
    AppAccent.teal => AppColors.accentTealOnDark,
  };

  /// The dark theme's accented container.
  Color get darkTint => switch (this) {
    AppAccent.green => AppColors.accentGreenDarkTint,
    AppAccent.blue => AppColors.accentBlueDarkTint,
    AppAccent.purple => AppColors.accentPurpleDarkTint,
    AppAccent.orange => AppColors.accentOrangeDarkTint,
    AppAccent.pink => AppColors.accentPinkDarkTint,
    AppAccent.teal => AppColors.accentTealDarkTint,
  };

  // ------------------------------------------------------- canvas wash
  //
  // The tinted canvas behind the settings and profile screens is "a wash
  // of the brand hue" — `app_colors.dart` says so in those words — and
  // while the brand was fixed, three constants in that file were a fine
  // way to spell it. They stop being fine the moment the brand is
  // *chosen*: a green app with a blue wash is the one surface still
  // insisting the accent is blue, and the picker offers six.
  //
  // So they are derived here rather than listed. The fractions were read
  // back **out of** the existing blue instead of picked, which is why
  // this is a generalisation and not a redesign: blending white toward
  // `accentBlue` at 0.065 reproduces `canvasTintTop` (#F1F5FE against
  // the stored #EFF5FE), at 0.16 `canvasTintBottom` (#DCE6FC against
  // #DCE9FB), and at 0.5 the bloom's #93B4F2 — every channel within
  // three points. A blue install therefore does not perceptibly change;
  // the other five finally get the treatment blue always had.
  //
  // None of this needs a contrast measurement, and that is a property of
  // the design rather than a gap: cards keep their full-strength
  // `surface` on top, so no text is ever read against these.

  static const Color _white = Color(0xFFFFFFFF);
  static const Color _black = Color(0xFF000000);

  /// Top of the tinted canvas — the lightest step.
  Color get canvasTop => Color.lerp(_white, mark, 0.065)!;

  /// Bottom of the tinted canvas.
  Color get canvasBottom => Color.lerp(_white, mark, 0.16)!;

  /// The decorative circles washed over the canvas.
  Color get canvasBloom =>
      Color.lerp(_white, mark, 0.5)!.withValues(alpha: 0.18);

  /// Dark-theme canvas steps, mixed from black toward the dark accent
  /// for the same reason the light ones mix from white: the dark values
  /// in `app_colors.dart` reproduce at 0.17 and 0.12 of [onDark].
  Color get darkCanvasTop => Color.lerp(_black, onDark, 0.17)!;
  Color get darkCanvasBottom => Color.lerp(_black, onDark, 0.12)!;
}
