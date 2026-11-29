import 'voice_language.dart';

/// Why speech is not available, when it is not.
///
/// Each case is a different sentence to the user and a different thing
/// for them to do about it, which is why they are not one boolean.
enum SpeechBlocker {
  /// The user has not been asked yet.
  none,

  /// Asked, and said no. Asking again is allowed.
  permissionDenied,

  /// Said no and asked not to be asked again. Only Settings can undo it,
  /// so the screen offers that rather than a button that does nothing.
  permissionPermanentlyDenied,

  /// The device has no speech recogniser at all. Nothing the user does
  /// in this app will change that.
  noRecogniser,

  /// There is a recogniser, but not for the language the user picked.
  languageUnavailable,
}

/// What the device can actually do, asked rather than assumed.
///
/// ## Why the languages are a set and not a constant
///
/// A package supporting many languages says nothing about whether *this
/// phone* has the one the user speaks installed. Kiswahili in particular
/// is present on some Android builds and absent on others, and claiming
/// it without checking would mean a user in Dar es Salaam pressing the
/// microphone and getting English words back for Kiswahili speech.
class SpeechAvailability {
  const SpeechAvailability({
    required this.hasRecogniser,
    required this.hasPermission,
    this.blocker = SpeechBlocker.none,
    this.locales = const {},
    this.isOnDevice = false,
  });

  const SpeechAvailability.blocked(this.blocker)
    : hasRecogniser = false,
      hasPermission = false,
      locales = const {},
      isOnDevice = false;

  final bool hasRecogniser;
  final bool hasPermission;
  final SpeechBlocker blocker;

  /// The locale the device offers for each language it can actually
  /// recognise — "sw-TZ", "en-US" and so on. A language missing from
  /// this map is one this phone cannot hear.
  final Map<VoiceLanguage, String> locales;

  /// Whether recognition runs without a network. Reported rather than
  /// promised: most Android devices send audio to Google unless the
  /// offline language pack is installed, and the user is entitled to
  /// know which of those is happening.
  final bool isOnDevice;

  bool get isUsable => hasRecogniser && hasPermission;

  bool supports(VoiceLanguage language) =>
      language == VoiceLanguage.automatic || locales.containsKey(language);

  /// The languages this phone can hear, for the picker.
  Set<VoiceLanguage> get available => locales.keys.toSet();
}

/// One thing the recogniser said while listening.
class SpeechResult {
  const SpeechResult({
    required this.text,
    required this.isFinal,
    this.language,
  });

  final String text;

  /// True for the last result of a turn. Everything before it is a guess
  /// the recogniser is still revising, shown so the user can see it is
  /// hearing them, and never treated as the answer.
  final bool isFinal;

  /// Which language the recogniser used, when it reports one.
  final VoiceLanguage? language;
}

/// Turning what the microphone hears into words.
///
/// Separate from [VoiceRepository] because the two halves of this
/// feature run in different places: hearing happens on the device, and
/// reading what was heard happens on the server. Keeping them apart is
/// what lets the user correct a misheard word *before* anything is
/// worked out from it.
abstract interface class SpeechService {
  /// Asks the device what it can do, requesting permission if needed.
  ///
  /// Called when the user taps the microphone, never at launch: a
  /// permission prompt before anyone has asked for the feature is how
  /// people learn to tap Deny by reflex.
  Future<SpeechAvailability> prepare({required VoiceLanguage language});

  /// Opens the microphone. Results arrive on [onResult] as they come.
  Future<void> listen({
    required VoiceLanguage language,
    required void Function(SpeechResult result) onResult,
    required void Function(String message) onError,
  });

  /// Closes it and keeps what was heard.
  Future<void> stop();

  /// Closes it and throws away what was heard.
  ///
  /// What leaving the screen does. A microphone that keeps listening
  /// after the user has walked away is the single worst thing this
  /// feature could do.
  Future<void> cancel();

  bool get isListening;
}
