/// Taking your data with you, and leaving.
///
/// Strategy §7, built on the server in Phase 2 Stage 13 and reachable here
/// from Profile & settings → Security & privacy, which is where the two
/// controls have been sitting as honest placeholders since Stage 5.
///
/// ## Why this is its own small module and not part of onboarding
///
/// Onboarding owns the *draft* of a profile — the name and the currency
/// somebody chose before there was an account to put them on. These two
/// act on the account that exists, they are the most consequential
/// requests in the product, and they belong where somebody looks for them
/// rather than where the profile happens to be held.
library;

import 'activity.dart';
import 'storage_usage.dart';


/// A deletion that has been asked for and not yet carried out.
class DeletionRequest {
  const DeletionRequest({
    required this.requestedAt,
    this.purgeAfter,
    this.canCancel = true,
  });

  final DateTime requestedAt;

  /// When the account stops being recoverable. Null when the server has
  /// the sweep disabled, which means *no date has been set* rather than
  /// *never* — and the screen says so rather than inventing one.
  final DateTime? purgeAfter;

  final bool canCancel;
}

/// A copy of everything the account holds, ready to fetch.
class ExportCopy {
  const ExportCopy({
    required this.createdAt,
    required this.byteSize,
    required this.url,
    this.checksum = '',
    this.expiresInSeconds = 0,
  });

  final DateTime createdAt;
  final int byteSize;

  /// Signed and expiring, like every other way bytes leave the server.
  final String url;

  final String checksum;
  final int expiresInSeconds;
}

/// The refusal codes this module's screens act on.
///
/// The Stage 11 lesson, applied from the start: a client that told
/// *still being built* from *never asked for* by matching words in a
/// sentence would hold a second copy of the refusal catalogue, in two
/// languages. `tests/test_api_reference.py`'s sibling
/// `tests/test_data_rights.py` reads these names against `refusals.py`.
abstract final class AccountCode {
  /// The copy is still being built. Keep polling.
  static const String exportPending = 'account.export.pending';

  /// Nobody has asked for one. Offer to.
  static const String exportNone = 'account.export.none';

  /// The job failed. Asking again is worth something.
  static const String exportFailed = 'account.export.failed';

  /// The purge has begun. Nothing can be changed or cancelled.
  static const String deletionStarted = 'account.deletion.in_progress';

  static bool meansWaiting(String code) => code == exportPending;

  static bool meansNothingYet(String code) => code == exportNone;
}

/// Something the server would not do, with the code it said it by.
class AccountUnavailable implements Exception {
  const AccountUnavailable(this.message, {this.code = ''});

  /// Already in the reader's language — the server worded it.
  final String message;

  final String code;

  @override
  String toString() => message;
}

/// What the app can ask about the account it is signed in to.
///
/// Narrow on purpose: the profile itself is read elsewhere, and this is
/// the surface for the two rights that destroy or disclose everything.
/// The account's own facts: what it is owed, and what it is using.
///
/// Renamed from `AccountRepository` in Stage 27 (risk R63). It held
/// the two data rights and nothing else, which is why it was named for
/// them; the storage figure arrives on the same endpoint and belongs to
/// the same account, so the name had to widen or the figure had to stay
/// in the wrong module.
abstract class AccountRepository {
  /// Whether a deletion is pending, and until when. Null when none is.
  Future<DeletionRequest?> deletion();

  /// Ask to be deleted. Nothing is destroyed by this.
  Future<DeletionRequest> requestDeletion();

  /// Take it back. Idempotent, like the server's.
  Future<void> cancelDeletion();

  /// Ask for a copy of everything. Returns when the request is accepted,
  /// not when the copy is ready.
  Future<void> requestExport();

  /// The copy, if there is one.
  ///
  /// Throws [AccountUnavailable] with `exportPending` while it is being
  /// built and `exportNone` when nobody has asked — which are different
  /// screens, not different sentences.
  Future<ExportCopy> export();

  /// How much of the allowance is used, across **every** feature that
  /// stores bytes.
  ///
  /// On this repository and not the wallet's since Stage 27: the figure
  /// counts documents *and* recordings (server Stage 14), so reading it
  /// through `WalletRepository` meant the recorder had to reach into
  /// another feature to ask about its own uploads.
  Future<StorageUsage> usage();

  /// What has happened to this account, newest first.
  ///
  /// Stage 31. The server has answered this since Stage 13 and nothing
  /// asked: the only way the owner could read their own trail was to
  /// request a copy of all their data. `limit` is the server's, which
  /// defaults to fifty and caps at two hundred.
  Future<List<AccountEvent>> activity({int limit = 50});
}
