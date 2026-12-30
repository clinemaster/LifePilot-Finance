import 'package:flutter/services.dart';

import '../domain/voice_language_support.dart';

/// What the platform said about itself.
class DeviceSpeechCapability {
  const DeviceSpeechCapability({
    required this.isOnDevice,
    required this.platformVersion,
    required this.support,
  });

  /// Nothing is available, and no version is known — a platform with no
  /// channel behind it at all.
  const DeviceSpeechCapability.none()
    : isOnDevice = false,
      platformVersion = 0,
      support = const LanguageSupport.unknown();

  /// Whether the platform handed back a recogniser that provably does
  /// not use the network.
  final bool isOnDevice;

  /// The Android SDK level, or 0 where nothing answered.
  final int platformVersion;

  final LanguageSupport support;
}

/// Asks the platform what it can do, through this app's own native code.
///
/// ## Why this is not the plugin's job
///
/// `speech_to_text` reports whether listening *worked*. The question here
/// is different and has to be answerable **before** anybody speaks: is
/// recognition on this phone genuinely local, and which language packs
/// are installed. The plugin's `locales()` returns on-device languages on
/// Android 13 and the cloud catalogue below it, with nothing to say which
/// of the two you were handed — and those have opposite meanings for a
/// promise about privacy.
///
/// `MainActivity.kt` answers both from the platform APIs directly. This
/// is the Dart half, and it is a plain class rather than a provider-built
/// seam on purpose: it is reached only from [OnDeviceRecognizer], which
/// *is* a seam, so a widget test replaces the recognizer and never gets
/// near a channel.
class SpeechCapabilityChannel {
  const SpeechCapabilityChannel({
    this.channel = const MethodChannel(
      'com.lifepilot.lifepilot_finance/speech_capability',
    ),
  });

  /// Named rather than private because a const default cannot be given
  /// to an underscored parameter, and a test needs to pass its own.
  final MethodChannel channel;

  /// The Android release that introduced `createOnDeviceSpeechRecognizer`.
  ///
  /// Below it there is no way to require local recognition, only to ask
  /// politely through `EXTRA_PREFER_OFFLINE` and be ignored. Named here
  /// so the one place that decides *too old* and the one place that says
  /// so to the user read the same number.
  static const int onDeviceFrom = 31;

  Future<DeviceSpeechCapability> probe() async {
    try {
      final reported = await channel.invokeMapMethod<String, Object?>('probe');
      if (reported == null) return const DeviceSpeechCapability.none();

      return DeviceSpeechCapability(
        isOnDevice: reported['onDevice'] == true,
        platformVersion: switch (reported['platformVersion']) {
          final int version => version,
          _ => 0,
        },
        support: _supportFrom(
          enumerable: reported['enumerable'] == true,
          tags: switch (reported['languages']) {
            final List<Object?> list => list.whereType<String>().toList(),
            _ => const <String>[],
          },
        ),
      );
    } on Object {
      // A platform with no such channel — iOS today, or a desktop review
      // build. Nothing is available, which is the honest answer and one
      // the caller already has a sentence for.
      return const DeviceSpeechCapability.none();
    }
  }

  /// Turns the platform's locale tags into this product's languages.
  ///
  /// Matched on the subtag, so a phone offering `sw_KE` counts as
  /// Kiswahili even though the launch market is `sw_TZ` — being heard in
  /// the wrong dialect beats not being heard, which is the rule
  /// `DeviceSpeechService._languagesOn` already follows.
  static LanguageSupport _supportFrom({
    required bool enumerable,
    required List<String> tags,
  }) {
    if (!enumerable) return const LanguageSupport.unknown();

    return LanguageSupport({
      for (final tag in tags) ?VoiceLanguage.fromSubtag(tag),
    });
  }
}
