import 'dart:convert';

import '../../../core/storage/key_value_store.dart';
import '../domain/queued_upload.dart';

/// Keeps the *record* of an upload between launches, and nothing else.
///
/// Same arrangement as `BudgetStore` — a JSON list behind an interface — with
/// one difference that matters: what goes in is metadata only. The image is
/// not written down, deliberately, and `QueuedUpload.bytes` explains why.
///
/// What this buys is the honest half of failure recovery. A scan that was in
/// flight when the app was killed comes back as an item saying so, with the
/// document it belonged to, instead of disappearing and leaving somebody
/// believing their licence is filed.
class UploadStore {
  const UploadStore(this._store);

  final KeyValueStore _store;

  static const String _key = 'wallet.uploads';

  /// How many finished rows are worth keeping.
  ///
  /// A queue is a working list, not a history: the activity trail on the
  /// server is the record of what was uploaded, and this file is what is
  /// still happening. Ten is enough to explain a bad afternoon on a bad
  /// connection and small enough that nothing accumulates.
  static const int keep = 10;

  List<QueuedUpload> read() {
    final raw = _store.getString(_key);
    if (raw == null) return const [];

    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return [
        for (final entry in list)
          QueuedUpload.fromJson(entry as Map<String, dynamic>),
      ];
    } on Object {
      // Unreadable state is treated as none. Somebody loses the record of
      // an interrupted scan, which is recoverable by taking it again; a
      // crash on launch is not.
      return const [];
    }
  }

  Future<void> write(List<QueuedUpload> uploads) {
    final newestFirst = [...uploads]
      ..sort((a, b) => b.queuedAt.compareTo(a.queuedAt));

    return _store.setString(
      _key,
      jsonEncode([
        for (final upload in newestFirst.take(keep)) upload.toJson(),
      ]),
    );
  }

  Future<void> clear() => _store.remove(_key);
}
