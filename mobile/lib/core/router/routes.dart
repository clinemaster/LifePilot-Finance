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

  // --------------------------------------------------- the app's four tabs
  //
  // Each is a branch of the navigation shell, so switching tabs preserves
  // where the user was in the one they left.
  //
  // **There were five, and all five were finance** (decision D69). Phase 2
  // added three modules that are not about money and the bar had no room
  // for them, so Activity, Budgets and Goals became sections of a Finance
  // tab and Organize took the place they left. Every path below is the
  // path it always was: a tab is where a screen hangs, not what it is
  // called, so no deep link and no bookmark changed.

  /// Tab 1 — the dashboard.
  static const String home = '/home';

  /// Tab 2 — the finance hub: activity, budgets, goals, reports.
  static const String finance = '/finance';

  /// Tab 3 — the modules that are not about money.
  ///
  /// Was reached from one button in the dashboard header until Stage 12,
  /// which is why that button is gone: a hub behind a header icon and a
  /// hub behind a tab are the same screen, and two ways in would have
  /// been two things to keep in step.
  static const String organize = '/organize';

  /// Tab 4 — the assistant.
  static const String assistant = '/assistant';

  // ------------------------------------------- inside the Finance branch
  //
  // Destinations rather than errands, so they keep the bottom bar and the
  // branch keeps its place when somebody switches tabs and comes back.
  // The cost D69 named and accepted: these three shared no stack before
  // and share one now, so *go to budgets, then back* lands on the finance
  // hub rather than on whatever tab you were in.

  /// Full transaction history.
  static const String transactions = '/transactions';

  /// Budgets.
  static const String budgets = '/budgets';

  /// Savings goals.
  static const String goals = '/goals';

  /// Repeating income and expenses.
  ///
  /// A branch root, so it keeps the bottom bar: a list of schedules is a
  /// destination somebody returns to, not an errand. The form and the
  /// detail below go over the shell, which is the rule
  /// `test/core/router_test.dart` holds — a form wants the whole screen
  /// and a keyboard.
  static const String recurring = '/recurring';

  /// Where somebody stands: what they own, what they owe, what that
  /// leaves.
  ///
  /// Release 2 Phase I. A **branch root** inside Finance, so it keeps the
  /// bottom bar: a position is a destination somebody returns to, not an
  /// errand they finish. The three lists keep the bar for the same
  /// reason; the forms, the setup flow and the history cover it.
  static const String position = '/position';

  static const String positionAccounts = '/position/accounts';
  static const String positionAssets = '/position/assets';
  static const String positionLiabilities = '/position/liabilities';

  /// The opening-balance setup, §7's four steps. An errand: somebody
  /// finishes it and lands back where they were.
  static const String positionSetup = '/position/setup';

  /// Every change, and when it took effect.
  static const String positionHistory = '/position/history';

  /// Release 2 Phase J. Both errands over the shell: checking the books
  /// reads the whole history and wants the screen, and a rate is a thing
  /// somebody records and comes back from.
  static const String positionReconcile = '/position/reconcile';
  static const String positionRates = '/position/rates';

  /// Changing one of somebody's own currencies for another.
  ///
  /// Release 2 Phase L, §10. An errand over the shell like the two above:
  /// somebody comes here to record one exchange and goes back to the hub.
  static const String positionExchange = '/position/exchange';

  /// The forms. Declared before their `:id` siblings in the router,
  /// because `/position/accounts/new` would otherwise match `:id` and
  /// open an account called "new" — the rule `/documents/new` settled.
  static const String positionAccountNew = '/position/accounts/new';
  static const String positionAccountEditPattern = '/position/accounts/:id/edit';

  static String positionAccountEdit(String id) => '/position/accounts/$id/edit';

  static const String positionAssetNew = '/position/assets/new';
  static const String positionAssetEditPattern = '/position/assets/:id/edit';

  static String positionAssetEdit(String id) => '/position/assets/$id/edit';

  static const String positionLiabilityNew = '/position/liabilities/new';
  static const String positionLiabilityEditPattern =
      '/position/liabilities/:id/edit';

  static String positionLiabilityEdit(String id) =>
      '/position/liabilities/$id/edit';

  /// The categories this account invented.
  ///
  /// Over the shell rather than a branch root (Release 2 Phase E2):
  /// somebody comes here to add a category or remove one and then returns
  /// to the form they were filling in, which is an errand and not a
  /// destination.
  static const String categories = '/categories';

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

  /// What LifePilot does with somebody's voice, and the model behind
  /// meeting transcription. Its own screen because a 69 MB download is a
  /// decision somebody makes rather than a setting they flip.
  static const String settingsSpeech = '/settings/speech';

  /// Everything the app has told you. Pushed over whatever you were
  /// doing, because reading a notice is an interruption you chose.
  static const String notifications = '/notifications';
  static const String settingsPrivacy = '/settings/privacy';

  /// What has happened to this account (Stage 31). Under privacy because
  /// that is where somebody goes with the question it answers.
  static const String settingsActivity = '/settings/activity';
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

  /// Setting up a repeating entry. Declared before [recurringDetailPattern]
  /// in the router, which would otherwise match `/recurring/new` and open
  /// a detail screen for a schedule called "new".
  static const String recurringNew = '/recurring/new';

  /// One schedule, with what it has written and the three things that can
  /// be done to it.
  static const String recurringDetailPattern = '/recurring/:id';

  static String recurringDetail(String id) => '/recurring/$id';

  static const String recurringEditPattern = '/recurring/:id/edit';

  static String recurringEdit(String id) => '/recurring/$id/edit';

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

  /// Reports and analytics. Reached from the dashboard, from the
  /// transactions screen, and since Stage 12 from the Finance hub, where
  /// it is the fourth section rather than a tab of its own — reports are
  /// somewhere you visit rather than work.
  static const String reports = '/reports';
  static const String reportsAnnual = '/reports/annual';
  static const String reportsCompare = '/reports/compare';

  /// Financial statements (Release 2 Phase K).
  ///
  /// **Over the shell**, every one of them, which is `/reports`'
  /// precedent and for the same reason: a statement is something somebody
  /// opens, reads and comes back from, and it wants the whole screen to
  /// be read on. That is the line `test/core/router_test.dart` holds — a
  /// branch holds destinations, errands cover the bar.
  ///
  /// `/statements` is the section §2 asks for and the dashboard §7 asks
  /// for, which are the same screen: the hub's own job is to answer *how
  /// am I doing*, and a separate *Trends* screen beside four links would
  /// have been two screens where one had nothing to say.
  static const String statements = '/statements';
  static const String statementsIncome = '/statements/income';
  static const String statementsPosition = '/statements/position';
  static const String statementsComparative = '/statements/comparative';

  /// The filing cabinet §9 asks for, and one kept copy.
  ///
  /// `saved` is a literal rather than a `:kind`, so the three statement
  /// paths above can never match it — the ordering trap `/documents/new`
  /// settled does not arise here, and that is deliberate rather than
  /// lucky.
  static const String statementsSaved = '/statements/saved';
  static const String statementsSavedDetailPattern = '/statements/saved/:id';

  static String statementsSavedDetail(String id) => '/statements/saved/$id';

  /// Speaking a transaction rather than typing it.
  ///
  /// Since Release 2 Phase G this is where *Add expense* and *Add income*
  /// land, which is what makes the product voice-first: the path a person
  /// takes by default opens a microphone, and `/transactions/new` is one
  /// tap away from it rather than the other way round. The path itself is
  /// unchanged, for the reason stated above the tabs -- a destination is
  /// not renamed because something else now points at it.
  static const String addVoice = '/add/voice';

  /// `?type=income` or `?type=expense` preselects the side of the ledger.
  ///
  /// It decides two things and deliberately not a third: which side a
  /// draft comes back on when the sentence did not say, and which side the
  /// keyboard fallback opens on. It does **not** override a side the
  /// sentence stated -- somebody who taps *Add expense* and then says "I
  /// received my salary" has said the more specific thing.
  static String addVoiceOfType(String type) => '$addVoice?type=$type';

  /// Saying a budget, and saying a goal. Errands over the shell like the
  /// transaction one above: each wants the whole screen and a keyboard,
  /// and each is reached from the form it is an alternative to.
  static const String addVoiceBudget = '/add/voice/budget';
  static const String addVoiceGoal = '/add/voice/goal';

  // ----------------------------------------------------------- My Wallet
  //
  // Inside the Organize branch since Stage 12, which is what D69 asked
  // for. The lists and the detail screens are destinations and keep the
  // bar; the forms and the one-scan viewer are errands and cover it.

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
  /// Somebody's own scans, full screen, pageable across both faces.
  ///
  /// Release 2 Phase R. An errand over the shell rather than a branch root:
  /// it wants the whole screen, the way the recorder and the transcript do.
  /// Declared **before** `:id/files/:fileId` for no ordering reason — the
  /// two cannot collide — and after `:id/edit` for the same reason.
  static const String documentScansPattern = '/documents/:id/scans';

  /// [fileId] opens on one particular scan, for somebody who tapped *Show*
  /// on a row rather than on the document. A query parameter rather than a
  /// path segment because it is a starting position and not a record: the
  /// screen is the document's scans either way.
  static String documentScans(String id, {String? fileId}) =>
      fileId == null || fileId.isEmpty
      ? '/documents/$id/scans'
      : '/documents/$id/scans?file=$fileId';

  static const String documentFilePattern = '/documents/:id/files/:fileId';

  static String documentFile(String id, String fileId) =>
      '/documents/$id/files/$fileId';

  // ------------------------------------------------------------- Notepad
  //
  // Phase 2 Stage 7, and in the Organize branch since Stage 12. The
  // editor is an errand: it wants the whole screen and a keyboard.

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
  // Phase 2 Stage 11, and in the Organize branch since Stage 12, like the
  // other two modules. The recorder, the transcript and the minutes are
  // errands over the shell — a bottom bar under a recording in progress
  // is somewhere to lose a tap.

  /// Every meeting the account has recorded.
  static const String recordings = '/recordings';

  /// The recorder itself. Declared before the detail pattern in the
  /// router, because `/recordings/new` would otherwise match `:id` — and
  /// it is `new` rather than `record` for the same reason the endpoint is
  /// a register and not a start: nothing in this product has a path whose
  /// name promises to begin recording.
  static const String recorder = '/recordings/new';

  /// Transcribing a meeting while it happens.
  ///
  /// Release 2 Phase N. Above `/recordings/:id` for the reason
  /// `/recordings/new` is: `:id` would otherwise match `live` and open a
  /// meeting that does not exist. An errand over the shell, like the
  /// recorder — a bottom bar under a meeting being recorded is a bar
  /// somebody taps by accident.
  static const String liveTranscription = '/recordings/live';

  static const String recordingDetailPattern = '/recordings/:id';

  static String recordingDetail(String id) => '/recordings/$id';

  /// What was said, editable.
  static const String transcriptPattern = '/recordings/:id/transcript';

  static String transcript(String id) => '/recordings/$id/transcript';

  /// What was decided, reviewable.
  static const String minutesPattern = '/recordings/:id/minutes';

  static String minutes(String id) => '/recordings/$id/minutes';

  /// The Phase 02 design system showcase.
  ///
  /// Kept reachable so the visual language stays reviewable now that it is no
  /// longer what `main.dart` launches. It sits outside the session guard
  /// because reviewing components should not require signing in.
  static const String showcase = '/showcase';
}
