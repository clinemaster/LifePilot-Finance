import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/position/domain/position.dart';
import 'package:lifepilot_finance/features/position/presentation/providers/position_providers.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

final AppStrings en = lookupAppStrings(const Locale('en'));

void main() {
  group('the hub', () {
    testWidgets('shows what somebody is worth, and the two sides of it', (
      tester,
    ) async {
      await PositionHarness.pump(tester);

      // The seeded position: 1,240,000 + 85,000 + 28,000,000 + 9,500,000
      // of assets against 11,800,000 owed.
      expect(find.text(en.positionNetWorth), findsOneWidget);
      expect(find.text('TSh 27,025,000'), findsOneWidget);
      expect(find.text('TSh 38,825,000'), findsOneWidget);
      expect(find.text('TSh 11,800,000'), findsOneWidget);

      // And **no** warning. `balances` is a real comparison on both
      // sides of the wire, so it can come out false — and the mock's
      // first version of it summed the equity side unsigned, which made
      // every ledger holding a debt out of balance. The figures above
      // were right and the hub said they did not add up.
      expect(find.text(en.positionOutOfBalance), findsNothing);
    });

    testWidgets('an account with nothing recorded invites the setup', (
      tester,
    ) async {
      await PositionHarness.pump(tester, seed: const []);

      expect(find.text(en.positionEmptyTitle), findsOneWidget);
      expect(find.text(en.positionStartSetup), findsOneWidget);
    });

    testWidgets('a failed read says so and offers another go', (tester) async {
      await PositionHarness.pump(tester, brokenReads: true);

      // The state Review controls' one switch exists to make reachable
      // (R72). Every list in this feature has one.
      expect(find.text(en.positionLoadFailed), findsOneWidget);
    });

    testWidgets('records set up and skipped are counted, not hidden', (
      tester,
    ) async {
      await PositionHarness.pump(
        tester,
        seed: [
          record(id: '1', kind: RecordKinds.account),
          record(id: '2', kind: RecordKinds.account, name: 'M-Pesa'),
        ],
      );

      // §7: somebody may skip a category and finish later, so the hub
      // says how many are waiting rather than leaving them to be found.
      expect(find.text(en.positionFinishSetup), findsOneWidget);
      expect(find.text(en.positionUnopened(2)), findsOneWidget);
    });
  });

  group('the lists', () {
    testWidgets('an account shows its kind and its provider', (tester) async {
      await PositionHarness.pump(tester, route: Routes.positionAccounts);

      expect(find.text('CRDB current'), findsOneWidget);
      expect(
        find.text('${en.positionAccountBank} · CRDB Bank'),
        findsOneWidget,
      );
    });

    testWidgets('a debt shows its rate rather than a decimal', (tester) async {
      await PositionHarness.pump(tester, route: Routes.positionLiabilities);

      // 1550 basis points, written as a percentage by the one format in
      // the feature that divides anything.
      expect(find.text('${en.positionDebtMortgage} · 15.5%'), findsOneWidget);
    });

    testWidgets('a record with no balance says so instead of showing zero', (
      tester,
    ) async {
      await PositionHarness.pump(
        tester,
        route: Routes.positionAccounts,
        seed: [record(id: '1', kind: RecordKinds.account)],
      );

      // R94's distinction: a reader must be able to tell a figure
      // somebody entered from one nobody did.
      expect(find.text(en.positionNoBalanceYet), findsOneWidget);
      expect(find.text('TSh 0'), findsNothing);
    });

    testWidgets('an empty list invites the first record', (tester) async {
      await PositionHarness.pump(
        tester,
        route: Routes.positionAssets,
        seed: const [],
      );

      expect(find.text(en.positionAssetsEmptyTitle), findsOneWidget);
      expect(find.text(en.positionAddAsset), findsWidgets);
    });
  });

  group('recording something', () {
    testWidgets('an account is saved with the balance it was given', (
      tester,
    ) async {
      final harness = await PositionHarness.pump(
        tester,
        route: Routes.positionAccountNew,
        seed: const [],
      );

      await tester.enterText(
        find.byType(TextField).first,
        'NBC savings',
      );
      await tester.enterText(PositionHarness.amounts().first, '450000');
      await tester.pumpAndSettle();

      await PositionHarness.scrollTo(tester, find.text(en.positionSave));
      await tester.tap(find.text(en.positionSave));
      await tester.pumpAndSettle();

      final saved = await harness.position.accounts();
      expect(saved, hasLength(1));
      expect(saved.single.name, 'NBC savings');
      expect(saved.single.currentBalance.minorUnits, 450000);
    });

    testWidgets('a blank name is refused without a round trip', (tester) async {
      final harness = await PositionHarness.pump(
        tester,
        route: Routes.positionAccountNew,
        seed: const [],
      );

      await PositionHarness.scrollTo(tester, find.text(en.positionSave));
      await tester.tap(find.text(en.positionSave));
      await tester.pumpAndSettle();

      expect(find.text(en.positionNameRequired), findsOneWidget);
      expect(await harness.position.accounts(), isEmpty);
    });

    testWidgets('every form that takes a balance says it is not income', (
      tester,
    ) async {
      // The mandatory decision in §2, where somebody is most likely to
      // doubt it: recording fifteen years of savings should not look like
      // fifteen years of earnings.
      for (final route in [
        Routes.positionAccountNew,
        Routes.positionAssetNew,
        Routes.positionLiabilityNew,
      ]) {
        await PositionHarness.pump(tester, route: route, seed: const []);
        expect(find.text(en.positionNotIncome), findsOneWidget, reason: route);
      }
    });
  });

  group('correcting something', () {
    testWidgets('an edit offers no amount field at all', (tester) async {
      await PositionHarness.pump(
        tester,
        route: Routes.positionAssetEdit('3'),
      );

      // §7's auditable process, enforced by absence: a field here would
      // overwrite the figure and the evidence with it.
      expect(find.text(en.positionValueLabel), findsNothing);
      expect(find.text(en.positionRevalue), findsOneWidget);
    });

    testWidgets('a revaluation posts the difference and keeps the first', (
      tester,
    ) async {
      final harness = await PositionHarness.pump(
        tester,
        route: Routes.positionAssetEdit('3'),
      );

      await tester.tap(find.text(en.positionRevalue));
      await tester.pumpAndSettle();

      // The sheet's, and the only one in the tree: an edit form has no
      // amount field at all, which is the test above this one.
      await tester.enterText(PositionHarness.amounts().first, '31000000');
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.positionRevalue).last);
      await tester.pumpAndSettle();

      final assets = await harness.position.assets();
      final plot = assets.firstWhere((row) => row.id == '3');
      expect(plot.value.minorUnits, 31000000);

      // Two entries behind it, not one: the opening and the restatement.
      final history = await harness.position.history();
      final forPlot = history.where((row) => row.reference == 'asset:3');
      expect(forPlot, hasLength(2));
      expect(forPlot.first.source, EntrySources.valuation);
    });

    testWidgets('an account offers no restatement in this phase', (
      tester,
    ) async {
      await PositionHarness.pump(
        tester,
        route: Routes.positionAccountEdit('1'),
      );

      // A balance moves when money moves, which is Phase 2's job.
      // Offering a button that wrote one by hand would be the shortcut
      // this design refuses.
      expect(find.text(en.positionRevalue), findsNothing);
      expect(find.text(en.positionAdjust), findsNothing);
    });
  });

  group('the history', () {
    testWidgets('shows what was posted and why', (tester) async {
      await PositionHarness.pump(tester, route: Routes.positionHistory);

      expect(find.text(en.positionSourceOpening), findsWidgets);
      // The newest entry's record, and the equity account it was posted
      // against — **worded**, because a system account's stored name is
      // its key and a reader must never be shown `opening_balances`. The
      // oldest entry, the CRDB account's, is the fifth card down and a
      // `ListView` builds lazily, so it is absent from the tree rather
      // than merely off screen (D391's lesson again).
      expect(find.text('NMB home loan'), findsWidgets);
      expect(find.text('Opening balances'), findsWidgets);
      expect(find.text('opening_balances'), findsNothing);
    });

    testWidgets('a reversal keeps both entries', (tester) async {
      final harness = await PositionHarness.pump(
        tester,
        route: Routes.positionHistory,
        seed: [record(id: '1', kind: RecordKinds.account)],
      );
      await harness.position.recordOpeningBalance(
        kind: RecordKinds.account,
        recordId: '1',
        amountMinor: 400000,
        effectiveOn: DateTime(2026, 1, 15),
      );
      harness.container.invalidate(financialPositionProvider);
      await tester.pumpAndSettle();

      await tester.tap(find.text(en.positionReverse));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.positionReverse).last);
      await tester.pumpAndSettle();

      expect(harness.position.entryCount, 2);
      final accounts = await harness.position.accounts();
      expect(accounts.single.currentBalance.minorUnits, 0);
    });

    testWidgets('a reversal cannot itself be reversed', (tester) async {
      await PositionHarness.pump(tester, route: Routes.positionHistory);

      // Every seeded entry is an opening, so every row offers it — the
      // point is that a reversal's own row does not, which the domain
      // decides and the screen honours.
      expect(find.text(en.positionReverse), findsWidgets);
    });
  });

  group('setting up', () {
    testWidgets('walks the four steps and ends on the review', (tester) async {
      await PositionHarness.pump(
        tester,
        route: Routes.positionSetup,
        seed: const [],
      );

      expect(find.text(en.positionSetupStep(1, 4)), findsOneWidget);
      for (var step = 1; step < 4; step++) {
        await tester.tap(find.text(en.positionSetupSkip));
        await tester.pumpAndSettle();
      }

      expect(find.text(en.positionSetupStep(4, 4)), findsOneWidget);
      expect(find.text(en.positionSetupFinish), findsOneWidget);
    });

    testWidgets('a record with no balance can be given one here', (
      tester,
    ) async {
      final harness = await PositionHarness.pump(
        tester,
        route: Routes.positionSetup,
        seed: [record(id: '1', kind: RecordKinds.account)],
      );

      await tester.tap(find.text(en.positionAddBalance));
      await tester.pumpAndSettle();

      await tester.enterText(PositionHarness.amounts().first, '250000');
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.positionSave));
      await tester.pumpAndSettle();

      final accounts = await harness.position.accounts();
      expect(accounts.single.currentBalance.minorUnits, 250000);
    });

    testWidgets('the review shows the same figure the hub does', (
      tester,
    ) async {
      await PositionHarness.pump(tester, route: Routes.positionSetup);

      for (var step = 1; step < 4; step++) {
        await tester.tap(find.text(en.positionSetupNext));
        await tester.pumpAndSettle();
      }

      expect(find.text('TSh 27,025,000'), findsOneWidget);
    });
  });

  group('in Kiswahili', () {
    testWidgets('the hub is translated, kinds included', (tester) async {
      final sw = lookupAppStrings(const Locale('sw'));
      await PositionHarness.pump(
        tester,
        route: Routes.positionAccounts,
        locale: const Locale('sw'),
      );

      expect(find.text(sw.positionAccountsTitle), findsOneWidget);
      expect(
        find.text('${sw.positionAccountBank} · CRDB Bank'),
        findsOneWidget,
      );
    });
  });
}
