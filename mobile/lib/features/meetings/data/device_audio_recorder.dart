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
