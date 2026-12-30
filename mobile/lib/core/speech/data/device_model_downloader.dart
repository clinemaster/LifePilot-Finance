import 'dart:io';

import 'package:http/http.dart' as http;

import '../domain/model_download.dart';

/// Fetching a model over the network, streamed to disk.
///
/// ## Why it streams rather than `http.get`
///
/// `http.get` materialises the whole body before handing it over. The
/// encoder is **68 MB**, and holding that in memory on a 2 GB phone
/// beside a running app is how a download becomes an out-of-memory. This
/// writes as it reads and never holds more than one chunk.
///
/// ## Why it writes to the file it was given
///
/// The caller stages: it passes a path in a temporary folder and moves
/// the folder into place only once every file has arrived whole. So this
/// has no opinion about where models live, and a half-finished download
/// is never something the engine could find — which matters because
/// sherpa-onnx's failure mode for a truncated model is a native crash
/// rather than an exception.
class DeviceModelDownloader implements ModelDownloader {
  DeviceModelDownloader({this.client});

  /// Supplied by a test; otherwise one is made and closed per fetch.
  final http.Client? client;

  @override
  Future<void> fetch({
    required String url,
    required File into,
    required void Function(int received) onProgress,
    required bool Function() isCancelled,
  }) async {
    final using = client ?? http.Client();
    IOSink? sink;

    try {
      final response = await using.send(
        http.Request('GET', Uri.parse(url)),
      );

      if (response.statusCode != 200) {
        throw ModelDownloadFailed(
          DownloadBlocker.refused,
          detail: 'HTTP ${response.statusCode}',
        );
      }

      await into.parent.create(recursive: true);
      sink = into.openWrite();

      var received = 0;

      await for (final chunk in response.stream) {
        if (isCancelled()) {
          // Stop writing and leave the partial file for the caller to
          // clear. Throwing here rather than returning quietly means a
          // cancel cannot be mistaken for a completed download.
          throw const ModelDownloadFailed(DownloadBlocker.unreachable,
              detail: 'cancelled');
        }

        sink.add(chunk);
        received += chunk.length;
        onProgress(received);
      }

      await sink.flush();
    } on ModelDownloadFailed {
      rethrow;
    } on SocketException catch (error) {
      throw ModelDownloadFailed(
        DownloadBlocker.unreachable,
        detail: error.message,
      );
    } on http.ClientException catch (error) {
      throw ModelDownloadFailed(
        DownloadBlocker.unreachable,
        detail: error.message,
      );
    } on FileSystemException catch (error) {
      throw ModelDownloadFailed(
        DownloadBlocker.cannotWrite,
        detail: error.message,
      );
    } finally {
      await sink?.close();
      if (client == null) using.close();
    }
  }
}
