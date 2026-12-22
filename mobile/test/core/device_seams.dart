import 'package:flutter_riverpod/misc.dart';
import 'package:lifepilot_finance/core/platform/link_opener.dart';
import 'package:lifepilot_finance/features/meetings/data/fake_audio_player.dart';
import 'package:lifepilot_finance/features/meetings/data/fake_audio_recorder.dart';
import 'package:lifepilot_finance/features/meetings/data/fake_audio_vault.dart';
import 'package:lifepilot_finance/features/meetings/data/fake_transcription_stream.dart';
import 'package:lifepilot_finance/features/meetings/domain/transcription_stream.dart';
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
import 'package:lifepilot_finance/features/wallet/domain/document_picker.dart';
import 'package:lifepilot_finance/features/wallet/presentation/providers/wallet_providers.dart';

import '../api/recording_notifier.dart';

/// Every device seam, as a fake. Pass these to any container that boots
/// the real app.
///
/// Phase 2 Stage 40, risk **R83**. **Eight** seams since Release 2 Phase
/// P, and the sharpest edge is still the seventh: a live transcription
/// socket left unfaked does not merely reach a device, it opens a
/// connection to a **paid** third-party service and streams a microphone
/// to it. The eighth is the quietest — a vault left unfaked answers
/// *could not keep it* rather than failing, and a test then measures the
/// fallback instead of the thing it meant to.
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
  TranscriptionStream? stream,
  AudioVault? vault,
}) => [
  speechServiceProvider.overrideWithValue(speech ?? FakeSpeechService()),
  documentPickerProvider.overrideWithValue(picker ?? FakeDocumentPicker()),
  deviceNotifierProvider.overrideWithValue(notifier ?? RecordingNotifier()),
  audioRecorderProvider.overrideWithValue(recorder ?? FakeAudioRecorder()),
  // Release 2 Phase N. `speaks` by default, so a harness that opens the
  // live screen sees a bilingual meeting rather than silence — the other
  // scenarios are reached by passing one.
  // A factory, like the provider it replaces. A harness that passes a
  // particular fake gets **that one** back every time, which is what a
  // test asserting on it needs; one that passes nothing gets a fresh fake
  // per session, which is what the app does.
  transcriptionStreamProvider.overrideWithValue(
    () => stream ?? FakeTranscriptionStream(),
  ),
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
];
