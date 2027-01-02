import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/strings.dart';
import '../design_system/theme/context_ext.dart';
import '../design_system/tokens/app_icons.dart';
import '../design_system/tokens/app_motion.dart';
import '../design_system/tokens/app_shape.dart';
import '../design_system/tokens/app_spacing.dart';
import '../design_system/tokens/app_typography.dart';
import '../money/money.dart';

/// A labelled text field.
///
/// ## Why the label sits above the field
///
/// Material's floating label animates into the border, which saves vertical
/// space and costs clarity: at a large text scale the floating label crops,
/// and a half-filled form becomes hard to scan. A static label above the
/// field stays readable at every text size and is what a first-time user
/// expects from a paper form.
///
/// ## Errors
///
/// An error is red **and** worded. The message says what to do ("Enter an
/// amount greater than zero"), not what went wrong ("Invalid input"), and it
/// is announced to a screen reader through the field's semantics.
class AppTextField extends StatelessWidget {
  const AppTextField({
    required this.label,
    super.key,
    this.controller,
    this.hint,
    this.helper,
    this.error,
    this.prefixIcon,
    this.suffix,
    this.keyboardType,
    this.obscureText = false,
    this.enabled = true,
    this.maxLines = 1,
    this.onChanged,
    this.onSubmitted,
    this.textInputAction,
    this.autofocus = false,
    this.isRequired = false,
  });

  final String label;
  final TextEditingController? controller;
  final String? hint;
  final String? helper;

  /// Non-null puts the field in its error state.
  final String? error;

  /// Called when the keyboard's action key is pressed.
  ///
  /// Added for `AppDialog.prompt`: a dialogue with one field should save
  /// on Enter rather than making somebody put the keyboard away first.
  final ValueChanged<String>? onSubmitted;

  final IconData? prefixIcon;
  final Widget? suffix;
  final TextInputType? keyboardType;
  final bool obscureText;
  final bool enabled;
  final int maxLines;
  final ValueChanged<String>? onChanged;
  final TextInputAction? textInputAction;
  final bool autofocus;

  /// Marks the field required, visually and in semantics.
  final bool isRequired;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final hasError = error != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            // Flexible, not bare: a label long enough to be a question
            // overflows a 320px screen, and the required marker beside it
            // leaves no room to shrink into. Wrapping is better than a
            // yellow-and-black stripe.
            Flexible(
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.label.copyWith(
                  color: enabled ? finance.textPrimary : finance.textDisabled,
                ),
              ),
            ),
            if (isRequired)
              Text(
                ' *',
                style: AppTypography.label.copyWith(color: finance.expense),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Semantics(
          textField: true,
          label: label,
          hint: hint,
          // The validation message travels with the field, so a screen reader
          // hears it rather than only sighted users seeing red.
          value: hasError ? error : null,
          child: TextField(
            controller: controller,
            enabled: enabled,
            obscureText: obscureText,
            keyboardType: keyboardType,
            maxLines: obscureText ? 1 : maxLines,
            onChanged: onChanged,
            onSubmitted: onSubmitted,
            textInputAction: textInputAction,
            autofocus: autofocus,
            style: AppTypography.bodyLarge.copyWith(
              color: enabled ? finance.textPrimary : finance.textDisabled,
            ),
            decoration: InputDecoration(
              hintText: hint,
              errorText: error,
              helperText: helper,
              prefixIcon: prefixIcon == null
                  ? null
                  : Icon(prefixIcon, size: AppIconSize.md),
              suffixIcon: suffix,
            ),
          ),
        ),
      ],
    );
  }
}

/// A field for entering an amount of money.
///
/// ## The one place a client touches a number
///
/// The app never computes money (architecture Rule 1), but it has to *accept*
/// it. This field is that boundary, and it is deliberately narrow:
///
/// * The keyboard is numeric, with a decimal point only where the currency
///   has subunits — TZS has none, so the user is not offered a decimal key
///   they must not use.
/// * Input is filtered to digits and at most one separator, so a stray letter
///   never reaches the parser.
/// * [onChangedMinorUnits] reports an **integer minor-unit** value, matching
///   the backend contract. No `double` crosses this boundary.
///
/// The currency symbol is shown as a prefix so the user always knows what
/// they are entering, and the figure uses the tabular amount style so digits
/// line up as they type.
class AmountField extends StatelessWidget {
  const AmountField({
    required this.label,
    super.key,
    this.controller,
    this.currency = Currency.tzs,
    this.error,
    this.helper,
    this.enabled = true,
    this.autofocus = false,
    this.onChangedMinorUnits,
  });

