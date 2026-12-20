import '../../transactions/domain/transaction.dart';

/// Somewhere a transaction can be posted, in a build with no server.
///
/// Release 2 Phase J, and the narrowest interface in this app on purpose.
///
/// ## Why it exists at all
///
/// With a server, posting is the server's: `services.post_transaction`
/// writes the entries and the app only reads balances afterwards. Without
/// one, two mocks each hold half the story — the transactions mock knows a
/// 120,000 expense happened, the position mock knows what an account
/// holds — and nothing joins them. A reviewer would then watch spending
/// rise on one screen while the account it came out of never moved, which
/// is the drift CLAUDE.md names: *a mock quietly disagreeing with the
/// server is worse than no mock*.
///
/// ## Why it is an interface and not a direct reference
///
/// `MockTransactionRepository` must not import `MockPositionRepository`.
/// One feature's mock reaching into another's concrete class is how the
/// wallet came to hold `StorageUsage` and the recorder had to ask the
/// wallet about its own uploads (risk R63). Three verbs are all the
/// transactions side needs, so three verbs is all it gets to know about.
///
/// ## What it is deliberately missing
///
/// There is no `setBalance` and no `postEntry`, for the reason
/// `PositionRepository` has neither: the only way a balance moves is a
/// named operation on a named record. These three are the named
/// operations a *transaction* implies, and nothing here can write a line
/// of its own.
abstract interface class PositionPostings {
  /// Write the entries this transaction implies. Idempotent.
  ///
  /// Does nothing for a transaction that names no account, one that is
  /// still a forecast, or one already standing in the books — the
  /// server's three reasons for posting nothing, kept the same here so
  /// the two cannot disagree about which rows are in the ledger.
  void post(Transaction transaction);

  /// Reverse whatever this transaction put in the books, keeping both.
  void unpost(String transactionId);

  /// Reverse what stood and post what the record now says.
  void repost(Transaction transaction);
}
