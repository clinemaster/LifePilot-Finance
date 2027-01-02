import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/providers/revision.dart';
import '../../../../core/review/broken_reads.dart';
import '../../../../core/time/clock.dart';
// §6's reporting currency is a profile preference, so this feature
// reads onboarding's controller — the arrangement
// `transaction_form_screen` already uses for the preferred currency.
import '../../../onboarding/presentation/providers/onboarding_providers.dart';
import '../../data/api_position_repository.dart';
import '../../data/mock_position_repository.dart';
import '../../domain/position.dart';
import '../../domain/position_repository.dart';

/// Where a financial position lives.
///
/// The usual pair: the API repository when a base URL was compiled in, the
/// mock otherwise. The mock keeps a real double-entry ledger — see its own
/// docstring for why that is not over-engineering.
final positionRepositoryProvider = Provider<PositionRepository>((ref) {
  final client = ref.watch(apiClientProvider);
  if (client != null) return ApiPositionRepository(client: client);

  return MockPositionRepository(
    now: ref.watch(clockProvider),
    readsFail: () => ref.read(brokenReadsProvider),
  );
});

/// Everything, with the totals per currency.
///
/// The one read the hub, the setup flow and the review step all share, so
/// a figure cannot differ between them.
final financialPositionProvider = FutureProvider<FinancialPosition>((ref) {
  // **Re-reads after any ledger write, and only then.**
  //
  // Since Release 2 Phase J a transaction posts to the ledger, so
  // recording an expense moves an account's balance — and until this
  // line existed nothing told this provider so. It is not `autoDispose`,
  // so the stale figure survived navigating away and coming back, and
  // the only ways out were pull-to-refresh and the error state's Retry.
  // A balance somebody has to refresh by hand is a balance they cannot
  // trust at a glance.
  //
  // `revision.dart`'s own docstring already promised this — *"a
  // transaction moves a budget, a balance, a report and the dashboard at
  // once"* — and named the balance. It was watched by the dashboard, the
  // finance counts and the budget board, and by nothing here.
  ref.watch(ledgerRevisionProvider);

  return ref
      .read(positionRepositoryProvider)
      .position(
        asOf: ref.watch(positionAsOfProvider),
        currency: ref.watch(reportingCurrencyProvider),
      );
});

/// The date the position is being read for, or null for *today*.
///
/// Release 2 Phase J §5. A **provider** rather than a parameter on every
/// screen, because the hub, the three lists and the review step all read
/// the one position and a date chosen on the hub has to reach all of them
/// — the same reason `financialPositionProvider` is shared at all.
///
/// Null is today's, which is what the feature did before this phase and
/// what it goes back to when somebody clears the date.
final positionAsOfProvider =
    NotifierProvider<PositionAsOfController, DateTime?>(
      PositionAsOfController.new,
    );

/// A `Notifier` rather than a `StateProvider`, which is this project's
/// idiom everywhere — `AssistantFailureSwitch` is the same two lines, and
/// keeping one shape means a reader of any provider file knows what they
/// are looking at.
class PositionAsOfController extends Notifier<DateTime?> {
  @override
  DateTime? build() => null;

  /// Read the position as it was on [when].
  void read(DateTime when) => state = when;

  /// Back to today's, which is where every screen starts.
  void clear() => state = null;
}

/// The currency the figures are also stated in, or null for none.
///
/// §8. Null means nobody asked, which is not the same as asking and
/// getting nothing back — that is `FinancialPosition.unconvertible`.
final reportingCurrencyProvider =
    NotifierProvider<ReportingCurrencyController, String?>(
      ReportingCurrencyController.new,
    );

class ReportingCurrencyController extends Notifier<String?> {
  /// Read from the stored profile, not from nothing.
  ///
  /// Release 2 Phase L, §6. This returned `null` on every build until
  /// then, so choosing *show everything in shillings* lasted exactly as
  /// long as the process did — a setting in name only. It is a column on
  /// the server and a field in the profile now, and this reads it.
  @override
  String? build() =>
      ref.watch(onboardingControllerProvider).draft?.reportingCurrency;

  /// State every figure in [code] as well as its own currency.
  void report(String code) {
    state = code;
    _remember(code);
  }

  /// Back to each currency on its own, which is what Phase I shipped and
  /// what a position with one currency never needs changed.
  void clear() {
    state = null;
    _remember(null);
  }

  /// Writes the choice through the profile, which persists and syncs it.
  ///
  /// The local state is set first and separately: a reader should see the
  /// figures restate immediately, and whether the write reached the
  /// server is a different question from what this screen is showing.
  void _remember(String? code) => ref
      .read(onboardingControllerProvider.notifier)
      .updateReportingCurrency(code);
}

/// What checking the books against themselves found.
///
/// `autoDispose`, unlike every other read in this feature: it walks the
/// whole history, so it is wanted when somebody opens the screen and not
/// kept warm afterwards. The server's own endpoint says the same thing
/// about itself.
final positionReconciliationProvider =
    FutureProvider.autoDispose<PositionReconciliation>(
      (ref) => ref
          .read(positionRepositoryProvider)
          .reconcile(asOf: ref.watch(positionAsOfProvider)),
    );

/// Every exchange rate this account has recorded, newest first.
final exchangeRatesProvider = FutureProvider<List<ExchangeRate>>(
  (ref) => ref.read(positionRepositoryProvider).rates(),
);

