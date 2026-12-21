import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// English sentences written straight into Dart, where no ARB can see them.
///
/// ## Why the other l10n tests cannot catch this
///
/// `translations_test.dart` reads the two ARB files and compares them: a
/// key in one language and not the other, a placeholder that differs,
/// Kiswahili copied from the English, a key nothing reads. Every one of
/// those checks starts from a key. **A sentence that never became a key
/// is invisible to all of them** — the files agree with each other
/// perfectly, and the screen still shows English.
///
/// That is how nine of them accumulated. The clearest was on the Budgets
/// screen: the monthly card read "TSh 406,900 of TSh 1,400,000" while the
/// category rows beneath it read "TSh 35,000 kati ya TSh 30,000". Both
/// are the same sentence. The rows called `dashSavedOf`; the card, 73
/// lines earlier in the same file, built the string in Dart.
///
/// The ARB had the key. It was written, translated and read — from a
/// different file. CLAUDE.md warns that a dead key is worse than a
/// missing one, because the next person who wants that word writes a
/// second copy. This is that failure in the other direction, and the
/// second copy lands where no ARB test will ever look at it.
///
/// ## What it looks for, and what it will miss
///
/// Interpolations come out first, because they hold values that were
/// translated somewhere else. What is left is what the file chose to say
/// itself. `'$label, $value'` leaves punctuation and is fine;
/// `'$spent of $limit'` leaves the word "of", and that word is English.
/// A literal that is a single bare token is a key, a widget id or an
/// environment variable — `'amount_minor'`, `'google-spinner'`,
/// `'SPEECH_PROVIDER'` — not a sentence.
///
/// The known gap is a **bare single word** used as display text, such as
/// the `'complete'` that used to sit inside a `Semantics` label here.
/// Nothing in its spelling distinguishes it from a route name or a map
/// key, and the `label:` it belongs to is three lines above it. Catching
/// that needs a parse, not a regex. All nine of the defects this was
/// written for kept a word beside a space, so this is a cheap check that
/// would have caught every one of them — not a proof that none remain.
void main() {
  final root = Directory.current.path;

  /// Deliberately not every Dart file. The engine is in Python and the
  /// data layer speaks to it, so an English string under `data/` is a
  /// field name or a mock's demo record — a transaction someone could
  /// have typed, not interface wording. What a user *reads* is drawn by
  /// these two trees.
  final searched = [
    ...Directory('$root/lib/features')
        .listSync()
        .whereType<Directory>()
        .map((feature) => Directory('${feature.path}/presentation'))
        .where((dir) => dir.existsSync()),
    Directory('$root/lib/core/widgets'),
  ];

  test('no screen words a sentence that the ARB files never saw', () {
    final found = <String>[];

    for (final dir in searched) {
      final files =
          dir
              .listSync(recursive: true)
              .whereType<File>()
              .where((file) => file.path.endsWith('.dart'))
              .toList()
            ..sort((a, b) => a.path.compareTo(b.path));

      for (final file in files) {
        final relative = file.path
            .substring(root.length + 1)
            .replaceAll(r'\', '/');

        for (final literal in prose(file.readAsStringSync())) {
          if (_allowed.contains(literal.text)) continue;
          found.add('$relative:${literal.line}: ${literal.text}');
        }
      }
    }

    expect(
      found,
      isEmpty,
      reason:
          'These read as English prose and are built in Dart, so a '
          'Kiswahili screen shows them in English. Add a key to both ARB '
          'files and call it — or, more often than not, find the key that '
          'already says this and call that:\n  ${found.join('\n  ')}',
    );
  });

  group('the detector itself', () {
    // A check that only ever reports nothing is indistinguishable from
    // one whose regex quietly stopped matching.

    test('recognises the defect it was written for', () {
      const asItWas = r'''
        child: Text(
          '${progress.spent.format()} of '
          '${progress.budget.amount.format()}',
        ),
''';

      expect(prose(asItWas).map((l) => l.text), ['… of ']);
    });

    test('recognises a hand-rolled English plural', () {
      const asItWas = r'''
        label: board.activeCount == 1
            ? '1 goal'
            : '${board.activeCount} goals',
''';

      expect(prose(asItWas).map((l) => l.text), ['1 goal', '… goals']);
    });

    test('leaves punctuation joining translated parts alone', () {
      const fine = r'''
        label: '$label, $value',
        label: '${row.category}: ${row.amount.semanticLabel}',
        semanticLabel: '${board.percent}%',
        caption: '${caption == null ? '' : '. $caption'}',
''';

      expect(prose(fine), isEmpty);
    });

    test('leaves keys, ids and environment variables alone', () {
      const fine = r'''
        const Key('google-spinner'),
        field: 'amount_minor',
        const String.fromEnvironment('SPEECH_PROVIDER'),
        fallback: 'TZS',
''';

      expect(prose(fine), isEmpty);
    });

    test('leaves assertion and exception text alone', () {
      // Whoever reads this is holding a stack trace, and they are
      // reading English either way.
      const fine = r'''
        assert(
          items.length >= 2 && items.length <= 5,
          'Bottom navigation takes 2-5 destinations; got ${items.length}.',
        );
        throw StateError('No goal with id ${goal.id}');
''';

      expect(prose(fine), isEmpty);
    });
  });
}

/// Strings that read as prose but are not interface wording.
///
/// Short by design. An entry here is a claim that no Kiswahili reader
/// will ever see this string, so it needs a reason that survives being
/// read back in a year.
const _allowed = {
  // The product's name, which is the same in both languages. It is the
  // one on the Help screen's header, beside the version number.
  'LifePilot Finance',
};

class Literal {
  const Literal(this.line, this.text);

  final int line;

  /// The literal with its interpolations replaced by `…`, which is both
  /// what was tested and the clearer thing to put in a failure message.
  final String text;

  @override
  String toString() => '$line: $text';
}

final _word = RegExp(r'[A-Za-z]{2,}');
final _identifier = RegExp(r'^[A-Za-z0-9_\-.]+$');

/// Every single-quoted literal in [source] that reads as English prose.
List<Literal> prose(String source) {
  final found = <Literal>[];
  var openParens = 0;

  final lines = source.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final trimmed = line.trimLeft();

    if (openParens > 0) {
      openParens += _depth(line);
      continue;
    }
    if (trimmed.startsWith('assert(') ||
        trimmed.startsWith('throw ') ||
        trimmed.contains('Error(')) {
      openParens = _depth(line);
      continue;
    }

    if (trimmed.startsWith('//') ||
        trimmed.startsWith('*') ||
        trimmed.startsWith('import ') ||
        trimmed.startsWith('export ')) {
      continue;
    }
    if (line.contains('package:') || line.contains('assets/')) continue;

    // `forget(work, what: 'stopping dictation')` — the subject of a log
    // line, not a sentence anybody reads (Stage 47). Skipped by context
    // like `assert` and `throw` above, rather than listed in `_allowed`,
    // because the question is *what kind of string is this* and not
    // *is this particular wording excused*.
    if (line.contains('what:')) continue;

    // `noteFailure('Live transcription failed ', error)` — the same kind
    // of string for the same reason (Release 2 Phase N). It is the label
    // on a **log** line, and `core/platform/diagnostics.dart` requires it
    // to be a literal written at the call site: `logging_test.dart` fails
    // the build on a label that is assembled, because the label is the
    // only half a call site controls and an interpolated one could carry
    // data.
    //
    // So a label here is a literal by construction and never a sentence
    // anybody reads. Skipped by context like `what:` above rather than
    // listed in `_allowed`, because the question is *what kind of string
    // is this*.
    if (line.contains('noteFailure(')) continue;

    for (final text in _literals(_withoutInterpolations(line))) {
      if (text.isEmpty) continue;
      if (text.endsWith('.dart')) continue;

      // A lone token is a key, an id or a variable name.
      if (_identifier.hasMatch(text)) continue;

      // A word still standing is a word this file chose itself.
      if (!_word.hasMatch(text.replaceAll('…', ' '))) continue;

      found.add(Literal(i + 1, text));
    }
  }

  return found;
}

