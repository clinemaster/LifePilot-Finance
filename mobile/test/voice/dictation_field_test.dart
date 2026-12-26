import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:lifepilot_finance/features/voice/presentation/widgets/dictation_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../transactions/harness.dart';

/// Dictation on a real form, end to end.
///
/// Phase 2, §11's *existing form integration tests* — and §2's instruction
/// not to build demonstration screens: what this drives is the transaction
/// form every other test in `test/transactions/` drives, with the
/// microphone that now sits beside its description.
///
/// The seams are the harness's own fakes (`deviceSeams()`), so no
/// microphone opens and no socket is dialled; the words come from
/// `FakeTranscriptionStream` exactly as a review build's do.
void main() {
  /// Tall enough for the whole form, like the CRUD suite: these tests are
  /// about behaviour, and `layout_test.dart` is where fitting is checked.
  const tall = Size(393, 1600);

  Future<void> openNewTransaction(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Add transaction'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enter transaction manually'));
    await tester.pumpAndSettle();
  }

  /// Let the fake stream talk.
  ///
  /// Pumped frames rather than `pumpAndSettle`, and that distinction cost
  /// an hour: `FakeTranscriptionStream` is driven by a `Timer.periodic`,
  /// and a timer schedules no frame — so `pumpAndSettle` returns with the
  /// sheet still on *Finishing…* and nothing has advanced. Each pump moves
  /// the fake clock, which is what fires the timer.
  Future<void> speak(WidgetTester tester, {int frames = 30}) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// The microphone beside a named field.
  Finder micFor(String label) => find.descendant(
    of: find.ancestor(
      of: find.text(label),
      matching: find.byType(AppTextField),
    ),
    matching: find.byType(DictationButton),
  );

  testWidgets('the description field offers a microphone', (tester) async {
    await TransactionsHarness.pump(tester, seed: const [], size: tall);
    await openNewTransaction(tester);

    expect(micFor('Description'), findsOneWidget);
  });

  testWidgets('the amount field does not', (tester) async {
    // §3: *do not add microphones indiscriminately to fields that require
    // structured numeric, date or selection input*. Dictating "two hundred
    // and fifty thousand" is worse than the number pad, and this is the
    // assertion that keeps somebody from helpfully adding one.
    await TransactionsHarness.pump(tester, seed: const [], size: tall);
    await openNewTransaction(tester);

    expect(
      find.descendant(
        of: find.byType(AmountField),
        matching: find.byType(DictationButton),
      ),
      findsNothing,
    );
  });

  testWidgets('dictated words are added to what was already typed', (
    tester,
  ) async {
    // §3's whole flow, and its one prohibition: *do not erase existing text
    // when a user starts dictation.*
    await TransactionsHarness.pump(tester, seed: const [], size: tall);
    await openNewTransaction(tester);

    final description = find.ancestor(
      of: find.text('Description'),
      matching: find.byType(AppTextField),
    );

    await tester.enterText(find.descendant(
      of: description,
      matching: find.byType(TextField),
    ), 'Lunch');
    await tester.pumpAndSettle();

    await tester.tap(micFor('Description'));
    await tester.pumpAndSettle();

    // The sheet is open and has not touched the field.
    expect(find.text('Start'), findsOneWidget);

    await tester.tap(find.text('Start'));
    await speak(tester);

    // **`runAsync`, and this is the reason.** Stopping awaits the fake
    // stream's `close()` and then the repository, and neither settles under
    // a widget test's fake clock however many frames are pumped — measured:
    // twenty pumps left the sheet on *Finishing…* with the transcript
    // already in hand. `runAsync` runs that step on the real clock, which is
    // the documented escape hatch for exactly this.
    await tester.tap(find.text('Stop'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add to field'));
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(
      find.descendant(of: description, matching: find.byType(TextField)),
    );
    expect(
      field.controller!.text,
      startsWith('Lunch '),
      reason: 'the typed word was erased or the dictation replaced it',
    );
    expect(field.controller!.text.length, greaterThan('Lunch '.length));
  });

  testWidgets('cancelling leaves the field exactly as it was', (tester) async {
    await TransactionsHarness.pump(tester, seed: const [], size: tall);
    await openNewTransaction(tester);

    final description = find.ancestor(
      of: find.text('Description'),
      matching: find.byType(AppTextField),
    );
    await tester.enterText(find.descendant(
      of: description,
      matching: find.byType(TextField),
    ), 'Lunch');
    await tester.pumpAndSettle();

    await tester.tap(micFor('Description'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await speak(tester, frames: 20);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(
      find.descendant(of: description, matching: find.byType(TextField)),
    );
    expect(field.controller!.text, 'Lunch');
  });
}
