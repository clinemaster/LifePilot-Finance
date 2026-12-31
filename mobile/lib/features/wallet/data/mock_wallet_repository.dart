import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import '../../../core/mock/mock_delay.dart';
import '../../../core/api/api_client.dart';
import '../../../core/platform/forget.dart';
import '../../../core/review/broken_reads.dart';
import '../../../core/l10n/strings.dart';
import 'pdf_placeholder.dart';
import 'scan_placeholder.dart';
import 'wallet_store.dart';
import '../domain/document.dart';
import '../domain/document_event.dart';
import '../domain/document_file.dart';
import '../domain/document_kind_labels.dart';
import '../domain/document_share.dart';
import '../domain/expiry.dart';
import '../domain/wallet_repository.dart';

/// Which awkward state a reviewer wants to look at.
///
/// Four of them, chosen because each is a screen somebody has to design and
/// none can be reached by using the app normally: you cannot fill a quota
/// with a demo wallet, and you cannot make an upload fail on purpose.
///
/// They live behind Profile & settings -> Review controls, alongside the
/// sign-in and assistant scenarios, and they disappear in an API build.
enum MockWalletScenario {
  /// Everything works. Uploads succeed, reading finishes, there is room.
  normal,

  /// The allowance is used up, so the next upload is refused by the ticket
  /// rather than after the bytes have been sent.
  quotaFull,

  /// The bytes fail in flight — the one failure the upload queue exists for.
  uploadFails,

  /// Reading starts, takes a while, and comes back `failed` with a
  /// "try again" that works on the second attempt.
  ocrFails,

}

/// Documents, without a server.
///
/// ## It plays the server, refusals included
///
/// Everything above this class treats a figure as given: `expiry_state`,
/// `days_until_expiry`, the masked number, the file count, the quota meter.
/// If this class did not compute them, those screens would have nothing to
/// show in a mock build, and somebody would eventually "fix" that by
/// computing them in a widget — which is the Rule 1 defect the whole
/// arrangement exists to prevent. So the rules are reproduced **here**,
/// below the repository interface, and `test/wallet/architecture_test.dart`
/// fails the build if any of that arithmetic appears above it.
///
/// The rules are `backend/wallet/expiry.py`'s and `backend/wallet/quota.py`'s,
/// and `tests/test_api_documents.py` reads this file to check the thresholds
/// still match. A mock that quietly disagreed with the server would be worse
/// than no mock: every screen would be reviewed against behaviour that does
/// not ship.
///
/// ## Refusals arrive as `ApiRejected`, in English only
///
/// The same exception an API build raises, so a screen has one failure
/// surface rather than two. The sentences are English here while the
/// server's are written in both languages — the same trade the voice and
/// assistant mocks make, and acceptable for the same reason: this path has
/// no server to word anything, and it is a review affordance rather than a
/// shipping one.
///
/// ## It keeps what somebody put in it, and two fields it never writes
///
/// This kept **nothing** for fifty-odd stages, and the reasoning was D123's:
/// a reviewer who types their real NIDA number into a demo build should not
/// find it in `shared_preferences` afterwards. What that argument missed is
/// that a demo wallet is still somebody's afternoon — they add a scan, close
/// the app, reopen it, and the document is gone with no explanation. Reported
/// as *"uploaded documents are not saved"*, which is what it looks like from
/// the outside.
///
/// So a [WalletStore] now keeps the records, on the owner's decision and with
/// the trade stated: **`number` and the OCR `texts` are still never
/// written**, because those are the two fields `fieldcrypt` protects on the
/// server (D76, D112) and the second is on that list precisely because the
/// text of a card contains the number. Everything a person would notice
/// survives — documents, scans and which face each one is, links, the trail.
///
/// A build with no store (`store: null`) keeps nothing, which is what every
/// test gets by default: a suite that wrote to a real `shared_preferences`
/// would carry one test's documents into the next.
class MockWalletRepository implements WalletRepository {
  MockWalletRepository({
    required this.now,
    required this.strings,
    this.scenario = MockWalletScenario.normal,
    this.delay = MockDelay.read,
    this.readingTime = const Duration(milliseconds: 1500),
    List<HeldDocument>? seed,
    this.readsFail = readsWork,
    this.store,
  }) // Copied rather than held: a caller passing a `const []` would
       // otherwise get a repository that throws on the first `create`,
       // which a test found the hard way.
       // `...` and not `...?`: `read()` is nullable, but its null falls
       // through to `seeded`, so the chain itself never is.
       : _held = [...seed ?? store?.read() ?? seeded(now())];

  /// Where the records are kept between launches, or null to keep none.
  ///
  /// Null is the default and what every test gets. See the class docstring
  /// for the two fields this never writes.
  final WalletStore? store;

