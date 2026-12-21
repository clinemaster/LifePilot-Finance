import 'dart:io';
import 'dart:typed_data';

import 'package:record/record.dart' as plugin;

import '../domain/audio_recorder.dart';

/// The phone's microphone, through the `record` plugin.
///
/// ## Why a package at all
///
/// `speech_to_text`, which this app already has, **streams recognition**
/// and does not capture to disk — gap G7 in the Phase 2 inspection. A
/// meeting recorder needs a file: ninety minutes, uploaded afterwards,
/// transcribed by a server. Those are two different features that both
/// involve a microphone, and the second needed a recorder.
///
/// ## One file, not parts
///
/// Decision **D71**: *one file where the platform allows it*. Both
/// platforms this ships on support pause and resume on a single output, so
/// there is no `recording_part` table and no stitching. If a platform ever
/// cannot, this is the class that finds out and the decision that gets
/// revisited.
///
/// ## m4a, and why not WAV
///
/// AAC in an MP4 container: `audio/mp4`, which the store accepts (D72).
/// WAV is accepted too and is the wrong default — uncompressed speech is
/// roughly ten times the size, so twenty minutes of it can exceed the
/// 150 MB ceiling while three hours of m4a does not.
///
/// 32 kbit/s mono at 16 kHz, which is what speech transcription wants:
/// higher is bytes a model throws away, and ninety minutes lands around
/// 21 MB.
///
/// ## The bytes are read and the file deleted
///
/// The plugin writes to a temporary file; this reads it and removes it, so
/// a recording somebody discards leaves nothing behind. That is the same
/// posture the wallet's upload queue takes for a scan (decision **D123**):
/// the record of a capture may be persisted, the capture itself may not.
///
/// A meeting is a stronger case than a scan, because it holds other
/// people's voices.
class DeviceAudioRecorder implements AudioRecorder {
  DeviceAudioRecorder({plugin.AudioRecorder? recorder})
    : _recorder = recorder ?? plugin.AudioRecorder();

  final plugin.AudioRecorder _recorder;

  /// Where the plugin is writing. Null when nothing is being captured.
  String? _path;

  /// What the audio is encoded as. Fixed rather than negotiated: the
  /// server accepts two types and this is the one worth sending.
  static const String contentType = 'audio/mp4';

  static const plugin.RecordConfig _config = plugin.RecordConfig(
    encoder: plugin.AudioEncoder.aacLc,
    bitRate: 32000,
    sampleRate: 16000,
    numChannels: 1,
  );

  @override
  Future<RecorderStatus> status() async {
    try {
      // `hasPermission` **asks** on some platforms, so it is not used
      // here: this method exists to be safe to call from `build`.
      final granted = await _recorder.hasPermission();
      return granted
          ? const RecorderStatus(canRecord: true)
          : const RecorderStatus.blocked(RecorderBlocker.permissionDenied);
    } on Object {
      return const RecorderStatus.blocked(RecorderBlocker.unknown);
    }
  }

  @override
  Future<RecorderStatus> prepare() async {
    try {
      final granted = await _recorder.hasPermission();
      return granted
          ? const RecorderStatus(canRecord: true)
          : const RecorderStatus.blocked(RecorderBlocker.permissionDenied);
    } on Object {
      return const RecorderStatus.blocked(RecorderBlocker.unknown);
    }
  }

  @override
  Future<void> start() async {
    final granted = await prepare();
    if (!granted.canRecord) {
      throw RecordFailed(granted.blocker ?? RecorderBlocker.permissionDenied);
    }

    try {
      final directory = Directory.systemTemp.createTempSync('lifepilot-rec');
      final path =
          '${directory.path}${Platform.pathSeparator}meeting-'
          '${DateTime.now().millisecondsSinceEpoch}.m4a';

      await _recorder.start(_config, path: path);
      _path = path;
    } on Object catch (error) {
      throw RecordFailed(
        RecorderBlocker.unavailable,
        detail: error.runtimeType.toString(),
      );
    }
  }

