import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/core/storage/key_value_store.dart';
import 'package:lifepilot_finance/core/time/clock.dart';
import 'package:lifepilot_finance/features/notes/data/draft_store.dart';
import 'package:lifepilot_finance/features/notes/data/mock_notes_repository.dart';
import 'package:lifepilot_finance/features/notes/domain/note_draft.dart';
import 'package:lifepilot_finance/features/notes/presentation/providers/note_editor.dart';
import 'package:lifepilot_finance/features/notes/presentation/providers/notes_providers.dart';

final AppStrings en = lookupAppStrings(const Locale('en'));
final DateTime now = DateTime(2026, 12, 9, 11, 30);

/// The editor over a mock server and an in-memory store.
///
/// [store] is handed back and can be handed *in*, which is how a test
/// kills the app: a second container over the same store is a new launch
/// with the same phone.
({ProviderContainer container, InMemoryKeyValueStore store, MockNotesRepository notes})
harness({
  MockNotesScenario scenario = MockNotesScenario.normal,
  InMemoryKeyValueStore? store,
  List<HeldNote>? notes,
}) {
  final repository = MockNotesRepository(
    now: () => now,
    strings: en,
    scenario: scenario,
    delay: Duration.zero,
    notes: notes ?? [
      HeldNote(
        id: '1',
        title: 'Bridge meeting',
        body: 'Payroll was discussed.',
        updatedAt: now,
      ),
    ],
    folders: [],
  );

  final keyValues = store ?? InMemoryKeyValueStore();
  final container = ProviderContainer(
    overrides: [
      clockProvider.overrideWithValue(() => now),
      keyValueStoreProvider.overrideWithValue(keyValues),
      notesRepositoryProvider.overrideWithValue(repository),
    ],
  );
  addTearDown(container.dispose);

  return (container: container, store: keyValues, notes: repository);
}

/// Long enough for the local draft timer, which is the one under a
/// second.
Future<void> afterTyping() =>
    Future<void>.delayed(NoteEditorController.localAfter + const Duration(milliseconds: 100));

/// And for the server's, which is three seconds.
Future<void> afterASilence() =>
    Future<void>.delayed(NoteEditorController.serverAfter + const Duration(milliseconds: 200));

