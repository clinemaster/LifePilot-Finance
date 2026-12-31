import 'dart:async';

import 'package:flutter/services.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/design_system/design_system.dart';
import 'core/l10n/app_language.dart';
import 'core/l10n/locale_providers.dart';
import 'core/l10n/strings.dart';
import 'core/storage/key_value_store.dart';
import 'core/router/app_router.dart';
import 'features/meetings/presentation/providers/meeting_uploads.dart';
import 'features/notifications/presentation/providers/notification_providers.dart';
import 'core/platform/forget.dart';

/// Which theme the app renders in.
///
/// [ThemeMode.system] is the default because a finance app is opened in
/// every lighting condition and the device already knows which the user
/// prefers. Two things write to it: Profile & settings, which offers all
/// three modes by name, and the dashboard's header, which offers the one
/// tap that covers almost every reason somebody reaches for this — see
/// [toggle], whose argument is the part worth reading.
class ThemeModeController extends Notifier<ThemeMode> {
  static const String _key = 'settings.themeMode';

  @override
  ThemeMode build() {
    final stored = ref.read(keyValueStoreProvider).getString(_key);
    return ThemeMode.values
            .where((mode) => mode.name == stored)
            .firstOrNull ??
        ThemeMode.system;
  }

  void set(ThemeMode mode) {
    state = mode;
    ref.read(keyValueStoreProvider).setString(_key, mode.name);
  }

  /// Away from the brightness on screen, whatever mode produced it.
  ///
  /// **The brightness is a parameter rather than something read off
  /// [state]**, and that is the whole of this method. [ThemeMode.system] is
  /// the default, so the common case is a phone that is *already dark*
  /// sitting in a mode that is neither: a toggle reasoning from its own
  /// state would answer `dark` there and change nothing visible, which reads
  /// as a button that does not work. Only the widget being painted knows
  /// which theme won, so it is the thing that says.
  ///
  /// Tapping leaves `system` behind for good, which is the honest cost of a
  /// one-tap switch and is why *Match system* stays in Profile & settings.
  void toggle(Brightness showing) =>
      set(showing == Brightness.dark ? ThemeMode.light : ThemeMode.dark);
}

final themeModeProvider = NotifierProvider<ThemeModeController, ThemeMode>(
  ThemeModeController.new,
);

/// Which colour the app's accent is.
///
/// Stored by name rather than by index, so reordering [AppAccent] cannot
/// quietly change somebody's setting to the colour that moved into their
/// old slot.
class AccentController extends Notifier<AppAccent> {
  static const String _key = 'settings.accent';

  @override
  AppAccent build() =>
      AppAccent.fromId(ref.read(keyValueStoreProvider).getString(_key));

  void set(AppAccent accent) {
    state = accent;
    ref.read(keyValueStoreProvider).setString(_key, accent.id);
  }
}

final accentProvider = NotifierProvider<AccentController, AppAccent>(
  AccentController.new,
);

/// Whether figures are covered.
///
/// Somebody checking their balance on a daladala is the case this is
/// for: one tap hides every amount on the dashboard without signing
/// out or closing the app.
///
/// **It is a presentation flag and nothing else.** Hiding does not
/// stop a figure being fetched, computed or stored — it is a curtain,
/// not a lock, and anybody who can open the app can lift it. Treating
/// it as a security control would be the mistake it invites, which is
/// why it is a sibling of the theme settings rather than anything near
/// `CredentialStore`.
///
/// Stored as a word rather than a flag for the reason the accent is
/// stored by name: `KeyValueStore` holds strings only, and a key that
/// reads `true` in a dump is easier to recognise than one that reads
/// `1`.
class AmountsHiddenController extends Notifier<bool> {
  static const String _key = 'settings.amountsHidden';

  @override
  bool build() =>
      ref.read(keyValueStoreProvider).getString(_key) == 'true';

  void set(bool hidden) {
    state = hidden;
    ref.read(keyValueStoreProvider).setString(_key, hidden ? 'true' : 'false');
  }

  void toggle() => set(!state);
}

final amountsHiddenProvider =
    NotifierProvider<AmountsHiddenController, bool>(
      AmountsHiddenController.new,
    );

/// The application root.
///
/// Deliberately thin: themes come from [AppTheme], routing from
/// [routerProvider], and this widget only wires them together. Anything that
/// grows here is usually something that belongs in a feature.
class LifePilotApp extends ConsumerStatefulWidget {
  const LifePilotApp({super.key});

  @override
  ConsumerState<LifePilotApp> createState() => _LifePilotAppState();
}

