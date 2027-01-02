import 'dart:async';
import 'dart:convert';
import '../../../../core/providers/storage_revision.dart';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/platform/diagnostics.dart';
import '../../../../core/platform/forget.dart';
import '../../../../core/storage/key_value_store.dart';
import '../../../../core/time/clock.dart';
import '../../domain/language_hint.dart';
import '../../domain/meetings_repository.dart';
import '../../domain/recording.dart';
import 'meetings_providers.dart';

/// Meetings on their way to the server, across restarts and outages.
///
/// Release 2 Phase P, §7: *a user must not lose a meeting because of
/// internet interruptions*, and *do not delete local audio until the
/// backend confirms successful upload.*
///
/// ## How this differs from the wallet's queue
///
/// `features/wallet/.../upload_queue.dart` is the precedent and the shape
/// is deliberately the same — one at a time, retried, outliving the screen
/// that started it. One thing is different and it is the whole of §7:
/// **the wallet's queue keeps its bytes in memory and loses them when the
/// process is killed.** That is correct there, and D123 said the same of
/// meetings.
///
/// §7 makes it wrong here, so the bytes live in `AudioVault`, sealed. See
/// that file for why D123 is amended rather than ignored.
///
/// ## The row is the server's and the id is not
///
/// A recording made with no connection cannot be registered, so it cannot
/// have a server id — and keying the audio on one would mean a meeting
/// recorded on a plane could not be kept at all. Every entry therefore has
/// a **local id**, made on the device, which is the vault's key for its
/// whole life. `recordingId` is null until the row exists and is the
/// server's answer afterwards.
///
/// That makes registration part of the queue's work rather than the
/// recorder's, and it is the first of the three requests `_send` makes.
///
/// ## What is persisted, and where
///
/// | Kept | Where |
/// |---|---|
/// | The audio | `AudioVault`, sealed with a keystore key |
/// | The title, description, language and length | `AudioVault`, sealed, beside it |
/// | The local id, the server's id, the attempt count | `KeyValueStore` |
///
/// A reader of this app's preferences learns that some meetings are
/// waiting and how often sending has failed. Every **word** is in the
/// vault, which is what `keepNote` is for.
///
/// **The vault is the authority.** An entry is rebuilt from the folder,
/// and the preferences hold only what the folder cannot know — so a crash
/// between sealing and saving strands nothing, and preferences being
/// cleared costs an attempt count rather than a meeting.
///
/// ## Duplicate prevention
///
/// Three parts, because there are three ways to send a meeting twice.
///
/// - **Within a run**, an entry is `sending` and the pump takes one at a
///   time, so a second tick cannot pick it up.
/// - **Across runs**, the queue asks the server before it sends. A
///   recording whose audio is already `stored` is dropped from the queue
///   and from the vault without a byte crossing the network — which is
///   what a crash between the confirm landing and the queue being written
///   looks like.
/// - **Registration** is written down the moment it returns, before any
///   bytes move, so a row is created once. The window that remains is the
///   milliseconds between the server's answer and that write; a crash
///   inside it leaves an empty row for the orphan sweep and the meeting is
///   registered again rather than lost. That is the right way round:
///   `register` has no idempotency key, and a spare empty row is cheaper
///   than a missing meeting.
enum UploadState {
  /// Waiting its turn, or waiting for a connection.
  waiting,

  /// Being sent now. Exactly one entry may be in this state.
  sending,

  /// Tried and failed, and will be tried again.
  failed,

  /// The server has it. The vault copy is gone; the entry is kept briefly
  /// so a screen can say so.
  done,
}

/// One meeting waiting to be uploaded.
class PendingUpload {
  const PendingUpload({
    required this.localId,
    this.recordingId,
    required this.contentType,
    required this.byteSize,
    required this.durationMs,
    this.title = '',
    this.description = '',
    this.languageHint = LanguageHint.initial,
    this.startedAt,
    this.state = UploadState.waiting,
    this.attempts = 0,
    this.error,
  });

  /// The vault's key, and this entry's identity for its whole life.
  final String localId;

