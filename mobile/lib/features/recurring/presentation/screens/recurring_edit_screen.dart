import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../providers/recurring_providers.dart';
import 'recurring_form_screen.dart';

/// Editing a schedule: load it, then hand it to the form.
///
/// A separate screen rather than a nullable id on the form, because the
/// form takes a schedule and this is the only thing that has to deal with
/// *not having one yet* — a route opened from a notification, a deep link,
/// or a list that has gone stale. Keeping the loading here means the form
/// never renders a half-filled state.
class RecurringEditScreen extends ConsumerWidget {
  const RecurringEditScreen({required this.id, super.key});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final schedule = ref.watch(recurringScheduleProvider(id));

    return switch (schedule) {
      AsyncData(:final value) when value != null =>
        RecurringFormScreen(schedule: value),
      AsyncData() => Scaffold(
        appBar: AppTopBar(title: strings.recurringEditTitle),
        body: EmptyState(
          icon: AppIcons.repeating,
          title: strings.recurringGoneTitle,
          message: strings.recurringGoneBody,
        ),
      ),
      AsyncError() => Scaffold(
        appBar: AppTopBar(title: strings.recurringEditTitle),
        body: ErrorState(
          title: strings.recurringErrorTitle,
          message: strings.recurringErrorBody,
          onRetry: () => ref.invalidate(recurringScheduleProvider(id)),
        ),
      ),
      _ => Scaffold(
        appBar: AppTopBar(title: strings.recurringEditTitle),
        body: const SkeletonList(itemCount: 3),
      ),
    };
  }
}
