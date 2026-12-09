import '../../../core/l10n/strings.dart';

/// What a share link is, as its **owner** sees it.
///
/// The person opening a link sees one 404 for every way it can be dead,
/// because different answers would let somebody learn which tokens were once
/// real. The owner sees which of these it is, because they are entitled to
/// know which of their own links still works.
enum ShareState {
  active,
  expired,
  revoked,

  /// Opened as many times as it was allowed to be.
  exhausted;

  static ShareState parse(String? value) => switch (value) {
    'expired' => ShareState.expired,
    'revoked' => ShareState.revoked,
    'exhausted' => ShareState.exhausted,
    _ => ShareState.active,
  };

  bool get isActive => this == ShareState.active;

  String label(AppStrings strings) => switch (this) {
    ShareState.active => strings.walletShareActive,
    ShareState.expired => strings.walletShareExpired,
    ShareState.revoked => strings.walletShareRevoked,
    ShareState.exhausted => strings.walletShareExhausted,
  };
}

/// One link that lets somebody without an account see one document.
///
/// ## [token] is present exactly once
///
/// Only on the object returned by creating a share. The server stores a hash
/// and cannot produce the token again, so a listing never carries one — and
/// this class keeps it nullable rather than empty-stringed so a screen that
/// tries to show a token it does not have fails at the type rather than
/// rendering a blank.
///
/// Nothing stores it. A share sheet shows it, offers it to the system share
/// dialogue, and lets it go; keeping a copy would be the app re-creating the
/// thing the server deliberately threw away.
class DocumentShare {
  const DocumentShare({
    required this.id,
    required this.state,
    required this.expiresAt,
    required this.createdAt,
    this.token,
    this.path,
    this.maxViews,
    this.viewCount = 0,
    this.viewsLeft,
    this.revokedAt,
  });

  final String id;
  final ShareState state;
  final DateTime expiresAt;
  final DateTime createdAt;

  /// Present only on a freshly created share. See the class docstring.
  final String? token;

  /// The path to open, present alongside [token] and for the same moment.
  final String? path;

  /// Null means "as often as you like until it expires", which is the
  /// ordinary case.
  final int? maxViews;
  final int viewCount;
  final int? viewsLeft;

  final DateTime? revokedAt;

  bool get isActive => state.isActive;

  /// Whether this object is the one-and-only moment the token exists.
  bool get carriesToken => token != null && token!.isNotEmpty;

  /// Whether it has been opened at all, which is the thing an owner looks
  /// for first when they come back to a link they sent.
  bool get hasBeenOpened => viewCount > 0;

  /// The same link in a different state.
  ///
  /// [clearToken] rather than `token: null`: a named argument left out is
  /// indistinguishable from one passed as null, so "keep the token" and
  /// "the token is gone" would be the same call. Dropping it is the
  /// commoner intention and the one that matters, so it gets a name.
  DocumentShare copyWith({
    ShareState? state,
    DateTime? revokedAt,
    int? viewCount,
    int? viewsLeft,
    bool clearToken = false,
  }) => DocumentShare(
    id: id,
    state: state ?? this.state,
    expiresAt: expiresAt,
    createdAt: createdAt,
    token: clearToken ? null : token,
    path: clearToken ? null : path,
    maxViews: maxViews,
    viewCount: viewCount ?? this.viewCount,
    viewsLeft: viewsLeft ?? this.viewsLeft,
    revokedAt: revokedAt ?? this.revokedAt,
  );
}

/// How long a new link should last, as a person chooses it.
///
/// Offered as a few sensible spans rather than a number field: *an hour*,
/// *a day*, *a week* are the answers people actually want, and a text box
/// asking for hours invites the one value the server refuses.
///
/// The ceiling is the server's — a week — and these are inside it by
/// construction, so the picker cannot produce a refusal.
enum ShareDuration {
  anHour(1),
  aDay(24),
  threeDays(72),
  aWeek(168);

  const ShareDuration(this.hours);

  final int hours;

  String label(AppStrings strings) => switch (this) {
    ShareDuration.anHour => strings.walletShareForAnHour,
    ShareDuration.aDay => strings.walletShareForADay,
    ShareDuration.threeDays => strings.walletShareForThreeDays,
    ShareDuration.aWeek => strings.walletShareForAWeek,
  };
}
