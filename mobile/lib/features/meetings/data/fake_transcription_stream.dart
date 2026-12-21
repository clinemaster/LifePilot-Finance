import 'dart:async';
import 'dart:typed_data';

import '../domain/transcription_stream.dart';

/// What a live transcription can do when there is nothing to stream to.
///
/// Release 2 Phase N. The fake half of the seventh seam, and it exists for
/// the reason every other fake in this project does: **the states worth
/// testing are the ones a working provider never produces.** A refused
/// key, a dropped connection, a meeting that transcribes to silence — a
/// reviewer has to be able to see each of those, and a widget test must be
/// able to reach them without a socket.
///
/// It is also what makes the live screen reviewable in a build with no
/// backend at all, which is the standing rule for this app: a screen whose
/// only path to being seen is a provisioned server is a screen nobody
/// reviews.
///
/// ## It speaks a real sentence, in both languages
///
/// The canned words are Kiswahili and English in one meeting, with two
/// speakers, because that is the case this product is for and the one most
/// likely to look wrong — a bilingual transcript with speaker labels is
/// what the live screen has to lay out, and seeding it in English only
/// would make the Kiswahili review build a build nobody can read.
class FakeTranscriptionStream implements TranscriptionStream {
  FakeTranscriptionStream({
    this.scenario = LiveScenario.speaks,
    this.tick = const Duration(milliseconds: 120),
  });

  /// What this stream should do. Set from Review controls.
  final LiveScenario scenario;

  /// How fast the canned frames arrive. Short by default so a test does
  /// not wait, and a screen still sees several revisions.
  final Duration tick;

  final _frames = StreamController<HeardSoFar>.broadcast();
  final List<Map<String, Object?>> _settled = [];

  Timer? _timer;
  var _step = 0;
  var _opened = false;
  var _finishing = false;

  /// Every chunk this was handed, so a test can assert that audio was
  /// actually sent rather than only that the screen looked right.
  final List<int> chunkSizes = [];

  @override
  Stream<HeardSoFar> get heard => _frames.stream;

  @override
  Future<void> open({
    required String url,
    required String apiKey,
    required Map<String, Object?> config,
    String authHeader = '',
    List<String> protocols = const [],
  }) async {
    if (scenario == LiveScenario.refuses) {
      throw const StreamFailed(
        StreamBlocker.refused,
        detail: 'the fake was told to refuse',
      );
    }
    if (scenario == LiveScenario.unreachable) {
      throw const StreamFailed(
        StreamBlocker.unreachable,
        detail: 'the fake was told there is no network',
      );
    }

    _opened = true;
    // Nothing is emitted until audio arrives, which is the real
    // behaviour: a provider that has heard nothing has nothing to say.
  }

  @override
  void send(Uint8List chunk) {
    if (!_opened || _finishing) return;
    chunkSizes.add(chunk.length);
    _timer ??= Timer.periodic(tick, (_) => _advance());
  }

  @override
  Future<void> finish() async {
    if (!_opened || _finishing) return;
    _finishing = true;
    _timer?.cancel();
    _timer = null;

    // Everything settles, then one last frame saying so — which is what
    // the provider does, and what the controller waits for.
    _emit(finished: true);
    if (!_frames.isClosed) await _frames.close();
  }

  @override
  Future<void> close() async {
    _finishing = true;
    _timer?.cancel();
    _timer = null;
    _opened = false;
    if (!_frames.isClosed) await _frames.close();
  }

  // --- the canned meeting -------------------------------------------------

  void _advance() {
    if (_frames.isClosed) return;

    if (scenario == LiveScenario.drops && _step == 3) {
      _timer?.cancel();
      _frames.addError(
        const StreamFailed(StreamBlocker.dropped, detail: 'the fake dropped it'),
      );
      return;
    }

    if (scenario == LiveScenario.silent) {
      // A microphone in a bag: frames arrive, with no words in them. A
      // real outcome rather than a failure, and the one the finalise
      // endpoint answers `meetings.live.nothing` to.
      _step += 1;
      _emit();
      return;
    }

    if (_step >= _script.length) return;

    final spoken = _script[_step];
    _step += 1;

    // Every word arrives **provisional first**, then settled on the next
    // tick — which is the behaviour the screen has to handle and the one
    // a fake that only ever settled would hide.
    //
    // **Rebuilt, not appended.** The first version did `addAll` on every
    // tick, so tick three added lines one and two on top of the line one
    // already there: the screen filled with the same sentence four times.
    // `_settled` is *everything settled so far*, which is a statement
    // about the whole list rather than about what just changed.
    _settled
      ..clear()
      ..addAll(_script.take(_step - 1).expand(_tokensOf));
    _emit(provisional: _tokensOf(spoken));
  }

  void _emit({
    List<Map<String, Object?>> provisional = const [],
    bool finished = false,
  }) {
    final frame = <String, Object?>{
      'tokens': [
        ...provisional.map((one) => {...one, 'is_final': false}),
      ],
      'final_audio_proc_ms': _step * 900,
      'total_audio_proc_ms': _step * 900 + (provisional.isEmpty ? 0 : 400),
      if (finished) 'finished': true,
    };

    final heardNow = heardFrom(frame, carried: _settled);
    if (!_frames.isClosed) _frames.add(heardNow);
  }

  List<Map<String, Object?>> _tokensOf(_Spoken spoken) => [
    for (final (at, word) in spoken.words.indexed)
      {
        'text': at == 0 ? word : ' $word',
        'start_ms': spoken.startMs + at * 220,
        'end_ms': spoken.startMs + (at + 1) * 220,
        'speaker': spoken.speaker,
        'language': spoken.language,
        'confidence': 0.94,
      },
  ];

  /// Two people, two languages, one meeting.
  static const _script = [
    _Spoken(
      speaker: '1',
      language: 'sw',
      startMs: 0,
      words: ['Habari', 'za', 'asubuhi', 'wote.'],
    ),
    _Spoken(
      speaker: '2',
      language: 'sw',
      startMs: 1200,
      words: ['Asante,', 'tuanze', 'na', 'bajeti.'],
    ),
    _Spoken(
      speaker: '1',
      language: 'en',
      startMs: 2800,
      words: ['The', 'bridge', 'contract', 'is', 'the', 'first', 'item.'],
    ),
    _Spoken(
      speaker: '2',
      language: 'en',
      startMs: 4600,
      words: ['Agreed', '—', 'we', 'decided', 'to', 'raise', 'it', 'by', 'ten', 'per', 'cent.'],
    ),
    _Spoken(
      speaker: '1',
      language: 'sw',
      startMs: 7000,
      words: ['Sawa,', 'nitaandika', 'hayo.'],
    ),
  ];
}

/// What a faked live transcription should do.
///
/// One per state a screen can show, which is this project's standing rule
/// for a mock: a working provider never produces four of these five, and
/// each one is a different sentence and a different button.
enum LiveScenario {
  /// Two people talking, in two languages. The ordinary case.
  speaks,

  /// Frames arrive and hold no words. A real outcome.
  silent,

  /// The key was refused — expired, or already used.
  refuses,

  /// No network.
  unreachable,

  /// It opened, ran, and was cut off part way.
  drops,
}

class _Spoken {
  const _Spoken({
    required this.speaker,
    required this.language,
    required this.startMs,
    required this.words,
  });

  final String speaker;
  final String language;
  final int startMs;
  final List<String> words;
}
