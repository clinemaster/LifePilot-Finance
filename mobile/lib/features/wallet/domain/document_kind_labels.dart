import '../../../core/l10n/strings.dart';
import 'document.dart';

/// A document kind's name, in the reader's own language.
///
/// ## Why the app has these at all
///
/// It would be tidier if it did not. The set is a closed enum in server code
/// (`wallet/kinds.py`), it is localized there, and `GET /document-kinds/`
/// serves the label already translated — so an app holding a second copy is
/// a second place for the wording to drift.
///
/// Two things make the copy worth its cost, and they are the same two that
/// put `CategoryLabels` in `core/l10n/`:
///
/// 1. **The mock build has no server.** Without these, a reviewer running the
///    app with no backend sees a picker of raw ids, or an English picker on a
///    Kiswahili screen — which is the half-translated state the project's
///    localization tests exist to prevent.
/// 2. **A kind the server labels in a language this build does not speak**
///    still needs a word. The server's label is the fallback for a kind this
///    list has never heard of, which is how a newer server's tenth kind
///    arrives readable rather than blank.
///
/// ## Which wins
///
/// **The server's label, when it sent one.** That is the opposite of
/// `CategoryLabels`' rule and deliberately so: the category list ships in
/// both halves of this product and the app's wording is the newer one, while
/// the document kinds live only on the server, so the server is the
/// authority on its own set.
///
/// The drift this invites is prevented rather than tolerated:
/// `tests/test_api_documents.py` reads both ARB files and
/// `backend/wallet/kinds.py` and fails if a label differs in either
/// language, or if a kind exists on one side and not the other.
abstract final class DocumentKindLabels {
  const DocumentKindLabels._();

  /// The label for [id], preferring the server's [fallback].
  static String of(AppStrings strings, String id, {String? fallback}) {
    final sent = fallback?.trim();
    if (sent != null && sent.isNotEmpty) return sent;

    return known(strings, id) ?? _readable(id, strings);
  }

  /// This build's own word for [id], or null for a kind it does not know.
  static String? known(AppStrings strings, String id) =>
      switch (id.trim().toLowerCase()) {
        'nida' => strings.walletKindNida,
        'nssf' => strings.walletKindNssf,
        'passport' => strings.walletKindPassport,
        'driving_licence' => strings.walletKindDrivingLicence,
        'staff_id' => strings.walletKindStaffId,
        'academic_certificate' => strings.walletKindAcademicCertificate,
        'certificate_primary' => strings.walletKindCertificatePrimary,
        'certificate_secondary' => strings.walletKindCertificateSecondary,
        'certificate_advanced' => strings.walletKindCertificateAdvanced,
        'certificate_diploma' => strings.walletKindCertificateDiploma,
        'certificate_degree' => strings.walletKindCertificateDegree,
        'certificate_masters' => strings.walletKindCertificateMasters,
        'certificate_doctorate' => strings.walletKindCertificateDoctorate,
        'professional_certificate' => strings.walletKindProfessionalCertificate,
        'insurance' => strings.walletKindInsurance,
        'other' => strings.walletKindOther,
        _ => null,
      };

  /// Every kind this build knows, in the order a picker should show them.
  ///
  /// Used by the **mock** to play `GET /document-kinds/`. An API build never
  /// calls this: it serves whatever the server listed, including a kind added
  /// after this release.
  static List<DocumentKind> all(AppStrings strings) => [
    for (final id in ids)
      DocumentKind(id: id, label: known(strings, id) ?? id),
  ];

  /// The kind every version of this product has, used where a form needs a
  /// fallback before the server has answered.
  static const String other = 'other';

  /// The ids, in picker order: the two almost everybody holds first, and
  /// `other` last because a list ending in "Other" reads as finished.
  static const List<String> ids = [
    'nida',
    'nssf',
    'passport',
    'driving_licence',
    'staff_id',
    'academic_certificate',
    'certificate_primary',
    'certificate_secondary',
    'certificate_advanced',
    'certificate_diploma',
    'certificate_degree',
    'certificate_masters',
    'certificate_doctorate',
    'professional_certificate',
    'insurance',
    'other',
  ];

  static String _readable(String id, AppStrings strings) {
    if (id.isEmpty) return strings.walletKindOther;
    final spaced = id.replaceAll('_', ' ').replaceAll('-', ' ');
    return '${spaced[0].toUpperCase()}${spaced.substring(1)}';
  }
}