  /// The server's id, once there is a row. Null means *not registered*,
  /// which is the ordinary state of a meeting recorded offline.
  final String? recordingId;

  final String contentType;
  final int byteSize;
  final int durationMs;

  /// What `register` will be told. Read back from the sealed note.
  final String title;
  final String description;
  final LanguageHint languageHint;
  final DateTime? startedAt;

  final UploadState state;

  /// How many times this has been tried. Shown, because a meeting that has
  /// failed six times is a different thing from one that has failed once,
  /// and the owner is the only one who can act on the difference.
  final int attempts;

  /// The last refusal, already worded in the reader's language.
  final String? error;

  bool get isPending => state != UploadState.done;

  /// Whether the server has a row for this yet.
  bool get isRegistered => (recordingId ?? '').isNotEmpty;

  PendingUpload copyWith({
    String? recordingId,
    UploadState? state,
    int? attempts,
    String? error,
    bool clearError = false,
  }) => PendingUpload(
    localId: localId,
    recordingId: recordingId ?? this.recordingId,
    contentType: contentType,
    byteSize: byteSize,
    durationMs: durationMs,
    title: title,
    description: description,
    languageHint: languageHint,
    startedAt: startedAt,
    state: state ?? this.state,
    attempts: attempts ?? this.attempts,
    error: clearError ? null : (error ?? this.error),
  );

  /// What the vault keeps about this meeting, sealed.
  Map<String, Object?> toNote() => {
    'content_type': contentType,
    'byte_size': byteSize,
    'duration_ms': durationMs,
    'title': title,
    'description': description,
    'language_hint': languageHint.wire,
    'started_at': startedAt?.toIso8601String(),
  };

  /// What the preferences keep: an identity and a count, and no words.
  Map<String, Object?> toJson() => {
    'local_id': localId,
    'recording_id': recordingId,
    'attempts': attempts,
  };

  /// Rebuild from the folder and the preferences together.
  ///
  /// **`state` is deliberately not persisted.** An entry that was `sending`
  /// when the process died was not sending by the time it came back, and
  /// restoring that state would leave a queue with a phantom in-flight
  /// upload blocking every other one for ever. Everything comes back as
  /// `waiting`.
  static PendingUpload fromVault(
    String localId,
    Map<String, Object?> note, {
    String? recordingId,
    int attempts = 0,
  }) {
    final started = note['started_at'];
    return PendingUpload(
      localId: localId,
      recordingId: (recordingId ?? '').isEmpty ? null : recordingId,
      contentType: '${note['content_type'] ?? 'audio/wav'}',
      byteSize: note['byte_size'] is int ? note['byte_size'] as int : 0,
      durationMs: note['duration_ms'] is int ? note['duration_ms'] as int : 0,
      title: '${note['title'] ?? ''}',
      description: '${note['description'] ?? ''}',
      languageHint: LanguageHint.fromWire(
        note['language_hint'] is String ? note['language_hint'] as String : null,
      ),
      startedAt: started is String ? DateTime.tryParse(started) : null,
      attempts: attempts,
    );
  }
}

/// How long to wait before trying again, by attempt.
///
/// Doubling, capped at five minutes. A phone that has been out of coverage
/// for an hour should not have spent that hour retrying, and a phone that
/// has just come back should not wait five minutes to notice.
const List<Duration> kUploadBackoff = [
  Duration(seconds: 5),
  Duration(seconds: 15),
  Duration(seconds: 45),
  Duration(minutes: 2),
  Duration(minutes: 5),
];

class MeetingUploadsController extends Notifier<List<PendingUpload>> {
  static const String _key = 'meetings.uploads.pending';

  Timer? _retry;
  var _pumping = false;

  /// Whether there is still anybody to tell.
  ///
  /// **An upload outlives the screen that started it — that is the point
  /// of a queue — and it must not outlive the app.** Every request in
  /// `_send` is an await, and Riverpod throws on `state` or `ref.read`
  /// once a provider is disposed: *"Cannot use the Ref … after it has been
  /// disposed."*
  ///
  /// Found by `test/meetings/upload_queue_test.dart`, which disposes one
  /// container and opens another over the same vault — which is exactly
  /// what the next run of the app is, and what closing the app mid-upload
  /// is. The bytes are safe either way, because they are in the vault; the
  /// crash was in reporting about them.
  bool get _listening => ref.mounted;

