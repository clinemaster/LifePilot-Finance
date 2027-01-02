import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// The toggle, and the three defects it exists to prevent.
///
/// Twelve call sites drove **async** work straight from `Switch.onChanged` —
/// a permission prompt, a settings write. That is fine on a fast connection
/// and wrong on a slow one: the thumb does not move until the work finishes,
/// a second tap sends a second request, and a failure leaves the switch
/// showing whatever the caller last rebuilt it with.
///
/// Each of those is a test here, because none of them is visible in a
/// screenshot and all three only appear when something is slow.
void main() {
  /// The switch inside just enough app to have a theme.
  Future<void> pump(
    WidgetTester tester, {
    required bool value,
    FutureOr<void> Function(bool)? onChanged,
    String? label,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: Center(
          child: AppSwitch(
            value: value,
            onChanged: onChanged,
            semanticLabel: label,
          ),
        ),
      ),
    ),
  );

  /// Where the thumb is, as a fraction of its travel. Read off the laid-out
  /// geometry rather than from state, because the point of the widget is
  /// what somebody sees.
  double thumbAt(WidgetTester tester) {
    final track = tester.getRect(find.byType(AppSwitch));
    final thumb = tester.getRect(
      find.descendant(
        of: find.byType(AppSwitch),
        matching: find.byWidgetPredicate(
          (w) => w is Container && w.decoration is BoxDecoration &&
              (w.decoration! as BoxDecoration).shape == BoxShape.circle,
        ),
      ),
    );
    return (thumb.center.dx - track.left) / track.width;
  }

  group('what it shows', () {
    testWidgets('off sits left, on sits right', (tester) async {
      await pump(tester, value: false, onChanged: (_) {});
      await tester.pumpAndSettle();
      final off = thumbAt(tester);

      await pump(tester, value: true, onChanged: (_) {});
      await tester.pumpAndSettle();

      expect(off, lessThan(thumbAt(tester)));
    });

    testWidgets('a value changed elsewhere animates rather than jumps', (
      tester,
    ) async {
      // A sync, another screen, a revert. The widget is rebuilt with a new
      // value and nobody tapped it.
      await pump(tester, value: false, onChanged: (_) {});
      await tester.pumpAndSettle();

      await pump(tester, value: true, onChanged: (_) {});
      await tester.pump(const Duration(milliseconds: 1));
      final midway = thumbAt(tester);
      await tester.pumpAndSettle();

      expect(midway, lessThan(thumbAt(tester)));
    });
  });

  group('while the work is running', () {
    testWidgets('the thumb moves on the tap, not on the answer', (
      tester,
    ) async {
      // **The defect this widget exists for.** The caller still says
      // `false` — it has not been told yet — and the thumb must already
      // have moved.
      final slow = Completer<void>();
      await pump(tester, value: false, onChanged: (_) => slow.future);
      await tester.pumpAndSettle();
      final before = thumbAt(tester);

      await tester.tap(find.byType(AppSwitch));
      await tester.pumpAndSettle();

      expect(thumbAt(tester), greaterThan(before));

      slow.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('a second tap sends nothing', (tester) async {
      final slow = Completer<void>();
      var asked = 0;
      await pump(tester, value: false, onChanged: (_) {
        asked++;
        return slow.future;
      });

      await tester.tap(find.byType(AppSwitch));
      await tester.pump();
      await tester.tap(find.byType(AppSwitch));
      await tester.tap(find.byType(AppSwitch));
      await tester.pumpAndSettle();

      expect(asked, 1, reason: 'taps while in flight must not duplicate');

      slow.complete();
      await tester.pumpAndSettle();
    });
  });

  group('when it settles', () {
    testWidgets('a failure hands the thumb back to the caller', (
      tester,
    ) async {
      // How a failure actually looks from here: the screen catches its own
      // error, shows its own message, and **leaves its value alone**. The
      // switch is then showing an optimistic `true` over a caller that
      // still says `false`, and has to give the thumb back.
      //
      // The handler does not rethrow, because no caller in this app does —
      // they all `try`/`catch` and call `AppSnackbar.error`. A throw from
      // here escapes the gesture callback as an unhandled async error,
      // which is a zone error rather than feedback to anybody; `onChanged`
      // owns its failures, and the widget's docstring says so.
      var failed = false;
      await pump(tester, value: false, onChanged: (_) async {
        await Future<void>.delayed(Duration.zero);
        failed = true; // the write was refused, and the screen said so
      });
      await tester.pumpAndSettle();
      final before = thumbAt(tester);

      await tester.tap(find.byType(AppSwitch));
      await tester.pumpAndSettle();

      expect(failed, isTrue);
      expect(
        thumbAt(tester),
        before,
        reason: 'the caller never moved, so neither may the thumb',
      );
    });

    testWidgets('a success leaves the caller in charge', (tester) async {
      // The caller rebuilds with the new value, and the thumb stays put
      // rather than flicking back and forward.
      var value = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => Center(
                child: AppSwitch(
                  value: value,
                  onChanged: (wanted) async => setState(() => value = wanted),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final off = thumbAt(tester);

      await tester.tap(find.byType(AppSwitch));
      await tester.pumpAndSettle();

      expect(value, isTrue);
      expect(thumbAt(tester), greaterThan(off));
    });
  });

  group('when it cannot be used', () {
    testWidgets('a null handler is visibly different, not just inert', (
      tester,
    ) async {
      // An off switch and an unusable one must not look identical — the
      // one state a toggle may not be ambiguous about.
      await pump(tester, value: false, onChanged: null);
      await tester.pumpAndSettle();

      final dimmed = tester.widget<Opacity>(
        find.descendant(
          of: find.byType(AppSwitch),
          matching: find.byType(Opacity),
        ),
      );
      expect(dimmed.opacity, lessThan(1));
    });

    testWidgets('and tapping it does nothing at all', (tester) async {
      await pump(tester, value: false, onChanged: null);
      await tester.pumpAndSettle();
      final before = thumbAt(tester);

      await tester.tap(find.byType(AppSwitch), warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(thumbAt(tester), before);
    });
  });

  group('accessibility', () {
    testWidgets('it is announced as a toggle, in its current state', (
      tester,
    ) async {
      await pump(tester, value: true, onChanged: (_) {}, label: 'Reminders');
      await tester.pumpAndSettle();

      // The matcher rather than reading flags off the node: the flag
      // accessors have changed shape twice in recent Flutter (`hasFlag`
      // deprecated, `flagsCollection` returning a `Tristate`), and this
      // is the stable way to ask the same question. `isSemantics` and not
      // `containsSemantics`, which this SDK deprecates, and not
      // `matchesSemantics`, which defaults every flag it is not given to
      // false and would assert the absence of flags this test is not about.
      expect(
        tester.getSemantics(find.byType(AppSwitch)),
        isSemantics(
          label: 'Reminders',
          isToggled: true,
          isEnabled: true,
          hasToggledState: true,
          // On the *same* node as the state. A screen reader that is told
          // a thing is on, by a node it cannot activate, has been told
          // half of it — and this app has had that defect once already,
          // in a settings row that merged its semantics for a row which
          // opens something rather than one whose control is the row.
          hasTapAction: true,
        ),
      );
    });

    testWidgets('and is big enough to hit', (tester) async {
      await pump(tester, value: false, onChanged: (_) {});
      await tester.pumpAndSettle();

      final box = tester.getRect(find.byType(AppSwitch));
      expect(box.height, greaterThanOrEqualTo(AppSpacing.minTouchTarget));
      expect(box.width, greaterThanOrEqualTo(AppSpacing.minTouchTarget));
    });
  });

  // The cases above describe one widget. This is the part that keeps the
  // app having only one, which is the reason the widget was written: twelve
  // call sites had drifted into three different toggle shapes, and nothing
  // said they were supposed to agree. Every fix above is undone by a
  // thirteenth `Switch.adaptive` that nobody notices in review.
  group('and nothing else in lib toggles', () {
    /// `Switch`, `Switch.adaptive`, `SwitchListTile`, `CupertinoSwitch` —
    /// Material's toggles, each of which this component replaces.
    ///
    /// The lookbehind is what makes this a gate rather than a nuisance:
    /// the app has an `AppSwitch`, a `_ThemeSwitch` and an
    /// `_AutoconfirmSwitch`, and a bare substring search would report all
    /// three for ever, which is how a gate gets commented out.
    final banned = RegExp(
      r'(?<![A-Za-z0-9_$])(Switch\s*[(.]|SwitchListTile|CupertinoSwitch)',
    );

    /// The component itself, whose docstring has to be able to name the
    /// thing it replaces.
    const exempt = <String>{'lib/core/widgets/app_inputs.dart'};

    test('uses a Material switch', () {
      final offenders = <String>[];

      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final path = entity.path.split(Platform.pathSeparator).join('/');
        if (exempt.contains(path)) continue;
        // Generated localizations are not hand-written code.
        if (path.contains('/l10n/generated/')) continue;

        final lines = entity.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          if (banned.hasMatch(lines[i])) {
            offenders.add('$path:${i + 1}: ${lines[i].trim()}');
          }
        }
      }

      expect(
        offenders,
        isEmpty,
        reason:
            'Use AppSwitch. A Material switch renders what it is handed, so '
            'a screen wiring one to an async write gets all three defects '
            'this file exists to prevent.',
      );
    });

    test('and the exemption still names a file', () {
      // An exemption pointing at a file that has moved is one that has
      // silently stopped gating.
      for (final path in exempt) {
        expect(File(path).existsSync(), isTrue, reason: path);
      }
    });
  });
}
