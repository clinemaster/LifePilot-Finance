import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A privacy claim has to be true of the build it is shown in.
///
/// Four screens told the user their records never left the phone. Three
/// of them said it unconditionally, and the flattest — "No server has
/// them, because there is no server yet" — was shown verbatim by a build
/// that posts every transaction to a server. The claims were written
/// when they were true and nothing made them follow the build.
///
/// This reads the source rather than rendering, because the property is
/// "no screen states this without checking", and a widget test can only
/// ever cover the configurations somebody remembered to pump.
void main() {
  /// Strings that assert data stays on the device. Each must be used
  /// only behind a check on whether a server is configured.
  const deviceOnlyClaims = <String>[
    'txnDeviceOnlyNotice',
    'secOnThisPhoneBody',
    'settingsSignOutBody',
    'onbPrivacyStorageDevice',
  ];

  /// What a guard looks like at the call site. `isUsable` is
  /// `ApiConfig`'s own answer to "should this app talk to a server";
  /// `hasServer` is the flag the welcome screen passes down.
  final guard = RegExp(r'isUsable|hasServer');

  List<File> screenFiles() => Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .where((f) => !f.path.contains('l10n'))
      .toList();

  group('every claim that data stays on the phone', () {
    for (final claim in deviceOnlyClaims) {
      test('$claim is only shown behind a server check', () {
        final offenders = <String>[];

        for (final file in screenFiles()) {
          final source = file.readAsStringSync();
          if (!source.contains(claim)) continue;

          // The guard has to be in the same file. Crude on purpose: a
          // claim and its condition belong together, and a check three
          // files away is one nobody will notice when they move the
          // widget.
          if (!guard.hasMatch(source)) {
            offenders.add(file.path);
          }
        }

        expect(
          offenders,
          isEmpty,
          reason:
              '$claim is stated without checking whether a server is '
              'configured. With one, it is false.',
        );
      });
    }

    test('each has a counterpart for the build that does have a server', () {
      final arb = File('lib/l10n/app_en.arb').readAsStringSync();

      for (final key in [
        'txnServerNotice',
        'secOnServerBody',
        'settingsSignOutServerBody',
        'onbPrivacyStorageServer',
      ]) {
        expect(
          arb.contains('"$key"'),
          isTrue,
          reason: '$key is missing, so some build has nothing true to say',
        );
      }
    });

    test('and Kiswahili has every one of them too', () {
      // A privacy claim that falls back to English is a claim the reader
      // cannot check.
      final sw = File('lib/l10n/app_sw.arb').readAsStringSync();

      for (final key in [
        ...deviceOnlyClaims,
        'txnServerNotice',
        'secOnServerBody',
        'settingsSignOutServerBody',
        'onbPrivacyStorageServer',
      ]) {
        expect(sw.contains('"$key"'), isTrue, reason: '$key missing in sw');
      }
    });
  });
}
