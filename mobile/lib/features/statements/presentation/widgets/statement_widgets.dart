import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/time/clock.dart';
import '../../domain/statement.dart';
import '../../domain/statement_labels.dart';
import '../providers/statement_providers.dart';

/// Choosing the window a statement covers (§5).
///
/// ## One control for six shapes
///
/// §5 asks for monthly, quarterly, half-yearly and annual statements, a
/// custom month-to-month span, arbitrary dates, and spans that cross a
/// year or cover several consecutive ones. That is one parameter on the
/// wire and it is one control here: a row of chips for the shape, then
/// either a stepper or two date fields.
///
/// A stepper rather than a date picker for the four anchored kinds,
/// because *last month* is the thing people actually ask for and opening
/// a calendar to express it is three taps for one idea. The anchored
/// kinds are the only ones that can step: a custom range has no natural
/// next one, and guessing would silently change what somebody asked for.
class StatementPeriodSelector extends ConsumerWidget {
  const StatementPeriodSelector({super.key, this.period});

  /// The window the server resolved, shown as the heading. Null before
  /// the first answer, when the chips are all a reader needs.
  final StatementPeriod? period;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final finance = context.finance;
    final request = ref.watch(statementRequestProvider);
    final control = ref.read(statementRequestProvider.notifier);
    final today = ref.watch(clockProvider)();
    final dates = DateLabels.of(context);
    final anchored = StatementPeriods.isAnchored(request.period);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final kind in StatementPeriods.ids)
                AppChoiceChip(
                  label: StatementLabels.period(strings, kind),
                  isSelected: request.period == kind,
                  onTap: () => control.choose(kind, today: today),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),

          if (anchored)
            Row(
              children: [
                AppIconButton(
                  icon: AppIcons.back,
                  tooltip: strings.stmtPeriodPrevious,
                  onPressed: () => control.step(-1),
                ),
                Expanded(
                  child: Text(
                    period == null
                        ? dates.monthAndYear(request.anchor ?? today)
                        : '${dates.short(period!.start)} – '
                              '${dates.short(period!.end)}',
                    textAlign: TextAlign.center,
                    style: AppTypography.titleCard,
                  ),
                ),
                AppIconButton(
                  icon: AppIcons.forward,
                  tooltip: strings.stmtPeriodNext,
                  onPressed: () => control.step(1),
                ),
              ],
            )
          else ...[
            // Two fields rather than a range picker, because the two edges
            // are independent: somebody changing only the end of a span
            // should not have to re-choose the start.
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: DateField(
                    label: strings.stmtPeriodFrom,
                    value: request.from == null
                        ? null
                        : dates.short(request.from!),
                    // A statement may cover a period that has not finished
                    // — §5's own example selects July to December in
                    // November — so the picker is not bounded by today.
                    lastDate: DateTime(today.year + 1, 12, 31),
                    onChanged: control.rangeFrom,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: DateField(
                    label: strings.stmtPeriodTo,
                    value: request.to == null ? null : dates.short(request.to!),
                    lastDate: DateTime(today.year + 1, 12, 31),
                    onChanged: control.rangeTo,
                  ),
                ),
              ],
            ),
            if (request.period == StatementPeriods.months) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                strings.stmtWholeMonths,
                style: AppTypography.caption.copyWith(
                  color: finance.textSecondary,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// What a reader has to know before trusting the totals (§10).
///
/// ## It is never collapsed and never a badge
///
/// §10 asks for missing information to be *identified*, and a note folded
/// behind a tap is one a reader can finish the statement without seeing.
/// The serious one — a ledger that does not balance — is lifted out above
/// the figures in its own warning, because that is the only one that makes
/// the statement itself provisional rather than merely incomplete.
class StatementNotes extends StatelessWidget {
  const StatementNotes({required this.notes, super.key});

  final List<StatementNote> notes;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final finance = context.finance;
    if (notes.isEmpty) return const SizedBox.shrink();

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(strings.stmtNotesTitle, style: AppTypography.titleCard),
          const SizedBox(height: AppSpacing.sm),
          for (final note in notes) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  note.isSerious ? AppIcons.warning : AppIcons.info,
                  size: AppIconSize.sm,
                  color: note.isSerious
                      ? finance.warningText
                      : finance.infoText,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    StatementLabels.note(strings, note),
                    style: AppTypography.bodySmall.copyWith(
                      color: finance.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            if (note != notes.last) const SizedBox(height: AppSpacing.sm),
          ],
        ],
      ),
    );
  }
}

