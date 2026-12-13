import 'package:material_ui/material_ui.dart';

import 'strings.dart';

/// A category's name, in the reader's own language.
///
/// ## Why Dart names the categories and not the server
///
/// Rule 1 keeps arithmetic in the Python engine: how much was spent on
/// food is the server's answer and Dart must never recompute it. What
/// the word "food" is in Kiswahili is not arithmetic — it is a label on
/// a button — and keeping the wording here means one list to translate
/// instead of a round trip for every string.
///
/// The server still sends `category_label`, and it is still used: a
/// category this build has never heard of arrives with the server's own
/// wording rather than a blank chip. That is the fallback, not the
/// normal path.
abstract final class CategoryLabels {
  const CategoryLabels._();

  /// The label for [id], falling back to [fallback] — the server's own
  /// wording — and then to the raw id with a capital letter.
  static String of(
    AppStrings strings,
    String id, {
    String? fallback,
  }) {
    final known = _known(strings, id.trim().toLowerCase());
    if (known != null) return known;

    final sent = fallback?.trim();
    if (sent != null && sent.isNotEmpty) return sent;

    return id.isEmpty
        ? strings.categoryOther
        : '${id[0].toUpperCase()}${id.substring(1)}';
  }

  /// From a widget.
  static String from(BuildContext context, String id, {String? fallback}) =>
      of(context.strings, id, fallback: fallback);

  static String? _known(AppStrings strings, String id) => switch (id) {
    'food' => strings.categoryFood,
    'transport' => strings.categoryTransport,
    'shopping' => strings.categoryShopping,
    'housing' => strings.categoryHousing,
    'bills' => strings.categoryBills,
    'health' => strings.categoryHealth,
    'education' => strings.categoryEducation,
    'entertainment' => strings.categoryEntertainment,
    'salary' => strings.categorySalary,
    'business' => strings.categoryBusiness,
    'freelance' => strings.categoryFreelance,
    'investment' => strings.categoryInvestment,
    'gift' => strings.categoryGift,
    'savings' => strings.categorySavings,
    // Not a category anybody picks: the importer assigns it to a
    // row no rule matched. It reached a Kiswahili reports screen
    // as the English word "Uncategorized", because the fallback
    // below capitalises an id it does not know and this one is
    // known to the engine but was never named here.
    'uncategorized' => strings.categoryUncategorized,
    'clothing' => strings.categoryClothing,
    'subscriptions' => strings.categorySubscriptions,
    'travel' => strings.categoryTravel,
    'utilities' => strings.categoryUtilities,
    'internet' => strings.categoryInternet,
    'household' => strings.categoryHousehold,
    'family' => strings.categoryFamily,
    'religious' => strings.categoryReligious,
    'loans' => strings.categoryLoans,
    'insurance' => strings.categoryInsurance,
    'taxes' => strings.categoryTaxes,
    'trade' => strings.categoryTrade,
    'commission' => strings.categoryCommission,
    'rental' => strings.categoryRental,
    'agriculture' => strings.categoryAgriculture,
    'dividends' => strings.categoryDividends,
    'pension' => strings.categoryPension,
    'allowance' => strings.categoryAllowance,
    'refund' => strings.categoryRefund,
    'other' => strings.categoryOther,
    _ => null,
  };
}
