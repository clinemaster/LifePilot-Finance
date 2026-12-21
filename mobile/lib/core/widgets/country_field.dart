/// Picking a country, searchably.
///
/// Release 2 Phase L. §11 asks for a country selector, and §2 took the
/// table from five countries to 184 — at which point a dropdown stops
/// being a picker, exactly as it did for currencies.
///
/// This is deliberately the same shape as [CurrencyField]: a field showing
/// the current choice, a sheet with a search box, and a list that filters
/// as somebody types. Two selectors that behave differently is how a
/// person learns one and is surprised by the other.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/geo/country.dart';
import '../design_system/theme/context_ext.dart';
import '../design_system/tokens/app_icons.dart';
import '../design_system/tokens/app_shape.dart';
import '../design_system/tokens/app_spacing.dart';
import '../design_system/tokens/app_typography.dart';
import '../l10n/strings.dart';
import 'app_feedback.dart';
import 'app_inputs.dart';

/// Choosing a country out of all of ISO 3166-1.
///
/// ## It shows the currency it would suggest
///
/// §2's whole purpose for this control is that choosing a country
/// pre-fills the currency field. So each row names the currency it would
/// suggest, which makes the consequence visible **before** the tap rather
/// than as a field changing underneath somebody afterwards.
class CountryField extends StatelessWidget {
  const CountryField({
    required this.value,
    required this.onChanged,
    super.key,
    this.label,
    this.options,
  });

  final Country value;
  final ValueChanged<Country?> onChanged;
  final String? label;

  /// Defaults to [Country.offered] — the launch market first, then by
  /// name — because that is the order a person should see, where
  /// `Country.supported` is sorted by code for the gate's benefit.
  final List<Country>? options;

  List<Country> get _options => options ?? Country.offered;

  /// Whether [country] answers to [query].
  ///
  /// Name as a substring, code as a prefix, and the dial code with or
  /// without its `+` — somebody who knows their country by its calling
  /// prefix is somebody typing `255` into a search box.
  static bool matches(Country country, String query) {
    final wanted = query.trim().toLowerCase();
    if (wanted.isEmpty) return true;

    if (country.name.toLowerCase().contains(wanted)) return true;
    if (country.code.toLowerCase().startsWith(wanted)) return true;
    if (country.currencyCode.toLowerCase() == wanted) return true;

    final dial = country.dialCode.replaceAll('+', '');
    return dial.startsWith(wanted.replaceAll('+', ''));
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final finance = context.finance;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label ?? strings.prefCountry,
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
              label: '${label ?? strings.prefCountry}, ${value.name}',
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
                        value.name,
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
    final picked = await AppBottomSheet.show<Country>(
      context,
      title: label ?? context.strings.prefCountry,
      child: _CountrySearch(options: _options, selected: value),
    );
    if (picked != null) onChanged(picked);
  }
}

class _CountrySearch extends StatefulWidget {
  const _CountrySearch({required this.options, required this.selected});

  final List<Country> options;
  final Country selected;

  @override
  State<_CountrySearch> createState() => _CountrySearchState();
}

class _CountrySearchState extends State<_CountrySearch> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final finance = context.finance;

    final found = [
      for (final one in widget.options)
        if (CountryField.matches(one, _query)) one,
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
            hint: strings.countrySearchHint,
            onChanged: (value) => setState(() => _query = value),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (found.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
              child: Text(
                strings.countrySearchNone,
                textAlign: TextAlign.center,
                style: AppTypography.bodySmall.copyWith(
                  color: finance.textSecondary,
                ),
              ),
            )
          else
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
                    label: '${one.name}, ${one.currencyCode}',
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
                            Expanded(
                              child: Text(
                                one.name,
                                style: AppTypography.bodyMedium,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            // The currency this choice would suggest, so
                            // §2's consequence is visible before the tap.
                            Text(
                              one.currencyCode,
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