/// The banner above a statement whose books do not balance.
class StatementUnreliableBanner extends StatelessWidget {
  const StatementUnreliableBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final finance = context.finance;

    return AppCard(
      child: Row(
        children: [
          Icon(
            AppIcons.warning,
            size: AppIconSize.md,
            color: finance.warningText,
          ),
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.stmtUnreliable,
                  style: AppTypography.titleCard.copyWith(
                    color: finance.warningText,
                  ),
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  strings.stmtNoteOutOfBalance,
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One line of a statement: a label on the left, a figure on the right.
///
/// `is_total` and `depth` are the renderer's two pieces of
/// financial-statement convention, and they are the same two here: a
/// total is bold with a rule above it, and a category sits indented under
/// its section. The exported PDF and this screen agree because both read
/// the same shape, not because somebody kept them in step.
class StatementFigureRow extends StatelessWidget {
  const StatementFigureRow({
    required this.label,
    required this.amount,
    super.key,
    this.depth = 0,
    this.isTotal = false,
    this.caption,
    this.onTap,
    this.trailing,
    this.tapHint,
  });

  final String label;
  final Money amount;
  final int depth;
  final bool isTotal;
  final String? caption;
  final VoidCallback? onTap;
  final Widget? trailing;

  /// What tapping the row does, for a screen reader.
  ///
  /// A chevron says *there is more* to anybody who can see it and nothing
  /// at all to anybody who cannot, and the two taps this screen offers do
  /// different things — one expands a category, one opens a transaction.
  /// `onTapHint` is how that difference is spoken.
  final String? tapHint;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    final row = Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.md * depth,
        top: AppSpacing.sm,
        bottom: AppSpacing.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: isTotal || depth == 0
                      ? AppTypography.titleCard
                      : AppTypography.bodyMedium,
                ),
                if (caption != null) ...[
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    caption!,
                    style: AppTypography.caption.copyWith(
                      color: finance.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            child: MoneyText(
              amount,
              size: isTotal ? MoneySize.medium : MoneySize.small,
              colorBySign: false,
              alignment: Alignment.centerRight,
            ),
          ),
          ?trailing,
        ],
      ),
    );

    final bordered = isTotal
        ? Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: finance.border)),
            ),
            child: row,
          )
        : row;

    if (onTap == null) return bordered;

    return InkWell(
      onTap: onTap,
      child: Semantics(
        button: true,
        label: '$label, ${amount.semanticLabel}',
        onTapHint: tapHint,
        excludeSemantics: true,
        child: bordered,
      ),
    );
  }
}

/// A section of a statement, with its categories underneath it (§3).
///
/// ## Why it expands rather than always showing everything
///
/// §3 asks for a category breakdown that somebody can *expand* to inspect
/// the transactions beneath it, and a statement that opened with nine
/// sections and forty categories showing would bury the totals that are
/// the point. The subtotal is always visible; the categories are a tap;
/// the entries behind a category are a second tap.
///
/// A `Column` rather than a `ListView` inside a `ListView`: lazily built
/// rows would be absent from the widget tree rather than merely off
/// screen, which is the defect D391 records for the category picker.
class StatementSectionCard extends StatefulWidget {
  const StatementSectionCard({
    required this.section,
    required this.labelFor,
    super.key,
    this.onLineTapped,
  });

  final StatementSection section;

  /// How to word a line, which differs by side of the ledger: a category
  /// on the income statement, a record on the position.
  final String Function(StatementLine line) labelFor;

