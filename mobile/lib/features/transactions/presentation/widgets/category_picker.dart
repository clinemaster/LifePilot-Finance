import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/design_system/design_system.dart';
import '../../domain/transaction.dart';
import '../../domain/transaction_category.dart';
import '../providers/category_providers.dart';

/// Pick a category by tapping its icon.
///
/// A grid of labelled icons rather than a dropdown, because the icons are
/// the same ones the list rows use — so choosing here teaches the user to
/// read the list later.
///
/// ## It shows the everyday ones, and one tap reaches the rest
///
/// This file used to say *"the list is short enough to show whole, which
/// means one tap instead of open-scroll-tap"*, and warned that *"twenty
/// categories look thorough and get used as five, because a person
/// standing at a till will not scroll"*. Release 2 Phase E brought
/// twenty-one, which made that warning the thing to answer.
///
/// Measured: the tiles are 92 logical pixels wide, so three fit a row on a
/// 393-pixel phone. Nine was three rows; twenty-one is seven, about four
/// hundred pixels more — enough to push the save button off the form.
/// Group headings were tried first and made it worse.
///
/// So the form shows the **everyday** group, plus whatever is currently
/// selected if it is not in that group, plus *More* — which opens the full
/// list in a sheet, where scrolling is what a sheet is for. The height is
/// what it was, the common case is still one tap, and the next category
/// anybody adds costs no height at all.
///
/// Retired categories are not offered. `offeredFor` filters them, and
/// `forType` does not — a row already filed under one stays editable.
class CategoryPicker extends ConsumerWidget {
  const CategoryPicker({
    required this.type,
    required this.selectedId,
    required this.onSelected,
    super.key,
    this.error,
  });

  final TransactionType type;
  final String? selectedId;
  final ValueChanged<TransactionCategory> onSelected;
  final String? error;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    // The account's own come from a provider (Release 2 Phase E2) and are
    // empty on the first frame, which is why they arrive this way rather
    // than as a parameter: a picker that rebuilds when they land is
    // better than three screens each remembering to pass them down.
    final mine = ref.watch(customCategoriesProvider);
    final everything = ref.watch(offeredCategoriesProvider(type));

    // The **first group** for this side of the ledger, plus whatever this
    // record already carries, in the order the server gave.
    //
    // The first group, not a named one: `everyday` exists only for
    // expenses, and hard-coding it left the income picker showing nothing
    // but the More tile. The server decides what comes first on each side.
    //
    // And the walk is over `forType`, the **unfiltered** list, because of
    // the second condition. D387 says `retired` separates offered from
    // resolved: a transaction filed under `bills` years ago still has to
    // show `Bills` while it is being edited, or the form opens with
    // nothing selected and a save silently re-files it. Offered is the
    // first clause; resolved is the second.
    final first = everything.isEmpty ? '' : everything.first.group;
    final shown = [
      for (final one in TransactionCategories.forType(type, custom: mine))
        if ((one.group == first && !one.retired) || one.id == selectedId) one,
    ];
    final shownIds = {for (final one in shown) one.id};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              context.strings.txnCategory,
              style: AppTypography.label.copyWith(color: finance.textPrimary),
            ),
            Text(
              ' *',
              style: AppTypography.label.copyWith(color: finance.expenseText),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        // One flat Wrap, in group order — and the headings this once had
        // are gone on purpose. They cost eight rows of heading and spacing,
        // which pushed the save button on every form that carries a picker
        // below the fold and broke thirteen tests that had encoded the
        // form fitting. That was the tests being right: a form is not
        // better for being three screens long.
        //
        // What section 6 asks for — *categories organized logically* — is
        // carried by the **order** instead. `offeredFor` returns them in
        // group order, so everyday spending is the first row and nobody
        // scrolls to reach the five they actually use.
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final category in shown)
              _CategoryTile(
                category: category,
                isSelected: category.id == selectedId,
                onTap: () => onSelected(category),
              ),
            if (everything.any((one) => !shownIds.contains(one.id)))
              _MoreTile(
                onTap: () => _showAll(context, everything),
              ),
          ],
        ),
        if (error != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            error!,
            style: AppTypography.caption.copyWith(color: finance.expenseText),
          ),
        ],
      ],
    );
  }

  /// The whole list, in a sheet.
  ///
  /// Ungrouped and in group order, which is the same compromise the form
  /// makes: the order carries the organisation and no headings are spent
  /// on it. A sheet scrolls by design, so length costs nothing here.
  void _showAll(BuildContext context, List<TransactionCategory> all) {
    AppBottomSheet.show(
      context,
      title: context.strings.categoryAllTitle,
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        children: [
          for (final category in all)
            _CategoryTile(
              category: category,
              isSelected: category.id == selectedId,
              onTap: () {
                Navigator.of(context).pop();
                onSelected(category);
              },
            ),
        ],
      ),
    );
  }
}

