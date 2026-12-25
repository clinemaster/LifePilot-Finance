import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/features/account/data/api_account_repository.dart';
import 'package:lifepilot_finance/features/account/domain/data_rights.dart';

import 'fake_backend.dart';

/// The two requests that take or destroy everything, over HTTP.
///
/// ## What is worth testing here, and what is not
///
/// Not the rules. One copy a day, a fourteen-day window, what a copy
/// contains — every one of those is the server's, and a second copy of
/// any of them in Dart would be the thing `CLAUDE.md` warns about.
///
/// What is worth testing is the **translation**, because three of these
/// four calls answer in a shape nothing else in the app uses: a `DELETE`
/// that returns a payload, a 409 that means *wait*, and a 404 that means
/// *offer to*. Getting any of those wrong turns a spinner into a button
/// or a button into a dead end.
void main() {
  ApiAccountRepository over(FakeBackend backend) =>
      ApiAccountRepository(client: backend.apiClient());

  Map<String, Object?> profile({Map<String, Object?>? deletion}) => {
    'email': 'amina.hassan@gmail.com',
    'display_name': 'Amina',
    'deletion': deletion,
  };

  group('a pending deletion', () {
    test('is read from the account payload', () async {
      final backend = FakeBackend()
        ..endpoint(
          'account',
          profile(
            deletion: {
              'requested_at': '2026-12-10T09:00:00+00:00',
              'purge_after': '2026-12-24T09:00:00+00:00',
              'can_cancel': true,
            },
          ),
        );

      final found = await over(backend).deletion();

      expect(found, isNotNull);
      expect(found!.requestedAt.toUtc().day, 10);
      expect(found.purgeAfter!.toUtc().day, 24);
      expect(found.canCancel, isTrue);
    });

    test('is null when the account has not asked', () async {
      final backend = FakeBackend()..endpoint('account', profile());

      expect(await over(backend).deletion(), isNull);
    });

    test('is null when a server older than Stage 13 says nothing', () async {
      // The field absent rather than null, which is what a server that
      // predates this feature sends. Unknown reads as *not leaving*,
      // because a banner drawn on silence would be the worse mistake.
      final backend = FakeBackend()
        ..endpoint('account', {'email': 'a@b.c'});

      expect(await over(backend).deletion(), isNull);
    });
  });

  group('asking to be deleted', () {
    test('sends a DELETE and reads the window back out of it', () async {
      final backend = FakeBackend()
        ..endpoint(
          'account',
          profile(
            deletion: {
              'requested_at': '2026-12-10T09:00:00+00:00',
              'purge_after': '2026-12-24T09:00:00+00:00',
            },
          ),
        );

      final asked = await over(backend).requestDeletion();

      expect(backend.lastRequest.method, 'DELETE');
      expect(backend.lastRequest.url.path, endsWith('/account/'));
      expect(asked.purgeAfter!.toUtc().day, 24);
    });

    test('is loud when the server says nothing about a window', () async {
      // No version of the server does this. Louder than inventing a date
      // for something irreversible.
      final backend = FakeBackend()..endpoint('account', profile());

      expect(
        () => over(backend).requestDeletion(),
        throwsA(isA<AccountUnavailable>()),
      );
    });
  });

  test('cancelling posts to restore', () async {
    final backend = FakeBackend()..endpoint('account/restore', profile());

    await over(backend).cancelDeletion();

    expect(backend.lastRequest.method, 'POST');
    expect(backend.lastRequest.url.path, endsWith('/account/restore/'));
  });

  test('asking for a copy posts to export', () async {
    final backend = FakeBackend()
      ..endpoint('account/export', {'job': {'id': 7, 'state': 'queued'}});

    await over(backend).requestExport();

    expect(backend.lastRequest.method, 'POST');
    expect(backend.lastRequest.url.path, endsWith('/account/export/'));
  });

  group('the copy', () {
    test('comes back with its link, size and checksum', () async {
      final backend = FakeBackend()
        ..endpoint('account/export', {
          'created_at': '2026-12-10T09:05:00+00:00',
          'byte_size': 184310,
          'checksum_sha256': 'abc',
          'url': '/api/v1/files/signed/',
          'expires_in_seconds': 300,
        });

      final copy = await over(backend).export();

      expect(copy.byteSize, 184310);
      // **Absolute**, though the server sent a path. Strategy §7's promise
      // is collected by opening this in a browser, and `launchUrl` given a
      // path with no host resolves to nothing — so the person was told
      // *link copied instead* and handed a clipboard naming no server.
      expect(copy.url, 'https://ledger.example/api/v1/files/signed/');
      expect(copy.checksum, 'abc');
      expect(copy.expiresInSeconds, 300);
    });

    test('keeps an object store\'s own URL exactly as it arrived', () async {
      // The `s3` provider presigns an absolute URL straight to the bucket,
      // and the signature covers it: resolving one against this server's
      // base would both break the signature and point at the wrong host.
      const presigned =
          'https://bucket.s3.eu-west-1.amazonaws.com/7/abc?X-Amz-Signature=d';
      final backend = FakeBackend()
        ..endpoint('account/export', {
          'created_at': '2026-12-10T09:05:00+00:00',
          'byte_size': 184310,
          'checksum_sha256': 'abc',
          'url': presigned,
          'expires_in_seconds': 300,
        });

      expect((await over(backend).export()).url, presigned);
    });

    test('a 409 while it is being built keeps its code', () async {
      // Which is what makes the screen wait rather than offer a button.
      final backend = FakeBackend()
        ..endpoint(
          'account/export',
          {
            'detail': 'Your copy is still being prepared.',
            'code': 'account.export.pending',
          },
          status: 409,
        );

      await expectLater(
        over(backend).export(),
        throwsA(
          isA<AccountUnavailable>().having(
            (one) => one.code,
            'code',
            AccountCode.exportPending,
          ),
        ),
      );
    });

    test('a 404 keeps its code too, and means something different', () async {
      final backend = FakeBackend()
        ..endpoint(
          'account/export',
          {
            'detail': 'You have not asked for a copy yet.',
            'code': 'account.export.none',
          },
          status: 404,
        );

      await expectLater(
        over(backend).export(),
        throwsA(
          isA<AccountUnavailable>().having(
            (one) => one.code,
            'code',
            AccountCode.exportNone,
          ),
        ),
      );
    });

    test('and the two codes are told apart by the domain, not by words', () {
      // The Stage 11 lesson: a client that matched on phrases would hold
      // a second copy of the refusal catalogue, in two languages.
      expect(AccountCode.meansWaiting(AccountCode.exportPending), isTrue);
      expect(AccountCode.meansWaiting(AccountCode.exportNone), isFalse);
      expect(AccountCode.meansNothingYet(AccountCode.exportNone), isTrue);
    });
  });
  group('what has happened to this account', () {
    test('reads the rows the server sent, newest first', () async {
      // Stage 31. The endpoint has existed since Stage 13 and nothing in
      // the app called it.
      final backend = FakeBackend()
        ..endpoint('account/activity', {
          'count': 2,
          'limit': 50,
          'results': [
            wireActivityEntry(),
            wireActivityEntry(
              event: 'signed_in',
              label: 'Signed in',
              targetKind: '',
              targetId: '',
              sourceAddress: null,
            ),
          ],
        });

      final history = await over(backend).activity();

      expect(history, hasLength(2));
      expect(history.first.event, 'share_resolved');
      expect(history.first.sourceAddress, '41.86.182.3');
      expect(history.first.isShare, isTrue);
      // A null address is an empty one here: the app has one way of
      // asking *is there an address* and it is not `null ==`.
      expect(history.last.sourceAddress, isEmpty);
    });

    test('asks for the limit it wants', () async {
      final backend = FakeBackend()
        ..endpoint('account/activity', const {'results': []});

      await over(backend).activity(limit: 25);

      expect(backend.requests.single.url.query, contains('limit=25'));
    });

    test('keeps the server label only as a fallback', () async {
      // The words come from `event`. `label` is there for an event a
      // newer server records and this build has never heard of.
      final backend = FakeBackend()
        ..endpoint('account/activity', {
          'results': [
            wireActivityEntry(event: 'something_new', label: 'Something new'),
          ],
        });

      final row = (await over(backend).activity()).single;

      expect(row.event, 'something_new');
      expect(row.label, 'Something new');
    });
  });
}
