import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Rule 1 for the Smart Meeting Recorder, and §8.6's prohibition, both
/// enforced rather than remembered.
///
/// `test/wallet/architecture_test.dart` does the first of these for dates
/// and bytes. This module has a third thing to guard, and it is the one
/// the directive is emphatic about: **nothing may start recording except
/// the path that asked for consent.**
void main() {
  /// Working out a duration rather than reading the one that was sent.
  ///
  /// Every figure in this feature is the server's **except** the elapsed
  /// clock while capture is live, which the phone owns because the server
  /// has no decoder — so `recorder.dart` is exempt and nothing else is.
  final timeArithmetic = RegExp(
    r'\.difference\s*\(|\.inSeconds\b|\.inMinutes\b|'
    r'(endMs|startMs|durationMs|elapsedMs|byteSize)\s*[-+*/]|'
    r'[-+*/]\s*\w*\.(endMs|startMs|durationMs|elapsedMs|byteSize)',
  );

  /// Counting items rather than reading `counts`.
  ///
  /// The minutes payload carries the server's figures, and a screen that
  /// folded over the list to get them would be holding a second copy of
  /// the rule — which is exactly the defect Rule 1 names.
  ///
  /// **`.length` for an `itemCount` is not this.** Telling a `ListView`
  /// how many rows are on the page it was handed is laying out a list,
  /// which is the same exemption Rule 1 makes for laying out a chart bar.
  /// What is forbidden is deriving a *figure somebody reads* — how many
  /// actions are still open — from the rows, when the server sent it.
  final countsItself = RegExp(
    r'\.(items|segments|recordings)\s*\.\s*(where|fold|reduce)|'
    r'\.items\s*\.\s*length',
  );

  /// Files allowed to do it, and why.
  const exempt = <String, String>{
    // Plays the server while there is no server: it computes the counts,
    // the states and the extractive draft so every screen has something
    // true to show in a mock build. Checked against the real endpoints by
    // `tests/test_api_recordings.py`.
    'mock_meetings_repository.dart': 'plays the server while the data is mocked',
    // Release 2 Phase N. Plays the **provider** while there is nothing to
    // stream to: it invents the token timestamps for a canned meeting, so
    // it is the *source* of those figures rather than a screen working out
    // one the server already sent. That is the distinction this gate is
    // about, and it is the same exemption the mock repository has one line
    // above for the same reason.
    'fake_transcription_stream.dart': 'plays the provider while there is no socket',
    // Owns the one clock the app is allowed: how long capture has been
    // running. The server has no decoder, so the phone is the only thing
    // that knows — see `CaptureProgress.elapsedMs`.
    'recorder.dart': 'counts the elapsed time while recording',
    // Turns milliseconds into `12:34` and bytes into `18 MB`. A format,
    // not a derivation — see the functions' own docstrings.
    'meeting_widgets.dart': 'formats a duration, which requires dividing it',
    // Shows the recording's size, which means dividing its byte count.
    'recording_detail_screen.dart': 'formats a byte size',
    // Reads the plugin's amplitude in dBFS and maps it to 0..1 for an
    // indicator's animation. Not a figure anybody acts on.
    'device_audio_recorder.dart': 'maps a level for an animation',
  };

  List<File> dartFilesIn(String folder) => [
    for (final entity in Directory(folder).listSync(recursive: true))
      if (entity is File && entity.path.endsWith('.dart')) entity,
  ];

  test('no time or size arithmetic above the repository', () {
    final offenders = <String>[];

    for (final file in dartFilesIn('lib/features/meetings')) {
      final name = file.uri.pathSegments.last;
      if (exempt.containsKey(name)) continue;

      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final code = lines[i].trim();
        // The comments explain the rule often enough to trip a naive
        // scan.
        if (code.startsWith('//') || code.startsWith('///')) continue;

        if (timeArithmetic.hasMatch(code)) {
          offenders.add('${file.path}:${i + 1}  $code');
        }
      }
    }

    expect(
      offenders,
      isEmpty,
      reason:
          'these work out a figure the server already sent:\n'
          '${offenders.join('\n')}',
    );
  });

  test('no screen counts what the server counted', () {
    final offenders = <String>[];

    for (final file in dartFilesIn('lib/features/meetings')) {
      final name = file.uri.pathSegments.last;
      if (exempt.containsKey(name)) continue;

      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final code = lines[i].trim();
        if (code.startsWith('//') || code.startsWith('///')) continue;

        if (countsItself.hasMatch(code)) {
          offenders.add('${file.path}:${i + 1}  $code');
        }
      }
    }

    expect(
      offenders,
      isEmpty,
      reason:
          'read `counts` from the payload instead:\n${offenders.join('\n')}',
    );
  });

  test('the exemptions all still exist', () {
    // An exemption for a file that has been renamed is an exemption that
    // silently covers nothing, which is how this kind of test rots.
    final present = {
      for (final file in dartFilesIn('lib')) file.uri.pathSegments.last,
    };

    for (final name in exempt.keys) {
      expect(present, contains(name), reason: '$name no longer exists');
    }
  });

  test('only the consent path reaches the microphone', () {
    // §8.6's fourth requirement: *no background start, no scheduled
    // start, and no API that begins a recording.* Capture starts from a
    // tap on the consent notice and from nowhere else.
    //
    // So `AudioRecorder.start` has exactly one caller in the whole app,
    // and it is `consentGiven`.
    final callers = <String>[];

    for (final file in dartFilesIn('lib')) {
      final name = file.uri.pathSegments.last;
      // The seam declares it; the two implementations are it.
      if (name == 'audio_recorder.dart' ||
          name == 'device_audio_recorder.dart' ||
          name == 'fake_audio_recorder.dart') {
        continue;
      }

      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final code = lines[i].trim();
        if (code.startsWith('//') || code.startsWith('///')) continue;
        if (code.contains('_recorder.start(') ||
            code.contains('recorder.start(')) {
          callers.add('${file.path}:${i + 1}  $code');
        }
      }
    }

    expect(
      callers.length,
      1,
      reason:
          'the microphone may be opened from one place, after consent:\n'
          '${callers.join('\n')}',
    );
    expect(callers.single, contains('recorder.dart'));
  });

  test('and that caller is guarded by the asking state', () {
    // The guard itself, read from the source: `consentGiven` returns
    // early unless the notice is on screen. A refactor that dropped that
    // line would leave a path from a button straight to the microphone.
    final source = File(
      'lib/features/meetings/presentation/providers/recorder.dart',
    ).readAsStringSync();

    final at = source.indexOf('Future<void> consentGiven');
    expect(at, greaterThan(0), reason: 'consentGiven has been renamed');

    final body = source.substring(at, source.indexOf('_startClock();', at));
    expect(
      body,
      contains('state.state != CaptureState.askingConsent'),
      reason: 'consentGiven must refuse unless the notice was shown',
    );
  });

  test('no screen decides whether a transcript may be retried', () {
    // `TranscriptionState.mayBeRetried` and `MeetingCode.meansNever` are
    // the two places that answer it. A screen comparing states itself
    // would eventually offer *try again* for a recording with no speech
    // in it, which spends somebody's allowance on the same answer.
    final offenders = <String>[];
    final decides = RegExp(
      r'TranscriptionState\.(unsupported|failed)\s*(==|!=)|'
      r'(==|!=)\s*TranscriptionState\.(unsupported|failed)',
    );

    for (final file in dartFilesIn('lib/features/meetings/presentation')) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final code = lines[i].trim();
        if (code.startsWith('//') || code.startsWith('///')) continue;
        // A `switch` arm naming a state is drawing it, not deciding
        // about it.
        if (code.contains('=>')) continue;
        if (decides.hasMatch(code)) {
          offenders.add('${file.path}:${i + 1}  $code');
        }
      }
    }

    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });

  test('the design system is the only place with a meeting icon', () {
    // `Icons.` not reached through `AppIcons`. The same rule every other
    // feature follows: a screen needing an icon the system lacks adds it
    // there, so the next screen inherits it.
    final bareIcons = RegExp(r'(?<!App)Icons\.');
    final offenders = <String>[];

    for (final file in dartFilesIn('lib/features/meetings')) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final code = lines[i].trim();
        if (code.startsWith('//') || code.startsWith('///')) continue;
        if (bareIcons.hasMatch(code)) {
          offenders.add('${file.path}:${i + 1}  $code');
        }
      }
    }

    expect(
      offenders,
      isEmpty,
      reason:
          'use AppIcons, and add to it what it lacks:\n${offenders.join('\n')}',
    );
  });

  test('nothing in the module writes audio anywhere but the store', () {
    // Decision D123, with more at stake than a scan: a meeting holds
    // other people's voices, so the bytes live in memory between
    // stopping and uploading and nowhere else. The one file allowed to
    // touch the filesystem is the recorder implementation, which reads
    // the plugin's temporary file and deletes it.
    final offenders = <String>[];
    final persists = RegExp(
      r"\bFile\s*\(|writeAsBytes|getApplicationDocuments|"
      r"keyValueStore|KeyValueStore|CredentialStore",
    );

    for (final file in dartFilesIn('lib/features/meetings')) {
      if (file.uri.pathSegments.last == 'device_audio_recorder.dart') continue;

      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final code = lines[i].trim();
        if (code.startsWith('//') || code.startsWith('///')) continue;
        if (persists.hasMatch(code)) {
          offenders.add('${file.path}:${i + 1}  $code');
        }
      }
    }

    expect(
      offenders,
      isEmpty,
      reason:
          'a meeting is never written to this phone:\n${offenders.join('\n')}',
    );
  });
}
