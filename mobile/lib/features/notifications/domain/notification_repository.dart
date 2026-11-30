import 'app_notification.dart';
import 'notification_settings.dart';

/// What came back from a sync.
class SyncResult {
  const SyncResult({
    required this.fresh,
    required this.unreadCount,
    required this.settings,
  });

  /// Only what the sync actually wrote.
  ///
  /// Usually empty: the server looks at the same figures every time and
  /// most of what it finds has already been said. The app raises a
  /// local notification for each of these and leaves the rest alone —
  /// which is what stops a week of catching up arriving as a week of
  /// buzzing.
  final List<AppNotification> fresh;

  final int unreadCount;

  /// The settings as the server holds them, returned with the sync so a
  /// second device picks up a choice made on the first without a
  /// separate request.
  final NotificationSettings settings;
}

/// Where notices come from.
abstract interface class NotificationRepository {
  /// The inbox, newest first.
  Future<NotificationInbox> inbox({bool unreadOnly = false});

  /// Asks the server to look at the account and write whatever is newly
  /// true. Returns only what it wrote.
  Future<SyncResult> sync();

  Future<void> markRead(String id, {bool isRead = true});

  Future<int> markAllRead();

  /// Dismisses one. The server keeps the record so the same notice is
  /// not written again — dismissing is a decision, not a pause.
  Future<void> dismiss(String id);

  Future<void> dismissAll();

  Future<NotificationSettings> settings();

  Future<NotificationSettings> updateSettings(NotificationChanges changes);
}

/// Thrown when the inbox cannot be reached.
class NotificationsUnavailable implements Exception {
  const NotificationsUnavailable(this.message);

  final String message;

  @override
  String toString() => message;
}
