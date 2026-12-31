import '../../../core/mock/mock_delay.dart';
import '../domain/interpreted.dart';
import '../domain/spoken_plan.dart';
import '../domain/voice_extraction.dart';
import '../domain/voice_repository.dart';
import 'transcript_reader.dart';

/// Reading a transcript on the device, for a build with no server.
///
/// ## The same reader, one language behind
///
/// On a connected build the sentence is read in Python by
/// `lifepilot.voice`, which is where the engine lives. This is
/// [TranscriptReader], the Dart version it was ported from: fewer words,
/// no currency handling, and no written dates, but the same shape of
/// answer. It exists so a demo build with no backend still does
/// something real rather than showing canned results.
///
/// `test/transactions/architecture_test.dart` keeps the arithmetic that
/// makes this possible confined to the one file that is allowed it.
///
/// ## Three readings, because a review build has to reach all three
///
/// Release 2 Phase F. Without these, the two new screens would be
/// permanently empty in the build this project is reviewed in — which is
/// exactly risk R48, and the reason `test/core/mock_coverage_test.dart`
/// exists.
class MockVoiceRepository implements VoiceRepository {
  MockVoiceRepository({
    required this.now,
    this.delay = MockDelay.think,
  });

  final DateTime Function() now;

  /// Long enough that "Understanding your transaction…" is a state the
  /// user actually sees. Tests pass zero.
  final Duration delay;

  @override
  Future<VoiceExtraction> extract(VoiceTranscript transcript) async {
    await _pause(transcript);
    return TranscriptReader.read(transcript, now());
  }

  @override
  Future<SpokenBudget> extractBudget(VoiceTranscript transcript) async {
    await _pause(transcript);
    return TranscriptReader.readBudget(transcript, now());
  }

  @override
  Future<SpokenGoal> extractGoal(VoiceTranscript transcript) async {
    await _pause(transcript);
    return TranscriptReader.readGoal(transcript, now());
  }

  /// The wait and the one refusal, which are the same for all three.
  Future<void> _pause(VoiceTranscript transcript) async {
    await Future<void>.delayed(delay);

    if (transcript.isEmpty) {
      throw const VoiceFailure(
        "We didn't catch anything. Try again, or type it instead.",
      );
    }
  }

  @override
  Future<Interpreted> interpret(VoiceTranscript transcript) async {
    // The Dart reader the Python one was ported from decides the intent the
    // same way the server does, so a build with no backend routes a spoken
    // sentence to the same screen a real one would. What it cannot do is
    // read a note's title out of a sentence — `spoken_notes.py` has no Dart
    // twin — so a note comes back titled with what was said, which is the
    // reading the server falls back to for a sentence it cannot shorten.
    final said = transcript.text.trim();
    final intent = _intentOf(said);

    return switch (intent) {
      SpokenIntent.transaction => Interpreted(
        intent: intent,
        transcription: said,
        transaction: await extract(transcript),
      ),
      SpokenIntent.budget => Interpreted(
        intent: intent,
        transcription: said,
        budget: await extractBudget(transcript),
      ),
      SpokenIntent.goal => Interpreted(
        intent: intent,
        transcription: said,
        goal: await extractGoal(transcript),
      ),
      SpokenIntent.note || SpokenIntent.reminder => Interpreted(
        intent: intent,
        transcription: said,
        note: SpokenNoteDraft(title: said, body: said),
      ),
      _ => Interpreted(intent: intent, transcription: said),
    };
  }

  /// Which intent a sentence carries, by the same precedence the server
  /// uses — question, then reminder, note, goal, budget, transaction.
  ///
  /// A short list rather than the server's full one: a mock exists so the
  /// screens are reviewable, and a reviewer types the examples in the
  /// directive. `tests/test_api_voice_plans.py`'s rule applies — a mock
  /// that disagrees with the server is worse than no mock — so what this
  /// must not do is route a sentence somewhere the server would not, which
  /// is why each list here is a subset of the server's.
  SpokenIntent _intentOf(String said) {
    final words = said.toLowerCase().split(RegExp(r'[^a-z0-9]+'));
    bool has(List<String> any) => words.any(any.contains);

    if (has(const ['how', 'what', 'which', 'when', 'show', 'summarize']) &&
        words.take(4).any(
          const ['how', 'what', 'which', 'when', 'show', 'summarize'].contains,
        )) {
      return SpokenIntent.question;
    }
    if (has(const ['remind', 'reminder', 'task', 'nikumbushe'])) {
      return SpokenIntent.reminder;
    }
    if (has(const ['note', 'remember', 'andika', 'kumbuka', 'dokezo'])) {
      return SpokenIntent.note;
    }
    if (has(const ['goal', 'save', 'akiba', 'lengo'])) return SpokenIntent.goal;
    if (has(const ['budget', 'bajeti', 'limit'])) return SpokenIntent.budget;
    if (has(const ['spent', 'paid', 'received', 'nimetumia', 'nimelipa'])) {
      return SpokenIntent.transaction;
    }

    return SpokenIntent.unknown;
  }
}