/// The accounts, assets and liabilities, each on their own.
///
/// They watch [financialPositionProvider] rather than reading separately,
/// which is the arrangement `documentFilesProvider` uses: one invalidation
/// after a write refreshes every screen, and a list cannot show a figure
/// the summary disagrees with.
final positionAccountsProvider = FutureProvider<List<FinancialAccount>>(
  (ref) async => (await ref.watch(financialPositionProvider.future)).accounts,
);

final positionAssetsProvider = FutureProvider<List<PositionAsset>>(
  (ref) async => (await ref.watch(financialPositionProvider.future)).assets,
);

final positionLiabilitiesProvider = FutureProvider<List<Liability>>(
  (ref) async => (await ref.watch(financialPositionProvider.future)).liabilities,
);

/// The audit history behind it.
final positionHistoryProvider = FutureProvider<List<PositionEntry>>(
  (ref) {
    // Watched, so a reversal or a valuation shows up without a reopen — a
    // history that needed one would be a history somebody checked and
    // believed.
    ref.watch(financialPositionProvider);
    return ref.read(positionRepositoryProvider).history();
  },
);

/// The ids a picker offers, named by the server.
///
/// Fetched once and kept: the list changes when the server is upgraded,
/// not while somebody is filling in a form.
final positionKindsProvider = FutureProvider<PositionVocabulary>(
  (ref) => ref.read(positionRepositoryProvider).kinds(),
);

/// Writes, plus the rebuild every write needs.
///
/// Nothing here catches a failure. A refusal is a sentence the person who
/// pressed the button needs to read, so it travels up to the screen that
/// has somewhere to put it.
class PositionActions {
  const PositionActions(this._ref);

  final Ref _ref;

  PositionRepository get _repository => _ref.read(positionRepositoryProvider);

  Future<FinancialAccount> createAccount(AccountDraft draft) async {
    final saved = await _repository.createAccount(draft);
    _reload();
    return saved;
  }

  Future<FinancialAccount> updateAccount(String id, AccountDraft draft) async {
    final saved = await _repository.updateAccount(id, draft);
    _reload();
    return saved;
  }

  Future<PositionAsset> createAsset(AssetDraft draft) async {
    final saved = await _repository.createAsset(draft);
    _reload();
    return saved;
  }

  Future<PositionAsset> updateAsset(String id, AssetDraft draft) async {
    final saved = await _repository.updateAsset(id, draft);
    _reload();
    return saved;
  }

  Future<PositionAsset> revalueAsset(
    String id, {
    required int valueMinor,
    required DateTime valuedOn,
    String memo = '',
  }) async {
    final saved = await _repository.revalueAsset(
      id,
      valueMinor: valueMinor,
      valuedOn: valuedOn,
      memo: memo,
    );
    _reload();
    return saved;
  }

  Future<Liability> createLiability(LiabilityDraft draft) async {
    final saved = await _repository.createLiability(draft);
    _reload();
    return saved;
  }

  Future<Liability> updateLiability(String id, LiabilityDraft draft) async {
    final saved = await _repository.updateLiability(id, draft);
    _reload();
    return saved;
  }

  Future<Liability> adjustLiability(
    String id, {
    required int outstandingMinor,
    required DateTime effectiveOn,
    String memo = '',
  }) async {
    final saved = await _repository.adjustLiability(
      id,
      outstandingMinor: outstandingMinor,
      effectiveOn: effectiveOn,
      memo: memo,
    );
    _reload();
    return saved;
  }

  Future<void> recordOpeningBalance({
    required String kind,
    required String recordId,
    required int amountMinor,
    required DateTime effectiveOn,
  }) async {
    await _repository.recordOpeningBalance(
      kind: kind,
      recordId: recordId,
      amountMinor: amountMinor,
      effectiveOn: effectiveOn,
    );
    _reload();
  }

  Future<PositionEntry> reverseEntry(String id, {String memo = ''}) async {
    final posted = await _repository.reverseEntry(id, memo: memo);
    _reload();
    return posted;
  }

  Future<PositionAsset> attachDocument(String assetId, String documentId) async {
    final saved = await _repository.attachDocument(assetId, documentId);
    _reload();
    return saved;
  }

  Future<PositionAsset> detachDocument(String assetId, String documentId) async {
    final saved = await _repository.detachDocument(assetId, documentId);
    _reload();
    return saved;
  }

  /// The summary is what everything else hangs off, so invalidating it is
  /// enough: the three lists and the history all watch it.
  /// Everything derived from the ledger is now stale, not merely this
  /// feature's own read.
  ///
  /// This invalidated [financialPositionProvider] alone, which was right
  /// while this feature was the only reader of the ledger. It is not:
  /// `statements.py` reads the same journal lines, so a valuation or an
  /// opening balance recorded here moved figures on a statement that
  /// went on showing the old ones. Bumping reaches both, and
  /// [financialPositionProvider] watches the revision, so this feature's
  /// own refresh is unchanged.
  ///
  /// The cost is disclosed rather than hidden: a position write now also
  /// re-runs the dashboard, the finance counts and the budget board,
  /// none of which an opening balance actually moves. `revision.dart`
  /// argues the trade deliberately under *"Why one counter and not one
  /// per feature"* — a second counter means every writer deciding which
  /// to bump, which is the bookkeeping the counter replaces. Position
  /// writes are rare (setup, a valuation), so this is a handful of
  /// requests, not a cascade.
  void _reload() => _ref.read(ledgerRevisionProvider.notifier).bump();
}

final positionActionsProvider = Provider<PositionActions>(PositionActions.new);
