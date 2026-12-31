import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/api/api_client.dart';
import 'package:lifepilot_finance/core/config/api_config.dart';
import 'package:lifepilot_finance/core/storage/credential_store.dart';
import 'package:lifepilot_finance/features/onboarding/data/credential_vault.dart';

import 'fake_backend.dart';

void main() {
  group('the request', () {
    test('goes to the versioned path under the configured base', () async {
      final backend = StubServer(baseUrl: 'https://ledger.example');
      backend.answers({'ok': true});

      await backend.apiClient().get('/transactions/');

      expect(
        backend.lastUri.toString(),
        'https://ledger.example/api/v1/transactions/',
      );
    });

    test('survives a base url with a trailing slash', () async {
      final backend = StubServer(baseUrl: 'https://ledger.example/');
      backend.answers({'ok': true});

      await backend.apiClient().get('/transactions/');

      expect(backend.lastUri.path, '/api/v1/transactions/');
    });

    test('carries the stored credential', () async {
      final backend = StubServer();
      backend.answers({'ok': true});

      await backend.apiClient(token: 'id-token-9').get('/transactions/');

      expect(
        backend.lastRequest.headers['Authorization'],
        'Bearer id-token-9',
      );
    });

    test('sends no authorization header when there is no credential', () async {
      // Rather than "Bearer null", which a server would try to verify.
      final backend = StubServer();
      backend.answers({'ok': true});

      await backend.apiClient(token: '').get('/transactions/');

      expect(backend.lastRequest.headers.containsKey('Authorization'), isFalse);
    });

    test('reads the credential fresh on every request', () async {
      // It is refreshed in the background at launch, so a copy held in
      // memory here would be the stale one by the time it mattered.
      final store = InMemoryCredentialStore();
      await store.write(CredentialVault.idTokenKey, 'first');

      final backend = StubServer()..answers({'ok': true});

      final client = ApiClient(
        config: const ApiConfig(baseUrl: 'https://ledger.example'),
        vault: CredentialVault(store),
        client: backend.client,
      );

      await client.get('/transactions/');
      await store.write(CredentialVault.idTokenKey, 'second');
      await client.get('/transactions/');

      expect(
        backend.requests.map((r) => r.headers['Authorization']),
        ['Bearer first', 'Bearer second'],
      );
    });

    test('drops empty query parameters rather than sending blanks', () async {
      final backend = StubServer();
      backend.answers({'ok': true});

      await backend.apiClient().get(
        '/transactions/',
        query: {'search': '', 'type': 'expense', 'category': null},
      );

      expect(backend.lastUri.queryParameters, {'type': 'expense'});
    });

    test('sends JSON with a content type on a write', () async {
      final backend = StubServer();
      backend.answers({'id': 1});

      await backend.apiClient().post('/transactions/', {'amount_minor': 1200});

      expect(backend.lastRequest.headers['Content-Type'], contains('application/json'));
      expect(backend.lastBody, {'amount_minor': 1200});
    });
  });

  group('what comes back', () {
    test('a 200 is the decoded body', () async {
      final backend = StubServer();
      backend.answers({'count': 3});

      expect(await backend.apiClient().get('/transactions/'), {'count': 3});
    });

    test('a 204 is nothing, not a failure', () async {
      final backend = StubServer();
      backend.answersNothing();

      await expectLater(backend.apiClient().delete('/transactions/1/'), completes);
    });

    test('a 401 says the sign-in expired', () async {
      final backend = StubServer();
      backend.answers({'detail': 'Invalid or expired Google token.'}, status: 401);

      await expectLater(
        backend.apiClient().get('/transactions/'),
        throwsA(isA<ApiUnauthorized>()),
      );
    });

    test('a 403 is treated the same as a 401', () async {
      // Both mean "your credential will not get you in", and the only
      // thing the user can do about either is sign in again.
      final backend = StubServer();
      backend.answers({'detail': 'no'}, status: 403);

      await expectLater(
        backend.apiClient().get('/transactions/'),
        throwsA(isA<ApiUnauthorized>()),
      );
    });

    test('a 404 is its own case', () async {
      final backend = StubServer();
      backend.answers({'detail': 'Not found.'}, status: 404);

      await expectLater(
        backend.apiClient().get('/transactions/9/'),
        throwsA(isA<ApiNotFound>()),
      );
    });

    test('a 400 carries the field errors through', () async {
      final backend = StubServer();
      backend.answers({
        'amount_minor': ['Amount must be greater than zero.'],
        'category': ['salary is not a expense category.'],
      }, status: 400);

      try {
        await backend.apiClient().post('/transactions/', {});
        fail('should have thrown');
      } on ApiRejected catch (rejection) {
        expect(
          rejection.forField('amount_minor'),
          'Amount must be greater than zero.',
        );
        expect(rejection.forField('category'), contains('not a expense'));
        // The headline is one of them rather than a generic sentence, so
        // a snackbar says something specific.
        expect(rejection.message, isNotEmpty);
      }
    });

    test('a 500 says it is the server, not the user', () async {
      final backend = StubServer();
      backend.answers({'detail': 'Something went wrong on the server.'}, status: 500);

      await expectLater(
        backend.apiClient().get('/transactions/'),
        throwsA(isA<ApiBroken>()),
      );
    });

    test('an html error page does not become a crash', () async {
      // A reverse proxy answering before the application does: the body
      // is not JSON and never was.
      final backend = StubServer();
      backend.answersRaw('<html><body>502 Bad Gateway</body></html>', status: 502);

      await expectLater(
        backend.apiClient().get('/transactions/'),
        throwsA(isA<ApiBroken>()),
      );
    });

    test('a successful response that is not JSON is a failure, not data', () async {
      final backend = StubServer();
      backend.answersRaw('not json at all');

      await expectLater(
        backend.apiClient().get('/transactions/'),
        throwsA(isA<ApiBroken>()),
      );
    });

    test('an unreachable host reads as unreachable', () async {
      final backend = StubServer();
      backend.unreachable();

      await expectLater(
        backend.apiClient().get('/transactions/'),
        throwsA(isA<ApiUnreachable>()),
      );
    });
  });

  group('an expired credential', () {
    test('is reissued once and the request is sent again', () async {
      // The case this exists for is a long upload that 401s part-way: the
      // user loses the whole transfer, having done nothing wrong.
      final backend = StubServer();
      backend.answers({'detail': 'expired'}, status: 401);

      var asked = 0;
      final client = backend.apiClient(
        reissueCredential: () async {
          asked++;
          // A real reissue writes a fresh token to the keystore; here the
          // observable consequence is that the server now accepts it.
          backend.answers({'ok': true});
          return true;
        },
      );

      expect(await client.get('/transactions/'), {'ok': true});
      expect(asked, 1);
      expect(backend.requests, hasLength(2));
    });

    test('carries the new credential on the second attempt', () async {
      final store = InMemoryCredentialStore();
      await store.write(CredentialVault.idTokenKey, 'stale');

      final backend = StubServer()..answers({'detail': 'expired'}, status: 401);

      final client = ApiClient(
        config: const ApiConfig(baseUrl: 'https://ledger.example'),
        vault: CredentialVault(store),
        client: backend.client,
        reissueCredential: () async {
          await store.write(CredentialVault.idTokenKey, 'fresh');
          backend.answers({'ok': true});
          return true;
        },
      );

      await client.get('/transactions/');

      expect(
        backend.requests.map((r) => r.headers['Authorization']),
        ['Bearer stale', 'Bearer fresh'],
      );
    });

    test('is retried only once, so a real 401 still reaches the user', () async {
      final backend = StubServer();
      backend.answers({'detail': 'expired'}, status: 401);

      var asked = 0;
      final client = backend.apiClient(
        reissueCredential: () async {
          asked++;
          return true;
        },
      );

      await expectLater(
        client.get('/transactions/'),
        throwsA(isA<ApiUnauthorized>()),
      );
      expect(asked, 1);
      expect(backend.requests, hasLength(2));
    });

    test('is not retried when the provider cannot reissue', () async {
      // `SessionRestore.needsUser` — nothing is wrong, there is simply
      // nothing to do until the user signs in again.
      final backend = StubServer();
      backend.answers({'detail': 'expired'}, status: 401);

      final client = backend.apiClient(reissueCredential: () async => false);

      await expectLater(
        client.get('/transactions/'),
        throwsA(isA<ApiUnauthorized>()),
      );
      expect(backend.requests, hasLength(1));
    });

    test('is not retried when a reissue throws', () async {
      final backend = StubServer();
      backend.answers({'detail': 'expired'}, status: 401);

      final client = backend.apiClient(
        reissueCredential: () async => throw Exception('keystore is gone'),
      );

      await expectLater(
        client.get('/transactions/'),
        throwsA(isA<ApiUnauthorized>()),
      );
      expect(backend.requests, hasLength(1));
    });

    test('is not reissued for a 403, which is about permission', () async {
      final backend = StubServer();
      backend.answers({'detail': 'no'}, status: 403);

      var asked = 0;
      final client = backend.apiClient(
        reissueCredential: () async {
          asked++;
          return true;
        },
      );

      await expectLater(
        client.get('/transactions/'),
        throwsA(isA<ApiUnauthorized>()),
      );
      expect(asked, 0);
      expect(backend.requests, hasLength(1));
    });

    test('is asked for once when several requests 401 together', () async {
      // The dashboard fires half a dozen at once. One expired credential
      // needs one reissue, not six sign-in calls.
      final backend = StubServer();
      backend.answers({'detail': 'expired'}, status: 401);

      var asked = 0;
      final client = backend.apiClient(
        reissueCredential: () async {
          asked++;
          await Future<void>.delayed(const Duration(milliseconds: 10));
          backend.answers({'ok': true});
          return true;
        },
      );

      await Future.wait([
        client.get('/transactions/'),
        client.get('/budgets/'),
        client.get('/savings-goals/'),
      ]);

      expect(asked, 1);
    });

    test('a write is replayed in full, body and all', () async {
      final backend = StubServer();
      backend.answers({'detail': 'expired'}, status: 401);

      final client = backend.apiClient(
        reissueCredential: () async {
          backend.answers({'id': 7});
          return true;
        },
      );

      await client.post('/transactions/', {'amount_minor': -12000});

      expect(backend.requests, hasLength(2));
      expect(
        backend.requests.map((r) => jsonDecode(r.body)),
        [
          {'amount_minor': -12000},
          {'amount_minor': -12000},
        ],
      );
    });

    test('a client with no provider behind it does not retry', () async {
      // A development-token build, and every test that does not ask for
      // a reissue: the behaviour before this existed, unchanged.
      final backend = StubServer();
      backend.answers({'detail': 'expired'}, status: 401);

      await expectLater(
        backend.apiClient().get('/transactions/'),
        throwsA(isA<ApiUnauthorized>()),
      );
      expect(backend.requests, hasLength(1));
    });
  });

  group('the messages', () {
    test('never contain a status code or a stack trace', () async {
      final backend = StubServer();
      backend.answers({'detail': 'nope'}, status: 500);

      try {
        await backend.apiClient().get('/transactions/');
        fail('should have thrown');
      } on ApiFailure catch (failure) {
        expect(failure.message, isNot(contains('500')));
        expect(failure.message, isNot(contains('Exception')));
        expect(failure.message.endsWith('.'), isTrue);
      }
    });
  });

  group('a read that is already open', () {
    // Measured on 2026-12-28: opening the app and moving between Home and
    // Finance issued `budgets/summary/` six times and `dashboard/summary/`
    // four, identical URLs each time. These hold the half of that fix which
    // lives in the client -- simultaneous consumers sharing one request.

    test('is shared rather than sent twice', () async {
      final backend = StubServer();
      backend.answers({'ok': true});
      final client = backend.apiClient();

      // Not awaited in turn: this is two widgets asking in the same frame.
      final both = await Future.wait([
        client.get('/budgets/summary/', query: {'month': '2026-12'}),
        client.get('/budgets/summary/', query: {'month': '2026-12'}),
      ]);

      expect(backend.requests, hasLength(1));
      expect(both.first, equals(both.last));
    });

    test('is not shared with a different URL', () async {
      final backend = StubServer();
      backend.answers({'ok': true});
      final client = backend.apiClient();

      await Future.wait([
        client.get('/budgets/summary/', query: {'month': '2026-12'}),
        client.get('/budgets/summary/', query: {'month': '2026-11'}),
      ]);

      // Two months are two questions. Collapsing them would answer one
      // with the other's figures.
      expect(backend.requests, hasLength(2));
    });

    test('stops being shared once it has answered', () async {
      final backend = StubServer();
      backend.answers({'ok': true});
      final client = backend.apiClient();

      await client.get('/budgets/summary/');
      await client.get('/budgets/summary/');

      // Sharing an *open* request can never return anything staler than
      // one fetch would have. Holding the answer afterwards could, which
      // is why this is deduplication and not a cache.
      expect(backend.requests, hasLength(2));
    });

    test('hands the failure to everybody waiting, and can be retried',
        () async {
      final backend = StubServer()..unreachable();
      final client = backend.apiClient();

      final first = client.get('/budgets/summary/');
      final second = client.get('/budgets/summary/');

      await expectLater(first, throwsA(isA<Object>()));
      await expectLater(second, throwsA(isA<Object>()));
      expect(backend.requests, hasLength(1));

      // The entry is cleared on failure too, so the next attempt is a real
      // one rather than a permanent join to a dead future.
      backend
        ..throws = false
        ..answers({'ok': true});
      await client.get('/budgets/summary/');
      expect(backend.requests, hasLength(2));
    });

    test('never shares a write', () async {
      final backend = StubServer();
      backend.answers({'id': 1});
      final client = backend.apiClient();

      await Future.wait([
        client.post('/transactions/', {'amount_minor': 1000}),
        client.post('/transactions/', {'amount_minor': 1000}),
      ]);

      // Two taps on Save are two transactions the person may have meant.
      // Collapsing them is the duplicate-posting defect, not a saving.
      expect(backend.requests, hasLength(2));
    });
  });
}
