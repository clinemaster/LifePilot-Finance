import 'dart:async';

import 'diagnostics.dart';

/// Start [work], never wait for it, and **notice if it fails**.
///
/// Phase 2 Stage 47, risk **R89**.
///
/// ## Why this exists
///
/// A discarded future is a reasonable thing to want. Some work genuinely
/// should not be waited for: a plugin's `play` completes when playback
/// *finishes*, a `cancel` on the way out of a screen cannot change
/// anything the user will see, and the upload queue's record on disk is
/// written beside the list on screen rather than in front of it.
///
/// What is not reasonable is what happens when one of those **throws**.
/// The future has no listener, so the error goes to the zone — and Stage
/// 46 measured what that means in this project: in a test it is reported
/// or not depending on how long the test runs afterwards, and on a
/// phone it is reported nowhere at all. A plugin that fails silently is
/// a feature that stopped working and a log with nothing in it.
///
/// So `forget` is the one way to discard a future. It says in its call
/// what the work was, which is the sentence a maintainer reads in a log
/// when somebody says *"the reminders stopped arriving"*.
///
/// ## What it does not do
///
/// It does not retry, surface anything to the user, or decide that the
/// failure was unimportant. A failure the **user** needs to know about
/// does not belong here: that is a controller's job, and a controller
/// has a state to put it in. `forget` is for work whose failure nobody
/// can act on at the moment it happens.
///
/// ## What it said about itself, and what was true
///
/// This line used to be `debugPrint('$what did not work: $error')`, under
/// a comment claiming `debugPrint` is *"compiled out of a release
/// build"*. It is not — Flutter's own docstring says it logs in release
/// too, and that calls to it belong inside a debug check. So the error
/// object, written by whichever plugin threw it, was printed on a real
/// device's log in every build. `noteFailure` is where that is decided
/// now, once; see `diagnostics.dart`, risk **R90**.
///
/// `tests/core/discarded_futures_test.dart` fails the build on a
/// discarded future that neither goes through here nor calls something
/// that handles its own failure.
void forget(Future<void> work, {required String what}) {
  unawaited(
    work.catchError((Object error, StackTrace stack) {
      noteFailure(what, error, stack);
    }),
  );
}
