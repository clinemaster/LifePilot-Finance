import 'package:flutter_riverpod/misc.dart';
import 'package:lifepilot_finance/core/platform/link_opener.dart';
import 'package:lifepilot_finance/core/speech/data/fake_live_recognizer.dart';
import 'package:lifepilot_finance/core/speech/data/fake_model_downloader.dart';
import 'package:lifepilot_finance/core/speech/domain/model_download.dart';
import 'package:lifepilot_finance/core/speech/domain/live_recognition.dart';
import 'package:lifepilot_finance/core/speech/presentation/live_recognition_providers.dart';
import 'package:lifepilot_finance/features/meetings/data/fake_audio_player.dart';
import 'package:lifepilot_finance/features/meetings/data/fake_audio_recorder.dart';
import 'package:lifepilot_finance/features/meetings/data/fake_audio_vault.dart';
import 'package:lifepilot_finance/features/meetings/domain/audio_player.dart';
import 'package:lifepilot_finance/features/meetings/domain/audio_recorder.dart';
import 'package:lifepilot_finance/features/meetings/domain/audio_vault.dart';
import 'package:lifepilot_finance/features/meetings/presentation/providers/meetings_providers.dart';
import 'package:lifepilot_finance/features/notifications/domain/device_notifier.dart';
import 'package:lifepilot_finance/features/notifications/presentation/providers/notification_providers.dart';
import 'package:lifepilot_finance/features/voice/data/fake_speech_service.dart';
import 'package:lifepilot_finance/features/voice/domain/speech_service.dart';
import 'package:lifepilot_finance/features/voice/presentation/providers/voice_providers.dart';
import 'package:lifepilot_finance/features/wallet/data/fake_document_picker.dart';
import 'package:lifepilot_finance/features/wallet/data/fake_pdf_renderer.dart';
import 'package:lifepilot_finance/features/wallet/domain/document_picker.dart';
import 'package:lifepilot_finance/features/wallet/domain/pdf_renderer.dart';
import 'package:lifepilot_finance/features/wallet/presentation/providers/wallet_providers.dart';

import '../api/recording_notifier.dart';

/// Every device seam, as a fake. Pass these to any container that boots
/// the real app.
///
/// Phase 2 Stage 40, risk **R83**. **Ten** seams, and the list changed
/// shape when recognition moved on-device: the live transcription socket
/// — for a long time the sharpest edge here, because left unfaked it
/// opened a connection to a **paid** third-party service and streamed a
/// microphone into it — is gone entirely. Nothing in this app opens a
/// socket for speech any more.
///
/// Two took its place and both are cheaper to get wrong quietly: a
/// recogniser left unfaked opens the microphone, and a model downloader
/// left unfaked pulls **69 MB** over somebody's connection.
///
/// ## The hole this closes
///
/// Seven seams exist so that a test never has to reach a device, and each
/// is chosen by a `--dart-define` with the **device** implementation as
/// the default. A test passes no defines, so in a widget test four of
/// the six resolved to the real thing: `DeviceSpeechService`,
/// `DeviceDocumentPicker`, `DeviceAudioRecorder` and
/// `LocalDeviceNotifier` — the last of which has no fake branch in
/// `lib/` at all and can only be replaced here.
///
/// Each feature's own harness overrode its own seam and nothing else,
/// which is correct while a harness opens only its own screens.
/// `L10nHarness` opens **every** screen, so the Kiswahili sweep had been
/// pumping the voice entry, the recorder and the scan picker against
/// platform channels with nothing behind them.
///
/// And nothing said so, which is the other half of R83: a channel
/// answers **after the test body ends**, and an error that lands then is
/// reported by nothing. A test whose platform call failed a moment after
/// it finished is indistinguishable from one that passed. So this is not
/// enforced by catching the failure — there is nothing to catch — but by
/// `test/core/seam_coverage_test.dart`, which fails the build when a
/// harness boots the app without these.
///
/// The rule was already written down, in `RecordingNotifier`:
///
/// > *"A widget test has no notification tray and must never ask for
/// > one."*
///
/// ## Replacing one
///
/// A harness that needs a particular fake — a speech service primed
/// with a scenario, a recorder that captures nothing — passes it here
/// rather than adding a second override, so there is exactly one
/// override per provider and no question about which one wins.
List<Override> deviceSeams({
  SpeechService? speech,
  DocumentPicker? picker,
  DeviceNotifier? notifier,
  AudioRecorder? recorder,
  AudioPlayer? player,
  LinkOpener? opener,
  AudioVault? vault,
  LiveRecognizer? recognizer,
  ModelDownloader? downloader,
  PdfRenderer? pdf,
}) => [
  speechServiceProvider.overrideWithValue(speech ?? FakeSpeechService()),
  documentPickerProvider.overrideWithValue(picker ?? FakeDocumentPicker()),
  deviceNotifierProvider.overrideWithValue(notifier ?? RecordingNotifier()),
  audioRecorderProvider.overrideWithValue(recorder ?? FakeAudioRecorder()),
  audioPlayerProvider.overrideWithValue(player ?? FakeAudioPlayer()),
  linkOpenerProvider.overrideWithValue(opener ?? FakeLinkOpener()),
  // Release 2 Phase P. The eighth, and the least obviously a device: the
  // filesystem and the platform keystore, which a widget test has neither
  // of. Left unfaked it does not fail — `DeviceAudioVault` catches its own
  // platform failures and answers *could not keep it* — which is worse
  // than failing, because the recorder then quietly takes its
  // upload-from-memory fallback in every test that was meant to exercise
  // the queue.
  audioVaultProvider.overrideWithValue(vault ?? FakeAudioVault()),
  // The on-device recogniser. A factory, like the stream above, because
  // a recogniser closes its own event stream on dispose and a shared
  // instance would be usable exactly once. Left unfaked it opens the
  // microphone, which is the one thing a widget test must never do.
  liveRecognizerProvider.overrideWithValue(
    () => recognizer ?? FakeLiveRecognizer(),
  ),
  // The model fetcher. The costliest seam to leave unfaked: 69 MB over
  // somebody's connection, per test that boots the app.
  modelDownloaderProvider.overrideWithValue(
    downloader ?? FakeModelDownloader(),
  ),
  // The PDF renderer, and the seam whose absence is hardest to see. Left
  // unfaked a widget test asks `android.graphics.pdf.PdfRenderer` to draw a
  // page — but the failure is not the channel: it is that **a rasterizer's
  // future never completes under a test's clock**, so the viewer never
  // leaves its loading state and every sweep that opens every screen hangs
  // on `pumpAndSettle`, pointing at the test. `FakePdfRenderer` composes
  // its pages in pure Dart for exactly that reason.
  pdfRendererProvider.overrideWithValue(pdf ?? FakePdfRenderer()),
];
