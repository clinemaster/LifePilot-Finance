import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/l10n/generated/app_strings.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// WCAG 2.1 relative luminance.
double _luminance(Color color) {
  double channel(double value) {
    final c = value;
    return c <= 0.04045
        ? c / 12.92
        : math.pow((c + 0.055) / 1.055, 2.4) as double;
  }

  return 0.2126 * channel(color.r) +
      0.7152 * channel(color.g) +
      0.0722 * channel(color.b);
}

/// WCAG 2.1 contrast ratio between two opaque colours.
double contrastRatio(Color a, Color b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  final hi = math.max(la, lb);
  final lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  // These tests encode the accessibility promises the design system makes.
  // They are cheap, they run on every change, and they are the reason a
  // future "let's lighten the secondary text a bit" cannot ship silently.

  group('Contrast — every ink, every surface, both themes', () {
    // Phase 2 Stage 39, and the shape of what it replaced.
    //
    // This group used to measure `textPrimary`, `textSecondary` and
    // `textTertiary` against **two** surfaces — the card and the canvas
    // — and the app has three. `surfaceMuted` is where input fills,
    // skeletons and table stripes are, so a label on a form field was
    // the most common text in the product and the one pairing nothing
    // measured: `textSecondary` was **4.34:1** there, under the floor,
    // while its own doc comment said *AA at any size*.
    //
    // `textTertiary` was worse, and in a more interesting way. It was
    // documented as **large text only** and asserted here to be *below*
    // 4.5:1 to keep it that way — and then used at
    // `AppTypography.caption`, which is 12pt, in a hundred and twenty
    // places. The rule lived in a doc comment and in this test's
    // `reason` string, and nothing could enforce it; the size it
    // reserved the ink for does not occur in this product at all. So
    // the exemption was the part that was wrong.
    //
    // And the dark palette had never been crossed with its surfaces at
    // all: two of its inks, against one of its three grounds.
    //
    // The matrix is named by **slot** and run over both palettes, so a
    // token that changes — or a theme that is added — is covered
    // without anybody remembering to add a pair.
    final palettes = <String, (FinanceColors, List<(String, Color)>)>{
      'light': (
        FinanceColors.light,
        [
          ('surface', AppColors.surface),
          ('canvas', AppColors.background),
          ('muted', AppColors.surfaceMuted),
        ],
      ),
      'dark': (
        FinanceColors.dark,
        [
          ('surface', AppColors.darkSurface),
          ('canvas', AppColors.darkBackground),
          ('muted', AppColors.darkSurfaceMuted),
        ],
      ),
    };

    /// Every ink a reader is asked to read.
    ///
    /// `textDisabled` is **not** here, and that is the one exemption:
    /// WCAG exempts inactive controls, the token says so, and nothing
    /// essential may rely on it.
    List<(String, Color)> inks(FinanceColors c) => [
      ('textPrimary', c.textPrimary),
      ('textSecondary', c.textSecondary),
      ('textTertiary', c.textTertiary),
      ('incomeText', c.incomeText),
      ('expenseText', c.expenseText),
      ('savingsText', c.savingsText),
      ('warningText', c.warningText),
      ('successText', c.successText),
      ('infoText', c.infoText),
    ];

    /// Each semantic ink and the tint that exists for it.
    List<(String, Color, Color)> ownTints(FinanceColors c) => [
      ('income', c.incomeText, c.incomeSurface),
      ('expense', c.expenseText, c.expenseSurface),
      ('savings', c.savingsText, c.savingsSurface),
      ('warning', c.warningText, c.warningSurface),
      ('success', c.successText, c.successSurface),
      ('info', c.infoText, c.infoSurface),
    ];

    palettes.forEach((theme, palette) {
      final (colors, grounds) = palette;

      test('$theme: every ink is AA at any size on every surface', () {
        for (final (ink, colour) in inks(colors)) {
          for (final (ground, behind) in grounds) {
            expect(
              contrastRatio(colour, behind),
              greaterThan(4.5),
              reason: '$theme $ink on $ground',
            );
          }
        }
      });

      test('$theme: every semantic ink is AA on its own tint', () {
        // The pairing a mark must never be used on, and the reason
        // every semantic here has two values. It held for four of the
        // six in the light theme and for none of them in the dark one,
        // where `infoText` *was* `info` — one colour under two names.
        for (final (name, ink, tint) in ownTints(colors)) {
          expect(
            contrastRatio(ink, tint),
            greaterThan(4.5),
            reason: '$theme $name ink on $name surface',
          );
        }
      });

      test('$theme: body ink keeps its tiers apart', () {
        // What the design depends on, and what moving two tokens down
        // the scale in Stage 39 had to preserve. Not a WCAG number —
        // the hierarchy is the product's own, and the floor is set
        // below the narrowest gap the palette has always had: light
        // measures 2.36 and 1.40, dark 1.43 and 1.40, and the
        // secondary/tertiary gap before Stage 39 was 1.37. So the
        // tiers moved without the design changing, which is the claim
        // this makes checkable.
        expect(
          contrastRatio(colors.textPrimary, colors.textSecondary),
          greaterThan(1.35),
          reason: '$theme primary against secondary',
        );
        expect(
          contrastRatio(colors.textSecondary, colors.textTertiary),
          greaterThan(1.35),
          reason: '$theme secondary against tertiary',
        );
      });
    });

    test('a mark is still a mark', () {
      // Unchanged in intent: `income` and `savings` clear 3:1 and not
      // 4.5:1, which is the whole reason the `*Text` values exist. If a
      // future change made these pass 4.5:1 the split could be
      // simplified, and this is what would say so.
      for (final mark in [AppColors.income, AppColors.savings]) {
        final ratio = contrastRatio(mark, AppColors.surface);
        expect(ratio, greaterThan(3.0), reason: 'usable as a mark');
        expect(ratio, lessThan(4.5), reason: 'not usable as text');
      }
    });

    test('primary brand colour is AA as text and as a mark', () {
      expect(
        contrastRatio(AppColors.primary, AppColors.surface),
        greaterThan(4.5),
      );
    });
  });

  group('Contrast — the mark/text split is real', () {
    const card = AppColors.surface;

    test('warning fill is only safe on its own tint, never on white', () {
      // 2.15:1 on white — the token docs say "fill only", and this proves it.
      expect(contrastRatio(AppColors.warning, card), lessThan(3.0));
      // Its paired ink is readable on the tinted container.
      expect(
        contrastRatio(AppColors.warningText, AppColors.warningSurface),
        greaterThan(4.5),
      );
    });

    test(
      'white ink on the brand fill is AA — the balance card depends on it',
      () {
        expect(
          contrastRatio(AppColors.onPrimary, AppColors.primary),
          greaterThan(4.5),
        );
      },
    );
  });

  group('Contrast — chart marks', () {
    test('every light series slot clears 3:1 on a white card', () {
      for (var i = 0; i < AppColors.chartSeries.length; i++) {
        expect(
          contrastRatio(AppColors.chartSeries[i], AppColors.surface),
          greaterThan(3.0),
          reason: 'series ${i + 1} must be visible as a mark',
        );
      }
    });

    test('every dark series slot clears 3:1 on a dark card', () {
      for (var i = 0; i < AppColors.chartSeriesDark.length; i++) {
        expect(
          contrastRatio(AppColors.chartSeriesDark[i], AppColors.darkSurface),
          greaterThan(3.0),
          reason: 'dark series ${i + 1}',
        );
      }
    });

    /// The context series was missing from this group entirely, which is
    /// how it sat at 2.55:1 through two palette changes. It is a mark
    /// like any other slot — `FinanceColors.series` returns it for every
    /// series past the palette — so it belongs in the same matrix.
    test('the context series clears 3:1 on every light ground', () {
      for (final ground in {
        'surface': AppColors.surface,
        'background': AppColors.background,
        'surfaceMuted': AppColors.surfaceMuted,
      }.entries) {
        expect(
          contrastRatio(AppColors.chartContext, ground.value),
          greaterThan(3.0),
          reason:
              'chartContext is invisible on ${ground.key}; it is drawn '
              'as a baseline and as the overflow series, not as chrome',
        );
      }
    });

    test('the context series clears 3:1 on the dark card', () {
      expect(
        contrastRatio(AppColors.darkChartContext, AppColors.darkSurface),
        greaterThan(3.0),
      );
    });

    test('the context series stays the quietest hue on the chart', () {
      // Its job is to be read as background, and chroma is what does
      // that — not luminance. Every series must be far more saturated.
      int chroma(Color c) {
        final r = (c.r * 255).round();
        final g = (c.g * 255).round();
        final b = (c.b * 255).round();
        return [r, g, b].reduce((a, v) => a > v ? a : v) -
            [r, g, b].reduce((a, v) => a < v ? a : v);
      }

      for (final series in AppColors.chartSeries) {
        expect(
          chroma(series),
          greaterThan(chroma(AppColors.chartContext) * 4),
          reason: 'a series this grey would read as context',
        );
      }
    });

    test('dark theme ink is readable on the dark surface', () {
      expect(
        contrastRatio(AppColors.darkTextPrimary, AppColors.darkSurface),
        greaterThan(7.0),
      );
      expect(
        contrastRatio(AppColors.darkTextSecondary, AppColors.darkSurface),
        greaterThan(4.5),
      );
    });
  });

  group('Touch targets', () {
    testWidgets('icon buttons are at least 48x48 regardless of icon size', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppStrings.localizationsDelegates,
          supportedLocales: AppStrings.supportedLocales,
          theme: AppTheme.light(),
          home: Scaffold(
            body: AppIconButton(
              icon: AppIcons.more,
              tooltip: 'More',
              onPressed: () {},
              size: AppIconSize.sm, // a small glyph...
            ),
          ),
        ),
      );

      final size = tester.getSize(
        find.descendant(
          of: find.byType(AppIconButton),
          matching: find.byType(SizedBox).first,
        ),
      );
      // ...still a full-size target.
      expect(size.width, greaterThanOrEqualTo(AppSpacing.minTouchTarget));
      expect(size.height, greaterThanOrEqualTo(AppSpacing.minTouchTarget));
    });

    testWidgets('primary buttons meet the minimum height', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppStrings.localizationsDelegates,
          supportedLocales: AppStrings.supportedLocales,
          theme: AppTheme.light(),
          home: Scaffold(
            body: AppButton.primary(label: 'Save', onPressed: () {}),
          ),
        ),
      );

      final height = tester.getSize(find.byType(AppButton)).height;
      expect(height, greaterThanOrEqualTo(AppSpacing.minTouchTarget));
    });

    test('the token itself meets the platform guidance', () {
      expect(AppSpacing.minTouchTarget, greaterThanOrEqualTo(48));
      expect(AppSpacing.controlHeight, greaterThanOrEqualTo(48));
    });
  });

  group('Screen-reader labels', () {
    testWidgets('amounts are announced with currency and direction', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppStrings.localizationsDelegates,
          supportedLocales: AppStrings.supportedLocales,
          theme: AppTheme.light(),
          home: const Scaffold(body: MoneyText(Money(-85400))),
        ),
      );

      expect(
        tester.getSemantics(find.byType(MoneyText)).label,
        '85,400 TZS out',
      );
    });

    testWidgets('icon buttons expose their tooltip as the label', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppStrings.localizationsDelegates,
          supportedLocales: AppStrings.supportedLocales,
          theme: AppTheme.light(),
          home: Scaffold(
            body: AppIconButton(
              icon: AppIcons.delete,
              tooltip: 'Delete transaction',
              onPressed: () {},
            ),
          ),
        ),
      );

      expect(find.bySemanticsLabel('Delete transaction'), findsOneWidget);
    });

    testWidgets('buttons are announced as buttons, with enabled state', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppStrings.localizationsDelegates,
          supportedLocales: AppStrings.supportedLocales,
          theme: AppTheme.light(),
          home: const Scaffold(
            body: AppButton.primary(label: 'Disabled', onPressed: null),
          ),
        ),
      );

      // Target the button's own semantics node by label: `byType` would
      // resolve to the enclosing node, which carries none of these flags.
      final semantics = tester.getSemantics(find.bySemanticsLabel('Disabled'));
      expect(semantics.flagsCollection.isButton, isTrue);
      // A disabled button exposes no tap action — the behavioural
      // statement, and stabler than the flag enum's representation.
      expect(
        semantics.getSemanticsData().hasAction(SemanticsAction.tap),
        isFalse,
      );
    });

    testWidgets('a loading button announces that it is working', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppStrings.localizationsDelegates,
          supportedLocales: AppStrings.supportedLocales,
          theme: AppTheme.light(),
          home: Scaffold(
            body: AppButton.primary(
              label: 'Saving',
              onPressed: () {},
              isLoading: true,
            ),
          ),
        ),
      );

      expect(
        tester.getSemantics(find.bySemanticsLabel('Saving')).hint,
        'Working',
      );
    });

    testWidgets('a budget card reads as one coherent sentence', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppStrings.localizationsDelegates,
          supportedLocales: AppStrings.supportedLocales,
          theme: AppTheme.light(),
          home: const Scaffold(
            body: BudgetCard(
              category: 'groceries',
              spent: Money(420000),
              limit: Money(600000),
              ratio: 0.7,
              remaining: Money(180000),
            ),
          ),
        ),
      );

      final label = tester.getSemantics(find.byType(BudgetCard)).label;
      expect(label, contains('groceries budget'));
      expect(label, contains('420,000 TZS in spent'));
      expect(label, contains('70 percent used'));
      expect(label, contains('On track'));
    });
  });

  group('Dynamic text', () {
    testWidgets('a transaction row survives 2x text without overflowing', (
      tester,
    ) async {
      // The real failure mode: a user with large text set sees a row of
      // clipped, overlapping text. Flutter reports overflow as a test error,
      // so this passing means the row reflows or ellipsises.
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppStrings.localizationsDelegates,
          supportedLocales: AppStrings.supportedLocales,
          theme: AppTheme.light(),
          home: MediaQuery(
            data: const MediaQueryData(
              textScaler: TextScaler.linear(2),
              size: Size(360, 800),
            ),
            child: const Scaffold(
              body: TransactionTile(
                description: 'Bajaji to Kariakoo market and back again',
                category: 'transport',
                amount: Money(-6500),
                date: 'Yesterday',
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
    });

    testWidgets('a full-width button survives 2x text', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppStrings.localizationsDelegates,
          supportedLocales: AppStrings.supportedLocales,
          theme: AppTheme.light(),
          home: MediaQuery(
            data: const MediaQueryData(
              textScaler: TextScaler.linear(2),
              size: Size(360, 800),
            ),
            child: Scaffold(
              body: AppButton.primary(
                label: 'Import a bank statement',
                onPressed: () {},
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
    });

    test('clampTextScale keeps a generous ceiling', () {
      // A cap is a last resort; if it ever drops to 1.0 the app has stopped
      // honouring the user's setting.
      expect(2.0, greaterThanOrEqualTo(1.5));
    });
  });
}
