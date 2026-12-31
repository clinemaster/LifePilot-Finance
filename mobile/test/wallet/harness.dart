import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/app.dart';
import 'package:lifepilot_finance/core/l10n/app_language.dart';
import 'package:lifepilot_finance/core/l10n/locale_providers.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/core/router/app_router.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/core/storage/key_value_store.dart';
import 'package:lifepilot_finance/features/dashboard/data/mock_dashboard_repository.dart';
import 'package:lifepilot_finance/features/dashboard/presentation/providers/dashboard_providers.dart';
import 'package:lifepilot_finance/features/budgets/data/mock_budget_repository.dart';
import 'package:lifepilot_finance/features/budgets/presentation/providers/budget_providers.dart';
import 'package:lifepilot_finance/features/onboarding/data/mock_auth_repository.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/auth_providers.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/onboarding_providers.dart';
import 'package:lifepilot_finance/features/reports/data/mock_report_repository.dart';
import 'package:lifepilot_finance/features/reports/presentation/providers/report_providers.dart';
import 'package:lifepilot_finance/features/savings/data/mock_savings_repository.dart';
import 'package:lifepilot_finance/features/savings/presentation/providers/savings_providers.dart';
import 'package:lifepilot_finance/features/transactions/data/mock_transaction_repository.dart';
import 'package:lifepilot_finance/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:lifepilot_finance/features/wallet/data/fake_document_picker.dart';
import 'package:lifepilot_finance/features/wallet/data/fake_pdf_renderer.dart';
import 'package:lifepilot_finance/features/wallet/data/mock_wallet_repository.dart';
import 'package:lifepilot_finance/features/wallet/domain/document_file.dart';
import 'package:lifepilot_finance/features/wallet/presentation/providers/wallet_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../notifications/quiet_inbox.dart';
import '../core/device_seams.dart';

/// Boots the real app with My Wallet in front of it.
///
/// ## The camera is a seam, so these tests can exist at all
///
/// [FakeDocumentPicker] stands in `DocumentPicker`, which is what makes the
/// capture flow testable: no platform channel, no permission prompt, and
/// real JPEG bytes so the sniff in `PickedDocument` does its actual job on
/// the way through.
///
/// Everything else is wired as production wires it — the real router, the
/// real screens, the real upload queue over an in-memory key-value store —
/// and the mock repository plays the server, refusals included.
class WalletHarness {
  WalletHarness._(
    this.container,
    this.wallet,
    this.picker,
    this.pdf,
    this.store,
    this.bootException,
  );

  final ProviderContainer container;

  /// The live mock, so a test can assert on stored state rather than only
  /// on what happens to be painted.
  final MockWalletRepository wallet;

  final FakeDocumentPicker picker;

  /// The PDF stack, which is never the platform's. A widget test that
  /// rasterised a page would not merely reach a device: the future would
  /// never complete under its clock, so the viewer would sit in its loading
  /// state and `pumpAndSettle` would time out. See [FakePdfRenderer].
  final FakePdfRenderer pdf;

  final InMemoryKeyValueStore store;

  /// Whatever the app threw while booting, before this harness navigated.
  ///
  /// Taken and kept rather than left pending, so a wallet test asserts on
  /// its own screen. The dashboard renders first — it is the router's
  /// initial location — and at 2x text it has overflows of its own that
  /// predate this feature; `test/accessibility_test.dart` and the dashboard
  /// tests own those, and a wallet layout test failing on them would be
  /// reporting somebody else's bug under this feature's name.
  final Object? bootException;

  /// A phone, not the 800x600 default — which is wider and shorter than any
  /// Android device, and hides the overflow worth finding.
  static const Size phone = Size(393, 851);
  static const Size smallPhone = Size(320, 568);

  /// Pinned "now". The seeded wallet's dates are relative to it, so every
  /// expiry state in these tests is exact.
  static final DateTime now = DateTime(2026, 12, 9, 11, 30);

