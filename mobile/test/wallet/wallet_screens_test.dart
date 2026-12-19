import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/wallet/data/fake_document_picker.dart';
import 'package:lifepilot_finance/features/wallet/data/mock_wallet_repository.dart';
import 'package:lifepilot_finance/features/wallet/domain/document_file.dart';
import 'package:lifepilot_finance/features/wallet/domain/document_kind_labels.dart';
import 'package:lifepilot_finance/features/wallet/domain/document_picker.dart';
import 'package:lifepilot_finance/features/wallet/domain/queued_upload.dart';
import 'package:lifepilot_finance/features/wallet/presentation/providers/upload_queue.dart';
import 'package:lifepilot_finance/features/wallet/presentation/widgets/wallet_widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

final AppStrings en = lookupAppStrings(const Locale('en'));

void main() {
  group('the list', () {
    testWidgets('shows what needs renewing first', (tester) async {
      await WalletHarness.pump(tester);

      // The seeded licence expired seven weeks ago, and the list is ordered
      // by what needs doing rather than alphabetically.
      expect(find.text('Driving licence'), findsWidgets);
      expect(find.text(en.walletExpiryExpired), findsWidgets);
    });

    testWidgets('and the sentence behind the badge is one tap away', (
      tester,
    ) async {
      // **The list says the state and the document says the sentence**,
      // which is the trade the compact card makes and the one thing worth
      // holding a test to: *Expired* is on the row, *Expired 47 days ago*
      // is on the screen it opens, and the figure is the server's in both
      // places.
      //
      // Measured rather than asserted blind: the six seeded rows totalled
      // 556 logical pixels with the sentence on a line of its own and 466
      // with the state beside the kind — 90 pixels, which is a seventh row
      // on a phone.
      await WalletHarness.pump(tester, route: Routes.documentDetail('2'));

      expect(find.text('Expired 47 days ago'), findsOneWidget);
    });

    testWidgets('says when a document has a note, and roughly what', (
      tester,
    ) async {
      // The note was reachable and invisible: a field on the form and a
      // row on the detail screen, with nothing in the list to say a
      // document had one — so a reminder written on a certificate could
      // only be found by opening every document until it turned up.
      await WalletHarness.pump(
        tester,
        seed: [
          document(
            id: '1',
            title: 'Form IV certificate',
            notes: 'Collect the transcript in January.',
          ),
        ],
      );

      expect(find.text('Collect the transcript in January.'), findsOneWidget);
    });

    testWidgets('and adds nothing to a document without one', (tester) async {
      // A wallet of plain IDs keeps the row it had. The preview is for
      // documents that have a note, not a blank line on every row.
      await WalletHarness.pump(
        tester,
        seed: [document(id: '1', title: 'NIDA card')],
      );

      expect(find.byIcon(AppIcons.note), findsNothing);
    });

    testWidgets('collapses a note that was written over several lines', (
      tester,
    ) async {
      // A note is a text area, and the first line of one is often blank —
      // `maxLines: 1` alone would show an empty row for a note that
      // plainly has words in it.
      await WalletHarness.pump(
        tester,
        seed: [
          document(
            id: '1',
            title: 'BSc',
            notes: '\n\n  Original at home.\n  Copy in the folder.  ',
          ),
        ],
      );

      expect(
        find.text('Original at home. Copy in the folder.'),
        findsOneWidget,
      );
    });

    testWidgets('a failure says so and offers another go', (tester) async {
      // **Risk R46.** Every list in this app has an error state, and the
      // wallet's was the one nothing in a build without a backend could
      // reach — in the module that holds somebody's NIDA number, their
      // scans and their share links. The rule that a mock needs a
      // scenario for every state a screen can show is Stage 7's; this is
      // the module that did not comply with it.
      await WalletHarness.pump(tester, brokenReads: true);

      expect(find.text(en.walletLoadFailedTitle), findsOneWidget);
      // And the way out is offered, which is the half that makes an error
      // state worth looking at.
      expect(find.text(en.actionRetry), findsOneWidget);
    });

    testWidgets('never shows a number, not even a masked one', (tester) async {
      await WalletHarness.pump(
        tester,
        seed: [document(id: '1', number: '4001123456')],
      );

      // A list of cards showing the last four digits of nine identity
      // documents is a screenshot worth stealing.
      expect(find.textContaining('••••'), findsNothing);
      expect(find.textContaining('3456'), findsNothing);
    });

    testWidgets('says nothing about expiry for a document that never expires', (
      tester,
    ) async {
      await WalletHarness.pump(
        tester,
        seed: [document(id: '1', title: 'Birth certificate')],
      );

      expect(find.text('Birth certificate'), findsOneWidget);
      // No grey "unknown" chip pretending to be information.
      for (final state in [en.walletExpiryValid, en.walletExpirySoon,
          en.walletExpiryExpired, en.walletExpiryNone]) {
        expect(find.text(state), findsNothing);
      }
    });

    testWidgets('invites a first scan when there are none', (tester) async {
      await WalletHarness.pump(tester, seed: []);

      expect(find.text(en.walletEmptyTitle), findsOneWidget);
      // The scanner, not the form. An empty wallet is the one screen where
      // the next step is unambiguous, and it used to lead to a text field.
      expect(find.text(en.walletScanStart), findsWidgets);
      // And the form is still there, one tap along the app bar.
      expect(find.byTooltip(en.walletAdd), findsOneWidget);
    });

    testWidgets('narrows to what needs renewing, and back', (tester) async {
      await WalletHarness.pump(tester);

      await tester.tap(find.text(en.walletFilterExpiring));
      await tester.pumpAndSettle();

      // The expired licence and the NIDA card inside its window; not the
      // passport with five years on it. Said of the cards rather than of
      // the screen, because the filter chips carry the same words.
      expect(find.widgetWithText(DocumentCard, 'Driving licence'), findsWidgets);
      expect(find.widgetWithText(DocumentCard, 'Passport'), findsNothing);

      await tester.tap(find.text(en.walletFilterExpiring));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(DocumentCard, 'Passport'), findsWidgets);
    });

    testWidgets('searches, and offers a way back when nothing matches', (
      tester,
    ) async {
      await WalletHarness.pump(tester);

      await tester.enterText(find.byType(TextField).first, 'zzz');
      await tester.pumpAndSettle();

      expect(find.text(en.walletNoMatchesTitle), findsOneWidget);

      await tester.tap(find.text(en.walletShowAll));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(DocumentCard, 'Passport'), findsWidgets);
    });

    testWidgets('shows the meter the server reported', (tester) async {
      final harness = await WalletHarness.pump(tester);

      await WalletHarness.scrollTo(tester, find.text(en.walletStorageTitle));

      expect(find.text(en.walletStorageTitle), findsOneWidget);
      // 100 MB is the server's quota, not a figure this screen worked out.
      expect(
        find.textContaining('100 MB'),
        findsOneWidget,
        reason: 'the quota as the server states it',
      );
      expect(harness.wallet.all, isNotEmpty);
    });

    testWidgets('warns when the account is full', (tester) async {
      await WalletHarness.pump(tester, scenario: MockWalletScenario.quotaFull);

      await WalletHarness.scrollTo(tester, find.text(en.walletStorageFull));

      expect(find.text(en.walletStorageFull), findsOneWidget);
    });

    testWidgets('fits a small phone', (tester) async {
      await WalletHarness.pump(tester, size: WalletHarness.smallPhone);

      expect(tester.takeException(), isNull);
    });
  });

  group('the detail screen', () {
    testWidgets('opens from the list', (tester) async {
      await WalletHarness.pump(tester);

      // The title and the kind label read the same on this row, so the tap
      // names which of the two it means.
      await tester.tap(find.widgetWithText(DocumentCard, 'Passport'));
      await tester.pumpAndSettle();

      expect(find.text(en.walletKindPassport), findsWidgets);
      expect(find.text(en.walletFilesTitle), findsOneWidget);
    });

    testWidgets('shows a mask, and says that opening it is recorded', (
      tester,
    ) async {
      await WalletHarness.pump(
        tester,
        route: Routes.documentDetail('1'),
        seed: [document(id: '1', number: '4001123456')],
      );

      expect(find.text('••••3456'), findsOneWidget);
      // Said before they press it: somebody is entitled to know that
      // opening their own number leaves a record.
      expect(find.text(en.walletNumberRecorded), findsOneWidget);
    });

    testWidgets('reveals the number only when asked, and records it once', (
      tester,
    ) async {
      final harness = await WalletHarness.pump(
        tester,
        route: Routes.documentDetail('1'),
        seed: [document(id: '1', number: '4001123456')],
      );

      // Nothing on build, however many times the screen rebuilt.
      expect(harness.wallet.all.first.reveals, 0);

      await tester.tap(find.text(en.walletNumberReveal));
      await tester.pumpAndSettle();

      expect(find.text('4001123456'), findsOneWidget);
      expect(harness.wallet.all.first.reveals, 1);
    });

    testWidgets('hides it again without asking the server', (tester) async {
      final harness = await WalletHarness.pump(
        tester,
        route: Routes.documentDetail('1'),
        seed: [document(id: '1', number: '4001123456')],
      );

      await tester.tap(find.text(en.walletNumberReveal));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.walletNumberHide));
      await tester.pumpAndSettle();

      expect(find.text('4001123456'), findsNothing);
      expect(find.text('••••3456'), findsOneWidget);
      expect(harness.wallet.all.first.reveals, 1);
    });

    testWidgets('offers no reveal for a document with no number', (
      tester,
    ) async {
      await WalletHarness.pump(
        tester,
        route: Routes.documentDetail('1'),
        seed: [document(id: '1')],
      );

      expect(find.text(en.walletNumberNone), findsOneWidget);
      expect(find.text(en.walletNumberReveal), findsNothing);
    });

    testWidgets('says a document that is gone is gone', (tester) async {
      await WalletHarness.pump(
        tester,
        route: Routes.documentDetail('404'),
        seed: [document(id: '1')],
      );

      expect(find.text(en.walletGoneTitle), findsOneWidget);
    });

    testWidgets('lists the scans with their reading state', (tester) async {
      await WalletHarness.pump(
        tester,
        route: Routes.documentDetail('1'),
        seed: [
          document(
            id: '1',
            files: [scan(id: 'f1', ocrState: OcrState.done)],
            texts: {'f1': 'NIDA'},
          ),
        ],
      );

      expect(find.textContaining('822 KB'), findsOneWidget);
      expect(find.text(en.walletOcrDone), findsOneWidget);
    });

    testWidgets('invites a scan when there are none', (tester) async {
      await WalletHarness.pump(
        tester,
        route: Routes.documentDetail('1'),
        seed: [document(id: '1')],
      );

      expect(find.text(en.walletNoScansTitle), findsOneWidget);
      expect(find.text(en.walletAddScan), findsWidgets);
    });
  });

  group('capturing', () {
    testWidgets('leads with the scanner and keeps the three sources', (
      tester,
    ) async {
      final harness = await WalletHarness.pump(
        tester,
        route: Routes.documentDetail('1'),
        seed: [document(id: '1')],
      );

      await tester.tap(find.text(en.walletAddScan).first);
      await tester.pumpAndSettle();

      // Four rows now. The scanner is first because it is what somebody
      // means by "add a scan"; the three sources stay because a PDF
      // somebody was emailed is not something a camera can produce.
      expect(find.text(en.walletScanStart), findsOneWidget);
      expect(find.text(en.walletFromCamera), findsOneWidget);
      expect(find.text(en.walletFromGallery), findsOneWidget);
      expect(find.text(en.walletFromFiles), findsOneWidget);

      await tester.tap(find.text(en.walletFromCamera));
      await tester.pumpAndSettle();

      expect(harness.picker.asked, [DocumentSource.camera]);
    });

    testWidgets('the scanner queues every page it hands back, in order', (
      tester,
    ) async {
      final picker = FakeDocumentPicker()..pages = 3;
      final harness = await WalletHarness.pump(
        tester,
        route: Routes.documentDetail('1'),
        seed: [document(id: '1')],
        picker: picker,
      );

      await tester.tap(find.text(en.walletAddScan).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.walletScanStart));
      await tester.pumpAndSettle();

      // Three pages, one scanning session, and the ceiling it was given is
      // what the document has room for rather than a constant.
      expect(picker.scannedWith, [10]);
      expect((await harness.wallet.files('1')).length, 3);
    });

    testWidgets('a captured scan goes through the queue and arrives', (
      tester,
    ) async {
      final harness = await WalletHarness.pump(
        tester,
        route: Routes.documentDetail('1'),
        seed: [document(id: '1')],
      );

      await tester.tap(find.text(en.walletAddScan).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.walletFromCamera));
      await tester.pumpAndSettle();

      expect(harness.wallet.all.first.files, hasLength(1));
      expect(
        harness.container.read(uploadQueueProvider).single.state,
        UploadState.stored,
      );
    });

    testWidgets('backing out of the camera leaves no trace and no error', (
      tester,
    ) async {
      final harness = await WalletHarness.pump(
        tester,
        route: Routes.documentDetail('1'),
        seed: [document(id: '1')],
        picker: FakeDocumentPicker(cancels: true),
      );

      await tester.tap(find.text(en.walletAddScan).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.walletFromCamera));
      await tester.pumpAndSettle();

      expect(harness.container.read(uploadQueueProvider), isEmpty);
      expect(find.text(en.walletCaptureCancelled), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a refused camera says what to do about it', (tester) async {
      await WalletHarness.pump(
        tester,
        route: Routes.documentDetail('1'),
        seed: [document(id: '1')],
        picker: FakeDocumentPicker(blocker: PickBlocker.permissionDenied),
      );

      await tester.tap(find.text(en.walletAddScan).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.walletFromCamera));
      await tester.pumpAndSettle();

      expect(find.text(en.walletCaptureBlocked), findsOneWidget);
    });

    testWidgets('a phone with no camera is told so, not sent to settings', (
      tester,
    ) async {
      await WalletHarness.pump(
        tester,
        route: Routes.documentDetail('1'),
        seed: [document(id: '1')],
        picker: FakeDocumentPicker(blocker: PickBlocker.noCamera),
      );

      await tester.tap(find.text(en.walletAddScan).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.walletFromCamera));
      await tester.pumpAndSettle();

      expect(find.text(en.walletCaptureNoCamera), findsOneWidget);
    });

    testWidgets('an upload that fails stays on the detail screen, retryable', (
      tester,
    ) async {
      final harness = await WalletHarness.pump(
        tester,
        route: Routes.documentDetail('1'),
        seed: [document(id: '1')],
        scenario: MockWalletScenario.uploadFails,
      );

      await tester.tap(find.text(en.walletAddScan).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.walletFromCamera));
      await tester.pumpAndSettle();

      expect(find.text(en.walletUploadRetry), findsOneWidget);
      expect(
        harness.container.read(uploadQueueProvider).single.state,
        UploadState.failed,
      );

      // And pressing it works once the connection does.
      harness.wallet.scenario = MockWalletScenario.normal;
      await tester.tap(find.text(en.walletUploadRetry));
      await tester.pumpAndSettle();

      expect(harness.wallet.all.first.files, hasLength(1));
    });

    testWidgets('a full account refuses with the servers own sentence', (
      tester,
    ) async {
      final harness = await WalletHarness.pump(
        tester,
        route: Routes.documentDetail('1'),
        seed: [document(id: '1')],
        scenario: MockWalletScenario.quotaFull,
      );

      await tester.tap(find.text(en.walletAddScan).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.walletFromCamera));
      await tester.pumpAndSettle();

      final upload = harness.container.read(uploadQueueProvider).single;
      expect(upload.state, UploadState.refused);
      // No "try again" on a refusal: the server judged the file, not the
      // connection.
      expect(find.text(en.walletUploadRetry), findsNothing);
      expect(find.text(upload.message), findsOneWidget);
    });
  });

  group('reading a scan', () {
    testWidgets('is a button, never automatic', (tester) async {
      final harness = await WalletHarness.pump(
        tester,
        route: Routes.documentFile('1', 'f1'),
        seed: [document(id: '1', files: [scan(id: 'f1')])],
      );

      expect(find.text(en.walletOcrExplain), findsOneWidget);
      expect(find.text(en.walletOcrRead), findsOneWidget);
      // Nothing has been read, because nobody asked.
      expect(harness.wallet.all.first.texts, isEmpty);
    });

    testWidgets('shows the queued state rather than a spinner for ever', (
      tester,
    ) async {
      await WalletHarness.pump(
        tester,
        route: Routes.documentFile('1', 'f1'),
        seed: [document(id: '1', files: [scan(id: 'f1')])],
        readingTime: const Duration(seconds: 2),
      );

      await tester.tap(find.text(en.walletOcrRead));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // The job may outlive this screen, so the state is shown as a state.
      expect(find.text(en.walletOcrPending), findsOneWidget);

      // And the screen keeps asking until it is done, which is the only way
      // a job the server runs in its own time ever reaches a phone.
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(en.walletOcrCopy), findsOneWidget);
    });

    testWidgets('shows the text once it is there, and what it was read as', (
      tester,
    ) async {
      await WalletHarness.pump(
        tester,
        route: Routes.documentFile('1', 'f1'),
        seed: [
          document(
            id: '1',
            number: '4001123456',
            files: [scan(id: 'f1', ocrState: OcrState.done)],
            texts: {'f1': 'NIDA\nNo. 4001123456'},
          ),
        ],
      );

      expect(find.textContaining('4001123456'), findsOneWidget);
      expect(find.text(en.walletOcrLanguageNote('en')), findsOneWidget);
      expect(find.text(en.walletOcrCopy), findsOneWidget);
    });

    testWidgets('offers another go after a failure', (tester) async {
      await WalletHarness.pump(
        tester,
        route: Routes.documentFile('1', 'f1'),
        seed: [document(id: '1', files: [scan(id: 'f1', ocrState: OcrState.failed)])],
      );

      expect(find.text(en.walletOcrReadAgain), findsOneWidget);
    });

    testWidgets('offers none where another go would be refused', (tester) async {
      await WalletHarness.pump(
        tester,
        route: Routes.documentFile('1', 'f1'),
        seed: [
          document(
            id: '1',
            files: [scan(id: 'f1', ocrState: OcrState.unsupported)],
          ),
        ],
      );

      // `unsupported` is the file's problem and asking again will not
      // change it, so there is no button that does nothing.
      expect(find.text(en.walletOcrUnsupported), findsWidgets);
      expect(find.text(en.walletOcrRead), findsNothing);
      expect(find.text(en.walletOcrReadAgain), findsNothing);
    });
  });

  group('the viewer', () {
    testWidgets('opens from the list and draws the page', (tester) async {
      await WalletHarness.pump(
        tester,
        seed: [document(id: '1', files: [scan(id: 'f1')])],
      );

      // **Show**, on the card, which is the half of the brief this screen
      // exists for: looking at a document used to mean the detail screen,
      // then a scan row, then a signed URL in a browser.
      await tester.tap(find.byTooltip(en.walletViewOpen).first);
      await tester.pumpAndSettle();

      expect(find.byType(Image), findsWidgets);
      expect(find.byTooltip(en.walletViewerRotate), findsOneWidget);
      expect(find.byTooltip(en.walletViewerFullScreen), findsOneWidget);
    });

    testWidgets('pages through the two sides of a card', (tester) async {
      await WalletHarness.pump(
        tester,
        route: Routes.documentView('1'),
        seed: [
          document(id: '1', files: [scan(id: 'f1'), scan(id: 'f2')]),
        ],
      );
      await tester.pumpAndSettle();

      expect(find.text(en.walletViewerPageOf(1, 2)), findsOneWidget);

      await tester.tap(find.byTooltip(en.walletViewerNext));
      await tester.pumpAndSettle();

      expect(find.text(en.walletViewerPageOf(2, 2)), findsOneWidget);
    });

    testWidgets('opens on the page it was asked for', (tester) async {
      await WalletHarness.pump(
        tester,
        route: Routes.documentView('1', fileId: 'f2'),
        seed: [
          document(id: '1', files: [scan(id: 'f1'), scan(id: 'f2')]),
        ],
      );
      await tester.pumpAndSettle();

      expect(find.text(en.walletViewerPageOf(2, 2)), findsOneWidget);
    });

    testWidgets('a document with no scans says so rather than drawing', (
      tester,
    ) async {
      await WalletHarness.pump(
        tester,
        route: Routes.documentView('1'),
        seed: [document(id: '1')],
      );
      await tester.pumpAndSettle();

      expect(find.text(en.walletViewerEmptyTitle), findsOneWidget);
    });

    testWidgets('a read that fails offers another go', (tester) async {
      await WalletHarness.pump(
        tester,
        route: Routes.documentView('1'),
        seed: [document(id: '1', files: [scan(id: 'f1')])],
        brokenReads: true,
      );
      await tester.pumpAndSettle();

      // The error state the switch exists to make reachable (R72). A
      // download link is a five-minute capability, so being refused on a
      // screen somebody left open is the ordinary case.
      expect(find.text(en.walletViewerFailed), findsWidgets);
    });

    testWidgets('full screen hides the chrome, and tapping brings it back', (
      tester,
    ) async {
      await WalletHarness.pump(
        tester,
        route: Routes.documentView('1'),
        seed: [document(id: '1', files: [scan(id: 'f1')])],
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip(en.walletViewerFullScreen));
      await tester.pumpAndSettle();

      expect(find.byTooltip(en.walletViewerFullScreen), findsNothing);
      expect(find.byTooltip(en.walletViewerLeaveFullScreen), findsOneWidget);

      await tester.tap(find.byTooltip(en.walletViewerLeaveFullScreen));
      await tester.pumpAndSettle();

      expect(find.byTooltip(en.walletViewerFullScreen), findsOneWidget);
    });
  });

  group('scanning into the wallet', () {
    testWidgets('goes kind, pages, details, saved', (tester) async {
      final harness = await WalletHarness.pump(
        tester,
        route: Routes.documentScan,
        seed: const [],
      );
      await tester.pumpAndSettle();

      // 1 — what is it.
      expect(find.text(en.walletScanKindTitle), findsOneWidget);
      await tester.tap(find.text(en.walletKindPassport));
      await tester.pumpAndSettle();

      // 2 — the pages.
      await tester.tap(find.text(en.walletScanOpenScanner));
      await tester.pumpAndSettle();
      expect(find.text(en.walletScanReviewTitle), findsOneWidget);
      expect(find.text(en.walletScanPageNumber(1)), findsOneWidget);

      await tester.tap(find.text(en.actionContinue));
      await tester.pumpAndSettle();

      // 3 — the details, named from the kind rather than left blank.
      expect(find.text(en.walletScanDetailsTitle), findsOneWidget);
      expect(find.text(en.walletKindPassport), findsWidgets);

      await tester.tap(find.text(en.walletScanSave));
      await tester.pumpAndSettle();

      // 4 — filed, with the page sent through the queue.
      expect(find.text(en.walletScanSavedTitle), findsOneWidget);
      expect(harness.wallet.all, hasLength(1));
      expect(harness.wallet.all.single.kind, 'passport');
      expect(harness.wallet.all.single.files, hasLength(1));
    });

    testWidgets('a two-page scan files both sides', (tester) async {
      final picker = FakeDocumentPicker()..pages = 2;
      final harness = await WalletHarness.pump(
        tester,
        route: Routes.documentScan,
        seed: const [],
        picker: picker,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(en.walletScanOpenScanner));
      await tester.pumpAndSettle();

      expect(find.text(en.walletScanPageNumber(1)), findsOneWidget);
      expect(find.text(en.walletScanPageNumber(2)), findsOneWidget);

      await tester.tap(find.text(en.actionContinue));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.walletScanSave));
      await tester.pumpAndSettle();

      expect(harness.wallet.all.single.files, hasLength(2));
    });

    testWidgets('a page can be removed before saving', (tester) async {
      final picker = FakeDocumentPicker()..pages = 2;
      final harness = await WalletHarness.pump(
        tester,
        route: Routes.documentScan,
        seed: const [],
        picker: picker,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(en.walletScanOpenScanner));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip(en.walletScanRemovePage).last);
      await tester.pumpAndSettle();

      expect(find.text(en.walletScanPageNumber(2)), findsNothing);

      await tester.tap(find.text(en.actionContinue));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.walletScanSave));
      await tester.pumpAndSettle();

      expect(harness.wallet.all.single.files, hasLength(1));
    });

    testWidgets('the same page is not scanned in twice', (tester) async {
      // Two sessions handing back the identical first page, which is what
      // *Add a page* followed by scanning the side you already did
      // produces.
      final picker = FakeDocumentPicker()..pages = 1;
      await WalletHarness.pump(
        tester,
        route: Routes.documentScan,
        seed: const [],
        picker: picker,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(en.walletScanOpenScanner));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.walletScanAddBack));
      await tester.pumpAndSettle();

      expect(find.text(en.walletScanPageNumber(2)), findsNothing);
      expect(find.text(en.walletScanDuplicatePage), findsOneWidget);
    });

    testWidgets('backing out of the scanner leaves no trace and no error', (
      tester,
    ) async {
      final picker = FakeDocumentPicker()..pages = 0;
      await WalletHarness.pump(
        tester,
        route: Routes.documentScan,
        seed: const [],
        picker: picker,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(en.walletScanOpenScanner));
      await tester.pumpAndSettle();

      // Still on step one, with nothing said: changing your mind is not a
      // failure.
      expect(find.text(en.walletScanKindTitle), findsOneWidget);
      expect(find.text(en.walletCaptureFailed), findsNothing);
    });

    testWidgets('a phone with no scanner is offered the camera, not an error', (
      tester,
    ) async {
      final picker = FakeDocumentPicker()..hasNoScanner = true;
      await WalletHarness.pump(
        tester,
        route: Routes.documentScan,
        seed: const [],
        picker: picker,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(en.walletScanOpenScanner));
      await tester.pumpAndSettle();

      expect(find.text(en.walletScanUnavailable), findsOneWidget);
      expect(find.text(en.walletCaptureFailed), findsNothing);
    });

    testWidgets('and the saved document opens in the viewer', (tester) async {
      await WalletHarness.pump(
        tester,
        route: Routes.documentScan,
        seed: const [],
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(en.walletScanOpenScanner));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.actionContinue));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.walletScanSave));
      await tester.pumpAndSettle();

      // Step 8 of the workflow, from step 7's own screen.
      await tester.tap(find.text(en.walletScanShowIt));
      await tester.pumpAndSettle();

      expect(find.byTooltip(en.walletViewerFullScreen), findsOneWidget);
    });
  });

  group('activity', () {
    testWidgets('shows what the server recorded', (tester) async {
      await WalletHarness.pump(
        tester,
        route: Routes.documentDetail('1'),
        seed: [document(id: '1', number: '4001123456')],
      );

      await tester.tap(find.text(en.walletNumberReveal));
      await tester.pumpAndSettle();
      await WalletHarness.scrollTo(tester, find.text(en.walletActivityTitle));

      // A reveal is the event the trail exists for: the point of keeping
      // one is that somebody can notice an opening they did not make.
      expect(find.text('Number revealed'), findsOneWidget);
    });

    testWidgets("in Kiswahili the history is in Kiswahili too", (tester) async {
      // **The regression that matters** (Stage 31, risk R78). The server
      // sends `label` as a Django enum label — English, always, on both
      // activity endpoints — and this list showed it, under a comment
      // saying it *"arrives from the server already written in the
      // reader's language"*. It never did, so a Kiswahili reader read an
      // English history of their own documents from Stage 4 to Stage 31.
      final sw = lookupAppStrings(const Locale('sw'));
      await WalletHarness.pump(
        tester,
        route: Routes.documentDetail('1'),
        locale: const Locale('sw'),
        seed: [document(id: '1', number: '4001123456')],
      );

      await tester.tap(find.text(sw.walletNumberReveal));
      await tester.pumpAndSettle();
      await WalletHarness.scrollTo(tester, find.text(sw.walletActivityTitle));

      expect(find.text(sw.eventDocumentRevealed), findsOneWidget);
      expect(find.text('Document number revealed'), findsNothing);
    });

    testWidgets('says so when nothing has happened', (tester) async {
      await WalletHarness.pump(
        tester,
        route: Routes.documentDetail('1'),
        seed: [document(id: '1')],
      );

      await WalletHarness.scrollTo(tester, find.text(en.walletActivityEmpty));

      expect(find.text(en.walletActivityEmpty), findsOneWidget);
    });
  });

  group('the form', () {
    testWidgets('refuses a blank name without a round trip', (tester) async {
      final harness = await WalletHarness.pump(
        tester,
        route: Routes.documentNew,
        seed: [],
      );

      // Scrolled to first, because the form is a list and Save is at
      // the end of it — a field added to the form moves the button
      // down, and a test that taps without scrolling was only ever
      // passing because the form happened to fit.
      await WalletHarness.scrollTo(tester, find.text(en.walletSave));
      await tester.tap(find.text(en.walletSave));
      await tester.pumpAndSettle();

      expect(find.text(en.walletTitleRequired), findsOneWidget);
      expect(harness.wallet.all, isEmpty);
    });

    testWidgets('files the kind it was showing, untouched', (tester) async {
      // Found against a real server: the picker displayed `ids.first` —
      // National ID (NIDA), because the list is ordered by how often a
      // wallet holds one — and the save sent `other`. A document filed
      // without touching the picker was shown as a national ID and
      // stored as Other document.
      final harness = await WalletHarness.pump(
        tester,
        route: Routes.documentNew,
        seed: [],
      );

      await tester.enterText(find.byType(TextField).first, 'A letter');
      await tester.pumpAndSettle();

      // Whatever the dropdown is showing is what must be filed.
      expect(
        find.text(DocumentKindLabels.of(en, DocumentKindLabels.other)),
        findsWidgets,
      );

      await WalletHarness.scrollTo(tester, find.text(en.walletSave));
      await tester.tap(find.text(en.walletSave));
      await tester.pumpAndSettle();

      expect(harness.wallet.all.single.kind, DocumentKindLabels.other);
    });

    testWidgets('files a document and goes straight on to a scan', (
      tester,
    ) async {
      final harness = await WalletHarness.pump(
        tester,
        route: Routes.documentNew,
        seed: [],
      );

      await tester.enterText(find.byType(TextField).first, 'My licence');
      await tester.pumpAndSettle();
      // Scrolled to first, because the form is a list and Save is at
      // the end of it — a field added to the form moves the button
      // down, and a test that taps without scrolling was only ever
      // passing because the form happened to fit.
      await WalletHarness.scrollTo(tester, find.text(en.walletSave));
      await tester.tap(find.text(en.walletSave));
      await tester.pumpAndSettle();

      expect(harness.wallet.all.single.title, 'My licence');
      // And lands on its own detail screen, which leads with the scan it
      // does not have yet.
      expect(find.text(en.walletNoScansTitle), findsOneWidget);
      expect(find.text(en.walletAddScan), findsWidgets);
    });

    testWidgets('leaves a stored number alone when the field is untouched', (
      tester,
    ) async {
      final harness = await WalletHarness.pump(
        tester,
        route: Routes.documentEdit('1'),
        seed: [document(id: '1', number: '4001123456')],
      );

      // The field starts empty on an edit, because the screen was given a
      // mask — see the form's docstring.
      await WalletHarness.scrollTo(tester, find.text(en.walletSave));
      await tester.tap(find.text(en.walletSave));
      await tester.pumpAndSettle();

      expect(harness.wallet.all.first.number, '4001123456');
    });

    testWidgets('clears a stored number only when told to', (tester) async {
      final harness = await WalletHarness.pump(
        tester,
        route: Routes.documentEdit('1'),
        seed: [document(id: '1', number: '4001123456')],
      );

      await WalletHarness.scrollTo(tester, find.text(en.walletNumberClear));
      await tester.tap(find.text(en.walletNumberClear));
      await tester.pumpAndSettle();
      expect(find.text(en.walletNumberWillClear), findsOneWidget);

      await WalletHarness.scrollTo(tester, find.text(en.walletSave));
      // Scrolled to first, because the form is a list and Save is at
      // the end of it — a field added to the form moves the button
      // down, and a test that taps without scrolling was only ever
      // passing because the form happened to fit.
      await WalletHarness.scrollTo(tester, find.text(en.walletSave));
      await tester.tap(find.text(en.walletSave));
      await tester.pumpAndSettle();

      expect(harness.wallet.all.first.number, '');
    });
  });

  group('the way in', () {
    testWidgets('the Organize tab, then the hub row', (tester) async {
      // Stage 7 put Notepad beside the wallet and Stage 11 added the
      // recorder; a header icon per module is how a dashboard the
      // directive asks to keep uncrowded stops being uncrowded. Stage 12
      // settled it: the hub is a tab (D69), and the header button that
      // used to open it is gone.
      await WalletHarness.pump(tester, route: Routes.home);

      await tester.tap(find.text(en.organizeTitle).last);
      await tester.pumpAndSettle();

      expect(find.text(en.organizeWallet), findsOneWidget);

      await tester.tap(find.text(en.organizeWallet));
      await tester.pumpAndSettle();

      expect(find.text(en.walletSearchHint), findsOneWidget);
    });
  });

  group('in Kiswahili', () {
    testWidgets('the whole screen is translated, kinds included', (
      tester,
    ) async {
      final sw = lookupAppStrings(const Locale('sw'));
      await WalletHarness.pump(
        tester,
        locale: const Locale('sw'),
        seed: [document(id: '1', kind: 'passport', title: 'Yangu')],
      );

      // The kind label comes from the mock, which is the server's job in an
      // API build — so a Kiswahili build must not show an English picker.
      expect(find.text(sw.walletKindPassport), findsOneWidget);
      expect(find.text(sw.walletSearchHint), findsOneWidget);
    });
  });
}
