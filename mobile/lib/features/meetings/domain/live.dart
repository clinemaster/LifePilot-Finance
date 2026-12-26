/// Live transcription, as the app sees it.
///
/// Release 2 Phase N. The backend arranges a live session and does not
/// carry it out: it mints a short-lived key and the device streams
/// **directly** to the provider. So the types here come in two kinds —
/// what the server knows about the session, and what the client needs to
/// open the socket.
///
/// ## The key is held in memory and nowhere else
///
/// `LiveStream.apiKey` is a provider credential. It is handed over once,
/// used for one connection, and must never reach `KeyValueStore`,
/// `CredentialStore`, a log line, or a widget that could be screenshotted
/// — which is D123's reasoning about a NIDA scan applied to something
/// that is worse, because a scan is one person's document and a key is an
/// account's billing.
///
/// `test/meetings/architecture_test.dart` holds that: nothing in this
/// module may write a key anywhere.
library;

import '../../../core/l10n/strings.dart';

/// How far a live session got, as far as this server knows.
enum LiveSessionState {
  /// A key was issued. Whether the client ever connected is not known.
  requested,

  /// The client reported that audio is flowing.
  streaming,

  /// A transcript was handed back and stored.
  finished,

  /// The client reported a failure, or finalised nothing.
  failed,

  /// Neither finished nor failed before the key ran out. Written by a
  /// sweep, never by a request — an app killed mid-meeting is the
  /// ordinary cause, not an error.
  expired;

  static LiveSessionState fromName(String? value) => switch (value) {
    'streaming' => LiveSessionState.streaming,
    'finished' => LiveSessionState.finished,
    'failed' => LiveSessionState.failed,
    'expired' => LiveSessionState.expired,
    _ => LiveSessionState.requested,
  };

  String get wire => name;

  bool get isOpen =>
      this == LiveSessionState.requested || this == LiveSessionState.streaming;

  String label(AppStrings strings) => switch (this) {
    LiveSessionState.requested => strings.liveStateRequested,
    LiveSessionState.streaming => strings.liveStateStreaming,
    LiveSessionState.finished => strings.liveStateFinished,
    LiveSessionState.failed => strings.liveStateFailed,
    LiveSessionState.expired => strings.liveStateExpired,
  };
}

/// One live session, as a record of having asked.
///
/// **Carries no key**, in any state. The server does not store one, so
/// there is nothing here for it to have come from.
class LiveSession {
  const LiveSession({
    required this.id,
    required this.recordingId,
    required this.state,
    required this.expiresAt,
    this.provider = '',
    this.clientReferenceId = '',
    this.requestedAt,
    this.startedAt,
    this.finishedAt,
    this.claimedAudioMs = 0,
    this.segmentCount = 0,
    this.failureCode,
  });

  final String id;
  final String recordingId;
  final LiveSessionState state;

  /// When the key stops working. A **client** should treat this as the
  /// moment to stop streaming, because the connection is dropped at it
  /// whether or not the app noticed.
  final DateTime expiresAt;

  /// Which engine was asked. Never a key or a URL.
  final String provider;

  /// The provider's own tracking identifier, so a line on a bill can be
  /// matched to a session. Opaque, and holding nothing about the meeting.
  final String clientReferenceId;

  final DateTime? requestedAt;
  final DateTime? startedAt;
  final DateTime? finishedAt;

  /// How much audio the client says it streamed.
  ///
  /// Named for the claim it is — the audio never passed through the
  /// server, so nothing measured this. The app sends it so the owner can
  /// see roughly what a session cost; the provider's usage log is what a
  /// bill is actually checked against.
  final int claimedAudioMs;

  final int segmentCount;

  /// A refusal code where it failed, worded at the edge.
  final String? failureCode;

  bool get isOpen => state.isOpen;
}

/// Everything the client needs to open the stream, and nothing else.
///
/// Built by the server, which is deliberate: what this product asks a
/// transcription engine for — diarization on, language identification on,
/// which model — is a decision about the product, and an app that
/// assembled it could ask for something different per platform.
class LiveStream {
  const LiveStream({
    required this.sessionId,
    required this.websocketUrl,
    required this.apiKey,
    required this.expiresAt,
    required this.config,
    this.authHeader = '',
    this.protocols = const [],
    this.inStartMessage = false,
    this.maxSessionDurationSeconds = 0,
  });

