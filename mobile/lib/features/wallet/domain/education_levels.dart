import '../../../core/l10n/strings.dart';

/// The level of education a certificate was awarded at, in the reader's
/// own language.
///
/// The same arrangement as [DocumentKindLabels] and for the same two
/// reasons: a build with no server still needs a picker rather than a
/// list of raw ids, and a level a **newer** server knows still needs a
/// word. The server's `education_level_label` wins when it sent one,
/// because the set lives in `backend/wallet/levels.py` and the server is
/// the authority on its own.
///
/// Unlike document kinds there is no endpoint serving these; the picker
/// is this list. `tests/test_api_documents.py` holds the two sides equal
/// — ids, order, and both languages — so the copy cannot drift.
///
/// Ordered by progression rather than by frequency, which is the
/// opposite of the kinds and right for the same reason that one is not: a
/// list of education levels out of order reads as a mistake.
abstract final class EducationLevels {
  const EducationLevels._();

  /// The label for [id], preferring the server's [fallback].
  ///
  /// Empty for an empty id, which is what *the owner did not say* looks
  /// like and is the ordinary state of almost every document.
  static String of(AppStrings strings, String id, {String? fallback}) {
    if (id.trim().isEmpty) return '';

    final sent = fallback?.trim();
    if (sent != null && sent.isNotEmpty) return sent;

    return known(strings, id) ?? _readable(id);
  }

  /// This build's own word for [id], or null for a level it does not know.
  static String? known(AppStrings strings, String id) =>
      switch (id.trim().toLowerCase()) {
        'primary' => strings.walletLevelPrimary,
        'secondary' => strings.walletLevelSecondary,
        'advanced' => strings.walletLevelAdvanced,
        'diploma' => strings.walletLevelDiploma,
        'bachelor' => strings.walletLevelBachelor,
        'masters' => strings.walletLevelMasters,
        'doctorate' => strings.walletLevelDoctorate,
        _ => null,
      };

  /// The ids, in the order somebody climbs them.
  static const List<String> ids = [
    'primary',
    'secondary',
    'advanced',
    'diploma',
    'bachelor',
    'masters',
    'doctorate',
  ];

  /// What an unset level is.
  ///
  /// Not a member of [ids]: *no level* is the ordinary state of almost
  /// every document, and a picker offering "None" as a level would be
  /// offering it on a passport. A form clears the field instead.
  static const String unset = '';

  static String _readable(String id) {
    final spaced = id.trim().replaceAll('_', ' ').replaceAll('-', ' ');
    if (spaced.isEmpty) return '';
    return '${spaced[0].toUpperCase()}${spaced.substring(1)}';
  }
}
