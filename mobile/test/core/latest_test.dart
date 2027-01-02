import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/providers/latest.dart';
import 'package:lifepilot_finance/features/meetings/domain/meetings_repository.dart';
import 'package:lifepilot_finance/features/meetings/domain/transcript.dart';
import 'package:lifepilot_finance/features/meetings/presentation/providers/meetings_providers.dart';
import 'package:lifepilot_finance/features/meetings/presentation/providers/transcript_editor.dart';

import '../meetings/mock_meetings_repository_test.dart' show held, mock;

/// An older answer arriving after a newer one.
///
/// ## The defect
///
/// `SearchField.onChanged` fires on **every keystroke**, and the transcript
/// screen calls `find(words)` from it — one server read per letter. Nothing
/// decided which of those reads was allowed to write the screen, so
/// whichever answered last did, and that need not be the last one asked
/// for. Typing *budget* could leave the results for *bud* under a field
/// that says *budget*. The recordings list searches the same way, and the
/// notification inbox has the same shape between `load` and `sync`.
///
/// This is §5's *prevent older API responses from overwriting newer
/// results*, and the app had no sequencing of any kind: a search of `lib/`
/// for a generation or request-id guard found nothing.
///
/// ## How these tests make the race deterministic
///
/// A race that only sometimes happens is a test that only sometimes
/// fails. [_Ordered] hands out a `Completer` per read, so a test finishes
/// the **first** request after the second and asserts which one won —
/// which is the defect, made to happen every time rather than waited for.
class _Ordered implements MeetingsRepository {
  _Ordered(this._inner);

  final MeetingsRepository _inner;

  /// One per `transcript` call, in the order they were asked for.
  final List<Completer<TranscriptPage>> pending = [];
  final List<String> searches = [];

  @override
  Future<TranscriptPage> transcript(
    String recordingId, {
    int offset = 0,
    int limit = 200,
    String search = '',
  }) {
    searches.add(search);
    final gate = Completer<TranscriptPage>();
    pending.add(gate);
    return gate.future;
  }

  Future<TranscriptPage> page(String recordingId, String search) =>
      _inner.transcript(recordingId, search: search);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      Function.apply((_inner as dynamic).noSuchMethod, [invocation]);
}

void main() {
  group('the guard itself', () {
    test('holds only the newest ticket', () {
      final latest = Latest();

      final first = latest.take();
      expect(latest.holds(first), isTrue);

      final second = latest.take();
      expect(
        latest.holds(first),
        isFalse,
        reason: 'an older read still believed it was current',
      );
      expect(latest.holds(second), isTrue);
    });
  });

  group('a transcript search', () {
    test('ignores an answer that arrives after a newer search', () async {
      final inner = mock(
        recordings: [
          held(id: '1', said: const [
            (0, 2000, 'We agreed on the budget.', ''),
            (2000, 4000, 'Nothing else.', ''),
          ]),
        ],
      );
      await inner.transcribe('1');

      final ordered = _Ordered(inner);
      final container = ProviderContainer(
        overrides: [meetingsRepositoryProvider.overrideWithValue(ordered)],
      );
      addTearDown(container.dispose);

      final editor = container.read(transcriptEditorProvider.notifier);

      // The open, which is the first read. Let it land so the screen has
      // something on it.
      final opening = editor.open('1');
      ordered.pending[0].complete(await ordered.page('1', ''));
      await opening;

      // Two searches, neither answered yet. They must match **different**
      // lines: an assertion comparing two searches that happen to return
      // the same row passes whatever the controller does, which is how
      // the first version of this test passed with the guard removed.
      final agreed = editor.find('agreed');
      final nothing = editor.find('Nothing');

      expect(ordered.searches, ['', 'agreed', 'Nothing']);

      // The newer answer lands first, then the older one — the ordering
      // that actually bites, and the one a fast server makes common.
      ordered.pending[2].complete(await ordered.page('1', 'Nothing'));
      await nothing;
      ordered.pending[1].complete(await ordered.page('1', 'agreed'));
      await agreed;

      // What the screen shows must answer the question the field is
      // asking, which is the last one typed.
      expect(
        container.read(transcriptEditorProvider).page?.segments.single.text,
        'Nothing else.',
        reason: 'the results for an earlier keystroke replaced the newest',
      );
    });
  });
}
