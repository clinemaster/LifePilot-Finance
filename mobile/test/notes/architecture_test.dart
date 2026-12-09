import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Rule 1 for Notepad, enforced rather than remembered.
///
/// The wallet's version of this watches dates and byte counts. Here the
/// figures that must not be worked out in Dart are an excerpt, a
/// character count, a reminder state, a folder's depth and the counts in
/// a tree — and the quiet failure is the same shape: *a Dart file
/// deciding a reminder is due is the same defect as one adding two
/// `*Cents` values*, and a client that disagrees with the server about
/// whether a reminder has arrived is a client that nags at the wrong time.
void main() {
  /// Working out whether a reminder has arrived, rather than reading the
  /// state that was sent.
  final decidesAReminder = RegExp(
    r'ReminderState\.\w+\s*=(?![=>])|'
    r'remindAt[!.]*\s*\.(isBefore|isAfter)\s*\(|'
    r'\.difference\s*\(\s*now',
  );

  /// Cutting an excerpt, or counting what is in a body.
  final makesAnExcerpt = RegExp(
    r'\.substring\s*\(\s*0\s*,\s*\d|'
    r'excerpt\s*=\s*|'
    r'characterCount\s*=\s*\w+\.length',
  );

  /// Counting a tree, or working out how deep something is.
  final countsATree = RegExp(
    r'(noteCount|childCount|documentCount)\s*=\s*\w+\.(length|where)|'
    r'depth\s*=\s*\w+\.length|'
    r'depth\s*\+\s*1',
  );

  /// Files allowed to do it, and why.
  const exempt = <String, String>{
    // Plays the server while there is no server: it computes the
    // excerpts, the reminder states and the tree so every screen has
    // something true to show in a mock build. Checked against
    // `backend/notes/` by `tests/test_api_notes.py`.
    'mock_notes_repository.dart': 'plays the server while the data is mocked',
    // Decides when to write a draft, which is about elapsed time on this
    // phone rather than about anybody's note.
    'note_editor.dart': 'schedules its own autosave',
    // Works out three quick reminder times from the clock — "this
    // evening", "tomorrow morning" — which is input, not a derived
    // figure. The server still refuses one it does not like.
    'reminder_sheet.dart': 'offers moments for somebody to choose',
    // Walks the tree the server sent to decide what a picker may offer.
    // No figure is produced: `depth` is read, never computed.
    'folder.dart': 'groups a flat list into a tree for drawing',
  };

  test('no reminder, excerpt or tree arithmetic above the repository', () {
    final offenders = <String>[];

    for (final entity in Directory('lib/features/notes').listSync(
      recursive: true,
    )) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;

      final name = entity.uri.pathSegments.last;
      if (exempt.containsKey(name)) continue;

      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final code = lines[i].trim();
        if (code.startsWith('//') || code.startsWith('///')) continue;

        if (decidesAReminder.hasMatch(code) ||
            makesAnExcerpt.hasMatch(code) ||
            countsATree.hasMatch(code)) {
          offenders.add('${entity.path}:${i + 1}  $code');
        }
      }
    }

    expect(
      offenders,
      isEmpty,
      reason:
          'these work out a figure the server already sent:\n'
          '${offenders.join('\n')}',
    );
  });

  test('the exemptions all still exist', () {
    final present = {
      for (final entity in Directory('lib').listSync(recursive: true))
        if (entity is File && entity.path.endsWith('.dart'))
          entity.uri.pathSegments.last,
    };

    for (final name in exempt.keys) {
      expect(present, contains(name), reason: '$name no longer exists');
    }
  });

  test('the design system is the only place with a bare icon', () {
    final bareIcons = RegExp(r'(?<!App)Icons\.');
    final offenders = <String>[];

    for (final entity in [
      ...Directory('lib/features/notes').listSync(recursive: true),
      ...Directory('lib/features/organize').listSync(recursive: true),
    ]) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;

      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final code = lines[i].trim();
        if (code.startsWith('//') || code.startsWith('///')) continue;
        if (bareIcons.hasMatch(code)) {
          offenders.add('${entity.path}:${i + 1}  $code');
        }
      }
    }

    expect(
      offenders,
      isEmpty,
      reason:
          'use AppIcons, and add to it what it lacks:\n${offenders.join('\n')}',
    );
  });

  test('nothing in the notepad folds a tag for display', () {
    // Matched folded and shown as first typed is the **server's** rule
    // (`notes/tags.py`). An app that lowered a tag to draw it would show
    // `nssf` to somebody who typed `NSSF`, and the two halves would
    // disagree about what a tag is called.
    final folds = RegExp(r'tag\w*\.(toLowerCase|toUpperCase|casefold)');
    final offenders = <String>[];

    for (final entity in Directory('lib/features/notes').listSync(
      recursive: true,
    )) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      // The mock is the server here, and the server folds.
      if (entity.uri.pathSegments.last == 'mock_notes_repository.dart') {
        continue;
      }

      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final code = lines[i].trim();
        if (code.startsWith('//') || code.startsWith('///')) continue;
        if (folds.hasMatch(code)) {
          offenders.add('${entity.path}:${i + 1}  $code');
        }
      }
    }

    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });

  test('the local draft store is the only thing that writes a note down', () {
    // Decision D136: a note's body may be kept on this phone because the
    // server keeps it in the clear too (D128). That argument is about one
    // file, and a second place writing a body into `KeyValueStore` would
    // be a second place to re-make it.
    final writes = RegExp(r'setString\s*\(');
    final offenders = <String>[];

    for (final entity in Directory('lib/features/notes').listSync(
      recursive: true,
    )) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.uri.pathSegments.last == 'draft_store.dart') continue;

      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final code = lines[i].trim();
        if (code.startsWith('//') || code.startsWith('///')) continue;
        if (writes.hasMatch(code)) {
          offenders.add('${entity.path}:${i + 1}  $code');
        }
      }
    }

    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });
}