class _LifePilotAppState extends ConsumerState<LifePilotApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    pendingNotice.addListener(_openPendingNotice);
    // A notification tapped from the tray can be what launched the app,
    // and the platform will only say so if it is asked. The listener
    // above is what takes the answer somewhere.
    forget(
      ref.read(deviceNotifierProvider).deliverLaunchTap(),
      what: 'asking the tray what launched the app',
    );
    _checkForNotices();
    _openPendingNotice();
    _resumeUploads();
  }

  @override
  void dispose() {
    pendingNotice.removeListener(_openPendingNotice);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Opens whatever a tapped notification was about.
  ///
  /// After the frame, because a tap that launched the app arrives while
  /// the first build is still running and `go` needs a router that has
  /// finished being built.
  void _openPendingNotice() {
    final route = pendingNotice.take();
    if (route == null) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(routerProvider).go(route);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back to the app is the moment to find out whether anything
    // happened while it was away. There is no push, so this is the
    // only moment there is — and it is a cheap request that usually
    // finds nothing.
    if (state == AppLifecycleState.resumed) {
      _checkForNotices();
      _openPendingNotice();
      _sendWaitingMeetings();
    }
  }

  /// Picks up meetings that were waiting when the app last closed.
  ///
  /// Release 2 Phase P, §7. Here rather than on the recorder screen,
  /// because the whole point of a queue that survives a restart is that
  /// nobody has to open the screen it came from — and on a device with
  /// nothing waiting this reads an empty folder and stops.
  void _resumeUploads() {
    forget(
      ref.read(meetingUploadsProvider.notifier).restore(),
      what: 'picking up meetings that were waiting to be sent',
    );
  }

  /// Coming back to the app is the cheapest signal this product has that
  /// a connection may be back.
  ///
  /// There is no connectivity plugin, deliberately — one more device seam
  /// for a fact the next request answers anyway. What this does instead is
  /// **shorten the wait**: the backoff may be four minutes into a
  /// five-minute sleep when somebody walks back into coverage and opens
  /// the app, and a queue that waited out the rest of it would look
  /// broken.
  void _sendWaitingMeetings() {
    forget(
      ref.read(meetingUploadsProvider.notifier).pump(),
      what: 'sending meetings that were waiting',
    );
  }

  /// Asks the server what is newly true, quietly.
  ///
  /// Quietly on purpose: a notification check that cannot reach the
  /// server is not worth an error on a screen the user opened to look
  /// at their money.
  void _checkForNotices() {
    unawaited(ref.read(notificationsProvider.notifier).sync());
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The status bar sits directly above the app's own surface, so it
      // is painted from the app's palette rather than Android's. Without
      // this a grey band runs across the top of a near-white screen —
      // visible on every screen, and the first thing anyone sees.
      value: _overlayFor(ref.watch(themeModeProvider), context),
      child: _app(context),
    );
  }

  /// Light icons on a dark app, dark icons on a light one.
  SystemUiOverlayStyle _overlayFor(ThemeMode mode, BuildContext context) {
    final isDark = switch (mode) {
      ThemeMode.dark => true,
      ThemeMode.light => false,
      ThemeMode.system =>
        MediaQuery.platformBrightnessOf(context) == Brightness.dark,
    };

    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: isDark
          ? AppColors.darkBackground
          : AppColors.background,
      systemNavigationBarIconBrightness: isDark
          ? Brightness.light
          : Brightness.dark,
    );
  }

  Widget _app(BuildContext context) {
    final accent = ref.watch(accentProvider);
    final amountsHidden = ref.watch(amountsHiddenProvider);

    return MaterialApp.router(
      onGenerateTitle: (context) => context.strings.appTitle,
      debugShowCheckedModeBanner: false,
      // One of these at the root is what makes "Hide amounts" mean
      // every amount: `MoneyText` asks the tree rather than taking a
      // parameter, so a card added later is covered without its author
      // doing anything. See `ObscureAmounts`.
      builder: (context, child) =>
          ObscureAmounts(hidden: amountsHidden, child: child!),
      theme: AppTheme.light(accent: accent),
      darkTheme: AppTheme.dark(accent: accent),
      themeMode: ref.watch(themeModeProvider),

      // Null until the user has chosen, so a phone set to Kiswahili
      // opens in Kiswahili instead of greeting a Tanzanian user in
      // English and then asking which language they read. A choice in
      // the profile overrides the device from then on.
      locale: ref.watch(localeProvider),
      supportedLocales: AppLanguage.locales,
      localizationsDelegates: const [
        AppStrings.delegate,
        // Material's own words — the date picker's months, a dialog's
        // Cancel. Without these the app would be Kiswahili with
        // English dialogs, which is the half-translated state that
        // makes people distrust the rest.
        ...GlobalMaterialLocalizations.delegates,
      ],

      routerConfig: ref.watch(routerProvider),
    );
  }
}
