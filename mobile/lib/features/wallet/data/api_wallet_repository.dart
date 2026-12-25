import 'dart:typed_data';

import '../../../core/api/api_client.dart';
import '../domain/document.dart';
import '../domain/document_event.dart';
import '../domain/document_file.dart';
import '../domain/document_share.dart';
import '../domain/expiry.dart';
import '../domain/wallet_repository.dart';

/// Documents, from the server.
///
/// ## Translation only
///
/// Every figure arrives finished: `days_until_expiry`, `expiry_state`,
/// `kind_label`, `file_count`, `byte_size`, the document's rolled-up
/// `ocr_state`, and every number in `storage`. Nothing here computes one, and
/// a `+` or a `-` appearing in this file over any of them would be the defect
/// Rule 1 exists to prevent.
///
/// ## The upload is three requests and one method
///
/// Ticket, bytes, confirm (decision D18). A screen should not have to
/// sequence those, and the one failure worth handling — bytes sent, confirm
/// lost — is handled by the queue above rather than by whatever screen
/// happened to call this.
///
/// The bytes go through `ApiClient.putBytes`, which deliberately sends **no
/// credential**: the ticket's URL may point at an object store in
/// production, and the signed token in the path is the authorisation.
class ApiWalletRepository implements WalletRepository {
  const ApiWalletRepository({required this.client});

  final ApiClient client;

  static const String _documents = '/documents/';

  // --- kinds --------------------------------------------------------------

  @override
  Future<List<DocumentKind>> kinds() async {
    final body = await client.get('/document-kinds/');

    return [
      for (final row in _rows(body['results']))
        DocumentKind(
          id: '${row['id'] ?? ''}',
          label: '${row['label'] ?? row['id'] ?? ''}',
        ),
    ];
  }

  // --- documents ----------------------------------------------------------

  @override
  Future<DocumentPage> documents({
    String? kind,
    String search = '',
    int? expiringWithinDays,
    bool includeDeleted = false,
    int offset = 0,
  }) async {
    final body = await client.get(
      _documents,
      query: {
        if (kind != null && kind.isNotEmpty) 'kind': kind,
        if (search.trim().isNotEmpty) 'search': search.trim(),
        if (expiringWithinDays != null)
          'expiring_within_days': '$expiringWithinDays',
        if (includeDeleted) 'include_deleted': 'true',
        if (offset > 0) 'offset': '$offset',
      },
    );

    return DocumentPage(
      documents: [for (final row in _rows(body['results'])) _documentFrom(row)],
      count: _int(body['count']),
      total: _int(body['total_count']),
      nextOffset: body['next_offset'] is int ? body['next_offset'] as int : null,
    );
  }

  @override
  Future<Document?> byId(String id) async {
    try {
      return _documentFrom(await client.get('$_documents$id/'));
    } on ApiNotFound {
      // A detail screen opened from a stale list is ordinary.
      return null;
    }
  }

  @override
  Future<Document?> reveal(String id) async {
    try {
      return _documentFrom(
        await client.get('$_documents$id/', query: const {'reveal': 'true'}),
      );
    } on ApiNotFound {
      return null;
    }
  }

  @override
  Future<Document> create(DocumentDraft draft) async =>
      _documentFrom(await client.post(_documents, _draftBody(draft)));

  @override
  Future<Document> update(String id, DocumentDraft draft) async =>
      _documentFrom(await client.patch('$_documents$id/', _draftBody(draft)));

  @override
  Future<void> delete(String id) => client.delete('$_documents$id/');

  // --- files --------------------------------------------------------------

  @override
  Future<List<DocumentFile>> files(String documentId) async {
    final body = await client.get('$_documents$documentId/files/');

    return [for (final row in _rows(body['results'])) _fileFrom(row)];
  }

  @override
  Future<String> downloadUrl(String documentId, String fileId) async {
    final body = await client.get(
      '$_documents$documentId/files/$fileId/download/',
    );

    // Absolute, because this is handed to the phone's browser as well as
    // to `fetchBytes` — a PDF has no renderer here — and a browser cannot
    // open a path with no host. `absolute` leaves an `s3` presigned URL
    // exactly as it arrived.
    final signed = '${body['url'] ?? ''}';
    if (signed.isEmpty) return signed;
    return client.absolute(signed).toString();
  }

  @override
  Future<Uint8List> scanBytes(String documentId, String fileId) async {
    // Two requests, and the second one does not go through `ApiClient`:
    // the signed URL points at the **store**, which since Phase 2 may be
    // an object store that this server never sees the fetch of. Sending
    // it through a client that attaches an `Authorization` header would
    // be sending this account's credential to somewhere that is not this
    // account's server.
    final url = await downloadUrl(documentId, fileId);
    return client.fetchBytes(url);
  }

