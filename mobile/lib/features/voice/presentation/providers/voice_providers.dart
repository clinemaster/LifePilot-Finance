import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/time/clock.dart';
import '../../../budgets/domain/budget_draft.dart';
import '../../../savings/domain/goal_draft.dart';
import '../../../transactions/domain/transaction_draft.dart';
import '../../data/api_speech_repository.dart';
import '../../data/api_voice_repository.dart';
import '../../data/device_speech_service.dart';
import '../../data/fake_speech_service.dart';
import '../../data/mock_speech_repository.dart';
import '../../data/mock_voice_repository.dart';
import '../../domain/speech_repository.dart';
import '../../domain/speech_session.dart';
import '../../domain/speech_service.dart';
import '../../domain/spoken_draft.dart';
import '../../domain/spoken_plan.dart';
import '../../domain/voice_extraction.dart';
import '../../domain/voice_language.dart';
import '../../domain/voice_repository.dart';
import '../../domain/voice_session.dart';
import '../../../../core/l10n/locale_providers.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/platform/forget.dart';
import '../../../../core/review/broken_reads.dart';
import '../../../settings/presentation/providers/settings_providers.dart';
import '../../../../core/money/money.dart';
import '../../../onboarding/presentation/providers/onboarding_providers.dart';

/// Whether this build drives a real microphone.
///
/// `--dart-define=SPEECH_PROVIDER=mock` substitutes [FakeSpeechService],
/// which opens nothing. It exists for one reason: an emulator's
/// microphone hears the machine it runs on, so a silent CI box or a
/// review build cannot produce a spoken sentence, and the screens after
/// the microphone would be unreachable.
///
/// Everything downstream stays real on such a build — the sentence is
/// still read by the server and a confirmed transaction is still an
/// ordinary one. Only the hearing is stood in for, and
/// `docs/VOICE.md` says so. The default is the real recogniser, as the
/// same switch for sign-in does.
const String kSpeechProvider = String.fromEnvironment('SPEECH_PROVIDER');

/// Where speech comes from.
///
/// The phone's own recogniser on a real build. Tests override this with
/// [FakeSpeechService], because a widget test has no microphone and
/// must never ask for one.
final speechServiceProvider = Provider<SpeechService>((ref) {
  final SpeechService service = kSpeechProvider == 'mock'
      ? FakeSpeechService()
      : DeviceSpeechService(strings: ref.watch(appStringsProvider));

  // Leaving a screen disposes the controller, but a provider rebuild —
  // a language change, a hot reload — can too, and a microphone left
  // open by one is the worst thing this feature could do.
  ref.onDispose(service.cancel);
  return service;
});

/// Where a transcript gets read.
///
/// With a server configured, in Python, where the rest of the financial
/// engine lives. Without one, the Dart reader the Python one was ported
/// from, so a demo build still does something real.
final voiceRepositoryProvider = Provider<VoiceRepository>((ref) {
  final client = ref.watch(apiClientProvider);

  if (client != null) {
    return ApiVoiceRepository(
      client: client,
      now: ref.watch(clockProvider),
      // §3. Read through a closure rather than captured, so changing the
      // profile's currency does not have to rebuild the repository.
      currency: () =>
          ref.read(onboardingControllerProvider).draft?.currency.code ??
          Currency.tzs.code,
      strings: ref.watch(appStringsProvider),
    );
  }

  return MockVoiceRepository(now: ref.watch(clockProvider));
});

/// Where the **shared speech engine** is reached.
///
/// Phase 2, and a second repository beside [voiceRepositoryProvider]
/// rather than more methods on it: §5 keeps hearing and interpreting
/// apart, and one repository holding both would be one import away from a
/// `speechToTransaction` nobody could correct in between.
final speechRepositoryProvider = Provider<SpeechRepository>((ref) {
  final client = ref.watch(apiClientProvider);
  if (client != null) {
    return ApiSpeechRepository(
      client: client,
      strings: ref.watch(appStringsProvider),
    );
  }

  return MockSpeechRepository(
    // Review controls' one switch (Stage 23, risk R72). `read` in a
    // closure rather than `watch`, so flipping it does not rebuild the
    // repository and lose the session somebody is in the middle of.
    readsFail: () => ref.read(brokenReadsProvider),
    isConfigured: ref.watch(mockSpeechConfiguredProvider),
  );
});

