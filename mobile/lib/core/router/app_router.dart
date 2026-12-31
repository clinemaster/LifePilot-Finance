import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/account/presentation/screens/activity_screen.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/budgets/domain/budget.dart';
import '../../features/budgets/domain/budget_draft.dart';
import '../../features/budgets/presentation/screens/budget_edit_screen.dart';
import '../../features/budgets/presentation/screens/budget_form_screen.dart';
import '../../features/budgets/presentation/screens/budgets_screen.dart';
import '../../features/assistant/presentation/screens/assistant_screen.dart';
import '../../features/assistant/presentation/screens/conversation_history_screen.dart';
import '../../features/notifications/presentation/screens/notification_inbox_screen.dart';
import '../../features/dashboard/presentation/screens/dashboard_screen.dart';
import '../../features/finance/presentation/screens/finance_screen.dart';
import '../../features/savings/domain/goal_movement.dart';
import '../../features/savings/presentation/screens/goal_detail_screen.dart';
import '../../features/statements/presentation/screens/comparative_statement_screen.dart';
import '../../features/statements/presentation/screens/income_statement_screen.dart';
import '../../features/statements/presentation/screens/position_statement_screen.dart';
import '../../features/statements/presentation/screens/saved_statements_screen.dart';
import '../../features/statements/presentation/screens/statements_screen.dart';
import '../../features/savings/presentation/screens/goal_edit_screen.dart';
import '../../features/savings/presentation/screens/goal_form_screen.dart';
import '../../features/savings/presentation/screens/goal_movement_screen.dart';
import '../../features/savings/presentation/screens/goals_screen.dart';
import '../../features/recurring/presentation/screens/recurring_detail_screen.dart';
import '../../features/recurring/presentation/screens/recurring_edit_screen.dart';
import '../../features/recurring/presentation/screens/recurring_form_screen.dart';
import '../../features/recurring/presentation/screens/recurring_screen.dart';
import '../../features/transactions/domain/transaction_draft.dart';
import '../../features/notes/presentation/screens/folders_screen.dart';
import '../../features/notes/presentation/screens/note_editor_screen.dart';
import '../../features/meetings/presentation/screens/minutes_screen.dart';
import '../../features/meetings/presentation/screens/live_transcription_screen.dart';
import '../../features/meetings/presentation/screens/recorder_screen.dart';
import '../../features/meetings/presentation/screens/recording_detail_screen.dart';
import '../../features/meetings/presentation/screens/recordings_screen.dart';
import '../../features/meetings/presentation/screens/transcript_screen.dart';
import '../../features/notes/presentation/screens/notes_screen.dart';
import '../../features/organize/presentation/screens/organize_screen.dart';
import '../../features/savings/domain/goal_draft.dart';
import '../../features/voice/presentation/screens/spoken_budget_screen.dart';
import '../../features/voice/presentation/screens/spoken_goal_screen.dart';
import '../../features/voice/presentation/screens/voice_entry_screen.dart';
import '../../features/wallet/presentation/screens/document_detail_screen.dart';
import '../../features/wallet/presentation/screens/document_file_screen.dart';
import '../../features/wallet/presentation/screens/scan_viewer_screen.dart';
import '../../features/position/presentation/screens/position_form_screen.dart';
import '../../features/position/presentation/screens/currency_exchange_screen.dart';
import '../../features/position/presentation/screens/position_checks.dart';
import '../../features/position/presentation/screens/position_lists.dart';
import '../../features/position/presentation/screens/position_screen.dart';
import '../../features/position/presentation/screens/position_setup_screen.dart';
import '../../features/wallet/presentation/screens/document_form_screen.dart';
import '../../features/wallet/presentation/screens/documents_screen.dart';
import '../../features/onboarding/presentation/providers/auth_providers.dart';
import '../../features/onboarding/presentation/providers/onboarding_providers.dart';
import '../../features/onboarding/presentation/screens/completion_screen.dart';
import '../../features/onboarding/presentation/screens/preferences_setup_screen.dart';
import '../../features/onboarding/presentation/screens/profile_setup_screen.dart';
import '../../features/onboarding/presentation/screens/welcome_screen.dart';
import '../../features/reports/presentation/screens/annual_report_screen.dart';
import '../../features/reports/presentation/screens/reports_screen.dart';
import '../../features/reports/presentation/screens/year_comparison_screen.dart';
import '../../features/settings/presentation/screens/help_screen.dart';
import '../../features/notifications/presentation/screens/notification_settings_screen.dart';
import '../../features/settings/presentation/screens/preferences_screen.dart';
import '../../features/settings/presentation/screens/profile_edit_screen.dart';
import '../../features/settings/presentation/screens/speech_screen.dart';
import '../../features/settings/presentation/screens/security_privacy_screen.dart';
import '../../features/settings/presentation/screens/subscription_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../../features/transactions/domain/transaction.dart';
import '../../features/transactions/presentation/screens/transaction_edit_screen.dart';
import '../../features/transactions/presentation/screens/transaction_form_screen.dart';
import '../../features/transactions/presentation/screens/categories_screen.dart';
import '../../features/transactions/presentation/screens/transactions_screen.dart';
import '../../features/shell/presentation/main_shell.dart';
import '../../showcase/design_system_showcase.dart';
import 'routes.dart';

