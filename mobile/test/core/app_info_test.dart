import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/config/app_info.dart';

/// The version the app shows against the version it was built as.
///
/// `AppInfo` carried a note saying it was kept beside `pubspec.yaml` by
/// hand, which is an honest way of saying it will eventually be wrong.
/// A version that is one release behind is the kind of thing nobody
/// notices until a bug report quotes it, so it is checked here rather
/// than remembered.
void main() {
  group('the version the app reports', () {
    late String pubspec;

    setUpAll(() {
      pubspec = File('pubspec.yaml').readAsStringSync();
    });

    ({String version, String build}) fromPubspec() {
      final line = pubspec
          .split('\n')
          .map((l) => l.trimRight())
          .firstWhere(
            (l) => l.startsWith('version:'),
            orElse: () => '',
          );
      expect(line, isNotEmpty, reason: 'pubspec.yaml has no version:');

      final value = line.substring('version:'.length).trim();
      final parts = value.split('+');
      expect(
        parts.length,
        2,
        reason: 'expected "<version>+<build>", got "$value"',
      );
      return (version: parts[0], build: parts[1]);
    }

    test('matches pubspec.yaml', () {
      final declared = fromPubspec();

      expect(AppInfo.version, declared.version);
      expect(AppInfo.build, declared.build);
    });

    test('is two parts, so the wording can be translated around them', () {
      // Joined here it read "1.0.0 (build 1)" in Kiswahili too. The
      // parts stay apart and `appVersionDisplay` does the joining.
      expect(AppInfo.version, isNotEmpty);
      expect(AppInfo.build, isNotEmpty);
      expect(AppInfo.version, isNot(contains('build')));
      expect(AppInfo.build, isNot(contains('build')));
    });
  });
}