  @override
  List<PendingUpload> build() {
    ref.onDispose(() => _retry?.cancel());
    return const [];
  }

  /// Read what was waiting when the app last ran, and start sending.
  ///
  /// Called once at start, and again whenever something thinks the network
  /// may be back. **The folder is walked, not the preferences**: an id with
  /// audio is a meeting, with or without a row in `KeyValueStore`, and an
  /// id in `KeyValueStore` with no audio is nothing at all.
  Future<void> restore() async {
    final vault = ref.read(audioVaultProvider);
    final progress = _savedProgress();

    final entries = <PendingUpload>[];
    for (final id in await vault.held()) {
      final note = await vault.note(id);
      if (note == null) {
        // Audio with no readable description cannot be registered, and a
        // row cannot be created without one. `recover` takes the same view
        // of audio that will not open: an unreadable copy of somebody's
        // meeting is not a thing to keep for ever.
        noteFailure('A kept meeting had no readable details ', id);
        await vault.forget(id);
        continue;
      }

      final saved = progress[id];
      entries.add(
        PendingUpload.fromVault(
          id,
          note,
          recordingId: saved?.recordingId,
          attempts: saved?.attempts ?? 0,
        ),
      );
    }

    state = entries;
    await _save();

    // **Awaited**, so that `restore` means *picked them up and started
    // sending* rather than *started thinking about it*. The one caller in
    // `app.dart` discards the future anyway; a test that wants to know
    // what happened to a restored queue has to be able to wait for it.
    await pump();
  }

  /// Take a meeting into the queue, sealing its audio and its details.
  ///
  /// Returns the local id, or null where the audio could not be kept — the
  /// caller still holds the bytes and may still try to send them, but it
  /// must not tell the owner the meeting will survive a restart.
  ///
  /// **This does not send anything.** The caller calls [pump] and may
  /// await it, which is what lets the recorder tell *sent* from *kept*
  /// without guessing — `unawaited(pump())` here would return before the
  /// first request had been made.
  ///
  /// [recordingId] is passed only where a row already exists, which is a
  /// live meeting: that one is registered before the first word is heard.
  Future<String?> add({
    required Uint8List bytes,
    required String contentType,
    required int durationMs,
    String title = '',
    String description = '',
    LanguageHint languageHint = LanguageHint.initial,
    DateTime? startedAt,
    String? recordingId,
  }) async {
    final vault = ref.read(audioVaultProvider);
    final localId = _newLocalId();

    final entry = PendingUpload(
      localId: localId,
      recordingId: recordingId,
      contentType: contentType,
      byteSize: bytes.length,
      durationMs: durationMs,
      title: title,
      description: description,
      languageHint: languageHint,
      startedAt: startedAt ?? ref.read(clockProvider)(),
    );

    // **The description first, then the bytes.** The other order can leave
    // audio nothing is able to describe, which is a meeting that exists and
    // can never be sent — see `restore`.
    if (!await vault.keepNote(localId, entry.toNote())) return null;
    if (!await vault.keep(localId, bytes)) {
      await vault.forget(localId);
      return null;
    }

    state = [...state, entry];
    await _save();
    return localId;
  }

  /// One entry by its local id, for a caller that wants to know how its
  /// own hand-off went.
  PendingUpload? entry(String localId) => _byId(localId);

  /// Try everything that is waiting, one at a time.
  Future<void> pump() async {
    if (_pumping) return;
    _pumping = true;
    _retry?.cancel();

    try {
      while (_listening) {
        final next = _firstWaiting();
        if (next == null) break;

        if (!await _send(next)) {
          // Stop on the first failure rather than hammering every entry
          // against a network that is plainly not there.
          _scheduleRetry();
          break;
        }
      }
    } finally {
      _pumping = false;
    }
  }

