/// What this build of the app calls itself.
///
/// ## Why a constant and not a plugin
///
/// Reading the real version needs `package_info_plus` and a platform
/// channel. That is more machinery than two lines of text are worth, and
/// a plugin is a thing to keep updated for the rest of the project's
/// life.
///
/// The cost of the constant is that it can drift from `pubspec.yaml`,
/// which is what the note it used to carry — "kept beside pubspec.yaml
/// by hand" — was admitting. So it is checked instead of trusted:
/// `test/core/app_info_test.dart` reads `pubspec.yaml` and fails the
/// build if the two disagree. A hand-maintained value with a test on it
/// is not hand-maintained any more.
abstract final class AppInfo {
  const AppInfo._();

  /// The marketing version, as in `pubspec.yaml`'s `version:` field.
  static const String version = '1.0.0';

  /// The build number — the part after `+` in `pubspec.yaml`.
  static const String build = '1';

  // There is deliberately no `display` here. Joining these two with the
  // word "build" put an English word in the Kiswahili interface, which
  // is the half-translated state this project treats as worse than not
  // translating at all. `AppStrings.appVersionDisplay` does the joining,
  // in whichever language is being read.
}
