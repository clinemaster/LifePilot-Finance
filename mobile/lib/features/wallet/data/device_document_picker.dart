import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/platform/diagnostics.dart';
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
///
/// ## The third package is a scanner, which is not a camera
///
/// `pickImage(source: camera)` hands back whatever was in frame: a card on a
/// desk, photographed at an angle, with half a tabletop around it and the
/// room's shadow across the number. Every requirement that matters for
/// *reading* one afterwards — finding the edges, correcting the perspective,
/// taking the picture when the frame is steady, flattening the lighting — is
/// computer vision, and writing it in Dart over a raw camera preview is not
/// the small undertaking it sounds like.
///
/// ML Kit's document scanner is that work, on the device, with no network
/// call and no account: it draws the detected border live, captures when the
/// frame settles, rectifies the page, and offers crop, rotate, retake,
/// reorder and delete over the captured set before handing anything back. So
/// [scan] opens it, and [pick] keeps the plain camera for the phone that
/// cannot run it and for the photograph somebody already has.
///
/// It **may be absent on a device that otherwise supports it** — the module
/// arrives through Play Services and its download can fail — which is why
/// [PickBlocker.noScanner] is a state rather than an assumption.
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

  @override
  Future<List<PickedDocument>> scan({int pageLimit = 1}) async {
    // JPEG and not PDF, though the scanner offers both. A *page* is what
    // the wallet stores, what OCR reads and what the viewer draws; asking
    // for a PDF would hand back one opaque file whose pages this app could
    // then neither reorder nor remove.
    final scanner = DocumentScanner(
      options: DocumentScannerOptions(
        documentFormats: const {DocumentFormat.jpeg},
        pageLimit: pageLimit < 1 ? 1 : pageLimit,
        // `full` is the mode that includes the editing step - crop,
        // rotate, retake, reorder, delete - which is the half of the brief
        // this app would otherwise have to draw itself, over bytes it is
        // not allowed to write down.
        mode: ScannerMode.full,
        // A photograph somebody already took of their certificate is a
        // legitimate page, and an imported image is rectified the same way
        // a captured one is.
        isGalleryImport: true,
      ),
    );

    final List<String> paths;
    try {
      final result = await scanner.scanDocument();
      paths = result.images ?? const [];
    } on PlatformException catch (error) {
      // The plugin reports **everything** on one error code and
      // distinguishes in the message, cancellation included - so backing
      // out of the scanner arrives here as an exception rather than as an
      // empty result. Treating that as a failure would show somebody an
      // error for changing their mind, which is the one thing `pick`'s own
      // contract is careful about.
      if (_wasCancelled(error)) return const [];
      throw PickFailed(_scanBlockerFor(error), detail: error.code);
    } finally {
      // Releases the native client. Outside the `try`, because a scanner
      // left open outlives the screen that asked for it.
      await _close(scanner);
    }

    final pages = <PickedDocument>[];
    for (final path in paths) {
      final page = await _pageAt(path);
      if (page != null) pages.add(page);
    }

    // Every page unreadable is a failure: the scanner said it captured
    // something and none of it arrived.
    if (pages.isEmpty && paths.isNotEmpty) {
      throw const PickFailed(PickBlocker.unreadable, detail: 'empty scan');
    }
    return pages;
  }

  /// One captured page, read into memory and then taken off the disk.
  ///
  /// The scanner writes each page into the app's cache, which is exactly
  /// the unencrypted copy of somebody's identity document that decision
  /// D123 keeps out of this app's storage. It lives for as long as it
  /// takes to read - the same bargain `DeviceAudioRecorder` strikes with
  /// the recording plugin's temporary file, and for the same reason.
  ///
  /// Null rather than a throw for one bad page: a four-page scan whose
  /// third page the platform lost is better delivered with three pages and
  /// a visible gap than refused outright.
  Future<PickedDocument?> _pageAt(String path) async {
    final file = File(path);
    try {
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;

      final type = PickedDocument.sniff(bytes);
      if (type.isEmpty) return null;

      return PickedDocument(
        bytes: bytes,
        contentType: type,
        name: file.uri.pathSegments.last,
      );
    } on FileSystemException catch (error) {
      noteFailure('reading a scanned page', error);
      return null;
    } finally {
      await _forget(file);
    }
  }

  /// Removes the scanner's copy, and does not fail a scan if it cannot.
  Future<void> _forget(File file) async {
    try {
      if (file.existsSync()) await file.delete();
    } on FileSystemException catch (error) {
      // Worth knowing, not worth failing a scan over: the page is already
      // in memory and on its way to the store.
      noteFailure('removing a scanned page', error);
    }
  }

  Future<void> _close(DocumentScanner scanner) async {
    try {
      await scanner.close();
    } on PlatformException catch (error) {
      noteFailure('closing the document scanner', error);
    }
  }

  /// Whether the person backed out rather than something going wrong.
  ///
  /// Matched on the message because the plugin has exactly one error code
  /// - `DocumentScanner` - for cancelling, for failing to start and for
  /// everything else. A substring and case-insensitive, because the only
  /// thing holding this wording steady is the plugin's own source.
  static bool _wasCancelled(PlatformException error) =>
      (error.message ?? '').toLowerCase().contains('cancel');

  /// What a scanner failure means to somebody who can still take a photo.
  ///
  /// *Failed to start* is the module not being there - an old Play
  /// Services, a device without it, a download that could not finish - and
  /// the useful answer is that the plain camera still works.
  static PickBlocker _scanBlockerFor(PlatformException error) {
    final said = (error.message ?? '').toLowerCase();
    if (said.contains('failed to start') || said.contains('invalid options')) {
      return PickBlocker.noScanner;
    }
    return PickBlocker.unknown;
  }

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
