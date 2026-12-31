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

  /// Every type this app can name, and therefore every type it will carry.
  ///
  /// Held equal to the server's own non-audio half of `storage.MAX_BYTES`
  /// by `tests/test_api_documents.py`, because the two lists exist for one
  /// reason — the file browser greys out what the upload would refuse — and
  /// two lists that disagree put the refusal back at the end of an upload.
  static const Set<String> accepted = {
    'image/jpeg',
    'image/png',
    'image/webp',
    'image/heic',
    'application/pdf',
  };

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

    // A container is not a format, and both of the ones below prove it:
    // the four bytes that open a WebP picture also open a WAV recording,
    // and the box that holds a HEIC photograph also holds an hour of
    // somebody's meeting. In each case the four bytes at offset 8 are the
    // evidence, which is why neither is matched on its header alone.
    //
    // There is no branch for anything this upload cannot carry. That is
    // this method's promise — whatever it can name is a type the server
    // accepts — and it is what keeps a refusal at the moment of choosing
    // rather than at the end of an upload. WebP was absent for that
    // reason until `storage.SIGNATURES` gained it; AVI, also RIFF, is
    // absent for it still.
    if (bytes.length >= 12) {
      // RIFF, four size bytes, then the form type.
      if (starts(const [0x52, 0x49, 0x46, 0x46])) {
        final form = String.fromCharCodes(bytes.sublist(8, 12));
        if (form == 'WEBP') return 'image/webp';
      }

      // An ISO-BMFF box whose brand says HEIF. iPhone photos arrive as
      // these.
      if (starts(const [0x66, 0x74, 0x79, 0x70], at: 4)) {
        final brand = String.fromCharCodes(bytes.sublist(8, 12));
        if (const {
          'heic',
          'heix',
          'heim',
          'heis',
          'mif1',
          'msf1',
        }.contains(brand)) {
          return 'image/heic';
        }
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
}
