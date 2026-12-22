import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/config/api_config.dart';
import '../../../../core/l10n/locale_providers.dart';
import '../../../../core/storage/credential_store.dart';
import '../../../../core/time/clock.dart';
import '../../data/api_meetings_repository.dart';
import '../../data/audio_vault.dart';
import '../../data/fake_audio_vault.dart';
import '../../data/device_audio_player.dart';
import '../../data/device_audio_recorder.dart';
import '../../data/fake_audio_player.dart';
import '../../data/fake_audio_recorder.dart';
import '../../data/mock_meetings_repository.dart';
import '../../domain/audio_player.dart';
import '../../data/device_transcription_stream.dart';
import '../../data/fake_transcription_stream.dart';
import '../../domain/transcription_stream.dart';
import '../../domain/audio_recorder.dart';
import '../../domain/audio_vault.dart';
import '../../domain/language_hint.dart';
import '../../domain/meetings_repository.dart';
import '../../domain/minutes.dart';
import '../../domain/recording.dart';
import '../../../../core/review/broken_reads.dart';

/// Swaps the microphone out, the same way `DOCUMENT_PICKER` does the
/// camera and `SPEECH_PROVIDER` the recogniser.
///
/// ```
/// flutter run --dart-define=AUDIO_RECORDER=fake
/// ```
///
/// A mock build uses the **real** microphone, because recording is the
/// thing this module is for and a reviewer needs to see it work on a
/// phone. The fake is for tests and for a desktop build with no
/// microphone to open.
const String kAudioRecorder = String.fromEnvironment('AUDIO_RECORDER');

/// Swaps the player out, the same way `AUDIO_RECORDER` does the
/// microphone.
///
/// ```
/// flutter run --dart-define=AUDIO_PLAYER=fake
/// ```
///
/// A **mock build uses the fake**, which is the opposite of the
/// recorder's default and for a reason: a mock build has no server, so
/// the signed link a mock repository hands back names nothing. The
/// recorder is the thing Module C is *for* and a reviewer needs to see it
/// work; playback needs audio that exists.
const String kAudioPlayer = String.fromEnvironment('AUDIO_PLAYER');

/// Which live transcription socket to use.
///
/// Release 2 Phase N. `fake` replays a canned bilingual meeting and needs
/// no network; the absence of the define selects the real socket, which
/// is why `test/core/device_seams.dart` has to override it — a widget
/// test must never open one.
///
/// Also fake **whenever there is no backend**, like the player: without
/// an API there is nothing to mint a key, so a real socket would have
/// nothing to connect with.
const String kTranscriptionStream = String.fromEnvironment(
  'TRANSCRIPTION_STREAM',
);

/// Which awkward state a mock build is playing.
class MockMeetingsScenarioController extends Notifier<MockMeetingsScenario> {
  @override
  MockMeetingsScenario build() => MockMeetingsScenario.normal;

  void select(MockMeetingsScenario scenario) {
    state = scenario;

    // Handed to the instance rather than rebuilding it: the mock holds
    // the seeded meetings and their transcripts, and switching to "out of
    // allowance" must not throw away what is being looked at.
    final repository = ref.read(meetingsRepositoryProvider);
    if (repository is MockMeetingsRepository) repository.scenario = scenario;
  }
}

final mockMeetingsScenarioProvider =
    NotifierProvider<MockMeetingsScenarioController, MockMeetingsScenario>(
      MockMeetingsScenarioController.new,
    );

/// Where meetings come from: the server, or the mock that plays it.
final meetingsRepositoryProvider = Provider<MeetingsRepository>((ref) {
  final client = ref.watch(apiClientProvider);
  if (client != null) return ApiMeetingsRepository(client: client);

  return MockMeetingsRepository(
    now: ref.watch(clockProvider),
    strings: ref.watch(appStringsProvider),
    // Review controls' one switch (Stage 23, risk R72). `read` in a
    // closure rather than `watch`: the answer is wanted when a read
    // happens, and watching it here would rebuild the repository and
    // lose the seeded data somebody is looking at.
    readsFail: () => ref.read(brokenReadsProvider)
  );
});

