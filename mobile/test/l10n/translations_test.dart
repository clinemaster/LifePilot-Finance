import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/app_language.dart';
import 'package:lifepilot_finance/l10n/generated/app_strings.dart';
import 'package:material_ui/material_ui.dart';

/// The translation files themselves, checked as data.
///
/// ## Why read the ARB rather than the generated class
///
/// A key present in English and missing in Kiswahili generates a getter
/// that silently falls back to the English string. The app compiles, the
/// tests pass, and a Kiswahili user meets one English sentence in the
/// middle of a screen — the half-translated state that makes people
/// distrust the rest of it. The files are the only place that mismatch
/// is visible, so this reads them.
void main() {
  final root = Directory.current.path;
  final en = _arb('$root/lib/l10n/app_en.arb');
  final sw = _arb('$root/lib/l10n/app_sw.arb');

  group('the two files line up', () {
    test('every English string has a Kiswahili one', () {
      final missing = en.keys.where((key) => !sw.containsKey(key)).toList()
        ..sort();

      expect(
        missing,
        isEmpty,
        reason:
            'These keys are English-only, so a Kiswahili screen would show '
            'English where they appear: ${missing.join(', ')}',
      );
    });

    test('and no Kiswahili string is left without an English one', () {
      // The other direction matters too: an orphan is a translation of
      // something that no longer exists, and it rots quietly.
      final orphans = sw.keys.where((key) => !en.containsKey(key)).toList()
        ..sort();

      expect(orphans, isEmpty, reason: 'Orphaned keys: ${orphans.join(', ')}');
    });

    test('nothing is left blank', () {
      for (final table in {'en': en, 'sw': sw}.entries) {
        for (final entry in table.value.entries) {
          expect(
            entry.value.trim(),
            isNotEmpty,
            reason: '${entry.key} is empty in ${table.key}',
          );
        }
      }
    });

    test('every placeholder in a string appears in its translation', () {
      // A `{count}` dropped from the Kiswahili is a sentence with a
      // figure missing from it — the one kind of translation mistake
      // this app cannot afford.
      for (final key in en.keys) {
        expect(
          _placeholders(sw[key]!),
          _placeholders(en[key]!),
          reason: '$key uses different placeholders in the two languages',
        );
      }
    });

    test('and the Kiswahili is not simply a copy of the English', () {
      // Some strings are deliberately identical — a currency code, a
      // brand name, "Premium". A whole file of them would mean the
      // translation never happened, so the share is checked rather
      // than each line.
      final same = en.keys
          .where((key) => en[key] == sw[key])
          .toList(growable: false);

      expect(
        same.length / en.length,
        lessThan(0.1),
        reason:
            '${same.length} of ${en.length} strings are identical in both '
            'languages: ${same.take(20).join(', ')}',
      );
    });
  });

  group('the generated table', () {
    test('offers both languages and nothing else', () {
      expect(
        AppStrings.supportedLocales.map((l) => l.languageCode).toSet(),
        {'en', 'sw'},
      );
    });

    test('matches the languages the app offers', () {
      expect(
        AppLanguage.values.map((l) => l.code).toSet(),
        AppStrings.supportedLocales.map((l) => l.languageCode).toSet(),
      );
    });

    test('loads Kiswahili without falling back', () {
      final strings = lookupAppStrings(const Locale('sw'));

      expect(strings.localeName, 'sw');
      expect(strings.navHome, 'Mwanzo');
      expect(strings.actionSave, 'Hifadhi');
    });

    test('and English', () {
      final strings = lookupAppStrings(const Locale('en'));

      expect(strings.localeName, 'en');
      expect(strings.navHome, 'Home');
    });

    test('a locale with a country still resolves', () {
      // A Kenyan phone reports sw_KE. It is the same interface — a
      // country difference that mattered would be a currency, which
      // the profile asks about separately.
      expect(lookupAppStrings(const Locale('sw', 'KE')).navHome, 'Mwanzo');
      expect(lookupAppStrings(const Locale('sw', 'TZ')).navHome, 'Mwanzo');
    });
  });

  group('AppLanguage', () {
    test('reads a stored code, and falls back rather than throwing', () {
      expect(AppLanguage.fromCode('sw'), AppLanguage.swahili);
      expect(AppLanguage.fromCode('en'), AppLanguage.english);
      // A profile written by a later build that offers a third language
      // must still open here.
      expect(AppLanguage.fromCode('fr'), AppLanguage.initial);
      expect(AppLanguage.fromCode(null), AppLanguage.initial);
    });

    test('matches a device locale on the language alone', () {
      expect(AppLanguage.forLocale(const Locale('sw', 'KE')),
          AppLanguage.swahili);
      expect(AppLanguage.forLocale(const Locale('en', 'GB')),
          AppLanguage.english);
      expect(AppLanguage.forLocale(const Locale('fr')), isNull);
    });

    test('names each language in itself', () {
      // How a speaker finds their own language in a list they cannot
      // otherwise read.
      expect(AppLanguage.swahili.label, 'Kiswahili');
      expect(AppLanguage.english.label, 'English');
    });
  });

  test('nothing is translated that nothing reads', () {
    // A dead key is worse than a missing one: it looks translated, and
    // the next person who wants that word writes a second copy of it.
    // Phase 19's audit found ten — four generic action labels nothing
    // was ever built with, three error titles for failures that turned
    // out to be snackbars, a `txnDeleteBody` superseded by a named
    // version, and two that mattered: `voiceMoneyIn` and `dashTableIn`,
    // each the untranslated half of a pair whose "Out" was wired up.
    String readAll(String folder) => Directory('$root/$folder')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .where((file) => !file.path.contains('generated'))
        .map((file) => file.readAsStringSync())
        .join('\n');

    final everything = readAll('lib') + readAll('test');
    final unused = en.keys
        .where((key) => !RegExp(r'\b' + key + r'\b').hasMatch(everything))
        .toList()
      ..sort();

    expect(unused, isEmpty, reason: 'these keys are read by nothing');
  });

  group('the sentences a rule needs', () {
    // These used to be asserted against the Dart that held them —
    // `CustomRangeError.message`, and a switch in the speech service.
    // Both now take their words from here, so the assertion does too,
    // and checks Kiswahili as well as English rather than only that
    // *a* string existed.

    test('a refusable report range has words in both languages', () {
      for (final key in const [
        'reportsRangeStartAfterEnd',
        'reportsRangeEndInFuture',
        'reportsRangeTooLong',
      ]) {
        expect(en[key], isNotNull, reason: '$key has no English');
        expect(sw[key], isNotNull, reason: '$key has no Kiswahili');
        expect(en[key], isNotEmpty);
        expect(sw[key], isNotEmpty);
      }
    });

    test('and so does every way the microphone can fail', () {
      for (final key in const [
        'voiceErrorNotCaught',
        'voiceErrorNetwork',
        'voiceErrorAudio',
        'voiceErrorBusy',
        'voiceErrorPermission',
        'voiceErrorUnknown',
        'voiceErrorMicStart',
        'voiceErrorTooShort',
        'voiceErrorGeneric',
        'voiceErrorNothingHeard',
        'voiceErrorUnreachable',
      ]) {
        expect(en[key], isNotNull, reason: '$key has no English');
        expect(sw[key], isNotNull, reason: '$key has no Kiswahili');
        expect(en[key] == sw[key], isFalse, reason: '$key is untranslated');
      }
    });
  });

  group('no key is defined twice', () {
    // The gate `jsonDecode` could never be. See `_keysAsWritten`.
    for (final (name, path) in [
      ('English', '$root/lib/l10n/app_en.arb'),
      ('Kiswahili', '$root/lib/l10n/app_sw.arb'),
    ]) {
      test(name, () {
        final seen = <String, int>{};
        for (final key in _keysAsWritten(path)) {
          seen[key] = (seen[key] ?? 0) + 1;
        }

        final twice = [
          for (final entry in seen.entries)
            if (entry.value > 1) '${entry.key} (${entry.value}x)',
        ]..sort();

        expect(seen, isNotEmpty, reason: 'no keys found, so this proves nothing');
        expect(
          twice,
          isEmpty,
          reason:
              'a key defined more than once. The generator takes the last, '
              'so the earlier one is dead and nothing else in this file can '
              'see it — and the two values may differ, which is how a '
              "Kiswahili button came to say the wrong word",
        );
      });
    }
  });
}

