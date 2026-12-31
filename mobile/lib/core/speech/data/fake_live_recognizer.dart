import 'dart:async';
import 'dart:typed_data';

import '../domain/live_recognition.dart';
import '../domain/voice_language_support.dart';

/// A recogniser that reaches no microphone.
///
/// What a widget test gets, and what a review build with no backend gets.
/// `test/core/seam_coverage_test.dart` fails the build if a harness boots
/// the app without it — a recogniser left unfaked opens the microphone,
/// which is the one thing a test must never do.
///
/// It plays the shape the real engine produces rather than a tidy
/// version of it: a few provisional guesses that grow, then a settled
/// line, then the next utterance. A fake that emitted only final results
/// would make every screen look correct while the duplicate-suppression
/// this feature turns on went untested.
class FakeLiveRecognizer implements LiveRecognizer {
  FakeLiveRecognizer({
    this.capability = const RecognitionCapability(
      isOnDevice: true,
      platformVersion: 34,
      languages: LanguageSupport({
        VoiceLanguage.english,
        VoiceLanguage.swahili,
      }),
    ),
    List<String>? script,
    this.gap = const Duration(milliseconds: 60),
    this.endsSessionBetweenLines = false,
    this.wantsAudio = false,
  }) : script = script ?? _bilingual;

  /// What [needsAudio] answers.
  final bool wantsAudio;

  /// What [probe] answers. A test wanting the refused states passes one
  /// of the blocked constructors.
  final RecognitionCapability capability;

  /// The utterances to play, in order.
  final List<String> script;

  /// How long between events. Short, because a widget test pumps.
  final Duration gap;

  /// Whether to announce a restart between utterances.
  ///
  /// Off by default — the ordinary case is a session that settles what it
  /// heard. A test proving words survive a timeout turns it on, which is
  /// the only way to reach [RecognitionEvent.sessionEnded] without a
  /// real engine.
  final bool endsSessionBetweenLines;

  /// A sentence of each, because the launch market speaks both and a
  /// fake that only ever said one would hide every layout that has to
  /// hold the other.
  static const List<String> _bilingual = [
    'Habari ya asubuhi, tuanze mkutano',
    'The budget rises by ten per cent',
    'Juma atapeleka maombi wiki ijayo',
  ];

  final StreamController<RecognitionEvent> _events =
      StreamController<RecognitionEvent>.broadcast();

  RecognitionPhase _phase = RecognitionPhase.idle;
  Timer? _ticking;
  int _line = 0;
  int _word = 0;

  @override
  Stream<RecognitionEvent> get events => _events.stream;

  @override
  RecognitionPhase get phase => _phase;

  @override
  Future<RecognitionCapability> probe({required VoiceLanguage language}) async {
    _phase = switch (capability.blocker) {
      RecognitionBlocker.none => RecognitionPhase.idle,
      RecognitionBlocker.permissionDenied ||
      RecognitionBlocker.permissionPermanentlyDenied => RecognitionPhase.blocked,
      _ => RecognitionPhase.unavailable,
    };
    return capability;
  }

  /// Configurable, so a harness standing in for the embedded engine can
  /// say it needs feeding and one standing in for the platform's cannot.
  @override
  bool get needsAudio => wantsAudio;

  @override
  Future<void> start({
    required VoiceLanguage language,
    Stream<Uint8List>? audio,
  }) async {
    if (_phase.isLive) return;
    _phase = RecognitionPhase.listening;
    _schedule();
  }

  @override
  Future<void> pause() async {
    if (_phase != RecognitionPhase.listening) return;
    _ticking?.cancel();
    _phase = RecognitionPhase.paused;
  }

  @override
  Future<void> resume() async {
    if (_phase != RecognitionPhase.paused) return;
    _phase = RecognitionPhase.listening;
    _schedule();
  }

  @override
  Future<void> stop() async {
    _ticking?.cancel();
    _phase = RecognitionPhase.completed;
  }

  @override
  Future<void> dispose() async {
    _ticking?.cancel();
    _phase = RecognitionPhase.idle;
    if (!_events.isClosed) await _events.close();
  }

  void _schedule() {
    _ticking?.cancel();
    _ticking = Timer(gap, _tick);
  }

  /// One event: either a longer guess at the current line, or the line
  /// settled and a move to the next.
  void _tick() {
    if (_phase != RecognitionPhase.listening || _events.isClosed) return;
    if (_line >= script.length) return;

    final words = script[_line].split(' ');
    _word++;

    if (_word <= words.length) {
      _events.add(
        RecognitionEvent(
          text: words.take(_word).join(' '),
          isFinal: false,
        ),
      );
      _schedule();
      return;
    }

    if (endsSessionBetweenLines) {
      // The session timed out holding its last guess, which is the state
      // that loses words unless somebody is told about it.
      _events.add(const RecognitionEvent.sessionEnded());
    } else {
      _events.add(RecognitionEvent(text: script[_line], isFinal: true));
    }

    _line++;
    _word = 0;
    if (_line < script.length) _schedule();
  }
}
