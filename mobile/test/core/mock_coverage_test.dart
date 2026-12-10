import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A feature that can talk to the server can be run without one.
///
/// Phase 2 Stage 28, closing risk **R48**. `CLAUDE.md` has stated the
/// rule since the Flutter app had three features — *every feature has two
/// repositories, `api_*` and `mock_*`, selected by whether
/// `API_BASE_URL` was compiled in; when adding a feature, both sides move
/// together* — and the notifications feature had one. It shipped that way
/// for twenty stages.
///
/// ## Why no existing gate caught it
///
/// `test/core/broken_reads_test.dart` asks whether every mock can fail a
/// read. It walks the **mocks that exist**, so a feature with no mock at
/// all is invisible to it: the stage that wrote it counted *three of
/// twelve* and the thirteenth was not in the denominator. A gate that
/// enumerates the answers cannot see a missing question, which is the
/// class of mistake this file exists for.
///
/// So this one walks the **features** instead, and asks the question from
/// the server's side: if anything under `data/` holds an `ApiClient`,
/// there is a screen somewhere that needs a backend — and a reviewer
/// without one has to be able to look at it.
void main() {
  /// Features whose `data/` deliberately has no mock repository, and why.
  ///
  /// Empty, and that is the point: it is here so the next person has
  /// somewhere to write a reason instead of quietly leaving a feature
  /// unreviewable.
  const exempt = <String, String>{};

  late final List<Directory> features;

  setUpAll(() {
    features = [
      for (final entity in Directory('lib/features').listSync())
        if (entity is Directory) entity,
    ];
  });

  /// The `data/` files of one feature.
  List<File> dataFiles(Directory feature) {
    final data = Directory('${feature.path}/data');
    if (!data.existsSync()) return const [];
    return [
      for (final entity in data.listSync(recursive: true))
        if (entity is File && entity.path.endsWith('.dart')) entity,
    ];
  }

  String nameOf(Directory feature) => feature.uri.pathSegments
      .lastWhere((segment) => segment.isNotEmpty);

  test('every feature that reaches the server has a mock as well', () {
    final unreviewable = <String>[];

    for (final feature in features) {
      final name = nameOf(feature);
      if (exempt.containsKey(name)) continue;

      final files = dataFiles(feature);
      final reachesServer = files.any(
        (file) => file.readAsStringSync().contains('ApiClient'),
      );
      if (!reachesServer) continue;

      final hasMock = files.any(
        (file) => file.uri.pathSegments.last.startsWith('mock_'),
      );
      if (!hasMock) unreviewable.add(name);
    }

    expect(
      unreviewable,
      isEmpty,
      reason:
          'a feature with a server side and no mock is a feature whose '
          'screens can only be looked at against a running backend — '
          'write the mock, or name the feature in `exempt` with a reason',
    );
  });

  test('and the mock is the one its own providers choose', () {
    // The half that rots. A mock nothing selects is the same defect
    // wearing a file that looks like the fix — and `notifications` was
    // very nearly that: the provider it belongs to answered null without
    // a server, so writing the class would have changed nothing.
    final orphans = <String>[];

    for (final feature in features) {
      final providers = Directory('${feature.path}/presentation/providers');

      for (final file in dataFiles(feature)) {
        if (!file.uri.pathSegments.last.startsWith('mock_')) continue;

        final declared = RegExp(
          r'class (Mock\w+)',
        ).firstMatch(file.readAsStringSync())?.group(1);
        if (declared == null) continue;

        final wired =
            providers.existsSync() &&
            providers.listSync(recursive: true).whereType<File>().any(
              (candidate) =>
                  candidate.path.endsWith('.dart') &&
                  candidate.readAsStringSync().contains(declared),
            );

        if (!wired) orphans.add('${nameOf(feature)}: $declared');
      }
    }

    expect(
      orphans,
      isEmpty,
      reason: 'written and never selected, so no build ever runs it',
    );
  });

  test('every exemption still names a feature', () {
    final present = {for (final feature in features) nameOf(feature)};

    for (final name in exempt.keys) {
      expect(present, contains(name), reason: '$name no longer exists');
    }
  });
}
