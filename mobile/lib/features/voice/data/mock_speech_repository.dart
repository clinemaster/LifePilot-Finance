import '../../../core/api/api_client.dart';
import '../../../core/review/broken_reads.dart';
import '../../meetings/domain/live.dart';
import '../domain/speech_repository.dart';
import '../domain/speech_session.dart';
import '../domain/voice_language.dart';

/// The shared speech engine, played rather than reached.
///
/// Phase 2. Every feature in this app has two repositories chosen by whether
/// `API_BASE_URL` was compiled in, and `test/core/mock_coverage_test.dart`
/// fails the build on a feature's `data/` that holds an `ApiClient` with no
/// `mock_*` beside it — the gate that exists because `notifications` shipped
/// twenty stages with an API repository and no mock, so its inbox was
/// permanently empty in the build this product is reviewed in (R48).
///
/// ## What it plays, and what it cannot
///
/// It plays the **session**: creating one, issuing a stream payload, ending
/// it with text. It cannot play the socket, because the socket is a device
/// seam — `FakeTranscriptionStream` is what stands in for that, and a review
/// build gets its words from there. So this returns a credential that is
/// obviously not one and a URL that goes nowhere: in a build with no server
/// nothing opens it, and a build that somehow did would fail to connect
/// rather than reach a paid service with a fake key.
///
/// ## Why it refuses on request
///
/// `readsFail` is the *Break every read* switch under Profile & settings →
/// Review controls (Stage 23, R72). A mock that cannot fail is a screen
/// whose error state nobody has looked at, and dictation has four of them.
class MockSpeechRepository implements SpeechRepository {
  MockSpeechRepository({
    this.readsFail = readsWork,
    this.isConfigured = true,
    this.allowanceLeft = 50,
  });

  /// Asked at the moment of a read, so flipping the switch does not rebuild
  /// the repository and lose the session somebody is in the middle of.
  ///
  /// Non-nullable with a default, which is every other mock's shape in this
  /// app — and `test/core/broken_reads_test.dart` reads the source for a
  /// literal `readsFail()` call, so a nullable spelling with `?.call()`
  /// would pass the first half of that gate and fail the half that checks
  /// the parameter is actually asked.
  final bool Function() readsFail;

  /// Whether this server is pretending to have an engine configured. False
  /// is the state a real deployment with no key is in, and the one
  /// `settingsVoiceScenario` exists to let a reviewer see.
  final bool isConfigured;

  final int allowanceLeft;

  int _sessions = 0;

  bool get _broken => readsFail();

  @override
  Future<SpeechCapability> capability() async {
    if (_broken || !isConfigured) return const SpeechCapability.none();

    return SpeechCapability(
      isAvailable: true,
      provider: 'soniox',
      // True, like the real one: the server's only implemented engine
      // sends the audio offsite, and a mock that said otherwise would make
      // the notice somebody is entitled to see unreviewable.
      sendsAudioOffsite: true,
      detectsLanguage: true,
      languages: const ['en', 'sw', 'mixed', 'unknown'],
      remainingToday: allowanceLeft,
      dailyLimit: 50,
      ceilingSeconds: 120,
    );
  }

  @override
  Future<SpeechSessionRecord> create({
    required SpeechSessionKind kind,
    required VoiceLanguage language,
  }) async {
    if (_broken) throw const ApiUnreachable();
    if (!isConfigured) {
      throw const ApiRejected(
        'Speaking is not set up on this server.',
        code: 'speech.unavailable',
      );
    }
    if (allowanceLeft <= 0) {
      throw const ApiRejected(
        'You have started 50 voice sessions today, which is the limit.',
        code: 'speech.session.limit',
      );
    }

    _sessions += 1;
    return SpeechSessionRecord(
      id: 'mock-speech-$_sessions',
      state: 'created',
      transcriptionState: 'pending',
    );
  }

  @override
  Future<LiveStream> start(String sessionId) async {
    if (_broken) throw const ApiUnreachable();

    return LiveStream(
      sessionId: sessionId,
      // Not a provider's address. A review build never opens this — the
      // fake seam does the talking — and one that tried would fail to
      // resolve rather than arrive somewhere with a fake credential.
      websocketUrl: 'wss://mock.invalid/transcribe',
      apiKey: 'mock-not-a-credential',
      expiresAt: DateTime.now().add(const Duration(minutes: 10)),
      config: const {
        'model': 'stt-rt-v6',
        'audio_format': 'auto',
        'enable_speaker_diarization': false,
        'enable_language_identification': true,
        'enable_endpoint_detection': true,
      },
      authHeader: 'Authorization: Bearer <api_key>',
      maxSessionDurationSeconds: 120,
    );
  }

  @override
  Future<DictationResult> finish(
    String sessionId, {
    required List<Map<String, Object?>> tokens,
    int claimedAudioMs = 0,
  }) async {
    if (_broken) throw const ApiUnreachable();

    // The server's own rule: the text is read from the tokens it was
    // given, so a session that streamed nothing comes back empty and says
    // so rather than inventing a sentence.
    final said = tokens
        .map((one) => '${one['text'] ?? ''}'.trim())
        .where((one) => one.isNotEmpty)
        .join(' ')
        .trim();

    return DictationResult(text: said, nothingSpoken: said.isEmpty);
  }

  @override
  Future<void> abandon(
    String sessionId, {
    bool failed = false,
    String failureCode = '',
  }) async {
    // Deliberately silent even when reads are broken. Abandoning is the
    // path a failure already took, and a throw here would replace the
    // sentence somebody is reading with a second one about the cleanup.
  }
}