  /// Whether a read should fail, asked **at the moment of the read**.
  ///
  /// Review controls' one switch (Stage 23, risk R72), so the error state
  /// every list has is reachable in a build with no backend. A callback
  /// rather than a flag on the instance for the reason `now` is one: the
  /// answer can change without this object being rebuilt, and rebuilding
  /// it would throw away the seeded data somebody is looking at.
  final bool Function() readsFail;

  final DateTime Function() now;

  /// For the kind labels, which the server would have translated.
  final AppStrings strings;

  /// Mutable so Review controls can change it without rebuilding the app.
  MockWalletScenario scenario;

  /// Long enough that a loading state is real. Tests pass zero.
  final Duration delay;

  /// How long a reading takes. Long enough that the queued state is visible,
  /// which is the state most likely to be designed badly.
  final Duration readingTime;

  final List<HeldDocument> _held;

  final Random _random = Random(20261209);

  int _next = 100;

  /// Everything held, deleted rows included. For tests.
  List<HeldDocument> get all => List.unmodifiable(_held);

  /// Which kinds have two faces worth asking about.
  ///
  /// `wallet/sides.py`'s `TWO_SIDED`, and held to it by
  /// `tests/test_api_documents.py` — the rule for every figure in this file.
  /// A list that drifted here would offer *Front / Back* for a certificate
  /// in the build every wallet screen is reviewed in, and never offer it for
  /// a card.
  static const Set<String> twoSidedKinds = {
    'nida',
    'nssf',
    'driving_licence',
    'staff_id',
    'insurance',
  };

  // --- the figures the server owns, and their thresholds ------------------

  /// Thirty days, matching `expiry.DEFAULT_REMIND_DAYS`.
  static const int defaultRemindDays = 30;

  /// Two years, matching `expiry.MAX_REMIND_DAYS`.
  static const int maxRemindDays = 730;

  /// 500 MB, matching `quota.DEFAULT_QUOTA_BYTES`.
  static const int quotaBytes = 500 * 1024 * 1024;

  /// What one file may weigh, matching `storage.MAX_BYTES`.
  ///
  /// A PDF is allowed more than a photograph because a scanned multi-page
  /// document is legitimately larger — which is the server's reasoning, and
  /// the reason this is a map rather than one number.
  static const Map<String, int> maxFileBytes = {
    'image/jpeg': 10 * 1024 * 1024,
    'image/png': 10 * 1024 * 1024,
    'image/heic': 10 * 1024 * 1024,
    'image/webp': 10 * 1024 * 1024,
    'application/pdf': 25 * 1024 * 1024,
  };

  /// Matching `quota.MAX_FILES_PER_DOCUMENT`.
  static const int maxFilesPerDocument = 10;

  /// Matching `api/documents.py`'s page size.
  static const int pageSize = 20;

  // --- kinds --------------------------------------------------------------

  @override
  Future<List<DocumentKind>> kinds() async {
    await _wait();
    return DocumentKindLabels.all(strings);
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
    await _wait();
    _refuseIfReadsAreBroken();

    final needle = search.trim().toLowerCase();
    final today = _today();

    final matching = _held.where((held) {
      if (held.deletedAt != null && !includeDeleted) return false;
      if (kind != null && kind.isNotEmpty && held.kind != kind) return false;
      if (expiringWithinDays != null &&
          !_isExpiringWithin(held.expiresOn, expiringWithinDays, today)) {
        return false;
      }
      if (needle.isEmpty) return true;

      // The same three fields the server searches — and not the number,
      // which is encrypted there and so cannot be searched by either side.
      return held.title.toLowerCase().contains(needle) ||
          held.issuingAuthority.toLowerCase().contains(needle) ||
          held.notes.toLowerCase().contains(needle);
    }).toList();

    // Soonest to expire first, then newest, which is `api/documents.py`'s
    // ordering. A document with no expiry date sorts after every one that
    // has one, rather than to the top of a list of things to renew.
    matching.sort((a, b) {
      final left = _daysUntil(a.expiresOn, today);
      final right = _daysUntil(b.expiresOn, today);
      if (left == null && right == null) return b.id.compareTo(a.id);
      if (left == null) return 1;
      if (right == null) return -1;
      if (left != right) return left.compareTo(right);
      return b.id.compareTo(a.id);
    });

    final start = min(max(offset, 0), matching.length);
    final window = matching.skip(start).take(pageSize).toList();

    return DocumentPage(
      documents: [for (final held in window) _asDocument(held)],
      count: window.length,
      total: matching.length,
      nextOffset: start + window.length < matching.length
          ? start + window.length
          : null,
    );
  }

