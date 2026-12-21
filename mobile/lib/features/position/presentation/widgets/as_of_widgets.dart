import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/locale_providers.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/time/clock.dart';
import '../../domain/position.dart';
import '../providers/position_providers.dart';
import 'position_widgets.dart';

/// Which date the position is being read for.
///
/// Release 2 Phase J §5. Two chips rather than a date field: *Today* and
/// *a date*, because the question somebody is answering is "now, or
/// then?" and only the second needs a calendar.
///
/// It sits **above** the figures on purpose. A reader who scrolled past
/// it would be looking at March's net worth believing it was today's, and
/// the whole risk of a historical reading is that it looks exactly like a
/// current one.
class AsOfBar extends ConsumerWidget {
  const AsOfBar({this.openedAfter = 0, super.key});

  /// How many records did not exist yet on the date being read.
  final int openedAfter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final finance = context.finance;
    final dates = ref.watch(dateLabelsProvider);
    final asOf = ref.watch(positionAsOfProvider);
    final today = ref.watch(clockProvider)();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(
              AppIcons.calendar,
              size: AppIconSize.sm,
              color: finance.textSecondary,
            ),
            const SizedBox(width: AppSpacing.xs),
            Text(
              strings.positionAsOfTitle,
              style: AppTypography.caption.copyWith(
                color: finance.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Row(
          children: [
            Flexible(
              child: AppChoiceChip(
                label: strings.positionAsOfToday,
                isSelected: asOf == null,
                onTap: () => ref.read(positionAsOfProvider.notifier).clear(),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Flexible(
              child: AppChoiceChip(
                label: asOf == null
                    ? strings.positionAsOfPick
                    : dates.full(asOf),
                isSelected: asOf != null,
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: asOf ?? today,
                    // Sixty years back, which is the engine's own floor
                    // for an effective date — and never forward, because
                    // a position is what was true on a day and a day that
                    // has not happened has none.
                    firstDate: DateTime(today.year - 60),
                    lastDate: today,
                  );
                  if (picked != null) {
                    ref.read(positionAsOfProvider.notifier).read(picked);
                  }
                },
              ),
            ),
          ],
        ),
        if (asOf != null) ...[
          const SizedBox(height: AppSpacing.sm),
          InlineNote(text: strings.positionAsOfNote),
          // §6: a limitation disclosed rather than invented. The records
          // are still in the lists at zero, and this says why one of them
          // reads as nothing — a reader who saw a shorter list would know
          // less, and one who saw a zero with no explanation would
          // mistrust the rest.
          if (openedAfter > 0) ...[
            const SizedBox(height: AppSpacing.xxs),
            InlineNote(text: strings.positionOpenedAfter(openedAfter)),
          ],
        ],
      ],
    );
  }
}

/// The currency every figure is also stated in.
///
/// §8, and offered only where it would do something: a position in one
/// currency needs no conversion, so the hub shows this when there are two
/// or when somebody has already asked.
class ReportingCurrencyBar extends ConsumerWidget {
  const ReportingCurrencyBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final chosen = ref.watch(reportingCurrencyProvider);

    // **The currencies this account actually holds**, plus *each on its
    // own*, rather than all 155.
    //
    // Release 2 Phase L. Converting a position into a currency somebody
    // holds nothing in is a question nobody asks, and a rate for it is a
    // rate nobody has recorded — §5's answer to a missing rate is to
    // disclose it, which is a poor thing to walk somebody into from a
    // picker. The held set comes from the position read, which already
    // returns a total per currency.
    final held = ref
        .watch(financialPositionProvider)
        .value
        ?.totals
        // `CurrencyTotals.currency` is already the ISO code, not a
        // `Currency` — the position payload carries codes.
        .map((one) => one.currency)
        .toSet();

    final options = <String?>[
      null,
      for (final one in Currency.offered)
        if (held == null || held.contains(one.code)) one.code,
    ];

    // A currency already chosen stays on the list even if the account no
    // longer holds it — a picker that cannot show its own value re-picks
    // for the user the moment they open it.
    if (chosen != null && !options.contains(chosen)) options.add(chosen);

    return AppDropdown<String?>(
      label: strings.positionReportIn,
      items: options,
      value: chosen,
      itemLabel: (code) => code ?? strings.positionReportEach,
      onChanged: (picked) {
        final controller = ref.read(reportingCurrencyProvider.notifier);
        if (picked == null) {
          controller.clear();
        } else {
          controller.report(picked);
        }
      },
    );
  }
}

/// Every currency's figures, stated in one.
///
/// Under the originals and never in place of them — §8 asks for the
/// original amount and currency to be preserved, so both are on the
/// screen and a reader can see which is which.
///
/// Three things this says that a bare total would not: which currency
/// each row **came from**, the rate that converted it, and — when a
/// currency has no rate — that there is no combined figure at all. The
/// last is the one that matters: a total that silently dropped the
/// dollars would look exactly like a correct one.
class ConvertedCard extends ConsumerWidget {
  const ConvertedCard({required this.position, super.key});

  final FinancialPosition position;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final finance = context.finance;
    final dates = ref.watch(dateLabelsProvider);
    final combined = position.combined;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            strings.positionCombined,
            style: AppTypography.titleCard.copyWith(color: finance.textPrimary),
          ),
          const SizedBox(height: AppSpacing.sm),

          if (combined != null) ...[
            MoneyText(
              combined.netWorth,
              size: MoneySize.large,
              colorBySign: false,
              color: finance.textPrimary,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              strings.positionNetWorth,
              style: AppTypography.caption.copyWith(
                color: finance.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],

          for (final row in position.converted)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      row.fromCurrency,
                      style: AppTypography.caption.copyWith(
                        color: finance.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  // `Flexible` on the figure, which is Stage 32's remedy:
                  // a `Row` with one `Expanded` child overflows as soon
                  // as the intrinsic one beside it is wider than the row,
                  // and a converted shilling figure is long.
                  Flexible(
                    child: MoneyText(
                      row.netWorth,
                      size: MoneySize.small,
                      colorBySign: false,
                      color: finance.textPrimary,
                      alignment: Alignment.centerRight,
                    ),
                  ),
                ],
              ),
            ),

          // Each pair with no rate, named. §8's *avoid combining
          // different currencies without conversion*: this is why the
          // figure above is missing, said where somebody is looking for
          // it.
          for (final pair in position.unconvertible) ...[
            const SizedBox(height: AppSpacing.sm),
            InlineNote(text: strings.positionUnconvertible(pair.from)),
          ],

          if (position.converted.any((row) => row.wasConverted)) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              strings.positionConvertedNote,
              style: AppTypography.caption.copyWith(
                color: finance.textTertiary,
              ),
            ),
            for (final row in position.converted)
              if (row.rate case final rate?)
                Text(
                  '${row.fromCurrency} · '
                  '${Money(rate.fromMinor, currency: _currencyOf(row.fromCurrency)).format()}'
                  ' = '
                  '${Money(rate.toMinor, currency: combined?.netWorth.currency ?? Currency.tzs).format()}'
                  ' · ${dates.full(rate.effectiveOn)}',
                  style: AppTypography.caption.copyWith(
                    color: finance.textTertiary,
                  ),
                ),
          ],
        ],
      ),
    );
  }

  /// The currency for [code].
  ///
  /// `Currency.byCode` since Release 2 Phase L — one lookup rather than a
  /// loop per call site, and an unknown code comes back as itself rather
  /// than wearing the shilling's symbol.
  static Currency _currencyOf(String code) => Currency.byCode(code);
}
