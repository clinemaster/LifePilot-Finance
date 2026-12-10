import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifepilot_finance/features/account/domain/storage_usage.dart';
import 'package:lifepilot_finance/features/account/presentation/providers/account_providers.dart';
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
import 'package:lifepilot_finance/features/meetings/data/fake_audio_player.dart';
import 'package:lifepilot_finance/features/meetings/data/fake_audio_recorder.dart';
import 'package:lifepilot_finance/features/meetings/data/mock_meetings_repository.dart';
import 'package:lifepilot_finance/features/meetings/domain/language_hint.dart';
import 'package:lifepilot_finance/features/meetings/domain/recording.dart';
import 'package:lifepilot_finance/features/meetings/presentation/providers/meetings_providers.dart';
import 'package:lifepilot_finance/features/notes/data/mock_notes_repository.dart';
import 'package:lifepilot_finance/features/notes/presentation/providers/notes_providers.dart';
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

/// Boots the real app with the Meeting Recorder in front of it.
///
/// ## The microphone is a fake, and that is the whole point
///
/// `FakeAudioRecorder` stands in `AudioRecorder`, which is what makes
/// *"a recording is visibly in progress at all times"* a thing a test can
/// assert: a widget test has no microphone and must never ask for one.
/// What is worth checking is the **decision** — that the indicator is on
/// screen whenever capture is live, that nothing started without a tap,
/// that a pause left the elapsed time alone — and all of it is observable
/// from the fake.
///
/// It is also the only way to reach the states that matter: a refused
/// permission, a recording that captured nothing, a platform that fails on
/// stop. None of those can be produced on a device on demand.
class MeetingsHarness {
  MeetingsHarness._(this.container, this.meetings, this.recorder, this.player);

  final ProviderContainer container;

  /// The live mock, so a test can assert on stored state rather than only
  /// on what happens to be painted.
  final MockMeetingsRepository meetings;

  /// The fake microphone, and the record of what was asked of it.
  final FakeAudioRecorder recorder;

  /// The fake player, and the record of every link it was handed.
  ///
  /// Stage 19. On the harness rather than built per test because the
  /// interesting assertions are about *what the screen asked it to do*:
  /// how many links it fetched, where it was told to seek.
  final FakeAudioPlayer player;

  static const Size phoneSize = Size(393, 851);
  static const Size smallPhone = Size(320, 568);

  /// Pinned "now". The seeded meetings are relative to it.
  static final DateTime now = DateTime(2026, 12, 9, 11, 30);

