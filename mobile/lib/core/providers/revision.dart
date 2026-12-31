import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A counter that changes when the ledger does, and at no other time.
///
/// ## The defect this exists to remove
///
/// Measured on 2026-12-28, opening the app and moving between Home and
/// Finance issued `budgets/summary/` six times, `savings-goals/summary/`
/// five and `dashboard/summary/` four — identical URLs, 12 of 19 requests
/// redundant. The cause was not a slow server (those endpoints answer in
/// 19-30 ms) but a **dependency cascade** between providers:
///
/// ```
/// transactionList ──watch──► budgetBoard ──watch──► dashboard
///                 └──────────watch─────────────────► dashboard
/// savingsBoard ─────────────watch─────────────────► dashboard
/// ```
///
/// Each `ref.watch` was written for a good reason, and each docstring said
/// so: *"recording an expense moves the bars rather than leaving a stale
/// picture"*. The intent is right. The mechanism over-fires, because
/// **`watch` on an `AsyncValue` re-runs on every state transition** — and a
/// refetch publishes `loading` and then `data`, which is two. So one
/// transaction refresh re-ran the budget board, whose own transition re-ran
/// the dashboard, whose fetch was then re-run again by its direct watch on
/// the list. Nothing was wrong with any one line; the arithmetic of them
/// together produced four to six fetches of the same URL.
///
/// ## What a revision is
///
/// An integer that write operations bump. A provider that needs to be right
/// *after a write* watches this instead of watching the other provider's
/// whole `AsyncValue`, which means it re-runs when something was actually
/// recorded and not when a sibling happened to reload.
///
/// This keeps the behaviour every one of those docstrings promised — record
/// an expense and the budget bars, the dashboard figures and the goal
/// previews all refresh — while removing the re-runs that no user action
/// asked for. It is §5's *selective invalidation* expressed as a dependency
/// rather than as a pile of `invalidate` calls at each call site, so a new
/// screen gets the same correctness by watching one thing.
///
/// ## Why one counter and not one per feature
///
/// Because the relationships are real: a transaction moves a budget, a
/// balance, a report and the dashboard at once, and a goal contribution
/// moves the dashboard's savings preview. Splitting this into several
/// counters would mean every writer deciding which of them to bump, which
/// is the bookkeeping this replaces. It is deliberately **not** a cache
/// key and carries no data — a reader that wakes on it still asks the
/// server, so the backend stays the authority on every figure (§12).
class LedgerRevision extends Notifier<int> {
  @override
  int build() => 0;

  /// Something was written. Everything derived from the ledger is stale.
  void bump() => state = state + 1;
}

/// Bumped by writes; watched by anything derived from the ledger.
final ledgerRevisionProvider = NotifierProvider<LedgerRevision, int>(
  LedgerRevision.new,
);
