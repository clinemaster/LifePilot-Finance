import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/review/broken_reads.dart';
import '../../../../core/providers/storage_revision.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/l10n/locale_providers.dart';
import '../../../../core/storage/key_value_store.dart';
import '../../../../core/time/clock.dart';
import '../../data/api_wallet_repository.dart';
import '../../data/wallet_store.dart';
import '../../data/device_document_picker.dart';
import '../../data/device_pdf_renderer.dart';
import '../../data/fake_document_picker.dart';
import '../../data/fake_pdf_renderer.dart';
import '../../data/mock_wallet_repository.dart';
import '../../domain/document.dart';
import '../../domain/document_event.dart';
import '../../domain/document_file.dart';
import '../../domain/document_picker.dart';
import '../../domain/pdf_renderer.dart';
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

/// Lets a build swap the PDF renderer out, the same way `DOCUMENT_PICKER`
/// does for the camera.
///
/// ```
/// flutter run --dart-define=PDF_RENDERER=fake
/// ```
///
/// A mock build uses the **real** renderer, for the reason it uses the real
/// camera: drawing somebody's document is the thing being reviewed. That is
/// also why `MockWalletRepository.scanBytes` hands back a genuine PDF
/// (`PdfPlaceholder`) rather than bytes that merely claim to be one — a fake
/// document behind a real renderer is an error state on every demo PDF.
const String kPdfRenderer = String.fromEnvironment('PDF_RENDERER');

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
    // What makes a demo wallet survive the app being closed. Read rather
    // than watched for the same reason `strings` is: rebuilding this
    // repository reseeds it.
    store: WalletStore(ref.read(keyValueStoreProvider)),
    // Review controls' one switch (Stage 23, risk R72). **This was
    // missing**, so the wallet was one of two features the switch could
    // not reach: the mock took `readsFail`, guarded its reads with it,
    // and was handed the default `readsWork` by this provider — so
    // *Break every read* silently did nothing here and the document
    // list's error state shipped unreviewed, which is the exact state
    // R72 was raised to end.
    //
    // A closure rather than `watch`: the answer is wanted at the moment
    // of a read, and watching it here would rebuild the repository and
    // reseed the wallet somebody is looking at.
    readsFail: () => ref.read(brokenReadsProvider),
  );
});

/// Where the bytes come from.
final documentPickerProvider = Provider<DocumentPicker>(
  (ref) => kDocumentPicker == 'fake'
      ? FakeDocumentPicker()
      : DeviceDocumentPicker(),
);

/// What turns a stored PDF into something a screen can draw.
final pdfRendererProvider = Provider<PdfRenderer>(
  (ref) => kPdfRenderer == 'fake' ? FakePdfRenderer() : DevicePdfRenderer(),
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

/// One scan's bytes, for showing it inside the app.
///
/// Release 2 Phase R, and **`autoDispose` where its neighbour is not**. The
/// text of a document is a few kilobytes and worth keeping while somebody
/// moves around the wallet; a photograph of a NIDA card is not something to
/// leave in memory after the screen showing it has closed. That is D123 on
/// the reading side — the same decision that keeps the upload queue's bytes
/// out of `KeyValueStore`.
///
/// Keyed per file rather than per document, so paging back to the front of
/// an ID does not fetch it again while the viewer is open.
final scanBytesProvider = FutureProvider.autoDispose
    .family<Uint8List, FileRef>(
      (ref, file) => ref
          .read(walletRepositoryProvider)
          .scanBytes(file.documentId, file.fileId),
    );

/// One stored PDF, open and ready to be asked for a page.
///
/// `autoDispose` for two reasons at once. The first is `scanBytesProvider`'s,
/// which it is built on: a scan of somebody's passport does not stay in
/// memory after the screen showing it has closed (D123 on the reading side).
/// The second belongs to this provider alone — an open document is a
/// **platform handle**, and `ref.onDispose` is the only thing that gives it
/// back. A family that never disposed would leak one per document somebody
/// looked at.
///
/// It deliberately does not render anything. A ninety-page scan rasterised
/// on open is ninety bitmaps nobody asked for, so a page is rendered by the
/// widget showing it and the pages either side of it are not rendered at all.
final pdfDocumentProvider = FutureProvider.autoDispose
    .family<RenderedPdf, FileRef>((ref, file) async {
      // **Registered before either await, and that is the whole of it.**
      //
      // The obvious version calls `ref.onDispose(document.close)` after the
      // open — there is nothing to close until then — and it has two faults
      // in the window somebody navigates away in while a page is loading.
      // `onDispose` on a ref that has already been disposed **throws**, so
      // the provider would fail with a `StateError` about Riverpod rather
      // than anything about a document; and the open would still land,
      // leaving a platform handle nothing holds a reference to.
      //
      // So the callback goes in first and closes whatever it finds, and the
      // open hands its result to whichever of the two got there first.
      var disposed = false;
      RenderedPdf? opened;

      ref.onDispose(() {
        disposed = true;
        opened?.close();
      });

      final bytes = await ref.watch(scanBytesProvider(file).future);
      final document = await ref.watch(pdfRendererProvider).open(bytes);

      if (disposed) {
        // Nobody is waiting for this any more. Give it straight back.
        await document.close();
      } else {
        opened = document;
      }

      return document;
    });

/// What was read out of one scan, or null while there is nothing to show.
final ocrTextProvider = FutureProvider.family<OcrText?, FileRef>((ref, file) {
  ref.watch(documentFilesProvider(file.documentId));
  return ref.read(walletRepositoryProvider).textOf(file.documentId, file.fileId);
});

/// What has happened to one document, newest first.
final documentActivityProvider =
    FutureProvider.family<List<DocumentEvent>, String>(
      (ref, documentId) {
        // Watched rather than read once: revealing a number or making a
        // link adds to this, and a trail that needed a reopen to catch up
        // would be a trail somebody checked and believed.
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

  Future<Document> create(DocumentDraft draft) async {
    final saved = await _repository.create(draft);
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
  /// enough for the detail and the files.
  ///
  /// **The meter was never one of them**, despite this docstring having
  /// said so: `storageUsageProvider` watched nothing. Deleting a document
  /// or a scan frees bytes, so it is told here.
  void _reload() {
    _ref.invalidate(documentListProvider);
    _ref.read(storageRevisionProvider.notifier).bump();
  }
}

final walletActionsProvider = Provider<WalletActions>(WalletActions.new);
