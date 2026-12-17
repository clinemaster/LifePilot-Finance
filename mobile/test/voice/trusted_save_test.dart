import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/settings/presentation/providers/settings_providers.dart';
import 'package:lifepilot_finance/features/transactions/domain/payment_method.dart';
import 'package:lifepilot_finance/features/voice/data/fake_speech_service.dart';

import 'harness.dart';

/// Saving a clear recording without stopping, and taking it back.
///
/// Release 2 Phase G, and the directive's §4: *"where all required
/// information is clear and the user has enabled an appropriate trusted
/// recording workflow, support streamlined saving with an easy undo
/// option"*.
///
/// Three conditions have to hold before anything saves itself, and the
/// tests below are mostly about the **absence** of a save. That is the
/// right balance for a feature whose failure mode is recording somebody's
/// money without asking: the default is the product's standing promise,
/// which `docs/VOICE.md` states as *nothing is saved without the user
/// confirming it*, and this is the one narrow exception to it.
void main() {
  group('with the setting off, which is the default', () {
    testWidgets('a clear recording still waits to be confirmed', (
      tester,
    ) async {
      final harness = await VoiceHarness.pump(tester);
      await VoiceHarness.speakAndContinue(tester);

      // The review, with its confirmation, and nothing saved.
      expect(find.text('Confirm & save'), findsOneWidget);
      expect(harness.transactions.all, isEmpty);
    });

    testWidgets('the review asks to be read first', (tester) async {
      await VoiceHarness.pump(tester);
      await VoiceHarness.speakAndContinue(tester);

      expect(find.textContaining('Please review your transaction'), findsOneWidget);
    });
  });

  group('with the setting on', () {
    testWidgets('a clear recording saves itself and offers an undo', (
      tester,
    ) async {
      final harness = await VoiceHarness.pump(tester);
      harness.container.read(trustedVoiceSaveProvider.notifier).set(true);

      await VoiceHarness.speakAndContinue(tester);

      expect(harness.transactions.all, hasLength(1));
      expect(find.text('Saved automatically'), findsOneWidget);
      expect(find.text('Undo'), findsOneWidget);
    });

    testWidgets('it leaves the screen, so the undo is where the user is', (
      tester,
    ) async {
      final harness = await VoiceHarness.pump(
        tester,
        route: Routes.home,
        seed: null,
      );
      harness.container.read(trustedVoiceSaveProvider.notifier).set(true);

      await tester.ensureVisible(find.text('Add expense'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add expense'));
      await tester.pumpAndSettle();
      await VoiceHarness.speakAndContinue(tester);

      // Back on the dashboard, with the message over it. The snackbar
      // outlives the pop because `ScaffoldMessenger` sits above the
      // navigator, which is the whole reason the undo can be offered
      // after the screen that saved the record has gone.
      //
      // Scroll up before looking for the greeting: reaching the quick
      // action scrolled the list, and the dashboard builds lazily, so
      // the greeting is out of the tree rather than off screen.
      await tester.scrollUntilVisible(
        find.textContaining('Good afternoon, Amina'),
        -240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Good afternoon, Amina'), findsOneWidget);
      expect(find.text('Undo'), findsOneWidget);
    });

    testWidgets('undo removes the record', (tester) async {
      final harness = await VoiceHarness.pump(tester);
      harness.container.read(trustedVoiceSaveProvider.notifier).set(true);

      await VoiceHarness.speakAndContinue(tester);
      expect(harness.transactions.all, hasLength(1));

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      expect(harness.transactions.all, isEmpty);
      expect(find.text('Removed'), findsOneWidget);
    });

    testWidgets('it saves everything the review would have shown', (
      tester,
    ) async {
      final harness = await VoiceHarness.pump(tester);
      harness.container.read(trustedVoiceSaveProvider.notifier).set(true);

      await VoiceHarness.speakAndContinue(tester);

      final saved = harness.transactions.all.single;
      expect(saved.amount.minorUnits, -10000);
      expect(saved.categoryId, 'food');
      // The sentence, which is what a record made by speaking keeps.
      expect(saved.notes, isNotEmpty);
    });

    testWidgets('an extraction with a question is never saved by itself', (
      tester,
    ) async {
      // The condition the **server** decides, and the one that matters
      // most: the setting says the user is willing, not that the reading
      // was good. A sentence with no amount in it ends on the review with
      // a question, and the setting does not shorten that by one tap.
      final harness = await VoiceHarness.pump(
        tester,
        scenario: VoiceScenario.missingAmount,
      );
      harness.container.read(trustedVoiceSaveProvider.notifier).set(true);

      await VoiceHarness.speakAndContinue(tester);

      expect(harness.transactions.all, isEmpty);
      expect(find.text('Add the missing details'), findsOneWidget);
    });

    testWidgets('it fires once, not on every rebuild', (tester) async {
      final harness = await VoiceHarness.pump(tester);
      harness.container.read(trustedVoiceSaveProvider.notifier).set(true);

      await VoiceHarness.speakAndContinue(tester);
      // Several more frames, and a rebuild for good measure.
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(harness.transactions.all, hasLength(1));
    });
  });

  group('the setting itself', () {
    testWidgets('is off until somebody turns it on', (tester) async {
      final harness = await VoiceHarness.pump(tester);

      expect(harness.container.read(trustedVoiceSaveProvider), isFalse);
    });

    testWidgets('survives being read back', (tester) async {
      final harness = await VoiceHarness.pump(tester);

      harness.container.read(trustedVoiceSaveProvider.notifier).set(true);
      expect(harness.container.read(trustedVoiceSaveProvider), isTrue);

      harness.container.read(trustedVoiceSaveProvider.notifier).set(false);
      expect(harness.container.read(trustedVoiceSaveProvider), isFalse);
    });
  });

  group('what a method is called', () {
    test('an id this build knows is named in its own words', () {
      expect(PaymentMethod.of('mobile'), PaymentMethod.mobile);
      expect(PaymentMethod.of('cash'), PaymentMethod.cash);
    });

    test('nothing said is null, not a fallback member', () {
      expect(PaymentMethod.of(null), isNull);
      expect(PaymentMethod.of(''), isNull);
    });

    test('a method only a newer server knows is null, not cash', () {
      // Showing *Cash* for a method this build cannot name would be
      // stating something about somebody's money that nobody said.
      expect(PaymentMethod.of('crypto'), isNull);
    });
  });
}
