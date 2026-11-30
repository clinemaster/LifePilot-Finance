import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/locale_providers.dart';
import '../../../../core/storage/key_value_store.dart';
import '../../../../core/time/clock.dart';
import '../../../budgets/presentation/providers/budget_providers.dart';
import '../../../reports/presentation/providers/report_providers.dart';
import '../../../savings/presentation/providers/savings_providers.dart';
import '../../../../core/api/api_client.dart';
import '../../data/api_assistant_repository.dart';
import '../../data/conversation_store.dart';
import '../../data/mock_assistant_repository.dart';
import '../../domain/assistant_repository.dart';
import '../../domain/chat_message.dart';
import '../../domain/conversation.dart';
import '../../../../core/l10n/strings.dart';

/// Whether the assistant should fail on the next question.
///
/// A review control, like the empty dashboard: an error state nobody can
/// reach is an error state nobody has looked at.
class AssistantFailureSwitch extends Notifier<bool> {
  @override
  bool build() => false;

  void set({required bool shouldFail}) => state = shouldFail;
}

final assistantShouldFailProvider =
    NotifierProvider<AssistantFailureSwitch, bool>(AssistantFailureSwitch.new);

/// Where answers come from.
///
/// With a server configured, the question is read there and answered
/// from the ledger by the same services the dashboard, the reports, the
/// budgets and the goals screens use — so the assistant and the rest of
/// the app can never quote different totals. Without one, the on-device
/// matcher does the same against whatever this phone holds.
final assistantRepositoryProvider = Provider<AssistantRepository>((ref) {
  final client = ref.watch(apiClientProvider);

  if (client != null) {
    return ApiAssistantRepository(
      client: client,
      now: ref.watch(clockProvider),
    );
  }

  return MockAssistantRepository(
    strings: ref.watch(appStringsProvider),
    now: ref.watch(clockProvider),
    reports: ref.watch(reportRepositoryProvider),
    budgets: ref.watch(budgetRepositoryProvider),
    savings: ref.watch(savingsRepositoryProvider),
    shouldFail: ref.watch(assistantShouldFailProvider),
  );
});

/// The day's mock allowance.
final assistantUsageProvider = FutureProvider<AssistantUsage>((ref) {
  // Rebuilt after every exchange, so the figure on screen is the one the
  // repository holds.
  ref.watch(assistantProvider);
  return ref.read(assistantRepositoryProvider).usage();
});

/// Every conversation, and which one is open.
class AssistantState {
  const AssistantState({
    required this.conversations,
    required this.activeId,
    this.isThinking = false,
    this.error,
  });

  final List<Conversation> conversations;

  /// The open conversation. Null before the first question of a new one
  /// is asked — a thread with nothing in it is not yet a conversation.
  final String? activeId;

  /// True while an answer is on its way.
  final bool isThinking;

  /// Why the last question failed, if it did. Lives in the state rather
  /// than on the controller so the retry row rebuilds with it.
  final String? error;

  Conversation? get active {
    for (final conversation in conversations) {
      if (conversation.id == activeId) return conversation;
    }
    return null;
  }

  List<ChatMessage> get messages => active?.messages ?? const [];

  bool get isEmpty => messages.isEmpty;

  /// History, newest first, excluding whatever is open.
  List<Conversation> get history {
    final rest = [
      for (final conversation in conversations)
        if (conversation.id != activeId && !conversation.isEmpty) conversation,
    ]..sort((a, b) => b.lastActivity.compareTo(a.lastActivity));
    return rest;
  }

  AssistantState copyWith({
    List<Conversation>? conversations,
    String? activeId,
    bool clearActive = false,
    bool? isThinking,
    String? error,
    bool clearError = false,
  }) => AssistantState(
    conversations: conversations ?? this.conversations,
    activeId: clearActive ? null : (activeId ?? this.activeId),
    isThinking: isThinking ?? this.isThinking,
    error: clearError ? null : (error ?? this.error),
  );
}

/// The conversation, and what asking a question does to it.
class AssistantController extends Notifier<AssistantState> {
  /// Read, not watched: a language change should not discard a
  /// conversation in progress.
  AppStrings get _strings => ref.read(appStringsProvider);

  late final ConversationStore _store;

  int _sequence = 0;

  @override
  AssistantState build() {
    _store = ConversationStore(ref.watch(keyValueStoreProvider));

    // Restored synchronously, like every other controller in this app:
    // the history is read before the first frame rather than appearing a
    // moment after it. On a connected build this is a starting point
    // that the server's own history replaces a moment later.
    final stored = _store.read();

    if (_repository.isRemote) unawaited(_loadRemoteHistory());

    return AssistantState(conversations: stored, activeId: null);
  }

  /// Replaces the local history with the server's.
  ///
  /// Titles only: a history list draws titles, and fetching every
  /// message to draw one would be a request per row. The messages
  /// arrive when a thread is opened.
  Future<void> _loadRemoteHistory() async {
    try {
      final remote = await _repository.conversations();
      state = state.copyWith(conversations: remote);
    } on Object {
      // A history that will not load is not worth an error on a screen
      // whose job is answering questions. The box still works.
    }
  }

  AssistantRepository get _repository => ref.read(assistantRepositoryProvider);

  String _newId(String prefix) {
    _sequence++;
    final stamp = ref.read(clockProvider)().microsecondsSinceEpoch;
    return '$prefix-$stamp-$_sequence';
  }

  /// Puts the open conversation away and starts a fresh one.
  ///
  /// Nothing is created until the first question: an empty thread in the
  /// history list is a row that says nothing.
  void startNew() => state = state.copyWith(clearActive: true);

