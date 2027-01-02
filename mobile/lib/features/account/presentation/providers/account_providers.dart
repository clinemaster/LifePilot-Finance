import 'dart:async';
import '../../../meetings/data/mock_meetings_repository.dart';
import '../../../../core/providers/storage_revision.dart';
import '../../../meetings/presentation/providers/meetings_providers.dart';
import '../../../wallet/data/mock_wallet_repository.dart';
import '../../../wallet/presentation/providers/wallet_providers.dart';
import '../../domain/activity.dart';
import '../../domain/storage_usage.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/l10n/locale_providers.dart';
import '../../../../core/time/clock.dart';
import '../../data/api_account_repository.dart';
import '../../data/mock_account_repository.dart';
import '../../domain/data_rights.dart';
import '../../../../core/review/broken_reads.dart';

/// Where the account's own rights come from: the server, or the mock.
final accountRepositoryProvider = Provider<AccountRepository>((
  ref,
) {
  final client = ref.watch(apiClientProvider);
  if (client != null) return ApiAccountRepository(client: client);

  return MockAccountRepository(
    now: ref.watch(clockProvider),
    strings: ref.watch(appStringsProvider),
    // Review controls' one switch (Stage 23, risk R72). `read` in a
    // closure rather than `watch`: the answer is wanted when a read
    // happens, and watching it here would rebuild the repository and
    // lose the seeded data somebody is looking at.
    readsFail: () => ref.read(brokenReadsProvider),
    // **One chain, as production wires it** (Stage 27, risk R63). The
    // server sums the wallet's bytes and the recorder's
    // (`lifepilot_api/quota.py`); here each mock is asked for its own,
    // at the moment of the read, so a reviewer who uploads a meeting
    // watches the meter move. Before this the figure counted documents
    // only, which made Stage 14's whole point unreviewable.
    documentBytes: () => _walletBytes(ref),
    recordingBytes: () => _recordingBytes(ref),
    documentAndFileCounts: () => _documentCounts(ref),
    recordingCount: () => _recordingCount(ref),
    // **One history, as the server keeps one** (Stage 31). The account's
    // trail holds what happened to the account, and what happened to a
    // document happened to the account: so the wallet is asked what it
    // has recorded rather than the account keeping a copy that stops
    // being true as soon as a reviewer reveals a number.
    documentEvents: () => _documentEvents(ref),
  );
});

/// What the wallet's mock has recorded, as account events.
///
/// The mapping is the server's: a document event is an account event
/// whose target is a document. The wallet keeps `DocumentEvent` because
/// its own screen shows a document's history; this is the same rows, read
/// from the other end.
List<AccountEvent> _documentEvents(Ref ref) {
  final wallet = ref.read(walletRepositoryProvider);
  if (wallet is! MockWalletRepository) return const [];

  return [
    for (final (documentId, event) in wallet.eventsHeld())
      AccountEvent(
        event: event.event,
        label: event.label,
        targetKind: 'document',
        targetId: documentId,
        sourceAddress: event.sourceAddress,
        at: event.at,
      ),
  ];
}

/// The wallet's own figure, or nothing when the wallet is not a mock.
///
/// Guarded rather than cast: both repositories are interfaces, and a
/// build with `API_BASE_URL` set never reaches this function at all —
/// but a test that overrides one of them with a double should not crash
/// the meter.
int _walletBytes(Ref ref) {
  final wallet = ref.read(walletRepositoryProvider);
  return wallet is MockWalletRepository ? wallet.bytesHeld() : 0;
}

int _recordingBytes(Ref ref) {
  final meetings = ref.read(meetingsRepositoryProvider);
  return meetings is MockMeetingsRepository ? meetings.bytesHeld() : 0;
}

(int, int) _documentCounts(Ref ref) {
  final wallet = ref.read(walletRepositoryProvider);
  return wallet is MockWalletRepository
      ? wallet.documentAndFileCounts()
      : (0, 0);
}