  /// Release 2 Phase N. The streaming config: raw PCM, because a
  /// container's headers are written when it closes and a live stream
  /// never does.
  static const plugin.RecordConfig _streamConfig = plugin.RecordConfig(
    encoder: plugin.AudioEncoder.pcm16bits,
    sampleRate: pcmSampleRate,
    numChannels: pcmChannels,
  );

  /// What was streamed, kept so [stop] can hand back a WAV.
  ///
  /// In **memory**, like every other recording in this module — D123's
  /// rule, and the reason `architecture_test.dart` fails the build on a
  /// `File` or a key-value store anywhere in this feature. A meeting on a
  /// phone's filesystem outliving the upload is the thing being avoided,
  /// and a live meeting is no different.
  final BytesBuilder _streamed = BytesBuilder(copy: false);

  var _streaming = false;

  /// Set when the ceiling is reached and the rest is dropped.
  var _overflowed = false;

  /// Whether the audio that was streamed can still be uploaded.
  ///
  /// False once [pcmCeilingBytes] is passed. The transcript is unaffected
  /// — the words went to the provider as they were spoken — and only the
  /// copy for playback is lost.
  bool get keptTheAudio => !_overflowed;

  @override
  Future<Stream<Uint8List>> startStreaming() async {
    final granted = await prepare();
    if (!granted.canRecord) {
      throw RecordFailed(granted.blocker ?? RecorderBlocker.permissionDenied);
    }

    try {
      final chunks = await _recorder.startStream(_streamConfig);
      _streaming = true;
      _streamed.clear();
      _overflowed = false;

      // Tee'd: the caller gets every chunk to send onward, and a copy is
      // kept so the meeting can also have its audio. One capture, two
      // uses — rather than recording twice, which no platform allows.
      return chunks.map((chunk) {
        if (!_overflowed) {
          if (_streamed.length + chunk.length > pcmCeilingBytes) {
            // Stop keeping, keep streaming. The words still arrive; the
            // playback copy is what is given up, and the screen says so.
            _overflowed = true;
            _streamed.clear();
          } else {
            _streamed.add(chunk);
          }
        }
        return chunk;
      });
    } on Object catch (error) {
      throw RecordFailed(
        RecorderBlocker.unavailable,
        detail: error.runtimeType.toString(),
      );
    }
  }

  /// Stop a streaming capture and hand back a WAV, or nothing.
  ///
  /// Nothing where the ceiling was passed: the words are already with the
  /// provider and the playback copy is what was given up. The caller
  /// tells the owner, which is `liveAudioFailed`.
  Future<CapturedAudio?> _stopStreaming() async {
    try {
      await _recorder.stop();
    } on Object catch (error) {
      throw RecordFailed(
        RecorderBlocker.unavailable,
        detail: error.runtimeType.toString(),
      );
    }

    _streaming = false;
    final pcm = _streamed.takeBytes();

    if (_overflowed || pcm.isEmpty) return null;

    return CapturedAudio(
      bytes: wavFromPcm(pcm),
      contentType: 'audio/wav',
      // Measured from the **bytes**, which is the one figure here that is
      // not a guess: PCM has a fixed byte rate, so its length is its
      // duration. Better than a wall clock, which counts the time a
      // socket spent waiting as audio.
      durationMs: (pcm.length / (pcmSampleRate * pcmChannels * 2) * 1000)
          .round(),
    );
  }

  @override
  Future<void> pause() async {
    try {
      await _recorder.pause();
    } on Object catch (error) {
      throw RecordFailed(
        RecorderBlocker.unavailable,
        detail: error.runtimeType.toString(),
      );
    }
  }

  @override
  Future<void> resume() async {
    try {
      await _recorder.resume();
    } on Object catch (error) {
      throw RecordFailed(
        RecorderBlocker.unavailable,
        detail: error.runtimeType.toString(),
      );
    }
  }

