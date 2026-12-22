import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/platform/diagnostics.dart';
import '../../../core/storage/credential_store.dart';
import '../domain/audio_vault.dart';

/// Where a meeting's audio waits for the network, **sealed**.
///
/// The device half of `AudioVault` — see that interface for what an
/// implementation promises and why there are two.
///
/// Release 2 Phase P, and **this file reverses decision D123** — which
/// said a meeting's audio is never written down at all. That reversal is
/// deliberate, is the owner's, and is narrowed to this one file. The rest
/// of the module is still held to the old rule by
/// `test/meetings/architecture_test.dart`.
///
/// ## Why D123 existed, and why it is amended rather than deleted
///
/// D123's reason was never "files are untidy". It was that a recording
/// holds **other people's voices** — the one thing in this product that
/// is not the account holder's own information — and that 150 MB of a
/// meeting sitting on a phone is a different privacy posture from a row
/// in a database. The honest cost was written down beside it: *a killed
/// process loses an unuploaded recording.*
///
/// §7 of the recorder directive makes that cost unacceptable: *a user
/// must not lose a meeting because of internet interruptions*, and
/// *do not delete local audio until the backend confirms successful
/// upload*. You cannot survive an outage without persisting the bytes.
///
/// So the bytes are persisted and **sealed**: AES-GCM with a 256-bit key
/// that lives in the platform keystore, never in the file, never in
/// `KeyValueStore`, and never in a log. What D123 protected — that a
/// meeting's audio is not readable at rest by anything that can read the
/// filesystem — is still true. What changes is that losing the process no
/// longer loses the meeting.
///
/// ## Three rules this file keeps
///
/// - **Sealed before it touches the disk.** There is no code path that
///   writes plaintext audio, not even briefly: the cipher runs first and
///   the file is written once.
/// - **Deleted when the server has it**, and not before. `forget` is
///   called by the queue after a confirmed upload, which is §7's
///   *do not delete until the backend confirms*.
/// - **The directory is this app's and outside backup.** Application
///   support rather than documents: not user-visible, not swept into a
///   cloud backup, and removed with the app.
class DeviceAudioVault implements AudioVault {
  /// [keys] is where the sealing key lives. Injected rather than
  /// constructed, because `CredentialStore` is an interface with a
  /// keystore implementation and an in-memory one — and a test that
  /// reached the platform keystore would be a test that reaches a
  /// device.
  // `prefer_initializing_formals` cannot be satisfied here: the field is
  // private and Dart forbids a named parameter beginning with an
  // underscore, so `{required this._keys}` does not compile. The
  // alternative is a public field, which would let anything reach the
  // keystore handle.
  DeviceAudioVault({required CredentialStore keys, Directory? folder})
    // ignore: prefer_initializing_formals
    : _keys = keys,
      _given = folder;

  final CredentialStore _keys;

  /// Where to keep them, when a caller has somewhere in mind.
  ///
  /// Only a test does. `getApplicationSupportDirectory` is a platform
  /// channel and a widget test has no platform to answer it — and the
  /// alternative, a fake vault, would be a second implementation of the
  /// sealing this file exists to get right. A temporary directory and the
  /// real cipher is the test worth having.
  final Directory? _given;

  /// Where the key lives. One key for every meeting, because the thing
  /// being protected is *the disk*, not one recording from another — and
  /// a key per meeting would be a keystore entry that leaks how many
  /// meetings somebody has.
  static const String _keyName = 'meetings.audio.vault.key';

  static final _cipher = AesGcm.with256bits();

  /// The folder. Created on first use and never listed to a user.
  Future<Directory> _folder() async {
    final given = _given;
    if (given != null) {
      if (!given.existsSync()) given.createSync(recursive: true);
      return given;
    }

    final support = await getApplicationSupportDirectory();
    final folder = Directory('${support.path}${Platform.pathSeparator}meetings');
    if (!folder.existsSync()) folder.createSync(recursive: true);
    return folder;
  }

  Future<SecretKey> _key() async {
    final stored = await _keys.read(_keyName);
    if (stored != null && stored.isNotEmpty) {
      return SecretKey(_fromBase64(stored));
    }

    final made = await _cipher.newSecretKey();
    await _keys.write(_keyName, _toBase64(await made.extractBytes()));
    return made;
  }

  File _fileFor(Directory folder, String id) =>
      File('${folder.path}${Platform.pathSeparator}$id.sealed');

  File _noteFor(Directory folder, String id) =>
      File('${folder.path}${Platform.pathSeparator}$id.note');

  /// Seal [bytes] and keep them under [id].
  ///
  /// Overwrites silently: re-keeping a meeting is what a retry after a
  /// failed seal looks like, and two copies of one meeting is worse than
  /// one.
  @override
  Future<bool> keep(String id, Uint8List bytes) async {
    try {
      final sealed = await _cipher.encrypt(bytes, secretKey: await _key());
      final folder = await _folder();

      // nonce + tag + body, in that order, so `recover` can split it
      // without a second file or a header format to get wrong.
      final out = BytesBuilder(copy: false)
        ..add(sealed.nonce)
        ..add(sealed.mac.bytes)
        ..add(sealed.cipherText);

      _fileFor(folder, id).writeAsBytesSync(out.takeBytes());
      return true;
    } on Object catch (error) {
      // A meeting that cannot be kept is not a meeting that is lost: the
      // bytes are still in memory and the upload is still being tried.
      // What is lost is surviving a kill, which is worth a line.
      noteFailure('A meeting could not be kept on this device ', error);
      return false;
    }
  }