  /// One `stream` payload, read.
  ///
  /// **The one reader of this shape**, and it is public for that reason.
  /// Two endpoints answer with it — `POST /recordings/{id}/live/` for a
  /// meeting and `POST /speech/sessions/{id}/start/` for a dictation,
  /// which Phase 1 built from the first — and a second parser would be a
  /// second place to get the credential rules right. One of those rules
  /// has a **date** on it: the provider refuses a key sent in the start
  /// message from 15 January 2027, so `authorization` travels on the
  /// payload and is passed through rather than interpreted.
  ///
  /// Nothing here reads the key out of [config] or writes one into it.
  factory LiveStream.fromPayload(Map<String, Object?> row) {
    final how = row['authorization'];
    final auth = how is Map ? how.cast<String, Object?>() : const {};
    final config = row['config'];
    final protocols = auth['protocols'];
    final expires = row['expires_at'];

    return LiveStream(
      sessionId: '${row['session_id'] ?? ''}',
      websocketUrl: '${row['websocket_url'] ?? ''}',
      apiKey: '${row['api_key'] ?? ''}',
      // A payload with an unreadable expiry is still a usable session:
      // the key works until the provider says it does not, and refusing
      // one over a date format would throw away a dictation somebody is
      // waiting to give.
      expiresAt: (expires is String ? DateTime.tryParse(expires) : null) ??
          DateTime.now(),
      config: config is Map ? config.cast<String, Object?>() : const {},
      authHeader: '${auth['header'] ?? ''}',
      protocols: protocols is List
          ? [for (final one in protocols) '$one']
          : const [],
      inStartMessage: auth['in_start_message'] == true,
      maxSessionDurationSeconds: switch (row['max_session_duration_seconds']) {
        final int value => value,
        final num value => value.toInt(),
        final String value => int.tryParse(value) ?? 0,
        _ => 0,
      },
    );
  }

  final String sessionId;
  final String websocketUrl;

  /// **A credential.** In memory only, for one connection. See the library
  /// docstring above.
  final String apiKey;

  final DateTime expiresAt;

  /// The first message to send on the socket, verbatim, as the server
  /// built it.
  final Map<String, Object?> config;

  /// How the server says to send the key.
  ///
  /// The provider refuses a key sent only in the start message from **15
  /// January 2027**, so the mechanism travels on the payload rather than
  /// being assumed here. `authHeader` is the header form, `protocols` the
  /// WebSocket sub-protocol form for clients that cannot set headers.
  final String authHeader;
  final List<String> protocols;

  /// Whether the key may go in the start message. The server sends
  /// **false**, and a client that put it there anyway would be refused
  /// after that date.
  final bool inStartMessage;

  /// The connection is dropped at this, whatever the app does.
  final int maxSessionDurationSeconds;
}

/// One version of one sentence.
///
/// Release 2 Phase N, §6 of the recorder directive. Revision zero is
/// always the machine's; everything after it is a person's correction.
class SegmentRevision {
  const SegmentRevision({
    required this.index,
    required this.source,
    required this.text,
    this.createdAt,
  });

  final int index;

  /// `machine` or `person`. A string rather than an enum because the app
  /// renders two labels from it and nothing branches on it — an enum here
  /// would be a third place the vocabulary lives.
  final String source;

  final String text;
  final DateTime? createdAt;

  bool get isMachine => source == 'machine';

  String label(AppStrings strings) =>
      isMachine ? strings.revisionByMachine : strings.revisionByPerson;
}

/// Every version of one sentence, with the words as they stand.
class SegmentHistory {
  const SegmentHistory({
    required this.transcriptId,
    required this.index,
    required this.current,
    this.isEdited = false,
    this.revisions = const [],
  });

  final String transcriptId;
  final int index;

  /// The words now, so a client has the whole story from one request.
  final String current;

  final bool isEdited;

  /// Oldest first. **Empty** for a sentence nobody has corrected, which a
  /// reader should take as *one version, the current one* rather than as
  /// no words — revisions are written only when an edit happens.
  final List<SegmentRevision> revisions;

  bool get hasHistory => revisions.isNotEmpty;
}

/// One voice in a meeting, and what the owner calls it.
///
/// **Naming, never identification.** `label` is the provider saying *who
/// spoke when*; `name` is the owner stating a fact they already had.
/// Nothing in this product works out who a voice belongs to, and an alias
/// is scoped to one meeting — the provider numbers voices per session, so
/// `1` in two recordings is two unrelated labels.
class SpeakerVoice {
  const SpeakerVoice({required this.label, this.name = ''});

  final String label;
  final String name;

  bool get isNamed => name.isNotEmpty;

  /// What to show for this voice: the owner's name where there is one,
  /// and the provider's label otherwise.
  ///
  /// Here rather than in a widget because three screens ask the same
  /// question, and a fallback written three times is a fallback that
  /// eventually differs.
  String shown(AppStrings strings) =>
      isNamed ? name : strings.speakerUnnamed(label);
}
