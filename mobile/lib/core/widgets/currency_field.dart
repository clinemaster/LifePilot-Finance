/// Picking a currency, searchably.
///
/// ## Why this is not in `app_inputs.dart`
///
/// It was, while it wrapped a dropdown. Release 2 Phase L made it open a
/// sheet, and `AppBottomSheet` lives in `app_feedback.dart` — which
/// already imports `app_inputs.dart`, because `AppDialog.prompt` needs a
/// text field. Reaching back for the sheet would have made that a cycle.
///
/// So the picker sits above both and the barrel exports it, which means no
/// caller changed: everything imports `design_system.dart`.
library;

import 'package:material_ui/material_ui.dart';

import '../design_system/theme/context_ext.dart';
import '../design_system/tokens/app_icons.dart';
import '../design_system/tokens/app_shape.dart';
import '../design_system/tokens/app_spacing.dart';
import '../design_system/tokens/app_typography.dart';
import '../l10n/strings.dart';
import '../money/money.dart';
import 'app_feedback.dart';
import 'app_inputs.dart';

/// Choosing a currency out of all of ISO 4217.
///
/// ## It searches, because it cannot list
///
/// This wrapped `AppDropdown` while the app knew five currencies. Release
/// 2 Phase L made it 155, and a dropdown of 155 is not a picker — so this
/// now shows the current choice as a field and opens a **searchable
/// sheet**, which is what §11 asks for in as many words: search by name,
/// by ISO code and by symbol.
///
/// [options] is still here and still defaults to the whole catalogue, so a
/// caller that genuinely wants a short list — the currencies an account
/// already holds, say — passes one.
class CurrencyField extends StatelessWidget {
  const CurrencyField({
    required this.value,
    required this.onChanged,
    super.key,
    this.label,
    this.options,
  });

  final Currency value;
  final ValueChanged<Currency?> onChanged;
  final String? label;

  /// Defaults to [Currency.offered] — the launch five, then by code —
  /// because `Currency.supported` is sorted for the gate's benefit and
  /// would put TZS between TRY and UAH. A caller that wants a short list,
  /// such as the currencies an account already holds, passes one.
  final List<Currency>? options;

  List<Currency> get _options => options ?? Currency.offered;

  /// The name of a currency, in the reader's own language where there is
  /// one.
  ///
  /// Three tiers, and the order matters. **This build's translation**
  /// wins for the five the app has words for — "KSh" means nothing to
  /// somebody who has only used shillingi. Then the catalogue's **English
  /// name**, which is what the other 150 have and is far better reading
  /// than a code. Then the **code itself**, for a currency a newer server
  /// knows and this build does not.
  ///
  /// The middle tier is Phase L's addition. Before it, 150 of 155
  /// currencies would have shown as a bare three-letter code.
  static String nameFor(BuildContext context, String code) {
    final strings = context.strings;
    final translated = switch (code) {
      'TZS' => strings.currencyNameTZS,
      'KES' => strings.currencyNameKES,
      'USD' => strings.currencyNameUSD,
      'EUR' => strings.currencyNameEUR,
      'GBP' => strings.currencyNameGBP,
      _ => null,
    };
    if (translated != null) return translated;

    final known = Currency.byCode(code);
    return known.name.isNotEmpty ? known.name : code;
  }

  /// Whether [currency] answers to [query] — §11's three search keys.
  ///
  /// Case-folded, and matched as a **substring on the name** but a prefix
  /// on the code: typing "us" should find US Dollar without also
  /// returning every currency whose name contains "us" in the middle.
  static bool matches(BuildContext context, Currency currency, String query) {
    final wanted = query.trim().toLowerCase();
    if (wanted.isEmpty) return true;

    if (currency.code.toLowerCase().startsWith(wanted)) return true;
    if (currency.symbol.toLowerCase() == wanted) return true;
    if (currency.name.toLowerCase().contains(wanted)) return true;

    return nameFor(context, currency.code).toLowerCase().contains(wanted);
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final finance = context.finance;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label ?? strings.currencyLabel,
          style: AppTypography.label.copyWith(color: finance.textSecondary),
        ),
        const SizedBox(height: AppSpacing.xs),
        Material(
          color: finance.surfaceMuted,
          borderRadius: const BorderRadius.all(
            Radius.circular(AppRadius.input),
          ),
          child: InkWell(
            onTap: () => _choose(context),
            borderRadius: const BorderRadius.all(
              Radius.circular(AppRadius.input),
            ),
            child: Semantics(
              button: true,
              label: '${label ?? strings.currencyLabel}, '
                  '${nameFor(context, value.code)}',
              excludeSemantics: true,
              child: Container(
                constraints: const BoxConstraints(
                  minHeight: AppSpacing.minTouchTarget,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${value.code} · ${nameFor(context, value.code)}',
                        style: AppTypography.bodyMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Icon(
                      AppIcons.chevronDown,
                      size: AppIconSize.sm,
                      color: finance.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _choose(BuildContext context) async {
    final picked = await AppBottomSheet.show<Currency>(
      context,
      title: label ?? context.strings.currencyLabel,
      child: _CurrencySearch(options: _options, selected: value),
    );
    if (picked != null) onChanged(picked);
  }
}

/// The sheet behind [CurrencyField].
///
/// A `StatefulWidget` because the query is state nobody else needs, and
/// `ListView.builder` because 155 rows built eagerly at 2.0x text is work
/// nobody asked for.
class _CurrencySearch extends StatefulWidget {
  const _CurrencySearch({required this.options, required this.selected});

  final List<Currency> options;
  final Currency selected;

  @override
  State<_CurrencySearch> createState() => _CurrencySearchState();
}

class _CurrencySearchState extends State<_CurrencySearch> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final finance = context.finance;

    final found = [
      for (final one in widget.options)
        if (CurrencyField.matches(context, one, _query)) one,
    ];

    return Padding(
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
          SearchField(
            hint: strings.currencySearchHint,
            onChanged: (value) => setState(() => _query = value),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (found.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
              child: Text(
                strings.currencySearchNone,
                textAlign: TextAlign.center,
                style: AppTypography.bodySmall.copyWith(
                  color: finance.textSecondary,
                ),
              ),
            )
          else
            // Bounded, because a sheet that grows to 155 rows covers the
            // search field somebody is typing into.
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 360),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: found.length,
                itemBuilder: (context, index) {
                  final one = found[index];
                  final isSelected = one.code == widget.selected.code;

                  return Semantics(
                    button: true,
                    selected: isSelected,
                    label: '${one.code}, '
                        '${CurrencyField.nameFor(context, one.code)}',
                    excludeSemantics: true,
                    child: InkWell(
                      onTap: () => Navigator.of(context).pop(one),
                      child: Container(
                        constraints: const BoxConstraints(
                          minHeight: AppSpacing.minTouchTarget,
                        ),
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpacing.sm,
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 52,
                              child: Text(
                                one.code,
                                style: AppTypography.titleCard,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                CurrencyField.nameFor(context, one.code),
                                style: AppTypography.bodyMedium,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Text(
                              one.symbol,
                              style: AppTypography.bodySmall.copyWith(
                                color: finance.textSecondary,
                              ),
                            ),
                            if (isSelected) ...[
                              const SizedBox(width: AppSpacing.sm),
                              Icon(
                                AppIcons.check,
                                size: AppIconSize.sm,
                                color: context.colors.primary,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