  @override
  Future<Document?> byId(String id) async {
    _refuseIfReadsAreBroken();
    await _wait();
    final held = _find(id);
    return held == null ? null : _asDocument(held);
  }

  @override
  Future<Document?> reveal(String id) async {
    await _wait();
    final held = _find(id);
    if (held == null) return null;

    // The real server writes an activity entry here. There is nothing to
    // write to, but the count is kept so a test can prove a screen does not
    // reveal a number on build.
    held.reveals++;
    _record(held, 'document_revealed', 'Document number revealed');
    return _asDocument(held, revealed: true);
  }

  @override
  Future<Document> create(DocumentDraft draft) async {
    await _wait();
    _check(draft);

    final held = HeldDocument(
      id: '${_next++}',
      kind: draft.kind,
      title: draft.title.trim(),
      number: (draft.documentNumber ?? '').trim(),
      educationLevel: draft.educationLevel.trim(),
      issuingAuthority: draft.issuingAuthority.trim(),
      issuedOn: draft.issuedOn,
      expiresOn: draft.expiresOn,
      remindDaysBefore: draft.remindDaysBefore,
      notes: draft.notes.trim(),
    );

    _held.add(held);
    _record(held, 'document_created', 'Document created');
    return _asDocument(held);
  }

  @override
  Future<Document> update(String id, DocumentDraft draft) async {
    await _wait();
    _check(draft);

    final held = _found(id);
    held
      ..kind = draft.kind
      ..title = draft.title.trim()
      ..educationLevel = draft.educationLevel.trim()
      ..issuingAuthority = draft.issuingAuthority.trim()
      ..issuedOn = draft.issuedOn
      ..expiresOn = draft.expiresOn
      ..notes = draft.notes.trim();

    if (draft.remindDaysBefore != null) {
      held.remindDaysBefore = draft.remindDaysBefore;
    }

    // Absent means leave it alone; empty means clear it. See
    // `DocumentDraft.documentNumber`.
    if (draft.documentNumber != null) {
      held.number = draft.documentNumber!.trim();
    }

    _record(held, 'document_updated', 'Document changed');
    return _asDocument(held);
  }

  @override
  Future<void> delete(String id) async {
    await _wait();
    final held = _found(id);
    held.deletedAt = now();
    _record(held, 'document_deleted', 'Document deleted');
  }

  // --- files --------------------------------------------------------------

  @override
  Future<List<DocumentFile>> files(String documentId) async {
    await _wait();
    return List.unmodifiable(_found(documentId).files);
  }

  @override
  Future<String> downloadUrl(String documentId, String fileId) async {
    await _wait();
    _fileOf(_found(documentId), fileId);

    // Shaped like the real signed URL and pointing nowhere. A preview in a
    // mock build draws a placeholder rather than fetching this.
    return 'mock://wallet/$documentId/$fileId?expires_in=600';
  }

  @override
  Future<Uint8List> scanBytes(String documentId, String fileId) async {
    // A read, and asked at the moment of the read: the viewer's own error
    // state is one of the screens *Break every read* exists to reach.
    _refuseIfReadsAreBroken();
    await _wait();

    final held = _found(documentId);
    final file = _fileOf(held, fileId);

    if (!file.isStored) {
      throw const ApiRejected('Those bytes have not arrived yet.');
    }

    // A PDF has to arrive as a PDF. A mock build keeps the **real**
    // renderer, the way it keeps the real camera, so bytes that merely
    // claimed to be one would put every demo PDF into an error state — and a
    // reviewer cannot tell that from a broken feature.
    if (file.isPdf) return PdfPlaceholder.pages(file.pageCount ?? 1);

    return ScanPlaceholder.forSide(file.side);
  }

  /// A card-shaped PNG, drawn rather than shipped.
  ///
  /// Release 2 Phase R. A photograph of an identity document committed to
  /// this repository is a photograph of an identity document committed to
  /// this repository, even a fabricated one — and the thing a reviewer needs
  /// from the viewer screen is not a convincing NIDA card. It is a page that
  /// loads, is the right shape, says which face it is, and can be paged
  /// through.
  ///
  /// `ScanPlaceholder` composes the bytes without the engine, and its
  /// docstring carries the reason: a widget test's fake clock never
  /// completes `Picture.toImage`, so the obvious canvas version hung every
  /// sweep that opens this screen.
  ///
  /// The side is read off the scan rather than guessed, and an unlabelled
  /// one is drawn as a front — the only honest choice between two pictures,
  /// and the caption beside it still says *side not set*.
  /// Which faces this document is still missing, in the picker's order.
  ///
  /// `wallet/sides.missing_from`, and the same two rules: an unlabelled scan
  /// counts for nothing, and a document nobody asks about is missing
  /// nothing.
  List<ScanSide> _missingSides(HeldDocument held) {
    if (!twoSidedKinds.contains(held.kind)) return const [];

    final photographed = {
      for (final file in held.files)
        if (file.isStored) file.side,
    };

    return [
      for (final side in ScanSide.offered)
        if (!photographed.contains(side)) side,
    ];
  }