/// What this server can do about speech, asked once.
///
/// A `FutureProvider` so that twenty fields drawing a microphone cost **one**
/// request: Riverpod caches the answer, and the alternative — each
/// `DictationButton` asking for itself — would be a request per field on
/// every form in the app.
///
/// It is also what makes the button *absent* rather than disabled where the
/// server has no engine. A disabled microphone invites a tap that explains
/// nothing; a field without one is simply a field, and the keyboard is
/// already there.
final speechCapabilityProvider = FutureProvider<SpeechCapability>((ref) {
  return ref.watch(speechRepositoryProvider).capability();
});

/// Whether the mock server is pretending to have an engine configured.
///
/// A review control, like the meetings scenarios beside it: *speaking is
/// not set up on this server* is a real state of a real deployment — the
/// default on the backend is a server with no key — and a build that could
/// not show it would ship a sentence nobody had read.
final mockSpeechConfiguredProvider =
    NotifierProvider<MockSpeechConfigured, bool>(MockSpeechConfigured.new);

class MockSpeechConfigured extends Notifier<bool> {
  @override
  bool build() => true;

  void set(bool configured) => state = configured;
}

/// Which language dictation listens for unless somebody says otherwise.
///
/// §4's application-level preference. Read from the settings store, so it
/// survives a relaunch, and the per-session override in
/// `DictationController.chooseLanguage` starts from it without writing to
/// it — correcting one misheard sentence must not quietly re-aim every
/// future dictation.
final preferredVoiceLanguageProvider =
    NotifierProvider<PreferredVoiceLanguage, VoiceLanguage>(
      PreferredVoiceLanguage.new,
    );

class PreferredVoiceLanguage extends Notifier<VoiceLanguage> {
  @override
  VoiceLanguage build() => ref.read(settingsStoreProvider).readVoiceLanguage();

  Future<void> choose(VoiceLanguage language) async {
    state = language;
    await ref.read(settingsStoreProvider).writeVoiceLanguage(language);
  }
}

/// One attempt at speaking a record.
///
/// ## Why the whole flow is one controller
///
/// Recording, transcribing, correcting and reviewing are four screens'
/// worth of UI and one piece of state. Splitting them would mean handing
/// a half-finished extraction between routes and keeping a microphone
/// alive across them; keeping them together means the back button and
/// Cancel have exactly one thing to undo — and exactly one place that
/// closes the microphone.
///
/// ## And why there is one of it for three kinds of sentence
///
/// Release 2 Phase F added budgets and goals, and everything below is
/// identical for all three: opening the microphone, the one-second
/// silence check, the ticker, re-reading a corrected transcript,
/// refusing to save twice. [readSentence] is the only difference, and it
/// is one line in each subclass.
///
/// The microphone life cycle is the part that must not be written twice.
/// A second copy is a second place one can be left open, which is the
/// worst thing this feature could do — so the duplication that was
/// avoided here is not tidiness.
abstract class SpokenEntryController extends Notifier<VoiceSession> {
  Timer? _ticker;

  @override
  VoiceSession build() {
    // Held, not read inside the callback: Riverpod forbids touching a
    // Ref from a life-cycle hook, and the microphone still has to be
    // closed when this is torn down.
    final speech = ref.read(speechServiceProvider);

    ref.onDispose(() {
      _stopTicker();
      // Navigating away, or the provider being torn down, closes the
      // microphone and throws away what it heard. Nothing is kept and
      // nothing is read.
      forget(speech.cancel(), what: 'stopping dictation');
    });

    return const VoiceSession();
  }

  SpeechService get _speech => ref.read(speechServiceProvider);

  VoiceRepository get repository => ref.read(voiceRepositoryProvider);

  /// Which of the repository's three readings this controller asks for.
  Future<SpokenDraft> readSentence(VoiceTranscript transcript);

  /// Read, not watched: a language change must not rebuild a
  /// controller holding an open microphone.
  AppStrings get _strings => ref.read(appStringsProvider);

  void setLanguage(VoiceLanguage language) {
    if (state.stage.isRecording) return;
    state = state.copyWith(language: language, clearError: true);
  }

