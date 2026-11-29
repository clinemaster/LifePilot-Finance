import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/router/app_router.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/voice/domain/speech_service.dart';
import 'package:lifepilot_finance/features/voice/domain/voice_language.dart';
import 'package:lifepilot_finance/features/voice/domain/voice_session.dart';
import 'package:lifepilot_finance/features/voice/presentation/providers/voice_providers.dart';
import 'package:lifepilot_finance/features/voice/presentation/widgets/voice_widgets.dart';

import 'harness.dart';

/// The states that only exist once there is a real microphone behind
/// this: permission, availability, and the language a phone does not
/// actually have.
///
/// None of these open one. A widget test has no microphone, and a test
/// that asked for one would be asking the machine running it for
/// permission.
void main() {
  group('asking for the microphone', () {
    testWidgets('nothing is asked for until the user taps', (tester) async {
      final harness = await VoiceHarness.pump(tester);

      // The screen is open and no permission has been requested: the app
      // is fully usable by typing, and a prompt before anyone has asked
      // for the feature is how people learn to tap Deny by reflex.
      expect(harness.container.read(voiceControllerProvider).stage,
          VoiceStage.idle);
      expect(find.byType(MicButton), findsOneWidget);
    });

    testWidgets('a denied microphone explains and offers to ask again', (
      tester,
    ) async {
      await VoiceHarness.pump(
        tester,
        availability: const SpeechAvailability.blocked(
          SpeechBlocker.permissionDenied,
        ),
      );

      await VoiceHarness.tapMic(tester);
      await tester.pumpAndSettle();

      expect(find.text('LifePilot needs the microphone'), findsOneWidget);
      expect(find.text('Allow microphone'), findsOneWidget);
      expect(find.text('Enter transaction manually'), findsOneWidget);
    });

    testWidgets('a permanently denied one sends the user to Settings', (
      tester,
    ) async {
      await VoiceHarness.pump(
        tester,
        availability: const SpeechAvailability.blocked(
          SpeechBlocker.permissionPermanentlyDenied,
        ),
      );

      await VoiceHarness.tapMic(tester);
      await tester.pumpAndSettle();

      expect(find.text('Microphone access is turned off'), findsOneWidget);
      expect(find.text('Open Settings'), findsOneWidget);
      // Asking again would do nothing, so it is not offered.
      expect(find.text('Allow microphone'), findsNothing);
    });

    testWidgets('a phone with no recogniser says so plainly', (tester) async {
      await VoiceHarness.pump(
        tester,
        availability: const SpeechAvailability.blocked(
          SpeechBlocker.noRecogniser,
        ),
      );

      await VoiceHarness.tapMic(tester);
      await tester.pumpAndSettle();

      expect(find.text('This phone cannot do speech'), findsOneWidget);
      expect(find.text('Enter transaction manually'), findsOneWidget);
    });

    testWidgets('every blocked state keeps the keyboard available', (
      tester,
    ) async {
      for (final blocker in [
        SpeechBlocker.permissionDenied,
        SpeechBlocker.permissionPermanentlyDenied,
        SpeechBlocker.noRecogniser,
      ]) {
        await VoiceHarness.pump(
          tester,
          availability: SpeechAvailability.blocked(blocker),
        );

        await VoiceHarness.tapMic(tester);
        await tester.pumpAndSettle();

        // Voice failing must never block the ordinary way of recording a
        // transaction.
        expect(
          find.text('Enter transaction manually'),
          findsOneWidget,
          reason: '$blocker left the user with no way forward',
        );
      }
    });

    testWidgets('manual entry from a blocked screen reaches the form', (
      tester,
    ) async {
      await VoiceHarness.pump(
        tester,
        availability: const SpeechAvailability.blocked(
          SpeechBlocker.noRecogniser,
        ),
      );

      await VoiceHarness.tapMic(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enter transaction manually'));
      await tester.pumpAndSettle();

      expect(find.text('New transaction'), findsOneWidget);
    });
  });

  group('a language this phone cannot hear', () {
    testWidgets('is named, and another is offered', (tester) async {
      await VoiceHarness.pump(
        tester,
        availability: const SpeechAvailability(
          hasRecogniser: true,
          hasPermission: true,
          blocker: SpeechBlocker.languageUnavailable,
          // English installed, Kiswahili not.
          locales: {VoiceLanguage.english: 'en-US'},
        ),
      );

      await VoiceHarness.tapMic(tester);
      await tester.pumpAndSettle();

      expect(find.text('That language is not installed'), findsOneWidget);
      expect(find.textContaining('It can hear English'), findsOneWidget);
      expect(find.text('Speak English instead'), findsOneWidget);
    });

    testWidgets('and the spoken language is never silently swapped', (
      tester,
    ) async {
      final harness = await VoiceHarness.pump(
        tester,
        availability: const SpeechAvailability(
          hasRecogniser: true,
          hasPermission: true,
          blocker: SpeechBlocker.languageUnavailable,
          locales: {VoiceLanguage.english: 'en-US'},
        ),
      );

      await VoiceHarness.tapMic(tester);
      await tester.pumpAndSettle();

      // Still on whatever the user chose. Changing it for them would
      // mean listening in a language they are not speaking.
      expect(
        harness.container.read(voiceControllerProvider).language,
        VoiceLanguage.automatic,
      );
      expect(
        harness.container.read(voiceControllerProvider).stage,
        VoiceStage.blocked,
      );
    });

    testWidgets('a phone with no usable language still offers typing', (
      tester,
    ) async {
      await VoiceHarness.pump(
        tester,
        availability: const SpeechAvailability(
          hasRecogniser: true,
          hasPermission: true,
          blocker: SpeechBlocker.languageUnavailable,
        ),
      );

      await VoiceHarness.tapMic(tester);
      await tester.pumpAndSettle();

      expect(
        find.textContaining('no speech language LifePilot can use'),
        findsOneWidget,
      );
      expect(find.text('Enter transaction manually'), findsOneWidget);
    });
  });

  group('the microphone is opened once and closed reliably', () {
    testWidgets('two quick taps open one microphone, not two', (tester) async {
      final harness = await VoiceHarness.pump(tester);

      // Both land before the first has finished asking the device, which
      // is exactly when a guard on the state alone would miss.
      await tester.tap(find.byType(MicButton));
      await tester.tap(find.byType(MicButton));
      await tester.pumpAndSettle();

      expect(harness.speech.listenCount, 1);
      expect(
        harness.container.read(voiceControllerProvider).stage,
        VoiceStage.recording,
      );
    });

    testWidgets('cancelling closes it', (tester) async {
      final harness = await VoiceHarness.pump(tester);

      await VoiceHarness.tapMic(tester);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(harness.speech.isListening, isFalse);
      expect(
        harness.container.read(voiceControllerProvider).stage,
        VoiceStage.idle,
      );
    });

    testWidgets('leaving the screen closes it, however it is left', (
      tester,
    ) async {
      final harness = await VoiceHarness.pump(tester);

      await VoiceHarness.tapMic(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(harness.speech.isListening, isTrue);

      // Not the back button: a route change the screen never hears
      // about. The one thing this feature must never do is keep
      // listening after the user has walked away.
      harness.container.read(routerProvider).go(Routes.home);
      await tester.pumpAndSettle();

      expect(harness.speech.isListening, isFalse);
    });

    testWidgets('stopping twice records one transaction, not two', (
      tester,
    ) async {
      final harness = await VoiceHarness.pump(tester);

      await VoiceHarness.tapMic(tester);
      await tester.pump(const Duration(seconds: 2));

      await tester.tap(find.text('Stop and continue'));
      await tester.pump();
      // A second press landing before the rebuild must do nothing.
      final second = find.text('Stop and continue');
      if (second.evaluate().isNotEmpty) await tester.tap(second);
      await tester.pumpAndSettle();

      // Stopping never saves anything; it only produces a transcript.
      expect(harness.transactions.all, isEmpty);
      expect(harness.speech.isListening, isFalse);
    });
  });

  group('what the user is told while listening', () {
    testWidgets('the words arriving are shown as they arrive', (tester) async {
      final harness = await VoiceHarness.pump(tester);

      await VoiceHarness.tapMic(tester);
      await tester.pump(const Duration(seconds: 1));

      // Nothing yet from a recogniser with no delay, which is the honest
      // starting state rather than a sentence nobody said.
      expect(
        harness.container.read(voiceControllerProvider).hasHeardSomething,
        isFalse,
      );

      await tester.tap(find.text('Stop and continue'));
      await tester.pumpAndSettle();

      expect(
        harness.container.read(voiceControllerProvider).hasHeardSomething,
        isTrue,
      );
    });
  });
}
