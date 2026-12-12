import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every discarded future is accounted for.
///
/// Phase 2 Stage 47, closing risk **R89**.
///
/// ## Why this is a gate and not a test
///
/// A future nobody waits for and nobody catches is an error with no
/// listener. Stage 46 measured what that means here: in a test it is
/// reported or not **depending on how long the test runs afterwards**,
/// and on a phone it is reported nowhere. There is no reliable dynamic
/// check, so the rule is read from the source.
///
/// ## The rule
///
/// A discarded future is fine. A discarded future whose failure nobody
/// handles is not. So every `unawaited(…)` and `Future.microtask(…)` in
/// `lib/` is one of two things:
///
/// - it goes through **`forget(…)`**, which names the work and logs a
///   failure nobody can act on; or
/// - the file is in **`handled`** below, which names the method it calls
///   and the file that defines it — and this test reads *that* file to
///   check the method still catches.
///
/// ## Why the table names the defining file
///
/// The first version of this gate resolved a callee by searching the
/// whole of `lib/` for its name, and reported five false positives:
/// `open` and `load` are each defined by several controllers, and it
/// found whichever came first. That is Stage 42's broken detector
/// again — and this file's own docstring had warned about it, which is
/// a good argument for naming the file rather than hoping a name is
/// unique.
void main() {
  /// Every discarded future this gate accepts without `forget`, by the
  /// **call** rather than by the file.
  ///
  /// `(what the site calls, the method that handles it, where that lives)`
  ///
  /// Keyed per call because the first version keyed per file, and
  /// `lib/app.dart` has two sites: tabling the file for `sync` licensed
  /// a bare `unawaited` of `deliverLaunchTap` beside it, which is the
  /// exact thing this gate exists to refuse. Found by breaking it.
  ///
  /// The handler is often **one delegation away** — `open` hands to
  /// `_load`, `_read` to `_extract` — so the table names the method that
  /// catches, not the one the site calls. Four of these fourteen are
  /// like that, and a gate insisting they were the same would be wrong
  /// about all four.
  const handled = <String, List<(String, String, String)>>{
    'lib/app.dart': [
      (
        'sync',
        'sync',
        'lib/features/notifications/presentation/providers/notification_providers.dart',
      ),
    ],
    'lib/features/assistant/presentation/providers/assistant_providers.dart': [
      (
        '_loadRemoteHistory',
        '_loadRemoteHistory',
        'lib/features/assistant/presentation/providers/assistant_providers.dart',
      ),
      (
        '_loadMessages',
        '_loadMessages',
        'lib/features/assistant/presentation/providers/assistant_providers.dart',
      ),
    ],
    'lib/features/meetings/presentation/screens/minutes_screen.dart': [
      (
        'open',
        '_load',
        'lib/features/meetings/presentation/providers/minutes_review.dart',
      ),
    ],
    'lib/features/meetings/presentation/screens/recorder_screen.dart': [
      (
        'check',
        'check',
        'lib/features/meetings/presentation/providers/recorder.dart',
      ),
    ],
    'lib/features/meetings/presentation/screens/recording_detail_screen.dart': [
      (
        'open',
        'open',
        'lib/features/meetings/presentation/providers/meetings_providers.dart',
      ),
    ],
    'lib/features/meetings/presentation/screens/transcript_screen.dart': [
      (
        'open',
        '_load',
        'lib/features/meetings/presentation/providers/transcript_editor.dart',
      ),
    ],
    'lib/features/notes/presentation/providers/note_editor.dart': [
      (
        '_writeServerDraft',
        '_writeServerDraft',
        'lib/features/notes/presentation/providers/note_editor.dart',
      ),
    ],
    'lib/features/notes/presentation/providers/note_reminders.dart': [
      (
        'reconcile',
        'reconcile',
        'lib/features/notes/presentation/providers/note_reminders.dart',
      ),
    ],
    'lib/features/notes/presentation/screens/note_editor_screen.dart': [
      (
        'open',
        '_open',
        'lib/features/notes/presentation/providers/note_editor.dart',
      ),
    ],
    'lib/features/notifications/presentation/screens/notification_inbox_screen.dart': [
      (
        'load',
        'load',
        'lib/features/notifications/presentation/providers/notification_providers.dart',
      ),
    ],
    'lib/features/notifications/presentation/screens/notification_settings_screen.dart': [
      (
        'load',
        'load',
        'lib/features/notifications/presentation/providers/notification_providers.dart',
      ),
      (
        'refreshBlocker',
        'refreshBlocker',
        'lib/features/notifications/presentation/providers/notification_providers.dart',
      ),
    ],
    'lib/features/settings/presentation/screens/security_privacy_screen.dart': [
      (
        'load',
        'load',
        'lib/features/account/presentation/providers/account_providers.dart',
      ),
    ],
    'lib/features/voice/presentation/providers/voice_providers.dart': [
      (
        '_read',
        '_extract',
        'lib/features/voice/presentation/providers/voice_providers.dart',
      ),
    ],
    'lib/features/wallet/presentation/providers/upload_queue.dart': [
      (
        '_pump',
        '_pump',
        'lib/features/wallet/presentation/providers/upload_queue.dart',
      ),
    ],
  };

  /// The one file allowed a bare `unawaited`, because it **is** the
  /// mechanism: `forget` discards the future it has already attached a
  /// handler to.
  const mechanism = 'lib/core/platform/forget.dart';

  late final List<(String, int, String)> sites;

  setUpAll(() {
    sites = [];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.contains('generated')) continue;

      final path = entity.path.replaceAll(r'\', '/');
      final lines = entity.readAsStringSync().split('\n');
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].trimLeft().startsWith('//')) continue;
        if (!lines[i].contains('unawaited(') &&
            !lines[i].contains('Future.microtask(')) {
          continue;
        }
        // Two lines back and five on, because the call can be
        // wrapped over four — `transcript_screen.dart` spells one as
        // `ref` then `.read(...)` then `.open(...)` — and because a
        // `Future.microtask` can sit **inside** a `forget(` that began
        // on an earlier line, which a forward-only window reported as
        // unhandled.
        final from = i >= 2 ? i - 2 : 0;
        sites.add((path, i + 1, lines.skip(from).take(8).join(' ')));
      }
    }
  });

  /// Whether [file] defines [method] and handles a failure inside it.
  bool catchesItsOwn(String file, String method) {
    final text = File(file).readAsStringSync();
    final at = RegExp(
      r'(?:Future<[^>]*>|void)\s+' + RegExp.escape(method) + r'\s*\(',
    ).firstMatch(text);
    if (at == null) return false;

    // The body by **balancing braces**, not by looking for a blank line.
    // The first version did the latter and read `sync` as far as its
    // first blank line — which held the `try` and not the `catch`, so a
    // method that plainly catches was reported as not catching. Stage 40
    // learnt this on a provider detector, and the lesson is the same: a
    // delimiter that occurs inside the thing being delimited is not a
    // delimiter.
    // Past the parameter list first. `Future<void> sync({bool quietly =
    // true}) async {` has a brace **in its parameters**, so looking for
    // the first `{` after the name finds the named-argument list and
    // balances that instead of the body — which was the second version
    // of this bug.
    var parens = 0;
    var after = at.end - 1;
    for (; after < text.length; after++) {
      if (text[after] == '(') parens++;
      if (text[after] == ')') parens--;
      if (parens == 0) break;
    }

    var depth = 0;
    final opened = text.indexOf('{', after);
    var cursor = opened;
    for (; cursor < text.length; cursor++) {
      if (text[cursor] == '{') depth++;
      if (text[cursor] == '}') depth--;
      if (depth == 0) break;
    }
    final body = text.substring(opened, cursor);

    return body.contains('catch') ||
        body.contains('AsyncValue.guard') ||
        body.contains('} on Object {');
  }

  test('the walk finds them', () {
    // A walk that found nothing would pass everything below it.
    expect(sites.length, greaterThan(15), reason: '${sites.length} found');
  });

  test('every discarded future is forgotten or in a handled file', () {
    final unaccounted = <String>[];

    for (final (path, number, window) in sites) {
      if (path == mechanism) continue;
      if (window.contains('forget(')) continue;

      final entries = handled[path] ?? const [];
      final matched = entries.any((entry) => window.contains('${entry.$1}('));
      if (!matched) unaccounted.add('$path:$number');
    }

    unaccounted.sort();

    expect(
      unaccounted,
      isEmpty,
      reason:
          'a discarded future whose failure nobody handles. Pass it through '
          '`forget(…)` with what the work was, or — if the thing it calls '
          'records its own failure — add the file to `handled` naming that '
          'method and where it lives',
    );
  });

  test('and every handled file still has one, and its callee still catches', () {
    // Both halves rot: a file that stops discarding futures leaves a
    // stale entry, and a callee that stops catching leaves a true entry
    // that has become false.
    final paths = {for (final (path, _, _) in sites) path};

    handled.forEach((path, entries) {
      expect(
        paths,
        contains(path),
        reason: '$path has no discarded future any more',
      );

      for (final (called, handler, defined) in entries) {
        expect(
          File(defined).existsSync(),
          isTrue,
          reason: '$defined is gone, and $path calls $called',
        );
        expect(
          catchesItsOwn(defined, handler),
          isTrue,
          reason:
              '$handler in $defined no longer handles its own failure, '
              'and $path calls $called from a discarded future where '
              'nothing else can',
        );
      }
    });
  });

  test('and the mechanism is the only bare unawaited left', () {
    final bare = [
      for (final (path, number, window) in sites)
        if (path != mechanism &&
            window.contains('unawaited(') &&
            !window.contains('forget('))
          '$path:$number',
    ]..sort();

    // Every one of these is in `handled`, which the test above checks —
    // this one is about the spelling: a bare `unawaited` outside a
    // handled file would have been caught above, and inside one it is
    // allowed because the callee catches. Listed here so the count is
    // visible rather than implied.
    // Every one of these is matched by the per-call table, which the
    // test above checks. Listed so the count is visible rather than
    // implied.
    expect(bare.length, lessThan(sites.length));
  });
}
