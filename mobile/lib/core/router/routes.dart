/// Every route path in the app, in one place.
///
/// String literals scattered across screens drift: one gets renamed, a
/// `context.go` elsewhere keeps the old spelling, and the failure is a blank
/// screen at runtime rather than a compile error. Constants make a rename a
/// single edit.
abstract final class Routes {
  /// Sign-in. The entry point for anyone without a session.
  static const String welcome = '/welcome';

  /// Step 1 — name, email, optional phone.
  static const String onboardingProfile = '/onboarding/profile';

  /// Step 2 — country, currency, language.
  static const String onboardingPreferences = '/onboarding/preferences';

  /// Step 3 — confirmation before entering the app.
  static const String onboardingComplete = '/onboarding/complete';

  /// Prefix guard for the whole onboarding section.
  static const String onboardingPrefix = '/onboarding';

  // --------------------------------------------------- the app's five tabs
  //
  // Each is a branch of the navigation shell, so switching tabs preserves
  // where the user was in the one they left.

  /// Tab 1 — the dashboard.
  static const String home = '/home';

  /// Tab 2 — full transaction history. Placeholder until Phase 05.
  static const String transactions = '/transactions';

  /// Tab 3 — budgets.
  static const String budgets = '/budgets';

  /// Tab 4 — savings goals.
  static const String goals = '/goals';

  /// Tab 5 — the assistant.
  static const String assistant = '/assistant';

  /// Everything asked before. Full screen over the shell: a list of
  /// conversations wants the width to say what each one was about.
  static const String assistantHistory = '/assistant/history';

  // ------------------------------------------------- pushed over the shell
  //
  // These cover the bottom bar rather than living beside it: they are
  // errands, not destinations, and a user finishing one expects to land back
  // where they started.

  /// Profile and settings, reached from the dashboard header.
  static const String settings = '/settings';

  /// The settings hub's own screens. Each is pushed over the hub rather
  /// than nested inside it: a settings screen that scrolls for a minute
  /// is one nobody finds anything in.
  static const String settingsProfile = '/settings/profile';
  static const String settingsPreferences = '/settings/preferences';
  static const String settingsNotifications = '/settings/notifications';

  /// Everything the app has told you. Pushed over whatever you were
  /// doing, because reading a notice is an interruption you chose.
  static const String notifications = '/notifications';
  static const String settingsPrivacy = '/settings/privacy';
  static const String settingsSubscription = '/settings/subscription';
  static const String settingsHelp = '/settings/help';

  /// Recording a transaction. Full screen, over the shell: the form wants
  /// the whole display and a keyboard, and a bottom bar underneath it is
  /// just somewhere to lose a tap.
  static const String transactionNew = '/transactions/new';

  /// `?type=income` or `?type=expense` preselects the side of the ledger,
  /// so the dashboard's two quick actions land on a form that already
  /// knows which one the user pressed.
  static String transactionNewOfType(String type) =>
      '$transactionNew?type=$type';

  /// Editing an existing one. `:id` is the transaction's reference.
  static const String transactionEditPattern = '/transactions/:id/edit';

  static String transactionEdit(String id) => '/transactions/$id/edit';

  /// Creating a budget. Full screen over the shell, like the transaction
  /// form: it wants the display and a keyboard.
  static const String budgetNew = '/budgets/new';

  /// `?kind=overall` preselects the type, so "Set a monthly budget" lands
  /// on a form that already knows what was pressed.
  static String budgetNewOfKind(String kind) => '$budgetNew?kind=$kind';

  static const String budgetEditPattern = '/budgets/:id/edit';

  static String budgetEdit(String id) => '/budgets/$id/edit';

  /// Creating a goal. Full screen over the shell, like the other forms:
  /// it wants the display and a keyboard.
  static const String goalNew = '/goals/new';

  /// One goal, with its history. Declared after [goalNew] in the router,
  /// because `/goals/new` would otherwise match `:id` and open a detail
  /// screen for a goal called "new".
  static const String goalDetailPattern = '/goals/:id';

  static String goalDetail(String id) => '/goals/$id';

  static const String goalEditPattern = '/goals/:id/edit';

