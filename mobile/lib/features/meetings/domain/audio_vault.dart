import 'dart:typed_data';

/// Where a meeting's audio waits for the network.
///
/// Release 2 Phase P, §7. The **eighth device seam**, and the one with the
/// least obvious device behind it: not a microphone or a speaker but the
/// filesystem and the platform keystore, which a widget test has neither
/// of.
///
/// ## Why this is an interface at all
///
/// It was a single class for one afternoon, and the recorder's own tests
/// found the reason it could not stay one. A test that does not override
/// this reaches the platform's own directories and its keystore, and the
/// rule this repository enforces structurally is *a test never reaches a
/// device* — with the sharper note from R83 that nothing will tell you
/// when one does, because a channel answers after the test body ends.
///
/// So: `DeviceAudioVault` seals to the disk, `FakeAudioVault` keeps a map,
/// and `test/core/device_seams.dart` hands out the second.
///
/// ## What an implementation promises
///
/// Three things, and the first is the whole of decision D455:
///
/// - **Nothing readable reaches the disk.** [keep] seals before it writes,
///   with no path that writes plaintext audio even briefly.
/// - **[forget] is called when the server confirms**, and on nothing else —
///   except an explicit decision by the owner, which §7 forbids the app
///   making for them.
/// - **[held] reads the store itself**, not a list somebody has to keep in
///   step with it. That is what makes the vault the authority the upload
///   queue rebuilds from.
abstract interface class AudioVault {
  /// Seal [bytes] and keep them under [id].
  ///
  /// Returns false where they could not be kept — a full disk, a keystore
  /// that will not answer. The caller still holds the bytes and may still
  /// send them; what it must not do is promise they will survive a
  /// restart.
  Future<bool> keep(String id, Uint8List bytes);

  /// The audio for [id], or null where there is none or it cannot be
  /// opened. An unopenable file is **forgotten** rather than kept for
  /// ever.
  Future<Uint8List?> recover(String id);

  /// Keep what the server will need to be told about this meeting.
  ///
  /// Sealed like the audio. A meeting's title is the owner's own words
  /// about a room, and a queue that wrote it to `shared_preferences`
  /// would say more about that room than a queue has business saying.
  Future<bool> keepNote(String id, Map<String, Object?> note);

  /// What was kept about [id], or null where there is nothing readable.
  Future<Map<String, Object?>?> note(String id);

  /// Remove what was kept, audio and note together.
  Future<void> forget(String id);

  /// Which meetings are still waiting, by id.
  Future<Set<String>> held();

  /// How many bytes are waiting. Shown to the owner, because audio this
  /// app is holding on their behalf is theirs to know about.
  Future<int> bytesHeld();
}