  @override
  Future<void> deleteFile(String documentId, String fileId) async {
    await _wait();
    final held = _found(documentId);
    held.files.removeWhere((file) => file.id == fileId);
    held.texts.remove(fileId);
    _keep();
  }

  @override
  Future<DocumentFile> upload(
    String documentId, {
    required List<int> bytes,
    required String contentType,
    ScanSide side = ScanSide.unstated,
  }) async {
    final held = _found(documentId);

    // Everything the server checks at the ticket, in the order it checks it,
    // so a refusal arrives before the bytes would have been sent.
    if (!acceptedTypes.contains(contentType)) {
      throw const ApiRejected(
        'That kind of file cannot be stored. Use a photo or a PDF.',
      );
    }
    if (bytes.isEmpty) {
      throw const ApiRejected('That file is empty.');
    }
    final ceiling = maxFileBytes[contentType] ?? 0;
    if (bytes.length > ceiling) {
      throw ApiRejected(
        'That file is larger than ${ceiling ~/ (1024 * 1024)} MB.',
      );
    }
    if (held.files.length >= maxFilesPerDocument) {
      throw const ApiRejected(
        'This document already holds as many files as it can.',
      );
    }
    if (scenario == MockWalletScenario.quotaFull ||
        _usedBytes() + bytes.length > quotaBytes) {
      throw const ApiRejected(
        'There is no room left. Delete something to free space.',
      );
    }

    await _wait();

    if (scenario == MockWalletScenario.uploadFails) {
      // Thrown where the real one throws: after the ticket, during the
      // bytes. The row the server would have left behind stays `pending`,
      // which is what the sweep collects and what the queue retries.
      throw const ApiBroken('The upload did not finish. Check your signal.');
    }

    final file = DocumentFile(
      id: 'f${_next++}',
      contentType: contentType,
      byteSize: bytes.length,
      uploadState: FileUploadState.stored,
      ocrState: OcrState.none,
      pageCount: contentType == 'application/pdf' ? 1 : null,
      checksum: _checksum(),
      side: side,
    );

    held.files.add(file);
    _keep();
    return file;
  }

  // --- reading ------------------------------------------------------------

  @override
  Future<DocumentFile> requestReading(String documentId, String fileId) async {
    await _wait();

    final held = _found(documentId);
    final file = _fileOf(held, fileId);

    if (file.ocrState == OcrState.done) return file;

    final queued = file.copyWith(ocrState: OcrState.queued);
    _replace(held, queued);

    // The server answers while the work is still queued, which is the whole
    // point of the job queue: an expensive read must not hold a request
    // open. This timer is the mock worker.
    final attempt = ++held.readAttempts;
    Timer(readingTime, () {
      final current = _find(documentId);
      if (current == null) return;

      final still = current.files.firstWhere(
        (candidate) => candidate.id == fileId,
        orElse: () => queued,
      );
      if (still.ocrState != OcrState.queued) return;

      // `ocrFails` fails the first attempt only, so "try again" is a control
      // a reviewer can watch working rather than a dead end.
      final fails = scenario == MockWalletScenario.ocrFails && attempt == 1;
      _replace(
        current,
        still.copyWith(ocrState: fails ? OcrState.failed : OcrState.done),
      );
      if (!fails) current.texts[fileId] = _readingOf(current);
    });

    return queued;
  }

  @override
  Future<OcrText?> textOf(String documentId, String fileId) async {
    await _wait();

    final held = _found(documentId);
    final file = _fileOf(held, fileId);
    final text = held.texts[fileId];

    // Null for every state but `done`, exactly as the API repository returns
    // null for the 409 those states produce.
    if (file.ocrState != OcrState.done || text == null) return null;

    return OcrText(
      fileId: fileId,
      text: text,
      characterCount: text.length,
      language: 'en',
      provider: 'local',
    );
  }

  // --- what happened ------------------------------------------------------

  @override
  Future<List<DocumentEvent>> activity(String documentId) async {
    await _wait();

    // Newest first, which is `trail.for_target`'s ordering.
    return [for (final event in _found(documentId).events.reversed) event];
  }

