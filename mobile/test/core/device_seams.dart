import 'package:flutter_riverpod/misc.dart';
import 'package:lifepilot_finance/core/platform/link_opener.dart';
import 'package:lifepilot_finance/features/meetings/data/fake_audio_player.dart';
import 'package:lifepilot_finance/features/meetings/data/fake_audio_recorder.dart';
import 'package:lifepilot_finance/features/meetings/domain/audio_player.dart';
import 'package:lifepilot_finance/features/meetings/domain/audio_recorder.dart';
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
/// Phase 2 Stage 40, risk **R83**.
///
/// ## The hole this closes
///
/// Six seams exist so that a test never has to reach a device, and each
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
}) => [
  speechServiceProvider.overrideWithValue(speech ?? FakeSpeechService()),
  documentPickerProvider.overrideWithValue(picker ?? FakeDocumentPicker()),
  deviceNotifierProvider.overrideWithValue(notifier ?? RecordingNotifier()),
  audioRecorderProvider.overrideWithValue(recorder ?? FakeAudioRecorder()),
  audioPlayerProvider.overrideWithValue(player ?? FakeAudioPlayer()),
  linkOpenerProvider.overrideWithValue(opener ?? FakeLinkOpener()),
];
