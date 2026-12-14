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
    this.delay = const Duration(milliseconds: 700),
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
}