  final String label;
  final TextEditingController? controller;
  final Currency currency;
  final String? error;
  final String? helper;
  final bool enabled;
  final bool autofocus;

  /// Reports the parsed value in integer minor units, or `null` when the
  /// field does not currently hold a valid amount.
  final ValueChanged<int?>? onChangedMinorUnits;

  /// Digits, plus one decimal separator for currencies that have subunits.
  List<TextInputFormatter> get _formatters => [
    FilteringTextInputFormatter.allow(
      currency.decimalDigits == 0 ? RegExp(r'[0-9]') : RegExp(r'[0-9.]'),
    ),
    _SingleSeparatorFormatter(maxDecimals: currency.decimalDigits),
  ];

  /// Text to integer minor units. Returns `null` for anything unparseable,
  /// so the caller can distinguish "empty" from "zero".
  int? _parse(String raw) => parseMinorUnits(raw, currency);

  /// What [raw] comes to in [currency]'s minor units.
  ///
  /// **Static, so a caller can ask.** Release 2 Phase L made the currency
  /// changeable on a transaction form, and the same typed digits mean
  /// different money under a different currency: `12500` is TSh 12,500 and
  /// `$125.00`. `onChangedMinorUnits` only fires when the *text* changes,
  /// so a form that changed the currency and nothing else would have gone
  /// on holding the figure it parsed under the old one.
  ///
  /// One parser rather than two: a second copy in a screen is how the
  /// screen and the keypad come to disagree about what somebody typed.
  static int? parseMinorUnits(String raw, Currency currency) {
    final text = raw.trim();
    if (text.isEmpty) return null;

    final parts = text.split('.');
    final wholeText = parts.first.isEmpty ? '0' : parts.first;
    final whole = int.tryParse(wholeText);
    if (whole == null) return null;

    if (currency.decimalDigits == 0) return whole;

    final fractionText = (parts.length > 1 ? parts[1] : '')
        .padRight(currency.decimalDigits, '0')
        .substring(0, currency.decimalDigits);
    final fraction = int.tryParse(fractionText) ?? 0;

    var scale = 1;
    for (var i = 0; i < currency.decimalDigits; i++) {
      scale *= 10;
    }
    return whole * scale + fraction;
  }

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final hasError = error != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTypography.label.copyWith(
            color: enabled ? finance.textPrimary : finance.textDisabled,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Semantics(
          textField: true,
          label: context.strings.a11yAmountIn(label, currency.code),
          value: hasError ? error : null,
          child: TextField(
            controller: controller,
            enabled: enabled,
            autofocus: autofocus,
            keyboardType: currency.decimalDigits == 0
                ? TextInputType.number
                : const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: _formatters,
            onChanged: onChangedMinorUnits == null
                ? null
                : (value) => onChangedMinorUnits!(_parse(value)),
            // Tabular figures so the number does not shift as digits change.
            style: AppTypography.amountLarge.copyWith(
              color: enabled ? finance.textPrimary : finance.textDisabled,
            ),
            decoration: InputDecoration(
              hintText: currency.decimalDigits == 0 ? '0' : '0.00',
              errorText: error,
              helperText: helper,
              prefixIcon: Padding(
                padding: const EdgeInsets.only(
                  left: AppSpacing.lg,
                  right: AppSpacing.sm,
                ),
                child: Text(
                  currency.symbol,
                  style: AppTypography.amountLarge.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
              ),
              prefixIconConstraints: const BoxConstraints(minWidth: 0),
            ),
          ),
        ),
      ],
    );
  }
}

/// Allows at most one decimal separator and caps the fractional digits.
class _SingleSeparatorFormatter extends TextInputFormatter {
  const _SingleSeparatorFormatter({required this.maxDecimals});

  final int maxDecimals;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    if (text.isEmpty) return newValue;

    if (text.split('.').length > 2) return oldValue;

    final separator = text.indexOf('.');
    if (separator >= 0 && text.length - separator - 1 > maxDecimals) {
      return oldValue;
    }

    return newValue;
  }
}

/// A search field.
///
/// Rounded, filled, with a leading magnifier and a clear button that appears
/// only when there is something to clear — an always-visible clear button on
/// an empty field is a target that does nothing.
class SearchField extends StatefulWidget {
  const SearchField({
    super.key,
    this.hint,
    this.controller,
    this.onChanged,
    this.onSubmitted,
    this.autofocus = false,
  });

  /// Null for the plain "Search", which is the right word on most
  /// screens and the one Material already translates.
  final String? hint;
  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  late final TextEditingController _controller =
      widget.controller ?? TextEditingController();
  late final bool _ownsController = widget.controller == null;

