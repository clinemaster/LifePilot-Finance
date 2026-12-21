import '../../../core/api/api_client.dart';
import '../../../core/money/money.dart';
import '../domain/assistant_insight.dart';
import '../../../core/l10n/date_labels.dart';
import '../../../core/l10n/strings.dart';
import '../domain/assistant_repository.dart';
import '../domain/chat_message.dart';
import '../domain/conversation.dart';

/// The assistant, from the server.
///
/// ## Every figure arrives calculated
///
/// The answer, the cards and the numbers in both come from
/// `/assistant/chat/`, where the tools that produced them are the same
/// functions the dashboard, the reports, the budgets and the goals
/// screens read. This class renders what it is given and works nothing
/// out — Architecture Rule 1, and the reason the assistant and the rest
/// of the app can never quote different totals.
///
/// ## Nothing here is saved by asking
///
/// The assistant reads the ledger. A question creates a conversation
/// and two messages, and changes no financial record at all.
///
/// ## Conversations live on the server
///
/// So they survive a reinstall and a second device. The server stores
/// the words and nothing else: no figures, no cards. Reopening an old
/// thread shows what was said, and asking again reads the ledger
/// afresh — a card redisplaying last week's totals as current is the
/// stale-context trap this feature exists to avoid.
class ApiAssistantRepository implements AssistantRepository {
  ApiAssistantRepository({
    required this.client,
    required this.now,
    AppStrings? strings,
  }) : strings = strings ?? DateLabels.fallback.strings;

  /// The words its failure sentences are written in.
  final AppStrings strings;

  final ApiClient client;
  final DateTime Function() now;

  static const String _chat = '/assistant/chat/';
  static const String _conversations = '/assistant/conversations/';
  static const String _usage = '/assistant/usage/';

  @override
  bool get isRemote => true;

  @override
  Future<AssistantReply> ask({
    required String question,
    List<ChatMessage> history = const [],
    String? conversationId,
  }) async {
    final Map<String, dynamic> body;
    try {
      body = await client.post(_chat, {
        'message': question,
        if (conversationId != null)
          'conversation_id': int.tryParse(conversationId) ?? conversationId,
        // The device's date, so "this month" is the user's month rather
        // than the server's.
        'today': _dateOnly(now()),
      });
    } on ApiRejected catch (rejection) {
      throw AssistantUnavailable(
        rejection.forField('message') ?? rejection.message,
      );
    } on ApiUnreachable {
      throw AssistantUnavailable(strings.asstUnreachable);
    } on ApiUnauthorized {
      throw AssistantUnavailable(strings.asstSessionExpired);
    } on ApiFailure {
      // Everything else the client can raise — a 500, a 503 from an
      // unconfigured engine, a body that would not parse. One sentence,
      // because the difference between them is not the user's problem
      // and a status code on a finance screen helps nobody.
      throw const AssistantUnavailable(
        "I couldn't analyse your finances just now. Please try again in a "
        'moment.',
      );
    }

    return AssistantReply(
      text: '${body['response'] ?? ''}',
      insights: _insightsFrom(body['insights']),
      followUps: [
        for (final question
            in (body['suggested_questions'] as List<Object?>? ?? const []))
          '$question',
      ],
      conversationId: '${body['conversation_id']}',
      title: body['title'] as String?,
    );
  }

  @override
  Future<AssistantUsage> usage() async {
    final body = await client.get(_usage);

    return AssistantUsage(
      used: _int(body['used']),
      dailyLimit: _int(body['daily_limit']),
    );
  }

  @override
  Future<List<Conversation>> conversations() async {
    final body = await client.get(_conversations);

    return [
      for (final row in (body['results'] as List<Object?>? ?? const [])
          .whereType<Map<String, dynamic>>())
        Conversation(
          id: '${row['id']}',
          startedAt: _dateFrom(row['created_at']) ?? now(),
          // Loaded when the thread is opened. A history list shows
          // titles, and fetching every message to draw one would be a
          // request per row — so the count comes instead, which is what
          // keeps a loaded-but-unopened thread from looking empty.
          messages: const [],
          knownMessageCount: _int(row['message_count']),
          title: '${row['title'] ?? ''}',
          isServerAssigned: true,
        ),
    ];
  }

  @override
  Future<List<ChatMessage>> messagesIn(String id) async {
    final body = await client.get('$_conversations$id/');

    return [
      for (final row in (body['messages'] as List<Object?>? ?? const [])
          .whereType<Map<String, dynamic>>())
        ChatMessage(
          id: '${row['id']}',
          author: '${row['role']}' == 'user'
              ? MessageAuthor.user
              : MessageAuthor.assistant,
          text: '${row['content'] ?? ''}',
          sentAt: _dateFrom(row['created_at']) ?? now(),
          // No cards on a reopened thread. The words were true when
          // they were said; a figure redrawn now would claim to be
          // current when nothing re-read the ledger.
        ),
    ];
  }

  @override
  Future<void> deleteConversation(String id) =>
      client.delete('$_conversations$id/');

  // --------------------------------------------------------------- shapes

  List<AssistantInsight> _insightsFrom(Object? value) => [
    for (final row in (value as List<Object?>? ?? const [])
        .whereType<Map<String, dynamic>>())
      _insight(row),
  ];

  AssistantInsight _insight(Map<String, dynamic> row) {
    final currency = _currencyFor('${row['currency']}');
    final amount = row['amount_minor'];

    return AssistantInsight(
      title: '${row['title'] ?? ''}',
      amount: amount is int ? Money(amount, currency: currency) : null,
      caption: row['caption'] as String?,
      ratio: _doubleOrNull(row['ratio']),
      tone: _toneFrom('${row['tone']}'),
      rows: [
        for (final line in (row['rows'] as List<Object?>? ?? const [])
            .whereType<Map<String, dynamic>>())
          InsightRow(
            label: '${line['label'] ?? ''}',
            value: '${line['value'] ?? ''}',
            share: _doubleOrNull(line['share']),
          ),
      ],
    );
  }

  /// The server's tone, as the app's enum.
  ///
  /// An unknown value reads as neutral rather than throwing: a server
  /// that grows a fifth tone should not blank a card on an older build,
  /// and the figures beside it are still true.
  static InsightTone _toneFrom(String value) => switch (value) {
    'good' => InsightTone.good,
    'watch' => InsightTone.watch,
    'warning' => InsightTone.warning,
    _ => InsightTone.neutral,
  };

  /// The currency for [code].
  ///
  /// `Currency.byCode` rather than a loop of its own: this walked
  /// `Currency.supported` and fell back to `Currency.tzs` until
  /// Release 2 Phase L, which was one of fifteen copies of the same
  /// six lines — and a mislabelling bug once the catalogue grew to
  /// 155, because an unrecognised code came back as shillings.
  static Currency _currencyFor(String? code) =>
      Currency.byCode(code ?? '');

  static int _int(Object? value) => switch (value) {
    final int number => number,
    final String text => int.tryParse(text) ?? 0,
    _ => 0,
  };

  static double? _doubleOrNull(Object? value) => switch (value) {
    final double number => number,
    final int number => number.toDouble(),
    final String text => double.tryParse(text),
    _ => null,
  };

  static DateTime? _dateFrom(Object? value) {
    if (value is! String || value.isEmpty) return null;
    return DateTime.tryParse(value)?.toLocal();
  }

  static String _dateOnly(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';
}
