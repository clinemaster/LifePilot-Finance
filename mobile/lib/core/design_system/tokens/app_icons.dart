import 'package:material_ui/material_ui.dart';

/// One icon family, named by meaning.
///
/// ## Why a map instead of using `Icons.*` directly
///
/// Two problems appear in every growing app. First, mixed families: someone
/// reaches for a filled icon on one screen and an outlined one on the next,
/// and the UI starts to look assembled rather than designed. Second, drift:
/// "add" is `Icons.add` here and `Icons.add_circle` there.
///
/// Both are solved by naming icons for what they *mean* in LifePilot and
/// resolving them in one place. Screens write `AppIcons.income`, not
/// `Icons.arrow_downward`.
///
/// **The family is Material Symbols Rounded (the `*_rounded` variants).**
/// Rounded matches the 12px corner radii of cards and buttons; the sharp and
/// filled families do not. Adding a non-rounded icon is a visual regression.
abstract final class AppIcons {
  const AppIcons._();

  // ------------------------------------------------------------ navigation
  static const IconData home = Icons.home_rounded;
  static const IconData transactions = Icons.receipt_long_rounded;
  static const IconData budgets = Icons.account_balance_wallet_rounded;
  static const IconData goals = Icons.flag_rounded;
  static const IconData insights = Icons.insights_rounded;

  /// The Finance tab (Stage 12, D69). Coins rather than the wallet or the
  /// receipt, both of which are already a section *inside* it — a tab
  /// wearing one of its own sections' icons tells somebody they are in
  /// the section when they are in the hub.
  static const IconData finance = Icons.payments_rounded;
  static const IconData settings = Icons.settings_rounded;
  static const IconData profile = Icons.person_rounded;

  /// The conversational helper. A sparkle rather than a robot or a speech
  /// bubble: the first says "something clever happens here", the other two
  /// promise either a machine or a chat transcript, and the feature is
  /// neither.
  static const IconData assistant = Icons.auto_awesome_rounded;

  /// Outlined, unlike its neighbours, because a filled bell reads as "you
  /// have unread items" even when the badge is absent.
  static const IconData notifications = Icons.notifications_none_rounded;

  /// Switching the theme, from the dashboard's own header.
  ///
  /// **Two icons, and each one names what the tap will do** rather than what
  /// is on screen now. A sun shown in the light theme is a statement about
  /// the present that reads to most people as a button that turns the lights
  /// up; a moon shown there is an offer. `DashboardHeader` picks between
  /// them from the brightness actually being rendered, which is also what
  /// it toggles against — see `ThemeModeController.toggle`.
  static const IconData themeToDark = Icons.dark_mode_rounded;
  static const IconData themeToLight = Icons.light_mode_rounded;

  /// Speaking an amount instead of typing it. Shares the money group's
  /// logic: the icon names the input method, not the device.
  static const IconData voice = Icons.mic_rounded;

  // ---------------------------------------------------------------- money
  // Direction is the meaning: money arriving points in, money leaving
  // points out. Arrows are used rather than +/- because they survive
  // translation and read instantly to a first-time user.
  static const IconData income = Icons.south_west_rounded;
  static const IconData expense = Icons.north_east_rounded;
  static const IconData savings = Icons.savings_rounded;
  static const IconData balance = Icons.account_balance_rounded;
  static const IconData transfer = Icons.swap_horiz_rounded;
  static const IconData currency = Icons.payments_rounded;

  // --------------------------------------------------------------- actions
  static const IconData add = Icons.add_rounded;
  static const IconData edit = Icons.edit_rounded;
  static const IconData delete = Icons.delete_outline_rounded;