/// The microphone.
final audioRecorderProvider = Provider<AudioRecorder>((ref) {
  final recorder = kAudioRecorder == 'fake'
      ? FakeAudioRecorder()
      : DeviceAudioRecorder();

  // Released when the provider goes, so the platform's hold on the
  // microphone does not outlive the app's interest in it.
  ref.onDispose(recorder.dispose);
  return recorder;
});

/// Swaps the vault out, the same way `AUDIO_RECORDER` does the
/// microphone.
///
/// ```
/// flutter run --dart-define=AUDIO_VAULT=fake
/// ```
///
/// A **mock build uses the fake**, which is the player's default rather
/// than the recorder's and for the same shape of reason: a build with no
/// server never finishes an upload, so a mock build that sealed real
/// audio to the disk would accumulate meetings nothing will ever come and
/// collect.
const String kAudioVault = String.fromEnvironment('AUDIO_VAULT');

/// Where a meeting's audio waits for the network, sealed.
///
/// Release 2 Phase P, §7. One for the whole app rather than one per
/// screen: the queue outlives every screen that could own it.
final audioVaultProvider = Provider<AudioVault>((ref) {
  if (kAudioVault == 'fake' || !ApiConfig.fromEnvironment.isConfigured) {
    return FakeAudioVault();
  }
  return DeviceAudioVault(keys: ref.watch(credentialStoreProvider));
});

/// Builds a live transcription socket.
///
/// A **factory**, not an instance, and that is a correction rather than a
/// preference. The first version was `Provider.autoDispose` handing out
/// one stream, and `LiveTranscriptionController` took it with
/// `ref.read` — which creates no dependency, so the provider had **no
/// listeners** and Riverpod disposed it on the next microtask, running
/// `ref.onDispose(stream.close)` and closing the socket the controller
/// had just opened.
///
/// The screen still reached `listening`, because every await had
/// succeeded; the words simply never arrived. Found by running the app on
/// an emulator, not by a test — see `docs/RELEASE_2_PHASE_N.md`.
///
/// So the lifetime has **one owner** now. The controller opens a stream
/// per session and closes it in `_abandon`, in `close`, and in its own
/// `onDispose`; this provider only knows how to build one. A factory also
/// gives a **fresh** stream per meeting, which the old shape could not:
/// a closed socket cannot be reopened, so the second live meeting in a
/// session would have failed even if the first had worked.
final transcriptionStreamProvider = Provider<TranscriptionStream Function()>((
  ref,
) {
  // Read once, outside the closure: the scenario chosen in Review
  // controls applies to the session being started, and a closure that
  // re-read it would pick up a change made mid-meeting.
  final scenario = switch (ref.watch(mockMeetingsScenarioProvider)) {
    MockMeetingsScenario.liveUnavailable => LiveScenario.refuses,
    _ => LiveScenario.speaks,
  };

  return () =>
      kTranscriptionStream == 'fake' ||
          !ApiConfig.fromEnvironment.isConfigured
      ? FakeTranscriptionStream(scenario: scenario)
      : DeviceTranscriptionStream();
});

/// The player.
///
/// One per screen that listens, which is what `autoDispose` gives: two
/// recordings cannot play over each other, and leaving the screen stops
/// the sound rather than leaving a meeting playing to an empty room.
final audioPlayerProvider = Provider.autoDispose<AudioPlayer>((ref) {
  final player =
      kAudioPlayer == 'fake' || !ApiConfig.fromEnvironment.isConfigured
      ? FakeAudioPlayer()
      : DeviceAudioPlayer();

  // Released when the provider goes, so the platform's player does not
  // outlive the screen that opened it.
  ref.onDispose(player.dispose);
  return player;
});

/// Every recording the account has, newest meeting first.
/// What a list is narrowed to.
///
/// Release 2 Phase P, §3. A value rather than three fields on the
/// controller, so the screen can draw *what is on* without reaching into
/// it, and so clearing a filter is one assignment rather than three.
class MeetingFilter {
  const MeetingFilter({this.status, this.after, this.before});