int _recordingCount(Ref ref) {
  final meetings = ref.read(meetingsRepositoryProvider);
  if (meetings is! MockMeetingsRepository) return 0;
  return meetings.bytesHeld() ~/ MockMeetingsRepository.storedBytesEach;
}

/// How much of the allowance is used, across every feature that stores
/// bytes.
///
/// On the account's providers since Stage 27 (risk R63). It was the
/// wallet's, which made the recorder reach into another feature to ask
/// about its own uploads — and which is why nothing on the recorder
/// screen said anything about running out of room (R64).
final storageUsageProvider = FutureProvider<StorageUsage>((ref) {
  // Re-reads when the bytes change, and only then. This watched nothing
  // at all, so the meter — and the recorder's nearly-full warning, which
  // is risk R64 — reported whatever was true when the app started. See
  // `core/providers/storage_revision.dart`.
  ref.watch(storageRevisionProvider);

  return ref.read(accountRepositoryProvider).usage();
});

/// What has happened to this account, newest first.
///
/// Stage 31. `GET /account/activity/` has answered since Stage 13 and
/// nothing asked it: the trail reached its owner only inside a copy of
/// all their data.
final accountActivityProvider = FutureProvider<List<AccountEvent>>((ref) {
  return ref.read(accountRepositoryProvider).activity();
});

/// Which awkward state a mock build is playing.
class MockAccountScenarioController extends Notifier<MockAccountScenario> {
  @override
  MockAccountScenario build() => MockAccountScenario.normal;

  void select(MockAccountScenario scenario) {
    state = scenario;
    final repository = ref.read(accountRepositoryProvider);
    if (repository is MockAccountRepository) {
      repository.scenario = scenario;
    }
  }
}

final mockAccountScenarioProvider =
    NotifierProvider<MockAccountScenarioController, MockAccountScenario>(
      MockAccountScenarioController.new,
    );

/// Where the copy has got to.
enum CopyStatus {
  /// Nobody has asked. The screen offers to.
  none,

  loading,

  /// Being built. The screen waits, and says so.
  working,

  /// There is one, with a link.
  ready,

  /// The job failed. Asking again is worth something.
  failed,
}

/// What the data-rights screen draws.
class DataRights {
  const DataRights({
    this.copy = CopyStatus.none,
    this.available,
    this.deletion,
    this.message = '',
    this.isAsking = false,
    this.error = '',
  });

  final CopyStatus copy;

  /// The copy itself, when there is one.
  final ExportCopy? available;

  /// Null unless this account has asked to be deleted.
  final DeletionRequest? deletion;

  /// The server's own sentence, when it had one.
  final String message;

  /// Whether a request is in flight. One flag, because the two buttons
  /// are never pressed at once and a screen with two spinners on it is a
  /// screen nobody can read.
  final bool isAsking;

  final String error;

  bool get isLeaving => deletion != null;

  DataRights copyWith({
    CopyStatus? copy,
    ExportCopy? available,
    DeletionRequest? deletion,
    bool clearDeletion = false,
    String? message,
    bool? isAsking,
    String? error,
  }) => DataRights(
    copy: copy ?? this.copy,
    available: available ?? this.available,
    deletion: clearDeletion ? null : (deletion ?? this.deletion),
    message: message ?? this.message,
    isAsking: isAsking ?? this.isAsking,
    error: error ?? this.error,
  );
}

/// Asking for a copy of everything, and asking to leave.
///
/// ## Why one controller for both
///
/// They are one screen and one question — *what happens to my data* —
/// and the two answers are read from the same payload: `GET /account/`
/// carries the pending deletion, and the export is two requests beside
/// it. Splitting them would mean two providers reading one endpoint.
///
/// ## It polls, like the transcript and the minutes do
///
/// Building a copy is a job, so the honest answer to *is it ready* is
/// *not yet, ask again*. Every five seconds while the server says
/// `account.export.pending`, and the timer is cancelled the moment it
/// says anything else — including when the screen goes away.
class DataRightsController extends Notifier<DataRights> {
  Timer? _poll;

