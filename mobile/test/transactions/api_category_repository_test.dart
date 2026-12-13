import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/api/api_client.dart';
import 'package:lifepilot_finance/features/transactions/data/api_category_repository.dart';
import 'package:lifepilot_finance/features/transactions/domain/custom_category.dart';
import 'package:lifepilot_finance/features/transactions/domain/transaction.dart';

import '../api/fake_backend.dart';

/// One of the account's own categories, as the server sends it.
///
/// Spelled out rather than assembled, like every fixture in this suite:
/// `tests/test_app_contract.py` reads this map and fails if it expects a
/// key the server does not send, and a fixture built out of another one
/// cannot be read that way.
Map<String, Object?> wireCustomCategory({
  int id = 4,
  String category = 'custom:shule',
  String label = 'Shule',
  String type = 'expense',
}) => {'id': id, 'category': category, 'label': label, 'type': type};

void main() {
  // `FakeBackend` answers a DELETE from a **described endpoint**, not
  // from the `write()` queue -- every other delete in this product
  // answers an empty 204, so the queue was never wired to them. Keyed on
  // a path substring, which is why these say the whole tail.
  ApiCategoryRepository over(FakeBackend backend) =>
      ApiCategoryRepository(client: backend.apiClient());

  group('reading', () {
    test('the account s own arrive with both ids and the typed label', () async {
      final backend = FakeBackend()
        ..endpoint('categories/custom', {'results': [wireCustomCategory()]});

      final mine = await over(backend).mine();

      expect(mine, hasLength(1));
      expect(mine.first.rowId, 4, reason: 'the row, for the delete path');
      expect(mine.first.id, 'custom:shule', reason: 'what a record carries');
      expect(mine.first.label, 'Shule');
      expect(mine.first.type, TransactionType.expense);
    });

    test('the label is kept rather than translated', () async {
      // The one repository in this app that does **not** prefer the app's
      // own wording. There is nothing in the app that could know a word
      // somebody typed.
      final backend = FakeBackend()
        ..endpoint('categories/custom', {
          'results': [
            wireCustomCategory(
              category: 'custom:mradi-wa-juma',
              label: 'Mradi wa Juma',
            ),
          ],
        });

      final mine = await over(backend).mine();

      expect(mine.first.label, 'Mradi wa Juma');
      expect(
        mine.first.category.ownLabel,
        'Mradi wa Juma',
        reason: 'carried on the category, which is where a picker reads it',
      );
    });

    test('income and expense are told apart', () async {
      final backend = FakeBackend()
        ..endpoint('categories/custom', {
          'results': [
            wireCustomCategory(
              type: 'income',
              category: 'custom:mradi',
              label: 'Mradi',
            ),
          ],
        });

      expect((await over(backend).mine()).first.type, TransactionType.income);
    });

    test('a list with nothing in it is not an error', () async {
      final backend = FakeBackend()
        ..endpoint('categories/custom', const {'results': []});

      expect(await over(backend).mine(), isEmpty);
    });
  });

  group('creating', () {
    test('it sends the side and the name, and reads the row back', () async {
      final backend = FakeBackend()..write(wireCustomCategory());

      final made = await over(backend).add(
        type: TransactionType.expense,
        label: 'Shule',
      );

      expect(backend.lastWriteBody, {'type': 'expense', 'label': 'Shule'});
      expect(made.rowId, 4);
      expect(made.id, 'custom:shule');
    });

    test('a refusal keyed on the label comes back as one', () async {
      final backend = FakeBackend()
        ..write(const {'label': ['You already have a category called Shule.']},
            status: 400);

      await expectLater(
        over(backend).add(type: TransactionType.expense, label: 'shule'),
        throwsA(isA<ApiRejected>()),
      );
    });
  });

  group('removing', () {
    test('what moved comes back per table', () async {
      final backend = FakeBackend()
        ..endpoint('categories/custom/4/', const {
          'deleted': 'custom:shule',
          'label': 'Shule',
          'moved': {'transactions': 3, 'budget_plans': 1},
          'moved_total': 4,
        });

      final removal = await over(backend).remove(4, refileTo: 'education');

      expect(removal.deleted, 'custom:shule');
      expect(removal.label, 'Shule');
      expect(removal.moved, {'transactions': 3, 'budget_plans': 1});
      expect(removal.movedTotal, 4);
    });

    test('the destination goes in the query string', () async {
      // Not the body: `ApiClient.deleteJson` sends none, and the server
      // reads `refile_to` from either place for exactly this reason.
      final backend = FakeBackend()
        ..endpoint('categories/custom/4/', const {
          'deleted': 'custom:shule',
          'label': 'Shule',
          'moved': {'transactions': 1},
          'moved_total': 1,
        });

      await over(backend).remove(4, refileTo: 'education');

      expect(backend.lastUri.path, endsWith('/categories/custom/4/'));
      expect(backend.lastUri.queryParameters['refile_to'], 'education');
    });

    test('a bare delete that is refused means records point at it', () async {
      final backend = FakeBackend()
        ..endpoint('categories/custom/4/', const {
          'category': ['3 of your records are filed under Shule.'],
        }, status: 400);

      // Not shown as an error: it is the first half of a two-step delete,
      // and the sentence is the server's with the count already in it.
      // Nothing parses that number back out — reading prose to decide what
      // a refusal meant is the second copy of the catalogue that
      // `MeetingCode` exists to prevent.
      await expectLater(
        over(backend).remove(4),
        throwsA(
          isA<CategoryInUse>().having(
            (one) => one.message,
            'message',
            contains('3 of your records'),
          ),
        ),
      );
    });

    test('a refusal on the second request stays a failure', () async {
      // An unknown destination is not "records point at it", so it must
      // not be turned into a prompt the user has already answered.
      final backend = FakeBackend()
        ..endpoint('categories/custom/4/', const {
          'category': ['Not a category.'],
        }, status: 400);

      await expectLater(
        over(backend).remove(4, refileTo: 'nonsense'),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('a category that is gone is not found', () async {
      final backend = FakeBackend()
        ..endpoint('categories/custom/99/', const {}, status: 404);

      await expectLater(
        over(backend).remove(99),
        throwsA(isA<ApiNotFound>()),
      );
    });
  });
}
