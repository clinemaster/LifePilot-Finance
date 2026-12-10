import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One switch that makes every read fail, for looking at error states.
///
/// Phase 2 Stage 23, closing risk **R72**.
///
/// ## What was wrong
///
/// `CLAUDE.md` states the rule as settled practice: *a mock needs a
/// scenario for every state a screen can show, including the ones a
/// working server never produces.* Every list in this app has an error
/// state — `ErrorState`, with a title and a *try again* — and in a build
/// with no backend **two of twelve** mock repositories could reach one:
/// the notepad (Stage 7) and the wallet (Stage 22).
///
/// Ten could not. Which means ten screens shipped an error state that
/// nobody had looked at, in a product whose review affordances are
/// otherwise thorough.
///
/// ## Why one switch and not ten scenarios
///
/// The per-module scenarios stay, because what they model is specific:
/// `quotaFull`, `uploadFails`, `ocrFails`, `draftWaiting`,
/// `deletionStarted`. Those are states only one module has.
///
/// *The read failed* is not like that. It is the **same** state in every
/// module, produced by the same cause — no signal — and ten enums would
/// have been ten copies of one idea, ten labels to translate, and ten
/// chances to forget the eleventh. One switch turns all of them on at
/// once, which is also how a reviewer would want to use it: flip it, walk
/// the app, see every screen's answer to *there is no connection*.
///
/// ## It is a callback, not a watched provider
///
/// Each mock takes `readsFail` and calls it **when a read happens**, so
/// flipping the switch does not rebuild the repositories. That matters:
/// the mocks hold their seeded data in memory, and rebuilding one throws
/// away the meeting somebody was looking at — the same reason
/// `MockMeetingsScenarioController.select` hands the scenario to the
/// instance rather than replacing it.
///
/// The cost is that a screen already on display keeps what it loaded.
/// Pull to refresh, or leave and come back, and it fails. That is the
/// honest behaviour of a switch that changes what the *next* request
/// does, and it is what a reviewer gets on a real flaky connection too.
class BrokenReadsController extends Notifier<bool> {
  @override
  bool build() => false;

  void select(bool broken) => state = broken;

  void toggle() => state = !state;
}

/// Whether every mock read should fail. False everywhere but Review
/// controls, and gone with the mock data.
final brokenReadsProvider = NotifierProvider<BrokenReadsController, bool>(
  BrokenReadsController.new,
);

/// The default every mock carries: reads work.
///
/// A top-level function rather than `false` inline, so the dozens of
/// places that build a mock in a unit test keep working untouched — and
/// so the parameter reads as *what decides*, not as *a flag*.
bool readsWork() => false;