  void open(String id) {
    state = state.copyWith(activeId: id);
    if (_repository.isRemote) unawaited(_loadMessages(id));
  }

  Future<void> _loadMessages(String id) async {
    final held = state.conversations
        .where((conversation) => conversation.id == id)
        .firstOrNull;
    if (held == null || held.messages.isNotEmpty) return;

    try {
      final messages = await _repository.messagesIn(id);
      _replace(held.copyWith(messages: messages));
    } on Object {
      // Leaves the thread as it is, which reads as an empty
      // conversation rather than as a broken screen.
    }
  }

  Future<void> delete(String id) async {
    final remaining = [
      for (final conversation in state.conversations)
        if (conversation.id != id) conversation,
    ];

    state = AssistantState(
      conversations: remaining,
      activeId: state.activeId == id ? null : state.activeId,
    );

    if (_repository.isRemote) {
      // Removed from the screen first and from the server next: a
      // delete that waits for a round trip feels broken, and one that
      // fails leaves nothing worse than a row that comes back on the
      // next load.
      try {
        await _repository.deleteConversation(id);
      } on Object {
        // Nothing to tell the user: they asked for it to be gone, and
        // it is gone from here.
      }
      return;
    }

    await _store.write(remaining);
  }

  /// Asks a question and waits for the answer.
  Future<void> ask(String question) async {
    final text = question.trim();
    if (text.isEmpty || state.isThinking) return;

    final now = ref.read(clockProvider)();
    final conversation = state.active ?? _begin(text, now);

    final asked = ChatMessage(
      id: _newId('q'),
      author: MessageAuthor.user,
      text: text,
      sentAt: now,
    );

    _replace(
      conversation.copyWith(messages: [...conversation.messages, asked]),
      isThinking: true,
    );

    try {
      final reply = await _repository.ask(
        question: text,
        history: state.messages,
        // Only an id the server gave. A thread created here a moment
        // ago carries a placeholder, and sending that would have the
        // first question of every conversation refused.
        conversationId: _repository.isRemote && conversation.isServerAssigned
            ? conversation.id
            : null,
      );

      _adoptRemoteId(reply);

      _append(
        ChatMessage(
          id: _newId('a'),
          author: MessageAuthor.assistant,
          text: reply.text,
          sentAt: ref.read(clockProvider)(),
          insights: reply.insights,
          followUps: reply.followUps,
        ),
      );
    } on AssistantUnavailable catch (failure) {
      _markFailed(asked.id, failure.message);
    } catch (error) {
      _markFailed(asked.id, _strings.assistantFailedGeneric);
    }
  }

  /// Sends a failed question again.
  ///
  /// The failed message is removed first so the thread does not end up
  /// with the same question twice — the user asked once.
  Future<void> retry(String messageId) async {
    final conversation = state.active;
    if (conversation == null) return;

    final failed = conversation.messages
        .where((message) => message.id == messageId)
        .firstOrNull;
    if (failed == null) return;

    _replace(
      conversation.copyWith(
        messages: [
          for (final message in conversation.messages)
            if (message.id != messageId) message,
        ],
      ),
    );

    await ask(failed.text);
  }

  /// Takes the id and title the server gave this thread.
  ///
  /// Only for a new conversation: the local id was a placeholder until
  /// something authoritative named it, and keeping both would mean the
  /// next question started a second thread on the server.
  void _adoptRemoteId(AssistantReply reply) {
    final remoteId = reply.conversationId;
    final conversation = state.active;
    if (remoteId == null || conversation == null) return;
    if (conversation.id == remoteId) return;

    final renamed = Conversation(
      id: remoteId,
      startedAt: conversation.startedAt,
      messages: conversation.messages,
      title: reply.title ?? conversation.title,
      isServerAssigned: true,
    );

    state = state.copyWith(
      conversations: [
        for (final held in state.conversations)
          if (held.id == conversation.id) renamed else held,
      ],
      activeId: remoteId,
    );
  }

  Conversation _begin(String question, DateTime now) {
    final conversation = Conversation(
      id: _newId('c'),
      startedAt: now,
      messages: const [],
      title: Conversation.titleFrom(question),
    );

    state = state.copyWith(
      conversations: [conversation, ...state.conversations],
      activeId: conversation.id,
    );
    return conversation;
  }

  void _append(ChatMessage message) {
    final conversation = state.active;
    if (conversation == null) return;

    _replace(
      conversation.copyWith(messages: [...conversation.messages, message]),
      isThinking: false,
    );
  }

  void _markFailed(String messageId, String reason) {
    final conversation = state.active;
    if (conversation == null) return;

    _replace(
      conversation.copyWith(
        messages: [
          for (final message in conversation.messages)
            if (message.id == messageId)
              message.copyWith(status: MessageStatus.failed)
            else
              message,
        ],
      ),
      isThinking: false,
      error: reason,
    );
  }

  /// The one place the state and the store are written.
  void _replace(Conversation conversation, {bool? isThinking, String? error}) {
    final conversations = [
      for (final existing in state.conversations)
        if (existing.id == conversation.id) conversation else existing,
    ];

    state = AssistantState(
      conversations: conversations,
      activeId: conversation.id,
      isThinking: isThinking ?? state.isThinking,
      error: error,
    );

    // Written on every change rather than on leaving: a chat the user
    // backs out of mid-answer is still a chat they had.
    _store.write(conversations);
  }
}

final assistantProvider = NotifierProvider<AssistantController, AssistantState>(
  AssistantController.new,
);
