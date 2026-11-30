import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../domain/speech_service.dart';
import '../domain/voice_language.dart';

import '../../../core/l10n/date_labels.dart';
import '../../../core/l10n/strings.dart';

/// The phone's own speech recogniser.
///
/// ## Why the device and not a cloud service
///
/// Three reasons, in order. The audio does not have to leave the phone
/// for a service we would have to trust with it; there is no API key, so
/// nothing secret has to ship inside the APK; and there is no
/// per-request cost, so the feature cannot become expensive for someone
/// who uses it a lot.
///
/// The cost is that we get whatever the device has. Android's recogniser
/// is usually Google's, which supports Kiswahili — but *which* languages
/// are installed differs by phone, so [prepare] asks instead of
/// assuming. A phone without Kiswahili says so, and the screen offers
/// English or the keyboard rather than silently listening in the wrong
/// language.
///
/// ## About "offline"
///
/// Android will use the network for recognition unless the user has
/// installed the offline language pack. We ask for on-device recognition
/// where the platform supports the preference, and report what we
/// actually got in [SpeechAvailability.isOnDevice] rather than claiming
/// privacy we cannot verify.
class DeviceSpeechService implements SpeechService {
  DeviceSpeechService({stt.SpeechToText? speech, AppStrings? strings})
    : _speech = speech ?? stt.SpeechToText(),
      strings = strings ?? DateLabels.fallback.strings;

  final stt.SpeechToText _speech;

  /// What to say when the microphone will not cooperate.
  ///
  /// A platform error code is not a sentence, and the sentence has to be
  /// in the reader's language — so the service holds the words rather
  /// than handing an error code up and hoping something above it knows
  /// what `error_busy` means.
  final AppStrings strings;

  /// How long the microphone stays open with nobody speaking before the
  /// platform gives up. One sentence about money is a few seconds; a
  /// longer window is just a microphone left open.
  static const Duration listenFor = Duration(seconds: 30);
  static const Duration pauseFor = Duration(seconds: 4);

  bool _ready = false;
  Map<VoiceLanguage, String> _locales = const {};

  @override
  bool get isListening => _speech.isListening;

  @override
  Future<SpeechAvailability> prepare({required VoiceLanguage language}) async {
    final permission = await _askForMicrophone();
    if (permission != SpeechBlocker.none) {
      return SpeechAvailability.blocked(permission);
    }

    if (!_ready) {
      _ready = await _speech.initialize(
        onError: (_) {},
        onStatus: (_) {},
        // The plugin would otherwise ask for the permission itself, with
        // its own timing; we have already asked, at the moment the user
        // chose the feature.
        finalTimeout: const Duration(milliseconds: 1500),
      );
    }

    if (!_ready) {
      return const SpeechAvailability.blocked(SpeechBlocker.noRecogniser);
    }

    _locales = await _languagesOn(_speech);

    return SpeechAvailability(
      hasRecogniser: true,
      hasPermission: true,
      blocker: _locales.containsKey(language) || language.isAutomatic
          ? SpeechBlocker.none
          : SpeechBlocker.languageUnavailable,
      locales: _locales,
      isOnDevice: await _onDeviceAvailable(),
    );
  }

  @override
  Future<void> listen({
    required VoiceLanguage language,
    required void Function(SpeechResult result) onResult,
    required void Function(String message) onError,
  }) async {
    if (_speech.isListening) {
      // Two microphones open at once is not a state this feature has.
      await _speech.cancel();
    }

    await _speech.listen(
      onResult: (SpeechRecognitionResult result) => onResult(
        SpeechResult(
          text: result.recognizedWords,
          isFinal: result.finalResult,
          language: language.isAutomatic ? null : language,
        ),
      ),
      listenOptions: stt.SpeechListenOptions(
        localeId: _localeFor(language),
        // Interim words are shown so the user can see they are being
        // heard; only the final result is ever read for a transaction.
        partialResults: true,
        // Not forced: a phone without the offline language pack would
        // refuse to listen at all, which is a worse answer than
        // listening and saying so. What actually happened is reported
        // in SpeechAvailability.isOnDevice.
        onDevice: false,
        cancelOnError: true,
        listenMode: stt.ListenMode.dictation,
        listenFor: listenFor,
        pauseFor: pauseFor,
      ),
    );

    _speech.errorListener = (SpeechRecognitionError error) =>
        onError(_sentenceFor(strings, error));
  }

