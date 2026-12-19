import 'dart:typed_data';

import '../../../core/l10n/strings.dart';

/// Where the bytes are coming from.
///
/// Three because they are three different permissions and three different
/// things to explain when one is refused. A single "add a file" button that
/// decided for the user would be asking for camera access from somebody who
/// wanted the PDF they were emailed.
enum DocumentSource {
  /// Point the camera at the card. The common case, and the reason this
  /// feature exists at all.
  camera,

  /// A photo already taken.
  gallery,

  /// A PDF, or an image saved somewhere the gallery does not index.
  files;

  String label(AppStrings strings) => switch (this) {
    DocumentSource.camera => strings.walletFromCamera,
    DocumentSource.gallery => strings.walletFromGallery,
    DocumentSource.files => strings.walletFromFiles,
  };
}

/// Why nothing could be picked.
///
/// Each is a different sentence and a different next step, which is why they
/// are not one boolean — the same reasoning as [SpeechBlocker], and the two
/// enums stay separate because a camera refusal and a microphone refusal are
/// different grants that a user may answer differently.
enum PickBlocker {
  /// Asked, and said no. Asking again is allowed.
  permissionDenied,

  /// Said no and asked not to be asked again, so only the system settings
  /// can undo it. The screen offers that rather than a button that would do
  /// nothing.
  permissionPermanentlyDenied,

  /// There is no camera, which nothing the user does in this app will
  /// change.
  noCamera,

  /// There is a camera but no **document scanner** — the edge-finding,
  /// auto-capturing one. A separate blocker from [noCamera] because the
  /// answer is different and useful: the plain camera still works, so the
  /// screen says so and offers it rather than giving up.
  noScanner,

  /// Something was chosen and could not be read — a file on a cloud
  /// provider that is not downloaded, most often.
  unreadable,

  /// Anything else the platform did.
  unknown,
}

/// Nothing could be picked, and this is why.
///
/// Thrown rather than returned, because it is the unusual outcome. Backing
/// out of the camera is **not** this: that is an ordinary null, and a user
/// who changed their mind should not meet an error message.
class PickFailed implements Exception {
  const PickFailed(this.blocker, {this.detail = ''});

  final PickBlocker blocker;

  /// The platform's own words, for a log rather than for a screen.
  final String detail;

  @override
  String toString() => 'PickFailed($blocker)${detail.isEmpty ? '' : ': $detail'}';
}

/// Bytes somebody chose, and what they appear to be.
class PickedDocument {
  const PickedDocument({
    required this.bytes,
    required this.contentType,
    this.name = '',
  });

  final Uint8List bytes;

  /// Sniffed from the leading bytes rather than taken from the file name —
  /// see [sniff]. The server checks this again and is the authority; doing
  /// it here as well means a mislabelled file is caught before somebody
  /// spends mobile data on it.
  final String contentType;

  /// What the file was called, for the upload queue to show while it waits.
  /// Never sent anywhere: a storage key is the server's to generate (D18).
  final String name;

  int get byteSize => bytes.length;

  bool get isPdf => contentType == 'application/pdf';

  /// What these bytes actually are.
  ///
  /// Header-first, the same order as `backend/wallet/inspect_file.measure`,
  /// and for the same reason: an extension is a claim by whoever named the
  /// file, and a `.jpg` holding something else is the upload worth catching.
  ///
  /// Returns an empty string for anything unrecognised, which the caller
  /// treats as a refusal rather than guessing — a type the app cannot name
  /// is a type the server will not accept either.
  static String sniff(List<int> bytes) {
    bool starts(List<int> magic, {int at = 0}) {
      if (bytes.length < at + magic.length) return false;
      for (var i = 0; i < magic.length; i++) {
        if (bytes[at + i] != magic[i]) return false;
      }
      return true;
    }

    if (starts(const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
    if (starts(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) {
      return 'image/png';
    }
    if (starts(const [0x25, 0x50, 0x44, 0x46])) return 'application/pdf';

    // No webp, even though recognising one would be easy: the server's
    // store does not accept the type (`storage.MAX_BYTES`), and this
    // method's promise is that whatever it can name is a type the upload
    // will be allowed to carry. Naming one the server refuses would move
    // the refusal from the moment of choosing to the end of an upload.

    // An ISO-BMFF box whose brand says HEIF. iPhone photos arrive as these.
    if (starts(const [0x66, 0x74, 0x79, 0x70], at: 4)) {
      final brand = String.fromCharCodes(bytes.sublist(8, 12));
      if (const {'heic', 'heix', 'heim', 'heis', 'mif1', 'msf1'}.contains(brand)) {
        return 'image/heic';
      }
    }

    return '';
  }
}

/// Getting bytes off the device.
///
/// ## Why this is an interface
///
/// The same shape [SpeechService] uses for the microphone, and for the same
/// reason: every behaviour worth testing lives in what the app does with
/// what it was handed. A test that had to open a camera could not run, so
/// the camera is a seam and `FakeDocumentPicker` stands in it — which is how
/// the queued upload, the refused type and the failed send are all reachable
/// from a widget test.
///
/// It deliberately does **not** check the size, the type against a list, or
/// the account's remaining room. Those are the server's rules, the upload
/// ticket applies all three before a byte is sent, and a second copy here
/// would be a second set of limits to keep in step.
abstract interface class DocumentPicker {
  /// Opens [source] and waits.
  ///
  /// Null when the person backed out, which is ordinary and not an error.
  /// Throws [PickFailed] when they could not get that far.
  Future<PickedDocument?> pick(DocumentSource source);

  /// Opens the device's **document scanner** and returns one entry per page.
  ///
  /// ## Why this is not a fourth [DocumentSource]
  ///
  /// The three sources all answer "where did one file come from". This
  /// answers a different question and has a different shape: it is a
  /// session, it finds the edges of a card on a table, it corrects the
  /// perspective, and it comes back with *several* pages in the order the
  /// person accepted them. A source returning a list would have made every
  /// existing caller handle a list it can never receive.
  ///
  /// Empty when the person backed out, which is ordinary — the same
  /// meaning `pick` gives a null. Throws [PickFailed] with
  /// [PickBlocker.noScanner] where the device has no scanner at all, which
  /// is a state a caller is expected to recover from by offering the
  /// camera.
  ///
  /// [pageLimit] is a ceiling the scanner enforces itself, so the session
  /// cannot come back with more pages than the document is allowed to hold.
  Future<List<PickedDocument>> scan({int pageLimit});
}
