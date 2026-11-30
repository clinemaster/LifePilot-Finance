import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/design_system/design_system.dart';
import '../providers/savings_providers.dart';
import '../leaving.dart';
import 'goal_form_screen.dart';

/// Loads a goal by id, then hands it to the form.
///
/// Separate from the form so the form stays synchronous and takes a plain
/// [SavingsGoal]. That keeps it testable without a repository, and keeps
/// "what if it is gone" — a real case, since Delete sits beside Edit on
/// the detail screen — out of the form's state handling.
class GoalEditScreen extends ConsumerWidget {
  const GoalEditScreen({required this.id, super.key});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goal = ref.watch(goalByIdProvider(id));

    return switch (goal) {
      AsyncData(:final value) when value != null => GoalFormScreen(
        existing: value,
      ),
      AsyncData() => Scaffold(
        appBar: AppTopBar(
          title: context.strings.goalEditTitle,
          showBack: true,
          onBack: () => leave(context),
        ),
        body: Padding(
          padding: const EdgeInsets.all(AppSpacing.screenH),
          child: Center(
            child: EmptyState(
              icon: AppIcons.error,
              title: context.strings.goalGoneTitle,
              message: context.strings.goalGoneBody,
              actionLabel: context.strings.goalGoneAction,
              onAction: () => leave(context),
            ),
          ),
        ),
      ),
      AsyncError(:final error) => Scaffold(
        appBar: AppTopBar(
          title: context.strings.goalEditTitle,
          showBack: true,
          onBack: () => leave(context),
        ),
        body: ErrorState(
          title: context.strings.goalOpenFailedTitle,
          message: apiMessage(context.strings, error),
          onRetry: () => ref.invalidate(goalByIdProvider(id)),
        ),
      ),
      _ => Scaffold(
        appBar: AppTopBar(
          title: context.strings.goalEditTitle,
          showBack: true,
        ),
        body: LoadingState(message: context.strings.goalOpening),
      ),
    };
  }
}