  /// Release 2 Phase J. What one currency is worth in another — the two
  /// arrows, which is what every bureau's board and every banking app
  /// uses for this and is therefore the one a reader does not have to
  /// learn.
  static const IconData exchange = Icons.swap_horiz_rounded;
  static const IconData search = Icons.search_rounded;
  static const IconData filter = Icons.filter_list_rounded;
  static const IconData sort = Icons.swap_vert_rounded;
  static const IconData close = Icons.close_rounded;
  static const IconData back = Icons.arrow_back_rounded;
  static const IconData forward = Icons.arrow_forward_rounded;
  static const IconData more = Icons.more_horiz_rounded;
  static const IconData refresh = Icons.refresh_rounded;
  static const IconData share = Icons.ios_share_rounded;
  static const IconData download = Icons.download_rounded;
  static const IconData upload = Icons.upload_file_rounded;
  static const IconData calendar = Icons.calendar_today_rounded;
  static const IconData chevronDown = Icons.expand_more_rounded;

  /// The collapse half of [chevronDown].
  ///
  /// Added in Release 2 Phase K, where a statement's sections expand
  /// and collapse: a row that can be shut shows the way out, and
  /// rotating the other glyph in a screen would be a literal the
  /// design system is supposed to hold.
  static const IconData chevronUp = Icons.expand_less_rounded;
  static const IconData chevronRight = Icons.chevron_right_rounded;
  static const IconData check = Icons.check_rounded;
  static const IconData visible = Icons.visibility_rounded;
  static const IconData hidden = Icons.visibility_off_rounded;

  // ---------------------------------------------------------- settings
  // A settings hub is a column of icons, and a repeated icon tells a
  // reader scanning it that two unrelated rows are the same kind of
  // thing. Five section headings shared a glyph with the row directly
  // beneath them before these existed.
  static const IconData palette = Icons.palette_rounded;
  static const IconData language = Icons.language_rounded;
  static const IconData lock = Icons.lock_rounded;
  static const IconData help = Icons.help_rounded;

  /// Getting in touch. The help row is "help, contact and legal", and
  /// `info` had to go to About, which is the one place that glyph is
  /// genuinely the right one.
  static const IconData contact = Icons.mail_rounded;

  /// Leaving the account. Named for what it does rather than reused from
  /// `back`, and a token at all because the hub was reaching straight
  /// for `Icons.logout_rounded` — the exact drift this file exists to
  /// prevent.
  static const IconData signOut = Icons.logout_rounded;

  // ---------------------------------------------------------------- status
  // Each status icon ships beside a text label. An icon alone — like a
  // colour alone — is not an accessible way to state a status.
  static const IconData success = Icons.check_circle_rounded;
  static const IconData warning = Icons.warning_amber_rounded;
  static const IconData error = Icons.error_rounded;
  static const IconData info = Icons.info_rounded;
  static const IconData pending = Icons.schedule_rounded;

  /// What has already happened — an account's audit trail (Stage 31).
  /// Distinct from [pending], which is something that has not yet.
  static const IconData history = Icons.history_rounded;

  // -------------------------------------------------------------- spending
  // Everyday categories. Deliberately ordinary objects — a first-time user
  // should not have to decode a metaphor.
  static const IconData groceries = Icons.shopping_basket_rounded;
  static const IconData dining = Icons.restaurant_rounded;
  static const IconData transport = Icons.directions_bus_rounded;
  static const IconData fuel = Icons.local_gas_station_rounded;
  static const IconData housing = Icons.house_rounded;
  static const IconData utilities = Icons.bolt_rounded;
  static const IconData airtime = Icons.smartphone_rounded;
  static const IconData health = Icons.medical_services_rounded;
  static const IconData education = Icons.school_rounded;
  static const IconData family = Icons.family_restroom_rounded;
  static const IconData shopping = Icons.shopping_bag_rounded;
  static const IconData entertainment = Icons.movie_rounded;
  static const IconData subscriptions = Icons.autorenew_rounded;
  static const IconData insurance = Icons.shield_rounded;
  static const IconData loan = Icons.request_quote_rounded;
  static const IconData gift = Icons.card_giftcard_rounded;
  static const IconData travel = Icons.flight_rounded;
  static const IconData business = Icons.work_rounded;

