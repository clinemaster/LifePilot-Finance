import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/features/wallet/data/api_wallet_repository.dart';
import 'package:lifepilot_finance/features/wallet/domain/document_file.dart';
import 'package:lifepilot_finance/features/wallet/domain/document_share.dart';
import 'package:lifepilot_finance/features/wallet/domain/expiry.dart';
import 'package:lifepilot_finance/features/wallet/domain/wallet_repository.dart';

import '../api/fake_backend.dart';

ApiWalletRepository repositoryOver(FakeBackend backend) =>
    ApiWalletRepository(client: backend.apiClient());

Map<String, Object?> wireDocument({
  int id = 1,
  int? daysUntilExpiry = -47,
  String expiryState = 'expired',
  String number = '••••3456',
  bool hasNumber = true,
  bool asksForSides = true,
  List<String> missingSides = const ['back'],
}) => {
  'id': id,
  'kind': 'driving_licence',
  'kind_label': 'Driving licence',
  'title': 'Licence',
  'document_number': number,
  'has_number': hasNumber,
  'number_revealed': false,
  'education_level': '',
  'education_level_label': '',
  'issuing_authority': 'TRA',
  'issued_on': '2021-11-20',
  'expires_on': '2026-10-23',
  'remind_days_before': 30,
  'days_until_expiry': daysUntilExpiry,
  'expiry_state': expiryState,
  'file_count': 2,
  'asks_for_sides': asksForSides,
  'missing_sides': missingSides,
  'byte_size': 2048,
  'ocr_state': 'done',
  'notes': 'Renewal booked',
};

Map<String, Object?> wireFile({int id = 1, String side = 'front'}) => {
  'id': id,
  'content_type': 'image/jpeg',
  'byte_size': 842113,
  'upload_state': 'stored',
  'ocr_state': 'none',
  'page_count': null,
  'checksum_sha256': 'a' * 64,
  'side': side,
};

