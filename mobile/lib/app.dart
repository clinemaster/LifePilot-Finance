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
import 'features/notifications/presentation/providers/notification_providers.dart';
import 'core/platform/forget.dart';

/// Which theme the app renders in.
///
/// [ThemeMode.system] is the default because a finance app is opened in
/// every lighting condition and the device already knows which the user
/// prefers. Settings will expose an override in a later phase; the
/// controller exists now so that screen has something to write to.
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

  void toggle() =>
      set(state == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark);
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
    }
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

    return MaterialApp.router(
      onGenerateTitle: (context) => context.strings.appTitle,
      debugShowCheckedModeBanner: false,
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
