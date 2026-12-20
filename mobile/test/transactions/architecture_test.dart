import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Rule 1, enforced rather than remembered.
///
/// `docs/FLUTTER_ARCHITECTURE.md` states the governing constraint — the
/// Flutter app is a presentation client with no financial engine — and
/// offers a review heuristic: *a Dart file that applies `+`, `-` or `/` to
/// a `*Cents` value is a defect unless it is laying out a chart bar.*
///
/// A heuristic only works while someone remembers to apply it. This test
/// applies it on every run, because the failure it guards against is
/// quiet: a widget that sums its own totals keeps working, looks correct,
/// and only diverges from the Python reporting layer months later, over
/// one of the six conventions that layer encodes.
///
/// The exemptions below are deliberate and few. Each names why.
void main() {
  /// Amount arithmetic: a `minorUnits` access next to an operator.
  final arithmetic = RegExp(
    r'minorUnits\s*[-+*/]|[-+*/]\s*\w*\.minorUnits|minorUnits\s*[-+]=',
  );

  /// Folding over amounts, which is summing by another name.
  final folding = RegExp(r'\.(fold|reduce)\s*[(<][^;]*minorUnits');

  /// Files allowed to do it, and the reason.
  const exempt = <String, String>{
    // Stands in for the reporting API. Deleted in Phase 13, sums and all.
    'mock_transaction_repository.dart':
        'plays the server while the data is mocked',
    // The value type itself: formatting an amount means splitting it into
    // whole and fractional parts.
    'money.dart': 'formats amounts, which requires dividing them',
    // Derives reports from recorded transactions. Stands in for the
    // reporting API; replaced in Phase 13 along with its arithmetic.
    'mock_report_repository.dart':
        'plays the reporting API while the data is mocked',
    // Measures budgets against recorded spending. Stands in for the
    // server; replaced in Phase 13 along with its arithmetic.
    'mock_budget_repository.dart': 'measures budgets while the data is mocked',
    // Measures goals against their own movements. Stands in for the
    // server; replaced in Phase 16 along with its arithmetic.
    'mock_savings_repository.dart':
        'measures savings goals while the data is mocked',
    // Reads amounts out of spoken sentences — "elfu arobaini na tano" is
    // 45,000, and working that out is arithmetic. Stands in for the
    // extraction service; replaced in Phase 17.
    'transcript_reader.dart': 'reads amounts out of speech while it is mocked',
    // Works out shares, differences and what is left over so the
    // assistant can say them in a sentence. Stands in for the assistant
    // service; replaced in Phase 18.
    'mock_assistant_repository.dart':
        'answers questions about amounts while it is mocked',
    // Charts turn a value into a pixel, which the heuristic exempts.
    'charts.dart': 'lays out chart marks',
    // Release 2 Phase I. Keeps a real double-entry ledger while there is
    // no server — the totals, the net worth and whether the accounting
    // equation holds all come out of the postings, which is the whole
    // reason a screen in a mock build is worth reviewing. Held to the
    // server's answers by `test/position/mock_position_repository_test.dart`.
    'mock_position_repository.dart': 'keeps a ledger while the data is mocked',
    // Release 2 Phase K. Sums dated postings into statements while there
    // is no server — the subtotals, the totals, the net, the net worth
    // and §6's percentage all come out of those postings, and a mock that
    // held finished statements instead would let every screen in that
    // feature be reviewed against arithmetic that does not ship. Held to
    // the server's answers by
    // `test/statements/mock_statements_repository_test.dart`.
    //
    // The gate caught two lines of it and not the rest, which is worth
    // knowing about the heuristic: `_change` writes `today.minorUnits -
    // was.minorUnits` on one line and the section sums write
    // `spent += section.total.minorUnits` — and only the first shape
    // matches. An exemption by file is the honest answer either way.
    'mock_statements_repository.dart':
        'sums postings into statements while the data is mocked',
  };

  test('no arithmetic on amounts outside the places allowed to do it', () {
    final offenders = <String>[];

    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;

      final name = entity.uri.pathSegments.last;
      if (exempt.containsKey(name)) continue;

      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];

        // Comments explain the rule often enough to trip a naive scan.
        final code = line.trim();
        if (code.startsWith('//') || code.startsWith('///')) continue;

        if (arithmetic.hasMatch(line) || folding.hasMatch(line)) {
          offenders.add('${entity.path}:${i + 1}  ${code.trim()}');
        }
      }
    }

    expect(
      offenders,
      isEmpty,
      reason:
          'These lines do arithmetic on money, which belongs on the server '
          '(architecture Rule 1). If one of them genuinely must, add it to '
          'the exemption list above with a reason.\n\n'
          '${offenders.join('\n')}',
    );
  });

  test('the exemption list does not rot', () {
    // An exemption naming a file that no longer exists is a licence nobody
    // is using, and the next person will assume it is still needed.
    final names = <String>{
      for (final entity in Directory('lib').listSync(recursive: true))
        if (entity is File && entity.path.endsWith('.dart'))
          entity.uri.pathSegments.last,
    };

    for (final exemption in exempt.keys) {
      expect(
        names,
        contains(exemption),
        reason: '$exemption is exempt but no longer exists',
      );
    }
  });
}