  /// Asks for the microphone and opens it.
  ///
  /// The permission request happens here — when the user has tapped the
  /// microphone — and never at launch. A prompt before anyone has asked
  /// for the feature is how people learn to tap Deny by reflex, and the
  /// app is fully usable by typing.
  Future<void> startRecording() async {
    // One microphone at a time. A second tap while listening, or while
    // the first request is still in flight, must not open another.
    if (state.stage.isRecording || state.stage == VoiceStage.preparing) return;

    _stopTicker();
    state = state.copyWith(
      stage: VoiceStage.preparing,
      elapsed: Duration.zero,
      heard: '',
      clearExtraction: true,
      clearError: true,
      blocker: SpeechBlocker.none,
    );

    final SpeechAvailability availability;
    try {
      availability = await _speech.prepare(language: state.language);
    } on Object {
      state = state.copyWith(
        stage: VoiceStage.blocked,
        blocker: SpeechBlocker.noRecogniser,
      );
      return;
    }

    // The user may have left while the dialog was up.
    if (state.stage != VoiceStage.preparing) return;

    if (!availability.isUsable ||
        availability.blocker != SpeechBlocker.none) {
      state = state.copyWith(
        stage: VoiceStage.blocked,
        availability: availability,
        blocker: availability.blocker == SpeechBlocker.none
            ? SpeechBlocker.noRecogniser
            : availability.blocker,
      );
      return;
    }

    state = state.copyWith(
      stage: VoiceStage.recording,
      availability: availability,
    );

    try {
      await _speech.listen(
        language: state.language,
        onResult: _heard,
        onError: _recognitionFailed,
      );
    } on Object {
      state = state.copyWith(
        stage: VoiceStage.error,
        errorMessage: _strings.voiceErrorMicStart,
      );
      return;
    }

    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!state.stage.isRecording) return;
      state = state.copyWith(
        elapsed: state.elapsed + const Duration(seconds: 1),
      );
    });
  }

  /// What the recogniser has heard so far, and finally.
  void _heard(SpeechResult result) {
    if (state.stage != VoiceStage.recording &&
        state.stage != VoiceStage.processing) {
      return;
    }

    state = state.copyWith(
      heard: result.text,
      // With Automatic, the language is the part the recogniser worked
      // out, so the session reports what it decided.
      language: result.language != null && state.language.isAutomatic
          ? state.language
          : state.language,
    );

    if (result.isFinal) unawaited(_read(result));
  }

  void _recognitionFailed(String message) {
    _stopTicker();
    if (state.stage == VoiceStage.review || state.stage == VoiceStage.saving) {
      return;
    }
    state = state.copyWith(stage: VoiceStage.error, errorMessage: message);
  }

  /// Stops listening and reads what was said.
  Future<void> stopRecording() async {
    if (!state.stage.isRecording) return;

    _stopTicker();

    // Opened and closed without speaking. Checked before the recogniser
    // is asked for anything, because one asked about a second of
    // silence will sometimes offer its best guess at it — and a guess
    // at silence is exactly the kind of invention this feature must not
    // make. The audio is thrown away rather than stopped-and-kept.
    if (state.elapsed < const Duration(seconds: 1) &&
        !state.hasHeardSomething) {
      await _speech.cancel();
      state = state.copyWith(
        stage: VoiceStage.error,
        errorMessage: _strings.voiceErrorTooShort,
      );
      return;
    }

    state = state.copyWith(stage: VoiceStage.processing);

    await _speech.stop();

    // A recogniser that delivered a final result on stop has already
    // started the read; one that stopped silently has not, and the
    // words it gave us while listening are all there is.
    if (state.stage != VoiceStage.processing) return;

    if (!state.hasHeardSomething) {
      // The microphone was open long enough, and picked nothing up.
      state = state.copyWith(
        stage: VoiceStage.error,
        errorMessage: _strings.voiceErrorNothingHeard,
      );
      return;
    }

    await _read(SpeechResult(text: state.heard, isFinal: true));
  }

  /// Sends a final transcript to be read.
  Future<void> _read(SpeechResult result) async {
    if (state.stage != VoiceStage.recording &&
        state.stage != VoiceStage.processing) {
      return;
    }

    _stopTicker();
    state = state.copyWith(stage: VoiceStage.processing, heard: result.text);

    final transcript = VoiceTranscript(
      text: result.text,
      language: result.language ?? state.language,
    );

    await _extract(transcript);
  }

  Future<void> _extract(VoiceTranscript transcript) async {
    try {
      final extraction = await readSentence(transcript);

      // Cancelled while we were working: the user has moved on, and
      // dropping a result on them now would be a screen changing under
      // their hands.
      if (state.stage != VoiceStage.processing) return;

      state = state.copyWith(
        stage: VoiceStage.transcribed,
        extraction: extraction,
      );
    } on VoiceFailure catch (failure) {
      if (state.stage != VoiceStage.processing) return;
      state = state.copyWith(
        stage: VoiceStage.error,
        errorMessage: failure.message,
      );
    } catch (error) {
      if (state.stage != VoiceStage.processing) return;
      state = state.copyWith(
        stage: VoiceStage.error,
        errorMessage: _strings.voiceErrorGeneric,
      );
    }
  }

  /// Back to the start, keeping the chosen language.
  ///
  /// Closes the microphone first: a reset while listening must not leave
  /// one open behind a screen that has forgotten about it.
  void reset() {
    _stopTicker();
    forget(_speech.cancel(), what: 'stopping dictation');
    state = VoiceSession(
      language: state.language,
      availability: state.availability,
    );
  }

  /// Abandons the attempt. Nothing is saved, because nothing has been.
  void cancel() => reset();

  /// The user has corrected what we heard.
  ///
  /// Re-reads the corrected sentence rather than keeping the old
  /// extraction: correcting "elfu kumi" to "elfu ishirini" has to change
  /// the amount, or the correction step is decoration.
  Future<void> applyTranscript(String text) async {
    final current = state.extraction;
    if (current == null) return;

    final corrected = current.transcript.copyWith(
      text: text,
      isEdited: text.trim() != current.transcript.text.trim(),
    );

    state = state.copyWith(stage: VoiceStage.processing);
    await _extract(corrected);
  }

  /// Moves from "this is what we heard" to "this is what we understood".
  void review() {
    if (state.extraction == null) return;
    state = state.copyWith(stage: VoiceStage.review);
  }

  /// Back from the review to the transcript, to fix a misheard word.
  void backToTranscript() {
    if (state.extraction == null) return;
    state = state.copyWith(stage: VoiceStage.transcribed);
  }

  /// What is left marked once the user has answered [settled].
  ///
  /// Correcting a field also settles it: the service was unsure, the user
  /// has now said, and continuing to mark it for review would be arguing
  /// with them.
  Set<VoiceField> remaining(SpokenDraft current, Set<VoiceField> settled) =>
      {...current.uncertain}..removeAll(settled);

  /// Marks the attempt as saving, so the button cannot be pressed twice.
  ///
  /// Returns false when a save is already under way, which is what makes
  /// a double tap harmless: the second call does nothing rather than
  /// filing a second transaction.
  bool saving() {
    if (state.stage == VoiceStage.saving) return false;
    state = state.copyWith(stage: VoiceStage.saving, clearError: true);
    return true;
  }

  /// Puts the review back when a save failed.
  void saveFailed(String message) =>
      state = state.copyWith(stage: VoiceStage.review, errorMessage: message);

  void _stopTicker() {
    _ticker?.cancel();
    _ticker = null;
  }
}

