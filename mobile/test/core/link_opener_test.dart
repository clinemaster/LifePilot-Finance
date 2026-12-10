import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:lifepilot_finance/core/platform/link_opener.dart';
import 'package:lifepilot_finance/core/platform/open_link.dart';
import 'package:lifepilot_finance/l10n/generated/app_strings.dart';
import 'package:material_ui/material_ui.dart';

/// Handing a link to the phone.
///
/// Phase 2 Stage 21, closing risk **R56**. Three screens give somebody a
/// signed expiring URL and all three showed it as text: the only way to
/// use one was to read it off the screen and find a browser inside five
/// minutes. For the data export that is strategy §7's promise made
/// uncollectable.
///
/// Two of these are gates rather than cases:
///
/// - **`nothing but the seam imports the plugin`**, so there is one door
///   and a test can stand in front of it.
/// - **`a phone that cannot open it is told, not ignored`**, which is the
///   behaviour the fallback exists for and the one a device cannot be put
///   into on demand.
void main() {
  group('the fake', () {
    test('records every link it was handed', () async {
      final opener = FakeLinkOpener();

      expect(await opener.open('/api/v1/files/abc/'), isTrue);
      expect(await opener.open('/api/v1/account/export/def/'), isTrue);

      // The *which* matters more than the how many: these are
      // capabilities, and a screen that opened the wrong one would be
      // handing over the wrong file.
      expect(opener.opened, [
        '/api/v1/files/abc/',
        '/api/v1/account/export/def/',
      ]);
    });

    test('can be a phone with nothing that opens links', () async {
      final opener = FakeLinkOpener(succeeds: false);

      expect(await opener.open('/x/'), isFalse);
      expect(opener.opened, ['/x/']);
    });
  });

  group('openLink', () {
    testWidgets('hands the link over and says nothing', (tester) async {
      final opener = FakeLinkOpener();
      await _pump(tester, opener, '/api/v1/files/abc/');

      await tester.tap(find.text('Go'));
      await tester.pumpAndSettle();

      expect(opener.opened, ['/api/v1/files/abc/']);
      // The browser arriving on top of the app is the feedback. A
      // snackbar underneath it would be talking to nobody.
      expect(find.textContaining('copied'), findsNothing);
    });

    testWidgets('and when nothing can open it, copies and says so', (
      tester,
    ) async {
      // A gate. A stripped-down Android build, or a work profile with no
      // handler for https: the fallback is the behaviour the wallet had
      // before this stage, kept as the fallback it should have been.
      final clipboard = _Clipboard()..install(tester);
      final opener = FakeLinkOpener(succeeds: false);
      await _pump(tester, opener, '/api/v1/files/abc/');

      await tester.tap(find.text('Go'));
      await tester.pumpAndSettle();

      expect(opener.opened, ['/api/v1/files/abc/']);
      // The link that was shown is the link that was copied. Asserting
      // the sentence alone would pass on an empty clipboard.
      expect(clipboard.written, ['/api/v1/files/abc/']);
      expect(
        find.text('Nothing here could open that link, so we copied it instead.'),
        findsOneWidget,
      );
    });

    testWidgets('and when the clipboard fails too, still says something', (
      tester,
    ) async {
      // A gate, and the defect this suite found: the copy used to be
      // unguarded, so a clipboard that threw left the person with no
      // answer at all — the open had already failed silently by design.
      final clipboard = _Clipboard(accepts: false)..install(tester);
      final opener = FakeLinkOpener(succeeds: false);
      await _pump(tester, opener, '/api/v1/files/abc/');

      await tester.tap(find.text('Go'));
      await tester.pumpAndSettle();

      expect(clipboard.written, isEmpty);
      // A different sentence, because *on your clipboard* and *this
      // phone cannot* ask for different next steps.
      expect(
        find.text('Nothing on this phone could open that link.'),
        findsOneWidget,
      );
    });

    testWidgets('in Kiswahili too', (tester) async {
      _Clipboard().install(tester);
      final opener = FakeLinkOpener(succeeds: false);
      await _pump(
        tester,
        opener,
        '/api/v1/files/abc/',
        locale: const Locale('sw'),
      );

      await tester.tap(find.text('Go'));
      await tester.pumpAndSettle();

      expect(find.textContaining('tumekinakili'), findsOneWidget);
    });
  });

  test('nothing but the seam imports the plugin', () {
    // A gate. `url_launcher` is a platform plugin, so a screen that
    // reached for it directly would be a screen no widget test can
    // exercise — and the states worth testing here are *refusal* and
    // *fallback*, neither of which a device produces on demand.
    final offending = <String>[];

    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.endsWith('link_opener.dart')) continue;
      if (entity.readAsStringSync().contains('url_launcher')) {
        offending.add(entity.path);
      }
    }

    expect(
      offending,
      isEmpty,
      reason:
          'use `openLink` / `linkOpenerProvider` — the seam is what makes '
          'a phone with no browser testable',
    );
  });
}

/// What the platform clipboard was asked to hold, and whether it agreed.
///
/// A widget test has no clipboard, and the default binding answers the
/// channel with nothing — which is indistinguishable from a write that
/// worked until you look. The first version of this suite did not look,
/// and so did not notice that `openLink` was failing silently on the one
/// path it exists for.
class _Clipboard {
  _Clipboard({this.accepts = true});

  final bool accepts;
  final List<String> written = <String>[];

  void install(WidgetTester tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method != 'Clipboard.setData') return null;
        if (!accepts) throw PlatformException(code: 'no clipboard');
        written.add((call.arguments as Map)['text'] as String);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
  }
}

/// One button that hands [url] over, on a real app shell.
///
/// A `Scaffold` because the fallback shows a snackbar, and a snackbar
/// needs one.
Future<void> _pump(
  WidgetTester tester,
  FakeLinkOpener opener,
  String url, {
  Locale? locale,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [linkOpenerProvider.overrideWithValue(opener)],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: const [
          AppStrings.delegate,
          // Material's own words too, the way `app.dart` does it: without
          // these a Kiswahili locale throws before anything is painted.
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppStrings.supportedLocales,
        theme: AppTheme.light(),
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => openLink(context, ref, url),
              child: const Text('Go'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