void main() {
  group('listing', () {
    test('passes the filter through as the server names it', () async {
      final backend = FakeBackend()
        ..endpoint('documents/', {
          'results': [wireDocument()],
          'count': 1,
          'total_count': 1,
        });

      await repositoryOver(backend).documents(
        kind: 'passport',
        search: '  licence  ',
        expiringWithinDays: 30,
      );

      final params = backend.lastUri.queryParameters;
      expect(params['kind'], 'passport');
      expect(params['search'], 'licence', reason: 'trimmed, not sent raw');
      expect(params['expiring_within_days'], '30');
      // Absent rather than false: an empty filter is not a filter.
      expect(params.containsKey('include_deleted'), isFalse);
      expect(params.containsKey('offset'), isFalse);
    });

    test('takes every figure as the server computed it', () async {
      final backend = FakeBackend()
        ..endpoint('documents/', {
          'results': [wireDocument()],
          'count': 1,
          'total_count': 9,
          'next_offset': 20,
        });

      final page = await repositoryOver(backend).documents();
      final document = page.documents.single;

      expect(document.daysUntilExpiry, -47);
      expect(document.expiryState, ExpiryState.expired);
      expect(document.fileCount, 2);
      expect(document.byteSize, 2048);
      expect(document.ocrState, OcrState.done);
      expect(page.total, 9);
      expect(page.nextOffset, 20);
    });

    test('a page with no next offset ends the list', () async {
      final backend = FakeBackend()
        ..endpoint('documents/', {
          'results': const [],
          'count': 0,
          'total_count': 0,
        });

      expect((await repositoryOver(backend).documents()).nextOffset, isNull);
    });
  });

  group('one document', () {
    test('a detail that is gone comes back as null, not as a failure', () async {
      final backend = FakeBackend()
        ..endpoint('documents/9/', const {'detail': 'Not found.'}, status: 404);

      expect(await repositoryOver(backend).byId('9'), isNull);
    });

    test('a reveal asks for it explicitly, because it is recorded', () async {
      final backend = FakeBackend()
        ..endpoint('documents/1/', wireDocument(number: '4001123456'));

      await repositoryOver(backend).reveal('1');

      expect(backend.lastUri.queryParameters['reveal'], 'true');
    });
  });

  group('writing', () {
    test('sends a number when there is an intention about it', () async {
      final backend = FakeBackend()..write(wireDocument());

      await repositoryOver(backend).create(
        const DocumentDraft(
          kind: 'nida',
          title: '  National ID  ',
          documentNumber: '4001123456',
        ),
      );

      final body = backend.lastWriteBody;
      expect(body['title'], 'National ID', reason: 'trimmed');
      expect(body['document_number'], '4001123456');
    });

    test('omits the number entirely when the draft leaves it alone', () async {
      final backend = FakeBackend()..write(wireDocument());

      await repositoryOver(backend).update(
        '1',
        const DocumentDraft(kind: 'nida', title: 'ID'),
      );

      // Not `null`: the server reads a present-but-null field as "clear
      // it", which is the other intention entirely.
      expect(backend.lastWriteBody.containsKey('document_number'), isFalse);
    });

    test('sends an empty number when the draft clears it', () async {
      final backend = FakeBackend()..write(wireDocument(hasNumber: false));

      await repositoryOver(backend).update(
        '1',
        const DocumentDraft(kind: 'nida', title: 'ID', documentNumber: ''),
      );

      expect(backend.lastWriteBody['document_number'], '');
    });

    test('sends dates as plain days, zero-padded', () async {
      final backend = FakeBackend()..write(wireDocument());

      await repositoryOver(backend).create(
        DocumentDraft(
          kind: 'nida',
          title: 'ID',
          issuedOn: DateTime(2026, 1, 2),
          expiresOn: DateTime(2031, 11, 30),
        ),
      );

      final body = backend.lastWriteBody;
      expect(body['issued_on'], '2026-01-02');
      expect(body['expires_on'], '2031-11-30');
    });

    test('omits a reminder window nobody chose', () async {
      final backend = FakeBackend()..write(wireDocument());

      await repositoryOver(backend).create(
        const DocumentDraft(kind: 'nida', title: 'ID'),
      );

      expect(backend.lastWriteBody.containsKey('remind_days_before'), isFalse);
    });
  });

  group('the two-step upload', () {
    test('is a ticket, the bytes, and a confirmation', () async {
      final backend = FakeBackend()
        ..write({'id': 9, 'upload_url': '/api/v1/uploads/tok/en/'})
        ..write(const {'ok': true})
        ..write(wireFile(id: 9));

      final stored = await repositoryOver(backend).upload(
        '1',
        bytes: const [1, 2, 3],
        contentType: 'image/jpeg',
      );

      expect(stored.id, '9');
      expect(stored.uploadState, FileUploadState.stored);

      final sent = backend.requests;
      expect(sent, hasLength(3));
      expect(sent[0].method, 'POST');
      expect(sent[0].url.path, endsWith('/documents/1/files/'));
      expect(sent[1].method, 'PUT');
      expect(sent[2].method, 'POST');
      expect(sent[2].url.path, endsWith('/documents/1/files/9/confirm/'));
    });

    test('declares the size and type at the ticket, before any bytes', () async {
      final backend = FakeBackend()
        ..write({'id': 9, 'upload_url': '/api/v1/uploads/tok/en/'})
        ..write(const {'ok': true})
        ..write(wireFile(id: 9));

      await repositoryOver(backend).upload(
        '1',
        bytes: const [1, 2, 3, 4],
        contentType: 'application/pdf',
      );

      // So a refusal — wrong type, too large, no room — arrives before a
      // minute of somebody's mobile data is spent.
      final ticket = jsonBody(backend.requests.first);
      expect(ticket['content_type'], 'application/pdf');
      expect(ticket['byte_size'], 4);
    });

    test('sends the bytes with no credential attached', () async {
      final backend = FakeBackend()
        ..write({'id': 9, 'upload_url': '/api/v1/uploads/tok/en/'})
        ..write(const {'ok': true})
        ..write(wireFile(id: 9));

      await repositoryOver(backend).upload(
        '1',
        bytes: const [1, 2, 3],
        contentType: 'image/jpeg',
      );

      final put = backend.requests[1];
      // The signed token in the path is the authorisation, and in
      // production that URL may point at an object store that has never
      // heard of this account's bearer token.
      expect(put.headers.keys.map((k) => k.toLowerCase()),
          isNot(contains('authorization')));
      expect(put.headers['Content-Type'], contains('image/jpeg'));
      expect(put.bodyBytes, [1, 2, 3]);
      expect(put.url.path, endsWith('/api/v1/uploads/tok/en/'));
    });
  });

  group('reading', () {
    test('a request comes back as the file, in whatever state', () async {
      final backend = FakeBackend()
        ..write({
          'job': {'id': 'j1', 'state': 'queued'},
          'file': {...wireFile(), 'ocr_state': 'queued'},
        });

      final file = await repositoryOver(backend).requestReading('1', 'f1');

      expect(file.ocrState, OcrState.queued);
    });

    test('a request for something already read still answers done', () async {
      // The endpoint answers without a `file` when there is nothing to do.
      final backend = FakeBackend()..write(const {'detail': 'Already read.'});

      final file = await repositoryOver(backend).requestReading('1', 'f1');

      expect(file.ocrState, OcrState.done);
      expect(file.id, 'f1');
    });

    test('text that exists arrives with what it was read as', () async {
      final backend = FakeBackend()
        ..endpoint('files/f1/ocr/', const {
          'text': 'JAMHURI YA MUUNGANO WA TANZANIA',
          'character_count': 31,
          'language': 'sw',
          'provider': 'tesseract',
        });

      final text = (await repositoryOver(backend).textOf('1', 'f1'))!;

      expect(text.characterCount, 31);
      // Not the interface language: somebody reading in English may
      // photograph a Kiswahili card.
      expect(text.language, 'sw');
      expect(text.provider, 'tesseract');
    });

    test('nothing read yet is null rather than an error', () async {
      final backend = FakeBackend()
        ..endpoint('files/f1/ocr/', const {'detail': 'Not found.'}, status: 404);

      expect(await repositoryOver(backend).textOf('1', 'f1'), isNull);
    });

    test('a reading still in flight is null, and the file says why', () async {
      // The 409 the server answers while a job is queued, running,
      // unsupported or failed. One question, answered in one place: the
      // file's own `ocr_state`.
      final backend = FakeBackend()
        ..endpoint('files/f1/ocr/', const {'detail': 'Not ready.'}, status: 409);

      expect(await repositoryOver(backend).textOf('1', 'f1'), isNull);
    });
  });

  group('what happened', () {
    test("arrives with the server's own words as a fallback", () async {
      final backend = FakeBackend()
        ..endpoint('documents/1/activity/', const {
          'count': 2,
          'results': [
            {
              // The server's own value (`audit/models.py`) and the
              // server's own **English**. Stage 31 found the wallet's
              // mock writing `number_revealed` here and fixed it there;
              // this fixture kept the invented value and a Kiswahili
              // label the server has never sent, which is the same
              // belief about `label` that R78 was (Stage 36).
              'event': 'document_revealed',
              'label': 'Document number revealed',
              'source_address': '41.86.1.9',
              'at': '2026-12-09T10:00:00Z',
            },
            {
              'event': 'document_created',
              'label': 'Document created',
              'source_address': null,
              'at': '2026-12-01T08:30:00Z',
            },
          ],
        });

      final history = await repositoryOver(backend).activity('1');

      expect(history, hasLength(2));
      // The label is the server's English, and only a fallback: the
      // screen writes the words from `event` (`EventLabels`, Stage 31).
      expect(history.first.label, 'Document number revealed');
      expect(history.first.isReveal, isTrue);
      expect(history.first.sourceAddress, '41.86.1.9');
      expect(history.last.sourceAddress, isEmpty);
    });

    test('an event this build has never heard of still reads', () async {
      final backend = FakeBackend()
        ..endpoint('documents/1/activity/', const {
          'results': [
            {
              'event': 'recording_transcribed',
              'label': 'Recording transcribed',
              'at': '2026-12-09T10:00:00Z',
            },
          ],
        });

      // Which is why the app holds no catalogue of event names.
      expect(
        (await repositoryOver(backend).activity('1')).single.label,
        'Recording transcribed',
      );
    });
  });

  group('sharing', () {
    test('asks in hours and omits a cap nobody set', () async {
      final backend = FakeBackend()
        ..write({
          'id': 's1',
          'state': 'active',
          'token': 'abc/def',
          'path': '/api/v1/shares/abc/def/',
          'expires_at': '2026-12-10T11:00:00Z',
          'created_at': '2026-12-09T11:00:00Z',
          'view_count': 0,
        });

      final share = await repositoryOver(backend).share(
        '1',
        duration: ShareDuration.aDay,
      );

      expect(backend.lastWriteBody['expires_in_hours'], 24);
      expect(backend.lastWriteBody.containsKey('max_views'), isFalse);
      expect(share.carriesToken, isTrue);
      expect(share.state, ShareState.active);
    });

    test('sends a cap when one was chosen', () async {
      final backend = FakeBackend()
        ..write({
          'id': 's1',
          'state': 'active',
          'token': 'abc/def',
          'path': '/api/v1/shares/abc/def/',
          'expires_at': '2026-12-10T11:00:00Z',
          'created_at': '2026-12-09T11:00:00Z',
          'max_views': 1,
          'view_count': 0,
          'views_left': 1,
        });

      final share = await repositoryOver(backend).share(
        '1',
        duration: ShareDuration.anHour,
        maxViews: 1,
      );

      expect(backend.lastWriteBody['max_views'], 1);
      expect(share.maxViews, 1);
      expect(share.viewsLeft, 1);
    });

    test('a listed share has no token, which is the servers behaviour', () async {
      final backend = FakeBackend()
        ..endpoint('documents/1/shares/', {
          'results': [
            {
              'id': 's1',
              'state': 'expired',
              'expires_at': '2026-12-08T11:00:00Z',
              'created_at': '2026-12-07T11:00:00Z',
              'view_count': 3,
            },
          ],
        });

      final share = (await repositoryOver(backend).shares('1')).single;

      expect(share.carriesToken, isFalse);
      expect(share.state, ShareState.expired);
      expect(share.hasBeenOpened, isTrue);
    });
  });

  group('the kinds', () {
    test('arrive already named by the server', () async {
      final backend = FakeBackend()
        ..endpoint('document-kinds/', const {
          'results': [
            {'id': 'nida', 'label': 'Kitambulisho cha Taifa (NIDA)'},
            {'id': 'work_permit', 'label': 'Kibali cha kazi'},
          ],
        });

      final kinds = await repositoryOver(backend).kinds();

      // Including a kind this build has never heard of, which is why the
      // app does not hold the list.
      expect(kinds.map((k) => k.id), ['nida', 'work_permit']);
      expect(kinds.last.label, 'Kibali cha kazi');
    });

    test('a kind sent without a label falls back to its id', () async {
      final backend = FakeBackend()
        ..endpoint('document-kinds/', const {
          'results': [
            {'id': 'nida'},
          ],
        });

      expect((await repositoryOver(backend).kinds()).single.label, 'nida');
    });
  });

  // A PDF has no renderer in this app, so the scan viewer offers *Open
  // file* and hands this link to the phone's browser. It used to hand over
  // what the server sent — `/api/v1/files/{token}/` — and `launchUrl` given
  // a path with no host resolves to no activity at all, so the fallback
  // copied a path naming no server and the document could not be opened.
  group('a download link', () {
    test('comes back absolute, though the server sent a path', () async {
      final backend = FakeBackend()
        ..endpoint('documents/1/files/4/download/', const {
          'url': '/api/v1/files/abc/',
          'content_type': 'application/pdf',
          'byte_size': 346778,
          'expires_in_seconds': 300,
        });

      expect(
        await repositoryOver(backend).downloadUrl('1', '4'),
        'https://ledger.example/api/v1/files/abc/',
      );
    });

    test('keeps an object store\'s own URL exactly as it arrived', () async {
      // `s3` presigns an absolute URL and the signature covers it, so
      // resolving one against this server would break it and point at the
      // wrong host besides.
      const presigned =
          'https://bucket.s3.eu-west-1.amazonaws.com/7/abc?X-Amz-Signature=d';
      final backend = FakeBackend()
        ..endpoint('documents/1/files/4/download/', const {'url': presigned});

      expect(await repositoryOver(backend).downloadUrl('1', '4'), presigned);
    });

    test('stays empty when the server sent none', () async {
      // Rather than becoming the base URL on its own, which would be a
      // link to this server's root offered as somebody's document.
      final backend = FakeBackend()
        ..endpoint('documents/1/files/4/download/', const <String, Object?>{});

      expect(await repositoryOver(backend).downloadUrl('1', '4'), '');
    });
  });
}