/// Speaking a transaction.
class VoiceController extends SpokenEntryController {
  @override
  Future<SpokenDraft> readSentence(VoiceTranscript transcript) =>
      repository.extract(transcript);

  /// A field the user corrected on the review card.
  void updateDraft(
    TransactionDraft draft, {
    Set<VoiceField> settled = const {},
  }) {
    final current = state.extraction;
    if (current is! VoiceExtraction) return;

    state = state.copyWith(
      extraction: current.copyWith(
        draft: draft,
        uncertain: remaining(current, settled),
      ),
    );
  }
}

/// Speaking a budget.
class SpokenBudgetController extends SpokenEntryController {
  @override
  Future<SpokenDraft> readSentence(VoiceTranscript transcript) =>
      repository.extractBudget(transcript);

  void updateDraft(
    BudgetDraft draft, {
    Set<VoiceField> settled = const {},
  }) {
    final current = state.extraction;
    if (current is! SpokenBudget) return;

    state = state.copyWith(
      extraction: current.copyWith(
        draft: draft,
        uncertain: remaining(current, settled),
      ),
    );
  }
}

/// Speaking a savings goal.
class SpokenGoalController extends SpokenEntryController {
  @override
  Future<SpokenDraft> readSentence(VoiceTranscript transcript) =>
      repository.extractGoal(transcript);

  void updateDraft(GoalDraft draft, {Set<VoiceField> settled = const {}}) {
    final current = state.extraction;
    if (current is! SpokenGoal) return;

    state = state.copyWith(
      extraction: current.copyWith(
        draft: draft,
        uncertain: remaining(current, settled),
      ),
    );
  }
}

/// A controller each, never one shared.
///
/// Three providers rather than a family keyed on the kind, because the
/// state they hold is a microphone and a half-finished record: one
/// instance serving two screens would carry a spoken budget into the goal
/// screen the moment somebody backed out of one and into the other.
final voiceControllerProvider = NotifierProvider<VoiceController, VoiceSession>(
  VoiceController.new,
);

final spokenBudgetControllerProvider =
    NotifierProvider<SpokenBudgetController, VoiceSession>(
      SpokenBudgetController.new,
    );

final spokenGoalControllerProvider =
    NotifierProvider<SpokenGoalController, VoiceSession>(
      SpokenGoalController.new,
    );
