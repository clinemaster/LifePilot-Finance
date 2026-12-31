import '../../../core/mock/mock_delay.dart';
import '../../../core/l10n/strings.dart';
import '../domain/activity.dart';
import '../domain/data_rights.dart';
import '../domain/storage_usage.dart';

import '../../../core/api/api_client.dart';
import '../../../core/review/broken_reads.dart';

/// Which awkward state a mock build is playing.
enum MockAccountScenario {
  normal,

  /// The copy is never ready. What a server with no worker running looks
  /// like, and the state the polling exists for.
  exportNeverFinishes,

  /// The job failed. Asking again is worth something, which is a
  /// different screen from *stop asking*.
  exportFails,

  /// The purge has begun, so nothing can be cancelled. Reachable only
  /// here: on a real server the account would already be locked out, and
  /// a client cannot produce the state at all.
  deletionStarted,
}

/// The data rights, played locally.
///
/// The same reason every other mock here exists: the screens stay
/// reviewable without a backend. For these two it matters more than
/// usual, because the alternative is reviewing *delete everything I own*
/// against a real server.
///
/// It plays the refusals and their **codes**, because the export screen
/// acts on three of them.
class MockAccountRepository implements AccountRepository {
  MockAccountRepository({
    required this.now,
    required this.strings,
    this.delay = MockDelay.read,
    this.scenario = MockAccountScenario.normal,
    this.graceDays = graceWindowDays,
    this.readsFail = readsWork,
    this.documentBytes = _nothingHeld,
    this.recordingBytes = _nothingHeld,
    this.allowanceBytes = 500 * 1024 * 1024,
    this.documentAndFileCounts = _noCounts,
    this.recordingCount = _noRecordings,
    this.documentEvents = _noEvents,
    List<AccountEvent>? history,
  }) : _history = history ?? seededHistory(now());

  /// What the wallet is holding, asked at the moment of the read.
  ///
  /// Stage 27, risk R63. The allowance is the **account's** and it counts
  /// every feature that stores bytes, so this mock asks each of them
  /// rather than one of them computing the whole figure — which is what
  /// `lifepilot_api/quota.py` does on the server, and what the mock chain
  /// already does for reports, budgets and the dashboard.
  final int Function() documentBytes;

  /// What the recorder is holding. Counted since server Stage 14 and
  /// missing from the app's meter until this one.
  final int Function() recordingBytes;

  /// The allowance itself, so a test can make the account nearly full
  /// without uploading eighty megabytes of anything.
  final int allowanceBytes;

  /// Counts for the meter's caption, from whoever holds the rows.
  final (int, int) Function() documentAndFileCounts;

  /// How many recordings are counted in the figure above.
  final int Function() recordingCount;

  /// What the wallet has recorded, asked at the moment of the read.
  ///
  /// Stage 31, and the same arrangement as the byte figures above: the
  /// server's trail is one account's whole history, so the account asks
  /// each feature what it has seen rather than holding a copy that stops
  /// being true the moment a reviewer does something.
  final List<AccountEvent> Function() documentEvents;

  /// The account-level half of the history, which no feature holds.
  final List<AccountEvent> _history;

  /// Whether a read should fail, asked **at the moment of the read**.
  ///
  /// Review controls' one switch (Stage 23, risk R72), so the error state
  /// every list has is reachable in a build with no backend. A callback
  /// rather than a flag on the instance for the reason `now` is one: the
  /// answer can change without this object being rebuilt, and rebuilding
  /// it would throw away the seeded data somebody is looking at.
  final bool Function() readsFail;

  final DateTime Function() now;
  final AppStrings strings;
  final Duration delay;

  MockAccountScenario scenario;

  /// `LIFEPILOT_RETAIN_DELETION_DAYS`. Mirrored, and held to the server's
  /// by `tests/test_data_rights.py`.
  static const int graceWindowDays = 14;

  final int graceDays;

  /// What was asked of it, for a test that wants to know a request
  /// happened rather than only that a screen changed.
  final List<String> asked = [];

  DeletionRequest? _deletion;
  ExportCopy? _copy;
  bool _exportAsked = false;

  @override
  Future<DeletionRequest?> deletion() async {
    if (readsFail()) throw const ApiUnreachable();
    await _wait();
    return _deletion;
  }

  @override
  Future<DeletionRequest> requestDeletion() async {
    await _wait();
    asked.add('delete');

    if (scenario == MockAccountScenario.deletionStarted) {
      throw AccountUnavailable(
        strings.accountDeletionStarted,
        code: AccountCode.deletionStarted,
      );
    }

    // Idempotent, like the server's: asking twice must not move the date.
    final moment = now();
    _deletion ??= DeletionRequest(
      requestedAt: moment,
      purgeAfter: moment.add(Duration(days: graceDays)),
    );
    return _deletion!;
  }

