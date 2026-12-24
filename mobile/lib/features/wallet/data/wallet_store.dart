import 'dart:convert';

import '../../../core/audit/trail_event.dart';
import '../../../core/storage/key_value_store.dart';
import '../domain/document_file.dart';
import '../domain/document_share.dart';
import 'mock_wallet_repository.dart';

/// Keeps a **mock** wallet between launches.
///
/// ## Why this exists, and what it reverses
///
/// `MockWalletRepository` kept nothing for fifty-odd stages, and said so in
/// its own docstring: a reviewer who types their real NIDA number into a
/// demo build should not find it in `shared_preferences` afterwards. That is
/// D123's instinct applied to a demo, and the cost was invisible until
/// somebody used the app the way a person does — they added a scan, closed
/// the app, opened it again, and their document was gone. Reported as
/// *"uploaded documents are not saved"*, which is exactly what it looked
/// like.
///
/// The owner asked for persistence knowing the trade. This is it.
///
/// ## The two fields that are deliberately not written
///
/// **`number` and the OCR `texts`.** They are the two things this product
/// encrypts at rest on the server — `fieldcrypt`, decisions D76 and D112 —
/// and the reason the second is on that list is the reason it is on this
/// one: *the text of a card contains the number*. Writing either into
/// `shared_preferences` would put a NIDA number on the phone in the clear,
/// which is the one outcome the old behaviour existed to prevent and the one
/// that has nothing to do with the problem being fixed.
///
/// Everything a person would notice is kept: the document, its kind, title,
/// authority, dates, reminder window and notes; **its scans, with which face
/// each one is**; its share links; and its activity trail. A restored
/// document asks for its number again, and `has_number` is false until it is
/// given — which is the honest state rather than a silent blank.
///
/// Nothing here is a model for the API build. An API build never constructs
/// this class: the server is where a real wallet lives, and
/// `walletRepositoryProvider` picks `ApiWalletRepository` the moment
/// `API_BASE_URL` is compiled in.
class WalletStore {
  const WalletStore(this._store);

  final KeyValueStore _store;

  static const String _key = 'wallet.documents';

