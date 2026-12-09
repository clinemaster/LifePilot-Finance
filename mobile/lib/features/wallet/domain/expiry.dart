import '../../../core/l10n/strings.dart';

/// How a document stands against its expiry date.
///
/// ## The server decides which of these it is
///
/// Rule 1, generalised: *"a Dart file subtracting two dates to colour an
/// expiry badge is the same defect as one adding two `*Cents` values."* So
/// this enum is **parsed, never computed**. The window that decides
/// `expiringSoon` is per document and lives on the server, and a second copy
/// of that rule here would be a badge that disagrees with the notification
/// about the same licence.
///
/// What the app does with it is pick words and a colour, which is the whole
/// of its job.
enum ExpiryState {
  /// No expiry date. A birth certificate does not expire, and must not sort
  /// or colour as though it were overdue.
  unknown,

  /// Outside its reminder window.
  valid,

  /// Inside it — **including today**, because a card that expires today is
  /// valid today and still wants renewing.
  expiringSoon,

  /// The date has passed.
  expired;

  /// The server's spelling of each. Unknown values read as [unknown]
  /// rather than throwing: a newer server growing a fifth state should
  /// show a document plainly, not break the screen it is on.
  static ExpiryState parse(String? value) => switch (value) {
    'valid' => ExpiryState.valid,
    'expiring_soon' => ExpiryState.expiringSoon,
    'expired' => ExpiryState.expired,
    _ => ExpiryState.unknown,
  };

  bool get needsAttention =>
      this == ExpiryState.expiringSoon || this == ExpiryState.expired;

  /// The short word on a badge.
  String label(AppStrings strings) => switch (this) {
    ExpiryState.unknown => strings.walletExpiryNone,
    ExpiryState.valid => strings.walletExpiryValid,
    ExpiryState.expiringSoon => strings.walletExpirySoon,
    ExpiryState.expired => strings.walletExpiryExpired,
  };

  /// The sentence under a title: "Expires in 47 days", "Expired 30 days ago".
  ///
  /// [days] is `days_until_expiry` exactly as the server sent it — negative
  /// once the date has passed. Taking its magnitude for the words is
  /// presentation of a sign, the way `MoneyText` renders a negative amount
  /// as an outgoing one; the **number** is still the server's.
  String sentence(AppStrings strings, int? days) {
    if (days == null) return strings.walletExpiryNoDate;
    return switch (this) {
      ExpiryState.expired => strings.walletExpiredAgo(days.abs()),
      _ => strings.walletExpiresIn(days),
    };
  }
}
