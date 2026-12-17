import 'package:material_ui/material_ui.dart';

/// Whether figures are covered, carried down the tree.
///
/// ## Why this is ambient rather than a parameter
///
/// "Hide amounts" has to mean **every** amount. The first version of the
/// setting reached only the hero ring, and on the device the result made
/// the problem obvious: the net figure turned to dots while "Money in
/// TSh 1,820,000" and "Money out TSh 371,900" sat in full underneath it.
/// A control that says it hides amounts and leaves two of them on screen
/// is worse than no control, because somebody checking their phone in
/// public would believe it had worked.
///
/// Threading a flag through every card that might contain a figure would
/// have been the same bug waiting on whoever forgot a parameter. So
/// [MoneyText] — which is the one way this app draws an amount — asks
/// the tree instead, and anything under [ObscureAmounts] is covered
/// without its author doing anything.
///
/// ## It defaults to showing
///
/// [of] answers `false` when there is no ancestor, which is what keeps
/// this safe to add: a widget test that pumps a `MoneyText` on its own
/// gets the amount, exactly as before. The app installs one of these at
/// the root, fed by `amountsHiddenProvider`.
///
/// ## It is a curtain, not a lock
///
/// Hiding changes nothing about what is fetched, computed or stored, and
/// anybody holding the phone can tap the eye. Treating it as a security
/// control would be the mistake it invites.
class ObscureAmounts extends InheritedWidget {
  const ObscureAmounts({
    required this.hidden,
    required super.child,
    super.key,
  });

  final bool hidden;

  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<ObscureAmounts>()
          ?.hidden ??
      false;

  @override
  bool updateShouldNotify(ObscureAmounts oldWidget) =>
      oldWidget.hidden != hidden;
}
