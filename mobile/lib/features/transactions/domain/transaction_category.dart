import '../../../core/l10n/category_labels.dart';
import '../../../core/l10n/strings.dart';
import 'transaction.dart';

/// The prefix on every id belonging to a category an account invented.
///
/// `categories.CUSTOM_PREFIX` on the server. Both sides spell it out, and
/// `tests/test_api_categories.py` holds them equal — a client that
/// disagreed would show somebody's own category as a shipped one, or lose
/// the delete button on it.
const String customPrefix = 'custom:';

/// The group every custom category reports. `categories.CUSTOM_GROUP`.
const String customGroup = 'mine';

/// A category a transaction can be filed under.
///
/// Named in everyday words rather than accounting ones: a user who has
/// never kept books should recognise every option without being taught
/// what it means. "Bills" rather than "utilities and recurring
/// liabilities"; "Food" rather than "groceries and dining".
class TransactionCategory {
  const TransactionCategory({
    required this.id,
    required this.type,
    this.group = 'other',
    this.retired = false,
    this.ownLabel,
  });

  /// Lowercase key. Doubles as the icon lookup for `AppIcons.forCategory`
  /// and as the translation key for [label].
  final String id;

  /// Which side of the ledger this category belongs to. A category list is
  /// filtered by the type the user picked, so nobody is offered "Salary"
  /// for an expense.
  final TransactionType type;

  /// Which part of the list it belongs to. The server's grouping, so both
  /// sides order a twenty-item list the same way.
  final String group;

  /// Still resolved, no longer offered. See `categories.Category.retired`.
  final bool retired;

  /// The word the account typed, for one of its own categories.
  ///
  /// Release 2 Phase E2, and null for every shipped category. A custom
  /// label is **not translated** — a user's own word has no translation —
  /// so it cannot come from an ARB key, and `custom:shule` has no key to
  /// come from anyway. [label] hands it to `CategoryLabels.of` as the
  /// `fallback` that function has always taken for *"the server's own
  /// wording"*, which is exactly what this is.
  final String? ownLabel;

  @override
  bool operator ==(Object other) =>
      other is TransactionCategory && other.id == id && other.type == type;

  @override
  int get hashCode => Object.hash(id, type);

  /// The name to show, in the reader's own language.
  ///
  /// Except for one of the account's own, which is in the language they
  /// typed it in and is the same in both.
  String label(AppStrings strings) =>
      CategoryLabels.of(strings, id, fallback: ownLabel);

  /// Whether the account invented this one.
  ///
  /// The prefix is the whole test, and it is why this needs no field: no
  /// shipped id contains a colon, so somebody may name their own category
  /// *Food* and get `custom:food`, which is a different category from
  /// `food`.
  bool get isCustom => id.startsWith(customPrefix);

  @override
  String toString() => 'TransactionCategory($id, ${type.name})';
}

/// The categories this phase offers.
///
/// A deliberately short list. Twenty categories look thorough and get used
/// as five, because a person standing at a till will not scroll; the ones
/// here cover ordinary spending in the launch market, and "Other" catches
/// the rest rather than pretending the list is complete.
abstract final class TransactionCategories {
  const TransactionCategories._();

  static const List<TransactionCategory> expense = [
    TransactionCategory(
      id: 'food',
      type: TransactionType.expense,
      group: 'everyday',
    ),
    TransactionCategory(
      id: 'transport',
      type: TransactionType.expense,
      group: 'everyday',
    ),
    TransactionCategory(
      id: 'clothing',
      type: TransactionType.expense,
      group: 'everyday',
    ),
    TransactionCategory(
      id: 'entertainment',
      type: TransactionType.expense,
      group: 'everyday',
    ),
    TransactionCategory(
      id: 'subscriptions',
      type: TransactionType.expense,
      group: 'everyday',
    ),
    TransactionCategory(
      id: 'travel',
      type: TransactionType.expense,
      group: 'everyday',
    ),
    TransactionCategory(
      id: 'housing',
      type: TransactionType.expense,
      group: 'home',
    ),
    TransactionCategory(
      id: 'utilities',
      type: TransactionType.expense,
      group: 'home',
    ),
    TransactionCategory(
      id: 'internet',
      type: TransactionType.expense,
      group: 'home',
    ),
    TransactionCategory(
      id: 'household',
      type: TransactionType.expense,
      group: 'home',
    ),
    TransactionCategory(
      id: 'education',
      type: TransactionType.expense,
      group: 'people',
    ),
    TransactionCategory(
      id: 'health',
      type: TransactionType.expense,
      group: 'people',
    ),
    TransactionCategory(
      id: 'family',
      type: TransactionType.expense,
      group: 'people',
    ),
    TransactionCategory(
      id: 'religious',
      type: TransactionType.expense,
      group: 'people',
    ),
    TransactionCategory(
      id: 'loans',
      type: TransactionType.expense,
      group: 'obligations',
    ),
    TransactionCategory(
      id: 'insurance',
      type: TransactionType.expense,
      group: 'obligations',
    ),
    TransactionCategory(
      id: 'taxes',
      type: TransactionType.expense,
      group: 'obligations',
    ),
    TransactionCategory(
      id: 'trade',
      type: TransactionType.expense,
      group: 'obligations',
    ),
    TransactionCategory(
      id: 'savings',
      type: TransactionType.expense,
      group: 'obligations',
    ),
    TransactionCategory(
      id: 'shopping',
      type: TransactionType.expense,
      group: 'everyday',
    ),
    TransactionCategory(
      id: 'bills',
      type: TransactionType.expense,
      group: 'other',
      retired: true,
    ),
    TransactionCategory(
      id: 'other',
      type: TransactionType.expense,
      group: 'other',
    ),
  ];