  /// Try one again now, because somebody asked.
  void retry(String localId) {
    _replace(
      localId,
      (one) => one.copyWith(state: UploadState.waiting, clearError: true),
    );
    forget(pump(), what: 'sending a meeting the owner asked to retry');
  }

  /// Give up on one, and let go of its audio.
  ///
  /// The only path that deletes audio the server has not confirmed, and it
  /// is a person's decision — §7 forbids this app making it.
  Future<void> abandon(String localId) async {
    await ref.read(audioVaultProvider).forget(localId);
    state = [
      for (final one in state)
        if (one.localId != localId) one,
    ];
    await _save();
  }

  // --- one upload ---------------------------------------------------------

  Future<bool> _send(PendingUpload upload) async {
    final repository = ref.read(meetingsRepositoryProvider);
    final vault = ref.read(audioVaultProvider);

    _replace(upload.localId, (one) => one.copyWith(state: UploadState.sending));

    // 1. The row, if there is not one yet.
    var entry = _byId(upload.localId);
    if (entry == null) return true;
    if (!entry.isRegistered) {
      final registered = await _register(entry);
      if (registered == null) return false;
      entry = registered;
    }

    final recordingId = entry.recordingId!;

    // 2. **Across-run duplicate prevention.** A crash between the server
    // confirming and this queue being written leaves an entry for a meeting
    // the server already has; asking is one request, and sending again is
    // up to 150 MB of somebody's mobile data.
    try {
      if ((await repository.recording(recordingId)).isStored) {
        await _finish(entry);
        return true;
      }
    } on Object {
      // Cannot ask: no network, or the row is gone. The upload below finds
      // out the same thing and says it better.
    }

    final bytes = await vault.recover(upload.localId);
    if (bytes == null) {
      // The audio is gone and nothing can send it. Dropping the entry is
      // the only honest answer — keeping it would offer a retry that can
      // never work.
      await abandon(upload.localId);
      return true;
    }

    // 3. The bytes.
    try {
      final ticket = await repository.ticketFor(
        recordingId,
        contentType: entry.contentType,
        byteSize: bytes.length,
        durationMs: entry.durationMs,
      );
      await repository.upload(ticket, bytes);
      await repository.confirm(recordingId);

      await _finish(entry);
      if (_listening) ref.read(recordingListProvider.notifier).refresh();
      // A meeting's audio is the largest thing this product stores, so
      // the meter is most wrong right after one lands.
      ref.read(storageRevisionProvider.notifier).bump();
      return true;
    } on MeetingsUnavailable catch (refused) {
      _afterFailure(upload.localId, refused.message);
      return false;
    } on Object catch (error) {
      noteFailure('A meeting could not be uploaded ', error);
      _afterFailure(upload.localId, null);
      return false;
    }
  }

  /// Create the row, and write its id down before anything else happens.
  Future<PendingUpload?> _register(PendingUpload upload) async {
    final repository = ref.read(meetingsRepositoryProvider);

    try {
      final row = await repository.register(
        // Always true: `add` is reached from a capture that has already
        // been consented to, and there is no state for a recording that was
        // not — a declined recording is one that does not exist.
        consentAcknowledged: true,
        title: upload.title,
        durationMs: upload.durationMs,
        languageHint: upload.languageHint,
        description: upload.description,
        source: RecordingSource.device,
        startedAt: upload.startedAt,
      );

      _replace(upload.localId, (one) => one.copyWith(recordingId: row.id));
      // Before the bytes, deliberately. See the note on duplicates above.
      await _save();
      return _byId(upload.localId);
    } on MeetingsUnavailable catch (refused) {
      _afterFailure(upload.localId, refused.message);
      return null;
    } on Object catch (error) {
      noteFailure('A meeting could not be registered ', error);
      _afterFailure(upload.localId, null);
      return null;
    }
  }