  @override
  void dispose() {
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final hasText = _controller.text.isNotEmpty;
    final hint = widget.hint ?? context.strings.searchHint;

    return Semantics(
      textField: true,
      label: hint,
      child: TextField(
        controller: _controller,
        autofocus: widget.autofocus,
        textInputAction: TextInputAction.search,
        onChanged: (value) {
          setState(() {});
          widget.onChanged?.call(value);
        },
        onSubmitted: widget.onSubmitted,
        style: AppTypography.bodyLarge.copyWith(color: finance.textPrimary),
        decoration: InputDecoration(
          hintText: hint,
          fillColor: finance.surfaceMuted,
          prefixIcon: Icon(
            AppIcons.search,
            size: AppIconSize.md,
            color: finance.textSecondary,
          ),
          suffixIcon: hasText
              ? IconButton(
                  icon: const Icon(AppIcons.close, size: AppIconSize.md),
                  color: finance.textSecondary,
                  tooltip: context.strings.searchClear,
                  onPressed: () {
                    _controller.clear();
                    setState(() {});
                    widget.onChanged?.call('');
                  },
                )
              : null,
          border: const OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(AppRadius.pill)),
            borderSide: BorderSide.none,
          ),
          enabledBorder: const OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(AppRadius.pill)),
            borderSide: BorderSide.none,
          ),
          contentPadding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        ),
      ),
    );
  }
}

/// A labelled dropdown.
///
/// Uses the platform menu rather than a custom overlay, so it inherits the
/// system's scrolling, dismissal and accessibility behaviour.
class AppDropdown<T> extends StatelessWidget {
  const AppDropdown({
    required this.label,
    required this.items,
    required this.value,
    required this.onChanged,
    required this.itemLabel,
    super.key,
    this.hint,
    this.error,
    this.enabled = true,
  });

  final String label;
  final List<T> items;
  final T? value;
  final ValueChanged<T?>? onChanged;

  /// How to render each item. Keeps the widget generic without forcing
  /// callers to implement `toString`.
  final String Function(T item) itemLabel;

  final String? hint;
  final String? error;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    // DropdownButtonFormField installs its own DefaultTextStyle from `style`,
    // which resets a null fontFamily instead of inheriting the ambient one.
    // Resolving the family here keeps the dropdown's text in the same face as
    // every other label. Production is unaffected (both resolve to the
    // platform default); without it the font only diverges where the ambient
    // family is explicit.
    final ambient = DefaultTextStyle.of(context).style;
    final itemStyle = AppTypography.bodyLarge.copyWith(
      color: enabled ? finance.textPrimary : finance.textDisabled,
      fontFamily: ambient.fontFamily,
      fontFamilyFallback: ambient.fontFamilyFallback,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTypography.label.copyWith(
            color: enabled ? finance.textPrimary : finance.textDisabled,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        DropdownButtonFormField<T>(
          initialValue: value,
          onChanged: enabled ? onChanged : null,
          isExpanded: true,
          icon: Icon(AppIcons.chevronDown, color: finance.textSecondary),
          style: itemStyle,
          decoration: InputDecoration(hintText: hint, errorText: error),
          items: [
            for (final item in items)
              DropdownMenuItem<T>(
                value: item,
                child: Text(itemLabel(item), style: itemStyle),
              ),
          ],
        ),
      ],
    );
  }
}

/// A date selector that opens the platform date picker.
///
/// Read-only text plus a calendar icon: typing a date is error-prone and
/// locale-dependent, and the picker already solves both.
class DateField extends StatelessWidget {
  const DateField({
    required this.label,
    required this.value,
    required this.onChanged,
    super.key,
    this.hint,
    this.error,
    this.enabled = true,
    this.firstDate,
    this.lastDate,
  });

  final String label;

  /// Pre-formatted display text, or `null` when nothing is chosen.
  /// Formatting is a localisation concern and stays with the caller.
  final String? value;

  final ValueChanged<DateTime> onChanged;

  /// Null for the plain "Select a date".
  final String? hint;
  final String? error;
  final bool enabled;
  final DateTime? firstDate;
  final DateTime? lastDate;

