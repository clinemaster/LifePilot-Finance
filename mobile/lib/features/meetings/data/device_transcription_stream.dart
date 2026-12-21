import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../../core/platform/diagnostics.dart';
import '../domain/transcription_stream.dart';

/// A real WebSocket to a transcription provider.
///
/// Release 2 Phase N. `dart:io`'s `WebSocket`, deliberately, rather than a
/// package:
///
/// - It can set the **`Authorization` header**, which is what the provider
///   wants and what the protocols-list form only exists as a fallback for
///   in browsers that cannot. A key in a header is not in a URL and not in
///   a sub-protocol list that intermediaries log.
/// - It adds no dependency to a `pubspec.yaml` that is deliberately lean.
/// - The cost is that it does not work on web, which this app does not
///   target. If it ever does, this is the one file that has to change and
///   the seam is why that is true.
///
/// ## Nothing here logs the key
///
/// `diagnostics` is the only thing in `lib/` allowed to print, and the
/// only text it is given from this file is a literal label plus a blocker
/// name. The provider's own error text is carried in `StreamFailed.detail`
/// for a debug line and is never put on a screen — it is English, written
/// for an engineer, and may quote the request back.
class DeviceTranscriptionStream implements TranscriptionStream {
  WebSocket? _socket;
  StreamSubscription<Object?>? _listening;
  final _frames = StreamController<HeardSoFar>.broadcast();

  /// Settled tokens accumulate across frames; provisional ones do not.
  /// Held here rather than in the controller because a frame is only
  /// meaningful beside what came before it.
  final List<Map<String, Object?>> _settled = [];

  var _finishing = false;

  @override
  Stream<HeardSoFar> get heard => _frames.stream;

  @override
  Future<void> open({
    required String url,
    required String apiKey,
    required Map<String, Object?> config,
    String authHeader = '',
    List<String> protocols = const [],
  }) async {
    if (_socket != null) {
      throw const StreamFailed(
        StreamBlocker.unknown,
        detail: 'a stream is already open',
      );
    }

    try {
      // The header form. `authHeader` from the server describes it rather
      // than carrying a value, so the key is interpolated here and
      // nowhere a log could reach.
      _socket = await WebSocket.connect(
        url,
        headers: {'Authorization': 'Bearer $apiKey'},
      ).timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const StreamFailed(StreamBlocker.unreachable, detail: 'timed out');
    } on SocketException catch (error) {
      throw StreamFailed(StreamBlocker.unreachable, detail: error.message);
    } on WebSocketException catch (error) {
      throw StreamFailed(StreamBlocker.unreachable, detail: error.message);
    } on Object catch (error) {
      throw StreamFailed(StreamBlocker.unknown, detail: error.runtimeType.toString());
    }

    _listening = _socket!.listen(
      _onFrame,
      onError: (Object error) => _fail(
        StreamFailed(StreamBlocker.dropped, detail: error.runtimeType.toString()),
      ),
      onDone: _onClosed,
      cancelOnError: false,
    );

    // The configuration, as the server built it, with **no key in it** —
    // the provider refuses a key sent only there from 15 January 2027,
    // and sending a second copy of it would be sending a credential
    // somewhere it is not needed.
    _socket!.add(jsonEncode(config));
  }

  @override
  void send(Uint8List chunk) {
    final socket = _socket;
    if (socket == null || _finishing) return;
    // Binary frames are audio. Never awaited: this is called many times a
    // second and an await here would back the recorder up behind the
    // network.
    socket.add(chunk);
  }

  @override
  Future<void> finish() async {
    final socket = _socket;
    if (socket == null || _finishing) return;
    _finishing = true;
    // **An empty text frame** ends the stream. An empty *binary* frame is
    // an empty audio chunk and does nothing, which is a distinction worth
    // keeping in a comment because the two are one character apart.
    socket.add('');
  }

  @override
  Future<void> close() async {
    _finishing = true;
    await _listening?.cancel();
    _listening = null;
    try {
      await _socket?.close();
    } on Object {
      // A socket that will not close politely is a socket that is already
      // gone. Nothing to report and nobody to report it to.
    }
    _socket = null;
    if (!_frames.isClosed) await _frames.close();
  }

  // --- what arrives ------------------------------------------------------

  void _onFrame(Object? raw) {
    if (raw is! String) return;

    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException catch (error) {
      noteFailure('A transcription frame could not be read ', error);
      return;
    }

    if (isErrorFrame(decoded)) {
      final map = decoded as Map;
      // Their text goes to a debug line and no further.
      _fail(
        StreamFailed(
          StreamBlocker.providerError,
          detail: '${map['error_code']}: ${map['error_type']}',
        ),
      );
      return;
    }

    final heardNow = heardFrom(decoded, carried: _settled);
    _settled
      ..clear()
      ..addAll(heardNow.settledTokens);

    if (!_frames.isClosed) _frames.add(heardNow);
  }

  void _onClosed() {
    // A close while finishing is the provider doing as it was asked. One
    // at any other time is the stream being cut, and the words collected
    // so far are still worth keeping — which is why this is `dropped` and
    // not a thrown failure.
    if (!_finishing && !_frames.isClosed) {
      _frames.addError(
        const StreamFailed(StreamBlocker.dropped, detail: 'closed by the peer'),
      );
    }
    if (!_frames.isClosed) _frames.close();
  }

  void _fail(StreamFailed failure) {
    // The label is a literal and the only interpolated part is the
    // error's **type**, which is what `diagnostics` guarantees in a
    // release build. The provider's own text stays on the exception for a
    // debug line and never reaches this call.
    noteFailure('Live transcription failed ', failure);
    if (!_frames.isClosed) _frames.addError(failure);
  }
}
