import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every async provider can be refreshed by something.
///
/// ## Why this gate exists
///
/// Four of the five root causes behind *"I have to do it twice"* were the
/// same defect wearing different clothes: a provider holding server data,
/// **not** `autoDispose`, watching nothing that a write touches. Riverpod
/// keeps such a value for the life of the process, so the figure a reader
/// saw before a write survived navigating away and coming back, and only
/// pull-to-refresh replaced it.
///
/// Each was found by reading the code, which is not a method that scales
/// and not one that runs on the next person's change. The defects were
/// also each *intended* to work — `revision.dart` promised that a write
/// moves "a balance", `WalletActions._reload` said "the meter" watched the
/// document list — so a comment is not evidence either. This asks the
/// question mechanically instead.
///
/// ## What counts as refreshable
///
/// A provider passes if it does any of:
///
/// * declares `autoDispose` — it is re-read next time a screen wants it;
/// * watches a revision counter (`core/providers/revision.dart`,
///   `storage_revision.dart`) — a write wakes it;
/// * watches another provider — whatever refreshes *that* refreshes this,
///   which is the transitive case a first version of this check missed and
///   reported seven false positives for;
/// * is invalidated by name somewhere in `lib/`;
/// * is a `Notifier`-backed provider with a method that re-reads, reached
///   as `x.notifier` — the recordings list and the meeting screens;
/// * is named in [staticByDesign] with a reason.
///
/// A provider that passes none of those is data nobody can refresh, and
/// the build fails naming it.
void main() {
  /// Reads that are **meant** to be fetched once, each with why.
  ///
  /// A vocabulary the server owns changes when the server is upgraded,
  /// not while somebody is filling in a form — `positionKindsProvider`
  /// says exactly that in its own docstring.
  const staticByDesign = <String, String>{
    'positionKindsProvider': 'a server vocabulary for pickers',
    'documentKindsProvider': 'a server vocabulary for pickers',
    'speechCapabilityProvider':
        'what this build and server can do, fixed for the session',
  };

  late Map<String, String> sources;

  setUpAll(() {
    sources = {};
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.split(Platform.pathSeparator).join('/');
      if (path.contains('/l10n/generated/')) continue;
      sources[path] = entity.readAsStringSync();
    }
  });

  test('every async provider has something that can refresh it', () {
    final everything = sources.values.join('\n');

    // `final x =` followed by an async provider type, allowing the line
    // break dartfmt puts in when the declaration is long.
    final declaration = RegExp(
      r'final (\w+) =\s*\n?\s*(Future|AsyncNotifier|Stream)Provider'
      r'((?:\.\w+)*)',
      multiLine: true,
    );

    final unrefreshable = <String>[];

    sources.forEach((path, source) {
      for (final match in declaration.allMatches(source)) {
        final name = match.group(1)!;
        final modifiers = match.group(3) ?? '';
        if (staticByDesign.containsKey(name)) continue;
        if (modifiers.contains('autoDispose')) continue;

        // The body, from the declaration to the closing of it. Bounded by
        // the next top-level `final` so one provider's body cannot lend
        // its watches to the next.
        final from = match.start;
        final nextDeclaration = source.indexOf('\nfinal ', match.end);
        final body = source.substring(
          from,
          nextDeclaration == -1 ? source.length : nextDeclaration,
        );

        final watchesSomething = RegExp(r'ref\.watch\(').hasMatch(body);
        final invalidated =
            everything.contains('invalidate($name') ||
            everything.contains('invalidate(\n        $name');
        final hasNotifier = everything.contains('$name.notifier');

        if (!watchesSomething && !invalidated && !hasNotifier) {
          unrefreshable.add('$path: $name');
        }
      }
    });

    expect(
      unrefreshable,
      isEmpty,
      reason:
          'These hold server data that nothing can refresh, so the first '
          'value read is shown for the life of the process. Give it a '
          'revision to watch, invalidate it from the write that changes '
          'it, make it autoDispose, or name it in `staticByDesign` with a '
          'reason:\n  ${unrefreshable.join('\n  ')}',
    );
  });

  test('and every exemption still names a provider that exists', () {
    // An exemption for a provider that has been renamed is an exemption
    // that has silently stopped exempting — and, worse, one that would go
    // on excusing a *new* provider that happened to take the old name.
    final everything = sources.values.join('\n');

    for (final name in staticByDesign.keys) {
      expect(
        everything.contains('final $name ='),
        isTrue,
        reason: '$name is exempted and no longer exists',
      );
    }
  });
}
