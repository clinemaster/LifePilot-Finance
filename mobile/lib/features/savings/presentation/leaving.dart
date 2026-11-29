import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/routes.dart';

/// Back to where a screen came from, or to a sensible place.
///
/// `pop` alone throws when there is nothing to pop, which is what
/// happens when a screen is reached by a link rather than pushed — from
/// a notification one day, or from a test driving the route directly.
/// Saving a contribution must not end in a crash because of how the
/// screen was opened.
///
/// [fallback] is where to land instead: the goals list for the forms,
/// and the goal itself for the two movement screens, so "back" means
/// what the user expects either way.
void leave(BuildContext context, {String fallback = Routes.goals}) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(fallback);
  }
}
