/// How long a mock repository pretends to take.
///
/// ## Why this is one file and not fifteen numbers
///
/// It was fifteen numbers. Every `Mock*Repository` carried its own
/// `this.delay = const Duration(milliseconds: ...)`, and no provider
/// passed anything, so those defaults were what a build with no backend
/// actually felt like: 220 for the account, 250 for the dashboard, 300
/// for reports, 700 for the assistant, 1,200 for onboarding. Nothing
/// chose those relative to each other — they are fifteen separate guesses
/// at the same question, which is `quota.py`'s rule showing up in Dart:
/// a value more than one feature needs moves to where all of them can
/// see it.
///
/// ## Why they are short now
///
/// Because the delay is simulating a network that is not there, and the
/// cost was being paid on every tap. A quarter of a second before a list
/// appears is the difference between an app that feels immediate and one
/// that feels like it is thinking, and in a demo build there is nothing
/// on the other end to wait for.
///
/// They are not **zero**, and that is deliberate. A repository that
/// answers synchronously never lets its screen paint a loading state, so
/// every skeleton, shimmer and spinner in the app would become
/// unreachable in the one build they are reviewed in — the same loss
/// `readsFail` exists to prevent for error states. [read] is long enough
/// to guarantee a frame of it and short enough that nobody waits.
///
/// Tests pass `Duration.zero` and are unaffected either way.
abstract final class MockDelay {
  const MockDelay._();

  /// Fetching something the user has already asked to see — and writing
  /// it back, because a mock has **one** `delay` covering both.
  ///
  /// Under the ~100ms at which a response stops feeling connected to the
  /// tap that caused it, and over a frame, so the loading state exists.
  ///
  /// There is deliberately no separate `write`. One was written and
  /// removed the same day: no mock distinguishes the two, so nothing
  /// could reference it, and a declaration nothing reads is the shape
  /// this repository treats as worse than a missing one — it looks
  /// decided, so the next person adds a second answer beside it.
  static const Duration read = Duration(milliseconds: 45);

  /// Something that is genuinely work — a model answering, a sentence
  /// being read. Here the waiting *is* the honest representation, so this
  /// is trimmed rather than removed.
  static const Duration think = Duration(milliseconds: 260);

  /// Signing in, which happens once and sets the tone for everything
  /// after it.
  static const Duration signIn = Duration(milliseconds: 420);
}