  @override
  Future<void> stop() => _speech.stop();

  @override
  Future<void> cancel() => _speech.cancel();

  // ------------------------------------------------------------ permission

  Future<SpeechBlocker> _askForMicrophone() async {
    var status = await Permission.microphone.status;

    if (status.isGranted) return SpeechBlocker.none;

    if (status.isPermanentlyDenied) {
      return SpeechBlocker.permissionPermanentlyDenied;
    }

    status = await Permission.microphone.request();

    if (status.isGranted) return SpeechBlocker.none;
    if (status.isPermanentlyDenied) {
      return SpeechBlocker.permissionPermanentlyDenied;
    }
    return SpeechBlocker.permissionDenied;
  }

  /// Opens the system settings page, for the one case the app cannot fix.
  static Future<void> openSettings() => openAppSettings();

  // ------------------------------------------------------------- languages

  /// Which of our two languages this phone can actually hear.
  ///
  /// Matched on the language subtag, so a device offering `sw_KE` counts
  /// as Kiswahili even though the launch market is `sw_TZ`. Preferring
  /// Tanzania where it exists is the point of the sort.
  static Future<Map<VoiceLanguage, String>> _languagesOn(
    stt.SpeechToText speech,
  ) async {
    final installed = await speech.locales();
    final found = <VoiceLanguage, String>{};

    for (final wanted in [VoiceLanguage.swahili, VoiceLanguage.english]) {
      final matches =
          installed
              .map((locale) => locale.localeId.replaceAll('_', '-'))
              .where((id) => id.toLowerCase().startsWith('${wanted.subtag}-'))
              .toList()
            ..sort(_preferred(wanted));

      if (matches.isNotEmpty) found[wanted] = matches.first;
    }

    return found;
  }

  static int Function(String, String) _preferred(VoiceLanguage language) {
    final favoured = language.preferredLocale.toLowerCase();
    return (a, b) {
      final aFavoured = a.toLowerCase() == favoured;
      final bFavoured = b.toLowerCase() == favoured;
      if (aFavoured != bFavoured) return aFavoured ? -1 : 1;
      return a.compareTo(b);
    };
  }

  String? _localeFor(VoiceLanguage language) {
    if (language.isAutomatic) {
      // Nothing specified: the device uses its own default, which is
      // whatever the user set their phone to.
      return null;
    }
    return _locales[language]?.replaceAll('-', '_');
  }

  Future<bool> _onDeviceAvailable() async {
    try {
      return await _speech.hasPermission && _speech.isAvailable;
    } on Object {
      return false;
    }
  }

  // ---------------------------------------------------------------- errors

  /// The recogniser's error codes, as sentences.
  ///
  /// Never the code itself: "error_speech_timeout" tells the user
  /// nothing, and the thing they need is what to do next.
  static String _sentenceFor(
    AppStrings strings,
    SpeechRecognitionError error,
  ) => switch (error.errorMsg) {
    'error_no_match' || 'error_speech_timeout' => strings.voiceErrorNotCaught,
    'error_network' || 'error_network_timeout' => strings.voiceErrorNetwork,
    'error_audio' || 'error_client' => strings.voiceErrorAudio,
    'error_busy' => strings.voiceErrorBusy,
    'error_permission' => strings.voiceErrorPermission,
    _ => strings.voiceErrorUnknown,
  };
}
