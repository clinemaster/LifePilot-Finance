/// Which answer is still the one that was asked for.
///
/// ## The defect this exists to remove
///
/// A transcript search runs on **every keystroke** — `SearchField`'s
/// `onChanged` calls `find(words)`, which reads the server and then
/// assigns `state`. Typing *budget* starts six requests, and nothing
/// decided which of the six was allowed to win. Whichever answered last
/// did, and that need not be the last one asked for: the field says
/// *budget* while the list below it shows the results for *bud*.
///
/// The same shape was in the recordings list, which searches the same
/// way, and in the notification inbox, where `load` and `sync` both write
/// the inbox and can overlap — open the screen and pull to refresh before
/// the first read lands, and the older answer replaces the newer one.
///
/// §5 of the single-click directive asks for exactly this: *prevent older
/// API responses from overwriting newer results*.
///
/// ## Why a counter and not cancellation
///
/// The request cannot be cancelled — `package:http` has no cancellation
/// and the server has already done the work — so the honest thing is to
/// let it finish and **refuse to apply it**. That is one integer and no
/// timers, which matters: a debounce would also reduce the number of
/// requests, and would do it by adding the arbitrary delay §10 forbids,
/// while still leaving the ordering unsettled for anyone who types
/// slower than the delay.
///
/// ## How to use it
///
/// Take a ticket before the await, and check it after:
///
/// ```dart
/// final ticket = _latest.take();
/// final page = await repository.transcript(id, search: words);
/// if (!_latest.holds(ticket)) return;   // somebody typed again
/// state = TranscriptState(page: page);
/// ```
///
/// It is deliberately **not** a Riverpod provider and holds no state
/// anybody reads: one lives as a private field on the controller whose
/// reads it is ordering, so two controllers cannot interfere.
class Latest {
  int _issued = 0;

  /// Claim the next read. Everything issued before this is now stale.
  int take() => ++_issued;

  /// Whether [ticket] is still the newest read asked for.
  ///
  /// False once anything else has taken a ticket, which is the whole
  /// point: the answer arrived, and it is no longer the answer to the
  /// question being asked.
  bool holds(int ticket) => ticket == _issued;
}
