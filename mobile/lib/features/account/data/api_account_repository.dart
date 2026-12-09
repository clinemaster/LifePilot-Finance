import '../../../core/api/api_client.dart';
import '../domain/data_rights.dart';

/// The server's data rights, translated. Nothing else.
///
/// Four endpoints: `DELETE /account/`, `POST /account/restore/`, and
/// `POST`/`GET /account/export/`. Every rule they enforce is the
/// server's — one copy a day, a fourteen-day grace window, what a copy
/// contains — and none of it is repeated here.
class ApiAccountRightsRepository implements AccountRightsRepository {
  const ApiAccountRightsRepository({required this.client});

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
      url: '${body['url']}',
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
}