  @override
  Future<CapturedAudio?> stop() async {
    if (_streaming) return _stopStreaming();

    final String? written;
    try {
      written = await _recorder.stop();
    } on Object catch (error) {
      throw RecordFailed(
        RecorderBlocker.unavailable,
        detail: error.runtimeType.toString(),
      );
    }

    final path = written ?? _path;
    _path = null;
    if (path == null) return null;

    final file = File(path);
    if (!file.existsSync()) return null;

    final Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } on Object {
      // Readable a moment ago and not now. Nothing a user can do, and
      // the recording is gone either way — saying so beats a silent
      // empty upload.
      await _remove(file);
      throw const RecordFailed(RecorderBlocker.unavailable);
    }

    // Removed as soon as it is in memory. A meeting on a phone's
    // filesystem outliving the upload is the thing this is avoiding.
    await _remove(file);

    if (bytes.isEmpty) return null;

    return CapturedAudio(
      bytes: bytes,
      contentType: contentType,
      // Zero, and the controller fills it in. The plugin does not report a
      // duration, and the alternative — decoding the file to measure it —
      // would mean a decoder in the app for a figure the controller has
      // been counting all along.
      durationMs: 0,
    );
  }

  @override
  Future<void> discard() async {
    final path = _path;
    _path = null;

    try {
      await _recorder.cancel();
    } on Object {
      // Already stopped, or never started. Either way there is nothing to
      // cancel and nothing to tell anybody.
    }

    if (path != null) await _remove(File(path));
  }

  @override
  Future<bool> isRecording() async {
    try {
      return await _recorder.isRecording();
    } on Object {
      return false;
    }
  }

  @override
  Future<double?> amplitude() async {
    try {
      final reading = await _recorder.getAmplitude();
      // The plugin reports dBFS, roughly -60 (silence) to 0 (clipping).
      // Mapped to 0..1 for an indicator, which is a *format* and not a
      // figure anybody acts on.
      final current = reading.current;
      if (current.isNaN || current.isInfinite) return null;
      return ((current + 60) / 60).clamp(0.0, 1.0);
    } on Object {
      return null;
    }
  }

  @override
  Future<void> dispose() async {
    await discard();
    try {
      await _recorder.dispose();
    } on Object {
      // Disposing twice, or after the platform went away.
    }
  }

  Future<void> _remove(File file) async {
    try {
      final parent = file.parent;
      if (file.existsSync()) await file.delete();
      // The temporary directory too, so a long session does not leave one
      // per recording behind.
      if (parent.existsSync() && parent.listSync().isEmpty) {
        await parent.delete();
      }
    } on Object {
      // A file the platform will clean up itself. Not worth an error on a
      // screen somebody is using.
    }
  }
}

/// Turning streamed PCM into something the store accepts.
///
/// Release 2 Phase N. The provider is sent raw PCM because that is what a
/// live socket wants; the **store** accepts `audio/wav`, which is the same
/// samples behind a 44-byte header. So the upload costs no re-encoding —
/// it is the bytes already in memory with a header in front of them.
///
/// Written here rather than taken from a package because it is forty-four
/// bytes of arithmetic with a specification, and a dependency for that
/// would be a dependency to audit.
Uint8List wavFromPcm(
  Uint8List pcm, {
  int sampleRate = pcmSampleRate,
  int channels = pcmChannels,
  int bitsPerSample = pcmBitsPerSample,
}) {
  final byteRate = sampleRate * channels * (bitsPerSample ~/ 8);
  final blockAlign = channels * (bitsPerSample ~/ 8);
  final header = ByteData(44);

  void ascii(int at, String tag) {
    for (var i = 0; i < tag.length; i++) {
      header.setUint8(at + i, tag.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  // Everything after this field: the header's remaining 36 plus the data.
  header.setUint32(4, 36 + pcm.length, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  header.setUint32(16, 16, Endian.little); // PCM block size
  header.setUint16(20, 1, Endian.little); // PCM, uncompressed
  header.setUint16(22, channels, Endian.little);
  header.setUint32(24, sampleRate, Endian.little);
  header.setUint32(28, byteRate, Endian.little);
  header.setUint16(32, blockAlign, Endian.little);
  header.setUint16(34, bitsPerSample, Endian.little);
  ascii(36, 'data');
  header.setUint32(40, pcm.length, Endian.little);

  return Uint8List.fromList([...header.buffer.asUint8List(), ...pcm]);
}