  @override
  Future<void> deleteFile(String documentId, String fileId) =>
      client.delete('$_documents$documentId/files/$fileId/');

  @override
  Future<DocumentFile> upload(
    String documentId, {
    required List<int> bytes,
    required String contentType,
    ScanSide side = ScanSide.unstated,
  }) async {
    // 1. Ask where the bytes go. The server checks the type, the size, the
    //    per-document count and the account's quota here, so a refusal
    //    arrives before a minute of somebody's mobile data is spent.
    final ticket = await client.post('$_documents$documentId/files/', {
      'content_type': contentType,
      'byte_size': bytes.length,
      // Sent on the **ticket** rather than the confirm, because the server
      // writes the row there and the confirm only fills in what the store
      // measured. An omitted side and an explicit `''` mean the same thing
      // — nobody said — so this is always sent.
      'side': side.wire,
    });

    final fileId = '${ticket['id']}';
    final uploadPath = '${ticket['upload_url'] ?? ''}';

    // 2. Send them, with no credential — see `ApiClient.putBytes`.
    await client.putBytes(uploadPath, bytes: bytes, contentType: contentType);

    // 3. Confirm, which is where the row becomes real and the figures on it
    //    become the store's rather than ours.
    return _fileFrom(
      await client.post('$_documents$documentId/files/$fileId/confirm/', const {}),
    );
  }

  // --- reading ------------------------------------------------------------

  @override
  Future<DocumentFile> requestReading(String documentId, String fileId) async {
    final body = await client.post(
      '$_documents$documentId/files/$fileId/ocr/',
      const {},
    );

    // Two shapes come back from this endpoint: a job and a file while the
    // reading is pending, or the text itself when it is already done. Only
    // the file matters here — the text is fetched by `textOf`, which is the
    // method a screen showing it calls.
    final file = body['file'];
    if (file is Map<String, dynamic>) return _fileFrom(file);

    // Already read. The state is the one fact this method owes its caller.
    return DocumentFile(
      id: fileId,
      contentType: '',
      byteSize: 0,
      uploadState: FileUploadState.stored,
      ocrState: OcrState.done,
    );
  }

  @override
  Future<OcrText?> textOf(String documentId, String fileId) async {
    try {
      final body = await client.get(
        '$_documents$documentId/files/$fileId/ocr/',
      );

      return OcrText(
        fileId: fileId,
        text: '${body['text'] ?? ''}',
        characterCount: _int(body['character_count']),
        language: '${body['language'] ?? ''}',
        provider: '${body['provider'] ?? ''}',
      );
    } on ApiNotFound {
      // Nobody has asked for this file to be read.
      return null;
    } on ApiRejected {
      // Queued, running, unsupported or failed — a 409, and the *file's*
      // `ocr_state` is what says which. Returning null keeps that one
      // question in one place instead of two.
      return null;
    }
  }

  // --- what happened ------------------------------------------------------

  @override
  Future<List<DocumentEvent>> activity(String documentId) async {
    final body = await client.get('$_documents$documentId/activity/');

    return [
      for (final row in _rows(body['results']))
        DocumentEvent(
          event: '${row['event'] ?? ''}',
          // The server's wording, in the language `Accept-Language` asked
          // for. Nothing here words an event — see `DocumentEvent`.
          label: '${row['label'] ?? row['event'] ?? ''}',
          at: _parseDate(row['at']) ?? DateTime.now(),
          sourceAddress: '${row['source_address'] ?? ''}',
        ),
    ];
  }

  // --- sharing ------------------------------------------------------------

  @override
  Future<List<DocumentShare>> shares(String documentId) async {
    final body = await client.get('$_documents$documentId/shares/');

    return [for (final row in _rows(body['results'])) _shareFrom(row)];
  }

  @override
  Future<DocumentShare> share(
    String documentId, {
    required ShareDuration duration,
    int? maxViews,
  }) async {
    final body = await client.post('$_documents$documentId/shares/', {
      'expires_in_hours': duration.hours,
      // Omitted rather than sent as null: the server reads an absent
      // `max_views` as "no cap", which is the ordinary case.
      'max_views': ?maxViews,
    });

    return _shareFrom(body);
  }

  @override
  Future<void> revokeShare(String documentId, String shareId) =>
      client.delete('$_documents$documentId/shares/$shareId/');

