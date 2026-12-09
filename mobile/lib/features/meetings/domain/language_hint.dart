import '../../../core/l10n/strings.dart';

/// Which language a meeting was held in — which is not which language the
/// app is in.
///
/// Four and not two, because real meetings in this market are held in
/// **both at once**. `mixed` is the ordinary case here and the hard one, and
/// it exists so that nobody has to pretend their meeting was one language.
///
/// ## It is a hint, and the transcript may disagree
///
/// This is what the owner says *before* the work starts.
/// `TranscriptSummary.language` is what the provider actually found, and the
/// two are allowed to differ — a transcript saying `sw` for a recording
/// hinted `en` is information, not an error.
///
/// ## The default is `unknown`, not `en`
///
/// Defaulting to English would make the common Kiswahili meeting the one
/// that needs configuring, in a product built for a market where that is
/// the wrong way round. Mirrors `meetings/languages.py`, and is held to it
/// by `tests/test_api_recordings.py`.
enum LanguageHint {
  english('en'),
  swahili('sw'),

  /// Both, switching within the meeting.
  mixed('mixed'),

  /// Nobody said. The provider works it out.
  unknown('unknown');

  const LanguageHint(this.wire);

  /// The server's name for it.
  final String wire;

  /// What a fresh recording gets.
  static const LanguageHint initial = LanguageHint.unknown;

  static LanguageHint fromWire(String? value) {
    final settled = (value ?? '').trim().toLowerCase();
    for (final hint in LanguageHint.values) {
      if (hint.wire == settled) return hint;
    }
    return LanguageHint.initial;
  }

  /// The order they are offered in.
  ///
  /// `mixed` first, deliberately. It is the most common honest answer here,
  /// and a list that opened with English would make the Kiswahili speaker
  /// scroll past it.
  static const List<LanguageHint> offered = [
    LanguageHint.mixed,
    LanguageHint.swahili,
    LanguageHint.english,
    LanguageHint.unknown,
  ];

  String label(AppStrings strings) => switch (this) {
    LanguageHint.english => strings.meetLanguageEnglish,
    LanguageHint.swahili => strings.meetLanguageSwahili,
    LanguageHint.mixed => strings.meetLanguageMixed,
    LanguageHint.unknown => strings.meetLanguageUnknown,
  };

  /// Why somebody would pick this one, for the row under the label.
  String why(AppStrings strings) => switch (this) {
    LanguageHint.english => strings.meetLanguageEnglishWhy,
    LanguageHint.swahili => strings.meetLanguageSwahiliWhy,
    LanguageHint.mixed => strings.meetLanguageMixedWhy,
    LanguageHint.unknown => strings.meetLanguageUnknownWhy,
  };
}

/// The language a transcript came back in, as a label.
///
/// Separate from [LanguageHint] because the server sends a bare ISO code
/// here — what the model found — and an unrecognised one has to read as
/// itself rather than as `unknown`. A provider that reports `fr` has
/// reported something true, and showing *"not recorded"* for it would be
/// the app hiding what it was told.
String foundLanguageLabel(AppStrings strings, String code) {
  final settled = code.trim().toLowerCase();
  if (settled.isEmpty) return strings.meetLanguageNotRecorded;
  return switch (settled) {
    'en' => strings.meetLanguageEnglish,
    'sw' => strings.meetLanguageSwahili,
    _ => settled.toUpperCase(),
  };
}
