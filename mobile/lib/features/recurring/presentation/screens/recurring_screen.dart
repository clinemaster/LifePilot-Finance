import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../domain/recurring_schedule.dart';
import '../providers/recurring_providers.dart';
import '../widgets/recurring_widgets.dart';

/// Every repeating income and expense, soonest first.
///
/// ## Generating is a button, not a side effect of opening the screen
///
/// The app asks the server for a catch-up when it opens, which is where
/// that belongs. This screen offers it again as *Record what is due*,
/// because somebody looking at a list of schedules is exactly the person
/// who might want it now — and because a user who can see the button can
/// tell the difference between *nothing is owed* and *nothing happened*.
class RecurringScreen extends ConsumerWidget {
  const RecurringScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final schedules = ref.watch(recurringSchedulesProvider);
    final doing = ref.watch(recurringControllerProvider);

    return Scaffold(
      appBar: AppTopBar(title: strings.recurringTitle),
      floatingActionButton: FloatingActionButton(
        onPressed: () => context.push(Routes.recurringNew),
        tooltip: strings.recurringAdd,
        child: const Icon(AppIcons.add),
      ),
      body: switch (schedules) {
        AsyncData(:final value) => _Loaded(
          schedules: value,
          busy: doing == ScheduleAction.generating,
          onGenerate: () => _generate(context, ref),
        ),
        AsyncError() => ErrorState(
          title: strings.recurringErrorTitle,
          message: strings.recurringErrorBody,
          onRetry: () => ref.invalidate(recurringSchedulesProvider),
        ),
        _ => const SkeletonList(),
      },
    );
  }

  Future<void> _generate(BuildContext context, WidgetRef ref) async {
    final strings = context.strings;
    final produced = await ref.read(recurringControllerProvider.notifier)
        .generate();
    if (!context.mounted) return;

    // Null means it could not run. Said out loud rather than leaving the
    // list quietly short: the honest answer is that transactions may be
    // missing, not that there are none.
    if (produced == null) {
      AppSnackbar.error(context, strings.recurringGenerateFailed);
      return;
    }
    // `info` rather than `success` when nothing was owed: a tick for "no
    // work to do" reads as "done", and the two are different answers.
    final said = GenerationWording.of(strings, produced);
    produced.wroteSomething
        ? AppSnackbar.success(context, said)
        : AppSnackbar.info(context, said);
  }
}

class _Loaded extends StatelessWidget {
  const _Loaded({
    required this.schedules,
    required this.busy,
    required this.onGenerate,
  });

  final List<RecurringSchedule> schedules;
  final bool busy;
  final VoidCallback onGenerate;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;

    if (schedules.isEmpty) {
      return EmptyState(
        icon: AppIcons.repeating,
        title: strings.recurringEmptyTitle,
        message: strings.recurringEmptyBody,
      );
    }

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Text(strings.recurringWhy, style: context.text.bodySmall?.copyWith(
          color: context.finance.textSecondary,
        )),
        const SizedBox(height: AppSpacing.md),
        for (final schedule in schedules) ...[
          ScheduleCard(
            schedule: schedule,
            onTap: () => context.push(Routes.recurringDetail(schedule.id)),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        const SizedBox(height: AppSpacing.sm),
        AppButton(
          label: strings.recurringGenerateNow,
          onPressed: busy ? null : onGenerate,
          variant: AppButtonVariant.secondary,
          icon: AppIcons.refresh,
          isLoading: busy,
        ),
        // Room for the floating button, which would otherwise cover the
        // last card.
        const SizedBox(height: AppSpacing.xxxl),
      ],
    );
  }
}