  /// Paid work that is not a salary. Distinct from [business], which is a
  /// venture rather than a commission.
  static const IconData freelance = Icons.handyman_rounded;

  /// Returns on money put away, as opposed to money earned.
  static const IconData investment = Icons.trending_up_rounded;
  static const IconData cash = Icons.local_atm_rounded;
  static const IconData other = Icons.category_rounded;

  /// Category key to icon.
  ///
  /// Keys are lowercase and match the backend's free-text category names
  /// (see `docs/EXISTING_DATABASE_ASSESSMENT.md` — categories are strings,
  /// not a table). [other] is the fallback, so an unrecognised category still
  /// renders rather than throwing.
  static const Map<String, IconData> byCategory = {
    'groceries': groceries,
    'dining': dining,
    'transport': transport,
    'fuel': fuel,
    'housing': housing,
    'rent': housing,
    'utilities': utilities,
    'airtime': airtime,
    'data': airtime,
    'health': health,
    'education': education,
    'school fees': education,
    'family': family,
    'shopping': shopping,
    'entertainment': entertainment,
    'subscriptions': subscriptions,
    'insurance': insurance,
    'loan': loan,
    'gift': gift,
    'travel': travel,
    'business': business,
    'cash': cash,
    'salary': income,
    'income': income,
    // Entry categories, which name things in everyday words rather than by
    // the finer distinctions the icon set happens to draw.
    'food': dining,
    'bills': utilities,
    'freelance': freelance,
    'investment': investment,
    'savings': savings,
    'transfers': transfer,
    'uncategorized': other,
    'other': other,
    // Release 2 Phase E.
    'clothing': clothing,
    'internet': internet,
    'household': household,
    'religious': religious,
    'loans': loan,
    'taxes': taxes,
    'trade': trade,
    'commission': commission,
    'rental': rental,
    'agriculture': agriculture,
    'dividends': dividends,
    'pension': pension,
    'allowance': allowance,
    'refund': refund,
  };

  /// The icon for a category name, falling back to [other].
  static IconData forCategory(String category) =>
      byCategory[category.trim().toLowerCase()] ?? other;

  // ------------------------------------------------------------- documents
  //
  // Added for My Wallet. A screen needing an icon the system lacks adds it
  // here rather than reaching for `Icons.` inline, so the next screen
  // inherits the same one.

  static const IconData document = Icons.description_rounded;
  static const IconData documentScan = Icons.document_scanner_rounded;
  static const IconData camera = Icons.photo_camera_rounded;
  static const IconData gallery = Icons.photo_library_rounded;
  static const IconData file = Icons.attach_file_rounded;
  static const IconData pdf = Icons.picture_as_pdf_rounded;
  static const IconData link = Icons.link_rounded;
  static const IconData linkOff = Icons.link_off_rounded;
  static const IconData textRead = Icons.text_snippet_rounded;
  static const IconData copy = Icons.content_copy_rounded;
  static const IconData idCard = Icons.badge_rounded;
  static const IconData car = Icons.directions_car_rounded;
  static const IconData certificate = Icons.workspace_premium_rounded;

  // ---------------------------------------------------------------- notepad
  //
  // Added for Notepad in Stage 7.

  static const IconData note = Icons.sticky_note_2_rounded;
  static const IconData folder = Icons.folder_rounded;
  static const IconData folderOpen = Icons.folder_open_rounded;
  static const IconData tag = Icons.sell_rounded;
  static const IconData reminder = Icons.alarm_rounded;
  static const IconData bin = Icons.delete_sweep_rounded;
  static const IconData restore = Icons.restore_from_trash_rounded;
  static const IconData organize = Icons.grid_view_rounded;

  // --- the Smart Meeting Recorder (Phase 2 Stage 11) -------------------

  /// A meeting. Distinct from [voice], which is the microphone a
  /// *transaction* is dictated into — two features, two icons, so a row
  /// about a recorded meeting cannot be mistaken for one about spending.
  static const IconData meeting = Icons.groups_rounded;

