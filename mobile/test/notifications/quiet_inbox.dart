import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/features/notifications/data/mock_notification_repository.dart';
import 'package:material_ui/material_ui.dart';

// Re-exported so a harness needs one import for both halves of the
// override: `Override` itself is not public in Riverpod 3, so the
// helper hands back the repository and the caller names the provider.
export 'package:lifepilot_finance/features/notifications/presentation/providers/notification_providers.dart'
    show notificationRepositoryProvider;

/// The inbox a harness about something else should boot with.
///
/// Phase 2 Stage 28. Every harness that pumps `LifePilotApp` overrides
/// every repository it is not testing, with `Duration.zero` so a test
/// does not end holding a timer — and until this stage notifications was
/// the exception, because the provider answered null without a server and
/// there was nothing to override it with.
///
/// Now there is, and two things follow for a harness that is about the
/// budgets or the welcome screen:
///
/// * **quiet by default**, because `app.dart` syncs on launch and an
///   inbox with three unread notices in it would change what the bell
///   says on every screen that has one;
/// * **no delay**, for the reason every other mock is given none here.
///
/// A test that is about the inbox uses `NotificationHarness` instead, and
/// one that is about the bell passes `scenario` explicitly.
MockNotificationRepository quietInbox({
  MockNotificationScenario scenario = MockNotificationScenario.emptyInbox,
  DateTime? now,
  Locale locale = const Locale('en'),
}) {
  final at = now ?? DateTime(2026, 12, 10, 9, 30);

  return MockNotificationRepository(
    now: () => at,
    strings: lookupAppStrings(locale),
    scenario: scenario,
    delay: Duration.zero,
  );
}