/// The app's router, with the session guard that decides which section a
/// user belongs in.
///
/// ## Why the guard lives here and not in the screens
///
/// Several screens each calling `context.go` after checking their own
/// conditions is several places to get the rule wrong, and the bug it
/// produces — a user landing in onboarding with no draft, or back on
/// welcome while signed in — only shows up on a specific path through the
/// app. One `redirect` means the rule is stated once and applies to every
/// entry, including deep links and the back button.
///
/// ## Why the four tabs are a StatefulShellRoute
///
/// Each branch keeps its own navigation stack, so opening a document in
/// Organize, checking a budget in Finance and coming back leaves the
/// document open. A single shared Navigator cannot do that, and the
/// alternative — rebuilding each tab from its root on every switch —
/// loses scroll position and any half-finished work on the screen.
///
/// ## What Stage 12 moved, and what it deliberately did not
///
/// There were five tabs and all five were finance (decision **D69**).
/// Activity, Budgets and Goals are now **routes inside the Finance
/// branch**, and the Wallet, Notepad and Recorder lists are routes inside
/// the Organize branch. Every path is the path it always was: a branch
/// decides which stack a screen hangs in, not what it is called, so no
/// deep link, no bookmark and no `Routes` constant changed.
///
/// Only the **roots** moved in. Forms, editors, the recorder, a single
/// scan, the transcript and the minutes all stay over the shell, where
/// they were: they want the whole screen and a keyboard, and a bottom bar
/// under a form is somewhere to lose a tap. Keeping them out also keeps
/// the route order unchanged — `/documents/new` is still matched before
/// `/documents/:id`, in the same list, for the same reason.
final routerProvider = Provider<GoRouter>((ref) {
  // go_router needs a Listenable to know when to re-run the guard. Bridging
  // Riverpod to it with a counter is the smallest thing that works: the
  // value is never read, only its change.
  final refresh = ValueNotifier<int>(0);
  ref
    ..listen(authControllerProvider, (_, _) => refresh.value++)
    ..listen(onboardingControllerProvider, (_, _) => refresh.value++)
    ..onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: Routes.welcome,
    refreshListenable: refresh,
    redirect: (context, state) {
      // Read the controllers themselves, never a provider derived from
      // them. This guard runs synchronously from the listeners above, at a
      // point where a derived provider has been marked dirty but not yet
      // recomputed — so `currentUserProvider` would still report the
      // previous user and send a signed-out person back into the app.
      // The controllers are the values that just changed, so they are
      // current by definition.
      final signedIn = ref.read(authControllerProvider) is AuthAuthenticated;
      final onboarding = ref.read(onboardingControllerProvider);
      final location = state.matchedLocation;

      // The showcase is a review tool, not part of the product flow.
      if (location == Routes.showcase) return null;

      if (!signedIn) {
        return location == Routes.welcome ? null : Routes.welcome;
      }

      if (!onboarding.completed) {
        return location.startsWith(Routes.onboardingPrefix)
            ? null
            : Routes.onboardingProfile;
      }

      // Onboarding is done: welcome and the onboarding steps are behind
      // them. Everything else — the four tabs, settings, quick actions —
      // is theirs to navigate.
      return location.startsWith(Routes.onboardingPrefix) ||
              location == Routes.welcome
          ? Routes.home
          : null;
    },
    routes: [
      GoRoute(
        path: Routes.welcome,
        builder: (context, state) => const WelcomeScreen(),
      ),
      GoRoute(
        path: Routes.onboardingProfile,
        builder: (context, state) => const ProfileSetupScreen(),
      ),
      GoRoute(
        path: Routes.onboardingPreferences,
        builder: (context, state) => const PreferencesSetupScreen(),
      ),
      GoRoute(
        path: Routes.onboardingComplete,
        builder: (context, state) => const CompletionScreen(),
      ),

      // ------------------------------------------------- the app, in tabs
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            MainShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.home,
                builder: (context, state) => const DashboardScreen(),
              ),
            ],
          ),
          // Finance: the hub, and the three sections pushed inside it.
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.finance,
                builder: (context, state) => const FinanceScreen(),
              ),
              GoRoute(
                path: Routes.transactions,
                builder: (context, state) => const TransactionsScreen(),
              ),
              GoRoute(
                path: Routes.budgets,
                builder: (context, state) => const BudgetsScreen(),
              ),
              GoRoute(
                path: Routes.goals,
                builder: (context, state) => const GoalsScreen(),
              ),
              GoRoute(
                path: Routes.recurring,
                builder: (context, state) => const RecurringScreen(),
              ),
              // Release 2 Phase I. The hub and its three lists are
              // destinations and keep the bar; the forms, the setup flow
              // and the history are errands and cover it.
              GoRoute(
                path: Routes.position,
                builder: (context, state) => const PositionScreen(),
              ),
              GoRoute(
                path: Routes.positionAccounts,
                builder: (context, state) => const PositionAccountsScreen(),
              ),
              GoRoute(
                path: Routes.positionAssets,
                builder: (context, state) => const PositionAssetsScreen(),
              ),
              GoRoute(
                path: Routes.positionLiabilities,
                builder: (context, state) => const PositionLiabilitiesScreen(),
              ),
            ],
          ),
          // Organize: the hub, and one list per module. The lists are
          // destinations and keep the bar; everything opened from them is
          // an errand and covers it.
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.organize,
                builder: (context, state) => const OrganizeScreen(),
              ),
              GoRoute(
                path: Routes.documents,
                builder: (context, state) => const DocumentsScreen(),
              ),
              GoRoute(
                path: Routes.notes,
                builder: (context, state) => const NotesScreen(),
              ),
              GoRoute(
                path: Routes.recordings,
                builder: (context, state) => const RecordingsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.assistant,
                builder: (context, state) => const AssistantScreen(),
              ),
            ],
          ),
        ],
      ),

      // -------------------------------------------- pushed over the shell
      GoRoute(
        path: Routes.settings,
        builder: (context, state) => const SettingsScreen(),
      ),
      GoRoute(
        path: Routes.settingsProfile,
        builder: (context, state) => const ProfileEditScreen(),
      ),
      GoRoute(
        path: Routes.settingsPreferences,
        builder: (context, state) => const PreferencesScreen(),
      ),
      GoRoute(
        path: Routes.settingsNotifications,
        builder: (context, state) => const NotificationSettingsScreen(),
      ),
      GoRoute(
        path: Routes.settingsSpeech,
        builder: (context, state) => const SpeechScreen(),
      ),
      GoRoute(
        path: Routes.settingsPrivacy,
        builder: (context, state) => const SecurityPrivacyScreen(),
      ),
      GoRoute(
        path: Routes.settingsActivity,
        builder: (context, state) => const ActivityScreen(),
      ),
      GoRoute(
        path: Routes.settingsSubscription,
        builder: (context, state) => const SubscriptionScreen(),
      ),
      GoRoute(
        path: Routes.settingsHelp,
        builder: (context, state) => const HelpScreen(),
      ),
      // Over the shell, not inside the Activity branch: a form wants the
      // whole screen and a keyboard, and the bottom bar under it is only
      // somewhere to lose a tap.
      GoRoute(
        path: Routes.transactionNew,
        builder: (context, state) => TransactionFormScreen(
          initialType: switch (state.uri.queryParameters['type']) {
            'income' => TransactionType.income,
            'expense' => TransactionType.expense,
            _ => null,
          },
          // Set when the voice screen hands over what it understood. It
          // travels as `extra` rather than in the path: a draft is a
          // handful of fields, and a URL carrying an amount and a
          // category is one a user could bookmark into a half-filled
          // form.
          draft: state.extra is TransactionDraft
              ? state.extra! as TransactionDraft
              : null,
        ),
      ),
      GoRoute(
        path: Routes.transactionEditPattern,
        builder: (context, state) =>
            TransactionEditScreen(id: state.pathParameters['id']!),
      ),
      // Release 2 Phase E2. Over the shell: an errand, reached from the
      // finance hub and from a picker, and returned from.
      GoRoute(
        path: Routes.categories,
        builder: (context, state) => const CategoriesScreen(),
      ),

      // Release 2 Phase D. `/recurring/new` and `/recurring/:id/edit`
      // before `/recurring/:id`, or the last would match both and open a
      // detail screen for a schedule called "new".
      GoRoute(
        path: Routes.recurringNew,
        builder: (context, state) => const RecurringFormScreen(),
      ),
      GoRoute(
        path: Routes.recurringEditPattern,
        builder: (context, state) =>
            RecurringEditScreen(id: state.pathParameters['id']!),
      ),
      GoRoute(
        path: Routes.recurringDetailPattern,
        builder: (context, state) =>
            RecurringDetailScreen(id: state.pathParameters['id']!),
      ),
      GoRoute(
        path: Routes.budgetNew,
        builder: (context, state) => BudgetFormScreen(
          initialKind: switch (state.uri.queryParameters['kind']) {
            'overall' => BudgetKind.overall,
            'category' => BudgetKind.category,
            _ => null,
          },
          // Set when the spoken-budget screen hands over what it
          // understood, for the reason the transaction draft is `extra`.
          draft: state.extra is BudgetDraft
              ? state.extra! as BudgetDraft
              : null,
        ),
      ),
      GoRoute(
        path: Routes.budgetEditPattern,
        builder: (context, state) =>
            BudgetEditScreen(id: state.pathParameters['id']!),
      ),
      // Declared before the `:id` route below, which would otherwise
      // match `/goals/new` and open a detail screen for a goal called
      // "new".
      GoRoute(
        path: Routes.goalNew,
        builder: (context, state) => GoalFormScreen(
          draft: state.extra is GoalDraft ? state.extra! as GoalDraft : null,
        ),
      ),
      GoRoute(
        path: Routes.goalEditPattern,
        builder: (context, state) =>
            GoalEditScreen(id: state.pathParameters['id']!),
      ),
      GoRoute(
        path: Routes.goalContributePattern,
        builder: (context, state) => GoalMovementScreen(
          goalId: state.pathParameters['id']!,
          kind: MovementKind.contribution,
        ),
      ),
      GoRoute(
        path: Routes.goalWithdrawPattern,
        builder: (context, state) => GoalMovementScreen(
          goalId: state.pathParameters['id']!,
          kind: MovementKind.withdrawal,
        ),
      ),
      GoRoute(
        path: Routes.goalDetailPattern,
        builder: (context, state) =>
            GoalDetailScreen(id: state.pathParameters['id']!),
      ),
      GoRoute(
        path: Routes.assistantHistory,
        builder: (context, state) => const ConversationHistoryScreen(),
      ),
      GoRoute(
        path: Routes.notifications,
        builder: (context, state) => const NotificationInboxScreen(),
      ),
      GoRoute(
        path: Routes.reports,
        builder: (context, state) => const ReportsScreen(),
      ),
      GoRoute(
        path: Routes.reportsAnnual,
        builder: (context, state) => const AnnualReportScreen(),
      ),
      GoRoute(
        path: Routes.reportsCompare,
        builder: (context, state) => const YearComparisonScreen(),
      ),

      // Financial statements (Release 2 Phase K). `saved` is declared
      // before `saved/:id` for readability rather than for correctness --
      // the two differ in depth, so neither can shadow the other.
      GoRoute(
        path: Routes.statements,
        builder: (context, state) => const StatementsScreen(),
      ),
      GoRoute(
        path: Routes.statementsIncome,
        builder: (context, state) => const IncomeStatementScreen(),
      ),
      GoRoute(
        path: Routes.statementsPosition,
        builder: (context, state) => const PositionStatementScreen(),
      ),
      GoRoute(
        path: Routes.statementsComparative,
        builder: (context, state) => const ComparativeStatementScreen(),
      ),
      GoRoute(
        path: Routes.statementsSaved,
        builder: (context, state) => const SavedStatementsScreen(),
      ),
      GoRoute(
        path: Routes.statementsSavedDetailPattern,
        builder: (context, state) =>
            SavedStatementScreen(id: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: Routes.addVoice,
        builder: (context, state) => VoiceEntryScreen(
          // Read the same way the form reads it, because it is the same
          // query parameter and it now arrives here first: since Release
          // 2 Phase G the dashboard's two actions open the microphone and
          // the form is what they fall back to.
          initialType: switch (state.uri.queryParameters['type']) {
            'income' => TransactionType.income,
            'expense' => TransactionType.expense,
            _ => null,
          },
        ),
      ),
      // Declared after the transaction one, which is a different path
      // rather than a prefix of these — but kept together so the three
      // spoken-entry routes read as the one family they are.
      GoRoute(
        path: Routes.addVoiceBudget,
        builder: (context, state) => const SpokenBudgetScreen(),
      ),
      GoRoute(
        path: Routes.addVoiceGoal,
        builder: (context, state) => const SpokenGoalScreen(),
      ),

      // A financial position. The hub and the lists live in the Finance
      // branch above; these are the errands they lead to. Each `new`
      // comes before its `:id/edit` sibling for `/documents/new`'s
      // reason.
      GoRoute(
        path: Routes.positionSetup,
        builder: (context, state) => const PositionSetupScreen(),
      ),
      GoRoute(
        path: Routes.positionHistory,
        builder: (context, state) => const PositionHistoryScreen(),
      ),
      GoRoute(
        path: Routes.positionReconcile,
        builder: (context, state) => const PositionChecksScreen(),
      ),
      GoRoute(
        path: Routes.positionExchange,
        builder: (context, state) => const CurrencyExchangeScreen(),
      ),
      GoRoute(
        path: Routes.positionRates,
        builder: (context, state) => const ExchangeRatesScreen(),
      ),
      GoRoute(
        path: Routes.positionAccountNew,
        builder: (context, state) =>
            const PositionFormScreen(kind: PositionFormKind.account),
      ),
      GoRoute(
        path: Routes.positionAccountEditPattern,
        builder: (context, state) => PositionFormScreen(
          kind: PositionFormKind.account,
          recordId: state.pathParameters['id'],
        ),
      ),
      GoRoute(
        path: Routes.positionAssetNew,
        builder: (context, state) =>
            const PositionFormScreen(kind: PositionFormKind.asset),
      ),
      GoRoute(
        path: Routes.positionAssetEditPattern,
        builder: (context, state) => PositionFormScreen(
          kind: PositionFormKind.asset,
          recordId: state.pathParameters['id'],
        ),
      ),
      GoRoute(
        path: Routes.positionLiabilityNew,
        builder: (context, state) =>
            const PositionFormScreen(kind: PositionFormKind.liability),
      ),
      GoRoute(
        path: Routes.positionLiabilityEditPattern,
        builder: (context, state) => PositionFormScreen(
          kind: PositionFormKind.liability,
          recordId: state.pathParameters['id'],
        ),
      ),

      // My Wallet. The list lives in the Organize branch above; these
      // are the errands it leads to.
      GoRoute(
        path: Routes.documentNew,
        builder: (context, state) => const DocumentFormScreen(),
      ),
      GoRoute(
        path: Routes.documentEditPattern,
        builder: (context, state) =>
            DocumentFormScreen(documentId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: Routes.documentScansPattern,
        builder: (context, state) => ScanViewerScreen(
          documentId: state.pathParameters['id']!,
          // Absent means *open on the first*, which is what tapping Show on
          // the document itself means.
          startFileId: state.uri.queryParameters['file'],
        ),
      ),
      GoRoute(
        path: Routes.documentFilePattern,
        builder: (context, state) => DocumentFileScreen(
          documentId: state.pathParameters['id']!,
          fileId: state.pathParameters['fileId']!,
        ),
      ),
      // Last of the four, because `:id` would otherwise swallow `/new`.
      GoRoute(
        path: Routes.documentDetailPattern,
        builder: (context, state) =>
            DocumentDetailScreen(documentId: state.pathParameters['id']!),
      ),

      // Notepad. Same arrangement: the list is a destination, the
      // editor is an errand.
      GoRoute(
        path: Routes.noteNew,
        builder: (context, state) => const NoteEditorScreen(),
      ),
      GoRoute(
        path: Routes.folders,
        builder: (context, state) => const FoldersScreen(),
      ),
      // Last of the note paths, for the reason the document one is last.
      GoRoute(
        path: Routes.noteEditorPattern,
        builder: (context, state) =>
            NoteEditorScreen(noteId: state.pathParameters['id']!),
      ),

      // Module C, Phase 2 Stage 11. `recorder` before the detail
      // pattern, because `/recordings/new` would otherwise match `:id`.
      GoRoute(
        path: Routes.liveTranscription,
        builder: (context, state) => const LiveTranscriptionScreen(),
      ),
      GoRoute(
        path: Routes.recorder,
        builder: (context, state) => const RecorderScreen(),
      ),
      GoRoute(
        path: Routes.transcriptPattern,
        builder: (context, state) =>
            TranscriptScreen(recordingId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: Routes.minutesPattern,
        builder: (context, state) =>
            MinutesScreen(recordingId: state.pathParameters['id']!),
      ),
      // Last of the recording paths, for the reason the note one is last.
      GoRoute(
        path: Routes.recordingDetailPattern,
        builder: (context, state) =>
            RecordingDetailScreen(recordingId: state.pathParameters['id']!),
      ),

      GoRoute(
        path: Routes.showcase,
        builder: (context, state) => const ShowcaseHome(),
      ),
    ],
  );
});