  static const List<TransactionCategory> income = [
    TransactionCategory(
      id: 'salary',
      type: TransactionType.income,
      group: 'earned',
    ),
    TransactionCategory(
      id: 'business',
      type: TransactionType.income,
      group: 'earned',
    ),
    TransactionCategory(
      id: 'freelance',
      type: TransactionType.income,
      group: 'earned',
    ),
    TransactionCategory(
      id: 'commission',
      type: TransactionType.income,
      group: 'earned',
    ),
    TransactionCategory(
      id: 'rental',
      type: TransactionType.income,
      group: 'assets',
    ),
    TransactionCategory(
      id: 'agriculture',
      type: TransactionType.income,
      group: 'assets',
    ),
    TransactionCategory(
      id: 'investment',
      type: TransactionType.income,
      group: 'assets',
    ),
    TransactionCategory(
      id: 'dividends',
      type: TransactionType.income,
      group: 'assets',
    ),
    TransactionCategory(
      id: 'pension',
      type: TransactionType.income,
      group: 'support',
    ),
    TransactionCategory(
      id: 'allowance',
      type: TransactionType.income,
      group: 'support',
    ),
    TransactionCategory(
      id: 'gift',
      type: TransactionType.income,
      group: 'support',
    ),
    TransactionCategory(
      id: 'refund',
      type: TransactionType.income,
      group: 'support',
    ),
    TransactionCategory(
      id: 'other',
      type: TransactionType.income,
      group: 'other',
    ),
  ];

  /// What makes a custom id a custom id. `categories.CUSTOM_PREFIX`.
  static const String prefix = customPrefix;

  /// The groups, in the order a picker shows them.
  static const List<String> groups = [
    'everyday',
    'home',
    'people',
    'obligations',
    'earned',
    'assets',
    'support',
    'other',
    // Release 2 Phase E2. Last, so an account's own never displace the
    // everyday ones from a form -- the form shows the first group and a
    // *More* sheet (D391), and `mine` growing by one category at a time
    // would bring back the height problem E1 solved.
    customGroup,
  ];

  /// Every category valid for [type], retired ones included.
  ///
  /// Validation and lookup read this, so a row already filed under a
  /// retired category stays editable. Anything a person picks from reads
  /// [offeredFor] instead.
  static List<TransactionCategory> forType(
    TransactionType type, {
    List<TransactionCategory> custom = const [],
  }) => [
    ...type.isIncome ? income : expense,
    for (final one in custom)
      if (one.type == type) one,
  ];

  /// The categories a person may pick, in group order.
  static List<TransactionCategory> offeredFor(
    TransactionType type, {
    List<TransactionCategory> custom = const [],
  }) {
    final everything = forType(type, custom: custom);
    final ordered = [
      for (final group in groups)
        for (final one in everything)
          if (one.group == group && !one.retired) one,
    ];
    // Anything whose group is not in the list still has to appear, or a
    // group added server-side would silently drop its categories.
    return [
      ...ordered,
      for (final one in everything)
        if (!one.retired && !groups.contains(one.group)) one,
    ];
  }

  /// Everything, for the filter sheet — which filters across both sides.
  static List<TransactionCategory> allWith([
    List<TransactionCategory> custom = const [],
  ]) => [...expense, ...income, ...custom];

  static List<TransactionCategory> get all => allWith();

  /// Looks a category up within its own side of the ledger.
  ///
  /// Scoped by type because "Other" exists on both, and an unscoped lookup
  /// would file an expense under the income version of it.
  static TransactionCategory? find(
    String id,
    TransactionType type, {
    List<TransactionCategory> custom = const [],
  }) {
    for (final category in forType(type, custom: custom)) {
      if (category.id == id) return category;
    }
    return null;
  }
}
