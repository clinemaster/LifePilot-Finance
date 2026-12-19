import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/l10n/locale_providers.dart';
import '../../../../core/time/clock.dart';
import '../../data/api_wallet_repository.dart';
import '../../data/device_document_picker.dart';
import '../../data/fake_document_picker.dart';
import '../../data/mock_wallet_repository.dart';
import '../../domain/document.dart';
import '../../domain/document_event.dart';
import '../../domain/document_file.dart';
import '../../domain/document_picker.dart';
import '../../domain/wallet_repository.dart';

/// Lets a build swap the camera out, the same way `SPEECH_PROVIDER` does for
/// the microphone.
///
/// ```
/// flutter run --dart-define=DOCUMENT_PICKER=fake
/// ```
///
/// A mock build still uses the **real** camera: capturing a card is the
/// thing this module is for, and a reviewer needs to see it work on a phone.
/// The fake is for tests and for a desktop build where there is no camera to
/// open.
const String kDocumentPicker = String.fromEnvironment('DOCUMENT_PICKER');

/// Which awkward state a mock build is playing.
class MockWalletScenarioController extends Notifier<MockWalletScenario> {
  @override
  MockWalletScenario build() => MockWalletScenario.normal;

  void select(MockWalletScenario scenario) {
    state = scenario;

    // The mock is long-lived and holds the seeded wallet, so the scenario is
    // handed to the instance rather than rebuilding it — switching to
    // "no room left" must not throw away the documents being looked at.
    final repository = ref.read(walletRepositoryProvider);
    if (repository is MockWalletRepository) repository.scenario = scenario;
  }
}

final mockWalletScenarioProvider =
    NotifierProvider<MockWalletScenarioController, MockWalletScenario>(
      MockWalletScenarioController.new,
    );

/// Where documents live.
final walletRepositoryProvider = Provider<WalletRepository>((ref) {
  final client = ref.watch(apiClientProvider);
  if (client != null) return ApiWalletRepository(client: client);

  return MockWalletRepository(
    now: ref.watch(clockProvider),
    // Read rather than watched: a language change must not rebuild the
    // repository, because rebuilding it would reseed the wallet. The kind
    // labels a mock build shows therefore settle on the language the app
    // started in, which is a mock-only wrinkle and not worth losing
    // somebody's demo documents over.
    strings: ref.read(appStringsProvider),
    scenario: ref.watch(mockWalletScenarioProvider),
  );
});

/// Where the bytes come from.
final documentPickerProvider = Provider<DocumentPicker>(
  (ref) => kDocumentPicker == 'fake'
      ? FakeDocumentPicker()
      : DeviceDocumentPicker(),
);

/// The kinds this server accepts, already named in the reader's language.
///
/// Fetched once and kept: the list changes when the server is upgraded, not
/// while somebody is filling in a form.
final documentKindsProvider = FutureProvider<List<DocumentKind>>(
  (ref) => ref.read(walletRepositoryProvider).kinds(),
);

/// What the list screen is showing.
class WalletFilter {
  const WalletFilter({this.kind, this.search = '', this.expiringWithinDays});

  /// Null means every kind.
  final String? kind;

  final String search;

  /// Set by the "needs attention" chip. The server decides what falls in the
  /// window, including what has already expired.
  final int? expiringWithinDays;

  bool get isFiltered =>
      kind != null || search.trim().isNotEmpty || expiringWithinDays != null;

  WalletFilter copyWith({
    String? kind,
    String? search,
    int? expiringWithinDays,
    bool clearKind = false,
    bool clearWindow = false,
  }) => WalletFilter(
    kind: clearKind ? null : kind ?? this.kind,
    search: search ?? this.search,
    expiringWithinDays: clearWindow
        ? null
        : expiringWithinDays ?? this.expiringWithinDays,
  );

  @override
  bool operator ==(Object other) =>
      other is WalletFilter &&
      other.kind == kind &&
      other.search == search &&
      other.expiringWithinDays == expiringWithinDays;

  @override
  int get hashCode => Object.hash(kind, search, expiringWithinDays);
}

class WalletFilterController extends Notifier<WalletFilter> {
  /// What "needs attention" means on the chip.
  ///
  /// Thirty days, matching the server's default reminder window — so the
  /// chip and the badges on the rows agree about which documents are the
  /// ones to worry about. The server still decides per document, because a
  /// passport may carry a year.
  static const int attentionWindow = 30;

  @override
  WalletFilter build() => const WalletFilter();

  void search(String text) => state = state.copyWith(search: text);

  void byKind(String? kind) =>
      state = kind == null
          ? state.copyWith(clearKind: true)
          : state.copyWith(kind: kind);

  void onlyNeedingAttention(bool only) => state = only
      ? state.copyWith(expiringWithinDays: attentionWindow)
      : state.copyWith(clearWindow: true);

  void clear() => state = const WalletFilter();
}

final walletFilterProvider =
    NotifierProvider<WalletFilterController, WalletFilter>(
      WalletFilterController.new,
    );

