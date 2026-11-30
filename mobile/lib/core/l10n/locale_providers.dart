import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/onboarding/presentation/providers/onboarding_providers.dart';
import 'app_language.dart';
import 'date_labels.dart';
import 'strings.dart';

/// Which language the app is currently written in.
///
/// ## Read from the profile, not held separately
///
/// The choice already lives in the user's profile, which is already
/// persisted and already sent to the server. A second copy here would
/// be a second thing to keep in step, and the one that drifted would be
/// the one on screen.
///
/// So this derives from the profile. Changing the language is a profile
/// edit, Riverpod rebuilds this, `MaterialApp` is handed a new locale
/// and every screen redraws in the new language — no restart, and
/// nothing to remember to save.
final appLanguageProvider = Provider<AppLanguage?>((ref) {
  final draft = ref.watch(onboardingControllerProvider).draft;
  return draft?.language;
});

/// The locale to render in, or null to let the device decide.
///
/// Null before anyone has chosen: a phone set to Kiswahili should open
/// the welcome screen in Kiswahili rather than greeting a Tanzanian
/// user in English and then asking them which language they read. Once
/// the profile has an answer, that answer wins over the device.
final localeProvider = Provider<Locale?>((ref) {
  return ref.watch(appLanguageProvider)?.asLocale;
});

/// The language in force right now, device fallback included.
///
/// For the places that need the answer rather than the override —
/// `Accept-Language`, a date format, a label that is chosen in Dart.
/// [localeProvider] stays null-when-unchosen because that is what
/// `MaterialApp` needs to mean "use the device".
final effectiveLanguageProvider = Provider<AppLanguage>(
  (ref) => ref.watch(appLanguageProvider) ?? ref.watch(deviceLanguageProvider),
);

/// What the phone itself is set to, ignoring the profile.
///
/// ## Why this exists separately
///
/// Sign-in happens before there is a profile to read a language from,
/// and the code that reports a sign-in failure sits *below* the profile:
/// `authRepository` → `onboarding` → `profile` → language → back to
/// `authRepository` is a cycle, and Riverpod says so. Reading the device
/// breaks it, and is the honest answer anyway — a sign-in error is read
/// by someone who has not yet told the app which language they read.
final deviceLanguageProvider = Provider<AppLanguage>((ref) {
  // The dispatcher directly, not through `WidgetsBinding.instance`: this
  // is read by code that a plain unit test exercises without a binding,
  // and the binding's getter throws there.
  for (final locale in ui.PlatformDispatcher.instance.locales) {
    final match = AppLanguage.forLocale(locale);
    if (match != null) return match;
  }
  return AppLanguage.initial;
});

/// The app's words, for code that has no `BuildContext`.
///
/// A repository that labels a date — "Today", "23 Nov" — needs the
/// language, and a repository has no context. The generated lookup is
/// synchronous, so this is simply the same table the widgets read,
/// reached a different way.
///
/// Widgets should still use `context.strings`: it rebuilds them when the
/// locale changes, which a provider read in a build method would not.
final appStringsProvider = Provider<AppStrings>(
  (ref) => lookupAppStrings(ref.watch(effectiveLanguageProvider).asLocale),
);

/// Date formatting for code outside the widget tree.
final dateLabelsProvider = Provider<DateLabels>(
  (ref) => DateLabels(ref.watch(appStringsProvider)),
);

/// The app's words in the phone's own language, for code that runs
/// before a profile exists. See [deviceLanguageProvider].
final deviceStringsProvider = Provider<AppStrings>(
  (ref) => lookupAppStrings(ref.watch(deviceLanguageProvider).asLocale),
);
