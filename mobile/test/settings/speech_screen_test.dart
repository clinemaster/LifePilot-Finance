import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/speech/domain/model_download.dart';
import 'package:lifepilot_finance/core/speech/presentation/model_download_controller.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/settings/presentation/screens/speech_screen.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';

import 'harness.dart';

/// The one screen where somebody decides to spend 69 MB.
///
/// What these hold is §4's reading of *do not download automatically*:
/// the size is on screen before anything starts, nothing moves until a
/// tap, it can be stopped, and it can be taken back off the phone.
void main() {
  Future<void> open(
    WidgetTester tester, {
    ModelDownloadState? state,
  }) async {
    await SettingsHarness.pump(
      tester,
      route: Routes.settingsSpeech,
      // `deviceSeams` already fakes the downloader — overriding it again
      // here is the double-override the seam gate exists to forbid.
      extra: [
        if (state != null)
          modelDownloadProvider.overrideWith(() => _Fixed(state)),
      ],
    );
    await tester.pump();
  }

  testWidgets('says the recognition is on the phone, before anything else',
      (tester) async {
    await open(tester);

    // The claim the whole feature rests on, in a place somebody who did
    // not read a design document can find it.
    expect(find.textContaining('on your phone'), findsOneWidget);
    expect(find.textContaining('never sent'), findsOneWidget);
  });

  testWidgets('offers the model with its size, and does not start',
      (tester) async {
    await open(
      tester,
      state: const ModelDownloadState(
        phase: DownloadPhase.offered,
        total: 69 * 1024 * 1024,
      ),
    );

    expect(find.textContaining('69 MB'), findsOneWidget);
    expect(find.text('Download English model'), findsOneWidget);
    // Nothing is in flight: there is no way to stop something that has
    // not begun.
    expect(find.text('Stop the download'), findsNothing);
  });

  testWidgets('a download in flight shows progress and a way out',
      (tester) async {
    await open(
      tester,
      state: const ModelDownloadState(
        phase: DownloadPhase.downloading,
        received: 30 * 1024 * 1024,
        total: 69 * 1024 * 1024,
        fileIndex: 4,
        fileCount: 4,
      ),
    );

    expect(find.textContaining('30 MB'), findsOneWidget);
    expect(find.text('Stop the download'), findsOneWidget);
    expect(find.byType(AppProgressBar), findsOneWidget);
    // Not offered again while it is running.
    expect(find.text('Download English model'), findsNothing);
  });

  testWidgets('an installed model offers to be removed', (tester) async {
    await open(
      tester,
      state: const ModelDownloadState(
        phase: DownloadPhase.ready,
        received: 69 * 1024 * 1024,
        total: 69 * 1024 * 1024,
      ),
    );

    expect(find.text('Remove the model'), findsOneWidget);
    expect(find.text('Download English model'), findsNothing);
  });

  testWidgets('each failure says what to do about it', (tester) async {
    await open(
      tester,
      state: const ModelDownloadState(
        phase: DownloadPhase.failed,
        blocker: DownloadBlocker.noRoom,
      ),
    );

    // Not a generic *something went wrong*: running out of space and
    // losing the connection lead somewhere different.
    expect(find.textContaining('not enough room'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('a cancelled download kept nothing, and says so',
      (tester) async {
    await open(
      tester,
      state: const ModelDownloadState(phase: DownloadPhase.cancelled),
    );

    expect(find.textContaining('Nothing was kept'), findsOneWidget);
  });

  testWidgets('Kiswahili is explained rather than silently missing',
      (tester) async {
    await open(tester);

    // §6 asks for limitations documented honestly. A language that
    // works for dictation and not for live meetings is exactly the kind
    // of thing somebody would otherwise read as a bug.
    expect(find.textContaining('Kiswahili'), findsWidgets);
  });

  group('megabytes', () {
    test('rounds to whole units, because a progress line is read', () {
      // A number, not a sentence: the unit is a catalogue key, so a
      // Kiswahili screen cannot end up with an English one.
      expect(megabytes(69 * 1024 * 1024), 69);
      expect(megabytes(0), 0);
      // 1.6 MB rounds up rather than truncating to 1.
      expect(megabytes((1.6 * 1024 * 1024).round()), 2);
    });
  });
}

/// A controller pinned to one state, so a screen can be drawn in each of
/// them without driving a download to get there.
class _Fixed extends ModelDownloadController {
  _Fixed(this.fixed);

  final ModelDownloadState fixed;

  @override
  ModelDownloadState build() => fixed;
}