/// The documents the filter asks for.
final documentListProvider = FutureProvider<DocumentPage>((ref) {
  final filter = ref.watch(walletFilterProvider);

  return ref.read(walletRepositoryProvider).documents(
    kind: filter.kind,
    search: filter.search,
    expiringWithinDays: filter.expiringWithinDays,
  );
});

/// One document, masked. The reveal is a separate call on purpose — see
/// [WalletRepository.reveal].
final documentByIdProvider = FutureProvider.family<Document?, String>((
  ref,
  id,
) {
  ref.watch(documentListProvider);
  return ref.read(walletRepositoryProvider).byId(id);
});

/// The scans attached to one document.
final documentFilesProvider = FutureProvider.family<List<DocumentFile>, String>(
  (ref, documentId) {
    ref.watch(documentListProvider);
    return ref.read(walletRepositoryProvider).files(documentId);
  },
);

/// Which file a reading is wanted for.
class FileRef {
  const FileRef(this.documentId, this.fileId);

  final String documentId;
  final String fileId;

  @override
  bool operator ==(Object other) =>
      other is FileRef &&
      other.documentId == documentId &&
      other.fileId == fileId;

  @override
  int get hashCode => Object.hash(documentId, fileId);
}

/// The bytes of one scan, for the viewer to draw.
///
/// ## Why it is a provider and not a field on a screen
///
/// Two reasons, and the second is the one that matters. A `FutureProvider`
/// gives the viewer the loading, error and data states it has to show
/// anyway; and keyed by [FileRef] it **holds one page at a time per file**,
/// so paging back to the front of a card does not fetch it again while the
/// screen is open.
///
/// `autoDispose`, which is the half worth stating: the bytes are somebody's
/// identity document and this is the only place in the app that holds them
/// after a read. Leaving the screen drops them, which is decision D123's
/// rule applied to reading — the same reason `document_detail_screen` drops
/// a revealed number when it is disposed.
final documentPageBytesProvider = FutureProvider.autoDispose
    .family<Uint8List, FileRef>(
      (ref, file) =>
          ref.read(walletRepositoryProvider).fileBytes(file.documentId, file.fileId),
    );

/// What was read out of one scan, or null while there is nothing to show.
final ocrTextProvider = FutureProvider.family<OcrText?, FileRef>((ref, file) {
  ref.watch(documentFilesProvider(file.documentId));
  return ref.read(walletRepositoryProvider).textOf(file.documentId, file.fileId);
});

/// What has happened to one document, newest first.
final documentActivityProvider =
    FutureProvider.family<List<DocumentEvent>, String>(
      (ref, documentId) {
        // Watched rather than read once: revealing a number adds to this,
        // and a trail that needed a reopen to catch up would be a trail
        // somebody checked and believed.
        //
        // It used to watch the share list too, which is gone with the Link
        // section. Nothing is lost: the server still records a share being
        // opened by whoever holds an old link, and that arrives on the next
        // read of the trail like any other event this app did not cause.
        ref.watch(documentListProvider);
        return ref.read(walletRepositoryProvider).activity(documentId);
      },
    );

/// Writes, plus the rebuild every write needs.
///
/// Nothing here catches a failure. A refusal is a sentence the person who
/// pressed the button needs to read, so it travels up to the screen that
/// has somewhere to put it.
class WalletActions {
  const WalletActions(this._ref);

  final Ref _ref;

  WalletRepository get _repository => _ref.read(walletRepositoryProvider);

  Future<Document> create(DocumentDraft draft, {String? idempotencyKey}) async {
    final saved = await _repository.create(
      draft,
      idempotencyKey: idempotencyKey,
    );
    _reload();
    return saved;
  }

  Future<Document> update(String id, DocumentDraft draft) async {
    final saved = await _repository.update(id, draft);
    _reload();
    return saved;
  }

  Future<void> delete(String id) async {
    await _repository.delete(id);
    _reload();
  }

  Future<void> deleteFile(String documentId, String fileId) async {
    await _repository.deleteFile(documentId, fileId);
    _reload();
  }

  /// Ask for a scan to be read. Never automatic: reading is the expensive
  /// operation the directive says must stay in the user's hands.
  Future<DocumentFile> read(String documentId, String fileId) async {
    final file = await _repository.requestReading(documentId, fileId);
    _ref.invalidate(documentFilesProvider(documentId));
    return file;
  }

  /// The number, decrypted, recorded in the owner's activity trail.
  ///
  /// The trail is invalidated and nothing else is: the document has not
  /// changed, but what has happened to it has — and an activity list that
  /// needed a reopen to show a reveal would be a list somebody checked and
  /// believed.
  Future<Document?> reveal(String id) async {
    final revealed = await _repository.reveal(id);
    _ref.invalidate(documentActivityProvider(id));
    return revealed;
  }

  Future<String> downloadUrl(String documentId, String fileId) =>
      _repository.downloadUrl(documentId, fileId);

  /// The list is what everything else hangs off, so invalidating it is
  /// enough: the detail, the files and the meter all watch it.
  void _reload() => _ref.invalidate(documentListProvider);
}

final walletActionsProvider = Provider<WalletActions>(WalletActions.new);
