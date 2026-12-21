import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/position/domain/position.dart';
import 'package:lifepilot_finance/features/wallet/domain/document_kind_labels.dart';

import '../budgets/harness.dart';
import '../savings/harness.dart';
import '../transactions/harness.dart';
import '../recurring/harness.dart';
import '../position/harness.dart';
import '../wallet/harness.dart';

/// **A form files what it was showing, or it files nothing.**
///
/// Phase 2 Stage 54.
///
/// ## Where this came from
///
/// Running the app against a real server, twice in one afternoon, turned
/// up two defects that three thousand tests had not. One of them is this
/// class: the wallet's kind picker **displayed** `ids.first` — *National
/// ID (NIDA)*, because the list is ordered by how often a wallet holds
/// one — and **saved** `_kind ?? other`. Both defaults were defensible
/// alone, nothing compared them, and a document filed without touching
/// the picker was shown as a national ID and stored as *Other document*.
///
/// It was invisible to the suite because every test that touched that
/// form set the kind explicitly. The defect lived in the one path no test
/// took: leaving a control alone.
///
/// ## The property
///
/// Leave every control alone, press save, and exactly one of two things
/// must be true:
///
/// - **it files what was on screen** — the stored record agrees with the
///   labels the form was showing; or
/// - **it files nothing** — the form refuses and says what is missing.
///
/// What must never happen is the third thing: a value the person never
/// chose, stored quietly, different from the one they were looking at.
///
/// The two halves are the same rule. A form may decide for somebody, and
/// it may refuse to decide, and either is honest — substituting a
/// *different* decision is not.
///
/// ## Why one test per form rather than one generic sweep
///
/// Because "what was on screen" is different in each: a document's kind
/// is a dropdown label, a transaction's type is a segmented control, a
/// budget's kind is a selector. A generic reader of all three would be a
/// parser, and this project's experience with source-reading gates is
/// that a parser written by eye gets written several times (Stage 47,
/// Stage 50). So the sweep is explicit, and the **coverage gate** at the
/// bottom is what keeps the set complete — the same arrangement as
/// `sweep_coverage_test.dart`.
void main() {
  final en = lookupAppStrings(const Locale('en'));

  group('a form files what it shows, or files nothing', () {
    testWidgets('the document form files the kind it is showing', (
      tester,
    ) async {
      // The defect this file exists for. `other` is both what the picker
      // shows and what is saved, and the two now read one field.
      final harness = await WalletHarness.pump(
        tester,
        route: Routes.documentNew,
        seed: [],
      );

      await tester.enterText(find.byType(TextField).first, 'A letter');
      await tester.pumpAndSettle();

      expect(
        find.text(DocumentKindLabels.of(en, DocumentKindLabels.other)),
        findsWidgets,
        reason: 'the picker is showing something else',
      );

      await WalletHarness.scrollTo(tester, find.text(en.walletSave));
      await tester.tap(find.text(en.walletSave));
      await tester.pumpAndSettle();

      expect(harness.wallet.all.single.kind, DocumentKindLabels.other);
    });

    testWidgets('and the level it is showing, which is none', (tester) async {
      // `Not stated` is a label, not a level. Filing a document while it
      // is on screen must store the empty string rather than the first
      // real level in the list.
      final harness = await WalletHarness.pump(
        tester,
        route: Routes.documentNew,
        seed: [],
      );

      await tester.enterText(find.byType(TextField).first, 'A letter');
      await tester.pumpAndSettle();
      expect(find.text(en.walletEducationLevelNone), findsWidgets);

      await WalletHarness.scrollTo(tester, find.text(en.walletSave));
      await tester.tap(find.text(en.walletSave));
      await tester.pumpAndSettle();

      expect(harness.wallet.all.single.educationLevel, '');
    });

    testWidgets('the transaction form files nothing it was not given', (
      tester,
    ) async {
      // This one refuses rather than deciding, which is the other half of
      // the rule: an amount and a category are the person's to give, and
      // a form that guessed either would be filing a number nobody said.
      final harness = await TransactionsHarness.pump(
        tester,
        route: Routes.transactionNew,
        seed: [],
      );
      final before = harness.repository.all.length;

      await tester.tap(find.text(en.txnSaveNew));
      await tester.pumpAndSettle();

      expect(
        harness.repository.all.length,
        before,
        reason: 'an untouched form stored a transaction',
      );
    });

    testWidgets('the budget form files nothing it was not given', (
      tester,
    ) async {
      final harness = await BudgetsHarness.pump(
        tester,
        route: Routes.budgetNew,
      );
      final before = harness.budgets.all.length;

      await tester.tap(find.text(en.budgetCreate));
      await tester.pumpAndSettle();

      expect(harness.budgets.all.length, before);
    });

    testWidgets('the schedule form files nothing it was not given', (
      tester,
    ) async {
      // The most consequential of the five. A schedule this form invented
      // would not file one wrong row — it would write money rows every
      // month until somebody noticed.
      final harness = await RecurringHarness.pump(
        tester,
        route: Routes.recurringNew,
        seed: const [],
      );

      // Scrolled to, like the wallet's save button: a schedule form has
              // more fields than a phone has height, and tapping a widget
              // that is off screen finds nothing rather than failing the
              // assertion this test is about.
      await RecurringHarness.scrollTo(tester, find.text(en.recurringCreate));
      await tester.tap(find.text(en.recurringCreate));
      await tester.pumpAndSettle();

      expect(harness.schedules.stored, isEmpty);
    });

    testWidgets('the goal form files nothing it was not given', (tester) async {
      final harness = await SavingsHarness.pump(
        tester,
        route: Routes.goalNew,
      );
      final before = harness.savings.allGoals.length;

      await tester.tap(find.text(en.goalCreate));
      await tester.pumpAndSettle();

      expect(harness.savings.allGoals.length, before);
    });
  });

  group('the position forms file the kind and the currency they show', () {
    /// All three at once, because the three are **one form**: the fields
    /// differ and the defaults, the picker and the save are a single
    /// `PositionFormScreen`. A sweep per kind would be the same assertion
    /// written three times — what differs is which list it is filed in,
    /// which is what the table below holds.
    ///
    /// The displayed-versus-saved pair here is a real one: the type
    /// dropdown's value and `_category` are separate fields, initialised
    /// separately, and `other` is last in the list rather than first —
    /// so a form showing *Other* and filing *Bank* is exactly the shape
    /// this file exists for.
    final kinds = <String, (String, String Function(AppStrings, String))>{
      Routes.positionAccountNew: (
        AccountTypes.other,
        PositionLabels.accountType,
      ),
      Routes.positionAssetNew: (
        AssetCategories.other,
        PositionLabels.assetCategory,
      ),
      Routes.positionLiabilityNew: (
        LiabilityCategories.other,
        PositionLabels.liabilityCategory,
      ),
    };

    for (final entry in kinds.entries) {
      testWidgets(entry.key, (tester) async {
        final (expected, labelFor) = entry.value;
        final harness = await PositionHarness.pump(
          tester,
          route: entry.key,
          seed: const [],
        );

        // A name and nothing else: every other control is left exactly as
        // the form drew it.
        await tester.enterText(find.byType(TextField).first, 'Something');
        await tester.pumpAndSettle();

        expect(
          find.text(labelFor(en, expected)),
          findsWidgets,
          reason: 'the picker is showing something else',
        );
        // `textContaining`, because Release 2 Phase L replaced the bare
        // code with "TZS · Tanzanian Shilling" in one `Text` — a code on
        // its own means nothing to somebody who has only used shillingi,
        // which is why `CurrencyField.nameFor` exists.
        expect(find.textContaining('TZS'), findsWidgets);

        await PositionHarness.scrollTo(tester, find.text(en.positionSave));
        await tester.tap(find.text(en.positionSave));
        await tester.pumpAndSettle();

        final stored = harness.position.all.single;
        expect(stored.category, expected);
        expect(stored.currency.code, 'TZS');
      });
    }

    testWidgets('and file nothing at all without a name', (tester) async {
      final harness = await PositionHarness.pump(
        tester,
        route: Routes.positionAccountNew,
        seed: const [],
      );

      await PositionHarness.scrollTo(tester, find.text(en.positionSave));
      await tester.tap(find.text(en.positionSave));
      await tester.pumpAndSettle();

      expect(harness.position.all, isEmpty);
    });
  });

  // --- the gate ----------------------------------------------------------

  /// Forms this sweep does not open, each with a reason rather than a
  /// shrug.
  const exempt = <String, String>{
    'noteNew':
        'the notepad has no picker and no required field: a new note is '
        'an empty body somebody types into, and `draft_store.dart` keeps '
        'what they typed. There is no default to disagree with.',
  };

  test('every form in the router is swept here, or says why not', () {
    final source = File('lib/core/router/routes.dart').readAsStringSync();
    final forms = [
      for (final match in RegExp(
        r'static const String (\w+New)\b',
      ).allMatches(source))
        match.group(1)!,
    ];

    expect(forms, isNotEmpty, reason: 'the router has no form routes');

    final swept = File(
      'test/core/form_defaults_test.dart',
    ).readAsStringSync();

    final missing = [
      for (final form in forms)
        if (!exempt.containsKey(form) &&
            !RegExp('Routes\\.$form\\b').hasMatch(swept))
          form,
    ];

    expect(
      missing,
      isEmpty,
      reason:
          'a form nothing opens untouched is a form that can file a value '
          'nobody chose — add it above, or name it in `exempt` with a '
          'reason',
    );
  });

  test('and every exemption still names a form', () {
    final source = File('lib/core/router/routes.dart').readAsStringSync();

    for (final form in exempt.keys) {
      expect(
        source,
        contains('String $form'),
        reason: '$form no longer exists',
      );
    }
  });
}