  Future<void> _pick(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: firstDate ?? DateTime(now.year - 5),
      lastDate: lastDate ?? now,
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final hasValue = value != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTypography.label.copyWith(
            color: enabled ? finance.textPrimary : finance.textDisabled,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Semantics(
          button: true,
          label: '$label. ${hasValue ? value! : hint}',
          excludeSemantics: true,
          child: InkWell(
            onTap: enabled ? () => _pick(context) : null,
            borderRadius: AppRadius.inputAll,
            child: Container(
              height: AppSpacing.controlHeight,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              decoration: BoxDecoration(
                color: context.colors.surface,
                borderRadius: AppRadius.inputAll,
                border: Border.all(
                  color: error != null ? finance.expense : finance.border,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    AppIcons.calendar,
                    size: AppIconSize.md,
                    color: finance.textSecondary,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Text(
                      hasValue ? value! : (hint ?? context.strings.datePickHint),
                      style: AppTypography.bodyLarge.copyWith(
                        color: hasValue
                            ? finance.textPrimary
                            : finance.textTertiary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (error != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            error!,
            style: AppTypography.caption.copyWith(color: finance.expenseText),
          ),
        ],
      ],
    );
  }
}

/// Currency selection.
///
/// The foundation for global expansion: TZS leads because Tanzania ships
/// first, and each option shows the code, the symbol and the name so a user
/// is never guessing what "KSh" means.
/// One of a small set of choices, as a pill.
///
/// Release 2 Phase J promoted this out of
/// `features/dashboard/.../period_selector.dart`, where it had been
/// `_PeriodChip` since Phase 05. The position hub needs the same control
/// for *Today / a date*, and two copies of a selectable pill is how the
/// two come to look slightly different — which is the rule this project
/// states as *a screen that needs something the system lacks adds it to
/// the system*.
///
/// Three things in it are load-bearing and were measured rather than
/// chosen:
///
/// - **`minTouchTarget` height**, even though the chip reads as small. A
///   32px target is a miss waiting to happen on a bus, and
///   `androidTapTargetGuideline` fails the build over it.
/// - **`excludeSemantics`** with a `selected` button node, so a screen
///   reader says *"This month, selected, button"* rather than reading the
///   label twice.
/// - **`Flexible` around the text.** A `Row` with an intrinsic child
///   overflows the moment that child is wider than the row, which at 2.0x
///   text a date label is.
class AppChoiceChip extends StatelessWidget {
  const AppChoiceChip({
    required this.label,
    required this.isSelected,
    required this.onTap,
    super.key,
    this.icon,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    final foreground = isSelected
        ? context.colors.onPrimary
        : finance.textSecondary;

    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: isSelected ? context.colors.primary : finance.surfaceMuted,
        borderRadius: const BorderRadius.all(Radius.circular(AppRadius.pill)),
        child: InkWell(
          onTap: onTap,
          borderRadius: const BorderRadius.all(Radius.circular(AppRadius.pill)),
          child: Container(
            constraints: const BoxConstraints(
              minHeight: AppSpacing.minTouchTarget,
            ),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: AppIconSize.sm, color: foreground),
                  const SizedBox(width: AppSpacing.xs),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: AppTypography.labelSmall.copyWith(color: foreground),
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

/// A toggle, with the asynchrony handled where it actually happens.
///
/// ## Why this exists rather than `Switch.adaptive`
///
/// Twelve call sites across six files used Material's switch directly —
/// nine as `Switch.adaptive` and three as plain `Switch` — so the app
/// shipped two different toggle shapes depending on which screen you were
/// on, and on iOS a third. That is the reason a design system has
/// components at all.
///
/// The substantive reason is the second one. Most of these switches drive
/// an **async** operation: a permission prompt, a settings write. Wired
/// straight to `Switch.onChanged`, that gives three defects which are
/// invisible until somebody has a slow connection:
///
/// * the thumb does not move until the operation finishes, so a toggle on a
///   poor connection looks broken and gets tapped again;
/// * tapping again while the first is in flight sends a second request;
/// * if the operation fails, the switch keeps whatever the caller last
///   rebuilt it with, which may not be what the server believes.
///
/// [AppSwitch] moves the thumb on the **tap**, ignores further taps until
/// the operation settles, and falls back to [value] when it does. So the
/// displayed state is optimistic for exactly as long as the work takes and
/// authoritative after it: a failure restores the real state without the
/// caller writing revert logic, because the caller never stopped owning the
/// truth.
///
/// ## Why it is painted rather than themed
///
/// A `Switch` can be coloured through `ThemeData`, and for a while that is
/// what this should have been. It cannot be given an **optimistic** value —
/// `Switch` renders what it is handed — so the animation and the state
/// handling have to live in the same widget, and once the thumb is being
/// positioned by an `Animation` the painting is four lines more.
///
/// The dimensions are the platform's: a 52x32 track and a 24 thumb, inside a
/// [AppSpacing.minTouchTarget] hit area. Matching them means a row's height
/// does not change as call sites migrate.
class AppSwitch extends StatefulWidget {
  const AppSwitch({
    required this.value,
    required this.onChanged,
    this.semanticLabel,
    super.key,
  });

  /// The real state, owned by the caller. The switch shows this except
  /// while a change it started is in flight.
  final bool value;

  /// Null disables the switch, which is Material's convention and the one
  /// every call site here already used.
  ///
  /// May return a `Future`; if it does, the switch stays optimistic and
  /// refuses further taps until it settles. The thumb returns to [value]
  /// when it does, whatever happened — which is the whole revert story, so
  /// long as a failed write leaves the caller's value alone.
  ///
  /// **It owns its own errors.** Every caller here already wraps the write
  /// in `try`/`catch` and reports through `AppSnackbar.error`, which is
  /// what §8 asks for. A throw escaping this callback is an unhandled
  /// async error in a gesture handler — a zone error, seen by nobody — so
  /// it is not a way to report anything. The switch does not catch it
  /// either: swallowing would make a failed write look like a successful
  /// one.
  final FutureOr<void> Function(bool value)? onChanged;

  /// What a screen reader calls it. The row around a switch usually carries
  /// the words, so this is for the cases where it does not.
  final String? semanticLabel;

  @override
  State<AppSwitch> createState() => _AppSwitchState();
}

class _AppSwitchState extends State<AppSwitch>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: AppMotion.fast,
    value: widget.value ? 1 : 0,
  );

  late final Animation<double> _slide = CurvedAnimation(
    parent: _motion,
    curve: AppMotion.curve,
  );

  /// What the user asked for, while the work is running. Null when nothing
  /// is in flight, which is also what makes a second tap a no-op.
  bool? _pending;

  bool get _enabled => widget.onChanged != null;
  bool get _shown => _pending ?? widget.value;

  @override
  void didUpdateWidget(AppSwitch old) {
    super.didUpdateWidget(old);
    // A value that changed underneath us — another screen, a sync, a
    // revert. Animate to it rather than jumping, so an asynchronous update
    // looks the same as a tap.
    if (_pending == null && widget.value != old.value) _settle();
  }

  void _settle() => widget.value ? _motion.forward() : _motion.reverse();

  Future<void> _toggle() async {
    final change = widget.onChanged;
    // Busy, or disabled. Not an error and not worth feedback: the thumb is
    // already where the user just put it.
    if (change == null || _pending != null) return;

    final wanted = !_shown;
    setState(() => _pending = wanted);
    wanted ? _motion.forward() : _motion.reverse();
    Feedback.forTap(context);

    try {
      await change(wanted);
    } finally {
      // **In a `finally`.** A failure has to hand the thumb back to the
      // caller's value as surely as a success does, and a screen that
      // rethrows must not leave the switch stuck optimistic.
      if (mounted) {
        setState(() => _pending = null);
        _settle();
      }
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return Semantics(
      label: widget.semanticLabel,
      toggled: _shown,
      enabled: _enabled,
      child: GestureDetector(
        onTap: _enabled ? _toggle : null,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          // The touch target, which is larger than the thing drawn in it.
          width: AppSpacing.minTouchTarget + _trackWidth - _thumbSize,
          height: AppSpacing.minTouchTarget,
          child: Center(
            child: AnimatedBuilder(
              animation: _slide,
              builder: (context, _) {
                // Disabled reads as *unavailable* rather than *off*: an off
                // switch and a switch you cannot use look identical
                // otherwise, which is the one state a toggle must not be
                // ambiguous about.
                // `colors.primary` and not `finance.accentMark`. The mark
                // is the specified hue and is validated against `surface`
                // only; this track carries a white thumb, and the ink is
                // the one derived to clear 4.5:1. `app_colors.dart` asks
                // for a measurement before anything else moves onto the
                // mark, and nobody has made one for this.
                final track = Color.lerp(
                  finance.borderStrong,
                  context.colors.primary,
                  _slide.value,
                )!;

                return Opacity(
                  opacity: _enabled ? 1 : 0.38,
                  child: Container(
                    width: _trackWidth,
                    height: _trackHeight,
                    padding: const EdgeInsets.all(_inset),
                    decoration: BoxDecoration(
                      color: track,
                      borderRadius: BorderRadius.circular(_trackHeight),
                    ),
                    child: Align(
                      // -1 to 1 is the whole travel, so the thumb needs no
                      // arithmetic against the track's width.
                      alignment: Alignment(_slide.value * 2 - 1, 0),
                      child: Container(
                        width: _thumbSize,
                        height: _thumbSize,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// Material's own measurements, so a row's height does not move as call
  /// sites migrate to this.
  static const double _trackWidth = 52;
  static const double _trackHeight = 32;
  static const double _inset = 4;
  static const double _thumbSize = _trackHeight - _inset * 2;
}
