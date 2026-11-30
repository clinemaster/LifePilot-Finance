import '../../../core/l10n/strings.dart';

import 'chat_message.dart';

/// One thread of questions and answers.
class Conversation {
  const Conversation({
    required this.id,
    required this.startedAt,
    required this.messages,
    this.title = '',
    this.knownMessageCount,
    this.isServerAssigned = false,
  });

  final String id;
  final DateTime startedAt;
  final List<ChatMessage> messages;

  /// How many lines this thread holds, when that is known without
  /// holding them.
  ///
  /// A history list draws titles, so a server sends the count and not
  /// the messages — fetching every message to draw one row would be a
  /// request per row. Without this, a loaded-but-unopened thread looks
  /// empty and gets filtered out of the very list it belongs in.
  final int? knownMessageCount;

  int get messageCount => knownMessageCount ?? messages.length;

  /// Whether [id] is one a server gave this thread.
  ///
  /// False for a thread created on the device a moment before its first
  /// question is sent — its id is a placeholder, and sending it to a
  /// server as though it meant something is how the first question of
  /// every conversation came back refused.
  final bool isServerAssigned;

  /// Set from the first question asked, so the history list reads as a
  /// list of things the user wanted to know rather than "Conversation 3".
  final String title;

  bool get isEmpty => messageCount == 0;

  /// What the history list shows under the title.
  ///
  /// Empty for a thread whose messages have not been fetched — the row
  /// knows how many it holds but not what they say, and "Nothing asked
  /// yet" under a thread with four messages in it is simply false.
  String preview(AppStrings strings) {
    for (final message in messages.reversed) {
      if (!message.isUser && message.text.trim().isNotEmpty) {
        return message.text.trim();
      }
    }
    if (messages.isNotEmpty) return messages.last.text;
    return messageCount == 0 ? strings.asstNothingAsked : '';
  }

  DateTime get lastActivity =>
      messages.isEmpty ? startedAt : messages.last.sentAt;

  /// How many questions were asked in this thread.
  ///
  /// Counted from the messages when they are here. When they are not,
  /// derived from the count — exactly, not by guesswork: asking writes
  /// one question and one answer, always both, so a thread holds twice
  /// as many messages as questions.
  int get questionCount => messages.isNotEmpty
      ? messages.where((m) => m.isUser).length
      : messageCount ~/ 2;

  Conversation copyWith({List<ChatMessage>? messages, String? title}) =>
      Conversation(
        id: id,
        startedAt: startedAt,
        messages: messages ?? this.messages,
        title: title ?? this.title,
        // Messages that have now been loaded speak for themselves; the
        // server's count was only ever a stand-in for them.
        knownMessageCount: messages == null ? knownMessageCount : null,
        isServerAssigned: isServerAssigned,
      );

  /// A title from the first question, trimmed to something a list row can
  /// hold.
  static String titleFrom(String question) {
    final text = question.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (text.length <= 48) return text;
    return '${text.substring(0, 45)}…';
  }

  @override
  bool operator ==(Object other) => other is Conversation && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
