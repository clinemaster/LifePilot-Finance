import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/device_model_downloader.dart';
import '../data/fake_live_recognizer.dart';
import '../data/fake_model_downloader.dart';
import '../data/on_device_recognizer.dart';
import '../data/speech_model_installer.dart';
import '../domain/live_recognition.dart';
import '../domain/model_download.dart';

/// Swaps the recogniser out, the way `AUDIO_RECORDER` does the
/// microphone.
///
/// ```
/// flutter run --dart-define=LIVE_RECOGNIZER=fake
/// ```
///
/// The absence of the define selects the **device** implementation,
/// which is the rule every seam here follows and the reason
/// `test/core/seam_coverage_test.dart` exists: a widget test passes no
/// defines, so without an override a test would open the microphone.
///
/// Unlike the player and the live socket it replaces, this is **not**
/// faked merely because there is no backend. Recognition is entirely
/// local now — there is no key to mint and nothing to connect to — so a
/// build with no server recognises speech exactly as a build with one
/// does. That is the whole point of the change, and making it fall back
/// to a canned script without a server would hide it.
const String kLiveRecognizer = String.fromEnvironment('LIVE_RECOGNIZER');

/// Builds a recognition session.
///
/// A **factory**, not an instance, and for `transcriptionStreamProvider`'s
/// reason: a recogniser owns a stream controller it closes on `dispose`,
/// so one shared instance would be usable exactly once and every session
/// after the first would find a closed stream. One per session, disposed
/// by whoever started it.
/// Written as closures rather than constructor tear-offs on purpose.
///
/// `test/core/seam_coverage_test.dart` finds a seam by reading `lib/` for
/// a provider whose body **calls** a `Device*` or `Local*` constructor,
/// and `OnDeviceRecognizer.new` is a reference rather than a call — so a
/// tear-off here would leave the ninth seam invisible to the gate that
/// exists to stop a test reaching a microphone. The gate is right and
/// the tear-off was the thing to change.
final liveRecognizerProvider = Provider<LiveRecognizer Function()>((ref) {
  if (kLiveRecognizer == 'fake') return () => FakeLiveRecognizer();
  return () => OnDeviceRecognizer();
});

/// Swaps the model fetcher out, the way every other seam here is swapped.
///
/// ```
/// flutter run --dart-define=MODEL_DOWNLOADER=fake
/// ```
///
/// The sharpest of the seams by sheer cost: left unfaked a widget test
/// pulls **69 MB** over somebody's connection, which is worse than
/// reaching a microphone. `test/core/seam_coverage_test.dart` fails the
/// build on a harness that boots the app without it.
const String kModelDownloader = String.fromEnvironment('MODEL_DOWNLOADER');

final modelDownloaderProvider = Provider<ModelDownloader>((ref) {
  if (kModelDownloader == 'fake') return FakeModelDownloader();
  return DeviceModelDownloader();
});

/// Fetches and installs the embedded model.
///
/// Built per use rather than held, because an installer carries the
/// cancelled flag for one attempt — a shared one would let a cancelled
/// download poison the next.
final speechModelInstallerProvider = Provider<SpeechModelInstaller Function()>(
  (ref) {
    final downloader = ref.watch(modelDownloaderProvider);
    return () => SpeechModelInstaller(downloader: downloader);
  },
);
