import '../../../core/l10n/strings.dart';

/// Which plan the account is on.
enum Plan {
  free,
  premium;

  String label(AppStrings strings) => switch (this) {
    Plan.free => strings.planFree,
    Plan.premium => strings.planPremium,
  };

  bool get isPremium => this == Plan.premium;
}

/// One row of the plan comparison.
///
/// ## Both columns are described, not ticked
///
/// A table of ticks and crosses says "you are missing out" and very
/// little else. Saying what the free plan actually gives — "20 questions
/// a day", not a cross — is both more useful and more honest, and it
/// stops the free tier reading as a crippled demo of the paid one.
class PlanFeature {
  const PlanFeature({
    required this.title,
    required this.free,
    required this.premium,
  });

  final String title;

  /// What the free plan gives. Never empty.
  final String free;

  /// What premium gives.
  final String premium;

  /// Whether the two differ. The ones that do not are listed first, so
  /// the comparison opens with what everyone already has.
  bool get differs => free != premium;

  /// The provisional comparison.
  ///
  /// Provisional in the strongest sense: no price, no entitlement, and
  /// nothing in the app enforces a single line of it. These are a
  /// product proposal rendered as a table so it can be looked at and
  /// argued with before anyone builds billing.
  /// Takes the string table: every line of it is a sentence, and which
  /// language they are in is not a property of a price plan.
  static List<PlanFeature> all(AppStrings strings) => [
    PlanFeature(
      title: strings.subFeatureTransactions,
      free: strings.subUnlimited,
      premium: strings.subUnlimited,
    ),
    PlanFeature(
      title: strings.subFeatureBudgetsGoals,
      free: strings.subUnlimited,
      premium: strings.subUnlimited,
    ),
    PlanFeature(
      title: strings.subFeatureReports,
      free: strings.subIncluded,
      premium: strings.subIncluded,
    ),
    PlanFeature(
      title: strings.subFeatureVoice,
      free: strings.subTenADay,
      premium: strings.subUnlimited,
    ),
    PlanFeature(
      title: strings.subFeatureAssistant,
      free: strings.subTwentyADay,
      premium: strings.subTwoHundredADay,
    ),
    PlanFeature(
      title: strings.subFeatureComparisons,
      free: strings.subThisYearAndLast,
      premium: strings.subEveryYear,
    ),
    PlanFeature(
      title: strings.subFeatureInsights,
      free: strings.subCategoryBreakdown,
      premium: strings.subTrendsAndOutliers,
    ),
    PlanFeature(
      title: strings.subFeatureExport,
      free: strings.subCsv,
      premium: strings.subCsvAndPdf,
    ),
  ];

  /// What everyone gets, whichever plan they are on.
  static List<PlanFeature> shared(AppStrings strings) => [
    for (final feature in all(strings))
      if (!feature.differs) feature,
  ];

  /// What premium adds.
  static List<PlanFeature> upgrades(AppStrings strings) => [
    for (final feature in all(strings))
      if (feature.differs) feature,
  ];
}

/// The account's plan, as the app currently believes it.
///
/// ## Nothing here is enforced, and nothing has been paid
///
/// There is no billing, no store, no receipt and no entitlement check.
/// The plan is a value held in memory and on this device so the premium
/// presentation can be reviewed; every screen that shows it says so.
class Subscription {
  const Subscription({
    required this.plan,
    this.renewsOn,
    this.isMockUpgrade = false,
  });

  static const Subscription free = Subscription(plan: Plan.free);

  final Plan plan;

  /// When it would renew. Null on the free plan.
  final DateTime? renewsOn;

  /// True when premium was switched on from inside the app rather than
  /// bought. Always true in this phase — the screens label it.
  final bool isMockUpgrade;

  bool get isPremium => plan.isPremium;

  String statusLine(AppStrings strings) => switch (plan) {
    Plan.free => strings.subOnFree,
    Plan.premium => strings.subOnPremium,
  };
}
