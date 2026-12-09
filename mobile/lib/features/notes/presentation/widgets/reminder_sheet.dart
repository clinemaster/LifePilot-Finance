import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/time/clock.dart';
import '../../../notifications/presentation/providers/notification_providers.dart';

/// When a note should ask to be looked at again.
///
/// A choice rather than an optional time, because "no reminder" has to be
/// distinguishable from "the sheet was dismissed".
class ReminderChoice {
  const ReminderChoice.at(this.at) : isCleared = false;

  const ReminderChoice.cleared() : at = null, isCleared = true;

  final DateTime? at;
  final bool isCleared;
}

/// Choosing a moment.
///
/// ## Three quick answers and a picker
///
/// *This evening*, *tomorrow morning* and *in a week* are what people
/// actually choose, and each is one tap. The picker is for the fourth
/// case, and it is a date **and** a time because a reminder with no time
/// is a reminder at midnight.
///
/// ## The hours are deliberate
///
/// [eveningHour] is 19:00 and [morningHour] is 08:00 — after work and
/// before it. Not configurable, because the notification settings already
/// have a reminder hour for the weekly nudges and two places to set
/// "when" would be two places to disagree.
abstract final class ReminderSheet {
  const ReminderSheet._();

  /// 19:00. After the working day, before the evening is over.
  static const int eveningHour = 19;

  /// 08:00.
  static const int morningHour = 8;

  static Future<ReminderChoice?> show(
    BuildContext context, {
    DateTime? current,
  }) => AppBottomSheet.show<ReminderChoice>(
    context,
    title: context.strings.noteReminderChoose,
    child: _Choices(current: current),
  );
}

class _Choices extends ConsumerWidget {
  const _Choices({this.current});

  final DateTime? current;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final strings = context.strings;
    final now = ref.watch(clockProvider)();

    final evening = DateTime(
      now.year,
      now.month,
      // This evening if it has not passed; tomorrow's if it has, because
      // "this evening" at nine o'clock means tomorrow to nobody.
      now.hour < ReminderSheet.eveningHour ? now.day : now.day + 1,
      ReminderSheet.eveningHour,
    );
    final morning = DateTime(
      now.year,
      now.month,
      now.day + 1,
      ReminderSheet.morningHour,
    );
    final nextWeek = DateTime(
      now.year,
      now.month,
      now.day + 7,
      ReminderSheet.morningHour,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Choice(
            icon: AppIcons.reminder,
            label: strings.noteReminderThisEvening,
            onTap: () => _choose(context, ref, evening),
          ),
          const AppDivider(),
          _Choice(
            icon: AppIcons.reminder,
            label: strings.noteReminderTomorrow,
            onTap: () => _choose(context, ref, morning),
          ),
          const AppDivider(),
          _Choice(
            icon: AppIcons.reminder,
            label: strings.noteReminderNextWeek,
            onTap: () => _choose(context, ref, nextWeek),
          ),
          const AppDivider(),
          _Choice(
            icon: AppIcons.calendar,
            label: strings.noteReminderPick,
            onTap: () => _pick(context, ref, now),
          ),

          if (current != null) ...[
            const SizedBox(height: AppSpacing.md),
            AppButton.text(
              label: strings.noteReminderClear,
              onPressed: () =>
                  Navigator.of(context).pop(const ReminderChoice.cleared()),
            ),
          ],

          const SizedBox(height: AppSpacing.sm),
          Text(
            // Said here rather than after the fact: a reminder nobody can
            // be shown is a feature that looks broken, and the permission
            // is the one thing this app cannot decide for itself.
            strings.noteReminderNotAllowed,
            style: AppTypography.caption.copyWith(color: finance.textTertiary),
          ),
        ],
      ),
    );
  }

  /// Takes the moment, after making sure the phone may ring.
  ///
  /// `prepare` asks for the permission if it has not been asked, which is
  /// right *here* — the user has just asked to be reminded, which is the
  /// moment a permission prompt makes sense.
  Future<void> _choose(
    BuildContext context,
    WidgetRef ref,
    DateTime when,
  ) async {
    await ref.read(deviceNotifierProvider).prepare();
    if (!context.mounted) return;

    // The reminder is kept either way: a refused permission means the
    // phone will not ring, not that the note should forget. The server
    // still has it, and Stage 8's notice still reaches the inbox.
    Navigator.of(context).pop(ReminderChoice.at(when));
  }

  Future<void> _pick(
    BuildContext context,
    WidgetRef ref,
    DateTime now,
  ) async {
    final day = await showDatePicker(
      context: context,
      initialDate: current ?? now.add(const Duration(days: 1)),
      firstDate: now,
      // Two years, which is the server's ceiling. A picker that offered
      // more would be a picker whose last option is refused.
      lastDate: now.add(const Duration(days: 730)),
    );
    if (day == null || !context.mounted) return;

    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: current?.hour ?? ReminderSheet.morningHour,
        minute: current?.minute ?? 0,
      ),
    );
    if (!context.mounted) return;

    final when = DateTime(
      day.year,
      day.month,
      day.day,
      time?.hour ?? ReminderSheet.morningHour,
      time?.minute ?? 0,
    );
    await _choose(context, ref, when);
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: Row(
          children: [
            Icon(icon, size: AppIconSize.md, color: finance.textSecondary),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                label,
                style: AppTypography.bodyMedium.copyWith(
                  color: finance.textPrimary,
                ),
              ),
            ),
            Icon(
              AppIcons.chevronRight,
              size: AppIconSize.sm,
              color: finance.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}
