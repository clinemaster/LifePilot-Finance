import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/app.dart';
import 'package:lifepilot_finance/core/l10n/app_language.dart';
import 'package:lifepilot_finance/core/l10n/locale_providers.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/core/router/app_router.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/core/storage/key_value_store.dart';
import 'package:lifepilot_finance/features/budgets/data/mock_budget_repository.dart';
import 'package:lifepilot_finance/features/budgets/presentation/providers/budget_providers.dart';
import 'package:lifepilot_finance/features/dashboard/data/mock_dashboard_repository.dart';
import 'package:lifepilot_finance/features/dashboard/presentation/providers/dashboard_providers.dart';
import 'package:lifepilot_finance/features/notes/data/mock_notes_repository.dart';
import 'package:lifepilot_finance/features/notes/presentation/providers/notes_providers.dart';
import 'package:lifepilot_finance/features/notifications/presentation/providers/notification_providers.dart';
import 'package:lifepilot_finance/features/onboarding/data/mock_auth_repository.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/auth_providers.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/onboarding_providers.dart';
import 'package:lifepilot_finance/features/reports/data/mock_report_repository.dart';
import 'package:lifepilot_finance/features/reports/presentation/providers/report_providers.dart';
import 'package:lifepilot_finance/features/savings/data/mock_savings_repository.dart';
import 'package:lifepilot_finance/features/savings/presentation/providers/savings_providers.dart';
import 'package:lifepilot_finance/features/transactions/data/mock_transaction_repository.dart';
import 'package:lifepilot_finance/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:lifepilot_finance/features/wallet/data/mock_wallet_repository.dart';
import 'package:lifepilot_finance/features/wallet/presentation/providers/wallet_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../notifications/quiet_inbox.dart';
import '../api/recording_notifier.dart';

/// Boots the real app with Notepad in front of it.
///
/// ## The phone is recorded rather than rung
///
/// `RecordingNotifier` stands in `DeviceNotifier`, which is what makes
/// *"a reminder fires"* a thing a test can assert: a widget test has no
/// notification tray, and what is worth checking is the decision — which
/// alarms were asked for, for which moments, and that setting a reminder
/// is what asks.
///
/// ## The key-value store is real
///
/// `InMemoryKeyValueStore`, and it is handed back, because the draft that
/// has to survive a process kill lives in it. A test that wants to kill
/// the app pumps a second harness over the same store.
class NotesHarness {
  NotesHarness._(
    this.container,
    this.notes,
    this.store,
    this.phone,
    this._reads,
  );

  final ProviderContainer container;

  /// The live mock, so a test can assert on stored state rather than only
  /// on what happens to be painted.
  final MockNotesRepository notes;

  final InMemoryKeyValueStore store;
  final RecordingNotifier phone;

  final _Flag _reads;

  /// Make every read fail, or stop. Settable **mid-test**, because the
  /// reminder scheduler's own case is *the server stops answering while
  /// the app is running* — which is what Review controls' switch does on
  /// a device, and what a real connection does on its own.
  set brokenReads(bool broken) => _reads.value = broken;

  static const Size phoneSize = Size(393, 851);
  static const Size smallPhone = Size(320, 568);

  /// Pinned "now". The seeded notebook's dates are relative to it.
  static final DateTime now = DateTime(2026, 12, 9, 11, 30);