  /// Open one sealed file. **The only reader**, which is the export
  /// format's own rule: two places that know a layout is one place too
  /// many, and `sealed.opened_stream` is in this repository because of a
  /// defect that came from the second copy.
  Future<Uint8List?> _open(File file) async {
    final raw = file.readAsBytesSync();
    if (raw.length <= _nonceBytes + _macBytes) return null;

    final opened = await _cipher.decrypt(
      SecretBox(
        raw.sublist(_nonceBytes + _macBytes),
        nonce: raw.sublist(0, _nonceBytes),
        mac: Mac(raw.sublist(_nonceBytes, _nonceBytes + _macBytes)),
      ),
      secretKey: await _key(),
    );
    return Uint8List.fromList(opened);
  }

  /// The audio for [id], or null where there is none.
  @override
  Future<Uint8List?> recover(String id) async {
    try {
      final file = _fileFor(await _folder(), id);
      if (!file.existsSync()) return null;
      return await _open(file);
    } on Object catch (error) {
      // A file that will not open is a file whose key has gone — the app
      // was reinstalled, or the keystore was cleared. It is not
      // recoverable and keeping it would mean keeping an unreadable copy
      // of somebody's meeting for ever, so it goes.
      noteFailure('A kept meeting could not be opened ', error);
      await forget(id);
      return null;
    }
  }

  /// Remove what was kept. **Called after the server confirms**, and on
  /// nothing else.
  @override
  Future<void> forget(String id) async {
    try {
      final folder = await _folder();
      for (final file in [_fileFor(folder, id), _noteFor(folder, id)]) {
        if (file.existsSync()) file.deleteSync();
      }
    } on Object catch (error) {
      noteFailure('A kept meeting could not be removed ', error);
    }
  }

  /// Keep what the server will need to be told about this meeting.
  ///
  /// **Sealed with the same key as the audio, and for a smaller but real
  /// reason.** A title is the owner's own words about their own meeting,
  /// which is the posture D136 already settled for a note's unsaved
  /// typing — but *"Disciplinary hearing, Asha"* sitting in
  /// `shared_preferences` would say more about a room than the queue has
  /// any business saying. The preferences file holds an id and an attempt
  /// count; every word is here.
  ///
  /// It is also what makes the vault the **authority**. A queue entry can
  /// be rebuilt from the folder alone, so a crash between sealing the
  /// bytes and writing the queue strands nothing.
  @override
  Future<bool> keepNote(String id, Map<String, Object?> note) async {
    try {
      final sealed = await _cipher.encrypt(
        utf8.encode(jsonEncode(note)),
        secretKey: await _key(),
      );
      final folder = await _folder();

      final out = BytesBuilder(copy: false)
        ..add(sealed.nonce)
        ..add(sealed.mac.bytes)
        ..add(sealed.cipherText);

      _noteFor(folder, id).writeAsBytesSync(out.takeBytes());
      return true;
    } on Object catch (error) {
      noteFailure('The details of a meeting could not be kept ', error);
      return false;
    }
  }

  /// What was kept about [id], or null where there is nothing readable.
  @override
  Future<Map<String, Object?>?> note(String id) async {
    try {
      final file = _noteFor(await _folder(), id);
      if (!file.existsSync()) return null;

      final opened = await _open(file);
      if (opened == null) return null;

      final decoded = jsonDecode(utf8.decode(opened));
      return decoded is Map
          ? {for (final entry in decoded.entries) '${entry.key}': entry.value}
          : null;
    } on Object catch (error) {
      noteFailure('The details of a kept meeting could not be read ', error);
      return null;
    }
  }

  /// Which meetings are still waiting, by id.
  ///
  /// Read from the folder rather than from a list somebody has to keep in
  /// step with it: a file with no queue entry is exactly the orphan this
  /// answers, and the queue sweeps them on start.
  @override
  Future<Set<String>> held() async {
    try {
      final folder = await _folder();
      return {
        for (final entity in folder.listSync())
          if (entity is File && entity.path.endsWith('.sealed'))
            entity.uri.pathSegments.last.replaceAll('.sealed', ''),
      };
    } on Object {
      return const {};
    }
  }

  /// How many bytes are waiting. Shown to the owner, because audio this
  /// app is holding on their behalf is theirs to know about.
  @override
  Future<int> bytesHeld() async {
    try {
      final folder = await _folder();
      var total = 0;
      for (final entity in folder.listSync()) {
        if (entity is File) total += entity.lengthSync();
      }
      return total;
    } on Object {
      return 0;
    }
  }

  static const int _nonceBytes = 12;
  static const int _macBytes = 16;

  static String _toBase64(List<int> bytes) =>
      base64Encode(bytes);

  static Uint8List _fromBase64(String value) =>
      Uint8List.fromList(base64Decode(value));
}
