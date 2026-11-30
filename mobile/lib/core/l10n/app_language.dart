import 'package:material_ui/material_ui.dart';

/// The languages the interface is written in.
///
/// ## Two, and both complete
///
/// English and Kiswahili, with every screen in both. A third language
/// is a translation file away, but a language that covers half the app
/// is worse than not offering it: a user who switches and then meets an
/// English error message has been told the app speaks their language
/// and found out it does not.
///
/// The [code] is what goes in the profile, in `Accept-Language` on every
/// request, and in [locale]. One spelling, everywhere.
enum AppLanguage {
  english(code: 'en', label: 'English', englishName: 'English'),
  swahili(code: 'sw', label: 'Kiswahili', englishName: 'Swahili');

  const AppLanguage({
    required this.code,
    required this.label,
    required this.englishName,
  });

  /// ISO 639-1.
  final String code;

  /// Written in the language itself, which is how a speaker finds their
  /// own language in a list they cannot otherwise read. Never
  /// translated — "Kiswahili" is "Kiswahili" on an English screen too.
  final String label;

  /// For somewhere that has to say which language this is in English,
  /// such as a log line or a support message.
  final String englishName;

  static const AppLanguage initial = AppLanguage.english;

  /// Reads a stored or requested code. Anything unrecognised falls back
  /// rather than throwing: a profile written by a later build that
  /// offers a third language must still open here.
  static AppLanguage fromCode(String? code) {
    final wanted = (code ?? '').trim().toLowerCase();
    for (final language in values) {
      if (language.code == wanted) return language;
    }
    return initial;
  }

  /// The closest match for a device locale, or null if neither language
  /// is it.
  ///
  /// Matched on the language subtag only. `sw_KE` and `sw_TZ` are the
  /// same interface; a country difference that mattered would be a
  /// different currency, which the profile asks about separately.
  static AppLanguage? forLocale(Locale locale) {
    for (final language in values) {
      if (language.code == locale.languageCode) return language;
    }
    return null;
  }

  /// Every locale the app can render, in the order Flutter should
  /// prefer them.
  static List<Locale> get locales => [
    for (final language in values) Locale(language.code),
  ];
}

/// A [Locale] for this language.
///
/// An extension rather than a field because `Locale` is not a constant
/// expression an enum can hold alongside its other values in a way that
/// stays readable.
extension AppLanguageLocale on AppLanguage {
  Locale get asLocale => Locale(code);
}