  static String goalEdit(String id) => '/goals/$id/edit';

  /// Money in, and money back out. Two paths rather than a query
  /// parameter: they are different actions with different rules, and a
  /// link that reads `/withdraw` cannot be mistaken for the other one.
  static const String goalContributePattern = '/goals/:id/add';

  static String goalContribute(String id) => '/goals/$id/add';

  static const String goalWithdrawPattern = '/goals/:id/withdraw';

  static String goalWithdraw(String id) => '/goals/$id/withdraw';

  /// Reports and analytics. Reached from the dashboard and from the
  /// transactions screen, not given a sixth tab — five is the bar's
  /// limit, and reports are somewhere you visit rather than work.
  static const String reports = '/reports';
  static const String reportsAnnual = '/reports/annual';
  static const String reportsCompare = '/reports/compare';

  /// Speaking a transaction instead of typing it.
  ///
  /// No microphone is opened in this phase: the screen runs the flow
  /// against a mock speech service, and the transaction it produces is
  /// still confirmed by the user on the way out.
  static const String addVoice = '/add/voice';

  // ----------------------------------------------------------- My Wallet
  //
  // Pushed over the shell for now. The Organize tab that will hold these
  // properly is decision D69 and arrives with Stage 12; until then the
  // entry point is one button in the dashboard header, which is additive
  // and removable rather than a rearrangement of navigation nobody has
  // approved yet.

  /// Every document the account holds.
  static const String documents = '/documents';

  /// A new one. Declared before the detail pattern in the router, because
  /// `/documents/new` would otherwise match `:id`.
  static const String documentNew = '/documents/new';

  static const String documentDetailPattern = '/documents/:id';

  static String documentDetail(String id) => '/documents/$id';

  static const String documentEditPattern = '/documents/:id/edit';

  static String documentEdit(String id) => '/documents/$id/edit';

  /// One scan, full screen.
  static const String documentFilePattern = '/documents/:id/files/:fileId';

  static String documentFile(String id, String fileId) =>
      '/documents/$id/files/$fileId';

  // ------------------------------------------------------------- Notepad
  //
  // Phase 2 Stage 7. Reached through the Organize hub below, which is the
  // shape the tab in D69 will take.

  /// Every note the account holds.
  static const String notes = '/notes';

  /// A new one. Declared before the editor pattern in the router, because
  /// `/notes/new` would otherwise match `:id`.
  static const String noteNew = '/notes/new';

  static const String noteEditorPattern = '/notes/:id';

  static String noteEditor(String id) => '/notes/$id';

  /// The folder tree, which is a screen rather than a sheet because
  /// moving and renaming need room.
  static const String folders = '/folders';

  // ------------------------------------------- Smart Meeting Recorder
  //
  // Phase 2 Stage 11. Reached through the Organize hub below, like the
  // other two modules.

  /// Every meeting the account has recorded.
  static const String recordings = '/recordings';

  /// The recorder itself. Declared before the detail pattern in the
  /// router, because `/recordings/new` would otherwise match `:id` — and
  /// it is `new` rather than `record` for the same reason the endpoint is
  /// a register and not a start: nothing in this product has a path whose
  /// name promises to begin recording.
  static const String recorder = '/recordings/new';

  static const String recordingDetailPattern = '/recordings/:id';

  static String recordingDetail(String id) => '/recordings/$id';

  /// What was said, editable.
  static const String transcriptPattern = '/recordings/:id/transcript';

  static String transcript(String id) => '/recordings/$id/transcript';

  /// What was decided, reviewable.
  static const String minutesPattern = '/recordings/:id/minutes';

  static String minutes(String id) => '/recordings/$id/minutes';

  /// Where the modules that are not about money live.
  ///
  /// One screen with two rows now, and the **Organize tab** in Stage 12
  /// (decision D69) — which is a router change rather than new UI,
  /// because this is already the thing that tab holds.
  static const String organize = '/organize';

  /// The Phase 02 design system showcase.
  ///
  /// Kept reachable so the visual language stays reviewable now that it is no
  /// longer what `main.dart` launches. It sits outside the session guard
  /// because reviewing components should not require signing in.
  static const String showcase = '/showcase';
}
