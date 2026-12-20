import 'package:lifepilot_finance/features/position/data/mock_position_repository.dart';

/// A position repository that answers immediately.
///
/// Release 2 Phase J. The transaction form reads the account list, so
/// **every harness that opens that form now touches this feature** — and
/// the mock's 250ms delay is a pending timer at the end of a test that
/// never asked about a position at all.
///
/// The same arrangement `test/notifications/quiet_inbox.dart` has, for
/// the same reason: one override, written once, rather than a dozen
/// harnesses each growing their own copy of it and drifting. A harness
/// with its own seeded ledger overrides this in turn, which is what
/// `PositionHarness` does.
MockPositionRepository fastLedger({DateTime? now}) => MockPositionRepository(
  now: () => now ?? DateTime(2026, 12, 20, 11, 30),
  delay: Duration.zero,
);
