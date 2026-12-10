import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/l10n/locale_providers.dart';
import '../../../../core/time/clock.dart';
import '../../data/api_account_repository.dart';
import '../../data/mock_account_repository.dart';
import '../../domain/data_rights.dart';
import '../../../../core/review/broken_reads.dart';

/// Where the account's own rights come from: the server, or the mock.
final accountRightsRepositoryProvider = Provider<AccountRightsRepository>((
  ref,
) {
  final client = ref.watch(apiClientProvider);
  if (client != null) return ApiAccountRightsRepository(client: client);

  return MockAccountRightsRepository(
    now: ref.watch(clockProvider),
    strings: ref.watch(appStringsProvider),
    // Review controls' one switch (Stage 23, risk R72). `read` in a
    // closure rather than `watch`: the answer is wanted when a read
    // happens, and watching it here would rebuild the repository and
    // lose the seeded data somebody is looking at.
    readsFail: () => ref.read(brokenReadsProvider)
  );
});

/// Which awkward state a mock build is playing.
class MockAccountScenarioController extends Notifier<MockAccountScenario> {
  @override
  MockAccountScenario build() => MockAccountScenario.normal;

  void select(MockAccountScenario scenario) {
    state = scenario;
    final repository = ref.read(accountRightsRepositoryProvider);
    if (repository is MockAccountRightsRepository) {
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

    final repository = ref.read(accountRightsRepositoryProvider);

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
      await ref.read(accountRightsRepositoryProvider).requestExport();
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
    final repository = ref.read(accountRightsRepositoryProvider);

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
          .read(accountRightsRepositoryProvider)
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
      await ref.read(accountRightsRepositoryProvider).cancelDeletion();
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
