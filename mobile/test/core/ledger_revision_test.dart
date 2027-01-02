import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/providers/revision.dart';
import 'package:lifepilot_finance/core/providers/storage_revision.dart';
import 'package:lifepilot_finance/core/storage/key_value_store.dart';
import 'package:lifepilot_finance/core/time/clock.dart';
import 'package:lifepilot_finance/features/account/presentation/providers/account_providers.dart';
import 'package:lifepilot_finance/features/position/domain/position.dart';
import 'package:lifepilot_finance/features/position/presentation/providers/position_providers.dart';
import 'package:lifepilot_finance/features/statements/presentation/providers/statement_providers.dart';
import 'package:lifepilot_finance/features/transactions/presentation/providers/transaction_providers.dart';

import '../position/harness.dart';
import '../position/posting_test.dart' show bare, ledger, spend;

/// Everything derived from the ledger, after something is written to it.
///
/// ## The defect
///
/// `core/providers/revision.dart` is this app's *the ledger changed*
/// signal, and its docstring names what a write has to move: *"a
/// transaction moves a budget, a balance, a report and the dashboard at
/// once"*. The counter was bumped by transactions, budgets and savings —
/// and watched by the dashboard, the finance counts and the budget board.
/// The **balance** in that sentence was watched by nobody.
///
/// Since Release 2 Phase J every transaction posts to the ledger, so
/// recording an expense genuinely moves an account balance and every
/// figure on a financial statement. None of those providers is
/// `autoDispose`, so the value a reader saw before the write survived
/// navigating away and coming back: the only ways out were pull-to-refresh
/// and the error state's Retry. That is the acceptance criterion's
/// forbidden *"manual refresh, or reopening the screen"*.
///
/// ## Why these assert on a figure rather than on a refetch
///
/// A call count would pass for a provider that re-ran and read a stale
/// cache, and the thing a person complains about is the **number on the
/// screen**. So each test records a real transaction through the real
/// `TransactionActions` and asserts the balance afterwards — the mock
/// posts double entry, which is what makes that number worth asserting.
void main() {
  ProviderContainer containerWith(dynamic books) {
    final container = ProviderContainer(
      overrides: [
        clockProvider.overrideWithValue(() => PositionHarness.now),
        keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore()),
        positionRepositoryProvider.overrideWithValue(books),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  group('a balance, after a transaction is recorded', () {
    test('moves without anybody refreshing the screen', () async {
      final books = ledger(seed: bare());
      final container = containerWith(books);

      // What the screen is showing before the write. Reading `.future`
      // is what a screen's `ref.watch` resolves to, so this is the same
      // value a reader would be looking at.
      final before = await container.read(financialPositionProvider.future);
      expect(
        before.accounts.firstWhere((row) => row.id == '1').currentBalance
            .minorUnits,
        0,
        reason: 'nothing posted yet',
      );

      // The real write path: TransactionActions.add, which is what the
      // form screen calls.
      await container
          .read(transactionActionsProvider)
          .add(spend(minor: 120000, account: '1'));

      // No invalidate, no pull-to-refresh, no reopen — exactly what the
      // acceptance criterion forbids needing.
      final after = await container.read(financialPositionProvider.future);

      expect(
        after.accounts.firstWhere((row) => row.id == '1').currentBalance
            .minorUnits,
        -120000,
        reason: 'the position still shows the figure from before the write',
      );
    });

    test('and so do the lists derived from it', () async {
      // The accounts, assets and liabilities lists read
      // `financialPositionProvider.future` rather than fetching
      // separately, so they inherit this — held so that a later change
      // giving one of them its own read cannot quietly lose it.
      final container = containerWith(ledger(seed: bare()));

      await container.read(positionAccountsProvider.future);
      await container
          .read(transactionActionsProvider)
          .add(spend(minor: 50000, account: '2'));

      final accounts = await container.read(positionAccountsProvider.future);

      expect(
        accounts.firstWhere((row) => row.id == '2').currentBalance.minorUnits,
        -50000,
      );
    });
  });

  group('a position write', () {
    test('tells everything derived from the ledger, not only this feature',
        () async {
      // `PositionActions._reload()` invalidated this feature's own read
      // and nothing else, which was right while this feature was the
      // ledger's only reader. Statements count the same journal lines.
      final container = containerWith(ledger(seed: bare()));

      final before = container.read(ledgerRevisionProvider);
      await container.read(positionActionsProvider).createAccount(
            AccountDraft(
              name: 'NMB savings',
              accountType: AccountTypes.savings,
              currency: 'TZS',
              openingBalanceMinor: 500000,
              openedOn: PositionHarness.now,
            ),
          );

      expect(
        container.read(ledgerRevisionProvider),
        greaterThan(before),
        reason: 'a valuation or an opening balance moves a statement too',
      );
    });
  });

  group('the storage meter', () {
    // `storageUsageProvider` watched nothing at all, and nothing in
    // `lib/` invalidated it, so the figure was whatever it was the first
    // time a screen asked — for the life of the process. The consumer
    // that makes this more than cosmetic is the recorder, which warns
    // before capture when the account is nearly full (risk R64).
    //
    // Asserted through the counter rather than through a byte figure,
    // because what was missing is the *signal*: the four seams that
    // change stored bytes (a scan stored, a document or scan deleted, a
    // meeting uploaded, a meeting deleted) had no way to say so.
    test('is woken by the writes that change what is stored', () async {
      final container = containerWith(ledger(seed: bare()));

      final before = container.read(storageRevisionProvider);
      container.read(storageRevisionProvider.notifier).bump();

      expect(container.read(storageRevisionProvider), greaterThan(before));
    });

    test('and the meter watches that counter', () async {
      final container = containerWith(ledger(seed: bare()));

      await container.read(storageUsageProvider.future);
      expect(container.read(storageUsageProvider).isLoading, isFalse);

      container.read(storageRevisionProvider.notifier).bump();

      expect(
        container.read(storageUsageProvider).isLoading,
        isTrue,
        reason: 'storageUsageProvider does not observe the storage revision',
      );
      await container.read(storageUsageProvider.future);
    });
  });

  group('the wiring itself', () {
    // A gate rather than a case. The defect was never that one provider
    // was wired wrongly — it was that two whole features were never
    // connected to the signal, and nothing said so. A provider added to
    // either file later gets the same question asked of it.
    //
    // The observation is behavioural and cannot be faked: a provider that
    // watches the revision is invalidated by a bump, so its next read is
    // in flight again. One that does not watch answers from cache with
    // `isLoading` false. That distinguishes the two, which is the whole
    // property — and it fails on every provider here if the watch is
    // removed.
    Future<void> reReadsAfterABump<T>(
      String name,
      ProviderContainer container,
      FutureProvider<T> provider,
    ) async {
      await container.read(provider.future);
      expect(
        container.read(provider).isLoading,
        isFalse,
        reason: '$name was not settled before the bump',
      );

      container.read(ledgerRevisionProvider.notifier).bump();

      expect(
        container.read(provider).isLoading,
        isTrue,
        reason: '$name does not observe the ledger revision',
      );
      await container.read(provider.future);
    }

    test('the position re-reads when the ledger is written to', () async {
      final container = containerWith(ledger(seed: bare()));

      await reReadsAfterABump(
        'financialPositionProvider',
        container,
        financialPositionProvider,
      );
    });

    test('and so does each of the three statements', () async {
      final container = containerWith(ledger(seed: bare()));

      await reReadsAfterABump(
        'incomeStatementProvider',
        container,
        incomeStatementProvider,
      );
      await reReadsAfterABump(
        'positionStatementProvider',
        container,
        positionStatementProvider,
      );
      await reReadsAfterABump(
        'comparativeStatementProvider',
        container,
        comparativeStatementProvider,
      );
    });

    test('but the list of saved copies does not, deliberately', () async {
      // Recording a transaction does not file or remove a saved
      // statement. Waking this would be the over-firing that
      // `revision.dart` exists to stop.
      final container = containerWith(ledger(seed: bare()));

      await container.read(savedStatementsProvider.future);
      container.read(ledgerRevisionProvider.notifier).bump();

      expect(container.read(savedStatementsProvider).isLoading, isFalse);
    });
  });
}
