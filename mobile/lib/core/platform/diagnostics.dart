/// What this app says about its own failures, and where it says it.
///
/// Phase 2 Stage 50, risk **R90** — which was raised on a claim that is
/// false, and the correction is the point of this file.
///
/// ## The claim
///
/// Stage 47 wrote `forget` and put this beside its one log line:
///
/// > *"`debugPrint` rather than `print`: it is rate-limited and **compiled
/// > out of a release build**, which is the right trade for a line nobody
/// > is waiting for."*
///
/// R90 followed from it: *a forgotten failure leaves no trace in a release
/// build*. Both are wrong, and Flutter's own docstring says so:
///
/// > *"The `debugPrint` function logs to console **even in release mode**.
/// > As per convention, calls to `debugPrint` should be within a debug mode
/// > check or an assert."*
///
/// `debugPrint` is a top-level variable holding `debugPrintThrottled`,
/// which calls `print`. There is no `kReleaseMode` anywhere near it. So
/// the trade the comment described was never made: the line is printed in
/// every build, and nine call sites in `lib/` were relying on it not to
/// be.
///
/// ## Why that matters more than the missing trace
///
/// Eight of those nine interpolate an **error object this app did not
/// write**: a `PlatformException` from the Google plugin, a keystore
/// failure, whatever a secure-storage backend decides to put in a
/// message. One of them adds the stack trace. The directive asks this
/// product to *protect sensitive information in logs*, and the content of
/// a platform error string is not ours to promise anything about —
/// `google_auth_repository` logs on the path that holds an **ID token**,
/// and `credential_store` on the one that reads it.
///
/// Nothing provably printed a credential. What was true is that nothing
/// stopped it, in the build where it would reach a real device's log.
///
/// ## The rule this file exists to make structural
///
/// **The only text this app logs about a failure is text it wrote
/// itself.** A label is a literal at the call site, authored by whoever
/// wrote the call; the error contributes its **type** and nothing else
/// unless this is a debug build, where the detail is what makes a log
/// worth reading. `test/core/logging_test.dart` fails the build on a
/// `print` or `debugPrint` anywhere else in `lib/`, and on a label that
/// is assembled rather than written.
///
/// ## And the trace is reachable
///
/// [failures] keeps the last few, in memory, holding exactly what the
/// release line holds — a time, the label, the error's type. Profile &
/// settings -> Review controls shows them, which is the half R90 asked
/// for: *"the intent is recorded in the call; the event is not recorded
/// anywhere."*
///
/// In memory and never in `KeyValueStore`, for decision D123's reason: a
/// record of what failed can name the thing it was doing, and a queue of
/// those on disk outlives the session that could explain them.
library;

import 'package:flutter/foundation.dart';

/// One failure, as much of it as is safe to keep.
@immutable
class NotedFailure {
  const NotedFailure({
    required this.when,
    required this.what,
    required this.type,
  });

  /// When it was noticed.
  final DateTime when;

  /// What the app was doing, as the call site wrote it.
  final String what;

  /// The error's runtime type — a class name, never its message.
  final String type;

  /// A diagnostic line, deliberately not translated.
  ///
  /// It names a code path and a class, and a translated code path is a
  /// second copy of the name. It is shown only in the section whose own
  /// subtitle says it goes away with the mock data.
  String get line =>
      '${_two(when.hour)}:${_two(when.minute)}:${_two(when.second)}'
      '  $what  ($type)';

  static String _two(int value) => value.toString().padLeft(2, '0');
}

/// The last few failures, newest first.
///
/// Bounded, because an app that fails in a loop must not grow a list
/// until it runs out of memory — which would turn a logging aid into a
/// second failure with no log at all.
class FailureLog extends ValueNotifier<List<NotedFailure>> {
  FailureLog({this.keep = 20}) : super(const []);

  /// How many are remembered.
  final int keep;

  void add(NotedFailure failure) {
    value = [failure, ...value].take(keep).toList(growable: false);
  }

  void clear() => value = const [];
}

/// Where [noteFailure] puts what it noticed.
final FailureLog failures = FailureLog();

/// The line that is printed, with [verbose] deciding how much of it.
///
/// Separate from [noteFailure] and taking the mode as an argument,
/// because *what a release build says* is the property worth a test and
/// `kDebugMode` cannot be flipped inside one.
String failureLine(String what, Object error, {required bool verbose}) {
  if (verbose) return '$what did not work: $error';

  // The type, and not `error.toString()`. A `PlatformException`'s message
  // is written by the platform; its class name is written by Flutter.
  return '$what did not work (${error.runtimeType})';
}

/// Note that [what] failed with [error]. The one logging path in `lib/`.
///
/// [stack] is printed in a debug build and kept nowhere, because a stack
/// trace names this app's own frames and is of no use to anybody holding
/// the phone.
void noteFailure(String what, Object error, [StackTrace? stack]) {
  failures.add(
    NotedFailure(
      when: DateTime.now(),
      what: what,
      type: error.runtimeType.toString(),
    ),
  );

  debugPrint(failureLine(what, error, verbose: kDebugMode));
  if (kDebugMode && stack != null) debugPrint('$stack');
}