  // --- the allowance ------------------------------------------------------



  // --- turning JSON into objects -----------------------------------------

  Map<String, Object?> _draftBody(DocumentDraft draft) => {
    'kind': draft.kind,
    'title': draft.title.trim(),
    // Sent only when there is an intention about it. Null means "leave it
    // alone" and an empty string means "clear it", and those are different
    // requests — see `DocumentDraft.documentNumber`. The null-aware `?`
    // omits the key entirely rather than sending `null`, which the server
    // would read as the second intention.
    'document_number': ?draft.documentNumber,
    'education_level': draft.educationLevel.trim(),
    'issuing_authority': draft.issuingAuthority.trim(),
    'issued_on': _date(draft.issuedOn),
    'expires_on': _date(draft.expiresOn),
    if (draft.remindDaysBefore != null)
      'remind_days_before': draft.remindDaysBefore,
    'notes': draft.notes,
  };

  Document _documentFrom(Map<String, dynamic> row) => Document(
    id: '${row['id']}',
    kind: '${row['kind'] ?? ''}',
    kindLabel: '${row['kind_label'] ?? row['kind'] ?? ''}',
    title: '${row['title'] ?? ''}',
    documentNumber: '${row['document_number'] ?? ''}',
    hasNumber: row['has_number'] == true,
    numberRevealed: row['number_revealed'] == true,
    educationLevel: '${row['education_level'] ?? ''}',
    educationLevelLabel: '${row['education_level_label'] ?? ''}',
    issuingAuthority: '${row['issuing_authority'] ?? ''}',
    issuedOn: _parseDate(row['issued_on']),
    expiresOn: _parseDate(row['expires_on']),
    remindDaysBefore: _int(row['remind_days_before']),
    // Straight off the wire, both of them. See the class docstring.
    daysUntilExpiry: row['days_until_expiry'] is int
        ? row['days_until_expiry'] as int
        : null,
    expiryState: ExpiryState.parse(row['expiry_state'] as String?),
    fileCount: _int(row['file_count']),
    byteSize: _int(row['byte_size']),
    ocrState: OcrState.parse(row['ocr_state'] as String?),
    // Both the server's. Which kinds have two faces is a list, and a second
    // copy of it in Dart would disagree the day a kind is added.
    asksForSides: row['asks_for_sides'] == true,
    missingSides: [
      for (final side in _strings(row['missing_sides']))
        ScanSide.fromName(side),
    ],
    notes: '${row['notes'] ?? ''}',
    deletedAt: _parseDate(row['deleted_at']),
  );

  DocumentFile _fileFrom(Map<String, dynamic> row) => DocumentFile(
    id: '${row['id']}',
    contentType: '${row['content_type'] ?? ''}',
    byteSize: _int(row['byte_size']),
    uploadState: FileUploadState.parse(row['upload_state'] as String?),
    ocrState: OcrState.parse(row['ocr_state'] as String?),
    pageCount: row['page_count'] is int ? row['page_count'] as int : null,
    checksum: '${row['checksum_sha256'] ?? ''}',
    side: ScanSide.fromName(row['side'] as String?),
  );

  DocumentShare _shareFrom(Map<String, dynamic> row) => DocumentShare(
    id: '${row['id']}',
    state: ShareState.parse(row['state'] as String?),
    expiresAt: _parseDate(row['expires_at']) ?? DateTime.now(),
    createdAt: _parseDate(row['created_at']) ?? DateTime.now(),
    // Present on creation and never again.
    token: row['token'] as String?,
    path: row['path'] as String?,
    maxViews: row['max_views'] is int ? row['max_views'] as int : null,
    viewCount: _int(row['view_count']),
    viewsLeft: row['views_left'] is int ? row['views_left'] as int : null,
    revokedAt: _parseDate(row['revoked_at']),
  );

  static Iterable<Map<String, dynamic>> _rows(Object? value) =>
      (value as List<Object?>? ?? const []).whereType<Map<String, dynamic>>();

  static Iterable<String> _strings(Object? value) =>
      (value as List<Object?>? ?? const []).whereType<String>();

  static int _int(Object? value) => value is int
      ? value
      : value is num
      ? value.toInt()
      : 0;


  static String? _date(DateTime? value) => value == null
      ? null
      : '${value.year.toString().padLeft(4, '0')}-'
            '${value.month.toString().padLeft(2, '0')}-'
            '${value.day.toString().padLeft(2, '0')}';

  static DateTime? _parseDate(Object? value) {
    if (value is! String || value.isEmpty) return null;
    return DateTime.tryParse(value);
  }
}