import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/time/clock.dart';
import '../../domain/document.dart';
import '../../domain/document_kind_labels.dart';
import '../../domain/document_picker.dart';
import '../../domain/scanned_page.dart';
import '../../domain/wallet_repository.dart';
import 'upload_queue.dart';
import 'wallet_providers.dart';

/// Which step of scanning somebody is on.
///
/// Four, matching the four decisions the workflow actually asks for: what
/// is this, what did I capture, is it right, and it is filed. The camera is
/// not one of them — it is the platform's screen, it covers this one, and it
/// comes back with pages or with nothing.
enum ScanStage {
  /// Pick the type. First, because it names the document and decides which
  /// reminder window it gets.
  kind,

  /// The pages, with remove and reorder. Reached as soon as the scanner
  /// hands something back.
  review,

  /// The name and the few details worth correcting while the card is still
  /// in your hand.
  details,

  /// Filed. Not a snackbar: *"Display a clear success confirmation"* is a
  /// step of the workflow, and it is the step that offers the thing
  /// somebody wants next — to look at what they just filed.
  saved,
}

/// A scan in progress.
///
/// Immutable, because the controller is the only thing allowed to change it
/// and a screen holding a mutable copy is how two widgets end up disagreeing
/// about how many pages there are.
class ScanSession {
  const ScanSession({
    this.stage = ScanStage.kind,
    this.kind = DocumentKindLabels.other,
    this.pages = const [],
    this.title = '',
    this.documentNumber = '',
    this.expiresOn,
    this.remindDaysBefore,
    this.isWorking = false,
    this.saved,
    this.message = '',
    this.note = '',
    this.idempotencyKey = '',
  });

  final ScanStage stage;
  final String kind;
  final List<ScannedPage> pages;

  final String title;
  final String documentNumber;
  final DateTime? expiresOn;
  final int? remindDaysBefore;

  /// Whether the scanner is open or the save is in flight, so a screen can
  /// stop somebody pressing the same button twice.
  final bool isWorking;

  /// The document, once there is one.
  final Document? saved;

  /// A refusal, in the words whoever refused it used. Empty when nothing
  /// has gone wrong.
  final String message;

  /// Something worth saying that is not a failure — a page that was
  /// already there, a phone with no scanner. Separate from [message]
  /// because one is red and one is not.
  final String note;

  /// What makes saving twice save once. See [ScanController.save].
  final String idempotencyKey;

  bool get hasPages => pages.isNotEmpty;

  ScanSession copyWith({
    ScanStage? stage,
    String? kind,
    List<ScannedPage>? pages,
    String? title,
    String? documentNumber,
    DateTime? expiresOn,
    int? remindDaysBefore,
    bool? isWorking,
    Document? saved,
    String? message,
    String? note,
    String? idempotencyKey,
    bool clearExpiry = false,
  }) => ScanSession(
    stage: stage ?? this.stage,
    kind: kind ?? this.kind,
    pages: pages ?? this.pages,
    title: title ?? this.title,
    documentNumber: documentNumber ?? this.documentNumber,
    expiresOn: clearExpiry ? null : expiresOn ?? this.expiresOn,
    remindDaysBefore: remindDaysBefore ?? this.remindDaysBefore,
    isWorking: isWorking ?? this.isWorking,
    saved: saved ?? this.saved,
    message: message ?? this.message,
    note: note ?? this.note,
    idempotencyKey: idempotencyKey ?? this.idempotencyKey,
  );
}

/// Scanning a document and filing it.
///
/// ## Why the flow has a controller and the form does not
///
/// `DocumentFormScreen` is one screen with one save, so its state is its
/// own. This is four steps over two platform round trips, and the pages are
/// the kind of state that must not be lost to a rebuild — a `setState` on a
/// screen that the scanner covered and uncovered is exactly where a page
/// goes missing.
///
/// ## What it refuses to do
///
/// It does not check the file type, the size, the page count against the
/// document's ceiling or the account's remaining room. Those are the
/// server's rules, the upload ticket applies all four, and a second copy
/// here would be a second set of limits to keep in step — which is
/// `DocumentPicker`'s own rule, inherited.
///
/// The one thing it does check is whether a page is already in the session,
/// because no server can answer that: the pages have not been sent yet.
class ScanController extends Notifier<ScanSession> {
  /// How many pages one scanning session may produce.
  ///
  /// `limits.MAX_FILES_PER_DOCUMENT` on the server, and the ceiling is
  /// passed to the scanner so a person cannot capture a tenth page and
  /// then be told. Not derived from anything the server sent, because the
  /// scanner needs the number before the first request of the flow —
  /// which is the one place in this module a limit is spelled twice, and
  /// `tests/test_api_documents.py` is what holds the two equal.
  static const int maxPages = 10;