  static Future<MeetingsHarness> pump(
    WidgetTester tester, {
    String route = Routes.recordings,
    List<HeldRecording>? seed,
    MockMeetingsScenario scenario = MockMeetingsScenario.normal,
    /// How full the account's storage is, for the recorder's warning
    /// (Stage 27, risk R64). A fraction rather than bytes, because what
    /// the screen reads is `isNearlyFull` and `isFull` — both of which
    /// the server computes.
    double storageUsed = 0.1,
    FakeAudioRecorder? recorder,
    FakeAudioPlayer? player,
    Size size = phoneSize,
    double textScale = 1.0,
    Locale? locale,
  }) async {
    // **Boot comfortably, then apply the test's conditions.**
    //
    // Not an accommodation. The app's initial route is the dashboard, it
    // overflows at 1.3x text on a narrow phone (R54, and not this
    // module's), and a test binding holds **one** pending exception at a
    // time: the dashboard's first was drained below, its second only
    // printed, and its third — thrown while the navigation transition was
    // still relayouting it — surfaced later as though the meetings screen
    // had overflowed. Twenty-one cases of this sweep were failing for a
    // defect three screens away.
    //
    // Booting at a comfortable size and 1.0 text means every exception
    // the sweep sees afterwards was thrown by the screen it is sweeping.
    tester.view
      ..physicalSize = phoneSize
      ..devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 1.0;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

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

    final meetings = MockMeetingsRepository(
      now: () => now,
      strings: strings,
      scenario: scenario,
      delay: Duration.zero,
      recordings: seed,
    );
    final microphone = recorder ?? FakeAudioRecorder();
    final speaker = player ?? FakeAudioPlayer();

    final container = ProviderContainer(
      overrides: [
        notificationRepositoryProvider.overrideWithValue(quietInbox()),
        clockProvider.overrideWithValue(() => now),
        if (locale != null)
          appLanguageProvider.overrideWithValue(
            AppLanguage.forLocale(locale) ?? AppLanguage.initial,
          ),
        keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore()),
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
        notesRepositoryProvider.overrideWithValue(
          MockNotesRepository(
            now: () => now,
            strings: strings,
            delay: Duration.zero,
          ),
        ),
        walletRepositoryProvider.overrideWithValue(
          MockWalletRepository(
            now: () => now,
            strings: strings,
            delay: Duration.zero,
          ),
        ),
        meetingsRepositoryProvider.overrideWithValue(meetings),
        audioRecorderProvider.overrideWithValue(microphone),
        audioPlayerProvider.overrideWithValue(speaker),
        // The account's own meter, which the recorder screen now reads.
        storageUsageProvider.overrideWith(
          (ref) async => StorageUsage(
            usedBytes: (100 * 1024 * 1024 * storageUsed).round(),
            quotaBytes: 100 * 1024 * 1024,
            remainingBytes:
                100 * 1024 * 1024 - (100 * 1024 * 1024 * storageUsed).round(),
            portionUsed: storageUsed,
            documentCount: 1,
            fileCount: 1,
            recordingCount: 1,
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

    if (route != Routes.home) {
      container.read(routerProvider).go(route);
      await tester.pumpAndSettle();
    }

    // Whatever the dashboard threw on the way past is its own business —
    // the wallet harness explains why this is drained rather than left
    // pending. In a loop and after the navigation, because it throws more
    // than one and keeps throwing them during the transition.
    while (tester.takeException() != null) {}

    if (size != phoneSize || textScale != 1.0) {
      tester.view.physicalSize = size;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      await tester.pumpAndSettle();
    }

    return MeetingsHarness._(container, meetings, microphone, speaker);
  }

  /// Brings a row into view, dragging until it has been built and then
  /// scrolling it the rest of the way onto the screen.
  ///
  /// Hand-rolled rather than `scrollUntilVisible`, which cannot serve this
  /// module: several of its labels appear twice on one screen — a chip and
  /// a prompt both say *No speech found* — and that helper refuses a
  /// finder matching more than one widget with *"Too many elements"*,
  /// while `finder.first` throws *"No element"* on a row the lazy list
  /// has not built yet. Dragging until **anything** matches handles both,
  /// and does nothing at all when the row is already on screen.
  ///
  /// **Built is not the same as visible**, and that cost half a day. A
  /// lazy list builds a cache extent past the bottom of the viewport, so
  /// the drag loop stops on a row sitting at y=789 on a 780-tall phone:
  /// the finder matches, `tap` derives an offset outside the render tree,
  /// warns rather than fails, and the test goes on to fail somewhere else
  /// entirely. `ensureVisible` is the second half, and it is what makes
  /// this safe to tap after.
  static Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    final scrollable = _theListOnScreen(tester);

    // Down first, then **back up**, because a row can be above the fold
    // as easily as below it: reaching *Transcribe* on the meeting screen
    // scrolls the transcript card off the top, the lazy list disposes it,
    // and the *Read the transcript* that replaces it is then built
    // nowhere. Twenty-five drags each way crosses any screen in this
    // module twice.
    for (final step in const [Offset(0, -240), Offset(0, 240)]) {
      for (var attempt = 0; attempt < 25; attempt++) {
        if (finder.evaluate().isNotEmpty) break;
        await tester.drag(scrollable, step);
        await tester.pumpAndSettle();
      }
      if (finder.evaluate().isNotEmpty) break;
    }
    if (finder.evaluate().isNotEmpty) {
      await tester.ensureVisible(finder.first);
    }
    await tester.pumpAndSettle();
  }

  /// The biggest scroll view that scrolls **vertically**.
  ///
  /// `find.byType(Scrollable).last` is the obvious choice and is wrong
  /// here: a `TextField` contains an `EditableText`, an `EditableText`
  /// contains a `Scrollable` of its own, and the recorder screen has a
  /// title field — so the last scrollable in that tree is a one-line text
  /// box in the middle of the form. Every drag landed on it, nothing
  /// moved, and the row the test wanted was never built.
  ///
  /// Biggest-and-vertical finds the content list on every screen in this
  /// module without any of them having to be marked.
  static Finder _theListOnScreen(WidgetTester tester) {
    Scrollable? biggest;
    var area = -1.0;

    for (final one in tester.widgetList<Scrollable>(find.byType(Scrollable))) {
      final axis = one.axisDirection;
      if (axis != AxisDirection.down && axis != AxisDirection.up) continue;
      final box = tester.getRect(find.byWidget(one));
      final size = box.width * box.height;
      if (size > area) {
        area = size;
        biggest = one;
      }
    }

    return biggest == null
        ? find.byType(Scrollable).first
        : find.byWidget(biggest);
  }
}

/// One meeting, with only the parts a test cares about spelled out.
HeldRecording meeting({
  String id = '1',
  String title = 'Board meeting',
  DateTime? startedAt,
  int durationMs = 25 * 60 * 1000,
  LanguageHint hint = LanguageHint.mixed,
  bool stored = true,
  TranscriptionState state = TranscriptionState.none,
  List<(int, int, String, String)>? said,
  RecordingSource source = RecordingSource.device,
}) => HeldRecording(
  id: id,
  title: title,
  startedAt: startedAt ?? MeetingsHarness.now.subtract(const Duration(days: 1)),
  durationMs: durationMs,
  languageHint: hint,
  stored: stored,
  transcriptionState: state,
  said: said,
  source: source,
);

/// Signed in without a round trip, so a test lands on the screen it asked
/// for rather than on the welcome screen.
class _SignedInAuthController extends AuthController {
  @override
  AuthState build() => const AuthAuthenticated(MockAuthRepository.demoUser);
}
