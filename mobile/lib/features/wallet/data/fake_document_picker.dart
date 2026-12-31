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

  @override
  Future<PickedDocument?> pick(DocumentSource source) async {
    asked.add(source);

    final why = blocker;
    if (why != null) throw PickFailed(why, detail: 'fake');
    if (cancels) return null;

    return PickedDocument(bytes: bytes, contentType: contentType, name: name);
  }

  /// The smallest thing a sniffer reads as a JPEG.
  ///
  /// SOI, an APP0/JFIF segment, and the end marker — **a header, with no
  /// frame in it.** It exists so the sniff in [PickedDocument] sees the real
  /// magic bytes and so the byte count on screen is a plausible one. Nothing
  /// renders it, and nothing can: `test/wallet/formats_test.dart` measured
  /// that, against a docstring here which used to claim a quantisation table
  /// and a one-pixel frame it does not contain.
  ///
  /// That is right for what this is for. A mock build's preview comes from
  /// `ScanPlaceholder`, which composes a PNG that genuinely draws, and a fake
  /// whose bytes also rendered would be a second placeholder to keep
  /// working.
  static Uint8List aSmallJpeg() => Uint8List.fromList(const [
    // SOI
    0xFF, 0xD8,
    // APP0/JFIF
    0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01, 0x01, 0x00,
    0x00, 0x01, 0x00, 0x01, 0x00, 0x00,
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
