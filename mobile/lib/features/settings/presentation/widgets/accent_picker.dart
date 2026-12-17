import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';

/// A row of colours, one of them chosen.
///
/// ## Selection is not colour alone
///
/// The chosen swatch carries a tick. That is not decoration: a row of
/// six coloured circles distinguished only by their colour is unusable
/// for somebody who cannot separate the green from the teal, and WCAG
/// 1.4.1 says so. The tick is white on the accent itself, which every
/// accent clears at 4.5:1 or better.
///
/// ## Why the circles may look darker than expected
///
/// `primary` is a text colour as well as a fill, so each accent has to
/// clear 4.5:1 against white. Green, orange and teal do not at the step
/// a picker usually shows, so they sit one step darker here. See
/// `app_accent.dart`.
///
/// ## Reachable without sight of the colour
///
/// Each swatch is a 48-unit target with a spoken label — "Green" or
/// "Green, selected" — so the control works from a screen reader, where
/// the colours convey nothing at all.
class AccentPicker extends ConsumerWidget {
  const AccentPicker({super.key});

  /// The smallest comfortable touch target. The circle is drawn smaller
  /// than this; the target is not.
  static const double target = 48;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(accentProvider);
    final strings = context.strings;

    return Semantics(
      label: strings.settingsAccent,
      container: true,
      child: Wrap(
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xs,
        children: [
          for (final accent in AppAccent.values)
            _Swatch(
              accent: accent,
              isSelected: accent == selected,
              label: _name(accent, strings),
              onTap: () => ref.read(accentProvider.notifier).set(accent),
            ),
        ],
      ),
    );
  }

  static String _name(AppAccent accent, AppStrings strings) =>
      switch (accent) {
        AppAccent.green => strings.accentGreen,
        AppAccent.blue => strings.accentBlue,
        AppAccent.purple => strings.accentPurple,
        AppAccent.orange => strings.accentOrange,
        AppAccent.pink => strings.accentPink,
        AppAccent.teal => strings.accentTeal,
      };
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.accent,
    required this.isSelected,
    required this.label,
    required this.onTap,
  });

  final AppAccent accent;
  final bool isSelected;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;

    return Semantics(
      button: true,
      selected: isSelected,
      label: isSelected ? strings.accentSelected(label) : label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox(
          width: AccentPicker.target,
          height: AccentPicker.target,
          child: Center(
            child: Container(
              width: AppIconSize.xl + AppSpacing.xs,
              height: AppIconSize.xl + AppSpacing.xs,
              decoration: BoxDecoration(
                // The **mark**, not the ink. The swatch is a dot with a
                // tick on it, so it is the specified hue the user is
                // picking; the tick's legibility is held by
                // `accent_contrast_test.dart` against `color`.
                color: accent.mark,
                shape: BoxShape.circle,
                // A ring in the canvas colour, so the selected swatch
                // reads as lifted rather than merely bigger.
                border: isSelected
                    ? Border.all(color: context.colors.surface, width: 3)
                    : null,
              ),
              child: isSelected
                  ? Icon(
                      AppIcons.check,
                      size: AppIconSize.sm,
                      color: context.colors.onPrimary,
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}
