import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/storage/key_value_store.dart';
import '../../../../core/time/clock.dart';
import '../../data/settings_store.dart';
import '../../domain/app_timezone.dart';
import '../../domain/subscription.dart';

final settingsStoreProvider = Provider<SettingsStore>(
  (ref) => SettingsStore(ref.watch(keyValueStoreProvider)),
);

/// Which timezone the user's day runs on.
class TimezoneController extends Notifier<AppTimezone> {
  @override
  AppTimezone build() => ref.watch(settingsStoreProvider).readTimezone();

  void select(AppTimezone zone) {
    state = zone;
    ref.read(settingsStoreProvider).writeTimezone(zone);
  }
}

final timezoneProvider = NotifierProvider<TimezoneController, AppTimezone>(
  TimezoneController.new,
);

/// Whether a clear recording saves itself, with a few seconds to undo.
///
/// Release 2 Phase G, and the only thing in the app that may shorten the
/// review. It is deliberately narrow: it does not decide *whether* an
/// extraction is clear enough -- the server says that, and
/// `VoiceExtraction.isConfident` carries the answer -- it only says
/// whether the user has agreed to act on it without being stopped.
class TrustedVoiceSaveController extends Notifier<bool> {
  @override
  bool build() => ref.watch(settingsStoreProvider).readTrustedVoiceSave();

  void set(bool enabled) {
    state = enabled;
    ref.read(settingsStoreProvider).writeTrustedVoiceSave(enabled);
  }
}

final trustedVoiceSaveProvider =
    NotifierProvider<TrustedVoiceSaveController, bool>(
      TrustedVoiceSaveController.new,
    );

/// The plan the app is pretending the account is on.
///
/// ## No billing, and no entitlement
///
/// Nothing is charged, nothing is verified, and no feature anywhere
/// reads this to decide what the user may do. It exists so the premium
/// presentation can be reviewed on a device, and every screen that shows
/// it says as much. Phase 20 replaces it with a real store integration.
class SubscriptionController extends Notifier<Subscription> {
  @override
  Subscription build() => ref.watch(settingsStoreProvider).readSubscription();

  /// Switches the mock plan to premium.
  void upgrade() {
    final now = ref.read(clockProvider)();

    state = Subscription(
      plan: Plan.premium,
      // A month out, so the renewal line has something to show. It is a
      // date on a mock, not a commitment.
      renewsOn: DateTime(now.year, now.month + 1, now.day),
      isMockUpgrade: true,
    );
    ref.read(settingsStoreProvider).writeSubscription(state);
  }

  void cancel() {
    state = Subscription.free;
    ref.read(settingsStoreProvider).writeSubscription(state);
  }
}

final subscriptionProvider =
    NotifierProvider<SubscriptionController, Subscription>(
      SubscriptionController.new,
    );
