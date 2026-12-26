import '../../../core/api/api_client.dart';
import '../../../core/l10n/date_labels.dart';
import '../../../core/l10n/strings.dart';
import '../../meetings/domain/live.dart';
import '../domain/speech_repository.dart';
import '../domain/speech_session.dart';
import '../domain/voice_language.dart';

/// The shared speech engine over HTTP.
///
/// Phase 2. Translation only, which is every API repository's rule in this
/// app: it maps a payload onto a model and makes no decision of its own.
/// What a dictation *means* is decided nowhere — §5 keeps interpretation a
/// separate step, and this class could not interpret anything if it wanted
/// to, because what it returns is a string.
///
/// ## The credential is never written down and never logged
///
/// `start` is the one call that answers with something the app can
/// authenticate elsewhere with. It goes into a `LiveStream` the controller
/// holds for one connection, and from there to `TranscriptionStream.open`.
/// Nothing in this file interpolates it into a diagnostic line — the rule
/// `core/platform/diagnostics.dart` makes structural for the whole app, and
/// the reason failures here carry a refusal code rather than a server
/// sentence.
class ApiSpeechRepository implements SpeechRepository {
  ApiSpeechRepository({required this.client, AppStrings? strings})
    : strings = strings ?? DateLabels.fallback.strings;

  final ApiClient client;

  /// What to say when the server cannot be reached. A repository that threw
  /// an English sentence into a Kiswahili screen is the half-translated
  /// state this project treats as worse than no translation at all.
  final AppStrings strings;

  static const String _sessions = '/speech/sessions/';
  static const String _usage = '/speech/usage/';

  @override
  Future<SpeechCapability> capability() async {
    try {
      final body = await client.get(_usage);
      final per = body['sessions'];
      final mine = per is Map ? per['voice_input'] : null;
      final counts = mine is Map ? mine.cast<String, Object?>() : const {};
      final offered = body['languages'];

      return SpeechCapability(
        isAvailable: body['available'] == true,
        provider: '${body['provider'] ?? ''}',
        sendsAudioOffsite: body['sends_audio_offsite'] == true,
        detectsLanguage: body['detects_language'] == true,
        languages: offered is List ? [for (final one in offered) '$one'] : const [],
        remainingToday: _int(counts['remaining']),
        dailyLimit: _int(counts['daily_limit']),
        ceilingSeconds: _int(counts['ceiling_seconds']),
      );
    } on ApiFailure {
      // Answered rather than thrown, because the caller is a screen
      // deciding whether to *offer* a microphone. A throw here would make
      // a field that only wanted to know whether to draw a button look
      // broken.
      return const SpeechCapability.none();
    }
  }

  @override
  Future<SpeechSessionRecord> create({
    required SpeechSessionKind kind,
    required VoiceLanguage language,
  }) async {
    final body = await _refusing(
      () => client.post(_sessions, {
        'session_type': kind.wire,
        'language': language.speechHint,
      }),
    );
    return _sessionFrom(body);
  }

  @override
  Future<LiveStream> start(String sessionId) async {
    final body = await _refusing(
      () => client.post('$_sessions$sessionId/start/', const {}),
    );

    final stream = body['stream'];
    if (stream is! Map) {
      throw ApiBroken(strings.dictateFailed);
    }
    return LiveStream.fromPayload(stream.cast<String, Object?>());
  }

  @override
  Future<DictationResult> finish(
    String sessionId, {
    required List<Map<String, Object?>> tokens,
    int claimedAudioMs = 0,
  }) async {
    final body = await _refusing(
      () => client.post('$_sessions$sessionId/finish/', {
        // The provider's own tokens, passed through untouched: the server
        // reads them with the same parser it uses for an uploaded
        // recording, and a client that reshaped them here would be a
        // second opinion about what was said.
        'tokens': tokens,
        'claimed_audio_ms': claimedAudioMs,
      }),
    );

    final session = body['session'];
    return DictationResult(
      text: '${body['text'] ?? ''}',
      nothingSpoken: body['nothing_spoken'] == true,
      detectedLanguage: session is Map
          ? '${session['detected_language'] ?? ''}'
          : '',
    );
  }

  @override
  Future<void> abandon(
    String sessionId, {
    bool failed = false,
    String failureCode = '',
  }) async {
    await _refusing(
      () => client.patch('$_sessions$sessionId/', {
        'state': failed ? 'failed' : 'cancelled',
        if (failed && failureCode.isNotEmpty) 'failure_code': failureCode,
      }),
    );
  }

  /// One request, with the server's refusals left as they are.
  ///
  /// `ApiRejected` carries the sentence the server wrote in the reader's
  /// language and the code beside it, so there is nothing to translate
  /// here. What is replaced is only the case where there was no answer at
  /// all.
  Future<Map<String, Object?>> _refusing(
    Future<Map<String, dynamic>> Function() call,
  ) async {
    try {
      return await call();
    } on ApiUnreachable {
      throw ApiUnreachable(strings.dictateOffline);
    }
  }

  SpeechSessionRecord _sessionFrom(Map<String, Object?> row) =>
      SpeechSessionRecord(
        id: '${row['id'] ?? ''}',
        state: '${row['state'] ?? ''}',
        transcriptionState: '${row['transcription_state'] ?? ''}',
        detectedLanguage: '${row['detected_language'] ?? ''}',
        eventCount: _int(row['event_count']),
        finalEventCount: _int(row['final_event_count']),
        failureCode: row['failure_code'] == null
            ? null
            : '${row['failure_code']}',
      );

  static int _int(Object? value) => switch (value) {
    final int one => one,
    final num one => one.toInt(),
    final String one => int.tryParse(one) ?? 0,
    _ => 0,
  };
}
