import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/money/money.dart';
import '../../../../core/storage/key_value_store.dart';
import '../../data/session_store.dart';
import '../../../../core/l10n/app_language.dart';
import '../../../../core/geo/country.dart';
import '../../domain/profile_validator.dart';
import '../../domain/user_profile.dart';
import 'auth_providers.dart';

/// The onboarding draft plus whether the user has finished.
///
/// [draft] is null until sign-in produces an identity to seed it from, which
/// is also what the router uses to keep someone out of the profile screens
/// before they have signed in.
class OnboardingState {
  const OnboardingState({this.draft, this.completed = false});

  final UserProfile? draft;

  /// Set once the user taps through the completion screen. The router sends
  /// them to the app from then on instead of back into onboarding.
  final bool completed;

  bool get hasDraft => draft != null;

  /// Whether the profile step has everything it needs to advance.
  bool get canContinueFromProfile {
    final current = draft;
    if (current == null) return false;
    return ProfileValidator.canSubmitProfile(
      name: current.name,
      phone: current.phone,
    );
  }

  OnboardingState copyWith({UserProfile? draft, bool? completed}) =>
      OnboardingState(
        draft: draft ?? this.draft,
        completed: completed ?? this.completed,
      );

  @override
  bool operator ==(Object other) =>
      other is OnboardingState &&
      other.draft == draft &&
      other.completed == completed;

  @override
  int get hashCode => Object.hash(draft, completed);
}

/// Holds the answers as the user moves through onboarding.
///
/// Every mutation replaces the whole draft rather than editing fields in
/// place, so going back a screen cannot leave a half-applied change behind,
/// and each transition is a value a test can assert on.
class OnboardingController extends Notifier<OnboardingState> {
  SessionStore get _session => SessionStore(ref.read(keyValueStoreProvider));

  @override
  OnboardingState build() {
    // Seeding from auth rather than having the welcome screen push the user
    // across keeps the dependency pointing one way: onboarding knows about
    // auth, auth knows nothing about onboarding.
    //
    // This re-runs only when the auth state actually changes value, which is
    // why AuthState implements ==. Without it, an identical rebuild would
    // discard a half-filled draft.
    final auth = ref.watch(authControllerProvider);

    if (auth is AuthAuthenticated) {
      // A stored profile wins over a freshly seeded one: it holds the
      // answers the user actually gave, where seeding from the identity
      // would quietly undo every edit on relaunch.
      return OnboardingState(
        draft: _session.readProfile() ?? UserProfile.fromAuthUser(auth.user),
        completed: _session.readCompleted(),
      );
    }
    return const OnboardingState();
  }

  void updateName(String value) => _edit((draft) => draft.copyWith(name: value));

  /// Empty input clears the field rather than storing `''`, so "skipped" has
  /// one representation instead of two.
  void updatePhone(String value) => _edit(
    (draft) => value.trim().isEmpty
        ? draft.copyWith(clearPhone: true)
        : draft.copyWith(phone: value),
  );

  /// Explicit skip, for the button that says so.
  void clearPhone() => _edit((draft) => draft.copyWith(clearPhone: true));

  /// Choosing a country also moves the currency to that country's own.
  ///
  /// It is the answer the user almost always wants, and leaving TZS selected
  /// after someone picks Germany is a quiet way to get the wrong currency
  /// into an account. The currency field stays editable underneath, so the
  /// minority case is one tap away rather than impossible.
  void updateCountry(Country value) => _edit(
    (draft) => draft.copyWith(country: value, currency: value.currency),
  );

  /// Set what consolidated figures are stated in, or clear it.
  ///
  /// Release 2 Phase L, §6. Null is *each currency on its own* and is the
  /// way back, which is why this takes a nullable rather than offering
  /// only a setter.
  void updateReportingCurrency(String? code) => _edit(
    (draft) => draft.copyWith(
      reportingCurrency: code,
      clearReportingCurrency: code == null,
    ),
  );

  void updateCurrency(Currency value) =>
      _edit((draft) => draft.copyWith(currency: value));

  void updateLanguage(AppLanguage value) =>
      _edit((draft) => draft.copyWith(language: value));

  /// Marks onboarding finished. Refuses while the draft is incomplete so the
  /// router cannot be pushed past a form that has not been filled in.
  void complete() {
    if (!state.canContinueFromProfile) return;
    state = state.copyWith(completed: true);

    // Written together: a device that remembers the profile but not that
    // setup finished would send the user back through it every launch.
    final draft = state.draft;
    if (draft != null) _session.writeProfile(draft);
    _session.writeCompleted(true);
  }

  /// Drops everything. Used when a user signs out or cancels the flow.
  void reset() {
    state = const OnboardingState();
    _session.clear();
  }

  void _edit(UserProfile Function(UserProfile draft) change) {
    final current = state.draft;
    if (current == null) return;

    final next = change(current);
    state = state.copyWith(draft: next);

    // Edits made after setup — from Settings, later — persist as they
    // happen. During setup nothing is stored until complete(), so an
    // abandoned run leaves nothing behind.
    if (state.completed) _session.writeProfile(next);
  }
}

final onboardingControllerProvider =
    NotifierProvider<OnboardingController, OnboardingState>(
      OnboardingController.new,
    );