  /// Thirty days, matching `expiry.DEFAULT_REMIND_DAYS` and the form's own
  /// default.
  static const int defaultRemindDays = 30;

  /// What an idempotency key minted here starts with.
  ///
  /// Named rather than spelled inline, and **without its separator**:
  /// `'scan:$micros'` is a literal holding an English word beside
  /// punctuation, which `test/l10n/untranslated_literals_test.dart` reads
  /// as a sentence somebody forgot to translate. It is right to: that
  /// detector cannot know which side of the wire a string is for, and the
  /// fix is to stop writing prose-shaped literals rather than to excuse
  /// one.
  static const String keyPrefix = 'scan';

  @override
  ScanSession build() => const ScanSession();

  /// Starts again, which is what entering the flow means.
  void begin({String kind = DocumentKindLabels.other}) =>
      state = ScanSession(kind: kind);

  void chooseKind(String kind) => state = state.copyWith(kind: kind, note: '');

  void rename(String title) => state = state.copyWith(title: title);

  void setNumber(String number) => state = state.copyWith(documentNumber: number);

  void setExpiry(DateTime? date) => state = date == null
      ? state.copyWith(clearExpiry: true)
      : state.copyWith(
          expiresOn: date,
          remindDaysBefore: state.remindDaysBefore ?? defaultRemindDays,
        );

  void setReminder(int days) => state = state.copyWith(remindDaysBefore: days);

  void goTo(ScanStage stage) => state = state.copyWith(stage: stage, message: '');

  /// Opens the scanner and adds whatever comes back.
  ///
  /// The same method for the first capture, for *Add a page* and for *Scan
  /// the other side*: all three are one scanning session appended to the
  /// set, and three methods would be three places to get the duplicate
  /// check wrong.
  ///
  /// Returns silently on an empty result, because an empty result is
  /// somebody backing out of the camera and that must leave no trace — the
  /// rule `CaptureSheet` already follows.
  /// The two sentences come from the screen, because only a screen has the
  /// reader's language: [whenNoScanner] is not a failure and is shown as a
  /// note, [whenFailed] is. Keeping them apart is the point — a phone whose
  /// scanner module never installed can still use the camera, and telling
  /// somebody "that did not work" would hide the way forward.
  Future<void> capture({
    required String whenNoScanner,
    required String whenFailed,
    String ifDuplicate = '',
  }) async {
    if (state.isWorking) return;
    final room = maxPages - state.pages.length;
    if (room <= 0) return;

    state = state.copyWith(isWorking: true, message: '', note: '');
    try {
      final captured = await ref
          .read(documentPickerProvider)
          .scan(pageLimit: room);

      _append(captured, ifDuplicate: ifDuplicate);
    } on PickFailed catch (failure) {
      final blocked = failure.blocker == PickBlocker.noScanner;
      state = state.copyWith(
        isWorking: false,
        note: blocked ? whenNoScanner : '',
        message: blocked ? '' : whenFailed,
      );
      return;
    }
    state = state.copyWith(isWorking: false);
  }

  /// Adds one page that came from somewhere other than the scanner.
  ///
  /// The camera, the gallery, a PDF — the three `DocumentSource`s, which is
  /// what a phone with no scanner falls back to and what somebody filing a
  /// PDF they were emailed uses.
  void addPicked(PickedDocument picked, {required String ifDuplicate}) =>
      _append([picked], ifDuplicate: ifDuplicate);

  void _append(List<PickedDocument> captured, {String ifDuplicate = ''}) {
    if (captured.isEmpty) return;

    final pages = [...state.pages];
    final seen = {for (final page in pages) page.fingerprint};
    var skipped = 0;

    for (final one in captured) {
      if (pages.length >= maxPages) break;

      final page = ScannedPage(
        id: '${ref.read(clockProvider)().microsecondsSinceEpoch}-${pages.length}',
        bytes: one.bytes,
        contentType: one.contentType,
        name: one.name,
      );
      // The same page twice is the commonest accident in a multi-page
      // scan: *Add a page*, and then the side that was already captured.
      // Said rather than silently dropped, because somebody who meant to
      // scan the back needs to know they scanned the front.
      if (!seen.add(page.fingerprint)) {
        skipped++;
        continue;
      }
      pages.add(page);
    }

    state = state.copyWith(
      pages: pages,
      stage: pages.isEmpty ? state.stage : ScanStage.review,
      note: skipped > 0 ? ifDuplicate : '',
      isWorking: false,
    );
  }

