import '../../meetings/domain/live.dart';
import 'speech_session.dart';
import 'voice_language.dart';

/// The shared speech engine, as four requests.
///
/// Phase 2, over Phase 1's endpoints. Deliberately **not** part of
/// [VoiceRepository] beside it, which reads a finished sentence and
/// suggests a record from it: these two are the two halves §5 insists stay
/// apart — hearing, then interpreting — and one repository holding both
/// would be one import away from a `speechToTransaction` that nobody could
/// correct in between.
///
/// ## What a dictation costs in requests
///
/// Three, however long somebody talks: create, start, finish. The words
/// themselves go **straight to the provider** over the socket this server
/// mints a key for, so the only traffic to LifePilot is the session's book-
/// ends. `POST .../events/` exists on the server for a client that wants
/// the transcript stored as it arrives; a field dictation does not — the
/// user is standing there reading it, and a round trip per frame would
/// spend their data to tell the server something it is about to be told
/// anyway.
///
/// ## And nothing here saves a record
///
/// §10 of Phase 1 and §5 of Phase 2. What comes back is text. The user
/// reads it, edits it, and puts it in the field they were already filling
/// in; anything further is a request they make themselves.
abstract interface class SpeechRepository {
  /// Whether this server can do speech at all, and what is left today.
  ///
  /// Asked **before** a microphone is offered, so a build talking to a
  /// server with nothing configured can say so rather than opening a
  /// microphone that has nowhere to send audio.
  Future<SpeechCapability> capability();

  /// Create a session. No credential is issued yet.
  Future<SpeechSessionRecord> create({
    required SpeechSessionKind kind,
    required VoiceLanguage language,
  });

  /// Mint a credential and get what is needed to open the socket.
  ///
  /// The `stream` half is returned exactly once by the server and is held
  /// in memory for one connection — never written down, never logged.
  Future<LiveStream> start(String sessionId);

  /// End the session, handing back the settled tokens, and get the text.
  ///
  /// One request rather than *store* then *end*: the last frame and the
  /// end of the session are one event, and two requests would let them be
  /// sent apart — which is how a session ends up finished with its final
  /// sentence missing.
  Future<DictationResult> finish(
    String sessionId, {
    required List<Map<String, Object?>> tokens,
    int claimedAudioMs = 0,
  });

  /// Tell the server the session stopped without producing anything.
  ///
  /// `cancelled` for somebody who thought better of it, `failed` with a
  /// code for a stream that broke. Not a `finish` with no tokens, because
  /// that would record a completed session over a dictation that never
  /// happened — and the daily allowance is read from these rows.
  Future<void> abandon(
    String sessionId, {
    bool failed = false,
    String failureCode = '',
  });
}
