/// How much of the account's allowance is used.
///
/// Phase 2 Stage 27, closing risk **R63**. This lived in
/// `features/wallet/domain/wallet_repository.dart` and was reached
/// through `WalletRepository.usage()`, which was right while the wallet
/// was the only thing storing bytes and wrong from Stage 9 onwards.
///
/// The server learnt that in Stage 14: `quota.py` moved out of `wallet/`
/// into `lifepilot_api/` because an account could hold 150 GB of meetings
/// against a 100 MB allowance while `GET /account/` reported *2 MB of
/// 100 MB* (risk R51). The figure is the **account's**, it arrives under
/// `storage` on `GET /account/`, and the app is where that was still
/// modelled as a wallet concern.
///
/// ## Every figure here is the server's
///
/// Including [portionUsed]. A meter drawn from a fraction the app divided
/// itself would be a second copy of the quota rule, and the two would
/// disagree the first time a ticket was abandoned — Rule 1, on a figure
/// that is not money.
class StorageUsage {
  const StorageUsage({
    required this.usedBytes,
    required this.quotaBytes,
    required this.remainingBytes,
    required this.portionUsed,
    required this.documentCount,
    required this.fileCount,
    this.recordingCount = 0,
  });

  const StorageUsage.unknown()
    : usedBytes = 0,
      quotaBytes = 0,
      remainingBytes = 0,
      portionUsed = 0,
      documentCount = 0,
      fileCount = 0,
      recordingCount = 0;

  final int usedBytes;
  final int quotaBytes;
  final int remainingBytes;
  final double portionUsed;
  final int documentCount;
  final int fileCount;

  /// How many recordings are counted in [usedBytes].
  ///
  /// Sent by the server since Stage 14 and ignored by the app until now,
  /// which is the smaller half of R63: the meter said *documents* while
  /// the figure under it counted meetings too.
  final int recordingCount;

  bool get isKnown => quotaBytes > 0;

  /// Worth warning about. Four fifths, which is late enough not to nag and
  /// early enough to do something about before an upload is refused.
  bool get isNearlyFull => isKnown && portionUsed >= 0.8;

  bool get isFull => isKnown && remainingBytes <= 0;
}
