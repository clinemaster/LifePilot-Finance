import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../domain/document_picker.dart';

/// The real camera, gallery and file browser.
///
/// ## Two packages, because they are two different jobs
///
/// `image_picker` is the one that opens a camera and hands back a photo,
/// and it is the only one that can downscale on the way. `file_picker` is
/// the one that can reach a PDF in Downloads or on Drive. Neither does the
/// other well, and the seam above means a screen never learns which is
/// which.
///
/// ## Why the photo is downscaled here
///
/// A phone camera produces four to six megabytes for a picture of a card,
/// and the server refuses anything past ten. Sending the full frame would
/// spend somebody's mobile data on detail that OCR cannot use and a screen
/// cannot show.
///
/// [_longestEdge] and [_quality] are chosen for *reading* rather than for
/// looking at: 2,400 pixels across a card is roughly 200 dpi, which is what
/// Tesseract wants, and JPEG 85 keeps the small print legible while
/// typically landing under a megabyte. They are the one pair of numbers in
/// this file worth arguing about, so they are named.
///
/// ## Permissions are not requested up front
///
/// Both packages prompt when they are used, which is the point at which the
/// user has asked for the thing the permission is for. A prompt at launch is
/// how people learn to tap Deny by reflex — the same reasoning as
/// `SpeechService.prepare`.
class DeviceDocumentPicker implements DocumentPicker {
  DeviceDocumentPicker({ImagePicker? images}) : _images = images ?? ImagePicker();

  final ImagePicker _images;

  /// Pixels on the longer side. See the class docstring.
  static const double _longestEdge = 2400;

  /// JPEG quality. See the class docstring.
  static const int _quality = 85;

  @override
  Future<PickedDocument?> pick(DocumentSource source) async =>
      switch (source) {
        DocumentSource.camera => _photo(ImageSource.camera),
        DocumentSource.gallery => _photo(ImageSource.gallery),
        DocumentSource.files => _file(),
      };

  Future<PickedDocument?> _photo(ImageSource source) async {
    try {
      final picked = await _images.pickImage(
        source: source,
        maxWidth: _longestEdge,
        maxHeight: _longestEdge,
        imageQuality: _quality,
        // The back camera, because the subject is a card on a table.
        preferredCameraDevice: CameraDevice.rear,
      );

      // Backed out of the camera. Ordinary.
      if (picked == null) return null;

      return _read(await picked.readAsBytes(), picked.name);
    } on PlatformException catch (error) {
      throw PickFailed(_blockerFor(error), detail: error.code);
    }
  }

  Future<PickedDocument?> _file() async {
    final List<PlatformFile> chosen;
    try {
      chosen = await FilePicker.pickFiles(
        type: FileType.custom,
        // Named rather than `FileType.any`, so the browser itself greys out
        // the files the server would refuse. The sniff below is still what
        // decides — an extension is only a hint to the file browser.
        //
        // Every spelling here maps to a type in [PickedDocument.accepted],
        // and that is the property worth keeping: `webp` was offered here
        // while nothing could name it, so choosing one got as far as the
        // sniff and came back as *could not be read* — an image the browser
        // had just presented as acceptable. Add an extension only with the
        // type behind it.
        allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'heic', 'webp'],
      );
    } on PlatformException catch (error) {
      throw PickFailed(_blockerFor(error), detail: error.code);
    }

    // An empty list is a cancelled dialogue, not a failure.
    if (chosen.isEmpty) return null;

    try {
      // Read through the package rather than from `path`: a file on a cloud
      // provider has no local path, and this is what makes it arrive anyway.
      final bytes = await chosen.first.readAsBytes();
      if (bytes.isEmpty) throw const PickFailed(PickBlocker.unreadable);

      return _read(bytes, chosen.first.name);
    } on PlatformException catch (error) {
      throw PickFailed(_blockerFor(error), detail: error.code);
    } on FileSystemException catch (error) {
      // Chosen from a provider that could not produce it — a Drive file
      // that is not downloaded, most often.
      throw PickFailed(PickBlocker.unreadable, detail: error.message);
    }
  }

  /// The one place a picked thing becomes a [PickedDocument].
  ///
  /// The type comes from the bytes, never from the name — see
  /// [PickedDocument.sniff]. Bytes the app cannot name are refused here
  /// rather than sent to be refused there, because a round trip teaches
  /// nobody anything and a failed upload looks like a bug.
  PickedDocument _read(List<int> bytes, String name) {
    final type = PickedDocument.sniff(bytes);
    if (type.isEmpty) throw const PickFailed(PickBlocker.unreadable);

    return PickedDocument(
      bytes: Uint8List.fromList(bytes),
      contentType: type,
      name: name,
    );
  }

  /// What the platform said, as something a screen can explain.
  ///
  /// The codes are `image_picker`'s own. Anything unrecognised becomes
  /// [PickBlocker.unknown] rather than being guessed at: a wrong
  /// explanation sends the user to a settings page that will not help.
  static PickBlocker _blockerFor(PlatformException error) =>
      switch (error.code) {
        'camera_access_denied' => PickBlocker.permissionDenied,
        'photo_access_denied' => PickBlocker.permissionDenied,
        'invalid_image' => PickBlocker.unreadable,
        'no_available_camera' => PickBlocker.noCamera,
        // Android returns this when the grant was refused permanently; the
        // user cannot be asked again from inside the app.
        'multiple_request' => PickBlocker.permissionPermanentlyDenied,
        _ => PickBlocker.unknown,
      };
}
