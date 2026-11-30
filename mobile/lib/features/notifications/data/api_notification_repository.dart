import '../../../core/api/api_client.dart';
import '../../../core/l10n/date_labels.dart';
import '../../../core/l10n/strings.dart';
import '../domain/app_notification.dart';
import '../domain/notification_repository.dart';
import '../domain/notification_settings.dart';

/// The inbox, from the server.
///
/// ## No push, and the reason
///
/// There is no Firebase project here, no service-account key and no
/// `google-services.json` in the APK. The server works out what is
/// worth saying and keeps it; this collects it on sync and the device
/// raises a local notification for anything new.
///
/// For a single-user product on a home server that is what push would
/// buy, minus a Google dependency and a credential to protect. The cost
/// is honest: a notice written while the app has been closed for days
/// is read when it next opens, not before.
class ApiNotificationRepository implements NotificationRepository {
  ApiNotificationRepository({
    required this.client,
    required this.now,
    AppStrings? strings,
  }) : strings = strings ?? DateLabels.fallback.strings;

  final ApiClient client;
  final DateTime Function() now;

  /// The words its failure sentences are written in.
  final AppStrings strings;

  static const String _path = '/notifications/';

  @override
  Future<NotificationInbox> inbox({bool unreadOnly = false}) async {
    final body = await _get(
      _path,
      query: {if (unreadOnly) 'unread': 'true'},
    );

    return NotificationInbox(
      notices: _noticesFrom(body['results']),
      unreadCount: _int(body['unread_count']),
    );
  }

  @override
  Future<SyncResult> sync() async {
    final Map<String, dynamic> body;
    try {
      body = await client.post(
        '${_path}sync/',
        // The device's date, so "this month" is the user's month and a
        // notice written just after midnight is filed on the right day.
        {'today': _dateOnly(now())},
      );
    } on ApiFailure catch (failure) {
      throw NotificationsUnavailable(_sentenceFor(failure));
    }

    return SyncResult(
      fresh: _noticesFrom(body['new']),
      unreadCount: _int(body['unread_count']),
      settings: _settingsFrom(
        body['preferences'] as Map<String, dynamic>? ?? const {},
      ),
    );
  }

  @override
  Future<void> markRead(String id, {bool isRead = true}) async {
    await client.patch('$_path$id/', {'is_read': isRead});
  }

  @override
  Future<int> markAllRead() async {
    final body = await client.post('${_path}read-all/', const {});
    return _int(body['marked']);
  }

  @override
  Future<void> dismiss(String id) => client.delete('$_path$id/');

  @override
  Future<void> dismissAll() async {
    // DELETE on the collection. The server keeps the records so the
    // same notices are not written again.
    await client.delete(_path);
  }

  @override
  Future<NotificationSettings> settings() async =>
      _settingsFrom(await _get('${_path}preferences/'));

  @override
  Future<NotificationSettings> updateSettings(
    NotificationChanges changes,
  ) async {
    final body = await client.patch(
      '${_path}preferences/',
      changes.toJson(),
    );
    return _settingsFrom(body);
  }

  // --------------------------------------------------------------- shapes

  Future<Map<String, dynamic>> _get(
    String path, {
    Map<String, String?>? query,
  }) async {
    try {
      return await client.get(path, query: query);
    } on ApiFailure catch (failure) {
      throw NotificationsUnavailable(_sentenceFor(failure));
    }
  }

  List<AppNotification> _noticesFrom(Object? value) => [
    for (final row in (value as List<Object?>? ?? const [])
        .whereType<Map<String, dynamic>>())
      _notice(row),
  ];

  AppNotification _notice(Map<String, dynamic> row) => AppNotification(
    id: '${row['id']}',
    kind: NoticeKind.fromName(row['kind'] as String?),
    title: '${row['title'] ?? ''}',
    body: '${row['body'] ?? ''}',
    quietTitle: '${row['quiet_title'] ?? ''}',
    quietBody: '${row['quiet_body'] ?? ''}',
    target: '${row['target'] ?? ''}',
    targetId: '${row['target_id'] ?? ''}',
    template: '${row['template'] ?? ''}',
    params: row['params'] as Map<String, dynamic>? ?? const {},
    isRead: row['is_read'] == true,
    createdAt: _dateFrom(row['created_at']) ?? now(),
  );

  NotificationSettings _settingsFrom(Map<String, dynamic> body) {
    final sent = body['channels'] as Map<String, dynamic>? ?? const {};

    return NotificationSettings(
      channels: {
        for (final channel in NoticeChannel.values)
          channel: sent[channel.key] == true,
      },
      enabled: body['enabled'] != false,
      quietContent: body['quiet_content'] == true,
      reminderMinute: _int(body['reminder_minute'], fallback: 20 * 60),
      reminderDays: [
        for (final day in (body['reminder_days'] as List<Object?>? ?? const []))
          if (day is int) day,
      ],
    );
  }

  /// A failure, as a sentence the user can act on.
  String _sentenceFor(ApiFailure failure) => switch (failure) {
    ApiUnreachable() => strings.noticeOfflineCatchUp,
    ApiUnauthorized() => strings.sessionExpired,
    _ => strings.noticeLoadFailed,
  };

  static int _int(Object? value, {int fallback = 0}) => switch (value) {
    final int number => number,
    final String text => int.tryParse(text) ?? fallback,
    _ => fallback,
  };

  static DateTime? _dateFrom(Object? value) {
    if (value is! String || value.isEmpty) return null;
    return DateTime.tryParse(value)?.toLocal();
  }

  static String _dateOnly(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';
}