  /// How often to ask while a copy is being built.
  static const Duration pollEvery = Duration(seconds: 5);

  @override
  DataRights build() {
    ref.onDispose(() => _poll?.cancel());
    return const DataRights();
  }

  /// Read both answers. Called when the screen opens.
  Future<void> load() async {
    state = state.copyWith(copy: CopyStatus.loading, error: '');

    final repository = ref.read(accountRepositoryProvider);

    DeletionRequest? leaving;
    try {
      leaving = await repository.deletion();
    } on Object {
      // A profile that cannot be read is not this screen's story to
      // tell: the rest of the app says so loudly enough, and a deletion
      // banner that appeared on a failed request would be a lie.
      leaving = null;
    }

    await _readCopy(deletion: leaving, clearDeletion: leaving == null);
  }

  Future<void> askForCopy() async {
    if (state.isAsking) return;
    state = state.copyWith(isAsking: true, error: '');

    try {
      await ref.read(accountRepositoryProvider).requestExport();
    } on AccountUnavailable catch (refused) {
      state = state.copyWith(isAsking: false, error: refused.message);
      return;
    } on Object {
      state = state.copyWith(isAsking: false, error: '');
      return;
    }

    state = state.copyWith(isAsking: false);
    await _readCopy();
  }

  /// Ask again, now. What the *Try again* on a failed copy does.
  Future<void> refresh() => _readCopy();

  Future<void> _readCopy({
    DeletionRequest? deletion,
    bool clearDeletion = false,
  }) async {
    final repository = ref.read(accountRepositoryProvider);

    try {
      final found = await repository.export();
      _poll?.cancel();
      state = state.copyWith(
        copy: CopyStatus.ready,
        available: found,
        deletion: deletion,
        clearDeletion: clearDeletion,
        message: '',
      );
      return;
    } on AccountUnavailable catch (refused) {
      if (AccountCode.meansWaiting(refused.code)) {
        state = state.copyWith(
          copy: CopyStatus.working,
          message: refused.message,
          deletion: deletion,
          clearDeletion: clearDeletion,
        );
        _poll?.cancel();
        _poll = Timer(pollEvery, _readCopy);
        return;
      }

      _poll?.cancel();
      state = state.copyWith(
        copy: AccountCode.meansNothingYet(refused.code)
            ? CopyStatus.none
            : CopyStatus.failed,
        message: refused.message,
        deletion: deletion,
        clearDeletion: clearDeletion,
      );
    } on Object {
      _poll?.cancel();
      state = state.copyWith(
        copy: CopyStatus.failed,
        deletion: deletion,
        clearDeletion: clearDeletion,
      );
    }
  }

  /// Ask to be deleted. Nothing is destroyed by this.
  Future<bool> askToLeave() async {
    if (state.isAsking) return false;
    state = state.copyWith(isAsking: true, error: '');

    try {
      final asked = await ref
          .read(accountRepositoryProvider)
          .requestDeletion();
      state = state.copyWith(isAsking: false, deletion: asked);
      return true;
    } on AccountUnavailable catch (refused) {
      state = state.copyWith(isAsking: false, error: refused.message);
      return false;
    } on Object {
      state = state.copyWith(isAsking: false);
      return false;
    }
  }

  /// Take it back.
  Future<bool> stay() async {
    if (state.isAsking) return false;
    state = state.copyWith(isAsking: true, error: '');

    try {
      await ref.read(accountRepositoryProvider).cancelDeletion();
      state = state.copyWith(isAsking: false, clearDeletion: true);
      return true;
    } on AccountUnavailable catch (refused) {
      state = state.copyWith(isAsking: false, error: refused.message);
      return false;
    } on Object {
      state = state.copyWith(isAsking: false);
      return false;
    }
  }
}

final dataRightsProvider =
    NotifierProvider<DataRightsController, DataRights>(
      DataRightsController.new,
    );