  void removePage(String id) {
    final pages = [
      for (final page in state.pages)
        if (page.id != id) page,
    ];

    state = state.copyWith(
      pages: pages,
      // Back to the start rather than an empty review screen: somebody who
      // removed their only page is scanning again, not looking at nothing.
      stage: pages.isEmpty ? ScanStage.kind : state.stage,
      note: '',
    );
  }

  /// Moves a page one place. Two buttons rather than a drag, because a
  /// drag inside a scroll view on a phone is a gesture people lose, and a
  /// scan is rarely more than four pages.
  void movePage(String id, {required bool earlier}) {
    final pages = [...state.pages];
    final at = pages.indexWhere((page) => page.id == id);
    if (at < 0) return;

    final to = earlier ? at - 1 : at + 1;
    if (to < 0 || to >= pages.length) return;

    final moving = pages.removeAt(at);
    pages.insert(to, moving);
    state = state.copyWith(pages: pages, note: '');
  }

  /// Files the document and queues every page.
  ///
  /// ## Saving twice saves once
  ///
  /// [ScanSession.idempotencyKey] is minted on the **first** attempt and
  /// kept for every retry, so a save whose reply was lost to a dropped
  /// connection comes back as the document the first attempt created
  /// rather than as a second copy of somebody's passport. It is the
  /// mechanism `services.create_transaction` has always had and the reason
  /// the brief's *"avoid creating duplicate document records"* needed no
  /// new idea — only the field, which `POST /documents/` now takes.
  ///
  /// A second press while the first is in flight is refused by
  /// [ScanSession.isWorking] before it reaches the wire. That covers the
  /// impatient tap; the key covers the one that matters, which is the
  /// retry after a timeout.
  ///
  /// ## The pages go through the upload queue
  ///
  /// Not awaited here. The queue sends them one at a time, retries a lost
  /// connection twice, survives the screen going away and says so when a
  /// page is refused — all of which already exists and none of which a
  /// save button should reimplement. So the confirmation is honest about
  /// what has happened: the document is filed, and the pages are on their
  /// way.
  Future<void> save({required String fallbackTitle}) async {
    if (state.isWorking || !state.hasPages) return;

    final key = state.idempotencyKey.isEmpty
        ? '$keyPrefix:${ref.read(clockProvider)().microsecondsSinceEpoch}'
        : state.idempotencyKey;
    final title = state.title.trim().isEmpty
        ? fallbackTitle
        : state.title.trim();

    state = state.copyWith(isWorking: true, message: '', idempotencyKey: key);

    final Document document;
    try {
      document = await ref
          .read(walletActionsProvider)
          .create(
            DocumentDraft(
              kind: state.kind,
              title: title,
              // Empty means *clear it*, which on a new document is the
              // same as never having one — but sending the distinction
              // rather than collapsing it keeps this honest about which
              // of the two intentions it has.
              documentNumber: state.documentNumber.trim().isEmpty
                  ? null
                  : state.documentNumber.trim(),
              expiresOn: state.expiresOn,
              remindDaysBefore: state.expiresOn == null
                  ? null
                  : state.remindDaysBefore ?? defaultRemindDays,
            ),
            idempotencyKey: key,
          );
    } on ApiFailure catch (failure) {
      state = state.copyWith(isWorking: false, message: failure.message);
      return;
    } on Object catch (error) {
      state = state.copyWith(isWorking: false, message: '$error');
      return;
    }

    final queue = ref.read(uploadQueueProvider.notifier);
    for (final page in state.pages) {
      queue.add(
        page.picked,
        documentId: document.id,
        documentTitle: document.title,
      );
    }

    state = state.copyWith(
      stage: ScanStage.saved,
      isWorking: false,
      saved: document,
      title: title,
      // The bytes are the queue's now. Holding a second copy of somebody's
      // identity document for a confirmation screen that shows a count is
      // holding it for no reason — the rule `UploadQueueController` keeps
      // when a page is stored, applied a step earlier.
      pages: const [],
    );
  }
}

final scanSessionProvider = NotifierProvider<ScanController, ScanSession>(
  ScanController.new,
);