  /// Start recording. A filled circle, which is what a record button has
  /// looked like since tape.
  static const IconData record = Icons.fiber_manual_record_rounded;

  static const IconData stop = Icons.stop_rounded;
  // ---------------------------------------------- the expanded taxonomy
  //
  // Release 2 Phase E. Declared as named constants and then mapped,
  // like every other category icon here — a raw `Icons.` in the map
  // would be the first one, and the next person would copy it.
  //
  // Several ids the expanded taxonomy introduced already had an icon:
  // `subscriptions`, `travel`, `insurance`, `family` and `utilities`
  // were named for the old nine-category list and mean the same
  // thing here, so they are reused rather than redeclared.

  static const IconData clothing = Icons.checkroom_rounded;
  static const IconData internet = Icons.wifi_rounded;
  static const IconData household = Icons.handyman_rounded;
  static const IconData religious = Icons.volunteer_activism_rounded;
  static const IconData loans = Icons.account_balance_rounded;

  // ---------------------------------------------- a financial position
  //
  // Release 2 Phase I. One per kind of account, asset and debt, so a list
  // of six reads at a glance rather than as six identical rows. `loan`,
  // `car`, `currency`, `goals` and `insights` already existed and are
  // reused — a second glyph for the same idea is how a hub ends up with
  // two icons meaning "savings".
  static const IconData bank = Icons.account_balance_rounded;
  static const IconData mobileMoney = Icons.smartphone_rounded;
  static const IconData land = Icons.landscape_rounded;
  static const IconData building = Icons.home_work_rounded;
  static const IconData equipment = Icons.handyman_rounded;
  static const IconData creditCard = Icons.credit_card_rounded;
  static const IconData netWorth = Icons.account_balance_wallet_rounded;
  static const IconData scales = Icons.balance_rounded;
  static const IconData taxes = Icons.gavel_rounded;
  static const IconData trade = Icons.storefront_rounded;
  static const IconData commission = Icons.emoji_events_rounded;
  static const IconData rental = Icons.home_work_rounded;
  static const IconData agriculture = Icons.agriculture_rounded;
  static const IconData dividends = Icons.percent_rounded;
  static const IconData pension = Icons.elderly_rounded;
  static const IconData allowance = Icons.redeem_rounded;
  static const IconData refund = Icons.undo_rounded;

  // ------------------------------------------------- repeating money
  //
  // Added for Release 2. A screen needing an icon the system lacks adds it
  // here rather than reaching for `Icons.` inline, so the next screen
  // inherits the same one.

  /// A schedule that repeats.
  static const IconData repeating = Icons.repeat_rounded;

  /// A transaction a schedule wrote that nobody has confirmed yet. A
  /// clock rather than a warning triangle: it is waiting, not wrong.
  static const IconData awaitingConfirmation = Icons.schedule_rounded;

  static const IconData pause = Icons.pause_rounded;
  static const IconData play = Icons.play_arrow_rounded;

  /// The transcript: what was said.
  static const IconData transcript = Icons.subject_rounded;

  /// The minutes: what was decided.
  static const IconData minutes = Icons.fact_check_rounded;

  // A minutes item of kind `risk` uses `warning`, which this file has
  // held since the budget chips needed one. Adding a second would have
  // been two names for one glyph.

  /// The icon for a document kind, falling back to [document].
  ///
  /// Keyed on the server's ids. A kind this build has never heard of gets
  /// the generic document icon rather than nothing, which is the same
  /// arrangement [forCategory] has for a category it does not know.
  static const Map<String, IconData> byDocumentKind = {
    'nida': idCard,
    'nssf': balance,
    'passport': travel,
    'driving_licence': car,
    'staff_id': business,
    'academic_certificate': education,
    'professional_certificate': certificate,
    'insurance': insurance,
    'other': document,
  };

  static IconData forDocumentKind(String kind) =>
      byDocumentKind[kind.trim().toLowerCase()] ?? document;
}
