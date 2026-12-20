import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/routes.dart';

/// Back to where a screen came from, or to the list it belongs to.
///
/// `pop` alone throws *there is nothing to pop* when a screen was reached
/// by a link rather than pushed — from a notification one day, and from a
/// test driving the route directly today, which is how this was found.
/// Recording an asset's new valuation must not end in a crash because of
/// how the form was opened.
///
/// The same helper `features/savings/presentation/leaving.dart` is, kept
/// per feature rather than shared because the only thing it needs to know
/// is this feature's own fallback.
void leave(BuildContext context, {String fallback = Routes.position}) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(fallback);
  }
}