  /// The server has it. **Only now** may the audio go — §7.
  Future<void> _finish(PendingUpload upload) async {
    // Guarded like everything else here, and it **heals itself**: if the
    // app closes between the server confirming and this line, the audio
    // stays on the phone until the next `restore`, which asks the server,
    // is told the meeting is already stored, and forgets it then. That is
    // the across-runs duplicate check paying for itself a second time.
    if (_listening) await ref.read(audioVaultProvider).forget(upload.localId);
    _replace(
      upload.localId,
      (one) => one.copyWith(state: UploadState.done, clearError: true),
    );
    await _save();
  }

  void _afterFailure(String localId, String? message) {
    _replace(
      localId,
      (one) => one.copyWith(
        state: UploadState.failed,
        attempts: one.attempts + 1,
        error: message,
      ),
    );
    forget(_save(), what: 'writing down a failed upload attempt');
  }

  void _scheduleRetry() {
    if (!_listening) return;

    final worst = state
        .where((one) => one.state == UploadState.failed)
        .fold(0, (most, one) => one.attempts > most ? one.attempts : most);

    final wait = kUploadBackoff[min(worst, kUploadBackoff.length - 1)];

    _retry?.cancel();
    _retry = Timer(wait, () {
      // The timer is cancelled by `ref.onDispose`, so this is belt and
      // braces — and worth it, because a timer that fires into a disposed
      // provider throws where nothing is watching.
      if (!_listening) return;

      for (final one in state) {
        if (one.state == UploadState.failed) {
          _replace(
            one.localId,
            (it) => it.copyWith(state: UploadState.waiting),
          );
        }
      }
      forget(pump(), what: 'trying the upload queue again');
    });
  }

  // --- the small shared pieces --------------------------------------------

  PendingUpload? _byId(String localId) {
    if (!_listening) return null;

    for (final one in state) {
      if (one.localId == localId) return one;
    }
    return null;
  }

  PendingUpload? _firstWaiting() {
    if (!_listening) return null;

    for (final one in state) {
      if (one.state == UploadState.waiting) return one;
    }
    return null;
  }

  void _replace(String localId, PendingUpload Function(PendingUpload) change) {
    // Nothing to update, and nobody to show it to.
    if (!_listening) return;

    state = [
      for (final one in state)
        if (one.localId == localId) change(one) else one,
    ];
  }

  /// An id nothing else has, which is a time and some noise. Safe as a file
  /// name by construction rather than by sanitising one.
  String _newLocalId() {
    final now = ref.read(clockProvider)().microsecondsSinceEpoch;
    final noise = Random().nextInt(1 << 32).toRadixString(16).padLeft(8, '0');
    return 'm$now-$noise';
  }

  ({String? recordingId, int attempts}) _savedOne(Map<Object?, Object?> row) {
    final id = row['recording_id'];
    return (
      recordingId: id is String && id.isNotEmpty ? id : null,
      attempts: row['attempts'] is int ? row['attempts'] as int : 0,
    );
  }

  Map<String, ({String? recordingId, int attempts})> _savedProgress() {
    final raw = ref.read(keyValueStoreProvider).getString(_key);
    if (raw == null || raw.isEmpty) return const {};

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const {};
      return {
        for (final row in decoded)
          if (row is Map && row['local_id'] is String)
            row['local_id'] as String: _savedOne(row),
      };
    } on FormatException catch (error) {
      noteFailure('The upload queue could not be read ', error);
      return const {};
    }
  }

  Future<void> _save() async {
    if (!_listening) return;

    // Finished entries are not written: they exist only so a screen can say
    // *sent* for a moment, and a restart has nothing to say it about.
    final keep = [
      for (final one in state)
        if (one.isPending) one.toJson(),
    ];
    await ref.read(keyValueStoreProvider).setString(_key, jsonEncode(keep));
  }
}

final meetingUploadsProvider =
    NotifierProvider<MeetingUploadsController, List<PendingUpload>>(
      MeetingUploadsController.new,
    );

/// How many meetings are waiting, for anything that shows sync status.
///
/// A narrow provider so a badge redraws when the count changes and not
/// every time an attempt count does.
final meetingsAwaitingUploadProvider = Provider<int>(
  (ref) =>
      ref.watch(meetingUploadsProvider).where((one) => one.isPending).length,
);