/// The tile that opens the rest.
class _MoreTile extends StatelessWidget {
  const _MoreTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return Semantics(
      button: true,
      label: context.strings.categoryMore,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: SizedBox(
          width: 92,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: Column(
              children: [
                Icon(AppIcons.more, color: finance.textSecondary),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  context.strings.categoryMore,
                  style: AppTypography.caption.copyWith(
                    color: finance.textSecondary,
                  ),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.category,
    required this.isSelected,
    required this.onTap,
  });

  final TransactionCategory category;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final primary = context.colors.primary;

    return Semantics(
      button: true,
      selected: isSelected,
      label: category.label(context.strings),
      excludeSemantics: true,
      child: Material(
        color: isSelected ? primary : finance.surfaceMuted,
        borderRadius: AppRadius.cardAll,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.cardAll,
          child: Container(
            width: 92,
            constraints: const BoxConstraints(minHeight: 84),
            padding: const EdgeInsets.symmetric(
              vertical: AppSpacing.md,
              horizontal: AppSpacing.xs,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Selected keeps the plain glyph on the accent fill, and
                // that is deliberate rather than an omission: selection
                // is already carried by the fill, and a toned chip on top
                // of it would be two things competing to say "this one".
                // Unselected, the chip carries the **group** -- which is
                // the structure this picker already sorts by, so the
                // colour is information somebody is navigating with
                // rather than decoration.
                if (isSelected)
                  Icon(
                    AppIcons.forCategory(category.id),
                    size: AppIconSize.lg,
                    color: context.colors.onPrimary,
                  )
                else
                  AppIconBadge(
                    icon: AppIcons.forCategory(category.id),
                    tone: AppIconTone.forCategoryGroup(category.group),
                  ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  category.label(context.strings),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.caption.copyWith(
                    color: isSelected
                        ? context.colors.onPrimary
                        : finance.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Expense or income, as two halves of one control.
///
/// Side by side and both visible, because it is the choice that changes
/// everything else on the form — the categories offered, the colour of the
/// amount, the meaning of the record. A dropdown would hide half of a
/// two-option decision behind a tap.
class TransactionTypeSelector extends StatelessWidget {
  const TransactionTypeSelector({
    required this.value,
    required this.onChanged,
    super.key,
  });

  final TransactionType value;
  final ValueChanged<TransactionType> onChanged;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return Row(
      children: [
        for (final type in TransactionType.values) ...[
          if (type != TransactionType.values.first)
            const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: _TypeHalf(
              type: type,
              isSelected: value == type,
              // Each side wears its own semantic colour when chosen, so
              // the form says "expense" in the same language the list
              // does.
              surface: type.isIncome
                  ? finance.incomeSurface
                  : finance.expenseSurface,
              foreground: type.isIncome
                  ? finance.incomeText
                  : finance.expenseText,
              onTap: () => onChanged(type),
            ),
          ),
        ],
      ],
    );
  }
}

class _TypeHalf extends StatelessWidget {
  const _TypeHalf({
    required this.type,
    required this.isSelected,
    required this.surface,
    required this.foreground,
    required this.onTap,
  });

  final TransactionType type;
  final bool isSelected;
  final Color surface;
  final Color foreground;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return Semantics(
      button: true,
      selected: isSelected,
      label: type.label(context.strings),
      excludeSemantics: true,
      child: Material(
        color: isSelected ? surface : finance.surfaceMuted,
        borderRadius: AppRadius.buttonAll,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.buttonAll,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: AppRadius.buttonAll,
              border: Border.all(
                color: isSelected ? foreground : finance.border,
                width: isSelected ? AppStroke.focus : AppStroke.hairline,
              ),
            ),
            child: Container(
              height: AppSpacing.controlHeight,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
              // Shrinks rather than clips. Two of these share a 320px
              // row, and "Matumizi" is wider than "Expense" — enough to
              // overflow by 21px in Kiswahili. Scaling down a point or
              // two keeps both words readable, where an Expanded with
              // ellipsis would print "Matumi…" and a shorter
              // translation would be choosing words to fit a widget.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      type.isIncome ? AppIcons.income : AppIcons.expense,
                      size: AppIconSize.md,
                      color: isSelected ? foreground : finance.textSecondary,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Text(
                      type.label(context.strings),
                      style: AppTypography.button.copyWith(
                        color: isSelected ? foreground : finance.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