  static const MeetingFilter none = MeetingFilter();

  /// The derived status a row shows, which is the one somebody means.
  final MeetingStatus? status;

  /// Whole days, both inclusive.
  final DateTime? after;
  final DateTime? before;

  bool get isOn => status != null || after != null || before != null;

  /// How many things are narrowed, for the badge on the filter button.
  int get count =>
      (status == null ? 0 : 1) + (after == null && before == null ? 0 : 1);

  MeetingFilter copyWith({
    MeetingStatus? status,
    DateTime? after,
    DateTime? before,
    bool clearStatus = false,
    bool clearDates = false,
  }) => MeetingFilter(
    status: clearStatus ? null : (status ?? this.status),
    after: clearDates ? null : (after ?? this.after),
    before: clearDates ? null : (before ?? this.before),
  );
}

class RecordingListController extends AsyncNotifier<RecordingPage> {
  String _search = '';
  TranscriptionState? _state;
  MeetingFilter _filter = MeetingFilter.none;

  String get search => _search;

  TranscriptionState? get stateFilter => _state;

  MeetingFilter get filter => _filter;

  @override
  Future<RecordingPage> build() => _load();

  Future<RecordingPage> _load() => ref
      .read(meetingsRepositoryProvider)
      .recordings(
        search: _search,
        state: _state,
        status: _filter.status,
        startedAfter: _filter.after,
        startedBefore: _filter.before,
      );

  /// Narrow the list, or widen it. Release 2 Phase P, §3.
  Future<void> narrow(MeetingFilter filter) async {
    _filter = filter;
    await refresh();
  }

  Future<void> refresh() async {
    // Not `copyWithPrevious`, which is internal to Riverpod. The list
    // keeps its rows on screen while refreshing because `AsyncValue`
    // already exposes the previous value through `state.value` — and a
    // refresh that blanked the screen would be worse than one that
    // looked still for a moment.
    final page = await AsyncValue.guard(_load);

    // **Release 2 Phase P.** The upload queue refreshes this list when a
    // meeting lands, and the queue outlives the screen that started it —
    // so a refresh can be in flight when this provider is disposed, and
    // Riverpod throws on `state` after that. Nobody is listening by then;
    // the read has already happened and its answer is simply dropped.
    if (!ref.mounted) return;
    state = page;
  }

  Future<void> find(String words) async {
    _search = words;
    await refresh();
  }

  Future<void> only(TranscriptionState? which) async {
    _state = which;
    await refresh();
  }

  /// One more page, appended.
  Future<void> more() async {
    final held = state.value;
    if (held == null || !held.hasMore) return;

    final next = await ref
        .read(meetingsRepositoryProvider)
        .recordings(
          search: _search,
          state: _state,
          status: _filter.status,
          startedAfter: _filter.after,
          startedBefore: _filter.before,
          offset: held.nextOffset!,
        );

    state = AsyncValue.data(
      RecordingPage(
        recordings: [...held.recordings, ...next.recordings],
        count: next.count,
        total: next.total,
        nextOffset: next.nextOffset,
      ),
    );
  }

  Future<void> remove(String id) async {
    await ref.read(meetingsRepositoryProvider).delete(id);
    await refresh();
  }
}

final recordingListProvider =
    AsyncNotifierProvider<RecordingListController, RecordingPage>(
      RecordingListController.new,
    );

/// What the account's meetings add up to.
///
/// Release 2 Phase P, §3. Separate state from the list deliberately:
/// these four figures do not move when somebody narrows the list, and a
/// provider that recomputed them alongside it would make them look as
/// though they did.
///
/// **`autoDispose`, and that is what keeps them true.** Nine places in
/// this feature refresh the recordings list — a recording saved, deleted,
/// archived, transcribed, uploaded — and adding a stats refresh beside
/// each would be nine chances to forget the tenth. The figures are read on
/// one screen, so they are re-read when that screen is opened: leaving
/// disposes this, and coming back asks again. Recording a meeting and
/// returning to the list shows four instead of three without anybody
/// having wired an event to it.
class MeetingStatsController extends AsyncNotifier<MeetingStats> {
  @override
  Future<MeetingStats> build() =>
      ref.read(meetingsRepositoryProvider).stats();