  static Future<WalletHarness> pump(
    WidgetTester tester, {
    String route = Routes.documents,
    List<HeldDocument>? seed,
    MockWalletScenario scenario = MockWalletScenario.normal,
    bool brokenReads = false,
    FakeDocumentPicker? picker,
    FakePdfRenderer? pdf,
    Duration readingTime = const Duration(milliseconds: 50),
    Size size = phone,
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

    final wallet = MockWalletRepository(
      now: () => now,
      strings: lookupAppStrings(locale ?? const Locale('en')),
      scenario: scenario,
      delay: Duration.zero,
      readingTime: readingTime,
      seed: seed,
      // Review controls' switch (Stage 23): the mock asks this at the
      // moment of a read, so a test flips a bool rather than swapping a
      // scenario in.
      readsFail: () => brokenReads,
    );

    final documentPicker = picker ?? FakeDocumentPicker();
    final pdfRenderer = pdf ?? FakePdfRenderer();
    final store = InMemoryKeyValueStore();

    final container = ProviderContainer(
      overrides: [
        notificationRepositoryProvider.overrideWithValue(quietInbox()),
        clockProvider.overrideWithValue(() => now),
        // The app's own language, not only the mock's: a Kiswahili test
        // that set one and not the other would be asserting on an English
        // screen with Kiswahili kind labels.
        if (locale != null)
          appLanguageProvider.overrideWithValue(
            AppLanguage.forLocale(locale) ?? AppLanguage.initial,
          ),
        keyValueStoreProvider.overrideWithValue(store),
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
        walletRepositoryProvider.overrideWithValue(wallet),
        ...deviceSeams(picker: documentPicker, pdf: pdfRenderer),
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

    final booting = tester.takeException();

    if (route != Routes.home) {
      container.read(routerProvider).go(route);
      await tester.pumpAndSettle();
    }

    return WalletHarness._(
      container,
      wallet,
      documentPicker,
      pdfRenderer,
      store,
      booting,
    );
  }

  /// Scrolls the list far enough to bring [finder] into view.
  ///
  /// **The list's own scrollable**, not `find.byType(Scrollable).last`,
  /// which is whatever the widget tree happens to end with. A single-line
  /// text field carries a scrollable of its own — 72 pixels tall, which
  /// never scrolls anywhere — and the day a field was added to the
  /// document form that is what `.last` began matching. The failure was
  /// `Bad state: No element` in a test three screens away from the
  /// change, which is a long way to walk back from a helper that had been
  /// guessing all along.
  static Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    final list = find.descendant(
      of: find.byType(ListView),
      matching: find.byType(Scrollable),
    );

    await tester.scrollUntilVisible(
      finder,
      240,
      scrollable: list.evaluate().isEmpty
          ? find.byType(Scrollable).first
          : list.first,
    );
    await tester.pumpAndSettle();
  }
}

/// One document, with only the parts a test cares about spelled out.
HeldDocument document({
  String id = '1',
  String kind = 'nida',
  String title = 'National ID',
  String number = '',
  String authority = 'NIDA',
  DateTime? expiresOn,
  int? remindDaysBefore,
  String notes = '',
  List<DocumentFile>? files,
  Map<String, String>? texts,
}) => HeldDocument(
  id: id,
  kind: kind,
  title: title,
  number: number,
  issuingAuthority: authority,
  expiresOn: expiresOn,
  remindDaysBefore: remindDaysBefore,
  notes: notes,
  files: files,
  texts: texts,
);

/// One stored scan.
DocumentFile scan({
  String id = 'f1',
  String contentType = 'image/jpeg',
  int byteSize = 842113,
  OcrState ocrState = OcrState.none,
  ScanSide side = ScanSide.unstated,
}) => DocumentFile(
  id: id,
  contentType: contentType,
  byteSize: byteSize,
  uploadState: FileUploadState.stored,
  ocrState: ocrState,
  side: side,
);

class _SignedInAuthController extends AuthController {
  @override
  AuthState build() => const AuthAuthenticated(MockAuthRepository.demoUser);
}
