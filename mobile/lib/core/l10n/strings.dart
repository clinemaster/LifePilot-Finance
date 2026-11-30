import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_strings.dart';

export '../../l10n/generated/app_strings.dart';

/// The app's words, from the widget that is about to show them.
///
/// ## Why an extension
///
/// `AppStrings.of(context)` appears in almost every build method in the
/// app. `context.strings` says the same thing in a third of the space,
/// which is the difference between a localised widget that still reads
/// like a widget and one buried in ceremony.
///
/// ## Non-null on purpose
///
/// `AppStrings.of` returns a nullable because a `MaterialApp` can be
/// built without the delegate. Ours never is — [LifePilotApp] installs
/// it at the root, and the one test harness that builds a widget on its
/// own installs it too. A null here is a wiring mistake, so it throws
/// with a sentence saying which, rather than making every call site
/// carry a `!`.
extension AppStringsX on BuildContext {
  AppStrings get strings {
    final strings = AppStrings.of(this);
    if (strings == null) {
      throw FlutterError(
        'No AppStrings above this widget.\n'
        'Add AppStrings.localizationsDelegates to the MaterialApp, or '
        'wrap the widget under test in one that has them.',
      );
    }
    return strings;
  }
}
