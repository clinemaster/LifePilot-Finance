import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/design_system/design_system.dart';
import 'google_logo.dart';

/// The "Continue with Google" button.
///
/// Not an [AppButton]: a third-party sign-in button has conventions of its
/// own — a white surface, a neutral border and the provider's own mark — and
/// users recognise it by them. Forcing it into the primary button's brand
/// colours would make it look like one of our actions rather than a handoff
/// to Google.
///
/// It does still take its height, radius, type scale and motion from the
/// design system, so it sits correctly beside everything else and does not
/// become a second, divergent button style.
class GoogleSignInButton extends StatelessWidget {
  const GoogleSignInButton({
    required this.onPressed,
    super.key,
    this.isLoading = false,
    this.label,
  });

  /// Null disables the button. While [isLoading] the button also ignores
  /// taps, but for a different reason: the action is already running.
  final VoidCallback? onPressed;

  final bool isLoading;
  /// Null for the plain "Continue with Google".
  final String? label;

  @override
  Widget build(BuildContext context) {
    final text = label ?? context.strings.onbContinueWithGoogle;
    final finance = context.finance;
    final enabled = onPressed != null && !isLoading;

    return Semantics(
      button: true,
      enabled: enabled,
      label: isLoading ? context.strings.onbSigningInWithGoogle : text,
      excludeSemantics: true,
      child: SizedBox(
        height: AppSpacing.controlHeight,
        width: double.infinity,
        child: Material(
          // Google's button is white in both themes. On our dark surface a
          // white chip is also the clearest possible affordance, so this is
          // the rare control that does not follow the theme.
          color: enabled ? Colors.white : finance.surfaceMuted,
          borderRadius: AppRadius.buttonAll,
          child: InkWell(
            onTap: enabled ? onPressed : null,
            borderRadius: AppRadius.buttonAll,
            child: Ink(
              decoration: BoxDecoration(
                borderRadius: AppRadius.buttonAll,
                border: Border.all(
                  color: enabled ? const Color(0xFFDADCE0) : finance.border,
                  width: AppStroke.hairline,
                ),
              ),
              child: Center(
                child: AnimatedSwitcher(
                  duration: AppMotion.fast,
                  child: isLoading
                      ? SizedBox.square(
                          key: const ValueKey('google-spinner'),
                          dimension: AppIconSize.md,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              finance.textSecondary,
                            ),
                          ),
                        )
                      : Row(
                          key: const ValueKey('google-label'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            GoogleLogo(size: AppIconSize.md),
                            const SizedBox(width: AppSpacing.md),
                            // Flexible, because the label is the one part
                            // of this button that can outgrow it: a 320dp
                            // phone at a large accessibility text scale
                            // leaves it about half the width it wants, and
                            // an unconstrained Row clips the right-hand end
                            // of the only way into the app.
                            Flexible(
                              child: Text(
                                text,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: AppTypography.button.copyWith(
                                  // Google's own button uses a near-black
                                  // label on white, not our ink colour.
                                  color: enabled
                                      ? const Color(0xFF3C4043)
                                      : finance.textDisabled,
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
