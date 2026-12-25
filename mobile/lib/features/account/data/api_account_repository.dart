import '../../../core/api/api_client.dart';
import '../domain/activity.dart';
import '../domain/data_rights.dart';
import '../domain/storage_usage.dart';

/// The server's data rights, translated. Nothing else.
///
/// Four endpoints: `DELETE /account/`, `POST /account/restore/`, and
/// `POST`/`GET /account/export/`. Every rule they enforce is the
/// server's — one copy a day, a fourteen-day grace window, what a copy
/// contains — and none of it is repeated here.
class ApiAccountRepository implements AccountRepository {
  const ApiAccountRepository({required this.client});

  final ApiClient client;

  @override
  Future<DeletionRequest?> deletion() async {
    final body = await client.get('/account/');
    return _deletionFrom(body['deletion']);
  }

  @override
  Future<DeletionRequest> requestDeletion() async {
    final body = await client.deleteJson('/account/');
    final found = _deletionFrom(body['deletion']);
    if (found == null) {
      // The server answered 202 and said nothing about a deletion, which
      // no version of it does. Louder than returning a made-up date.
      throw const AccountUnavailable(
        'The server did not say when the account would be deleted.',
      );
    }
    return found;
  }

  @override
  Future<void> cancelDeletion() async {
    try {
      await client.post('/account/restore/', const {});
    } on ApiRejected catch (refused) {
      throw AccountUnavailable(refused.message, code: refused.code);
    }
  }

  @override
  Future<void> requestExport() async {
    try {
      await client.post('/account/export/', const {});
    } on ApiRejected catch (refused) {
      throw AccountUnavailable(refused.message, code: refused.code);
    }
  }

  @override
  Future<ExportCopy> export() async {
    final Map<String, dynamic> body;
    try {
      body = await client.get('/account/export/');
    } on ApiRejected catch (refused) {
      // 409 while it is being built, or when the job failed.
      throw AccountUnavailable(refused.message, code: refused.code);
    } on ApiNotFound catch (missing) {
      // 404: nobody has asked. An offer, not a failure.
      throw AccountUnavailable(missing.message, code: missing.code);
    }

    return ExportCopy(
      createdAt:
          DateTime.tryParse('${body['created_at']}')?.toLocal() ??
          DateTime.now(),
      byteSize: _int(body['byte_size']),
      // Absolute: strategy §7's promise is collected by opening this in a
      // browser, and a path with no host collects nothing. See
      // `ApiClient.absolute`.
      url: client.absolute('${body['url']}').toString(),
      checksum: '${body['checksum_sha256'] ?? ''}',
      expiresInSeconds: _int(body['expires_in_seconds']),
    );
  }

  DeletionRequest? _deletionFrom(Object? raw) {
    if (raw is! Map) return null;

    final requested = DateTime.tryParse('${raw['requested_at']}');
    if (requested == null) return null;

    return DeletionRequest(
      requestedAt: requested.toLocal(),
      purgeAfter: DateTime.tryParse('${raw['purge_after']}')?.toLocal(),
      canCancel: raw['can_cancel'] != false,
    );
  }

  int _int(Object? value) => switch (value) {
    final int whole => whole,
    final num other => other.round(),
    _ => 0,
  };

  @override
  Future<StorageUsage> usage() async {
    // Moved here from the wallet in Stage 27 (R63), unchanged except for
    // `recording_count`, which the server has sent since Stage 14 and
    // nothing read.
    final body = await client.get('/account/');
    final storage = body['storage'];
    if (storage is! Map<String, dynamic>) {
      // A server older than Stage 2. Unknown rather than zero: a meter
      // drawn at 0% would say the account is empty, which is a different
      // claim from "this server does not say".
      return const StorageUsage.unknown();
    }

    return StorageUsage(
      usedBytes: _int(storage['used_bytes']),
      quotaBytes: _int(storage['quota_bytes']),
      remainingBytes: _int(storage['remaining_bytes']),
      portionUsed: _double(storage['portion_used']),
      documentCount: _int(storage['document_count']),
      fileCount: _int(storage['file_count']),
      recordingCount: _int(storage['recording_count']),
    );
  }

  @override
  Future<List<AccountEvent>> activity({int limit = 50}) async {
    final body = await client.get(
      '/account/activity/',
      query: {'limit': '$limit'},
    );

    return [
      for (final row in (body['results'] as List<Object?>? ?? const [])
          .whereType<Map<String, dynamic>>())
        AccountEvent(
          event: '${row['event'] ?? ''}',
          // The server's English, kept as the fallback and nothing more:
          // `EventLabels` writes the words from `event`.
          label: '${row['label'] ?? ''}',
          targetKind: '${row['target_kind'] ?? ''}',
          targetId: '${row['target_id'] ?? ''}',
          sourceAddress: '${row['source_address'] ?? ''}',
          at: DateTime.tryParse('${row['at'] ?? ''}')?.toLocal() ??
              DateTime.now(),
        ),
    ];
  }

  static double _double(Object? value) =>
      value is num ? value.toDouble() : 0.0;
}