/// Replaces `${…}` and `$name` with a single `…`.
///
/// `${…}` is matched by counting braces rather than by a regex, because
/// the expression inside one can hold a string with its own quotes —
/// `'${caption == null ? '' : '. $caption'}'` is one literal, and a
/// regex that stops at the first `}` or the first `'` tears it into
/// three that look like prose.
String _withoutInterpolations(String line) {
  final out = StringBuffer();
  var i = 0;

  while (i < line.length) {
    if (line[i] == r'$' && i + 1 < line.length) {
      if (line[i + 1] == '{') {
        var depth = 0;
        var j = i + 1;
        for (; j < line.length; j++) {
          if (line[j] == '{') depth++;
          if (line[j] == '}') {
            depth--;
            if (depth == 0) break;
          }
        }
        out.write('…');
        i = j + 1;
        continue;
      }
      if (RegExp(r'\w').hasMatch(line[i + 1])) {
        var j = i + 1;
        while (j < line.length && RegExp(r'\w').hasMatch(line[j])) {
          j++;
        }
        out.write('…');
        i = j;
        continue;
      }
    }
    out.write(line[i]);
    i++;
  }

  return out.toString();
}

/// The contents of each single-quoted literal on an already-stripped line.
List<String> _literals(String line) {
  final found = <String>[];
  var i = 0;

  while (i < line.length) {
    if (line[i] != "'") {
      i++;
      continue;
    }
    final close = line.indexOf("'", i + 1);
    if (close < 0) break;
    found.add(line.substring(i + 1, close));
    i = close + 1;
  }

  return found;
}

int _depth(String line) =>
    '('.allMatches(line).length - ')'.allMatches(line).length;
