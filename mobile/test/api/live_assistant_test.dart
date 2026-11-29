import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_backend.dart';
import 'live_harness.dart';

/// The Assistant screen, driven by a server.
void main() {
  FakeBackend backendWith({
    Map<String, Object?>? answer,
    Map<String, Object?>? history,
    Map<String, Object?>? usage,
  }) => FakeBackend()
    ..endpoint('assistant/usage', usage ?? wireAssistantUsage())
    ..endpoint('assistant/conversations', history ?? wireConversations())
    ..page(wirePage(results: const []))
    ..write(answer ?? wireAnswer(), status: 200);

  Future<void> askIt(WidgetTester tester, String question) async {
    await tester.enterText(find.byType(TextField).first, question);
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
  }

  group('asking a question', () {
    testWidgets('the answer comes from the server', (tester) async {
      final backend = backendWith(
        answer: wireAnswer(
          response: 'You have spent TSh 508,000 this month.',
        ),
      );

      await LiveHarness.pump(tester, backend: backend, route: Routes.assistant);
      await askIt(tester, 'How much did I spend this month?');

      expect(find.textContaining('TSh 508,000'), findsWidgets);
    });

    testWidgets('the question is posted with the device date', (tester) async {
      final backend = backendWith();

      await LiveHarness.pump(tester, backend: backend, route: Routes.assistant);
      await askIt(tester, 'How much did I spend this month?');

      final posted = backend.requests.firstWhere((r) => r.method == 'POST');
      expect(posted.url.path, '/api/v1/assistant/chat/');
      expect(
        backend.lastWriteBody['message'],
        'How much did I spend this month?',
      );
      expect(backend.lastWriteBody['today'], '2026-11-26');
    });

    testWidgets('the question stays on screen beside the answer', (
      tester,
    ) async {
      final backend = backendWith();

      await LiveHarness.pump(tester, backend: backend, route: Routes.assistant);
      await askIt(tester, 'How much did I spend this month?');

      expect(find.text('How much did I spend this month?'), findsWidgets);
    });

    testWidgets('an insight card renders the figures it was sent', (
      tester,
    ) async {
      final backend = backendWith(
        answer: wireAnswer(
          insights: [
            wireInsight(
              title: 'Where it went',
              amount: null,
              caption: null,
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
      );

      await LiveHarness.pump(tester, backend: backend, route: Routes.assistant);
      await askIt(tester, 'Where is my money going?');
      await LiveHarness.scrollToEnd(tester);

      expect(find.text('Where it went'), findsWidgets);
      expect(find.text('Housing'), findsWidgets);
      expect(find.text('TSh 450,000'), findsWidgets);
    });

    testWidgets('a Kiswahili answer is shown as sent', (tester) async {
      final backend = backendWith(
        answer: wireAnswer(
          response: 'Mwezi huu umetumia TSh 508,000 katika miamala 5.',
          suggestions: ['Matumizi yangu makubwa ni ya nini?'],
        ),
      );

      await LiveHarness.pump(tester, backend: backend, route: Routes.assistant);
      await askIt(tester, 'Nimetumia kiasi gani mwezi huu?');

      expect(find.textContaining('Mwezi huu umetumia'), findsWidgets);
    });

    testWidgets('an empty question sends nothing', (tester) async {
      final backend = backendWith();

      await LiveHarness.pump(tester, backend: backend, route: Routes.assistant);
      await askIt(tester, '   ');

      expect(backend.requests.where((r) => r.method == 'POST'), isEmpty);
    });
  });

  group('suggested questions', () {
    testWidgets('the opening screen offers some', (tester) async {
      final backend = backendWith();

      await LiveHarness.pump(tester, backend: backend, route: Routes.assistant);

      expect(find.text('How much did I spend this month?'), findsWidgets);
    });

    testWidgets('tapping one asks it', (tester) async {
      final backend = backendWith();

      await LiveHarness.pump(tester, backend: backend, route: Routes.assistant);
      await tester.tap(find.text('How much did I spend this month?').first);
      await tester.pumpAndSettle();

      expect(
        backend.lastWriteBody['message'],
        'How much did I spend this month?',
      );
    });

    testWidgets('the follow-ups come from the answer', (tester) async {
      final backend = backendWith(
        answer: wireAnswer(
          suggestions: ['Compare this month with last month.'],
        ),
      );

      await LiveHarness.pump(tester, backend: backend, route: Routes.assistant);
      await askIt(tester, 'How much did I spend this month?');
      await LiveHarness.scrollToEnd(tester);

      expect(find.text('Compare this month with last month.'), findsWidgets);
    });
  });

  group('failures', () {
    testWidgets('an unreachable server offers a retry', (tester) async {
      final backend = FakeBackend.unreachable();

      await LiveHarness.pump(tester, backend: backend, route: Routes.assistant);
      await askIt(tester, 'How much did I spend this month?');

      expect(find.textContaining('Check your connection'), findsWidgets);
      expect(find.text('Try again'), findsWidgets);
    });

    testWidgets('and the retry works', (tester) async {
      final backend = FakeBackend.unreachable()
        ..endpoint('assistant/usage', wireAssistantUsage())
        ..endpoint('assistant/conversations', wireConversations())
        ..page(wirePage(results: const []))
        ..write(wireAnswer(), status: 200);

      await LiveHarness.pump(tester, backend: backend, route: Routes.assistant);
      await askIt(tester, 'How much did I spend this month?');

      backend.recover();
      await tester.tap(find.text('Try again').first);
      await tester.pumpAndSettle();

      expect(find.textContaining('TSh 508,000'), findsWidgets);
    });

    testWidgets('a retried question is not asked twice over', (tester) async {
      final backend = FakeBackend.unreachable()
        ..endpoint('assistant/usage', wireAssistantUsage())
        ..endpoint('assistant/conversations', wireConversations())
        ..page(wirePage(results: const []))
        ..write(wireAnswer(), status: 200);

      await LiveHarness.pump(tester, backend: backend, route: Routes.assistant);
      await askIt(tester, 'How much did I spend this month?');

      backend.recover();
      await tester.tap(find.text('Try again').first);
      await tester.pumpAndSettle();

      // The user asked once, so the thread holds one question.
      expect(find.text('How much did I spend this month?'), findsOneWidget);
    });

    testWidgets('a refusal shows the sentence the server wrote', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..endpoint('assistant/usage', wireAssistantUsage())
        ..endpoint('assistant/conversations', wireConversations())
        ..page(wirePage(results: const []))
        ..write({
          'detail': 'You have reached today\'s limit for questions.',
        }, status: 429);

      await LiveHarness.pump(tester, backend: backend, route: Routes.assistant);
      await askIt(tester, 'How much did I spend this month?');

      // Something a person can act on, and no status code.
      expect(find.textContaining('429'), findsNothing);
      expect(find.text('Try again'), findsWidgets);
    });

    testWidgets('a server error never shows a stack trace', (tester) async {
      final backend = FakeBackend()
        ..endpoint('assistant/usage', wireAssistantUsage())
        ..endpoint('assistant/conversations', wireConversations())
        ..page(wirePage(results: const []))
        ..write({'detail': 'Internal Server Error'}, status: 500);

      await LiveHarness.pump(tester, backend: backend, route: Routes.assistant);
      await askIt(tester, 'How much did I spend this month?');

      expect(find.textContaining('Exception'), findsNothing);
      expect(find.textContaining('500'), findsNothing);
      expect(find.textContaining("couldn't analyse"), findsWidgets);
    });
  });

  group('conversations', () {
    testWidgets('the history comes from the server', (tester) async {
      final backend = backendWith(
        history: wireConversations(
          results: [
            wireConversation(id: 2, title: 'How much have I saved?'),
            wireConversation(id: 1, title: 'Am I within my budget?'),
          ],
        ),
      );

      await LiveHarness.pump(
        tester,
        backend: backend,
        route: Routes.assistantHistory,
      );
      // The server's history arrives a moment after the screen does.
      await tester.pumpAndSettle();

      expect(find.text('How much have I saved?'), findsWidgets);
      expect(find.text('Am I within my budget?'), findsWidgets);
    });

    testWidgets('a row knows its size before its contents arrive', (
      tester,
    ) async {
      /// A history row carries a count, not messages. It must not then
      /// describe itself as empty — "Nothing asked yet · 0 questions"
      /// under a thread with four messages in it is simply false.
      final backend = backendWith(
        history: wireConversations(
          results: [
            wireConversation(
              id: 3,
              title: 'How much have I saved?',
              messageCount: 4,
            ),
          ],
        ),
      );

      await LiveHarness.pump(
        tester,
        backend: backend,
        route: Routes.assistantHistory,
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('2 questions'), findsOneWidget);
      expect(find.text('Nothing asked yet'), findsNothing);
    });

    testWidgets('an account with no history says so', (tester) async {
      final backend = backendWith();

      await LiveHarness.pump(
        tester,
        backend: backend,
        route: Routes.assistantHistory,
      );

      expect(find.byType(EmptyState), findsWidgets);
    });

    testWidgets('deleting one tells the server', (tester) async {
      final backend = backendWith(
        history: wireConversations(
          results: [wireConversation(id: 7, title: 'How much have I saved?')],
        ),
      );

      await LiveHarness.pump(
        tester,
        backend: backend,
        route: Routes.assistantHistory,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Delete conversation'));
      await tester.pumpAndSettle();

      // Asked first: a conversation is a record of what someone wanted
      // to know, and deleting it is not undoable.
      expect(find.text('Delete this conversation?'), findsOneWidget);

      await tester.tap(find.widgetWithText(AppButton, 'Delete').last);
      await tester.pumpAndSettle();

      final deletes = backend.requests.where((r) => r.method == 'DELETE');
      expect(deletes, isNotEmpty);
      expect(
        deletes.last.url.path,
        '/api/v1/assistant/conversations/7/',
      );
    });

    testWidgets('the first question of a thread sends no id', (tester) async {
      /// A conversation created on the device carries a placeholder id.
      /// Sending it would have the server refuse the first question of
      /// every conversation — which is exactly what it did.
      final backend = backendWith(answer: wireAnswer(conversationId: 42));

      await LiveHarness.pump(tester, backend: backend, route: Routes.assistant);
      await askIt(tester, 'How much did I spend this month?');

      expect(backend.lastWriteBody.containsKey('conversation_id'), isFalse);
      expect(find.textContaining('TSh 508,000'), findsWidgets);
    });

    testWidgets('a follow-up continues the server thread', (tester) async {
      final backend = backendWith(
        answer: wireAnswer(conversationId: 42),
      );

      await LiveHarness.pump(tester, backend: backend, route: Routes.assistant);
      await askIt(tester, 'How much did I spend this month?');
      await askIt(tester, 'And my budget?');

      final posts = backend.requests.where((r) => r.method == 'POST').toList();
      expect(posts, hasLength(2));
      // The first created the thread; the second joined it.
      expect(backend.lastWriteBody['conversation_id'], 42);
    });
  });
}