  /// What a drill-through does, or null where there is nothing to open.
  final void Function(StatementLine line)? onLineTapped;

  @override
  State<StatementSectionCard> createState() => _StatementSectionCardState();
}

class _StatementSectionCardState extends State<StatementSectionCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final finance = context.finance;
    final section = widget.section;
    final canOpen = section.hasLines;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            button: canOpen,
            expanded: canOpen ? _open : null,
            label:
                '${StatementLabels.section(strings, section.key, fallback: section.label)}'
                ', ${section.total.semanticLabel}',
            excludeSemantics: true,
            child: InkWell(
              onTap: canOpen ? () => setState(() => _open = !_open) : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        StatementLabels.section(
                          strings,
                          section.key,
                          fallback: section.label,
                        ),
                        style: AppTypography.titleCard,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Flexible(
                      child: MoneyText(
                        section.total,
                        colorBySign: false,
                        alignment: Alignment.centerRight,
                      ),
                    ),
                    if (canOpen)
                      Icon(
                        _open ? AppIcons.chevronUp : AppIcons.chevronDown,
                        size: AppIconSize.sm,
                        color: finance.textSecondary,
                      ),
                  ],
                ),
              ),
            ),
          ),

          if (_open)
            for (final line in section.lines)
              StatementFigureRow(
                label: widget.labelFor(line),
                amount: line.amount,
                depth: 1,
                caption: line.count > 0 ? strings.stmtEntries(line.count) : null,
                onTap: line.canBeOpened && widget.onLineTapped != null
                    ? () => widget.onLineTapped!(line)
                    : null,
                trailing: line.canBeOpened && widget.onLineTapped != null
                    ? Icon(
                        AppIcons.chevronRight,
                        size: AppIconSize.sm,
                        color: finance.textSecondary,
                      )
                    : null,
              ),
        ],
      ),
    );
  }
}

/// What one figure did between two periods (§6).
///
/// The percentage is **absent** rather than zero when the baseline was,
/// and a caption says why. That is §6's requirement honoured where a
/// reader can see it: a dash with no explanation reads as a defect, and
/// *no comparison* reads as the fact it is.
class StatementChangeRow extends StatelessWidget {
  const StatementChangeRow({
    required this.label,
    required this.change,
    super.key,
    this.inverted = false,
  });

  final String label;
  final StatementChange change;

  /// Whether growth is the bad direction, which it is for expenses and
  /// for debt. The colour is the only thing this changes — the figures
  /// and the sign are the server's and are never flipped.
  final bool inverted;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final finance = context.finance;

    final good = change.isUnchanged
        ? finance.textSecondary
        : (change.grew != inverted ? finance.successText : finance.expenseText);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Semantics(
        label:
            '$label, ${strings.stmtWas} ${change.was.semanticLabel}, '
            '${strings.stmtNow} ${change.now.semanticLabel}',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(label, style: AppTypography.titleCard)),
                const SizedBox(width: AppSpacing.sm),
                Flexible(
                  child: MoneyText(
                    change.now,
                    colorBySign: false,
                    alignment: Alignment.centerRight,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xxs),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${strings.stmtWas} ${change.was.format()}',
                    style: AppTypography.caption.copyWith(
                      color: finance.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Flexible(
                  child: Text(
                    _movement(strings),
                    textAlign: TextAlign.right,
                    style: AppTypography.caption.copyWith(color: good),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// The change as a sentence fragment.
  ///
  /// Three outcomes, not two. The percentage is formatted here and
  /// **never computed** here: `percent` arrives from the engine, and
  /// `null` is the answer §6 asks for when there was no baseline.
  String _movement(AppStrings strings) {
    if (change.isUnchanged) return strings.stmtUnchanged;

    final amount = change.difference.format();
    final percent = change.percent;
    if (percent == null) return '$amount · ${strings.stmtNoBaseline}';

    final sign = percent > 0 ? '+' : '';
    return '$amount · $sign${percent.toStringAsFixed(1)}%';
  }
}
