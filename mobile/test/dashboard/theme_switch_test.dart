import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/app.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// Light or dark, in one tap, beside the bell.
///
/// Profile & settings has offered all three modes by name since the
/// controller existed, and that is still where one is *chosen*. It is four
/// taps away, and the reason somebody reaches for this is almost always the
/// room they are sitting in having changed — which is a thing to switch, not
/// a preference to go and configure.
///
/// The property worth holding is the one the obvious implementation gets
/// wrong. [ThemeMode.system] is the default, so the common case is a phone
/// that is **already dark** in a mode that is neither: a toggle reasoning
/// from its own state answers `dark` there and changes nothing, which reads
/// as a button that does not work. Only the widget being painted knows which
/// theme won.
void main() {
  final AppStrings en = lookupAppStrings(const Locale('en'));

  /// What the platform says, which is what `ThemeMode.system` resolves to.
  void deviceIs(WidgetTester tester, Brightness brightness) {
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  }

  group('the switch in the header', () {
    testWidgets('offers the dark theme while the light one is showing', (
      tester,
    ) async {
      deviceIs(tester, Brightness.light);
      await DashboardHarness.pump(tester);

      // The icon names the destination rather than the present. A sun shown
      // in the light theme is a button most people read as *turn the lights
      // up*; a moon there is an offer.
      expect(find.byIcon(AppIcons.themeToDark), findsOneWidget);
      expect(find.byIcon(AppIcons.themeToLight), findsNothing);
      expect(find.byTooltip(en.themeSwitchToDark), findsOneWidget);
    });

    testWidgets('and sits beside the bell, not somewhere else', (tester) async {
      deviceIs(tester, Brightness.light);
      await DashboardHarness.pump(tester);

      final theme = tester.getCenter(find.byIcon(AppIcons.themeToDark));
      final bell = tester.getCenter(find.byIcon(AppIcons.notifications));

      // Same row, and adjacent: nothing between them horizontally except
      // the gap the header puts between every pair.
      expect(theme.dy, bell.dy);
      expect(bell.dx - theme.dx, lessThan(AppSpacing.minTouchTarget * 2));
    });

    testWidgets('a tap turns the lights down', (tester) async {
      deviceIs(tester, Brightness.light);
      final harness = await DashboardHarness.pump(tester);

      await tester.tap(find.byIcon(AppIcons.themeToDark));
      await tester.pumpAndSettle();

      expect(harness.container.read(themeModeProvider), ThemeMode.dark);
      // And the button now offers the way back.
      expect(find.byIcon(AppIcons.themeToLight), findsOneWidget);
      expect(find.byTooltip(en.themeSwitchToLight), findsOneWidget);
    });

    testWidgets('and a tap on a dark phone turns them up', (tester) async {
      // **The test this exists for.** The mode is `system` and the device is
      // dark, so a toggle reading its own state would set `dark` — the mode
      // it is already rendering — and the screen would not change. Measured
      // here rather than reasoned about, because it looks right in the code.
      deviceIs(tester, Brightness.dark);
      final harness = await DashboardHarness.pump(tester);

      expect(harness.container.read(themeModeProvider), ThemeMode.system);
      expect(find.byIcon(AppIcons.themeToLight), findsOneWidget);

      await tester.tap(find.byIcon(AppIcons.themeToLight));
      await tester.pumpAndSettle();

      expect(harness.container.read(themeModeProvider), ThemeMode.light);
    });

    testWidgets('twice puts it back', (tester) async {
      deviceIs(tester, Brightness.light);
      final harness = await DashboardHarness.pump(tester);

      await tester.tap(find.byIcon(AppIcons.themeToDark));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(AppIcons.themeToLight));
      await tester.pumpAndSettle();

      expect(harness.container.read(themeModeProvider), ThemeMode.light);
    });

    testWidgets('and the header still fits on the narrowest phone', (
      tester,
    ) async {
      // A fourth button in a row that already had three. Icon buttons do not
      // grow with the text scale, but the row they sit in is the one the
      // dashboard gets crowded in first.
      deviceIs(tester, Brightness.light);
      await DashboardHarness.pump(tester, size: DashboardHarness.smallPhone);

      expect(tester.takeException(), isNull);
      expect(find.byIcon(AppIcons.themeToDark), findsOneWidget);
    });
  });

  group('the system bars follow the theme being painted', () {
    /// The app's own overlay, not a `Scaffold`'s.
    ///
    /// Several widgets annotate the region; the one under test is the one
    /// `LifePilotApp` puts in `MaterialApp.builder`, and it is the only one
    /// that sets a navigation bar colour.
    SystemUiOverlayStyle appOverlay(WidgetTester tester) {
      final annotated = tester
          .widgetList<AnnotatedRegion<SystemUiOverlayStyle>>(
            find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
          )
          .where((region) => region.value.systemNavigationBarColor != null);

      expect(annotated, isNotEmpty, reason: 'the app annotates no region');
      return annotated.first.value;
    }

    /// What the app is actually painting with.
    ThemeData painted(WidgetTester tester) =>
        Theme.of(tester.element(find.byType(Scaffold).first));

    for (final (mode, device, wantDark) in <(ThemeMode, Brightness, bool)>[
      (ThemeMode.light, Brightness.light, false),
      (ThemeMode.light, Brightness.dark, false),
      (ThemeMode.dark, Brightness.light, true),
      (ThemeMode.dark, Brightness.dark, true),
      // The two that only `system` can produce, and the reason this group
      // exists: the overlay used to resolve the device brightness itself,
      // in a second copy of the rule `MaterialApp` already applies.
      (ThemeMode.system, Brightness.light, false),
      (ThemeMode.system, Brightness.dark, true),
    ]) {
      testWidgets('$mode on a ${device.name} device', (tester) async {
        deviceIs(tester, device);
        final harness = await DashboardHarness.pump(tester);
        harness.container.read(themeModeProvider.notifier).set(mode);
        await tester.pumpAndSettle();

        final theme = painted(tester);
        expect(
          theme.brightness,
          wantDark ? Brightness.dark : Brightness.light,
          reason: 'the painted theme is not the one $mode asks for',
        );

        final overlay = appOverlay(tester);

        // The bars are painted from the **theme**, which is what makes them
        // tween with it rather than flipping on the first frame.
        expect(overlay.systemNavigationBarColor, theme.scaffoldBackgroundColor);

        // And legible on it: light icons on a dark app, dark on a light one.
        expect(
          overlay.statusBarIconBrightness,
          wantDark ? Brightness.light : Brightness.dark,
        );
        expect(
          overlay.systemNavigationBarIconBrightness,
          wantDark ? Brightness.light : Brightness.dark,
        );
      });
    }
  });

  group('the controller underneath', () {
    test('moves away from the brightness it is given', () {
      // The argument is the whole of this method, so it is worth stating
      // without a widget in the way.
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final theme = container.read(themeModeProvider.notifier);

      theme.toggle(Brightness.dark);
      expect(container.read(themeModeProvider), ThemeMode.light);

      theme.toggle(Brightness.light);
      expect(container.read(themeModeProvider), ThemeMode.dark);
    });

    test('and never answers with the mode already on screen', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final theme = container.read(themeModeProvider.notifier);

      // From every mode, toggling against a dark screen gives light and
      // toggling against a light one gives dark — including from `system`,
      // which is the default and the case that was wrong.
      for (final from in ThemeMode.values) {
        theme.set(from);
        theme.toggle(Brightness.dark);
        expect(container.read(themeModeProvider), ThemeMode.light, reason: '$from');

        theme.set(from);
        theme.toggle(Brightness.light);
        expect(container.read(themeModeProvider), ThemeMode.dark, reason: '$from');
      }
    });
  });
}