  Future<void> refresh() async {
    final counted = await AsyncValue.guard(
      () => ref.read(meetingsRepositoryProvider).stats(),
    );
    if (!ref.mounted) return;
    state = counted;
  }
}

final meetingStatsProvider =
    AsyncNotifierProvider.autoDispose<MeetingStatsController, MeetingStats>(
      MeetingStatsController.new,
    );

/// One recording, by id.
///
/// A plain `Notifier` opened by the screen rather than a family, because
/// Riverpod 3 has no `FamilyNotifier` — the same shape the note editor
/// settled on in Stage 7 (decision **D139**).
class RecordingController extends AsyncNotifier<Recording?> {
  String? _id;

  @override
  Future<Recording?> build() async => null;

  /// Idempotent for the same id, so a rebuild does not refetch.
  Future<void> open(String id) async {
    if (_id == id && state.hasValue && state.value != null) return;
    _id = id;
    state = const AsyncValue<Recording?>.loading();
    state = await AsyncValue.guard(
      () => ref.read(meetingsRepositoryProvider).recording(id),
    );
  }

  Future<void> refresh() async {
    final id = _id;
    if (id == null) return;
    state = await AsyncValue.guard(
      () => ref.read(meetingsRepositoryProvider).recording(id),
    );
  }

  Future<void> rename({String? title, LanguageHintChange? hint}) async {
    final id = _id;
    if (id == null) return;

    final changed = await ref
        .read(meetingsRepositoryProvider)
        .rename(id, title: title, hint: hint?.value);

    state = AsyncValue.data(changed);
    ref.read(recordingListProvider.notifier).refresh();
  }

  /// Ask for a transcription, and keep the row in step with the answer.
  ///
  /// Returns the refusal, or null when it was asked for. A screen needs
  /// the sentence *and* the code: the first to show, the second to decide
  /// whether to offer trying again.
  Future<MeetingsUnavailable?> transcribe() async {
    final id = _id;
    if (id == null) return null;

    try {
      final changed = await ref
          .read(meetingsRepositoryProvider)
          .transcribe(id);
      state = AsyncValue.data(changed);
      ref.read(recordingListProvider.notifier).refresh();
      return null;
    } on MeetingsUnavailable catch (refused) {
      // The row may have moved even though the request refused — a failed
      // transcription leaves the state at `failed` — so it is re-read
      // rather than assumed.
      await refresh();
      return refused;
    }
  }
}

final recordingProvider =
    AsyncNotifierProvider<RecordingController, Recording?>(
      RecordingController.new,
    );

/// A nullable language hint that can tell *not given* from *null*.
///
/// `rename` takes two optional changes and has to know which were asked
/// for; a bare `LanguageHint?` cannot say *change it to nothing*, which is
/// not a thing a hint can be anyway. One wrapper beats two booleans.
class LanguageHintChange {
  const LanguageHintChange(this.value);

  final LanguageHint value;
}

/// How many recordings the account has, for the Organize hub's row.
final recordingCountProvider = Provider<int?>(
  (ref) => switch (ref.watch(recordingListProvider)) {
    AsyncData(:final value) => value.total,
    _ => null,
  },
);

/// The one export the app has in flight, as text.
///
/// A provider rather than a method on a screen so that the share sheet and
/// the *copy* action read the same document — two callers rendering it
/// twice would be two requests for one file.
class ExportController extends AsyncNotifier<String?> {
  @override
  Future<String?> build() async => null;

  Future<String?> render(
    String recordingId, {
    ExportFormat format = ExportFormat.markdown,
    bool withTranscript = false,
  }) async {
    state = const AsyncValue<String?>.loading();
    state = await AsyncValue.guard(
      () => ref.read(meetingsRepositoryProvider).export(
        recordingId,
        format: format,
        withTranscript: withTranscript,
      ),
    );
    return state.value;
  }
}

final exportProvider = AsyncNotifierProvider<ExportController, String?>(
  ExportController.new,
);
