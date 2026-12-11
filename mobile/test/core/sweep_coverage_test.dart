import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every screen is swept at a text size somebody can choose.
///
/// Phase 2 Stage 33, closing risk **R80**.
///
/// ## Why a gate and not another sweep
///
/// Stage 5 settled the method (decision D124) and every stage since has
/// written a sweep for the feature it built — so the sweeps covered
/// whatever the last few stages happened to add, and Stage 32 found
/// **nine overflows on seven shipped screens** the moment it pointed the
/// same axes at the rest of the app.
///
/// That is the second time this class of gap has been found by accident
/// rather than by a check: `test/core/broken_reads_test.dart` exists for
/// the same reason (Stage 23), and `test/core/mock_coverage_test.dart`
/// for the same reason again (Stage 28). A rule everybody honours by
/// remembering is a rule that stops being true.
///
/// So this walks `Routes` — the one closed list of destinations, which
/// `router_test.dart` already holds the router to — and fails on a route
/// no sweep opens.
///
/// ## What counts as swept
///
/// A sweep file naming the route, where a sweep file is a `layout_test`
/// or the Kiswahili one. The check is a reference, not a run: a test that
/// names a route and then asserts nothing would pass here and fail every
/// review, while a route nothing names cannot be covered at all.
void main() {
  /// Routes that are not a screen, or are a screen nothing can sweep.
  ///
  /// Each line is a reason, not a shrug.
  const exempt = <String, String>{
    'onboardingPrefix': 'a path prefix, not a destination',
    'showcase':
        'the design-system gallery: a developer screen behind a '
        'long-press on the brand mark, with no content of its own and no '
        'user who can reach it',
  };

  /// Screens a sweep opens by **navigating**, with where and how.
  ///
  /// Naming a route is not the only way to cover a screen, and for these
  /// two it is the worse way: `test/meetings/layout_test.dart` taps
  /// *Transcribe* and then *Read the transcript*, which is how a person
  /// gets there and which also exercises the states in between. A gate
  /// that insisted on a route constant would have made that test worse.
  const reached = <String, String>{
    'transcript':
        'test/meetings/layout_test.dart taps through from the recording, '
        'including a segment being corrected',
    'minutes':
        'test/meetings/layout_test.dart taps through to the minutes and '
        'drafts them',
  };

  late final Map<String, String> routes;
  late final String sweeps;

  setUpAll(() {
    final source = File('lib/core/router/routes.dart').readAsStringSync();

    // `static const String goals = '/goals';` and the builders beside
    // them — `static String goalDetail(String id) => …`.
    routes = {
      for (final match in RegExp(
        r'static (?:const )?String (\w+)',
      ).allMatches(source))
        match.group(1)!: match.group(1)!,
    };

    sweeps = [
      for (final entity in Directory('test').listSync(recursive: true))
        if (entity is File &&
            (entity.path.endsWith('layout_test.dart') ||
                entity.path.endsWith('kiswahili_layout_test.dart')))
          entity.readAsStringSync(),
    ].join('\n');
  });

  /// `documentDetailPattern` is how the router spells the path;
  /// `documentDetail(id)` is how a test opens it. One destination, two
  /// constants, and naming either is naming the screen.
  String destination(String route) =>
      route.endsWith('Pattern') ? route.substring(0, route.length - 7) : route;

  test('every route is opened by a sweep, or says why not', () {
    final missing = <String>{};

    for (final route in routes.keys) {
      if (exempt.containsKey(route)) continue;

      final named = destination(route);
      if (reached.containsKey(named)) continue;
      if (!RegExp('Routes\\.$named\\b').hasMatch(sweeps)) missing.add(named);
    }

    expect(
      missing.toList()..sort(),
      isEmpty,
      reason:
          'a screen no sweep opens is a screen whose layout nothing '
          'checks at 1.3x or 2.0x text — add it to a feature layout '
          'sweep, or name it in `exempt` with a reason',
    );
  });

  test('and every exemption still names a route', () {
    for (final route in exempt.keys) {
      expect(routes.keys, contains(route), reason: '$route no longer exists');
    }
    for (final route in reached.keys) {
      expect(
        routes.keys.map(destination),
        contains(route),
        reason: '$route no longer exists',
      );
    }
  });

  test('and every navigated screen names a file that exists', () {
    // The half that rots: a table entry pointing at a deleted test is an
    // entry nobody is reading.
    for (final entry in reached.entries) {
      final path = RegExp(r'test/[\w/]+\.dart').firstMatch(entry.value);
      expect(path, isNotNull, reason: '${entry.key} names no file');
      expect(
        File(path!.group(0)!).existsSync(),
        isTrue,
        reason: '${entry.key} names ${path.group(0)}, which is gone',
      );
    }
  });

  test('the sweeps actually cross text scales', () {
    // The axis is the point: a file that opens every screen at one text
    // size is what this project had before Stage 32, and it was green.
    final files = [
      for (final entity in Directory('test').listSync(recursive: true))
        if (entity is File && entity.path.endsWith('layout_test.dart'))
          entity,
    ];

    final flat = <String>[];
    for (final file in files) {
      final source = file.readAsStringSync();
      // Two spellings, both real: a sweep sets the platform value
      // itself, or hands a scale to a harness that does
      // (`test/meetings/layout_test.dart` takes the second route, and
      // the first version of this gate reported it as flat — which is
      // what a gate is for, including about itself).
      final scales =
          source.contains('textScaleFactorTestValue') ||
          source.contains('textScale:');
      if (!scales) flat.add(file.uri.pathSegments.last);
    }

    expect(flat, isEmpty, reason: 'a layout sweep that never changes the text size');
  });
}