  /// Records an event the way the server's trail would.
  ///
  /// **The event values are the server's** (`audit/models.py`), and that
  /// was not true until Stage 31: this mock wrote `number_revealed` where
  /// the server writes `document_revealed`, and a `file_stored` entry for
  /// something the server does not audit at all. Both were invisible
  /// while the screen showed the label beside them; the moment the app
  /// started writing the words from the event, the first became an
  /// English row on a Kiswahili screen and the second a row no real
  /// account can have.
  ///
  /// The labels are the server's English, which `EventLabels` uses only
  /// as the fallback for an event a newer server records.
  /// `tests/test_api_documents.py` holds both sides.
  void _record(HeldDocument held, String event, String label) {
    held.events.add(
      DocumentEvent(event: event, label: label, at: now(), sourceAddress: ''),
    );

    // Every audited change ends here — created, changed, deleted, revealed,
    // shared, revoked — so this is the one call that covers all six. The two
    // that change a document without auditing it (`upload`, `deleteFile`)
    // call `_keep` themselves.
    _keep();
  }

  // --- sharing ------------------------------------------------------------

  @override
  Future<List<DocumentShare>> shares(String documentId) async {
    await _wait();

    // Re-stated on read, because a share that was live when it was made may
    // be expired by the time somebody looks at the list again.
    return [for (final share in _found(documentId).shares) _restate(share)];
  }

  @override
  Future<DocumentShare> share(
    String documentId, {
    required ShareDuration duration,
    int? maxViews,
  }) async {
    await _wait();

    final held = _found(documentId);
    if (held.files.isEmpty) {
      throw const ApiRejected(
        'There is nothing to share yet. Add a photo or a PDF first.',
      );
    }
    if (maxViews != null && maxViews < 1) {
      throw const ApiRejected('A link has to allow at least one view.');
    }

    final token = _token();
    final share = DocumentShare(
      id: 's${_next++}',
      state: ShareState.active,
      expiresAt: now().add(Duration(hours: duration.hours)),
      createdAt: now(),
      // The only time a token exists outside the server.
      token: token,
      path: '/api/v1/shares/$token/',
      maxViews: maxViews,
      viewCount: 0,
      viewsLeft: maxViews,
    );

    held.shares.insert(0, share);
    _record(held, 'share_created', 'Share link created');
    return share;
  }

  @override
  Future<void> revokeShare(String documentId, String shareId) async {
    await _wait();

    final held = _found(documentId);
    final index = held.shares.indexWhere((share) => share.id == shareId);
    if (index == -1) throw const ApiNotFound();

    held.shares[index] = held.shares[index].copyWith(
      state: ShareState.revoked,
      revokedAt: now(),
      clearToken: true,
    );
    _record(held, 'share_revoked', 'Share link revoked');
  }

  /// How many bytes of scans this wallet is holding, for the account's
  /// own meter.
  ///
  /// Stage 27: the figure belongs to the account and counts **both**
  /// features, so the account's mock asks each of them rather than one
  /// of them computing the whole thing. The same shape production has —
  /// `lifepilot_api/quota.py` sums the wallet's bytes and the
  /// recorder's — and the same shape the mock chain already uses for
  /// reports, budgets and the dashboard.
  int bytesHeld() => scenario == MockWalletScenario.quotaFull
      ? quotaBytes
      : _usedBytes();

  /// What the allowance is, as the server would report it.
  int get allowanceBytes => quotaBytes;

  /// Every document event this mock has recorded, with the document.
  ///
  /// For the **account's** activity list (Stage 31), the way `bytesHeld`
  /// is for the account's meter (Stage 27): the server's trail holds one
  /// account's whole history, and a mock that could not see what the
  /// wallet had recorded would show a history that stopped at the last
  /// seeded entry — so revealing a number in a demo build would appear on
  /// the document screen and nowhere else.
  List<(String, DocumentEvent)> eventsHeld() => [
    for (final held in _held)
      for (final event in held.events) (held.id, event),
  ];

  /// Living documents, and their scans, for the counts on the meter.
  (int, int) documentAndFileCounts() {
    final living = _held.where((held) => held.deletedAt == null);
    return (
      living.length,
      living.fold(0, (sum, held) => sum + held.files.length),
    );
  }

  // --- the server arithmetic ---------------------------------------------

  Document _asDocument(HeldDocument held, {bool revealed = false}) {
    final days = _daysUntil(held.expiresOn, _today());

    return Document(
      id: held.id,
      kind: held.kind,
      kindLabel: DocumentKindLabels.known(strings, held.kind) ?? held.kind,
      title: held.title,
      documentNumber: held.number.isEmpty
          ? ''
          : revealed
          ? held.number
          : _masked(held.number),
      hasNumber: held.number.isNotEmpty,
      numberRevealed: revealed,
      educationLevel: held.educationLevel,
      issuingAuthority: held.issuingAuthority,
      issuedOn: held.issuedOn,
      expiresOn: held.expiresOn,
      remindDaysBefore: _window(held.remindDaysBefore),
      daysUntilExpiry: days,
      expiryState: _stateOf(days, held.remindDaysBefore),
      fileCount: held.files.length,
      asksForSides: twoSidedKinds.contains(held.kind),
      missingSides: _missingSides(held),
      byteSize: held.files.fold(0, (sum, file) => sum + file.byteSize),
      ocrState: _rolledUp(held.files),
      notes: held.notes,
      deletedAt: held.deletedAt,
    );
  }

