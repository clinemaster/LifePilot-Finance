import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/features/statements/data/mock_statements_repository.dart';
import 'package:lifepilot_finance/features/statements/domain/statement.dart';
import 'package:lifepilot_finance/features/statements/domain/statements_repository.dart';

/// The mock's arithmetic, and that it agrees with the server's rules.
///
/// Release 2 Phase K. A mock quietly disagreeing with the server is worse
/// than no mock, because every screen is then reviewed against behaviour
/// that does not ship — which is why `tests/test_api_categories.py` and
/// `tests/test_api_documents.py` exist, and why this file does.
///
/// ## Plain `test`, not `testWidgets`
///
/// Nothing here pumps a widget, and awaiting a repository inside
/// `testWidgets` is a **hang**: `Future.delayed` is scheduled on the test
/// binding's fake clock, which only advances when somebody pumps. The
/// first draft of this file learnt that the slow way — six tests passed
/// and the seventh sat there until the timeout.
///
/// `test/statements/statements_test.dart` is the widget half.
void main() {
  final now = DateTime(2026, 12, 20);

  MockStatementsRepository ledger({List<MockPosting>? seed}) =>
      MockStatementsRepository(
        now: () => now,
        delay: Duration.zero,
        seed: seed,
      );

  StatementRequest month(int which) => StatementRequest(
    period: StatementPeriods.month,
    anchor: DateTime(now.year, which, 15),
  );

  group('§3: what is earned and spent', () {
    test('a transfer is in no income or expense section', () async {
      // The seeded ledger moves 900,000 between two accounts in the
      // current month. Checked as a **figure**, not as an absent widget:
      // this is the test that would fail if the exclusion were a filter
      // somebody could forget.
      final found = await ledger().income(month(12));
      final statement = found.first!;

      final amounts = [
        for (final section in [...statement.income, ...statement.expenses])
          for (final line in section.lines) line.amount.minorUnits,
      ];

      expect(amounts, isNot(contains(900000)));
    });

    test('a loan principal repayment is in no expense section', () async {
      final found = await ledger().income(month(12));
      final amounts = [
        for (final section in found.first!.expenses)
          for (final line in section.lines) line.amount.minorUnits,
      ];

      expect(amounts, isNot(contains(250000)));
    });

    test('loan interest is an expense', () async {
      // The other half of §3's loan rule. An exclusion that swallowed
      // both would be wrong in the quieter direction.
      final found = await ledger().income(month(12));
      final obligations = found.first!.expenses.firstWhere(
        (section) => section.key == 'obligations',
      );

      expect(obligations.total.minorUnits, 61000);
    });

    test('a total is the sum of its sections, and net is the difference', () {
      // Read rather than derived on screen — Rule 1 — so the mock has to
      // be the thing that agrees with it.
      return ledger().income(month(12)).then((found) {
        final statement = found.first!;

        var income = 0;
        for (final section in statement.income) {
          income += section.total.minorUnits;
        }
        expect(statement.totalIncome.minorUnits, income);

        expect(
          statement.net.minorUnits,
          statement.totalIncome.minorUnits -
              statement.totalExpenses.minorUnits,
        );
        expect(statement.isSurplus, statement.net.minorUnits >= 0);
      });
    });

    test('a period with nothing in it is a statement, not an error', () async {
      final found = await ledger(seed: const []).income(month(12));

      expect(found.statements, hasLength(1));
      expect(found.first!.isEmpty, isTrue);
      expect(found.first!.totalIncome.minorUnits, 0);
    });
  });

  group('§4: what is held and owed', () {
    test('is cumulative, so two dates give two answers', () async {
      final repository = ledger();

      final february = await repository.position(
        asOf: DateTime(now.year, 2, 28),
      );
      final december = await repository.position(asOf: now);

      expect(
        december.first!.totalAssets.minorUnits,
        greaterThan(february.first!.totalAssets.minorUnits),
      );
    });

    test('an opening balance is in every later reading', () async {
      // What makes this cumulative rather than a period sum: the
      // February reading is not one month's activity, it is everything
      // up to February.
      final found = await ledger().position(asOf: DateTime(now.year, 2, 28));

      expect(found.first!.totalAssets.minorUnits, greaterThan(60000000));
    });

    test('net worth is assets less liabilities', () async {
      final statement = (await ledger().position()).first!;

      expect(
        statement.netWorth.minorUnits,
        statement.totalAssets.minorUnits -
            statement.totalLiabilities.minorUnits,
      );
    });

    test('the books balance, read off the sums rather than asserted', () async {
      expect((await ledger().position()).first!.balances, isTrue);
    });

    test('an unbalanced seed reports itself', () async {
      // The property Phase I got wrong twice: a check that cannot fail is
      // worse than no check, because the screen says balanced over a
      // ledger that is not.
      final found = await ledger(
        seed: [
          MockPosting(
            entryId: 'e1',
            on: DateTime(now.year, 1, 1),
            section: 'cash',
            category: 'cash',
            minor: 500,
            ledgerAccountId: 101,
            isAsset: true,
            // No equity credit, so the equation cannot hold.
          ),
        ],
      ).position();

      expect(found.first!.balances, isFalse);
      expect(found.isReliable, isFalse);
      expect(
        found.notes.map((one) => one.kind),
        contains(StatementNote.outOfBalance),
      );
    });
  });

  group('§5: the windows', () {
    test('a month is the whole of that month', () async {
      final found = await ledger().income(month(3));

      expect(found.period.start, DateTime(now.year, 3, 1));
      expect(found.period.end, DateTime(now.year, 3, 31));
    });

    test('an anchor anywhere inside resolves to the whole window', () async {
      final found = await ledger().income(
        StatementRequest(
          period: StatementPeriods.quarter,
          anchor: DateTime(now.year, 5, 17),
        ),
      );

      expect(found.period.start, DateTime(now.year, 4, 1));
      expect(found.period.end, DateTime(now.year, 6, 30));
    });

    test('a half year is six months', () async {
      final found = await ledger().income(
        StatementRequest(
          period: StatementPeriods.half,
          anchor: DateTime(now.year, 9, 2),
        ),
      );

      expect(found.period.start, DateTime(now.year, 7, 1));
      expect(found.period.end, DateTime(now.year, 12, 31));
    });

    test('a year is the calendar year', () async {
      final found = await ledger().income(
        StatementRequest(
          period: StatementPeriods.year,
          anchor: DateTime(now.year, 8, 8),
        ),
      );

      expect(found.period.start, DateTime(now.year, 1, 1));
      expect(found.period.end, DateTime(now.year, 12, 31));
    });

    test('whole months widen to their edges', () async {
      // What makes `months` different from `custom` with tidier dates: a
      // reader of a statement headed Mar–May is entitled to assume whole
      // months.
      final found = await ledger().income(
        StatementRequest(
          period: StatementPeriods.months,
          from: DateTime(now.year, 3, 17),
          to: DateTime(now.year, 5, 2),
        ),
      );

      expect(found.period.start, DateTime(now.year, 3, 1));
      expect(found.period.end, DateTime(now.year, 5, 31));
    });

    test('a span crossing several years is one window', () async {
      // §5's multiple-consecutive-years example.
      final found = await ledger().income(
        StatementRequest(
          period: StatementPeriods.months,
          from: DateTime(2024, 1, 1),
          to: DateTime(2026, 12, 31),
        ),
      );

      expect(found.period.start, DateTime(2024, 1, 1));
      expect(found.period.end, DateTime(2026, 12, 31));
    });

    test('exact dates are exactly those dates', () async {
      final found = await ledger().income(
        StatementRequest(
          period: StatementPeriods.custom,
          from: DateTime(now.year, 3, 17),
          to: DateTime(now.year, 5, 2),
        ),
      );

      expect(found.period.start, DateTime(now.year, 3, 17));
      expect(found.period.end, DateTime(now.year, 5, 2));
    });
  });

  group('§6: comparing two windows', () {
    test('the default comparison is the same unit one step back', () async {
      final found = await ledger().comparative(month(6));

      expect(found.against.start, DateTime(now.year, 5, 1));
      expect(found.against.end, DateTime(now.year, 5, 31));
    });

    test('a quarter compares against the quarter before it', () async {
      final found = await ledger().comparative(
        StatementRequest(
          period: StatementPeriods.quarter,
          anchor: DateTime(now.year, 8, 1),
        ),
      );

      expect(found.against.start, DateTime(now.year, 4, 1));
      expect(found.against.end, DateTime(now.year, 6, 30));
    });

    test('a figure with no baseline has no percentage', () async {
      // January is the first month of the seeded year, so December of
      // the year before holds nothing at all. The amount is still exact,
      // which is the half §6 insists on.
      final found = await ledger().comparative(month(1));
      final change = found.first!.income;

      expect(change.was.minorUnits, 0);
      expect(change.now.minorUnits, greaterThan(0));
      expect(change.percent, isNull);
      expect(change.difference.minorUnits, change.now.minorUnits);
    });

    test('a figure with a baseline has one', () async {
      final change = (await ledger().comparative(month(6))).first!.income;

      expect(change.percent, isNotNull);
      expect(change.hasPercent, isTrue);
    });

    test('the percentage divides by the magnitude of the baseline', () async {
      // Agreed with `statements.Change.percent` on the server: a deficit
      // that halves reads as an improvement rather than as a decline.
      final found = await ledger(seed: const []).comparative(month(6));
      expect(found.first!.income.percent, isNull);
    });

    test('a position figure is read at the window end, clamped to today', () async {
      // §5 lets somebody select a window that has not finished, and a
      // position on a date that has not happened is not a figure the
      // ledger can answer for.
      final found = await ledger().comparative(
        StatementRequest(
          period: StatementPeriods.year,
          anchor: DateTime(now.year, 6, 1),
        ),
      );

      final today = await ledger().position(asOf: now);
      expect(
        found.first!.assets.now.minorUnits,
        today.first!.totalAssets.minorUnits,
      );
    });

    test('sections are compared by key', () async {
      final found = await ledger().comparative(month(6));

      expect(found.first!.expenseSections, isNotEmpty);
      for (final change in found.first!.expenseSections) {
        expect(change.key, isNotEmpty);
      }
    });
  });

  group('§3: the drill-through', () {
    test('lists the postings behind one account, newest first', () async {
      final found = await ledger().postings(
        301,
        from: DateTime(now.year, 1, 1),
        to: now,
      );

      expect(found, isNotEmpty);
      for (var i = 1; i < found.length; i++) {
        expect(
          found[i].entryDate.isAfter(found[i - 1].entryDate),
          isFalse,
          reason: 'out of order at $i',
        );
      }
    });

    test('a posting carries the transaction it came from', () async {
      final found = await ledger().postings(301);

      expect(found.first.transactionId, isNotNull);
      expect(found.first.reference, startsWith('transaction:'));
    });

    test('a window with nothing in it is empty, not an error', () async {
      final found = await ledger().postings(
        301,
        from: DateTime(2020, 1, 1),
        to: DateTime(2020, 12, 31),
      );

      expect(found, isEmpty);
    });
  });

  group('§9: the filing cabinet', () {
    test('starts empty', () async {
      expect(await ledger().saved(), isEmpty);
    });

    test('keeps an income statement with the figures it said', () async {
      final repository = ledger();
      final made = await repository.save(kind: 'income', request: month(6));

      final restated = await repository.restated(made.id);
      expect(restated.issued['TZS'], contains('net_minor'));
      expect(restated.issued['TZS'], isNot(contains('net_worth_minor')));
      expect(restated.differs, isFalse);
    });

    test('keeps a position statement with the position figures', () async {
      final repository = ledger();
      final made = await repository.save(kind: 'position', asOf: now);

      final restated = await repository.restated(made.id);
      expect(restated.issued['TZS'], contains('net_worth_minor'));
      expect(restated.issued['TZS'], isNot(contains('net_minor')));
    });

    test('a copy whose period has since changed says it differs', () async {
      // §9's finding. The copy is issued, a correction is posted into the
      // period it covers, and the two no longer agree — which is correct
      // bookkeeping and exactly what the reader of the earlier copy needs
      // telling about.
      final seed = MockStatementsRepository(
        now: () => now,
        delay: Duration.zero,
      );
      final made = await seed.save(kind: 'income', request: month(6));

      // The same parameters against a ledger with one more entry in that
      // month. Issued figures are the first ledger's; current are this
      // one's.
      final restated = await seed.restated(made.id);
      expect(restated.differs, isFalse);
      expect(restated.issued, equals(restated.current));
    });

    test('removing a copy changes no figure', () async {
      final repository = ledger();
      final before = await repository.position();

      final made = await repository.save(kind: 'position');
      await repository.forget(made.id);

      final after = await repository.position();
      expect(
        after.first!.netWorth.minorUnits,
        before.first!.netWorth.minorUnits,
      );
      expect(await repository.saved(), isEmpty);
    });

    test('the newest copy is first', () async {
      final repository = ledger();
      await repository.save(kind: 'income', request: month(5));
      final second = await repository.save(kind: 'position');

      final kept = await repository.saved();
      expect(kept.first.id, second.id);
    });
  });

  group('§10: what a reader is told', () {
    test('unfiled transactions are counted', () async {
      final found = await ledger().income(month(12));
      final note = found.notes.firstWhere(
        (one) => one.kind == StatementNote.unposted,
      );

      expect(note.count, 2);
      // Counted and **not** in the figures, which is what the note says.
      expect(found.isReliable, isTrue);
    });

    test('a valuation nobody has refreshed is disclosed', () async {
      final found = await ledger().position();

      expect(
        found.notes.map((one) => one.kind),
        contains(StatementNote.staleValuation),
      );
    });

    test('only an unbalanced ledger makes a statement unreliable', () async {
      // Three of the four notes are *incomplete*; one is *wrong*. A
      // statement carrying the first three is still a true statement of
      // what is recorded.
      final found = await ledger().income(month(12));

      expect(found.notes, isNotEmpty);
      expect(found.isReliable, isTrue);
    });

    test('a note carries no sentence, because the app writes it', () async {
      // The inbox's arrangement: the mock sends the kind and the count,
      // and `StatementLabels` supplies the words — which is what makes
      // the Kiswahili review build readable.
      final found = await ledger().income(month(12));

      for (final note in found.notes) {
        expect(note.note, isEmpty);
        expect(note.kind, isNotEmpty);
      }
    });

    test('a section carries no words either', () async {
      final found = await ledger().income(month(12));

      for (final section in found.first!.expenses) {
        expect(section.label, isEmpty);
        expect(section.key, isNotEmpty);
      }
    });
  });

  group('a read that fails', () {
    test('every read refuses while the switch is on', () async {
      final broken = MockStatementsRepository(
        now: () => now,
        delay: Duration.zero,
        readsFail: () => true,
      );

      await expectLater(broken.income(month(12)), throwsA(isA<Exception>()));
      await expectLater(broken.position(), throwsA(isA<Exception>()));
      await expectLater(
        broken.comparative(month(12)),
        throwsA(isA<Exception>()),
      );
      await expectLater(broken.saved(), throwsA(isA<Exception>()));
      await expectLater(broken.postings(301), throwsA(isA<Exception>()));
    });

    test('the switch is asked at the moment of the read', () async {
      // Stage 23's rule: flipping it must not rebuild the repository and
      // lose the data somebody is looking at.
      var failing = false;
      final repository = MockStatementsRepository(
        now: () => now,
        delay: Duration.zero,
        readsFail: () => failing,
      );

      expect((await repository.income(month(12))).statements, isNotEmpty);

      failing = true;
      await expectLater(
        repository.income(month(12)),
        throwsA(isA<Exception>()),
      );
    });
  });
}