  @override
  Future<void> cancelDeletion() async {
    await _wait();
    asked.add('restore');

    if (scenario == MockAccountScenario.deletionStarted) {
      throw AccountUnavailable(
        strings.accountDeletionStarted,
        code: AccountCode.deletionStarted,
      );
    }

    _deletion = null;
  }

  @override
  Future<void> requestExport() async {
    await _wait();
    asked.add('export');
    _exportAsked = true;

    if (scenario == MockAccountScenario.normal) {
      // Ready at once, which no real server manages — the job is the
      // whole point. `exportNeverFinishes` is the state that exercises
      // the waiting, and a reviewer can switch to it.
      _copy = ExportCopy(
        createdAt: now(),
        byteSize: 184310,
        url: '/api/v1/account/export/mock-export-token/',
        checksum: 'a' * 64,
        expiresInSeconds: 300,
      );
    }
  }

  @override
  Future<ExportCopy> export() async {
    if (readsFail()) throw const ApiUnreachable();
    await _wait();

    if (scenario == MockAccountScenario.exportFails && _exportAsked) {
      throw AccountUnavailable(
        strings.accountExportFailed,
        code: AccountCode.exportFailed,
      );
    }

    final found = _copy;
    if (found == null) {
      throw AccountUnavailable(
        _exportAsked ? strings.accountExportPending : strings.accountExportNone,
        code: _exportAsked
            ? AccountCode.exportPending
            : AccountCode.exportNone,
      );
    }
    return found;
  }

  @override
  Future<StorageUsage> usage() async {
    await _wait();

    final used = documentBytes() + recordingBytes();
    final remaining = allowanceBytes - used;
    final (documents, files) = documentAndFileCounts();

    // The arithmetic is the **server's rule**, reproduced below the
    // repository interface where `architecture_test.dart` allows it: a
    // screen dividing bytes by an allowance would be Rule 1's defect on
    // a figure that is not money.
    return StorageUsage(
      usedBytes: used,
      quotaBytes: allowanceBytes,
      remainingBytes: remaining < 0 ? 0 : remaining,
      portionUsed: allowanceBytes == 0 ? 0 : used / allowanceBytes,
      documentCount: documents,
      fileCount: files,
      recordingCount: recordingCount(),
    );
  }


  @override
  Future<List<AccountEvent>> activity({int limit = 50}) async {
    if (readsFail()) throw const ApiUnreachable();
    await _wait();

    final rows = [..._history, ...documentEvents()]
      ..sort((first, second) => second.at.compareTo(first.at));

    return rows.take(limit).toList(growable: false);
  }

  /// The history that belongs to the account rather than to a feature.
  ///
  /// Signing in, the data rights, and — the row this list exists for — a
  /// **refused sign-in** with the address beside it. Stage 30 made the
  /// server record that; until this stage nothing in a build without a
  /// backend could show what it looks like.
  static List<AccountEvent> seededHistory(DateTime today) {
    DateTime ago({int days = 0, int hours = 0, int minutes = 0}) =>
        today.subtract(Duration(days: days, hours: hours, minutes: minutes));

    return [
      AccountEvent(event: 'signed_in', at: ago(minutes: 4)),
      AccountEvent(
        event: 'sign_in_refused',
        sourceAddress: '102.68.77.14',
        at: ago(hours: 9),
      ),
      AccountEvent(
        event: 'share_resolved',
        targetKind: 'share',
        targetId: '2',
        sourceAddress: '41.86.182.3',
        at: ago(days: 1, hours: 2),
      ),
      AccountEvent(
        event: 'share_created',
        targetKind: 'share',
        targetId: '2',
        at: ago(days: 1, hours: 5),
      ),
      AccountEvent(event: 'signed_in', at: ago(days: 1, hours: 6)),
      AccountEvent(
        event: 'recording_created',
        targetKind: 'recording',
        targetId: '1',
        at: ago(days: 2),
      ),
      AccountEvent(
        event: 'transcription_requested',
        targetKind: 'recording',
        targetId: '1',
        at: ago(days: 2),
      ),
      AccountEvent(
        event: 'export_downloaded',
        at: ago(days: 4, hours: 3),
      ),
      AccountEvent(event: 'export_requested', at: ago(days: 4, hours: 4)),
      AccountEvent(
        event: 'note_created',
        targetKind: 'note',
        targetId: '4',
        at: ago(days: 6),
      ),
      // The oldest entry there can be, and the only one that happens once.
      AccountEvent(event: 'account_created', at: ago(days: 90)),
    ];
  }

  Future<void> _wait() async {
    if (delay > Duration.zero) await Future<void>.delayed(delay);
  }

  static List<AccountEvent> _noEvents() => const [];
}

/// An account holding nothing, which is what a unit test gets unless it
/// says otherwise.
int _nothingHeld() => 0;

(int, int) _noCounts() => (0, 0);

int _noRecordings() => 0;