  /// `expiry.days_until`.
  int? _daysUntil(DateTime? expiresOn, DateTime today) => expiresOn == null
      ? null
      : DateTime(
          expiresOn.year,
          expiresOn.month,
          expiresOn.day,
        ).difference(today).inDays;

  /// `expiry.state_of`. A document expiring today is still valid today.
  ExpiryState _stateOf(int? days, int? remindDaysBefore) {
    if (days == null) return ExpiryState.unknown;
    if (days < 0) return ExpiryState.expired;
    if (days <= _window(remindDaysBefore)) return ExpiryState.expiringSoon;
    return ExpiryState.valid;
  }

  /// `expiry.valid_window` — clamped rather than refused on the read path.
  int _window(int? remindDaysBefore) => remindDaysBefore == null
      ? defaultRemindDays
      : max(0, min(remindDaysBefore, maxRemindDays));

  /// `expiry.is_expiring_within`, which includes what has already expired.
  bool _isExpiringWithin(DateTime? expiresOn, int days, DateTime today) {
    final remaining = _daysUntil(expiresOn, today);
    return remaining != null && remaining <= max(0, days);
  }

  /// `ocr.state_of_document` — the least finished state among the files,
  /// because a document with one unreadable page has not been read.
  OcrState _rolledUp(List<DocumentFile> files) {
    if (files.isEmpty) return OcrState.none;
    for (final state in const [
      OcrState.running,
      OcrState.queued,
      OcrState.failed,
      OcrState.unsupported,
      OcrState.done,
    ]) {
      if (files.any((file) => file.ocrState == state)) return state;
    }
    return OcrState.none;
  }

  /// `fieldcrypt.masked`.
  String _masked(String number) {
    final compact = number.replaceAll(RegExp(r'\s'), '');
    final tail = compact.length <= 4
        ? compact
        : compact.substring(compact.length - 4);
    return tail.isEmpty ? '' : '••••$tail';
  }

  int _usedBytes() => _held
      .where((held) => held.deletedAt == null)
      .fold(
        0,
        (sum, held) => sum + held.files.fold(0, (b, f) => b + f.byteSize),
      );

  /// What the server refuses on a write, and only that. Everything else a
  /// form could get wrong is the server business — see `DocumentDraft`.
  void _check(DocumentDraft draft) {
    if (!draft.hasTitle) {
      throw const ApiRejected(
        'A document needs a name.',
        errors: {'title': 'A document needs a name.'},
      );
    }
    if (DocumentKindLabels.known(strings, draft.kind) == null) {
      throw const ApiRejected('That is not a kind of document this app knows.');
    }

    final issued = draft.issuedOn;
    final expires = draft.expiresOn;
    if (issued != null && expires != null && issued.isAfter(expires)) {
      throw const ApiRejected(
        'A document cannot expire before it was issued.',
        errors: {
          'expires_on': 'A document cannot expire before it was issued.',
        },
      );
    }

    final window = draft.remindDaysBefore;
    if (window != null && (window < 0 || window > maxRemindDays)) {
      throw const ApiRejected(
        'A reminder can be set up to two years before expiry.',
      );
    }
  }

  /// What the server says about a share now, rather than when it was made.
  ///
  /// The token is dropped from every one of these: it existed in the reply
  /// that created the share and the server never sends it again.
  DocumentShare _restate(DocumentShare share) {
    if (share.state == ShareState.revoked) return share;
    if (now().isAfter(share.expiresAt)) {
      return share.copyWith(state: ShareState.expired, clearToken: true);
    }
    final cap = share.maxViews;
    if (cap != null && share.viewCount >= cap) {
      return share.copyWith(state: ShareState.exhausted, clearToken: true);
    }
    return share.copyWith(clearToken: true);
  }

  // --- odds and ends ------------------------------------------------------

  /// What the store accepts, which is the keys of `storage.MAX_BYTES`.
  ///
  /// **No webp**, deliberately: the server does not take one, and a mock
  /// that accepted it would have every reviewer believing a format works
  /// that is refused in production.
  static Set<String> get acceptedTypes => maxFileBytes.keys.toSet();

