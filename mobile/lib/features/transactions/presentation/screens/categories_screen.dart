import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../domain/custom_category.dart';
import '../../domain/transaction.dart';
import '../providers/category_providers.dart';
import '../widgets/category_picker.dart';

/// The categories this account invented, and the two ways to change them.
///
/// Release 2 Phase E2. An errand over the shell rather than a branch
/// root: somebody comes here to add a category or remove one and then
/// goes back to what they were doing.
///
/// ## The shipped list is not shown
///
/// Only the account's own. A screen listing all thirty-five with four of
/// them deletable would invite the question *why can I not remove Food?*,
/// and the honest answer — because the product ships it — is not worth a
/// row of explanation on every line. What this screen is for is the half
/// a person controls.
///
/// ## Deleting takes two taps, and the second one tells the truth
///
/// A category nothing points at goes immediately. One with records under
/// it comes back refused, with the server's own sentence and its own
/// count, and then asks where those records should go. That is the whole
/// of decision D396 on screen: never a silent move to *Other*, and never
/// a category somebody is stuck with.
class CategoriesScreen extends ConsumerWidget {
  const CategoriesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final state = ref.watch(categoryAdminProvider);

    return Scaffold(
      appBar: AppTopBar(title: strings.categoriesTitle),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _add(context, ref),
        icon: const Icon(AppIcons.add),
        label: Text(strings.categoriesAdd),
        tooltip: strings.categoriesAdd,
      ),
      body: switch (state) {
        AsyncData(:final value) when value.isEmpty => const _Empty(),
        AsyncData(:final value) => _List(rows: value),
        AsyncError(:final error) => ErrorState(
          message: '$error',
          onRetry: () => ref.read(categoryAdminProvider.notifier).load(),
        ),
        _ => const LoadingState(),
      },
    );
  }

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    await AppBottomSheet.show(
      context,
      title: context.strings.categoriesAdd,
      child: _AddForm(),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;

    return EmptyState(
      icon: AppIcons.other,
      title: strings.categoriesEmptyTitle,
      message: strings.categoriesEmptyBody,
    );
  }
}

class _List extends ConsumerWidget {
  const _List({required this.rows});

  final List<CustomCategory> rows;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Text(
          strings.categoriesWhy,
          style: AppTypography.caption.copyWith(
            color: context.finance.textSecondary,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        for (final side in [TransactionType.expense, TransactionType.income])
          ..._forSide(context, ref, side),
      ],
    );
  }

  List<Widget> _forSide(
    BuildContext context,
    WidgetRef ref,
    TransactionType side,
  ) {
    final mine = [for (final row in rows) if (row.type == side) row];
    if (mine.isEmpty) return const [];

    final strings = context.strings;

    return [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Text(
          side.isIncome ? strings.typeIncome : strings.typeExpense,
          style: AppTypography.label.copyWith(
            color: context.finance.textSecondary,
          ),
        ),
      ),
      for (final row in mine) _Row(row: row),
      const SizedBox(height: AppSpacing.md),
    ];
  }
}

class _Row extends ConsumerWidget {
  const _Row({required this.row});

  final CustomCategory row;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;

    return AppCard(
      child: Row(
        children: [
          Icon(
            AppIcons.forCategory(row.id),
            color: context.finance.textSecondary,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              row.label,
              style: AppTypography.bodyLarge.copyWith(
                color: context.finance.textPrimary,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(AppIcons.delete),
            tooltip: strings.categoriesRemove,
            onPressed: () => _remove(context, ref),
          ),
        ],
      ),
    );
  }

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    final admin = ref.read(categoryAdminProvider.notifier);
    final strings = context.strings;

    final outcome = await admin.remove(row.rowId);
    if (!context.mounted) return;

    switch (outcome) {
      case CategoryRemoved(:final removal):
        AppSnackbar.success(
          context,
          strings.categoriesRemoved(removal.label),
        );
      case CategoryFailed(:final message):
        AppSnackbar.error(context, message);
      case CategoryHeld(:final message):
        // The whole of D396 on screen: the server said how many records
        // are filed under it, in the reader's language, and now the user
        // chooses where they go. Nothing moves unless they pick.
        final destination = await _askWhereTo(context, ref, message);
        if (destination == null || !context.mounted) return;

        final second = await admin.remove(row.rowId, refileTo: destination);
        if (!context.mounted) return;

        switch (second) {
          case CategoryRemoved(:final removal):
            AppSnackbar.success(
              context,
              strings.categoriesRefiled(
                removal.movedTotal,
                removal.label,
              ),
            );
          case CategoryFailed(:final message):
            AppSnackbar.error(context, message);
          case CategoryHeld(:final message):
            AppSnackbar.error(context, message);
        }
    }
  }

  /// Where the records go. Null if they changed their mind.
  Future<String?> _askWhereTo(
    BuildContext context,
    WidgetRef ref,
    String why,
  ) {
    final strings = context.strings;
    // Everything offered on this side except the one going away, so
    // nobody can re-file into a category that is about to stop existing.
    final destinations = [
      for (final one in ref.read(offeredCategoriesProvider(row.type)))
        if (one.id != row.id) one,
    ];

    return AppBottomSheet.show<String>(
      context,
      title: strings.categoriesMoveTitle,
      // **The whole body scrolls**, and there is no height arithmetic
      // anywhere in it. That took three attempts and the measurements are
      // worth keeping:
      //
      // - a plain `Column` overflowed by **909px** (`isScrollControlled`
      //   lets a sheet exceed half the screen; it does not make the
      //   content inside it scroll);
      // - a `ListView` bounded to half the screen still overflowed — by
      //   **12px** on a 320-wide phone at 1.0x and **680px** at 2.0x —
      //   because the sentence above it is part of the same box, and that
      //   sentence is long and gets longer with the text scale.
      //
      // So nothing here is measured against the screen. The sentence and
      // the twenty-one destinations are one scrollable column, which is
      // the shape that cannot be wrong at a size nobody tested.
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              why,
              style: AppTypography.bodyLarge.copyWith(
                color: context.finance.textPrimary,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            for (final one in destinations)
              ListTile(
                leading: Icon(AppIcons.forCategory(one.id)),
                title: Text(one.label(strings)),
                onTap: () => Navigator.of(context).pop(one.id),
              ),
          ],
        ),
      ),
    );
  }
}

/// The sheet that makes one.
class _AddForm extends ConsumerStatefulWidget {
  @override
  ConsumerState<_AddForm> createState() => _AddFormState();
}

class _AddFormState extends ConsumerState<_AddForm> {
  final TextEditingController _name = TextEditingController();
  TransactionType _type = TransactionType.expense;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TransactionTypeSelector(
          value: _type,
          onChanged: (type) => setState(() => _type = type),
        ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          controller: _name,
          label: strings.categoriesName,
          hint: strings.categoriesNameHint,
          error: _error,
          enabled: !_busy,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
        ),
        const SizedBox(height: AppSpacing.lg),
        AppButton(
          label: strings.categoriesAdd,
          isLoading: _busy,
          onPressed: _busy ? null : _save,
        ),
      ],
    );
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });

    final refusal = await ref
        .read(categoryAdminProvider.notifier)
        .add(type: _type, label: _name.text);

    if (!mounted) return;

    if (refusal != null) {
      setState(() {
        _busy = false;
        _error = refusal;
      });
      return;
    }

    Navigator.of(context).pop();
  }
}
