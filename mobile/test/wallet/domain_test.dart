import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/features/wallet/data/fake_document_picker.dart';
import 'package:lifepilot_finance/features/wallet/domain/document.dart';
import 'package:lifepilot_finance/features/wallet/domain/document_file.dart';
import 'package:lifepilot_finance/features/wallet/domain/document_kind_labels.dart';
import 'package:lifepilot_finance/features/wallet/domain/document_picker.dart';
import 'package:lifepilot_finance/features/wallet/domain/document_share.dart';
import 'package:lifepilot_finance/features/wallet/domain/education_levels.dart';
import 'package:lifepilot_finance/features/wallet/presentation/widgets/wallet_widgets.dart';
import 'package:lifepilot_finance/features/wallet/domain/expiry.dart';
import 'package:lifepilot_finance/features/wallet/domain/queued_upload.dart';
import 'package:lifepilot_finance/features/wallet/domain/wallet_repository.dart';

final AppStrings en = lookupAppStrings(const Locale('en'));
final AppStrings sw = lookupAppStrings(const Locale('sw'));

void main() {
  group('an expiry state', () {
    test('comes off the wire and is never computed here', () {
      expect(ExpiryState.parse('valid'), ExpiryState.valid);
      expect(ExpiryState.parse('expiring_soon'), ExpiryState.expiringSoon);
      expect(ExpiryState.parse('expired'), ExpiryState.expired);
      expect(ExpiryState.parse('unknown'), ExpiryState.unknown);
    });

    test('is unknown for a word this build has never heard of', () {
      // A newer server inventing a fifth state must not crash an older app,
      // and must not be guessed at either.
      expect(ExpiryState.parse('renewal_pending'), ExpiryState.unknown);
      expect(ExpiryState.parse(null), ExpiryState.unknown);
    });

    test('needs attention when it has expired or is about to', () {
      expect(ExpiryState.expired.needsAttention, isTrue);
      expect(ExpiryState.expiringSoon.needsAttention, isTrue);
      expect(ExpiryState.valid.needsAttention, isFalse);
      expect(ExpiryState.unknown.needsAttention, isFalse);
    });

    test('says how long is left, in the right direction', () {
      expect(ExpiryState.valid.sentence(en, 21), contains('21'));
      expect(ExpiryState.expiringSoon.sentence(en, 1), 'Expires in 1 day');
      // The server sends a negative number for a date that has passed, and
      // the sentence turns it round rather than showing "-47".
      expect(ExpiryState.expired.sentence(en, -47), 'Expired 47 days ago');
      expect(ExpiryState.expired.sentence(en, -1), 'Expired 1 day ago');
    });

    test('says nothing about a document that never expires', () {
      expect(ExpiryState.unknown.sentence(en, null), en.walletExpiryNoDate);
      // Even a state that normally carries a number: no date is no date.
      expect(ExpiryState.valid.sentence(en, null), en.walletExpiryNoDate);
    });

    test('is worded in both languages', () {
      for (final state in ExpiryState.values) {
        expect(state.label(en), isNotEmpty);
        expect(state.label(sw), isNotEmpty);
        expect(state.label(sw), isNot(state.label(en)));
      }
    });
  });

  group('a document off the wire', () {
    test('keeps the figures the server computed', () {
      final document = aDocument(daysUntilExpiry: -47, expiryState: ExpiryState.expired);

      expect(document.daysUntilExpiry, -47);
      expect(document.expiryState, ExpiryState.expired);
      expect(document.expiryState.needsAttention, isTrue);
    });

    test('holds a mask, not a number', () {
      final document = aDocument(documentNumber: '••••0123', hasNumber: true);

      expect(document.numberRevealed, isFalse);
      expect(document.documentNumber, '••••0123');
    });

    test('a page with nothing in it says so', () {
      expect(
        const DocumentPage(documents: [], count: 0, total: 0).hasNothingYet,
        isTrue,
      );
      expect(
        DocumentPage(documents: [aDocument()], count: 1, total: 1).hasNothingYet,
        isFalse,
      );
    });
  });

  group('a file', () {
    test('knows what the app can draw and what it cannot', () {
      expect(aFile(contentType: 'image/jpeg').isImage, isTrue);
      expect(aFile(contentType: 'image/heic').isImage, isTrue);
      expect(aFile(contentType: 'application/pdf').isImage, isFalse);
      expect(aFile(contentType: 'application/pdf').isPdf, isTrue);
    });

    test('offers another go only where another go could work', () {
      // The distinction the two states exist for: `failed` is the server's
      // problem and `unsupported` is the file's.
      expect(OcrState.failed.canAskAgain, isTrue);
      expect(OcrState.unsupported.canAskAgain, isFalse);
      expect(OcrState.done.canAskAgain, isFalse);
    });

    test('shows progress while something is happening', () {
      expect(OcrState.queued.isWorking, isTrue);
      expect(OcrState.running.isWorking, isTrue);
      expect(OcrState.done.isWorking, isFalse);
      expect(OcrState.failed.isWorking, isFalse);
    });

    test('every reading state is worded in both languages', () {
      for (final state in OcrState.values) {
        expect(state.label(en), isNotEmpty);
        expect(state.label(sw), isNotEmpty);
      }
    });
  });

  group('a share', () {
    test('carries its token exactly once', () {
      final made = aShare(token: 'abc/def', path: '/api/v1/shares/abc/def/');
      expect(made.carriesToken, isTrue);

      // Everything the owner lists afterwards has none, because the server
      // stores a hash and cannot produce it again.
      expect(made.copyWith(clearToken: true).carriesToken, isFalse);
      expect(made.copyWith(clearToken: true).path, isNull);
    });

    test('every duration is inside the servers ceiling by construction', () {
      for (final duration in ShareDuration.values) {
        expect(duration.hours, greaterThan(0));
        // A week, which is `shares.valid_hours`'s cap.
        expect(duration.hours, lessThanOrEqualTo(168));
      }
    });

    test('states and durations are worded in both languages', () {
      for (final state in ShareState.values) {
        expect(state.label(en), isNotEmpty);
        expect(state.label(sw), isNotEmpty);
      }
      for (final duration in ShareDuration.values) {
        expect(duration.label(en), isNotEmpty);
        expect(duration.label(sw), isNotEmpty);
      }
    });
  });

  group('a draft', () {
    test('checks the one thing worth checking before a request', () {
      expect(const DocumentDraft(kind: 'nida', title: '  ').hasTitle, isFalse);
      expect(const DocumentDraft(kind: 'nida', title: 'ID').hasTitle, isTrue);
    });

    test('tells apart leaving a number alone from clearing it', () {
      // Null and empty are different intentions and the whole reason the
      // field is nullable — see `DocumentDraft.documentNumber`.
      const untouched = DocumentDraft(kind: 'nida', title: 'ID');
      const cleared = DocumentDraft(kind: 'nida', title: 'ID', documentNumber: '');

      expect(untouched.documentNumber, isNull);
      expect(cleared.documentNumber, '');
    });
  });

  group('what the picker hands back', () {
    test('names bytes by their header, not by a file name', () {
      expect(PickedDocument.sniff(FakeDocumentPicker.aSmallJpeg()), 'image/jpeg');
      expect(PickedDocument.sniff(FakeDocumentPicker.aPdf()), 'application/pdf');
      expect(
        PickedDocument.sniff(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
        'image/png',
      );
    });

    test('reads a RIFF file by its form type and not by its header', () {
      // `RIFF` is a container, not a format: a WebP picture and a WAV
      // recording open with the same four bytes. The form type at offset 8
      // is the evidence, and reading the header alone would have named an
      // hour of somebody's meeting as a photograph.
      List<int> riff(String form) => <int>[
        0x52, 0x49, 0x46, 0x46, // RIFF
        0x1A, 0x00, 0x00, 0x00, // size
        ...form.codeUnits,
      ];

      expect(PickedDocument.sniff(riff('WEBP')), 'image/webp');

      // The same container, two form types this upload cannot carry. AVI is
      // the one that matters: it is a real format, and a sniffer matching on
      // `RIFF` would have called it a picture.
      expect(PickedDocument.sniff(riff('AVI ')), '');
      expect(PickedDocument.sniff(riff('WAVE')), '');
    });

    test('a truncated RIFF names nothing rather than throwing', () {
      // Six bytes that begin like a WebP. Reading offset 8 past the end of
      // the list would be a `RangeError` where *not recognised* is the
      // answer — the short-PNG test's rule, for the branch that reads a
      // form type.
      expect(
        PickedDocument.sniff(const [0x52, 0x49, 0x46, 0x46, 0x1A, 0x00]),
        '',
      );
    });

    test('every type it can name is one the upload will carry', () {
      // The promise this method makes, and the defect it was broken by: the
      // file browser offered `.webp` while nothing could name one, so
      // choosing an image the browser had just greyed *in* was refused as
      // *could not be read*. The server's half is held by
      // `tests/test_wallet_formats.py`.
      expect(
        PickedDocument.accepted,
        containsAll(<String>['image/jpeg', 'image/png', 'image/webp',
          'image/heic', 'application/pdf']),
      );

      for (final bytes in <List<int>>[
        FakeDocumentPicker.aSmallJpeg(),
        FakeDocumentPicker.aPdf(),
      ]) {
        expect(PickedDocument.accepted, contains(PickedDocument.sniff(bytes)));
      }
    });

    test('recognises an iPhone photo by its brand', () {
      final heic = <int>[
        0x00, 0x00, 0x00, 0x18, // box size
        0x66, 0x74, 0x79, 0x70, // ftyp
        0x68, 0x65, 0x69, 0x63, // heic
      ];
      expect(PickedDocument.sniff(heic), 'image/heic');
    });

    test('names nothing it cannot recognise', () {
      // A GIF is a real format the server does not accept, and this is the
      // refusal arriving before anybody spends data on it.
      expect(PickedDocument.sniff(FakeDocumentPicker.aGif()), '');
      expect(PickedDocument.sniff(const []), '');
      expect(PickedDocument.sniff(const [0xFF]), '');
    });

    test('a short file is not mistaken for a long header', () {
      // Three bytes that begin like a PNG. Reading past the end would
      // throw rather than return "not recognised".
      expect(PickedDocument.sniff(const [0x89, 0x50, 0x4E]), '');
    });

    test('the fake records which source was asked for', () async {
      final picker = FakeDocumentPicker();

      await picker.pick(DocumentSource.camera);
      await picker.pick(DocumentSource.files);

      expect(picker.asked, [DocumentSource.camera, DocumentSource.files]);
    });

    test('a cancelled pick is a null and not a failure', () async {
      final picked = await FakeDocumentPicker(cancels: true).pick(
        DocumentSource.camera,
      );

      expect(picked, isNull);
    });

    test('a blocked pick throws, carrying which block it was', () async {
      final picker = FakeDocumentPicker(blocker: PickBlocker.permissionDenied);

      await expectLater(
        picker.pick(DocumentSource.camera),
        throwsA(
          isA<PickFailed>().having(
            (failure) => failure.blocker,
            'blocker',
            PickBlocker.permissionDenied,
          ),
        ),
      );
    });

    test('every source is worded in both languages', () {
      for (final source in DocumentSource.values) {
        expect(source.label(en), isNotEmpty);
        expect(source.label(sw), isNotEmpty);
      }
    });
  });

  group('a queued upload', () {
    test('writes down everything except the image', () {
      final json = anUpload().toJson();

      expect(json['document_id'], '7');
      expect(json['byte_size'], 3);
      // The one field that must never reach storage. `QueuedUpload.bytes`
      // has the argument; this is the test of it.
      expect(json.containsKey('bytes'), isFalse);
      expect(jsonEncode(json), isNot(contains('bytes')));
    });

    test('comes back from storage as interrupted, not as waiting', () {
      final restored = QueuedUpload.fromJson(
        anUpload(state: UploadState.sending).toJson(),
      );

      // The bytes are gone, so the honest state is "this did not finish"
      // rather than a queue entry that can never be sent.
      expect(restored.state, UploadState.interrupted);
      expect(restored.hasBytes, isFalse);
      expect(restored.state.canRetry, isFalse);
    });

    test('a failed one also comes back interrupted', () {
      final restored = QueuedUpload.fromJson(
        anUpload(state: UploadState.failed).toJson(),
      );

      // It would otherwise offer a retry with nothing to retry.
      expect(restored.state, UploadState.interrupted);
    });

    test('a finished one comes back as what it was', () {
      expect(
        QueuedUpload.fromJson(anUpload(state: UploadState.stored).toJson()).state,
        UploadState.stored,
      );
      expect(
        QueuedUpload.fromJson(anUpload(state: UploadState.refused).toJson()).state,
        UploadState.refused,
      );
    });

    test('survives a row written by something older', () {
      final restored = QueuedUpload.fromJson(const {'id': '1'});

      expect(restored.id, '1');
      expect(restored.byteSize, 0);
      expect(restored.state, UploadState.interrupted);
    });

    test('a refusal is never retried and a failure is', () {
      expect(UploadState.refused.canRetry, isFalse);
      expect(UploadState.failed.canRetry, isTrue);
      expect(UploadState.refused.isFinished, isTrue);
      expect(UploadState.waiting.isPending, isTrue);
    });

    test('every upload state is worded in both languages', () {
      for (final state in UploadState.values) {
        expect(state.label(en), isNotEmpty);
        expect(state.label(sw), isNotEmpty);
      }
    });
  });

  group('the kind labels', () {
    test('prefer what the server sent', () {
      expect(
        DocumentKindLabels.of(en, 'nida', fallback: 'Kitambulisho'),
        'Kitambulisho',
      );
    });

    test('fall back to this build for a kind the server did not name', () {
      expect(DocumentKindLabels.of(en, 'nida'), en.walletKindNida);
      expect(DocumentKindLabels.of(sw, 'nida'), sw.walletKindNida);
      expect(DocumentKindLabels.of(en, 'nida', fallback: '  '), en.walletKindNida);
    });

    test('make something readable of a kind nobody has heard of', () {
      // A newer server's tenth kind, with no label and no entry here.
      expect(DocumentKindLabels.of(en, 'work_permit'), 'Work permit');
      expect(DocumentKindLabels.known(en, 'work_permit'), isNull);
    });

    test('name every kind in both languages', () {
      for (final id in DocumentKindLabels.ids) {
        expect(DocumentKindLabels.known(en, id), isNotNull);
        expect(DocumentKindLabels.known(sw, id), isNotNull);
        expect(
          DocumentKindLabels.known(sw, id),
          isNot(DocumentKindLabels.known(en, id)),
          reason: '$id reads the same in both languages',
        );
      }
    });

    test('offer the mock a list in picker order, ending in Other', () {
      final all = DocumentKindLabels.all(en);

      expect(all.length, DocumentKindLabels.ids.length);
      expect(all.first.id, 'nida');
      expect(all.last.id, DocumentKindLabels.other);
    });
  });

  group('what a scan weighs', () {
    test('a stored scan says its measured size', () {
      final stored = DocumentFile(
        id: 'f1',
        contentType: 'image/jpeg',
        byteSize: 4086,
        uploadState: FileUploadState.stored,
        ocrState: OcrState.none,
      );

      expect(scanWeight(en, stored), readableBytes(en, 4086));
      expect(scanWeight(en, stored), contains('4'));
    });

    for (final state in [FileUploadState.ticketed, FileUploadState.orphaned]) {
      test('a scan in $state says it is not uploaded, not a size', () {
        // 4102 is what a client declared when it asked for the ticket, and
        // the bytes never came. Showing it reads as a file that is there.
        final waiting = DocumentFile(
          id: 'f1',
          contentType: 'image/jpeg',
          byteSize: 4102,
          uploadState: state,
          ocrState: OcrState.none,
        );

        expect(scanWeight(en, waiting), en.walletScanNotUploaded);
        expect(scanWeight(en, waiting), isNot(contains('4')));
        // And in the other language, because a half-translated wallet is
        // the state this project's l10n tests exist to prevent.
        expect(scanWeight(sw, waiting), sw.walletScanNotUploaded);
        expect(sw.walletScanNotUploaded, isNot(en.walletScanNotUploaded));
      });
    }
  });

  _levels();

}

Document aDocument({
  String id = '1',
  String kind = 'nida',
  String title = 'National ID',
  String documentNumber = '',
  bool hasNumber = false,
  int? daysUntilExpiry,
  ExpiryState expiryState = ExpiryState.unknown,
  int fileCount = 0,
}) => Document(
  id: id,
  kind: kind,
  kindLabel: 'National ID (NIDA)',
  title: title,
  documentNumber: documentNumber,
  hasNumber: hasNumber,
  numberRevealed: false,
  issuingAuthority: 'NIDA',
  remindDaysBefore: 30,
  daysUntilExpiry: daysUntilExpiry,
  expiryState: expiryState,
  fileCount: fileCount,
  byteSize: 0,
  ocrState: OcrState.none,
  notes: '',
);

DocumentFile aFile({String contentType = 'image/jpeg'}) => DocumentFile(
  id: 'f1',
  contentType: contentType,
  byteSize: 1024,
  uploadState: FileUploadState.stored,
  ocrState: OcrState.none,
);

DocumentShare aShare({String? token, String? path}) => DocumentShare(
  id: 's1',
  state: ShareState.active,
  expiresAt: DateTime(2026, 12, 10),
  createdAt: DateTime(2026, 12, 9),
  token: token,
  path: path,
);

QueuedUpload anUpload({UploadState state = UploadState.waiting}) => QueuedUpload(
  id: 'u1',
  documentId: '7',
  documentTitle: 'Driving licence',
  name: 'scan.jpg',
  contentType: 'image/jpeg',
  byteSize: 3,
  queuedAt: DateTime(2026, 12, 9, 10),
  bytes: Uint8List.fromList(const [1, 2, 3]),
  state: state,
);

// --- the level of education (close-out) ---------------------------------

void _levels() {
  group('a level of education', () {
    test('is empty for almost every document, and says nothing then', () {
      expect(EducationLevels.of(en, ''), '');
      expect(EducationLevels.of(en, '   '), '');
      expect(EducationLevels.unset, '');
      expect(EducationLevels.ids, isNot(contains(EducationLevels.unset)));
    });

    test('is worded in the reader own language', () {
      expect(EducationLevels.of(en, 'bachelor'), en.walletLevelBachelor);
      expect(EducationLevels.of(sw, 'bachelor'), sw.walletLevelBachelor);
      expect(sw.walletLevelBachelor, isNot(en.walletLevelBachelor));
    });

    test('prefers the server word, which is how a newer level reads', () {
      // The set lives in `backend/wallet/levels.py` and the server is the
      // authority on its own, so a level this build has never heard of
      // still arrives as words rather than as an id.
      expect(
        EducationLevels.of(en, 'postdoc', fallback: 'Postdoctoral'),
        'Postdoctoral',
      );
      expect(EducationLevels.known(en, 'postdoc'), isNull);
      // And without one, the id is made readable rather than shown raw.
      expect(EducationLevels.of(en, 'postdoc'), 'Postdoc');
    });

    test('climbs in order, because a shuffled list reads as a mistake', () {
      expect(EducationLevels.ids.first, 'primary');
      expect(EducationLevels.ids.last, 'doctorate');
      expect(
        EducationLevels.ids,
        containsAllInOrder(['secondary', 'advanced', 'diploma', 'bachelor']),
      );
    });
  });
}
