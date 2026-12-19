import 'dart:typed_data';

import '../domain/document_picker.dart';

/// A camera that is never opened.
///
/// Stands in [DocumentPicker] for tests and for a mock build, where there is
/// no reason to ask somebody for camera access to look at a demo. Every
/// state above it — the queued upload, the refused type, the send that
/// fails — is reachable from a widget test because of this class.
///
/// It hands back a real JPEG rather than arbitrary bytes, so that
/// [PickedDocument.sniff] does its actual job on the way through. A fake
/// that returned `[1, 2, 3]` would have the sniff refuse everything, and the
/// tests would be exercising the refusal instead of the upload.
class FakeDocumentPicker implements DocumentPicker {
  FakeDocumentPicker({
    this.blocker,
    this.cancels = false,
    Uint8List? bytes,
    this.contentType = 'image/jpeg',
    this.name = 'scan.jpg',
  }) : bytes = bytes ?? aSmallJpeg();

  /// Set to make every pick throw — the permission states a screen has to
  /// explain and a device cannot be put into on demand.
  PickBlocker? blocker;

  /// Set to make every pick return null: somebody opened the camera and
  /// changed their mind, which must leave no trace and show no error.
  bool cancels;

  Uint8List bytes;
  String contentType;
  String name;

  /// What was asked for, in order. The assertion a capture test makes: a
  /// screen offering three sources must open the one that was tapped.
  final List<DocumentSource> asked = [];

  /// How many pages the next [scan] hands back.
  ///
  /// One by default, which is a scan of one side of a card. A test that
  /// wants the multi-page path sets it, and a test that wants *the person
  /// backed out of the scanner* sets it to zero — which is the scanner's
  /// own way of saying so and is deliberately not [cancels], because the
  /// two arrive by different routes in the device implementation.
  int pages = 1;

  /// Set to make [scan] throw [PickBlocker.noScanner], which is the state
  /// a phone whose Play Services module never installed is in. A screen is
  /// expected to recover from it by offering the camera, and that recovery
  /// is only reachable from a test through this.
  bool hasNoScanner = false;

  /// How many scanning sessions were opened, and with what ceiling. A
  /// screen must not ask for more pages than the document may hold.
  final List<int> scannedWith = [];

  @override
  Future<PickedDocument?> pick(DocumentSource source) async {
    asked.add(source);

    final why = blocker;
    if (why != null) throw PickFailed(why, detail: 'fake');
    if (cancels) return null;

    return PickedDocument(bytes: bytes, contentType: contentType, name: name);
  }

  @override
  Future<List<PickedDocument>> scan({int pageLimit = 1}) async {
    scannedWith.add(pageLimit);

    if (hasNoScanner) {
      throw const PickFailed(PickBlocker.noScanner, detail: 'fake');
    }
    final why = blocker;
    if (why != null) throw PickFailed(why, detail: 'fake');

    // Each page gets **different bytes**, which matters more than it
    // looks: the save flow refuses a page it has already seen, and a fake
    // handing back three identical images would have every multi-page test
    // measuring the duplicate guard instead of the scan.
    return [
      for (var page = 0; page < pages; page++)
        PickedDocument(
          bytes: aSmallJpeg(marker: page),
          contentType: contentType,
          name: 'page-${page + 1}.jpg',
        ),
    ];
  }

  /// The smallest thing that is genuinely a JPEG.
  ///
  /// A header, a quantisation table, a one-pixel frame and the end marker.
  /// It exists so the sniff in [PickedDocument] sees the real magic bytes
  /// and so the byte count on screen is a plausible one. Nothing draws it:
  /// a mock build's viewer renders the page the mock repository holds, not
  /// the bytes the picker handed in.
  ///
  /// [marker] goes into the JFIF density field, which no decoder minds and
  /// which makes two pages of a multi-page scan genuinely different bytes.
  static Uint8List aSmallJpeg({int marker = 0}) => Uint8List.fromList([
    // SOI
    0xFF, 0xD8,
    // APP0/JFIF
    0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01, 0x01, 0x00,
    0x00, 0x01 + (marker & 0xFF), 0x00, 0x01, 0x00, 0x00,
    // EOI
    0xFF, 0xD9,
  ]);

  /// Something that is not an accepted type, for the refusal path. A GIF:
  /// a real format, a real header, and one the server does not take.
  static Uint8List aGif() => Uint8List.fromList(const [
    0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x01, 0x00, 0x01, 0x00,
  ]);

  /// A PDF header, for the branch where a file is handed to the platform
  /// viewer rather than drawn.
  static Uint8List aPdf() => Uint8List.fromList(const [
    0x25, 0x50, 0x44, 0x46, 0x2D, 0x31, 0x2E, 0x34, 0x0A,
  ]);
}