  /// What was saved, or **null** when nothing ever was.
  ///
  /// Null and empty are different answers and the caller needs both: null
  /// means *seed a demo wallet*, and an empty list means *somebody deleted
  /// everything*, which must not be undone by reseeding on the next launch.
  List<HeldDocument>? read() {
    final raw = _store.getString(_key);
    if (raw == null) return null;

    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return [
        for (final entry in list) _documentFrom(entry as Map<String, dynamic>),
      ];
    } on Object {
      // Unreadable state is treated as never-saved, so the next launch
      // seeds a working demo instead of opening to an error. The shape of
      // this file changes whenever a field is added, and a reviewer losing
      // demo documents is recoverable where a crash on launch is not.
      return null;
    }
  }

  Future<void> write(List<HeldDocument> held) => _store.setString(
    _key,
    jsonEncode([for (final document in held) _documentTo(document)]),
  );

  Future<void> clear() => _store.remove(_key);

  // --- one document ---------------------------------------------------

  static Map<String, Object?> _documentTo(HeldDocument held) => {
    'id': held.id,
    'kind': held.kind,
    'title': held.title,
    // `number` and `texts` are absent on purpose. See the class docstring.
    'education_level': held.educationLevel,
    'issuing_authority': held.issuingAuthority,
    'issued_on': held.issuedOn?.toIso8601String(),
    'expires_on': held.expiresOn?.toIso8601String(),
    'remind_days_before': held.remindDaysBefore,
    'notes': held.notes,
    'deleted_at': held.deletedAt?.toIso8601String(),
    'files': [for (final file in held.files) _fileTo(file)],
    'shares': [for (final share in held.shares) _shareTo(share)],
    'events': [for (final event in held.events) _eventTo(event)],
  };

  static HeldDocument _documentFrom(Map<String, dynamic> row) => HeldDocument(
    id: '${row['id']}',
    kind: '${row['kind'] ?? ''}',
    title: '${row['title'] ?? ''}',
    educationLevel: '${row['education_level'] ?? ''}',
    issuingAuthority: '${row['issuing_authority'] ?? ''}',
    issuedOn: _date(row['issued_on']),
    expiresOn: _date(row['expires_on']),
    remindDaysBefore: row['remind_days_before'] is int
        ? row['remind_days_before'] as int
        : null,
    notes: '${row['notes'] ?? ''}',
    deletedAt: _date(row['deleted_at']),
    files: [for (final file in _rows(row['files'])) _fileFrom(file)],
    shares: [for (final share in _rows(row['shares'])) _shareFrom(share)],
    events: [for (final event in _rows(row['events'])) _eventFrom(event)],
  );

  // --- one scan -------------------------------------------------------

  static Map<String, Object?> _fileTo(DocumentFile file) => {
    'id': file.id,
    'content_type': file.contentType,
    'byte_size': file.byteSize,
    'upload_state': file.uploadState.name,
    'ocr_state': file.ocrState.name,
    'page_count': file.pageCount,
    'checksum': file.checksum,
    // Release 2 Phase R. Without this a restored ID forgets which
    // photograph is its back, which is the thing that phase added.
    'side': file.side.wire,
  };

  static DocumentFile _fileFrom(Map<String, dynamic> row) => DocumentFile(
    id: '${row['id']}',
    contentType: '${row['content_type'] ?? ''}',
    byteSize: row['byte_size'] is int ? row['byte_size'] as int : 0,
    uploadState: FileUploadState.parse('${row['upload_state']}'),
    ocrState: OcrState.parse('${row['ocr_state']}'),
    pageCount: row['page_count'] is int ? row['page_count'] as int : null,
    checksum: '${row['checksum'] ?? ''}',
    side: ScanSide.fromName(row['side'] as String?),
  );

  // --- one link -------------------------------------------------------
  //
  // The **token** is not written, for the reason the server stores a share
  // token hashed and shows it once: it is the capability itself. A restored
  // link is a link somebody can see and revoke, not one they can re-copy.

  static Map<String, Object?> _shareTo(DocumentShare share) => {
    'id': share.id,
    'state': share.state.name,
    'expires_at': share.expiresAt.toIso8601String(),
    'created_at': share.createdAt.toIso8601String(),
    'max_views': share.maxViews,
    'view_count': share.viewCount,
    'views_left': share.viewsLeft,
    'revoked_at': share.revokedAt?.toIso8601String(),
  };

  static DocumentShare _shareFrom(Map<String, dynamic> row) => DocumentShare(
    id: '${row['id']}',
    state: ShareState.parse('${row['state']}'),
    expiresAt: _date(row['expires_at']) ?? DateTime.fromMillisecondsSinceEpoch(0),
    createdAt: _date(row['created_at']) ?? DateTime.fromMillisecondsSinceEpoch(0),
    maxViews: row['max_views'] is int ? row['max_views'] as int : null,
    viewCount: row['view_count'] is int ? row['view_count'] as int : 0,
    viewsLeft: row['views_left'] is int ? row['views_left'] as int : null,
    revokedAt: _date(row['revoked_at']),
  );

  // --- one trail entry -------------------------------------------------

  static Map<String, Object?> _eventTo(TrailEvent event) => {
    'event': event.event,
    'at': event.at.toIso8601String(),
    'target_kind': event.targetKind,
    'target_id': event.targetId,
  };

  static TrailEvent _eventFrom(Map<String, dynamic> row) => TrailEvent(
    event: '${row['event'] ?? ''}',
    at: _date(row['at']) ?? DateTime.fromMillisecondsSinceEpoch(0),
    targetKind: '${row['target_kind'] ?? ''}',
    targetId: '${row['target_id'] ?? ''}',
  );

  // --- reading loosely -------------------------------------------------

  static Iterable<Map<String, dynamic>> _rows(Object? value) =>
      (value as List<Object?>? ?? const []).whereType<Map<String, dynamic>>();

  static DateTime? _date(Object? value) =>
      value == null ? null : DateTime.tryParse('$value');
}