  /// The one scenario that breaks a read.
  ///
  /// `ApiUnreachable`-shaped rather than a refusal, for the reason the
  /// notepad's is (Stage 7): a list that cannot be read is a connection
  /// problem, and the error state a screen shows for it is the one worth
  /// being able to look at.
  ///
  /// On the two **reads** only. An upload or a reveal that failed is a
  /// different screen and already has its own scenario, and a mock that
  /// refused everything would make the demo unusable rather than
  /// reviewable.
  void _refuseIfReadsAreBroken() {
    if (readsFail()) throw const ApiUnreachable();
  }

  /// Write the wallet down, if this build keeps one.
  ///
  /// Called at the end of every method that changes `_held` — one place per
  /// change rather than one clever wrapper, because a mutation that forgets
  /// to call this is a document that silently does not survive the app being
  /// closed, which is the whole defect this exists to fix.
  ///
  /// `forget` rather than awaited: a save is a side effect of somebody's
  /// action, and a screen must not wait on `shared_preferences` to show the
  /// scan it has already accepted. A failed write is the next launch missing
  /// the newest change, not a failed upload.
  void _keep() {
    final keeping = store;
    if (keeping != null) forget(keeping.write(_held), what: 'keeping the demo wallet');
  }

  Future<void> _wait() =>
      delay == Duration.zero ? Future.value() : Future<void>.delayed(delay);

  DateTime _today() {
    final today = now();
    return DateTime(today.year, today.month, today.day);
  }

  HeldDocument? _find(String id) {
    for (final held in _held) {
      if (held.id == id) return held;
    }
    return null;
  }

  HeldDocument _found(String id) {
    final held = _find(id);
    if (held == null) throw const ApiNotFound();
    return held;
  }

  DocumentFile _fileOf(HeldDocument held, String fileId) {
    for (final file in held.files) {
      if (file.id == fileId) return file;
    }
    throw const ApiNotFound();
  }

  void _replace(HeldDocument held, DocumentFile file) {
    final index = held.files.indexWhere((candidate) => candidate.id == file.id);
    if (index != -1) held.files[index] = file;
  }

  String _checksum() =>
      List.generate(64, (_) => '0123456789abcdef'[_random.nextInt(16)]).join();

  /// Shaped like `secrets.token_urlsafe(32)`: 43 characters of URL-safe
  /// base64, and **no slash**.
  ///
  /// The shape matters because the route that resolves one is
  /// `<str:token>` rather than `<path:token>`, deliberately — a greedy
  /// pattern there would swallow anything. A mock handing out a token with
  /// a `/` in it would be a mock whose links cannot be resolved by the
  /// server it claims to play.
  String _token() => List.generate(
    43,
    (_) => _tokenAlphabet[_random.nextInt(_tokenAlphabet.length)],
  ).join();

  static const String _tokenAlphabet =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';

  /// What a reading of this document would say.
  ///
  /// Shaped like real OCR output — the right fields in the wrong order, with
  /// the stray capitals a scan produces — because a screen designed against
  /// tidy text is a screen that breaks on the first real card.
  String _readingOf(HeldDocument held) {
    final number = held.number.isEmpty ? '' : '\nNo. ${held.number}';
    final expires = held.expiresOn == null
        ? ''
        : '\nValid until ${_asText(held.expiresOn!)}';

    return '${held.issuingAuthority.toUpperCase()}\n'
        '${held.title}$number$expires\n'
        'UNITED REPUBLIC OF TANZANIA';
  }

