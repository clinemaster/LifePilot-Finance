import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A test never reaches a device.
///
/// Phase 2 Stage 40, risk **R83**.
///
/// ## Why this is a gate and not a fix
///
/// Six seams exist so that a test need not reach the microphone, the
/// camera, the notification tray, the speaker or a browser — and each
/// is chosen by a `--dart-define` whose **absence** selects the device
/// implementation. A test passes no defines. So four of the six
/// resolved to the real thing in every widget test that did not
/// override them: `DeviceSpeechService`, `DeviceDocumentPicker`,
/// `DeviceAudioRecorder` and `LocalDeviceNotifier` — the last with no
/// fake branch in `lib/` at all.
///
/// Each feature's harness overrode its own seam and nothing else, which
/// is right while a harness opens only its own screens. `L10nHarness`
/// opens **every** screen, so the Kiswahili sweep had been pumping the
/// voice entry, the recorder and a new scan against platform channels
/// with nothing behind them since Stage 32.
///
/// **Nothing could have caught that at runtime**, which is the finding
/// R83 records and the reason this file reads source instead of
/// behaviour: a channel answers *after the test body ends*, and an
/// error that lands then is reported by nothing. A test whose platform
/// call failed a moment after it finished looks exactly like one that
/// passed. Stage 39 found the tray by accident — its sweep drains time
/// before finishing, for an unrelated reason.
///
/// So the rule is structural. A harness that boots the app takes
/// `deviceSeams()`, and this fails the build when one does not.
void main() {
  /// Where the one list of fakes lives.
  const helper = 'test/core/device_seams.dart';

  /// Providers in `lib/` that can resolve to a device implementation.
  ///
  /// Read from the source rather than listed here, because a seventh
  /// seam added later is exactly the thing a hand-written list would
  /// miss. The shape is the one `CLAUDE.md` describes: a provider whose
  /// body names a `Device*` or `Local*` class.
  late final Set<String> seams;

  /// Harness files that pump the real app.
  late final List<File> harnesses;

  late final String list;

  setUpAll(() {
    seams = {};
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();

      // Each provider's body, read by balancing its own brackets rather
      // than by a regex that stops at the first `);` — the first
      // version of this did that and reported `walletRepositoryProvider`
      // as a seam, having run past the end of it into the one below.
      for (final match in RegExp(
        // `<[^>]*>` and not `<\w+>`: a type argument is not always one
        // word. `Provider<TranscriptionStream Function()>` has a space
        // and brackets in it, and the narrower pattern missed the
        // provider entirely — so a seam that **was** in `lib/` was
        // reported as no longer being one (Release 2 Phase O).
        r'final (\w+Provider) = Provider(?:\.autoDispose)?(?:<[^>]*>)?\(',
      ).allMatches(source)) {
        var depth = 0;
        var at = match.end - 1;
        for (; at < source.length; at++) {
          final char = source[at];
          if (char == '(') depth++;
          if (char == ')') depth--;
          if (depth == 0) break;
        }
        final body = source.substring(match.end, at);
        if (RegExp(r'(?:Device|Local)[A-Z]\w*\(').hasMatch(body)) {
          seams.add(match.group(1)!);
        }
      }
    }

    harnesses = [
      for (final entity in Directory('test').listSync(recursive: true))
        if (entity is File &&
            entity.path.endsWith('.dart') &&
            // Not this file. It names the thing it looks for, so it
            // matches its own search — which is harmless until a test
            // counts occurrences, and then it reports itself for
            // spreading the list eight times.
            !entity.path.endsWith('seam_coverage_test.dart') &&
            entity.readAsStringSync().contains('const LifePilotApp()'))
          entity,
    ];

    list = File(helper).readAsStringSync();
  });

  test('every device seam is in the one list of fakes', () {
    // The half that rots quietest: a seventh seam, with five harnesses
    // overriding six things and nobody noticing the seventh.
    expect(
      seams,
      isNotEmpty,
      reason: 'no device seams found, so this test proves nothing',
    );

    final missing = [
      for (final seam in seams)
        if (!list.contains('$seam.overrideWithValue')) seam,
    ]..sort();

    expect(
      missing,
      isEmpty,
      reason:
          'a provider that can resolve to a device implementation and is '
          'not in `$helper`. A test that reaches it talks to a platform '
          'channel, and nothing will tell you: the channel answers after '
          'the test body ends',
    );
  });

  test('and the list names nothing that is not a seam', () {
    // The other direction, so a seam that stops being one — a provider
    // deleted, or a device implementation removed — does not leave an
    // override nobody can explain.
    for (final match in RegExp(
      r'(\w+Provider)\.overrideWithValue',
    ).allMatches(list)) {
      expect(
        seams,
        contains(match.group(1)),
        reason: '${match.group(1)} is no longer a device seam',
      );
    }
  });

  test('every harness that boots the app takes them', () {
    expect(
      harnesses,
      isNotEmpty,
      reason: 'no harnesses found, so this test proves nothing',
    );

    final bare = [
      for (final harness in harnesses)
        if (!harness.readAsStringSync().contains('deviceSeams('))
          harness.path.replaceAll(r'\', '/'),
    ]..sort();

    expect(
      bare,
      isEmpty,
      reason:
          'a harness that pumps `LifePilotApp` without `deviceSeams()`. '
          'Every screen it can open is reachable through the app\'s own '
          'wiring, so a seam it does not override is a platform channel '
          'one route away',
    );
  });

  test('a harness that wants a particular fake passes it through', () {
    // There is exactly one override per provider, so there is never a
    // question about which one wins — and Riverpod does not leave it to
    // taste: a container given two overrides of one provider **throws**
    // (*"Tried to override a provider twice within the same
    // container"*). So this is a build failure waiting to happen rather
    // than a style rule.
    for (final harness in harnesses) {
      final source = harness.readAsStringSync();
      for (final seam in seams) {
        expect(
          source.contains('$seam.overrideWithValue'),
          isFalse,
          reason:
              '${harness.path} overrides $seam itself. Pass the fake to '
              '`deviceSeams(...)` instead — see its docstring',
        );
      }
    }
  });

  test('and takes them exactly once', () {
    // The first version of this gate checked for a doubled *provider*
    // and not for a doubled *list*, and the hole was not theoretical: a
    // generator script re-run over already-patched files put
    // `...deviceSeams()` into three harnesses twice, and 217 tests
    // failed with Riverpod's own assertion. The gate had been green.
    for (final harness in harnesses) {
      final uses = RegExp(
        r'deviceSeams\(',
      ).allMatches(harness.readAsStringSync()).length;
      expect(
        uses,
        lessThan(2),
        reason:
            '${harness.path} spreads `deviceSeams()` $uses times, and a '
            'container given one provider twice throws',
      );
    }
  });

  test('and nothing anywhere else overrides a seam', () {
    // Not only the files that boot the app: a harness takes extra
    // overrides from its callers, so a test file that hands one in
    // lands in the same container and throws the same way. The five
    // files that legitimately override a seam build **their own**
    // container for a unit test and are named here with the reason.
    //
    // This table is also how a gate gets neutered. The first version of
    // it exempted `live_notifications_test.dart` on a reason I had not
    // checked — *"builds its own container"* — and that file passes its
    // override **into `LiveHarness`**, which is the case the test
    // exists for. Thirty-one tests failed on Riverpod's assertion with
    // the gate green. An exemption needs reading, not guessing.
    const ownContainer = <String, String>{
      'test/core/link_opener_test.dart':
          'the seam is the subject: it asserts what `openLink` does with '
          'each outcome',
      'test/meetings/recorder_test.dart':
          'the microphone is the subject, and the one caller of `start` '
          'is what architecture_test.dart guards',
      'test/notes/reminders_test.dart':
          'asserts which alarms are laid, which is the tray fake’s whole '
          'purpose',
      'test/notifications/inbox_test.dart':
          'drives permission states the switch cannot reach',
      'test/core/device_seams.dart': 'is the list',
      'test/meetings/live_controller_test.dart':
          'drives the live controller through the providers rather than '
          'a harness — the wiring is the subject, which is what a widget '
          'test going through `deviceSeams()` cannot reach',
      'test/voice/dictation_controller_test.dart':
          'the same, for dictation: the microphone and the socket are what '
          'the controller is being held to — that pausing withholds audio '
          'and that a blocked microphone never reaches `listening` — and '
          'neither is observable from a widget test',
      'test/meetings/upload_queue_test.dart':
          'overrides it with the **device** implementation on a temporary '
          'directory, because the sealing is the subject: a fake vault '
          'would be a second implementation of the one thing that file '
          'exists to check',
    };

    final stray = <String>[];
    for (final entity in Directory('test').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (ownContainer.containsKey(path)) continue;

      final source = entity.readAsStringSync();
      for (final seam in seams) {
        if (source.contains('$seam.overrideWithValue')) {
          stray.add('$path ($seam)');
        }
      }
    }

    expect(
      stray..sort(),
      isEmpty,
      reason:
          'a seam overridden outside `deviceSeams()`. If the file builds '
          'its own container for a unit test, name it in `ownContainer` '
          'with the reason; if it goes through a harness, pass the fake '
          'to `deviceSeams(...)`',
    );
  });

  test('and every file named as having its own container still exists', () {
    // The half that rots: an entry pointing at a deleted test.
    for (final path in <String>[
      'test/core/link_opener_test.dart',
      'test/meetings/recorder_test.dart',
      'test/notes/reminders_test.dart',
      'test/notifications/inbox_test.dart',
    ]) {
      expect(File(path).existsSync(), isTrue, reason: '$path is gone');
    }
  });
}
