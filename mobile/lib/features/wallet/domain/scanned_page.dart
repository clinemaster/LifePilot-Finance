import 'dart:typed_data';

import 'document_picker.dart';

/// One page a person has scanned and not yet saved.
///
/// ## Why it is not just a [PickedDocument]
///
/// A picked document is "bytes that arrived". A scanned page is one item in
/// an ordered set somebody is still editing: it has to be identified so it
/// can be removed and moved, and it has to be comparable so the same page
/// is not added twice.
///
/// ## The bytes are in memory, like every other scan in this module
///
/// Decision D123: the record of an upload is written down and the image is
/// not, because writing it would mean an unencrypted copy of somebody's
/// identity document in the app's own storage. The same bargain applies
/// before the upload — a session that survived being killed would be a
/// session that had written the pages somewhere.
///
/// The honest cost is that a process killed mid-review loses the pages and
/// the scan has to be taken again. That is the cost `QueuedUpload` already
/// accepts for the same reason, and the scanner is quick.
class ScannedPage {
  const ScannedPage({
    required this.id,
    required this.bytes,
    required this.contentType,
    this.name = '',
  });

  /// Local to this session, and never the server's file id — that one does
  /// not exist until a ticket comes back.
  final String id;

  final Uint8List bytes;
  final String contentType;

  /// What the scanner called it. Shown nowhere; useful in a failure.
  final String name;

  int get byteSize => bytes.length;

  bool get isPdf => contentType == 'application/pdf';

  /// Back into the shape the upload queue takes.
  PickedDocument get picked =>
      PickedDocument(bytes: bytes, contentType: contentType, name: name);

  /// Whether two pages are the same bytes.
  ///
  /// ## Why a cheap hash and not a checksum
  ///
  /// The question is *did the scanner hand back the page I already have* —
  /// which happens when somebody taps **Add a page** and scans the side
  /// they already did. Nothing adversarial is involved: the two candidates
  /// are either byte-identical or pictures taken a second apart, and a
  /// 64-bit FNV-1a over length-plus-content separates those.
  ///
  /// A real checksum would mean a `crypto` dependency for a comparison
  /// inside one session. The server's `checksum_sha256` is the one that
  /// has to be a checksum, and it is computed where it matters: in the
  /// store, over what actually landed.
  ///
  /// A collision costs a page the person can scan again from the review
  /// screen, which is why this is a guard and not a gate.
  int get fingerprint {
    // FNV-1a, 64-bit, over a 32-bit field — Dart's `int` is 64-bit on a
    // phone but not on the web, and this app is not asked to be bit-exact
    // across them.
    var hash = 0x811C9DC5;
    hash = (hash ^ bytes.length) & 0xFFFFFFFF;
    for (final byte in bytes) {
      hash = ((hash ^ byte) * 0x01000193) & 0xFFFFFFFF;
    }
    return hash;
  }
}
