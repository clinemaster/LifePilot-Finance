import 'package:material_ui/material_ui.dart';

import '../../../core/router/routes.dart';

/// Where a notice leads, and how a tap on one gets there.
///
/// ## Why this is not just a `switch` in the inbox
///
/// It was. The inbox mapped a notice's target to a route, and the
/// *system tray* mapped it to nothing at all: `LocalDeviceNotifier`
/// wrote a `target:targetId` payload into every notification and took a
/// callback for the tap, and nothing ever passed one in. Tapping an
/// alert about a budget opened the dashboard.
///
/// The mapping lives here so both ways in use the same one, and the
/// pending destination lives here because the two ways in arrive at
/// different times. A tap while the app is running can navigate at
/// once; a tap that *launches* the app arrives before there is a router
/// to navigate with, so it waits.
abstract final class NoticeDestination {
  const NoticeDestination._();

  /// The route for a notice's target, or null for one with nowhere to go.
  ///
  /// Null rather than the dashboard: silently landing somewhere else is
  /// worse than not moving, because the user cannot tell that the tap
  /// did anything.
  static String? of(String target, String targetId) => switch (target) {
    'budgets' => Routes.budgets,
    'savings' => targetId.isEmpty ? Routes.goals : Routes.goalDetail(targetId),
    'reports' => Routes.reports,
    'transactions' => Routes.transactions,
    // Phase 2. A tapped document or note reminder opens the thing it is
    // about, which is the whole reason the payload carries an id.
    'documents' => targetId.isEmpty
        ? Routes.documents
        : Routes.documentDetail(targetId),
    'notes' => targetId.isEmpty ? Routes.notes : Routes.noteEditor(targetId),
    _ => null,
  };
}

/// One tapped notification, waiting for something that can open it.
///
/// Deliberately a `ValueNotifier` and not a Riverpod provider: the
/// device notifier writes to it and the app shell listens, and making
/// it a provider would have the router depending on the notifier and
/// the notifier on the strings that depend on the profile — a cycle
/// this project has already paid for once (`deviceLanguageProvider`).
class PendingNotice extends ValueNotifier<String?> {
  PendingNotice() : super(null);

  /// Called by the platform when a notification is tapped.
  void opened(String target, String targetId) {
    final route = NoticeDestination.of(target, targetId);
    if (route != null) value = route;
  }

  /// The route to open, once. Null when there is nothing waiting.
  String? take() {
    final route = value;
    value = null;
    return route;
  }
}
