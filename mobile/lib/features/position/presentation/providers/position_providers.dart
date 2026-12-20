import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/review/broken_reads.dart';
import '../../../../core/time/clock.dart';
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
final financialPositionProvider = FutureProvider<FinancialPosition>(
  (ref) => ref.read(positionRepositoryProvider).position(),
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
  void _reload() => _ref.invalidate(financialPositionProvider);
}

final positionActionsProvider = Provider<PositionActions>(PositionActions.new);
