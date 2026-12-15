import '../../../core/l10n/strings.dart';

/// How money moved: cash, mobile money, a bank, or a card.
///
/// Release 2 Phase G, and the mirror of `src/lifepilot/payments.py`. The
/// ids are the server's and the words are this build's, which is the same
/// arrangement a category has: an id is stored and means the same thing
/// in both languages, and the sentence a user reads is written here.
///
/// ## Why there is no `unstated` member
///
/// Nothing was said about how a transaction was paid is the **absence**
/// of a method, and it is spelled `null` — the way the server spells it,
/// which sends `payment_method: null` rather than an empty string for
/// exactly this reason. A fifth member meaning "none" would be a value a
/// picker could offer and a row could carry, and then two spellings of
/// one fact.
///
/// ## Why the provider is not one of these
///
/// M-Pesa is mobile money and NMB is a bank. Which company it was is a
/// **merchant**, which is free text, because a closed list of providers
/// is a list that goes stale and a filter nobody can use for the shop on
/// the corner.
enum PaymentMethod {
  cash('cash'),
  mobile('mobile'),
  bank('bank'),
  card('card');

  const PaymentMethod(this.id);

  /// What the server stores and sends.
  final String id;

  /// The method with this id, or null — including for an empty string
  /// and for an id only a newer server knows about.
  ///
  /// Null rather than a fallback member, because there is no honest
  /// fallback: showing *Cash* for a method this build cannot name would
  /// be stating something about somebody's money that nobody said.
  static PaymentMethod? of(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final method in PaymentMethod.values) {
      if (method.id == id) return method;
    }
    return null;
  }

  String label(AppStrings strings) => switch (this) {
    PaymentMethod.cash => strings.payMethodCash,
    PaymentMethod.mobile => strings.payMethodMobile,
    PaymentMethod.bank => strings.payMethodBank,
    PaymentMethod.card => strings.payMethodCard,
  };

  /// What to show for a stored value, preferring this build's own word.
  ///
  /// [fallback] is the server's English label, which is the right answer
  /// for a method a newer server knows and this build does not — the same
  /// arrangement `CategoryLabels` and `EventLabels` already use. Null when
  /// nothing was said, so a screen can leave the row out rather than
  /// printing a dash.
  static String? labelFor(
    AppStrings strings,
    String? id, {
    String? fallback,
  }) {
    final known = of(id);
    if (known != null) return known.label(strings);
    final sent = fallback?.trim();
    return (sent == null || sent.isEmpty) ? null : sent;
  }
}
