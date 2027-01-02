import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A counter that changes when the bytes an account is storing do.
///
/// ## The defect this exists to remove
///
/// `storageUsageProvider` read the account's usage once and watched
/// nothing. Nothing in `lib/` invalidated it. So the figure was whatever
/// it was the first time a screen asked, for the life of the process:
/// upload a scan or a meeting and the meter did not move.
///
/// The intent was written down twice and the wiring never existed.
/// `WalletActions._reload` says *"the detail, the files and **the meter**
/// all watch it"*, and the upload queue says *"the file list and **the
/// meter** are both wrong until this happens"* — and the meter watched
/// neither of the providers those lines invalidate.
///
/// The consumer that makes this more than a cosmetic number is the
/// recorder: `recorder_screen.dart` warns before capture when the account
/// is nearly full (risk R64), and was deciding whether to warn from a
/// figure that could not have changed since the app started.
///
/// ## Why a second counter, when `revision.dart` argues against one per
/// feature
///
/// Because these are genuinely different axes, which is the test that
/// docstring sets rather than one it fails. A transaction changes no
/// stored bytes and an upload moves no balance, so a single counter would
/// wake each reader for writes that cannot affect it — the over-firing
/// the ledger counter exists to stop. What it warns against is a counter
/// **per feature**, and this is not one: the wallet and the recorder both
/// bump this, which is the same cross-feature read `lifepilot_api/quota.py`
/// moved out of `wallet/` for (risks R51 and R63).
///
/// That is also why `storageUsageProvider` does not simply watch the
/// document list and the recording list: `features/account/` would have to
/// import two other features to ask about its own figure, which is the
/// dependency that module was created to avoid — and watching two whole
/// `AsyncValue`s would re-run it on their loading transitions as well.
///
/// Bumped by anything that stores or removes bytes; watched by anything
/// reporting how many there are. It carries no data and is not a cache
/// key: a reader woken by it still asks the server.
class StorageRevision extends Notifier<int> {
  @override
  int build() => 0;

  /// Bytes were stored or removed. Any figure describing them is stale.
  void bump() => state = state + 1;
}

final storageRevisionProvider = NotifierProvider<StorageRevision, int>(
  StorageRevision.new,
);
