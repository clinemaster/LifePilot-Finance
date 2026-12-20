import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/locale_providers.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/time/clock.dart';
import '../providers/position_providers.dart';

/// Restating a figure: what an asset is worth now, or what is left to pay.
///
/// ## Why this is the only way to change a balance
///
/// §5 asks for "dated valuation records" with the history preserved, and
/// §6 for outstanding balances that can be updated "while preserving
/// historical information". A text field on the edit form would satisfy
/// neither: it would overwrite, and the previous figure would be gone.
///
/// So the edit form has **no amount field at all**, and this is what it
/// offers instead. The server posts the *difference* against a
/// revaluation account, the earlier figure stays in the journal, and the
/// history screen shows both.
///
/// ## A sheet, not a screen
///
/// One number, one date and an optional reason. A screen for three fields
/// would take somebody out of the list they are working through, and this
/// is a thing people do several of in a sitting — after a valuation, or
/// when the loan statement arrives.
abstract final class RestateSheet {
  const RestateSheet._();

  /// What an asset is worth now.
  static Future<bool> revalue(
    BuildContext context,
    WidgetRef ref, {
    required String assetId,
    required String name,
    required Currency currency,
  }) => _show(
    context,
    ref,
    name: name,
    currency: currency,
    title: context.strings.positionRevalueTitle,
    action: context.strings.positionRevalue,
    save: (minor, on, memo) => ref
        .read(positionActionsProvider)
        .revalueAsset(assetId, valueMinor: minor, valuedOn: on, memo: memo),
  );

  /// How much of a debt is still to pay.
  static Future<bool> adjust(
    BuildContext context,
    WidgetRef ref, {
    required String liabilityId,
    required String name,
    required Currency currency,
  }) => _show(
    context,
    ref,
    name: name,
    currency: currency,
    title: context.strings.positionAdjustTitle,
    action: context.strings.positionAdjust,
    save: (minor, on, memo) => ref
        .read(positionActionsProvider)
        .adjustLiability(
          liabilityId,
          outstandingMinor: minor,
          effectiveOn: on,
          memo: memo,
        ),
  );

  static Future<bool> _show(
    BuildContext context,
    WidgetRef ref, {
    required String name,
    required Currency currency,
    required String title,
    required String action,
    required Future<Object?> Function(int minor, DateTime on, String memo) save,
  }) async {
    final strings = context.strings;
    final today = ref.read(clockProvider)();
    final dates = ref.read(dateLabelsProvider);

    // No controllers, for the reason the setup sheet carries none:
    // `AppBottomSheet.show` completes when the sheet is popped and the
    // sheet rebuilds through its exit animation, so a controller disposed
    // here is a controller used after disposal. Both fields report what
    // was typed as it is typed, which is all this needs.
    var minor = 0;
    var typed = '';
    var effective = today;

    final confirmed = await AppBottomSheet.show<bool>(
      context,
      title: name,
      child: StatefulBuilder(
        builder: (context, setState) => Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.lg,
            AppSpacing.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AmountField(
                label: title,
                helper: strings.positionRestateNote,
                currency: currency,
                autofocus: true,
                onChangedMinorUnits: (value) => minor = value ?? 0,
              ),
              const SizedBox(height: AppSpacing.lg),
              DateField(
                label: strings.positionValuedOnLabel,
                value: dates.full(effective),
                // Never forward: a restatement is what was true on a
                // day, and a day that has not happened has none.
                firstDate: DateTime(today.year - 60),
                lastDate: today,
                // `DateField` only reports a date somebody picked, so
                // there is no null to fall back from.
                onChanged: (date) => setState(() => effective = date),
              ),
              const SizedBox(height: AppSpacing.lg),
              AppTextField(
                label: strings.positionMemoLabel,
                hint: strings.positionMemoHint,
                onChanged: (value) => typed = value,
              ),
              const SizedBox(height: AppSpacing.lg),
              AppButton.primary(
                label: action,
                onPressed: () => Navigator.of(context).pop(true),
              ),
            ],
          ),
        ),
      ),
    );

    if (confirmed != true || !context.mounted) return false;

    try {
      await save(minor, effective, typed);
      if (context.mounted) {
        AppSnackbar.success(context, strings.positionSaved);
      }
      return true;
    } on Object catch (error) {
      if (context.mounted) {
        AppSnackbar.error(context, apiMessageIn(context, error));
      }
      return false;
    }
  }
}
