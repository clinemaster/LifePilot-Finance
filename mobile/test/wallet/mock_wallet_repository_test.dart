import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/api/api_client.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/features/wallet/data/fake_document_picker.dart';
import 'package:lifepilot_finance/features/wallet/data/mock_wallet_repository.dart';
import 'package:lifepilot_finance/features/wallet/domain/document_file.dart';
import 'package:lifepilot_finance/features/wallet/domain/document_share.dart';
import 'package:lifepilot_finance/features/wallet/domain/expiry.dart';
import 'package:lifepilot_finance/features/wallet/domain/wallet_repository.dart';

final AppStrings en = lookupAppStrings(const Locale('en'));

/// Pinned, because every expiry state in the seeded wallet is relative to
/// it and a real clock would make these tests pass on different days for
/// different reasons.
final DateTime now = DateTime(2026, 12, 9, 11, 30);

MockWalletRepository mock({
  MockWalletScenario scenario = MockWalletScenario.normal,
  List<HeldDocument>? seed,
  Duration readingTime = Duration.zero,
}) => MockWalletRepository(
  now: () => now,
  strings: en,
  scenario: scenario,
  delay: Duration.zero,
  readingTime: readingTime,
  seed: seed,
);

void main() {
  group('the seeded wallet', () {
    test('covers all four expiry states, which is what it is for', () async {
      final page = await mock().documents();

      final states = {
        for (final document in page.documents) document.expiryState,
      };
      expect(states, {
        ExpiryState.expired,
        ExpiryState.expiringSoon,
        ExpiryState.valid,
        ExpiryState.unknown,
      });
    });

    test('is ordered soonest to expire, with no-expiry last', () async {
      final page = await mock().documents();
      final order = [for (final d in page.documents) d.expiryState];

      // Expired first (the most negative day count), then the window, then
      // valid — and the two with no date after every one that has one.
      expect(order.first, ExpiryState.expired);
      expect(order.last, ExpiryState.unknown);
      expect(
        order.indexOf(ExpiryState.expiringSoon),
        lessThan(order.indexOf(ExpiryState.valid)),
      );
    });

    test('does not go stale as the year turns', () async {
      // Two years on, the same seed still has an expired licence and a NIDA
      // card inside its window — because the dates are relative.
      final later = MockWalletRepository(
        now: () => DateTime(2028, 6, 1),
        strings: en,
        delay: Duration.zero,
      );

      final page = await later.documents();
      final states = {for (final d in page.documents) d.expiryState};

      expect(states, contains(ExpiryState.expired));
      expect(states, contains(ExpiryState.expiringSoon));
    });
  });

  group('the figures it computes, as the server computes them', () {
    test('a document expiring today is still valid today', () async {
      final repository = mock(
        seed: [held(id: '1', expiresOn: DateTime(2026, 12, 9))],
      );

      final document = (await repository.byId('1'))!;
      expect(document.daysUntilExpiry, 0);
      // `expiry.state_of`'s boundary: `>= 0`, because that is what an
      // expiry date means on a card.
      expect(document.expiryState, ExpiryState.expiringSoon);
    });

    test('a day later it is expired, and the count turns negative', () async {
      final repository = mock(
        seed: [held(id: '1', expiresOn: DateTime(2026, 12, 8))],
      );

      final document = (await repository.byId('1'))!;
      expect(document.daysUntilExpiry, -1);
      expect(document.expiryState, ExpiryState.expired);
    });

    test('the window is per document', () async {
      final repository = mock(
        seed: [
          held(id: '1', expiresOn: DateTime(2027, 6, 1)),
          held(id: '2', expiresOn: DateTime(2027, 6, 1), remindDaysBefore: 365),
        ],
      );

      // The same date, 174 days out: outside a thirty-day window and
      // inside a year-long one.
      expect((await repository.byId('1'))!.expiryState, ExpiryState.valid);
      expect(
        (await repository.byId('2'))!.expiryState,
        ExpiryState.expiringSoon,
      );
    });

    test('a window past the ceiling is clamped rather than refused', () async {
      final repository = mock(
        seed: [held(id: '1', expiresOn: DateTime(2027, 1, 1), remindDaysBefore: 5000)],
      );

      // `expiry.valid_window` clamps on the read path; the refusal is on
      // the write, which is tested below.
      expect((await repository.byId('1'))!.remindDaysBefore, 730);
    });

    test('a document with no expiry date says nothing about expiry', () async {
      final repository = mock(seed: [held(id: '1')]);
      final document = (await repository.byId('1'))!;

      expect(document.daysUntilExpiry, isNull);
      expect(document.expiryState, ExpiryState.unknown);
    });

    test('the number is masked to its last four digits', () async {
      final repository = mock(
        seed: [held(id: '1', number: '19900114 12345 00001 23')],
      );

      final document = (await repository.byId('1'))!;
      expect(document.documentNumber, '••••0123');
      expect(document.hasNumber, isTrue);
      expect(document.numberRevealed, isFalse);
    });

    test('a short number is masked without padding', () async {
      final repository = mock(seed: [held(id: '1', number: '12')]);

      expect((await repository.byId('1'))!.documentNumber, '••••12');
    });

    test('a document with no number has no mask and no reveal', () async {
      final repository = mock(seed: [held(id: '1')]);
      final document = (await repository.byId('1'))!;

      expect(document.documentNumber, '');
      expect(document.hasNumber, isFalse);
    });

    test('the roll-up is the least finished state among the files', () async {
      final repository = mock(
        seed: [
          held(
            id: '1',
            files: [
              file(id: 'f1', ocrState: OcrState.done),
              file(id: 'f2', ocrState: OcrState.queued),
            ],
          ),
        ],
      );

      // One page still being read means the document has not been read.
      expect((await repository.byId('1'))!.ocrState, OcrState.queued);
    });

    test('byte size and file count are the sum of what is stored', () async {
      final repository = mock(
        seed: [
          held(
            id: '1',
            files: [file(id: 'f1', byteSize: 100), file(id: 'f2', byteSize: 250)],
          ),
        ],
      );

      final document = (await repository.byId('1'))!;
      expect(document.fileCount, 2);
      expect(document.byteSize, 350);
    });
  });

  group('revealing', () {
    test('answers with the full number', () async {
      final repository = mock(seed: [held(id: '1', number: '4001123456')]);

      final revealed = (await repository.reveal('1'))!;
      expect(revealed.documentNumber, '4001123456');
      expect(revealed.numberRevealed, isTrue);
    });

    test('is recorded once per reveal, which is why it is not a flag', () async {
      final repository = mock(seed: [held(id: '1', number: '4001123456')]);

      await repository.byId('1');
      await repository.byId('1');
      expect(repository.all.first.reveals, 0);

      await repository.reveal('1');
      expect(repository.all.first.reveals, 1);
    });

    test('a document that is gone reveals nothing rather than throwing', () async {
      expect(await mock().reveal('nope'), isNull);
    });
  });

  group('the filters, as the server applies them', () {
    test('search looks at the title, the authority and the notes', () async {
      final repository = mock();

      expect((await repository.documents(search: 'licence')).total, 1);
      expect((await repository.documents(search: 'NIDA')).total, 1);
      expect((await repository.documents(search: 'Ubungo')).total, 1);
    });

    test('search does not look at the number, because it cannot', () async {
      // Encrypted on the server, so neither side can search it. A mock that
      // could would be promising something the product does not do.
      final repository = mock(
        seed: [held(id: '1', title: 'ID', number: '4001123456')],
      );

      expect((await repository.documents(search: '4001')).total, 0);
    });

    test('by kind', () async {
      expect((await mock().documents(kind: 'passport')).total, 1);
      expect((await mock().documents(kind: 'nida')).total, 1);
    });

    test('needs-renewing includes what has already expired', () async {
      // `expiry.is_expiring_within`: somebody asking what needs renewing in
      // the next month wants the licence that expired seven weeks ago more
      // than the one expiring next month.
      final page = await mock().documents(expiringWithinDays: 30);
      final states = {for (final d in page.documents) d.expiryState};

      expect(states, contains(ExpiryState.expired));
      expect(states, contains(ExpiryState.expiringSoon));
      expect(states, isNot(contains(ExpiryState.valid)));
      expect(states, isNot(contains(ExpiryState.unknown)));
    });

    test('a deleted document leaves every list', () async {
      final repository = mock();
      final before = (await repository.documents()).total;

      await repository.delete('1');

      expect((await repository.documents()).total, before - 1);
      // Soft: it is still there, and still reachable with the flag the
      // server offers.
      expect((await repository.documents(includeDeleted: true)).total, before);
    });
  });

  group('writing', () {
    test('a new document comes back with the figures already made', () async {
      final repository = mock();

      final saved = await repository.create(
        const DocumentDraft(
          kind: 'driving_licence',
          title: 'Licence',
          documentNumber: '4001123456',
        ),
      );

      expect(saved.title, 'Licence');
      expect(saved.documentNumber, '••••3456');
      expect(saved.fileCount, 0);
    });

    test('a blank name is refused, with the field named', () async {
      await expectLater(
        mock().create(const DocumentDraft(kind: 'nida', title: '  ')),
        throwsA(
          isA<ApiRejected>().having(
            (failure) => failure.forField('title'),
            'the field',
            isNotNull,
          ),
        ),
      );
    });

    test('a kind nobody has heard of is refused', () async {
      await expectLater(
        mock().create(const DocumentDraft(kind: 'spaceship', title: 'X')),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('dates the wrong way round are refused', () async {
      await expectLater(
        mock().create(
          DocumentDraft(
            kind: 'nida',
            title: 'ID',
            issuedOn: DateTime(2026, 12, 9),
            expiresOn: DateTime(2026, 12, 8),
          ),
        ),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('equal dates are allowed, because a one-day permit is real', () async {
      final saved = await mock().create(
        DocumentDraft(
          kind: 'other',
          title: 'Permit',
          issuedOn: DateTime(2026, 12, 9),
          expiresOn: DateTime(2026, 12, 9),
        ),
      );

      expect(saved.expiresOn, DateTime(2026, 12, 9));
    });

    test('a reminder window past two years is refused on the write', () async {
      await expectLater(
        mock().create(
          const DocumentDraft(kind: 'nida', title: 'ID', remindDaysBefore: 5000),
        ),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('an edit with no number leaves the stored one alone', () async {
      final repository = mock(seed: [held(id: '1', number: '4001123456')]);

      await repository.update(
        '1',
        const DocumentDraft(kind: 'nida', title: 'Renamed'),
      );

      expect(repository.all.first.number, '4001123456');
      expect((await repository.byId('1'))!.title, 'Renamed');
    });

    test('an edit with an empty number clears it', () async {
      final repository = mock(seed: [held(id: '1', number: '4001123456')]);

      await repository.update(
        '1',
        const DocumentDraft(kind: 'nida', title: 'ID', documentNumber: ''),
      );

      expect(repository.all.first.number, '');
      expect((await repository.byId('1'))!.hasNumber, isFalse);
    });

    test('a document that is gone is a 404, not a crash', () async {
      await expectLater(
        mock().update('nope', const DocumentDraft(kind: 'nida', title: 'X')),
        throwsA(isA<ApiNotFound>()),
      );
    });
  });

  group('uploading', () {
    test('stores the bytes and reports what the store knows', () async {
      final repository = mock(seed: [held(id: '1')]);

      final stored = await repository.upload(
        '1',
        bytes: FakeDocumentPicker.aSmallJpeg(),
        contentType: 'image/jpeg',
      );

      expect(stored.uploadState, FileUploadState.stored);
      expect(stored.byteSize, FakeDocumentPicker.aSmallJpeg().length);
      expect(stored.checksum, hasLength(64));
      expect(stored.ocrState, OcrState.none, reason: 'nobody has asked');
    });

    test('a type the server does not take is refused before the bytes', () async {
      final repository = mock(seed: [held(id: '1')]);

      await expectLater(
        repository.upload(
          '1',
          bytes: FakeDocumentPicker.aGif(),
          contentType: 'image/gif',
        ),
        throwsA(isA<ApiRejected>()),
      );
      expect(repository.all.first.files, isEmpty);
    });

    test('an empty file is refused', () async {
      final repository = mock(seed: [held(id: '1')]);

      await expectLater(
        repository.upload('1', bytes: const [], contentType: 'image/jpeg'),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('a photograph past ten megabytes is refused', () async {
      final repository = mock(seed: [held(id: '1')]);
      final big = [
        ...FakeDocumentPicker.aSmallJpeg(),
        ...List.filled(MockWalletRepository.maxFileBytes['image/jpeg']!, 0),
      ];

      await expectLater(
        repository.upload('1', bytes: big, contentType: 'image/jpeg'),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('a PDF is allowed more than a photograph, as the server allows', () async {
      final repository = mock(seed: [held(id: '1')]);
      // Twelve megabytes: refused as an image, accepted as a scanned
      // multi-page document.
      final twelveMegabytes = [
        ...FakeDocumentPicker.aPdf(),
        ...List.filled(12 * 1024 * 1024, 0),
      ];

      final stored = await repository.upload(
        '1',
        bytes: twelveMegabytes,
        contentType: 'application/pdf',
      );

      expect(stored.byteSize, twelveMegabytes.length);
    });

    test('an eleventh file on one document is refused', () async {
      final repository = mock(
        seed: [
          held(
            id: '1',
            files: [
              for (var i = 0; i < MockWalletRepository.maxFilesPerDocument; i++)
                file(id: 'f$i'),
            ],
          ),
        ],
      );

      await expectLater(
        repository.upload(
          '1',
          bytes: FakeDocumentPicker.aSmallJpeg(),
          contentType: 'image/jpeg',
        ),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('a full account is refused at the ticket', () async {
      final repository = mock(
        scenario: MockWalletScenario.quotaFull,
        seed: [held(id: '1')],
      );

      await expectLater(
        repository.upload(
          '1',
          bytes: FakeDocumentPicker.aSmallJpeg(),
          contentType: 'image/jpeg',
        ),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('the failing scenario fails after the ticket, not before', () async {
      final repository = mock(
        scenario: MockWalletScenario.uploadFails,
        seed: [held(id: '1')],
      );

      // `ApiBroken` rather than `ApiRejected`: nothing is wrong with the
      // file, so the queue retries this one instead of giving up.
      await expectLater(
        repository.upload(
          '1',
          bytes: FakeDocumentPicker.aSmallJpeg(),
          contentType: 'image/jpeg',
        ),
        throwsA(isA<ApiBroken>()),
      );
    });

    test('removing a file takes its reading with it', () async {
      final repository = mock(
        seed: [
          held(
            id: '1',
            files: [file(id: 'f1', ocrState: OcrState.done)],
            texts: {'f1': 'NIDA'},
          ),
        ],
      );

      await repository.deleteFile('1', 'f1');

      expect(repository.all.first.files, isEmpty);
      expect(repository.all.first.texts, isEmpty);
    });
  });

  group('the allowance', () {
    test('adds up what is stored and leaves the rest to the server', () async {
      final repository = mock(
        seed: [held(id: '1', files: [file(id: 'f1', byteSize: 1024)])],
      );

      final usage = await repository.usage();
      expect(usage.usedBytes, 1024);
      expect(usage.quotaBytes, MockWalletRepository.quotaBytes);
      expect(usage.remainingBytes, MockWalletRepository.quotaBytes - 1024);
      expect(usage.fileCount, 1);
      expect(usage.documentCount, 1);
    });

    test('a deleted document stops counting against it', () async {
      final repository = mock(
        seed: [held(id: '1', files: [file(id: 'f1', byteSize: 1024)])],
      );

      await repository.delete('1');

      expect((await repository.usage()).usedBytes, 0);
    });

    test('the full scenario reads as full', () async {
      final usage = await mock(scenario: MockWalletScenario.quotaFull).usage();

      expect(usage.isFull, isTrue);
      expect(usage.remainingBytes, 0);
      expect(usage.portionUsed, 1.0);
    });
  });

  group('reading a scan', () {
    test('answers while the work is still queued', () async {
      final repository = mock(
        seed: [held(id: '1', files: [file(id: 'f1')])],
        readingTime: const Duration(milliseconds: 20),
      );

      final queued = await repository.requestReading('1', 'f1');

      // The whole point of the job queue: an expensive read does not hold
      // the request open.
      expect(queued.ocrState, OcrState.queued);
      expect(await repository.textOf('1', 'f1'), isNull);
    });

    test('the text arrives once the work finishes', () async {
      final repository = mock(
        seed: [held(id: '1', number: '4001123456', files: [file(id: 'f1')])],
        readingTime: const Duration(milliseconds: 10),
      );

      await repository.requestReading('1', 'f1');
      await Future<void>.delayed(const Duration(milliseconds: 30));

      final files = await repository.files('1');
      expect(files.single.ocrState, OcrState.done);

      final text = (await repository.textOf('1', 'f1'))!;
      expect(text.text, contains('4001123456'));
      expect(text.characterCount, text.text.length);
    });

    test('the failing scenario fails once and then works', () async {
      final repository = mock(
        scenario: MockWalletScenario.ocrFails,
        seed: [held(id: '1', files: [file(id: 'f1')])],
        readingTime: const Duration(milliseconds: 10),
      );

      await repository.requestReading('1', 'f1');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect((await repository.files('1')).single.ocrState, OcrState.failed);

      // "Try again" has to be a control somebody can watch working.
      await repository.requestReading('1', 'f1');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect((await repository.files('1')).single.ocrState, OcrState.done);
    });

    test('asking for a reading that is done changes nothing', () async {
      final repository = mock(
        seed: [
          held(
            id: '1',
            files: [file(id: 'f1', ocrState: OcrState.done)],
            texts: {'f1': 'NIDA'},
          ),
        ],
      );

      expect(
        (await repository.requestReading('1', 'f1')).ocrState,
        OcrState.done,
      );
      expect((await repository.textOf('1', 'f1'))!.text, 'NIDA');
    });

    test('a file that is gone is a 404', () async {
      final repository = mock(seed: [held(id: '1')]);

      await expectLater(
        repository.requestReading('1', 'nope'),
        throwsA(isA<ApiNotFound>()),
      );
    });
  });

  group('sharing', () {
    test('a new link carries its token exactly once', () async {
      final repository = mock(seed: [held(id: '1', files: [file(id: 'f1')])]);

      final made = await repository.share('1', duration: ShareDuration.aDay);
      expect(made.carriesToken, isTrue);
      expect(made.path, contains(made.token!));

      // And never again, because the server keeps only a hash.
      final listed = await repository.shares('1');
      expect(listed.single.carriesToken, isFalse);
      expect(listed.single.path, isNull);
    });

    test('the token is shaped like the one the server makes', () async {
      final repository = mock(seed: [held(id: '1', files: [file(id: 'f1')])]);

      // `secrets.token_urlsafe(32)`: 43 URL-safe base64 characters and no
      // slash, because the route that resolves one is `<str:token>`. A
      // mock handing out a slash would be a mock whose links the server
      // could not resolve.
      final made = await repository.share('1', duration: ShareDuration.anHour);
      expect(made.token, hasLength(43));
      expect(made.token, isNot(contains('/')));
      expect(made.token, matches(RegExp(r'^[A-Za-z0-9_-]+$')));
    });

    test('a document with no scans cannot be shared', () async {
      final repository = mock(seed: [held(id: '1')]);

      await expectLater(
        repository.share('1', duration: ShareDuration.aDay),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('a cap below one is refused', () async {
      final repository = mock(seed: [held(id: '1', files: [file(id: 'f1')])]);

      await expectLater(
        repository.share('1', duration: ShareDuration.aDay, maxViews: 0),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('a link reads as expired once its hour has passed', () async {
      final repository = MockWalletRepository(
        now: () => now,
        strings: en,
        delay: Duration.zero,
        seed: [held(id: '1', files: [file(id: 'f1')])],
      );
      await repository.share('1', duration: ShareDuration.anHour);

      // The same share, looked at two hours later. The state is re-stated
      // on read rather than frozen at creation.
      final later = MockWalletRepository(
        now: () => now.add(const Duration(hours: 2)),
        strings: en,
        delay: Duration.zero,
        seed: repository.all,
      );

      expect((await later.shares('1')).single.state, ShareState.expired);
    });

    test('a used-up link reads as exhausted', () async {
      final repository = mock(seed: [held(id: '1', files: [file(id: 'f1')])]);
      final made = await repository.share(
        '1',
        duration: ShareDuration.aDay,
        maxViews: 1,
      );

      // As if somebody had opened it.
      final held0 = repository.all.first;
      held0.shares[0] = made.copyWith(viewCount: 1, viewsLeft: 0);

      expect((await repository.shares('1')).single.state, ShareState.exhausted);
    });

    test('revoking stops it and drops the token for good', () async {
      final repository = mock(seed: [held(id: '1', files: [file(id: 'f1')])]);
      final made = await repository.share('1', duration: ShareDuration.aWeek);

      await repository.revokeShare('1', made.id);

      final listed = (await repository.shares('1')).single;
      expect(listed.state, ShareState.revoked);
      expect(listed.carriesToken, isFalse);
      expect(listed.revokedAt, isNotNull);
    });

    test('revoking something that is not there is a 404', () async {
      final repository = mock(seed: [held(id: '1')]);

      await expectLater(
        repository.revokeShare('1', 'nope'),
        throwsA(isA<ApiNotFound>()),
      );
    });
  });

  group('what happened', () {
    test('records filing, revealing, scanning and sharing', () async {
      final repository = mock();

      final saved = await repository.create(
        const DocumentDraft(kind: 'nida', title: 'ID', documentNumber: '12345678'),
      );
      await repository.reveal(saved.id);
      await repository.upload(
        saved.id,
        bytes: FakeDocumentPicker.aSmallJpeg(),
        contentType: 'image/jpeg',
      );
      await repository.share(saved.id, duration: ShareDuration.aDay);

      final history = await repository.activity(saved.id);

      // Newest first, which is `trail.for_target`'s ordering.
      expect(
        history.map((event) => event.event),
        ['share_created', 'file_stored', 'number_revealed', 'document_created'],
      );
    });

    test('an ordinary read records nothing', () async {
      final repository = mock(seed: [held(id: '1', number: '12345678')]);
      await repository.byId('1');
      await repository.documents();

      expect(await repository.activity('1'), isEmpty);
    });

    test('holds no part of what it is auditing', () async {
      final repository = mock();
      final saved = await repository.create(
        const DocumentDraft(
          kind: 'nida',
          title: 'My NIDA card',
          documentNumber: '19900114123450000123',
        ),
      );
      await repository.reveal(saved.id);

      // There is no free-text column on an audit row for a title or a
      // number to end up in — see `audit/models.py`.
      final text = (await repository.activity(saved.id))
          .map((event) => '${event.event} ${event.label}')
          .join();
      expect(text, isNot(contains('My NIDA card')));
      expect(text, isNot(contains('19900114')));
    });
  });

  group('the kinds', () {
    test('are served in picker order, named in the readers language', () async {
      final kinds = await mock().kinds();

      expect(kinds.first.id, 'nida');
      expect(kinds.first.label, en.walletKindNida);
      expect(kinds.last.id, 'other');
    });
  });
}

HeldDocument held({
  required String id,
  String kind = 'nida',
  String title = 'National ID',
  String number = '',
  String authority = 'NIDA',
  DateTime? expiresOn,
  int? remindDaysBefore,
  String notes = '',
  List<DocumentFile>? files,
  Map<String, String>? texts,
}) => HeldDocument(
  id: id,
  kind: kind,
  title: title,
  number: number,
  issuingAuthority: authority,
  expiresOn: expiresOn,
  remindDaysBefore: remindDaysBefore,
  notes: notes,
  files: files,
  texts: texts,
);

DocumentFile file({
  String id = 'f1',
  int byteSize = 1024,
  OcrState ocrState = OcrState.none,
}) => DocumentFile(
  id: id,
  contentType: 'image/jpeg',
  byteSize: byteSize,
  uploadState: FileUploadState.stored,
  ocrState: ocrState,
);
