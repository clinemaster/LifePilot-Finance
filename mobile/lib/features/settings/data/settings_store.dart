import '../../../core/storage/key_value_store.dart';
import '../domain/app_timezone.dart';
import '../../voice/domain/voice_language.dart';
import '../domain/subscription.dart';

/// The settings that are the user's own choices.
///
/// Name, country, currency and language already travel with the profile
/// from setup, and the theme has its own key from Phase 02. Notification
/// choices moved to the server in Phase 19, so what is kept here is the
/// rest: which timezone the user's day runs on, and — for review only —
/// which plan the app is pretending the account is on.
class SettingsStore {
  const SettingsStore(this._store);

  final KeyValueStore _store;

  static const String _timezoneKey = 'settings.timezone';
  static const String _planKey = 'settings.plan';
  static const String _trustedSaveKey = 'settings.trustedVoiceSave';
  static const String _voiceLanguageKey = 'settings.voiceLanguage';

  AppTimezone readTimezone() =>
      AppTimezone.fromId(_store.getString(_timezoneKey));

  Future<void> writeTimezone(AppTimezone zone) =>
      _store.setString(_timezoneKey, zone.id);

  /// The mock plan.
  ///
  /// Stored so the premium presentation survives a relaunch during
  /// review. It is not an entitlement and nothing reads it to unlock
  /// anything.
  Subscription readSubscription() {
    final raw = _store.getString(_planKey);
    if (raw != 'premium') return Subscription.free;

    return const Subscription(plan: Plan.premium, isMockUpgrade: true);
  }

  Future<void> writeSubscription(Subscription subscription) =>
      _store.setString(_planKey, subscription.plan.name);

  /// Whether a clear recording may be saved without stopping to confirm.
  ///
  /// Release 2 Phase G, and **off unless somebody turned it on**. The
  /// default is the product's standing promise -- nothing is saved
  /// without the user confirming it -- and the directive asks for the
  /// faster path only *"where the user has enabled an appropriate trusted
  /// recording workflow"*. A missing key is therefore false rather than
  /// unset, which is also what every install that predates this reads as.
  ///
  /// `KeyValueStore` rather than `CredentialStore`: it is a preference,
  /// not a secret. What it governs is sensitive, which is why the undo is
  /// part of the feature rather than a nicety.
  /// Stored as a word rather than a flag because `KeyValueStore` holds
  /// strings and nothing else -- which is deliberate: it has no
  /// "secure" option either, so nothing in the app can put a credential
  /// in the wrong place by picking the wrong setter.
  bool readTrustedVoiceSave() => _store.getString(_trustedSaveKey) == 'on';

  Future<void> writeTrustedVoiceSave(bool enabled) =>
      _store.setString(_trustedSaveKey, enabled ? 'on' : 'off');

  /// Which language dictation listens for.
  ///
  /// Phase 2 of the shared speech engine, §4's *application-level preferred
  /// voice language*. **Automatic unless somebody chose otherwise**, which
  /// is `languages.DEFAULT`'s reasoning on the server reaching the app:
  /// defaulting to English would make the common Kiswahili case the one
  /// that needs configuring, and this product is built for a market where
  /// that is the wrong way round.
  ///
  /// Stored as the enum's own name, so an unreadable value falls back to
  /// automatic rather than to a guess — a stored language this build does
  /// not have is a build that was downgraded, and detection is the safe
  /// answer to it.
  VoiceLanguage readVoiceLanguage() {
    final stored = _store.getString(_voiceLanguageKey);
    for (final one in VoiceLanguage.values) {
      if (one.name == stored) return one;
    }
    return VoiceLanguage.automatic;
  }

  Future<void> writeVoiceLanguage(VoiceLanguage language) =>
      _store.setString(_voiceLanguageKey, language.name);

  Future<void> clear() async {
    await _store.remove(_timezoneKey);
    await _store.remove(_planKey);
    await _store.remove(_trustedSaveKey);
    await _store.remove(_voiceLanguageKey);
  }
}
