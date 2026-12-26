import '../../../core/l10n/strings.dart';
/// Which language the user intends to speak.
///
/// ## Why this is a choice and not a guess
///
/// Detection will exist later; this phase has no speech service at all,
/// so offering "Automatic" alone would be a promise the app cannot keep.
/// A user in Dar es Salaam switching between Kiswahili and English
/// mid-sentence is the normal case, which is exactly why the examples
/// shown have to match what they are about to say.
enum VoiceLanguage {
  automatic,
  swahili,
  english;

  /// The name of the language.
  ///
  /// "Kiswahili" and "English" are written in themselves, which is how a
  /// speaker finds their own language in a list they cannot otherwise
  /// read. Only "Automatic" is translated, because it is a word about
  /// the app rather than the name of a language.
  String label(AppStrings strings) => switch (this) {
    VoiceLanguage.automatic => strings.voiceLangAutomatic,
    VoiceLanguage.swahili => 'Kiswahili',
    VoiceLanguage.english => 'English',
  };

  /// The short note under the picker.
  String hint(AppStrings strings) => switch (this) {
    VoiceLanguage.automatic => strings.voiceLangHintAutomatic,
    // Left in Kiswahili in both languages: it is an instruction about
    // what to say, and saying it in the language being asked for is the
    // instruction.
    VoiceLanguage.swahili => 'Sema kwa Kiswahili — kama unavyozungumza.',
    VoiceLanguage.english => strings.voiceLangHintEnglish,
  };

  /// What to say, shown before the user speaks.
  ///
  /// Real sentences rather than a grammar: people copy the example they
  /// are shown, and "Nimetumia elfu kumi kwa chakula" teaches the shape
  /// of a useful utterance better than any instruction could.
  List<String> get examples => switch (this) {
    VoiceLanguage.swahili => const [
      'Nimetumia shilingi elfu kumi kwa chakula.',
      'Nimelipa elfu tano ya nauli.',
      'Nimepokea mshahara wa milioni moja.',
    ],
    VoiceLanguage.english => const [
      'I spent ten thousand shillings on food.',
      'I paid five thousand for transport.',
      'I received one million shillings as salary.',
    ],
    // One of each, because that is what "either is fine" looks like.
    VoiceLanguage.automatic => const [
      'Nimetumia shilingi elfu kumi kwa chakula.',
      'I paid twenty thousand for electricity today.',
      'Nimenunua groceries kwa elfu arobaini na tano.',
    ],
  };

  /// The same, for a sentence about a spending limit.
  ///
  /// Each one shows a different thing the reader can place: a category,
  /// a month, and a budget that covers everything. People copy the
  /// example they are shown, so the set is what teaches the shape.
  List<String> get budgetExamples => switch (this) {
    VoiceLanguage.swahili => const [
      'Bajeti ya chakula laki tatu kwa mwezi.',
      'Weka bajeti ya elfu hamsini kwa usafiri.',
      'Bajeti ya jumla ya milioni mbili kwa mwezi.',
    ],
    VoiceLanguage.english => const [
      'My monthly food budget is 300,000.',
      'Set a budget of 150,000 for transport each month.',
      'My total monthly budget is 2 million.',
    ],
    VoiceLanguage.automatic => const [
      'Bajeti ya chakula laki tatu kwa mwezi.',
      'Set a budget of 150,000 for transport each month.',
      'Bajeti ya jumla ya milioni mbili mwezi huu.',
    ],
  };

  /// And for a sentence about something being saved for.
  ///
  /// Two of the three name a deadline, because a duration is the part
  /// people do not think to say and the part the reader is best at.
  List<String> get goalExamples => switch (this) {
    VoiceLanguage.swahili => const [
      'Nataka kuweka akiba milioni mbili kwa ajili ya gari '
          'ndani ya mwaka mmoja.',
      'Lengo la laki tano kwa ajili ya ada ya shule.',
      'Nataka kujiwekea milioni tano kwa kiwanja kwa miaka miwili.',
    ],
    VoiceLanguage.english => const [
      'Save two million for a car within 12 months.',
      'I want to save 500,000 for an emergency fund.',
      'Save 5 million for a plot of land within two years.',
    ],
    VoiceLanguage.automatic => const [
      'Save two million for a car within 12 months.',
      'Lengo la laki tano kwa ajili ya ada ya shule.',
      'Nataka kuweka akiba milioni moja kwa harusi kwa miezi sita.',
    ],
  };

  /// What the status line says while the microphone is open.
  String listening(AppStrings strings) => switch (this) {
    // Spoken back in the language the microphone is listening for, not
    // the language the interface is in: it is feedback about the
    // recogniser.
    VoiceLanguage.swahili => 'Ninasikiliza…',
    _ => strings.voiceListening,
  };

  bool get isAutomatic => this == VoiceLanguage.automatic;

  /// The BCP-47 language subtag, which is how a recogniser names what it
  /// can hear and what the extraction API expects.
  String get subtag => switch (this) {
    VoiceLanguage.swahili => 'sw',
    VoiceLanguage.english => 'en',
    VoiceLanguage.automatic => '',
  };

  /// What the **shared speech engine** calls this language.
  ///
  /// Phase 2. Not [subtag], and the difference is the whole reason this
  /// exists: the server's vocabulary has four values where a recogniser's
  /// has two, and *automatic* is `unknown` there rather than an empty
  /// string — which is how a provider is told to **detect** rather than
  /// being told nothing and left to assume. `mixed` is the server's fourth
  /// and this app never sends it: choosing "both languages" from a list is
  /// a claim about a whole session, where detection per segment is what
  /// somebody switching mid-sentence actually needs.
  String get speechHint => switch (this) {
    VoiceLanguage.swahili => 'sw',
    VoiceLanguage.english => 'en',
    VoiceLanguage.automatic => 'unknown',
  };

  /// The locale to ask the device for first.
  ///
  /// Tanzania for Kiswahili, because that is the launch market and
  /// `sw-KE` renders different money words. A device that only has the
  /// other one is still used — being heard in the wrong dialect beats
  /// not being heard.
  String get preferredLocale => switch (this) {
    VoiceLanguage.swahili => 'sw-TZ',
    VoiceLanguage.english => 'en-US',
    VoiceLanguage.automatic => '',
  };

  /// Read back from what a recogniser or the server reports.
  static VoiceLanguage? fromSubtag(String? value) {
    final code = (value ?? '').toLowerCase().split(RegExp('[-_]')).first;
    return switch (code) {
      'sw' => VoiceLanguage.swahili,
      'en' => VoiceLanguage.english,
      _ => null,
    };
  }
}
