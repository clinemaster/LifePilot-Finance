import 'voice_language.dart';

export 'voice_language.dart';

/// Whether this phone has a language installed for offline recognition.
///
/// **Three answers, not two**, and the third is the point of the type.
/// Android only enumerates on-device language packs from **API 33**, and
/// only once microphone permission has been granted. On API 31 and 32
/// there is a genuine on-device recogniser and no way to ask it what it
/// knows — so the truthful answer there is *nobody can say until you try*.
///
/// A boolean would have to pick one of the two lies: `false` tells
/// somebody with a working Kiswahili pack that their language is
/// unsupported, and `true` promises a pack that may not be installed.
/// §6 of the directive asks for limitations documented honestly, and
/// this is what that looks like in a type.
enum LanguageAnswer {
  /// The platform listed this language among its on-device packs.
  installed,

  /// The platform listed its on-device packs and this was not one.
  absent,

  /// The platform will not say. Offer it and find out.
  unknown;

  /// Whether it is worth letting somebody try.
  ///
  /// [unknown] counts: refusing on an answer nobody has would make this
  /// feature unavailable on every Android 12 phone that can in fact run
  /// it. What must not happen is *claiming* it works, which is
  /// [isConfirmed]'s job.
  bool get isWorthOffering => this != LanguageAnswer.absent;

  /// Whether the product may state that this language works offline.
  ///
  /// Only [installed]. Nothing else, ever — this getter exists so that
  /// the claim has one source and cannot drift into an `!= absent`
  /// somewhere.
  bool get isConfirmed => this == LanguageAnswer.installed;
}

/// Which of this product's languages a device can hear without a network.
///
/// Built from what the platform reported, never from what an engine is
/// documented to support. The distinction is the whole reason this class
/// exists: Google's recogniser supports Kiswahili in general, and whether
/// *this phone* has the pack installed is a different question with a
/// different answer on every handset.
class LanguageSupport {
  const LanguageSupport(this.installed) : isEnumerable = true;

  /// The platform would not list its packs — Android 12, or permission
  /// not yet granted. Every language comes back [LanguageAnswer.unknown].
  const LanguageSupport.unknown() : installed = const {}, isEnumerable = false;

  /// The languages the platform named. Meaningless unless
  /// [isEnumerable]; a caller should go through [answerFor] rather than
  /// reading it, which is why nothing outside this class does.
  final Set<VoiceLanguage> installed;

  /// Whether the platform answered the question at all.
  final bool isEnumerable;

  LanguageAnswer answerFor(VoiceLanguage language) {
    if (!isEnumerable) return LanguageAnswer.unknown;

    // Automatic is not a language the platform can be asked about. It is
    // offered whenever anything at all is installed, because the device
    // then falls back to its own default locale — which is what the user
    // set their phone to, and the best guess available without inventing
    // detection the engine does not do.
    if (language.isAutomatic) {
      return installed.isEmpty ? LanguageAnswer.absent : LanguageAnswer.installed;
    }

    return installed.contains(language)
        ? LanguageAnswer.installed
        : LanguageAnswer.absent;
  }

  /// What a screen may offer in a picker.
  ///
  /// Everything not known to be absent, which on a device that will not
  /// enumerate is all of them.
  Set<VoiceLanguage> get offerable => {
    for (final language in VoiceLanguage.values)
      if (answerFor(language).isWorthOffering) language,
  };

  /// What the product may claim works offline. Empty where the platform
  /// would not say, which is the honest answer rather than a cautious
  /// one.
  ///
  /// [VoiceLanguage.automatic] is deliberately not in it. It is a
  /// setting, not a language — nothing can be installed for it, and a
  /// sentence claiming *Automatic works offline* says nothing anybody
  /// can act on. [offerable] still includes it, because it is a thing a
  /// picker offers.
  Set<VoiceLanguage> get confirmed => {
    for (final language in VoiceLanguage.values)
      if (!language.isAutomatic && answerFor(language).isConfirmed) language,
  };
}
