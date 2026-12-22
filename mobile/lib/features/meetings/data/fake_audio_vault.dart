import 'dart:typed_data';

import '../domain/audio_vault.dart';

/// A vault that keeps nothing beyond the process.
///
/// Release 2 Phase P. For tests, and for a desktop build with no keystore
/// to seal against — the same pair of reasons every other seam's fake
/// exists for.
///
/// ## What it deliberately does not do
///
/// **It does not encrypt.** A fake that performed the sealing would be a
/// second implementation of the one thing `DeviceAudioVault` exists to get
/// right, and the test worth having runs the real cipher — see
/// `test/meetings/upload_queue_test.dart`, which hands the device vault a
/// temporary directory rather than using this.
///
/// What it does provide is the **behaviour** the upload queue is written
/// against: bytes come back as they went in, a note round-trips, forget
/// takes both, and `held` answers from what is actually there.
class FakeAudioVault implements AudioVault {
  FakeAudioVault({this.refuses = false});

  /// Whether to answer *could not be kept*, which is the branch where the
  /// recorder falls back to uploading from memory. Reachable only here: a
  /// full disk is not something a test can arrange.
  final bool refuses;

  final Map<String, Uint8List> _audio = {};
  final Map<String, Map<String, Object?>> _notes = {};

  @override
  Future<bool> keep(String id, Uint8List bytes) async {
    if (refuses) return false;
    _audio[id] = bytes;
    return true;
  }

  @override
  Future<Uint8List?> recover(String id) async => _audio[id];

  @override
  Future<bool> keepNote(String id, Map<String, Object?> note) async {
    if (refuses) return false;
    _notes[id] = Map<String, Object?>.from(note);
    return true;
  }

  @override
  Future<Map<String, Object?>?> note(String id) async => _notes[id];

  @override
  Future<void> forget(String id) async {
    _audio.remove(id);
    _notes.remove(id);
  }

  /// From the map, not from a list beside it — the same property the
  /// device vault gets by reading its folder.
  @override
  Future<Set<String>> held() async => _audio.keys.toSet();

  @override
  Future<int> bytesHeld() async =>
      _audio.values.fold<int>(0, (total, bytes) => total + bytes.length);
}
