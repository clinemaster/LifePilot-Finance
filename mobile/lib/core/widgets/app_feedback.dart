import 'package:material_ui/material_ui.dart';

import '../l10n/strings.dart';
import '../design_system/theme/context_ext.dart';
import '../design_system/tokens/app_icon_tone.dart';
import '../design_system/tokens/app_icons.dart';
import '../design_system/tokens/app_shape.dart';
import '../design_system/tokens/app_spacing.dart';
import '../design_system/tokens/app_typography.dart';
import 'app_display.dart';
import 'app_button.dart';
import 'app_inputs.dart';

/// Modal confirmations.
///
/// ## Destructive actions name what they destroy
///
/// "Are you sure?" gives a user nothing to decide with. These dialogs state
/// the consequence ("This will permanently delete the transaction") and label
/// the button with the verb ("Delete"), not "OK" — so a user skimming only
/// the buttons still understands what is about to happen.
abstract final class AppDialog {
  const AppDialog._();

  /// A confirmation. Returns `true` when confirmed, `false` or `null`
  /// otherwise.
  ///
  /// Set [isDestructive] for anything that deletes or discards: the confirm
  /// button turns red and is placed as the *non-default* action, so an
  /// accidental double-tap on the previous screen cannot confirm it.
  static Future<bool?> confirm(
    BuildContext context, {
    required String title,
    required String message,
    // Nullable rather than defaulted: a default string here would be
    // English on a Kiswahili screen, and a default cannot read the
    // locale. Resolved below, where there is a context.
    String? confirmLabel,
    String? cancelLabel,
    bool isDestructive = false,
    IconData? icon,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (context) {
        final strings = context.strings;
        final confirm = confirmLabel ?? strings.actionConfirm;
        final cancel = cancelLabel ?? strings.actionCancel;

        return AlertDialog(
          icon: icon == null
              ? null
              : AppIconBadge(
                  icon: icon,
                  tone: isDestructive
                      ? AppIconTone.critical
                      : AppIconTone.brand,
                  size: AppIconBadgeSize.lg,
                ),
          title: Text(title),
          content: Text(message),
          actionsPadding: const EdgeInsets.fromLTRB(
            AppSpacing.xl,
            0,
            AppSpacing.xl,
            AppSpacing.xl,
          ),
          actions: [
            // Stacked, full-width buttons: on a phone held one-handed, two
            // side-by-side buttons put the destructive one under the thumb.
            Column(
              children: [
                if (isDestructive)
                  AppButton.destructive(
                    label: confirm,
                    onPressed: () => Navigator.of(context).pop(true),
                  )
                else
                  AppButton.primary(
                    label: confirm,
                    onPressed: () => Navigator.of(context).pop(true),
                  ),
                const SizedBox(height: AppSpacing.sm),
                AppButton.text(
                  label: cancel,
                  onPressed: () => Navigator.of(context).pop(false),
                  isFullWidth: true,
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  /// Asks for one short piece of text. Returns it trimmed, or null.
  ///
  /// ## Why this is in the design system
  ///
  /// Notepad needed it for a folder's name and hand-rolled an
  /// `AlertDialog` with a `TextEditingController` beside it. Two things
  /// went wrong, and both are the kind that only a test or a user finds:
  /// the controller was disposed while the dialog was still animating
  /// out — *"A TextEditingController was used after being disposed"* — and
  /// the field inside an unbounded `content` overflowed by a comical
  /// number of pixels.
  ///
  /// Both are lifecycle and layout, which is what a component is for. The
  /// next feature that needs a name gets this instead.
  static Future<String?> prompt(
    BuildContext context, {
    required String title,
    required String label,
    String initial = '',
    String? hint,
    String? helper,
    String? saveLabel,
    String? cancelLabel,
  }) => showDialog<String>(
    context: context,
    builder: (context) => _Prompt(
      title: title,
      label: label,
      initial: initial,
      hint: hint,
      helper: helper,
      saveLabel: saveLabel,
      cancelLabel: cancelLabel,
    ),
  );

  /// An informational dialog with a single dismiss action.
  static Future<void> info(
    BuildContext context, {
    required String title,
    required String message,
    String? dismissLabel,
  }) {
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actionsPadding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          0,
          AppSpacing.xl,
          AppSpacing.xl,
        ),
        actions: [
          AppButton.primary(
            label: dismissLabel ?? context.strings.actionGotIt,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}

/// Bottom sheets.
///
/// The default surface for any choice or short form on a phone: it opens
/// within thumb reach, where a dialog lands in the middle of the screen and a
/// new route costs a full navigation.
abstract final class AppBottomSheet {
  const AppBottomSheet._();

  static Future<T?> show<T>(
    BuildContext context, {
    required String title,
    required Widget child,
    bool isScrollControlled = true,
    bool showCloseButton = true,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: isScrollControlled,
      useSafeArea: true,
      builder: (context) {
        final finance = context.finance;

        return Padding(
          // Leaves room for the keyboard when the sheet holds a form.
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.sm,
                  AppSpacing.sm,
                  AppSpacing.md,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          title,
                          style: AppTypography.titleSection.copyWith(
                            color: finance.textPrimary,
                          ),
                        ),
                      ),
                    ),
                    if (showCloseButton)
                      AppIconButton(
                        icon: AppIcons.close,
                        tooltip: context.strings.actionClose,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                  ],
                ),
              ),
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    0,
                    AppSpacing.lg,
                    AppSpacing.xxl,
                  ),
                  child: child,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Transient confirmations.
///
/// ## Tone carries meaning, and never alone
///
/// Each variant pairs a colour with an icon and plain wording, so a
/// colour-blind user reads the same message. Snackbars are for outcomes the
/// user does not need to act on; anything requiring a decision belongs in a
/// dialog, and anything that must persist belongs on the screen.
abstract final class AppSnackbar {
  const AppSnackbar._();

  static void success(BuildContext context, String message) =>
      _show(context, message, AppIcons.success, _Tone.success);

  static void error(BuildContext context, String message) =>
      _show(context, message, AppIcons.error, _Tone.error);

  static void info(BuildContext context, String message) =>
      _show(context, message, AppIcons.info, _Tone.info);

  /// Something was heard, and here is the screen it belongs to.
  ///
  /// Phase 3, §4. The info tone with an action, which the system did not
  /// have: `undone` is the only other variant that carries one and it is
  /// green and six seconds long, because it is asking whether somebody
  /// meant to do a thing they just did. This is telling them what was
  /// understood and offering a destination — a different sentence, and a
  /// wrong tone would make a suggestion read as a confirmation.
  ///
  /// Used where a spoken sentence turns out to belong somewhere else: the
  /// alternative is filing an expense as a note because that is the screen
  /// somebody happened to be standing on.
  static void offer(
    BuildContext context,
    String message, {
    required String actionLabel,
    required VoidCallback onPressed,
  }) => _show(
    context,
    message,
    AppIcons.info,
    _Tone.info,
    // Longer than the usual four: this one asks for a decision rather than
    // reporting a fact, and four seconds is not long enough to read a
    // sentence and reach for a button.
    duration: const Duration(seconds: 6),
    actionLabel: actionLabel,
    onPressed: onPressed,
  );

  /// A confirmation that can be taken back.
  ///
  /// Release 2 Phase G, for the one thing in this app that records money
  /// without being asked twice: a recording clear enough to save itself.
  /// The directive allows that *"with an easy undo option"*, and this is
  /// the option -- which makes it part of the feature rather than a
  /// nicety, and the reason it lives in the design system is that
  /// anything else needing an undo should get this one.
  ///
  /// Six seconds rather than four. The usual snackbar is telling somebody
  /// what they just did; this one is asking whether they meant it, and
  /// that is a sentence to read and a decision to make.
  static void undone(
    BuildContext context,
    String message, {
    required String actionLabel,
    required VoidCallback onPressed,
  }) => _show(
    context,
    message,
    AppIcons.success,
    _Tone.success,
    duration: const Duration(seconds: 6),
    actionLabel: actionLabel,
    onPressed: onPressed,
  );

  static void _show(
    BuildContext context,
    String message,
    IconData icon,
    _Tone tone, {
    Duration duration = const Duration(seconds: 4),
    String? actionLabel,
    VoidCallback? onPressed,
  }) {
    final finance = context.finance;

    final accent = switch (tone) {
      _Tone.success => finance.income,
      _Tone.error => finance.expense,
      _Tone.info => context.colors.primary,
    };

    ScaffoldMessenger.of(context)
      // One snackbar at a time: a queue of three stacked confirmations is
      // noise, and the newest message is the relevant one.
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(icon, size: AppIconSize.md, color: accent),
              const SizedBox(width: AppSpacing.md),
              Expanded(child: Text(message)),
            ],
          ),
          margin: const EdgeInsets.all(AppSpacing.lg),
          duration: duration,
          action: (actionLabel == null || onPressed == null)
              ? null
              : SnackBarAction(
                  label: actionLabel,
                  textColor: accent,
                  onPressed: onPressed,
                ),
        ),
      );
  }
}

enum _Tone { success, error, info }

/// The inside of [AppDialog.prompt].
///
/// A `StatefulWidget` because a text field needs a controller whose life
/// is the dialog's own — which is precisely what the hand-rolled version
/// got wrong.
class _Prompt extends StatefulWidget {
  const _Prompt({
    required this.title,
    required this.label,
    required this.initial,
    this.hint,
    this.helper,
    this.saveLabel,
    this.cancelLabel,
  });

  final String title;
  final String label;
  final String initial;
  final String? hint;
  final String? helper;
  final String? saveLabel;
  final String? cancelLabel;

  @override
  State<_Prompt> createState() => _PromptState();
}

class _PromptState extends State<_Prompt> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() => Navigator.of(context).pop(_controller.text.trim());

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;

    return AlertDialog(
      title: Text(widget.title),
      // Width-constrained and height-shrunk: a field in an unbounded
      // `content` is what overflowed the first version of this.
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppTextField(
              label: widget.label,
              hint: widget.hint,
              helper: widget.helper,
              controller: _controller,
              autofocus: true,
              textInputAction: TextInputAction.done,
              // Enter saves, because a one-field dialogue with a keyboard
              // open should not need the keyboard put away first.
              onSubmitted: (_) => _save(),
            ),
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        0,
        AppSpacing.xl,
        AppSpacing.xl,
      ),
      actions: [
        AppButton.text(
          label: widget.cancelLabel ?? strings.actionCancel,
          onPressed: () => Navigator.of(context).pop(),
        ),
        const SizedBox(width: AppSpacing.sm),
        AppButton.primary(
          label: widget.saveLabel ?? strings.actionSave,
          onPressed: _save,
        ),
      ],
    );
  }
}
