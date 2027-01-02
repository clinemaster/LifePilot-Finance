import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/features/meetings/data/mock_meetings_repository.dart';
import 'package:lifepilot_finance/features/meetings/presentation/providers/meetings_providers.dart';
import 'package:lifepilot_finance/features/meetings/presentation/providers/minutes_review.dart';
import 'package:lifepilot_finance/features/meetings/presentation/providers/transcript_editor.dart';

import 'mock_meetings_repository_test.dart' show held, mock;

/// Coming back to a meeting that has moved on while you were away.
///
/// ## The defect
///
/// The three controllers a meeting screen opens — the recording, the
/// minutes, the transcript — each began with a cache-hit early return:
///
/// ```dart
/// if (_id == id && state.hasValue && state.value != null) return;
/// ```
///
/// documented as *"idempotent for the same id, so a rebuild does not
/// refetch"*. The intent was right; the guard was aimed at the wrong
/// event. `open` is called from `initState`, so a rebuild never reaches
/// it — **every** call is a fresh visit to the screen.
///
/// What it actually suppressed was re-reading a meeting whose server-side
/// state had moved on, and in this feature that is nearly everything
/// worth seeing: transcription and minutes are **jobs**, so the reason
/// somebody reopens a meeting is precisely that it was not ready last
/// time. None of these controllers is `autoDispose`, so the stale
/// snapshot outlived the screen that fetched it — leave a transcribing
/// meeting, come back an hour later, and it still said *transcribing*.
/// Only pull-to-refresh moved it.
///
/// The fetch is now unconditional and the same-id check guards the
/// **loading state** instead, so a reopen does not flash a spinner over
/// data that is probably still right.
void main() {
  ProviderContainer containerWith(MockMeetingsRepository repository) {
    final container = ProviderContainer(
      overrides: [meetingsRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    return container;
  }

  group('a recording', () {
    test('shows what changed while the screen was closed', () async {
      final repository = mock(recordings: [held(id: '1')]);
      final container = containerWith(repository);

      await container.read(recordingProvider.notifier).open('1');
      expect(container.read(recordingProvider).value?.title, 'Board meeting');

      // Something happens server-side while nobody is looking. A rename
      // stands in for the job that really does this — the property under
      // test is *a change made while the screen was closed is visible on
      // reopen*, and the lever does not matter to it.
      await repository.rename('1', title: 'Disciplinary hearing');

      // Leaving and returning. The screen's State is disposed and a new
      // one calls `open` again with the same id — which is all a reopen
      // is, and exactly what the early return used to swallow.
      await container.read(recordingProvider.notifier).open('1');

      expect(
        container.read(recordingProvider).value?.title,
        'Disciplinary hearing',
        reason: 'the reopen served the snapshot from the previous visit',
      );
    });

    test('and does not flash a spinner while it re-reads', () async {
      // The half of the early return that was worth keeping: a reopen of
      // the same meeting keeps the previous snapshot on screen rather
      // than blanking to a loading state over data still likely right.
      final container = containerWith(mock(recordings: [held(id: '1')]));

      await container.read(recordingProvider.notifier).open('1');

      final reopening = container.read(recordingProvider.notifier).open('1');
      expect(
        container.read(recordingProvider).hasValue,
        isTrue,
        reason: 'a reopen blanked the screen',
      );
      await reopening;
    });

    test('but a different meeting does show one', () async {
      // The other half: opening meeting B must not sit showing meeting
      // A's title while B is fetched.
      final container = containerWith(
        mock(recordings: [held(id: '1'), held(id: '2', title: 'Standup')]),
      );

      await container.read(recordingProvider.notifier).open('1');

      final opening = container.read(recordingProvider.notifier).open('2');
      expect(container.read(recordingProvider).isLoading, isTrue);
      await opening;

      expect(container.read(recordingProvider).value?.title, 'Standup');
    });
  });

  group('the minutes', () {
    test('appear on reopen once the job has written them', () async {
      // The case this screen exists for. Minutes are drafted by a job, so
      // the first visit finds nothing and the second is the whole point.
      final repository = mock(
        recordings: [
          held(id: '1', said: const [(0, 3000, 'We agreed on the budget.', '')]),
        ],
      );
      // Minutes come from a transcript, so there has to be one.
      await repository.transcribe('1');
      final container = containerWith(repository);

      await container.read(minutesReviewProvider.notifier).open('1');
      expect(container.read(minutesReviewProvider).minutes, isNull);

      await repository.draftMinutes('1');

      await container.read(minutesReviewProvider.notifier).open('1');

      expect(
        container.read(minutesReviewProvider).minutes,
        isNotNull,
        reason: 'a finished draft needed a pull-to-refresh to appear',
      );
    });
  });

  group('the transcript', () {
    test('is re-read on reopen rather than served from the last visit',
        () async {
      final repository = mock(
        recordings: [
          held(id: '1', said: const [(0, 2000, 'Good morning', '')]),
        ],
      );
      await repository.transcribe('1');
      final container = containerWith(repository);

      await container.read(transcriptEditorProvider.notifier).open('1');
      final page = container.read(transcriptEditorProvider).page;
      expect(page, isNotNull, reason: 'the first open read nothing');
      expect(page!.segments.first.text, 'Good morning');

      // Edited behind the screen's back, as a correction made elsewhere
      // would be.
      await repository.editSegment(page.transcriptId, 0, 'Good afternoon');

      await container.read(transcriptEditorProvider.notifier).open('1');

      expect(
        container.read(transcriptEditorProvider).page!.segments.first.text,
        'Good afternoon',
        reason: 'the reopen served the transcript from the previous visit',
      );
    });
  });
}