  static Future<NotesHarness> pump(
    WidgetTester tester, {
    String route = Routes.notes,
    List<HeldNote>? seed,
    List<HeldFolder>? folders,
    MockNotesScenario scenario = MockNotesScenario.normal,
    bool brokenReads = false,
    InMemoryKeyValueStore? store,
    RecordingNotifier? phone,
    Size size = phoneSize,
    Locale? locale,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final transactions = MockTransactionRepository(
      now: () => now,
      delay: Duration.zero,
    );
    final reports = MockReportRepository(
      transactions: transactions,
      now: () => now,
      delay: Duration.zero,
    );
    final budgets = MockBudgetRepository(
      reports: reports,
      now: () => now,
      delay: Duration.zero,
    );
    final savings = MockSavingsRepository(now: () => now, delay: Duration.zero);

    final strings = lookupAppStrings(locale ?? const Locale('en'));

    final reads = _Flag(brokenReads);
    final notes = MockNotesRepository(
      now: () => now,
      strings: strings,
      scenario: scenario,
      delay: Duration.zero,
      notes: seed,
      folders: folders,
      // Review controls' switch (Stage 23): the mock asks this at
      // the moment of a read, so a test flips a flag rather than
      // swapping a scenario in — and can flip it part way through.
      readsFail: () => reads.value,
    );

    final keyValues = store ?? InMemoryKeyValueStore();
    final recorder = phone ?? RecordingNotifier();

    final container = ProviderContainer(
      overrides: [
        notificationRepositoryProvider.overrideWithValue(quietInbox()),
        clockProvider.overrideWithValue(() => now),
        if (locale != null)
          appLanguageProvider.overrideWithValue(
            AppLanguage.forLocale(locale) ?? AppLanguage.initial,
          ),
        keyValueStoreProvider.overrideWithValue(keyValues),
        deviceNotifierProvider.overrideWithValue(recorder),
        authRepositoryProvider.overrideWithValue(
          MockAuthRepository(delay: Duration.zero),
        ),
        authControllerProvider.overrideWith(_SignedInAuthController.new),
        transactionRepositoryProvider.overrideWithValue(transactions),
        reportRepositoryProvider.overrideWithValue(reports),
        budgetRepositoryProvider.overrideWithValue(budgets),
        savingsRepositoryProvider.overrideWithValue(savings),
        dashboardRepositoryProvider.overrideWithValue(
          MockDashboardRepository(
            reports: reports,
            transactions: transactions,
            budgets: budgets,
            savings: savings,
            now: () => now,
            delay: Duration.zero,
          ),
        ),
        notesRepositoryProvider.overrideWithValue(notes),
        walletRepositoryProvider.overrideWithValue(
          MockWalletRepository(
            now: () => now,
            strings: strings,
            delay: Duration.zero,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    container.read(onboardingControllerProvider.notifier).complete();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const LifePilotApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Whatever the dashboard threw while booting is its own business —
    // the wallet harness explains why this is kept rather than left
    // pending.
    tester.takeException();

    if (route != Routes.home) {
      container.read(routerProvider).go(route);
      await tester.pumpAndSettle();
    }

    return NotesHarness._(container, notes, keyValues, recorder, reads);
  }

  static Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      240,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
  }
}

/// One note, with only the parts a test cares about spelled out.
HeldNote note({
  String id = '1',
  String title = 'Bridge meeting',
  String body = 'Payroll was discussed.',
  String? folderId,
  List<String>? tags,
  DateTime? remindAt,
  DateTime? remindedAt,
  String draftTitle = '',
  String draftBody = '',
  DateTime? draftSavedAt,
  DateTime? updatedAt,
  DateTime? deletedAt,
}) => HeldNote(
  id: id,
  title: title,
  body: body,
  folderId: folderId,
  tags: tags,
  remindAt: remindAt,
  remindedAt: remindedAt,
  draftTitle: draftTitle,
  draftBody: draftBody,
  draftSavedAt: draftSavedAt,
  updatedAt: updatedAt ?? NotesHarness.now,
  deletedAt: deletedAt,
);

HeldFolder folder({
  String id = '1',
  String name = 'Work',
  String? parentId,
}) => HeldFolder(id: id, name: name, parentId: parentId);

class _SignedInAuthController extends AuthController {
  @override
  AuthState build() => const AuthAuthenticated(MockAuthRepository.demoUser);
}

/// One mutable bool, so a closure handed to a mock can be changed after
/// the mock was built. The alternative is rebuilding the repository,
/// which throws away the notebook the test is looking at.
class _Flag {
  _Flag(this.value);

  bool value;
}