/// Every top-level key, **as written**, duplicates included.
///
/// Phase 2 Stage 46. Everything else in this file goes through `_arb`,
/// which is `jsonDecode` — and a JSON object with a key twice is parsed
/// last-wins, so a duplicated key is **invisible** to every check here:
/// not a missing translation, not a placeholder mismatch, not a dead
/// key. The suite read the file the same lossy way the generator does.
///
/// `meetPause` was defined twice in both files. English said "Pause" in
/// both places so nothing looked wrong; Kiswahili said "Sitisha" beside
/// the recorder's words and "Simamisha" beside the player's, the
/// generator took the last, and the **recorder's pause button read
/// "Simamisha"** — this app's word for *stop*, next to a "Stop and
/// save" button that uses it.
///
/// So this one reads lines. Two-space indent is the top level in these
/// files; anything deeper is a placeholder's name inside an `@` block
/// and is legitimately repeated.
List<String> _keysAsWritten(String path) => [
  for (final line in File(path).readAsLinesSync())
    if (RegExp(r'^  "([A-Za-z0-9_@]+)"\s*:').firstMatch(line) case final m?)
      m.group(1)!,
];

/// The ARB's strings, without its `@`-prefixed metadata.
Map<String, String> _arb(String path) {
  final raw = jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

  return {
    for (final entry in raw.entries)
      if (!entry.key.startsWith('@') && entry.value is String)
        entry.key: entry.value as String,
  };
}

/// The `{names}` a string interpolates, ignoring ICU plural syntax.
Set<String> _placeholders(String value) => {
  for (final match in RegExp(r'\{(\w+)\}').allMatches(_withoutCaseBodies(value)))
    if (!_icuKeywords.contains(match.group(1))) match.group(1)!,
};

/// The same message with the braces around each plural or select **case
/// body** blanked out.
///
/// A plural whose case body is a single word — `=0{Draft}` — is
/// indistinguishable from a placeholder to a regular expression, so this
/// test read `Draft` as one, found `Rasimu` in its place, and reported a
/// translation that was perfectly correct as a mismatched placeholder.
/// Only the braces are removed, so a real `{count}` inside a body is
/// still found and a dropped one still fails.
String _withoutCaseBodies(String value) {
  final out = value.split('');
  final label = RegExp(r'(=\d+|zero|one|two|few|many|other)$');
  final body = <bool>[];

  for (var at = 0; at < value.length; at++) {
    if (value[at] == '{') {
      final isCase = label.hasMatch(value.substring(0, at).trimRight());
      body.add(isCase);
      if (isCase) out[at] = ' ';
    } else if (value[at] == '}' && body.isNotEmpty) {
      if (body.removeLast()) out[at] = ' ';
    }
  }

  return out.join();
}

const Set<String> _icuKeywords = {'plural', 'select', 'other', 'one', 'zero'};
