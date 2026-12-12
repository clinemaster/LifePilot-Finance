import 'package:google_sign_in/google_sign_in.dart';

import '../../../core/platform/diagnostics.dart';
import '../../../core/storage/credential_store.dart';
import '../../../core/l10n/date_labels.dart';
import '../../../core/l10n/strings.dart';
import '../domain/auth_repository.dart';
import '../domain/auth_result.dart';
import '../domain/session_restore.dart';
import 'credential_vault.dart';
import 'google_sign_in_client.dart';

/// Signs in with Google, for real.
///
/// ## What this class is actually for
///
/// Not the sign-in itself — the plugin does that in four lines. This exists
/// to turn everything the SDK can do to you into the three outcomes the
/// welcome screen knows how to render, and to put the credential somewhere
/// defensible on the way through. Those are the two jobs, and both of them
/// are decisions rather than plumbing:
///
/// * **A cancellation is not a failure.** Google reports a dismissed sheet as
///   an exception with a code, alongside genuine errors. Showing a user who
///   changed their mind the same red banner as a network failure tells them
///   they broke something. So `canceled` becomes [AuthCancelled], which the
///   screen renders as a calm note, and everything else becomes
///   [AuthFailed] with a sentence that says what to try.
/// * **No SDK language reaches the screen.** A provider description naming a
///   client id or an activity is for a log, not for someone standing in a
///   shop trying to record what they just spent.
///
/// ## What it does not do
///
/// Verify the token. An ID token is a signed claim and this app is in no
/// position to check a signature or an audience — that belongs to the
/// backend that will accept it, which does not exist yet. The app's job is
/// to obtain the thing and keep it safe; believing it is the server's.
class GoogleAuthRepository implements AuthRepository {
  GoogleAuthRepository({
    required this.client,
    required this.vault,
    AppStrings? strings,
  }) : strings = strings ?? DateLabels.fallback.strings;

  final GoogleSignInClient client;
  final CredentialVault vault;

  /// The words its failure sentences are written in.
  ///
  /// A sign-in failure is the first thing a new user may ever read from
  /// this app, so it is read in the language their phone is set to.
  /// Optional so a unit test can build the repository without wiring up
  /// localisation; the provider passes the user's own.
  final AppStrings strings;

  @override
  Future<AuthResult> signInWithGoogle() async {
    try {
      // Before anything else, including the capability check: the plugin's
      // contract is that initialization completes before any other call,
      // and a configuration problem surfaces here as an exception the
      // mapping below already knows how to phrase.
      await client.initialize();

      if (!client.canPrompt) {
        return AuthFailed(strings.authUnsupportedPlatform);
      }

      final session = await client.authenticate();
      await vault.writeIdToken(session.idToken);
      return AuthSuccess(session.user);
    } on GoogleSignInException catch (exception) {
      return _resultFor(exception);
    } on CredentialStoreFailure catch (failure) {
      noteFailure('keeping the credential after signing in', failure);

      // Google now considers this device signed in and this app cannot keep
      // the credential it was issued. Reporting success would leave the two
      // sides disagreeing, and the disagreement would surface later as calls
      // that cannot be made. Undo the provider's side and ask for a retry.
      await _signOutQuietly();

      return AuthFailed(
        strings.authKeystoreFailure,
      );
    } on Object catch (error, stack) {
      // A platform exception, a missing plugin, anything unforeseen. The
      // user gets one sentence; the detail goes to the log.
      noteFailure('signing in', error, stack);
      return AuthFailed(strings.authGenericFailure);
    }
  }

  @override
  Future<SessionRestore> restoreSession() async {
    try {
      final session = await client.restore();
      if (session == null) return SessionRestore.needsUser;

      await vault.writeIdToken(session.idToken);
      return SessionRestore.refreshed;
    } on Object catch (error) {
      noteFailure('refreshing the session', error);
      return SessionRestore.unavailable;
    }
  }

  /// Ends the session on both sides.
  ///
  /// Neither half is allowed to prevent the other. A user who taps sign out
  /// has to end up signed out even if the provider call throws and even if
  /// the keystore refuses, because the alternative is someone stuck in an
  /// account they are trying to leave — on a shared phone, with their own
  /// figures on screen.
  @override
  Future<void> signOut() async {
    await _signOutQuietly();

    try {
      await vault.clear();
    } on Object catch (error) {
      noteFailure('clearing the stored credential', error);
    }
  }

  Future<void> _signOutQuietly() async {
    try {
      await client.signOut();
    } on Object catch (error) {
      noteFailure('signing out with the provider', error);
    }
  }

  /// Turns one SDK failure into one thing a person can read.
  ///
  /// The switch has a default arm on purpose: the plugin documents that new
  /// codes are not a breaking change, so an exhaustive match here would turn
  /// a routine dependency bump into a compile error, and — worse — would
  /// invite handling a future code by guessing.
  AuthResult _resultFor(GoogleSignInException exception) {
    noteFailure('signing in with Google', exception);

    // A phone with no Google account at all reaches us as `unknownError`
    // carrying "No credential available" — the platform has no code for it,
    // and the generic message below would tell someone whose connection is
    // fine to go and check their connection. Matching an SDK string is a
    // heuristic and is treated as one: if the wording ever changes, this
    // falls through to the generic message rather than breaking.
    final description = exception.description?.toLowerCase() ?? '';
    if (exception.code == GoogleSignInExceptionCode.unknownError &&
        description.contains('no credential')) {
      return AuthFailed(strings.authNoGoogleAccount);
    }

    return switch (exception.code) {
      // Note: Android's Credential Manager also reports some configuration
      // problems as a cancellation, and the plugin cannot tell them apart.
      // A sign-in that "cancels" itself without the user touching anything
      // is the signature of that, and the log line above is where to look.
      GoogleSignInExceptionCode.canceled => const AuthCancelled(),

      GoogleSignInExceptionCode.interrupted => AuthFailed(
        strings.authInterrupted,
      ),

      GoogleSignInExceptionCode.uiUnavailable => AuthFailed(
        strings.authUiUnavailable,
      ),

      GoogleSignInExceptionCode.clientConfigurationError => AuthFailed(
        strings.authMisconfigured,
      ),

      GoogleSignInExceptionCode.providerConfigurationError => AuthFailed(
        strings.authPlayServices,
      ),

      GoogleSignInExceptionCode.userMismatch => AuthFailed(
        strings.authUserMismatch,
      ),

      _ => AuthFailed(strings.authGenericFailure),
    };
  }
}
