import '../../../core/audit/trail_event.dart';

export '../../../core/audit/trail_event.dart' show TrailEvent;

/// One thing that happened to this account.
///
/// The name this feature's screens read best, over the one definition in
/// `core/audit/trail_event.dart` — see that file for why there is one.
///
/// Phase 2 Stage 31 built the screen: `GET /api/v1/account/activity/` had
/// existed since Stage 13 with the question it answers written into its
/// own documentation — *"who opened my shared passport?"* — and nothing
/// in the app read it. The trail reached its owner only by asking for a
/// copy of all their data, which is a job, a download and a one-day
/// retention window to answer one question.
typedef AccountEvent = TrailEvent;