void main() {
  group('opening', () {
    test('an existing note loads what was saved', () async {
      final h = harness();
      final editor = h.container.read(noteEditorProvider.notifier);

      await editor.open('1');

      final session = h.container.read(noteEditorProvider);
      expect(session.state, EditorState.settled);
      expect(session.title, 'Bridge meeting');
      expect(session.body, 'Payroll was discussed.');
      expect(session.recovered, isNull);
    });

    test('a new note opens blank', () async {
      final h = harness();

      await h.container.read(noteEditorProvider.notifier).open(null);

      final session = h.container.read(noteEditorProvider);
      expect(session.isNew, isTrue);
      expect(session.title, isEmpty);
      expect(session.isEmpty, isTrue);
    });

    test('a note that is gone says so rather than showing a blank', () async {
      final h = harness();

      await h.container.read(noteEditorProvider.notifier).open('nope');

      expect(h.container.read(noteEditorProvider).state, EditorState.gone);
    });

    test('reopening the note that is open does not reset the typing', () async {
      // A rebuild must not throw away what somebody is writing, which is
      // the whole reason `open` is idempotent.
      final h = harness();
      final editor = h.container.read(noteEditorProvider.notifier);
      await editor.open('1');

      editor.onBody('Half a sentence');
      await editor.open('1');

      expect(h.container.read(noteEditorProvider).body, 'Half a sentence');
    });
  });

  group('typing', () {
    test('makes the session dirty at once', () async {
      final h = harness();
      final editor = h.container.read(noteEditorProvider.notifier);
      await editor.open('1');

      editor.onBody('Half a sentence');

      expect(h.container.read(noteEditorProvider).state, EditorState.dirty);
      expect(
        h.container.read(noteEditorProvider).hasSomethingToSave,
        isTrue,
      );
    });

    test('writes a local draft once the typing stops', () async {
      final h = harness();
      final editor = h.container.read(noteEditorProvider.notifier);
      await editor.open('1');

      editor.onBody('Half a sentence');
      // Nothing yet: a write per keystroke is what the timer avoids.
      expect(h.store.getString(DraftStore.keyFor('1')), isNull);

      await afterTyping();

      final kept = DraftStore(h.store).read('1');
      expect(kept, isNotNull);
      expect(kept!.body, 'Half a sentence');
    });

    test('and does not touch the note', () async {
      final h = harness();
      final editor = h.container.read(noteEditorProvider.notifier);
      await editor.open('1');

      editor.onBody('Half a sentence');
      await afterTyping();

      expect(h.notes.allNotes.single.body, 'Payroll was discussed.');
    });

    test('writes the servers draft after a longer silence', () async {
      final h = harness();
      final editor = h.container.read(noteEditorProvider.notifier);
      await editor.open('1');

      editor.onBody('Half a sentence');
      await afterTyping();
      expect(h.notes.allNotes.single.draftSavedAt, isNull, reason: 'not yet');

      await afterASilence();

      expect(h.notes.allNotes.single.draftBody, 'Half a sentence');
      // The note itself is still untouched, which is what keeps a list
      // from reshuffling while somebody types.
      expect(h.notes.allNotes.single.body, 'Payroll was discussed.');
    });

    test('a new note has no server draft, because there is no id yet', () async {
      final h = harness();
      final editor = h.container.read(noteEditorProvider.notifier);
      await editor.open(null);

      editor.onBody('A thought');
      await afterASilence();

      // The local draft is the only copy, which is why it is written
      // first and under its own key.
      expect(DraftStore(h.store).read(null)!.body, 'A thought');
      expect(h.notes.allNotes.single.draftBody, isEmpty);
    });

    test('leaving writes the draft now rather than waiting for the timer', () async {
      final h = harness();
      final editor = h.container.read(noteEditorProvider.notifier);
      await editor.open('1');

      editor.onBody('Half a sentence');
      await editor.leaving();

      expect(DraftStore(h.store).read('1')!.body, 'Half a sentence');
    });
  });

  group('a draft that survives a process kill', () {
    test('comes back and is offered, not applied', () async {
      // The acceptance gate for this stage. The first launch types and
      // dies; the second finds what was typed.
      final store = InMemoryKeyValueStore();

      final first = harness(store: store);
      final firstEditor = first.container.read(noteEditorProvider.notifier);
      await firstEditor.open('1');
      firstEditor.onBody('Half a sentence nobody saved');
      await afterTyping();

      // Killed: the container goes, the store stays.
      first.container.dispose();

      final second = harness(store: store);
      await second.container.read(noteEditorProvider.notifier).open('1');

      final session = second.container.read(noteEditorProvider);
      expect(session.recovered, isNotNull, reason: 'offered');
      expect(session.body, 'Half a sentence nobody saved', reason: 'and shown');
      expect(session.state, EditorState.dirty);
      // Not applied: the note is still what was saved.
      expect(second.notes.allNotes.single.body, 'Payroll was discussed.');
    });

    test('a new note that was never saved comes back too', () async {
      final store = InMemoryKeyValueStore();

      final first = harness(store: store);
      final firstEditor = first.container.read(noteEditorProvider.notifier);
      await firstEditor.open(null);
      firstEditor.onTitle('A thought');
      firstEditor.onBody('Before it goes');
      await afterTyping();
      first.container.dispose();

      final second = harness(store: store);
      await second.container.read(noteEditorProvider.notifier).open(null);

      final session = second.container.read(noteEditorProvider);
      expect(session.title, 'A thought');
      expect(session.body, 'Before it goes');
    });

    test('keeping it leaves the typing and takes the banner away', () async {
      final store = InMemoryKeyValueStore();
      final first = harness(store: store);
      final firstEditor = first.container.read(noteEditorProvider.notifier);
      await firstEditor.open('1');
      firstEditor.onBody('Kept');
      await afterTyping();
      first.container.dispose();

      final second = harness(store: store);
      final editor = second.container.read(noteEditorProvider.notifier);
      await editor.open('1');
      editor.keepRecovered();

      final session = second.container.read(noteEditorProvider);
      expect(session.recovered, isNull);
      expect(session.body, 'Kept');
    });

    test('declining it puts the saved note back and throws both drafts away', () async {
      final store = InMemoryKeyValueStore();
      final first = harness(store: store);
      final firstEditor = first.container.read(noteEditorProvider.notifier);
      await firstEditor.open('1');
      firstEditor.onBody('Abandoned');
      await afterTyping();
      await afterASilence();
      first.container.dispose();

      final second = harness(store: store);
      final editor = second.container.read(noteEditorProvider.notifier);
      await editor.open('1');
      await editor.discardRecovered();

      final session = second.container.read(noteEditorProvider);
      expect(session.body, 'Payroll was discussed.');
      expect(session.recovered, isNull);
      // Both, because keeping either would offer it again next time.
      expect(DraftStore(second.store).read('1'), isNull);
      expect(second.notes.allNotes.single.draftSavedAt, isNull);
    });

    test('a draft identical to the note is not offered', () async {
      // What a save followed by one more autosave produces. Asking about
      // it would be asking about nothing.
      final store = InMemoryKeyValueStore();
      await DraftStore(store).write(
        NoteDraft(
          noteId: '1',
          title: 'Bridge meeting',
          body: 'Payroll was discussed.',
          savedAt: now,
        ),
      );

      final h = harness(store: store);
      await h.container.read(noteEditorProvider.notifier).open('1');

      expect(h.container.read(noteEditorProvider).recovered, isNull);
      expect(h.container.read(noteEditorProvider).state, EditorState.settled);
    });

    test('the servers draft is offered when there is no local one', () async {
      final h = harness(scenario: MockNotesScenario.draftWaiting);

      await h.container.read(noteEditorProvider.notifier).open('1');

      final session = h.container.read(noteEditorProvider);
      expect(session.recovered, isNotNull);
      expect(session.body, contains('an unsaved line'));
    });
  });

  group('saving', () {
    test('turns typing into a note and clears both drafts', () async {
      final h = harness();
      final editor = h.container.read(noteEditorProvider.notifier);
      await editor.open('1');

      editor.onBody('Finished.');
      await afterTyping();
      final saved = await editor.save();

      expect(saved, isNotNull);
      expect(h.notes.allNotes.single.body, 'Finished.');
      expect(DraftStore(h.store).read('1'), isNull);
      expect(h.notes.allNotes.single.draftSavedAt, isNull);
      expect(h.container.read(noteEditorProvider).state, EditorState.settled);
    });

    test('a new note gets an id and keeps it', () async {
      final h = harness(notes: []);
      final editor = h.container.read(noteEditorProvider.notifier);
      await editor.open(null);

      editor.onTitle('A thought');
      editor.onBody('Written down');
      final saved = await editor.save();

      expect(saved, isNotNull);
      expect(h.container.read(noteEditorProvider).noteId, saved!.id);
      expect(h.container.read(noteEditorProvider).isNew, isFalse);
      // The draft under the "new" key goes, and nothing is left under the
      // note's own either.
      expect(DraftStore(h.store).read(null), isNull);
      expect(DraftStore(h.store).read(saved.id), isNull);
    });

    test('an empty note is not saved at all', () async {
      final h = harness(notes: []);
      final editor = h.container.read(noteEditorProvider.notifier);
      await editor.open(null);

      expect(await editor.save(), isNull);
      expect(h.notes.allNotes, isEmpty);
    });

    test('a failure keeps what was typed, and says why', () async {
      final h = harness(scenario: MockNotesScenario.savingFails);
      final editor = h.container.read(noteEditorProvider.notifier);
      await editor.open('1');

      editor.onBody('Worth keeping');
      final saved = await editor.save();

      expect(saved, isNull);
      final session = h.container.read(noteEditorProvider);
      expect(session.state, EditorState.failed);
      expect(session.body, 'Worth keeping', reason: 'still here');
      expect(session.failure, isNotEmpty, reason: 'and the server said why');
      expect(session.hasSomethingToSave, isTrue);
    });

    test('and the local draft is still there to recover from', () async {
      final store = InMemoryKeyValueStore();
      final h = harness(scenario: MockNotesScenario.savingFails, store: store);
      final editor = h.container.read(noteEditorProvider.notifier);
      await editor.open('1');

      editor.onBody('Worth keeping');
      await afterTyping();
      await editor.save();

      expect(DraftStore(store).read('1')!.body, 'Worth keeping');
    });

    test('an autosave that fails says nothing', () async {
      // The person is still typing; a message about a background request
      // is a message about something they did not do.
      final h = harness(scenario: MockNotesScenario.savingFails);
      final editor = h.container.read(noteEditorProvider.notifier);
      await editor.open('1');

      editor.onBody('Half a sentence');
      await afterASilence();

      expect(h.container.read(noteEditorProvider).state, EditorState.dirty);
      expect(h.container.read(noteEditorProvider).failure, isEmpty);
    });
  });

  group('the fields that are not text', () {
    test('a folder, a reminder and tags all make the session dirty', () async {
      final h = harness();
      final editor = h.container.read(noteEditorProvider.notifier);
      await editor.open('1');

      editor.onTags(['work']);
      expect(h.container.read(noteEditorProvider).state, EditorState.dirty);
      expect(h.container.read(noteEditorProvider).tags, ['work']);

      editor.onReminder(now.add(const Duration(days: 2)));
      expect(h.container.read(noteEditorProvider).remindAt, isNotNull);

      editor.onReminder(null);
      expect(h.container.read(noteEditorProvider).remindAt, isNull);
    });

    test('and they are saved with the note', () async {
      final h = harness();
      final editor = h.container.read(noteEditorProvider.notifier);
      await editor.open('1');

      editor.onTags(['kazi']);
      editor.onReminder(now.add(const Duration(days: 2)));
      await editor.save();

      final held = h.notes.allNotes.single;
      expect(held.tags, ['kazi']);
      expect(held.remindAt, isNotNull);
    });

    test('a folder chosen for a new note survives a kill', () async {
      final store = InMemoryKeyValueStore();
      final first = harness(store: store, notes: []);
      final editor = first.container.read(noteEditorProvider.notifier);
      await editor.open(null);

      editor.onBody('Filed somewhere');
      editor.onFolder('7');
      await afterTyping();
      first.container.dispose();

      final second = harness(store: store, notes: []);
      await second.container.read(noteEditorProvider.notifier).open(null);

      expect(second.container.read(noteEditorProvider).folderId, '7');
    });
  });
}
