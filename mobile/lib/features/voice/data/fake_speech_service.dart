import 'dart:async';

import '../domain/speech_service.dart';
import '../domain/voice_language.dart';

/// What the next attempt will hear.
///
/// The demo build cycles through these so every state in the flow is
/// reachable from the screen itself — press the microphone four times
/// and you have seen a clean expense, a clean income, a sentence with no
/// amount in it, and a failure. A build where only the happy path can be
/// reached is a build whose error state nobody has looked at.
enum VoiceScenario {
  clearExpense,
  clearIncome,

  /// The case that must never be guessed at.
  missingAmount,

  /// Nothing usable came back.
  failure,

  // --- what somebody says to the two plan screens -------------------
  //
  // Release 2 Phase F2b. Without these, a review build could open the
  // spoken-budget screen and only ever hear a sentence about a
  // transaction — which reads as a budget with no category and makes the
  // one state worth looking at the only one reachable.
  /// A limit on a category, with a month.
  clearBudget,

  /// A limit on everything, standing — which this app cannot keep, so it
  /// is the scenario that reaches the note saying so.
  overallBudget,

  /// A goal with a name, a target and a deadline.
  clearGoal,

  /// A goal that named no deadline, which is not a failure to hear one.
  goalWithoutDeadline,
}

/// A recogniser, for builds and tests that must not open a microphone.
///
/// ## No microphone, no audio, no permission prompt
///
/// This opens nothing and records nothing. It answers with a sentence
/// from a list as though something had listened, which is the whole
/// pretence, and it is kept in one file so it is obvious which builds
/// are pretending.
///
/// It is used in two places: a demo build with no server configured, and
/// the widget tests, where a real recogniser would mean a real
/// microphone on a machine that has none.
///
/// What is *not* pretend is the reading. On a connected build the
/// sentence goes to the server and is really read, so correcting "elfu
/// kumi" to "elfu ishirini" really does change the amount.
class FakeSpeechService implements SpeechService {
  FakeSpeechService({
    VoiceScenario? scenario,
    this.availability = const SpeechAvailability(
      hasRecogniser: true,
      hasPermission: true,
      locales: {
        VoiceLanguage.swahili: 'sw-TZ',
        VoiceLanguage.english: 'en-US',
      },
      isOnDevice: true,
    ),
    this.delay = const Duration(milliseconds: 400),
  }) : _fixed = scenario;

  /// What [prepare] reports. A test wanting the permission-denied screen
  /// passes a blocked one.
  final SpeechAvailability availability;

  /// Long enough that "Listening…" is a state someone actually sees.
  /// Tests pass zero.
  final Duration delay;

  final VoiceScenario? _fixed;

  int _attempt = 0;
  bool _listening = false;

  /// How many times the microphone was opened. A test asserting that a
  /// double tap opens one checks this rather than a screen state, which
  /// cannot tell one from two.
  int listenCount = 0;
  Timer? _timer;
  void Function(SpeechResult)? _onResult;
  void Function(String)? _onError;
  VoiceLanguage _language = VoiceLanguage.automatic;

  @override
  bool get isListening => _listening;

  /// What the next attempt will produce. Exposed for tests and for the
  /// demo build's own sanity.
  VoiceScenario get nextScenario =>
      _fixed ?? VoiceScenario.values[_attempt % VoiceScenario.values.length];

  @override
  Future<SpeechAvailability> prepare({required VoiceLanguage language}) async =>
      availability;

  @override
  Future<void> listen({
    required VoiceLanguage language,
    required void Function(SpeechResult result) onResult,
    required void Function(String message) onError,
  }) async {
    _listening = true;
    listenCount++;
    _language = language;
    _onResult = onResult;
    _onError = onError;

    final scenario = nextScenario;
    if (scenario == VoiceScenario.failure) return;

    final sentence = _sentenceFor(scenario, language, _attempt);
    final words = sentence.split(' ');

    // Delivered a few words at a time, the way a real recogniser
    // revises what it thinks it heard — so the partial-results path is
    // exercised rather than only the final one.
    //
    // With no delay there is nothing to spread out, and delivering the
    // whole sentence the instant the microphone opens would mean a
    // two-tap recording had somehow "heard" a sentence nobody said.
    // Nothing arrives until [stop].
    if (delay == Duration.zero) return;

    var spoken = 0;
    _timer = Timer.periodic(delay, (timer) {
      spoken = (spoken + 2).clamp(0, words.length);
      onResult(
        SpeechResult(text: words.take(spoken).join(' '), isFinal: false),
      );
      if (spoken >= words.length) timer.cancel();
    });
  }

  @override
  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    if (!_listening) return;
    _listening = false;

    final scenario = nextScenario;
    final attempt = _attempt;
    _attempt++;

    if (scenario == VoiceScenario.failure) {
      _onError?.call(
        "We couldn't make out what was said. Try again somewhere quieter, "
        'or type it instead.',
      );
      return;
    }

    _onResult?.call(
      SpeechResult(
        text: _sentenceFor(scenario, _language, attempt),
        isFinal: true,
        language: _language.isAutomatic ? _languageOf(attempt) : _language,
      ),
    );
  }

  @override
  Future<void> cancel() async {
    _timer?.cancel();
    _timer = null;
    _listening = false;
    _onResult = null;
    _onError = null;
  }

  /// The sentences this "hears".
  ///
  /// Written the way people actually speak in the launch market, mixing
  /// English nouns into Kiswahili where that is what happens, so the
  /// reader is exercised on realistic input rather than on textbook
  /// sentences.
  String _sentenceFor(
    VoiceScenario scenario,
    VoiceLanguage language,
    int attempt,
  ) {
    final swahili = switch (language) {
      VoiceLanguage.swahili => true,
      VoiceLanguage.english => false,
      // Alternating, so a user on Automatic sees both get handled.
      VoiceLanguage.automatic => attempt.isEven,
    };

    return switch ((scenario, swahili)) {
      (VoiceScenario.clearExpense, true) =>
        'Nimetumia shilingi elfu kumi kwa chakula',
      (VoiceScenario.clearExpense, false) =>
        'I spent ten thousand shillings on food',
      (VoiceScenario.clearIncome, true) => 'Nimepokea mshahara wa milioni moja',
      (VoiceScenario.clearIncome, false) =>
        'I received one million shillings as salary',
      (VoiceScenario.missingAmount, true) => 'Nimelipia umeme leo',
      (VoiceScenario.missingAmount, false) => 'I paid for electricity today',
      (VoiceScenario.clearBudget, true) =>
        'Bajeti ya chakula laki tatu mwezi huu',
      (VoiceScenario.clearBudget, false) =>
        'Budget 300,000 for food this month',
      (VoiceScenario.overallBudget, true) =>
        'Bajeti ya jumla ya milioni mbili kwa mwezi',
      (VoiceScenario.overallBudget, false) =>
        'My total monthly budget is 2 million',
      (VoiceScenario.clearGoal, true) =>
        'Nataka kuweka akiba milioni mbili kwa ajili ya gari '
            'ndani ya mwaka mmoja',
      (VoiceScenario.clearGoal, false) =>
        'Save two million for a car within 12 months',
      (VoiceScenario.goalWithoutDeadline, true) =>
        'Lengo la laki tano kwa ajili ya dharura',
      (VoiceScenario.goalWithoutDeadline, false) =>
        'I want to save 500,000 for an emergency fund',
      (VoiceScenario.failure, _) => '',
    };
  }

  VoiceLanguage _languageOf(int attempt) =>
      attempt.isEven ? VoiceLanguage.swahili : VoiceLanguage.english;
}
