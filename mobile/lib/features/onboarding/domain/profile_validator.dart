import '../../../core/l10n/strings.dart';

/// What is wrong with a field, before anyone decides how to say it.
///
/// ## Why a problem and not a sentence
///
/// The *rules* are language-free: a name of one character is too short in
/// every language. Only the wording is not. Splitting the two means the
/// Continue button can ask "is this valid" without being handed a string
/// table it has no use for — and the onboarding state, which has no
/// `BuildContext`, can answer that question at all.
enum ProfileProblem {
  nameMissing,
  nameTooShort,
  nameTooLong,
  nameHasNoLetters,
  phoneNotDigits,
  phoneTooShort,
  phoneTooLong;

  /// The problem, as a sentence the user can act on.
  String message(AppStrings strings) => switch (this) {
    ProfileProblem.nameMissing => strings.validateNameRequired,
    ProfileProblem.nameTooShort => strings.validateNameShort(
      ProfileValidator.nameMinLength,
    ),
    ProfileProblem.nameTooLong => strings.validateNameLong(
      ProfileValidator.nameMaxLength,
    ),
    ProfileProblem.nameHasNoLetters => strings.validateNameLetters,
    ProfileProblem.phoneNotDigits => strings.validatePhoneDigits,
    ProfileProblem.phoneTooShort => strings.validatePhoneShort,
    ProfileProblem.phoneTooLong => strings.validatePhoneLong,
  };
}

/// Frontend validation for the onboarding form.
///
/// [name] and [phone] return a user-facing message, or `null` when the
/// value is acceptable — the same shape as the `error` parameter on the
/// design system's fields, so a screen can pass the result straight
/// through without translating it.
///
/// This is presentation-level validation only: it catches typos before a
/// user moves on. It is not a security boundary, and the server will
/// validate again. Keeping it pure (no widgets, no providers) is what
/// lets the rules be tested directly.
abstract final class ProfileValidator {
  static const int nameMinLength = 2;
  static const int nameMaxLength = 60;

  /// E.164 allows at most 15 digits; 7 is about the shortest real national
  /// number. Anything outside that is a typo rather than a number we should
  /// try to accept.
  static const int phoneMinDigits = 7;
  static const int phoneMaxDigits = 15;

  static final RegExp _hasLetter = RegExp(r'\p{L}', unicode: true);
  static final RegExp _phoneShape = RegExp(r'^\+?[0-9]+$');

  /// Characters people habitually type into a phone field that carry no
  /// meaning: spaces, dashes, dots and bracketed area codes.
  static final RegExp _phoneNoise = RegExp(r'[\s\-().]');

  /// The display name. Required.
  ///
  /// The letter check exists because the field is pre-filled from the
  /// identity provider and then edited; "123" or "..." passes a pure length
  /// check but is not a name anyone meant to enter.
  static ProfileProblem? nameProblem(String? value) {
    final trimmed = (value ?? '').trim();

    if (trimmed.isEmpty) return ProfileProblem.nameMissing;
    if (trimmed.length < nameMinLength) return ProfileProblem.nameTooShort;
    if (trimmed.length > nameMaxLength) return ProfileProblem.nameTooLong;
    if (!_hasLetter.hasMatch(trimmed)) {
      return ProfileProblem.nameHasNoLetters;
    }
    return null;
  }

  /// The phone number. Optional.
  ///
  /// Empty is valid and must stay valid: the flow promises the field can be
  /// skipped, and a validator that quietly disagrees would strand the user on
  /// a screen whose Continue button never enables.
  ///
  /// Only the shape is checked. Whether a number is reachable is not
  /// knowable here, and guessing per-country rules would reject valid numbers
  /// from markets this app has not launched in yet.
  static ProfileProblem? phoneProblem(String? value) {
    final trimmed = (value ?? '').trim();
    if (trimmed.isEmpty) return null;

    final compact = trimmed.replaceAll(_phoneNoise, '');
    if (!_phoneShape.hasMatch(compact)) {
      return ProfileProblem.phoneNotDigits;
    }

    final digits = compact.startsWith('+') ? compact.substring(1) : compact;

    if (digits.length < phoneMinDigits) return ProfileProblem.phoneTooShort;
    if (digits.length > phoneMaxDigits) return ProfileProblem.phoneTooLong;
    return null;
  }

  /// The name's problem, in the reader's own language.
  static String? name(AppStrings strings, String? value) =>
      nameProblem(value)?.message(strings);

  /// The phone's problem, in the reader's own language.
  static String? phone(AppStrings strings, String? value) =>
      phoneProblem(value)?.message(strings);

  /// Whether the form as a whole may advance.
  ///
  /// Expressed in terms of the same rules the fields use rather than
  /// repeating them, so the Continue button cannot fall out of step with
  /// the errors shown underneath. No string table: whether a form is
  /// valid is not a question about language.
  static bool canSubmitProfile({
    required String? name,
    required String? phone,
  }) => nameProblem(name) == null && phoneProblem(phone) == null;
}
