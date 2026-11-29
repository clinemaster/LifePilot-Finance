import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/features/assistant/data/api_assistant_repository.dart';
import 'package:lifepilot_finance/features/assistant/domain/assistant_insight.dart';
import 'package:lifepilot_finance/features/assistant/domain/assistant_repository.dart';
import 'package:lifepilot_finance/features/assistant/domain/chat_message.dart';

import 'fake_backend.dart';

/// The contract between the assistant screen and the server: a question
/// out, words and already-calculated figures back, and no arithmetic on
/// this side of the line.
final DateTime today = DateTime(2026, 11, 26, 15, 30);

ApiAssistantRepository repositoryOver(FakeBackend backend) =>
    ApiAssistantRepository(client: backend.apiClient(), now: () => today);

void main() {
  group('asking', () {
    test('posts the question and the device date', () async {
      final backend = FakeBackend()..write(wireAnswer(), status: 200);

      await repositoryOver(
        backend,
      ).ask(question: 'How much did I spend this month?');

      final posted = backend.lastWrite;
      expect(posted.method, 'POST');
      expect(posted.url.path, '/api/v1/assistant/chat/');
      expect(
        backend.lastWriteBody['message'],
        'How much did I spend this month?',
      );
      expect(backend.lastWriteBody['today'], '2026-11-26');
    });

    test('a new thread sends no conversation id', () async {
      final backend = FakeBackend()..write(wireAnswer(), status: 200);

      await repositoryOver(backend).ask(question: 'How much did I spend?');

      expect(backend.lastWriteBody.containsKey('conversation_id'), isFalse);
    });

    test('a follow-up continues the thread', () async {
      final backend = FakeBackend()..write(wireAnswer(), status: 200);

      await repositoryOver(
        backend,
      ).ask(question: 'And my budget?', conversationId: '7');

      expect(backend.lastWriteBody['conversation_id'], 7);
    });

    test('the answer and its id come back', () async {
      final backend = FakeBackend()
        ..write(
          wireAnswer(
            conversationId: 42,
            response: 'You have spent TSh 508,000 this month.',
            title: 'How much did I spend this month?',
          ),
          status: 200,
        );

      final reply = await repositoryOver(
        backend,
      ).ask(question: 'How much did I spend this month?');

      expect(reply.text, 'You have spent TSh 508,000 this month.');
      expect(reply.conversationId, '42');
      expect(reply.title, 'How much did I spend this month?');
    });

    test('the follow-up questions are the server list', () async {
      final backend = FakeBackend()
        ..write(
          wireAnswer(suggestions: ['Compare this month with last month.']),
          status: 200,
        );

      final reply = await repositoryOver(backend).ask(question: 'anything');

      expect(reply.followUps, ['Compare this month with last month.']);
    });

    test('no arithmetic happens here', () async {
      /// Every figure is taken as sent: this class renders, it does not
      /// work anything out.
      final backend = FakeBackend()
        ..write(
          wireAnswer(
            insights: [
              wireInsight(amount: 508000, ratio: 0.635),
            ],
          ),
          status: 200,
        );

      final reply = await repositoryOver(backend).ask(question: 'anything');

      final card = reply.insights.single;
      expect(card.amount!.minorUnits, 508000);
      expect(card.ratio, 0.635);
    });

    test('a card carries its rows and their shares', () async {
      final backend = FakeBackend()
        ..write(
          wireAnswer(
            insights: [
              wireInsight(
                title: 'Where it went',
                rows: [
                  wireInsightRow(label: 'Housing', value: 'TSh 450,000'),
                  wireInsightRow(
                    label: 'Bills',
                    value: 'TSh 38,000',
                    share: 0.07,
                  ),
                ],
              ),
            ],
          ),
          status: 200,
        );

      final card = (await repositoryOver(
        backend,
      ).ask(question: 'where')).insights.single;

      expect(card.title, 'Where it went');
      expect(card.rows.map((r) => r.label), ['Housing', 'Bills']);
      expect(card.rows.last.share, 0.07);
    });

    test('a tone this build does not know reads as neutral', () async {
      final backend = FakeBackend()
        ..write(
          wireAnswer(insights: [wireInsight(tone: 'jubilant')]),
          status: 200,
        );

      final card = (await repositoryOver(
        backend,
      ).ask(question: 'anything')).insights.single;

      expect(card.tone, InsightTone.neutral);
    });

    test('an answer with no cards is still an answer', () async {
      final backend = FakeBackend()
        ..write(
          wireAnswer(response: 'I can look at what you have recorded.'),
          status: 200,
        );

      final reply = await repositoryOver(backend).ask(question: 'hello');

      expect(reply.insights, isEmpty);
      expect(reply.text, isNotEmpty);
    });
  });

  group('failures say what to do', () {
    test('a refusal surfaces the sentence the server wrote', () async {
      final backend = FakeBackend()
        ..write({
          'message': ['Ask me something about your money.'],
        }, status: 400);

      await expectLater(
        repositoryOver(backend).ask(question: '  '),
        throwsA(
          predicate(
            (e) => '$e'.contains('Ask me something about your money'),
            'carries the reason',
          ),
        ),
      );
    });

    test('an unreachable server says so plainly', () async {
      final backend = FakeBackend.unreachable();

      await expectLater(
        repositoryOver(backend).ask(question: 'How much did I spend?'),
        throwsA(
          predicate(
            (e) =>
                e is AssistantUnavailable &&
                e.message.contains('Check your connection'),
            'tells the user what to do',
          ),
        ),
      );
    });

    test('an expired session says to sign in again', () async {
      final backend = FakeBackend()
        ..write({'detail': 'Invalid token.'}, status: 401);

      await expectLater(
        repositoryOver(backend).ask(question: 'How much did I spend?'),
        throwsA(
          predicate(
            (e) =>
                e is AssistantUnavailable &&
                e.message.contains('Sign in again'),
            'names the fix',
          ),
        ),
      );
    });

    test('no stack trace or status code reaches the user', () async {
      final backend = FakeBackend()
        ..write({'detail': 'Internal Server Error'}, status: 500);

      try {
        await repositoryOver(backend).ask(question: 'How much did I spend?');
        fail('expected a failure');
      } on AssistantUnavailable catch (failure) {
        expect(failure.message, isNot(contains('500')));
        expect(failure.message, isNot(contains('Exception')));
      }
    });
  });

  group('conversations live on the server', () {
    test('the history comes back newest first, as sent', () async {
      final backend = FakeBackend()
        ..endpoint(
          'assistant/conversations',
          wireConversations(
            results: [
              wireConversation(id: 2, title: 'How much have I saved?'),
              wireConversation(id: 1, title: 'Am I within my budget?'),
            ],
          ),
        );

      final history = await repositoryOver(backend).conversations();

      expect(history.map((c) => c.title), [
        'How much have I saved?',
        'Am I within my budget?',
      ]);
      expect(history.first.id, '2');
    });

    test('a history row carries no messages until it is opened', () async {
      final backend = FakeBackend()
        ..endpoint(
          'assistant/conversations',
          wireConversations(results: [wireConversation()]),
        );

      expect(
        (await repositoryOver(backend).conversations()).single.messages,
        isEmpty,
      );
    });

    test('opening one fetches its messages in reading order', () async {
      final backend = FakeBackend()
        ..detail(
          wireConversation(
            messages: [
              wireChatMessage(id: 1, role: 'user', content: 'How much?'),
              wireChatMessage(
                id: 2,
                role: 'assistant',
                content: 'You have spent TSh 508,000.',
              ),
            ],
          ),
        );

      final messages = await repositoryOver(backend).messagesIn('1');

      expect(messages.map((m) => m.author), [
        MessageAuthor.user,
        MessageAuthor.assistant,
      ]);
      expect(messages.last.text, 'You have spent TSh 508,000.');
    });

    test('a reopened thread shows words, never stale cards', () async {
      /// A figure redrawn now would claim to be current when nothing
      /// re-read the ledger.
      final backend = FakeBackend()
        ..detail(
          wireConversation(
            messages: [
              wireChatMessage(
                id: 2,
                role: 'assistant',
                content: 'You have spent TSh 508,000.',
              ),
            ],
          ),
        );

      final messages = await repositoryOver(backend).messagesIn('1');

      expect(messages.single.insights, isEmpty);
      expect(messages.single.followUps, isEmpty);
    });

    test('deleting one goes to the server', () async {
      final backend = FakeBackend();

      await repositoryOver(backend).deleteConversation('5');

      expect(backend.lastWrite.method, 'DELETE');
      expect(
        backend.lastWrite.url.path,
        '/api/v1/assistant/conversations/5/',
      );
    });

    test('it declares that it is remote', () {
      expect(repositoryOver(FakeBackend()).isRemote, isTrue);
    });
  });

  group('the allowance', () {
    test('comes from the server', () async {
      final backend = FakeBackend()
        ..endpoint(
          'assistant/usage',
          wireAssistantUsage(used: 3, dailyLimit: 50),
        );

      final usage = await repositoryOver(backend).usage();

      expect(usage.used, 3);
      expect(usage.dailyLimit, 50);
      expect(usage.remaining, 47);
    });

    test('an exhausted allowance reads as exhausted', () async {
      final backend = FakeBackend()
        ..endpoint(
          'assistant/usage',
          wireAssistantUsage(used: 50, dailyLimit: 50),
        );

      expect((await repositoryOver(backend).usage()).isExhausted, isTrue);
    });
  });
}
