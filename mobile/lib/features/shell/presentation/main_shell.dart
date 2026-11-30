import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design_system/design_system.dart';
import '../../../core/l10n/strings.dart';

/// The app's permanent frame: five destinations and the bar that switches
/// between them.
///
/// ## Why the shell owns no content
///
/// It renders whatever branch go_router hands it. Keeping the frame free of
/// screen logic is what lets each tab keep its own navigation stack — open a
/// transaction, switch to Budgets, come back, and the transaction is still
/// open — which a single shared Navigator cannot do.
class MainShell extends StatelessWidget {
  const MainShell({required this.navigationShell, super.key});

  /// The current branch and the means to switch branches.
  final StatefulNavigationShell navigationShell;

  /// The five tabs, named in the reader's own language.
  ///
  /// A method rather than a constant because the labels are translated,
  /// and a `const` list cannot read a locale.
  static List<AppNavItem> destinations(BuildContext context) {
    final strings = context.strings;
    return [
      AppNavItem(icon: AppIcons.home, label: strings.navHome),
      AppNavItem(icon: AppIcons.transactions, label: strings.navActivity),
      AppNavItem(icon: AppIcons.budgets, label: strings.navBudgets),
      AppNavItem(icon: AppIcons.goals, label: strings.navGoals),
      AppNavItem(icon: AppIcons.assistant, label: strings.navAssistant),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: AppBottomNav(
        items: destinations(context),
        currentIndex: navigationShell.currentIndex,
        onChanged: (index) => navigationShell.goBranch(
          index,
          // Tapping the tab you are already on returns to the root of that
          // tab. It is the standard escape hatch from somewhere deep, and
          // without it a user four screens into Activity has to press back
          // four times.
          initialLocation: index == navigationShell.currentIndex,
        ),
      ),
    );
  }
}
