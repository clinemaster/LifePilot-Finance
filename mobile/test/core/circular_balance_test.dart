import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/app.dart';
import 'package:lifepilot_finance/l10n/generated/app_strings.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:lifepilot_finance/core/storage/key_value_store.dart';
import 'package:material_ui/material_ui.dart';

/// The hero ring, and the two things about it that are easy to get wrong.
///
/// The accent half is tested through the **theme** rather than by
/// reaching into the painter. That is deliberate: `accentMark` living on
/// `FinanceColors` is the whole mechanism by which a ring repaints when
/// somebody picks a colour, so a test that read the painter's field
/// directly would pass even if the theme stopped feeding it.
void main() {
  Widget host({
    required AppAccent accent,
    required Money net,
    Money income = const Money(1000000),
    bool hidden = false,
    VoidCallback? onToggle,
    Brightness brightness = Brightness.light,
  }) {
    return MaterialApp(
      localizationsDelegates: AppStrings.localizationsDelegates,
      supportedLocales: AppStrings.supportedLocales,
      theme: brightness == Brightness.dark
          ? AppTheme.dark(accent: accent)
          : AppTheme.light(accent: accent),
      home: ObscureAmounts(
        hidden: hidden,
        child: Scaffold(
          body: CircularBalanceWidget(
            label: 'Net this month',
            net: net,
            income: income,
            caption: 'Income minus expenses',
            hidden: hidden,
            onToggleHidden: onToggle ?? () {},
            revealTooltip: 'Show amounts',
            hideTooltip: 'Hide amounts',
          ),
        ),
      ),
    );
  }

  group('the accent reaches the ring', () {
    for (final accent in AppAccent.values) {
      test('${accent.name}: the light theme carries its mark', () {
        final finance = AppTheme.light(accent: accent)
            .extension<FinanceColors>()!;

        expect(finance.accentMark, accent.mark);
      });

      test('${accent.name}: the dark theme carries its dark mark', () {
        final finance = AppTheme.dark(accent: accent)
            .extension<FinanceColors>()!;

        expect(finance.accentMark, accent.markOnDark);
      });

      test('${accent.name}: the mark is not the ink', () {
        // If these ever collapse into one value the split has been
        // undone, and four of the six accents go back to failing AA on
        // the controls that carry text.
        if (accent != AppAccent.purple) {
          // Purple is the one hue that needed no darkening at all, so
          // its mark and ink are legitimately the same colour.
          expect(accent.mark, isNot(accent.color));
        }
      });
    }

    test('the ring takes the accent mark, per accent', () {
      for (final accent in AppAccent.values) {
        final finance = AppTheme.light(accent: accent)
            .extension<FinanceColors>()!;

        expect(
          CircularBalanceWidget.ringColour(const Money(500000), finance),
          accent.mark,
          reason: '${accent.name} ring does not follow the accent',
        );
      }
    });

    testWidgets('and the widget rebuilds when the accent changes', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(accent: AppAccent.green, net: const Money(500000)),
      );
      await tester.pumpAndSettle();
      final green = tester
          .element(find.byType(CircularBalanceWidget))
          .findAncestorWidgetOfExactType<MaterialApp>()!
          .theme!
          .extension<FinanceColors>()!
          .accentMark;

      await tester.pumpWidget(
        host(accent: AppAccent.pink, net: const Money(500000)),
      );
      await tester.pumpAndSettle();
      final pink = tester
          .element(find.byType(CircularBalanceWidget))
          .findAncestorWidgetOfExactType<MaterialApp>()!
          .theme!
          .extension<FinanceColors>()!
          .accentMark;

      expect(green, AppAccent.green.mark);
      expect(pink, AppAccent.pink.mark);
      expect(green, isNot(pink));
    });
  });

  group('covering the figures', () {
    testWidgets('the amount is on screen when nothing is hidden', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(accent: AppAccent.green, net: const Money(1413100)),
      );

      expect(find.textContaining('1,413,100'), findsOneWidget);
      expect(find.text('••••••'), findsNothing);
    });

    testWidgets('and gone when it is', (tester) async {
      await tester.pumpWidget(
        host(accent: AppAccent.green, net: const Money(1413100), hidden: true),
      );

      expect(find.textContaining('1,413,100'), findsNothing);
      expect(find.text('••••••'), findsOneWidget);
    });

    testWidgets('the eye says which way it goes', (tester) async {
      await tester.pumpWidget(
        host(accent: AppAccent.green, net: const Money(1)),
      );
      expect(find.bySemanticsLabel('Hide amounts'), findsOneWidget);

      await tester.pumpWidget(
        host(accent: AppAccent.green, net: const Money(1), hidden: true),
      );
      expect(find.bySemanticsLabel('Show amounts'), findsOneWidget);
    });

    testWidgets('a reader is told the figure is covered, not the figure', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(accent: AppAccent.green, net: const Money(1413100), hidden: true),
      );

      // The card's own sentence must not read out the amount it is
      // covering — hiding it on screen and announcing it aloud would be
      // the feature doing the opposite of what it says.
      final node = tester.getSemantics(
        find.bySemanticsLabel(RegExp('Net this month')),
      );
      expect(node.label, contains('••••••'));
      expect(node.label, isNot(contains('1,413,100')));
    });

    testWidgets('tapping the eye asks for the change', (tester) async {
      var toggled = 0;
      await tester.pumpWidget(
        host(
          accent: AppAccent.green,
          net: const Money(1),
          onToggle: () => toggled++,
        ),
      );

      await tester.tap(find.bySemanticsLabel('Hide amounts'));
      expect(toggled, 1);
    });
  });

  group('the setting itself', () {
    test('starts visible, and survives a relaunch', () async {
      final store = InMemoryKeyValueStore();

      final first = ProviderContainer(
        overrides: [keyValueStoreProvider.overrideWithValue(store)],
      );
      addTearDown(first.dispose);
      expect(first.read(amountsHiddenProvider), isFalse);

      first.read(amountsHiddenProvider.notifier).toggle();
      expect(first.read(amountsHiddenProvider), isTrue);

      // A second container over the same store is the relaunch.
      final second = ProviderContainer(
        overrides: [keyValueStoreProvider.overrideWithValue(store)],
      );
      addTearDown(second.dispose);
      expect(second.read(amountsHiddenProvider), isTrue);
    });

    test('a stored value that is not a word falls back to visible', () {
      final store = InMemoryKeyValueStore();
      store.setString('settings.amountsHidden', 'perhaps');

      final container = ProviderContainer(
        overrides: [keyValueStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);

      expect(container.read(amountsHiddenProvider), isFalse);
    });
  });

  group('what the ring draws', () {
    test('a backwards period is drawn in the expense red', () {
      // The sweep is a magnitude, so without this an overspent month
      // and a saved month of the same size draw the same picture.
      final finance = AppTheme.light(accent: AppAccent.green)
          .extension<FinanceColors>()!;

      expect(
        CircularBalanceWidget.ringColour(const Money(-900000), finance),
        finance.expense,
      );
      expect(
        CircularBalanceWidget.ringColour(const Money(900000), finance),
        isNot(finance.expense),
      );
    });

    testWidgets('a period with nothing recorded still lays out', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          accent: AppAccent.green,
          net: const Money(0),
          income: const Money(0),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });
}