  static String _asText(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';

  /// A wallet that looks like somebody uses it.
  ///
  /// Five documents covering all four expiry states, because the states are
  /// what the list screen is mostly about: a licence that has expired, a
  /// NIDA card inside its window, a passport with years left, a certificate
  /// that never expires, and one document with no files so the empty detail
  /// screen is reachable too.
  ///
  /// Dates are relative to [today] so the seed never goes stale — a fixed
  /// 2026 date would quietly become five expired documents next year.
  static List<HeldDocument> seeded(DateTime today) {
    final day = DateTime(today.year, today.month, today.day);
    DateTime after(int days) => day.add(Duration(days: days));

    // Each one was filed at some point, so the activity section has
    // something true to show rather than its empty state on every
    // document in a demo.
    final filed = [
      HeldDocument(
        id: '1',
        kind: 'nida',
        title: 'National ID',
        number: '19900114 12345 00001 23',
        issuingAuthority: 'NIDA',
        issuedOn: after(-1200),
        expiresOn: after(21),
        notes: '',
        files: [
          const DocumentFile(
            id: 'f1',
            contentType: 'image/jpeg',
            byteSize: 842113,
            uploadState: FileUploadState.stored,
            ocrState: OcrState.done,
          ),
          const DocumentFile(
            id: 'f2',
            contentType: 'image/jpeg',
            byteSize: 791004,
            uploadState: FileUploadState.stored,
            ocrState: OcrState.done,
          ),
        ],
        texts: {
          'f1':
              'JAMHURI YA MUUNGANO WA TANZANIA\nNATIONAL IDENTIFICATION '
              'AUTHORITY\nNo. 19900114 12345 00001 23\nDate of birth '
              '14/01/1990',
          'f2': 'NIDA\nNational ID\nUNITED REPUBLIC OF TANZANIA',
        },
      ),
      HeldDocument(
        id: '2',
        kind: 'driving_licence',
        title: 'Driving licence',
        number: '4001123456',
        issuingAuthority: 'TRA',
        issuedOn: after(-1830),
        expiresOn: after(-47),
        notes: 'Renewal booked at the Ubungo office.',
        files: [
          const DocumentFile(
            id: 'f3',
            contentType: 'image/jpeg',
            byteSize: 1204887,
            uploadState: FileUploadState.stored,
            ocrState: OcrState.none,
          ),
        ],
      ),
      HeldDocument(
        id: '3',
        kind: 'passport',
        title: 'Passport',
        number: 'TZ0481902',
        issuingAuthority: 'Immigration Department',
        issuedOn: after(-900),
        expiresOn: after(1930),
        // A year, which is the case the per-document window exists for.
        remindDaysBefore: 365,
        files: [
          const DocumentFile(
            id: 'f4',
            contentType: 'application/pdf',
            byteSize: 2481002,
            uploadState: FileUploadState.stored,
            ocrState: OcrState.done,
            pageCount: 2,
          ),
        ],
        texts: {
          'f4':
              'PASSPORT\nUNITED REPUBLIC OF TANZANIA\nNo. TZ0481902\n'
              'Type P   Code TZA',
        },
      ),
      HeldDocument(
        id: '4',
        kind: 'academic_certificate',
        // One seeded document carries a level, so the detail row and the
        // picker are both reachable in a build with no backend.
        educationLevel: 'bachelor',
        title: 'BSc Computer Science',
        number: '',
        issuingAuthority: 'University of Dar es Salaam',
        issuedOn: after(-2400),
        notes: 'Original kept at home.',
        files: [
          const DocumentFile(
            id: 'f5',
            contentType: 'application/pdf',
            byteSize: 3310449,
            uploadState: FileUploadState.stored,
            ocrState: OcrState.done,
            pageCount: 1,
          ),
        ],
        texts: {
          'f5':
              'UNIVERSITY OF DAR ES SALAAM\nBachelor of Science in Computer '
              'Science\nAwarded with Upper Second Class Honours',
        },
      ),
      HeldDocument(
        id: '5',
        kind: 'nssf',
        title: 'NSSF membership',
        number: '110988776',
        issuingAuthority: 'NSSF',
        issuedOn: after(-1500),
      ),
    ];

    for (final held in filed) {
      held.events.add(
        DocumentEvent(
          event: 'document_created',
          label: 'Document created',
          at: after(-int.parse(held.id) * 7),
        ),
      );
    }

    return filed;
  }
}

/// One document as the mock server holds it.
///
/// The number is here **in the clear**, which is the point: the real server
/// keeps a ciphertext and the last four digits, and every response above
/// this class sees only the mask. A test that can reach the clear number
/// here can prove the mask is what travels.
///
/// Public so tests can seed a wallet without going through the screens.
class HeldDocument {
  HeldDocument({
    required this.id,
    required this.kind,
    required this.title,
    this.number = '',
    this.educationLevel = '',
    this.issuingAuthority = '',
    this.issuedOn,
    this.expiresOn,
    this.remindDaysBefore,
    this.notes = '',
    this.deletedAt,
    List<DocumentFile>? files,
    Map<String, String>? texts,
    List<DocumentShare>? shares,
    List<DocumentEvent>? events,
  }) : files = files ?? [],
       texts = texts ?? {},
       shares = shares ?? [],
       events = events ?? [];

  final String id;
  String kind;
  String title;
  String number;
  String educationLevel;
  String issuingAuthority;
  DateTime? issuedOn;
  DateTime? expiresOn;
  int? remindDaysBefore;
  String notes;
  DateTime? deletedAt;

  final List<DocumentFile> files;
  final Map<String, String> texts;
  final List<DocumentShare> shares;

  /// This document's own trail, oldest first. The server keeps one per
  /// account in `audit_auditentry`; this is the stand-in.
  final List<DocumentEvent> events;

  /// How many times the number has been asked for. The server writes an
  /// audit entry per reveal; this is the stand-in a test can count.
  int reveals = 0;

  /// How many readings have been asked for, so the `ocrFails` scenario can
  /// fail the first and succeed the second.
  int readAttempts = 0;
}
