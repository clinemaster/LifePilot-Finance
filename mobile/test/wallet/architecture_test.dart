import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Rule 1 for My Wallet, enforced rather than remembered.
///
/// `test/transactions/architecture_test.dart` does this for money. The same
/// failure is available here with dates and bytes, and it is quieter:
/// *a Dart file subtracting two dates to colour an expiry badge is the same
/// defect as one adding two `*Cents` values*, and nothing about the result
/// looks wrong until a renewal notice is a day late in one time zone.
///
/// So the figures come down the wire computed — `days_until_expiry`,
/// `expiry_state`, `portion_used`, `remaining_bytes` — and this test fails
/// the build if the app works one out for itself.
void main() {
  /// Subtracting dates, or asking how many days are between two of them.
  final dateArithmetic = RegExp(
    r'\.difference\s*\(|\.inDays\b|daysUntil\s*\(|'
    r'\.add\s*\(\s*Duration\s*\(\s*days',
  );

  /// Deciding an expiry state rather than reading the one that was sent.
  final decidesExpiry = RegExp(
    r'ExpiryState\.\w+\s*=(?![=>])|'
    r'(<|>)=?\s*(30|730|remindDaysBefore)\b|'
    r'remindDaysBefore\s*(<|>)',
  );

  /// Working out a share of the quota rather than reading `portion_used`.
  final quotaArithmetic = RegExp(
    r'(usedBytes|quotaBytes|remainingBytes|byteSize)\s*[-+*/]|'
    r'[-+*/]\s*\w*\.(usedBytes|quotaBytes|remainingBytes|byteSize)|'
    r'\.(fold|reduce)\s*[(<][^;]*byteSize',
  );

  /// Files allowed to do it, and why.
  const exempt = <String, String>{
    // Plays the server while there is no server: it computes the states,
    // the mask and the quota so every screen has something true to show in
    // a mock build. Checked against `backend/wallet/expiry.py` by
    // `tests/test_api_documents.py`.
    'mock_wallet_repository.dart': 'plays the server while the data is mocked',
    // Turns a byte count into a phrase, which means dividing it. A format,
    // not a derivation — see the function's own docstring.
    'wallet_widgets.dart': 'formats a byte size, which requires dividing it',
    // The queue measures elapsed time for its own backoff, which is about
    // the connection rather than about anybody's document.
    'upload_queue.dart': 'schedules its own retries',
    // Two date pickers need a range to offer. Neither decides anything
    // about expiry; they bound what a person can tap.
    'document_form_screen.dart': 'bounds what a date picker offers',
  };

  test('no date or quota arithmetic above the repository', () {
    final offenders = <String>[];

    for (final entity in Directory('lib/features/wallet').listSync(
      recursive: true,
    )) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;

      final name = entity.uri.pathSegments.last;
      if (exempt.containsKey(name)) continue;

      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final code = lines[i].trim();

        // The comments explain the rule often enough to trip a naive scan.
        if (code.startsWith('//') || code.startsWith('///')) continue;

        if (dateArithmetic.hasMatch(code) ||
            decidesExpiry.hasMatch(code) ||
            quotaArithmetic.hasMatch(code)) {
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
    // An exemption for a file that has been renamed is an exemption that
    // silently covers nothing, which is how this kind of test rots.
    final present = {
      for (final entity in Directory('lib').listSync(recursive: true))
        if (entity is File && entity.path.endsWith('.dart'))
          entity.uri.pathSegments.last,
    };

    for (final name in exempt.keys) {
      expect(present, contains(name), reason: '$name no longer exists');
    }
  });

  test('no screen holds its own copy of the document kinds', () {
    // The ids live in one place in the app — `DocumentKindLabels` — and in
    // `backend/wallet/kinds.py`, which is the authority. A third list in a
    // screen is a third thing to update when a kind is added.
    final offenders = <String>[];

    for (final entity in Directory('lib/features/wallet').listSync(
      recursive: true,
    )) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.uri.pathSegments.last == 'document_kind_labels.dart') continue;
      if (entity.uri.pathSegments.last == 'mock_wallet_repository.dart') {
        continue;
      }

      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final code = lines[i].trim();
        if (code.startsWith('//') || code.startsWith('///')) continue;

        // Two kind ids on one line is a list rather than a reference.
        final mentions = const [
          "'nida'",
          "'nssf'",
          "'passport'",
          "'driving_licence'",
          "'staff_id'",
          "'academic_certificate'",
          "'professional_certificate'",
          "'insurance'",
        ].where(code.contains).length;

        if (mentions > 1) offenders.add('${entity.path}:${i + 1}  $code');
      }
    }

    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });

  test('the design system is the only place with a document icon', () {
    // `Icons.` not reached through `AppIcons`.
    final bareIcons = RegExp(r'(?<!App)Icons\.');

    // The same rule every other feature follows: a screen needing an icon
    // the system lacks adds it there, so the next screen inherits it.
    final offenders = <String>[];

    for (final entity in Directory('lib/features/wallet').listSync(
      recursive: true,
    )) {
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
}
