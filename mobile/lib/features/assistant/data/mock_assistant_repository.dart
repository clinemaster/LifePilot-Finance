import '../../../core/mock/mock_delay.dart';
import '../../../core/money/money.dart';
import '../../../core/l10n/category_labels.dart';
import '../../../core/l10n/date_labels.dart';
import '../../../core/l10n/strings.dart';
import '../../budgets/domain/budget_repository.dart';
import '../../reports/domain/report_data.dart';
import '../../reports/domain/report_repository.dart';
import '../../savings/domain/savings_repository.dart';
import '../domain/assistant_insight.dart';
import '../domain/assistant_repository.dart';
import '../domain/chat_message.dart';
import '../domain/conversation.dart';
import '../domain/question_period.dart';
import 'financial_snapshot.dart';

/// What a question is asking about.
enum Intent {
  spendingTotal,
  biggestCategory,
  reduceSpending,
  incomeTotal,
  incomeComparison,
  budgetStatus,
  budgetPressure,
  savingsTotal,
  savingsAdvice,
  summary,
  monthComparison,
  help,
}

/// An assistant, while there is no assistant.
///
/// ## What this is, plainly
///
/// A keyword matcher over the user's own figures. It reads the question
/// for what it is about, fetches the matching numbers from the
/// repositories that own them, and writes a sentence around them. There
/// is no model, no API key, no network call and nothing sent anywhere —
/// Phase 18 replaces this class, and the interface above it is shaped so
/// that nothing else has to change when it does.
///
/// ## Why it reads real figures instead of returning canned text
///
/// Canned answers would have been a tenth of the work and would have
/// made the screen a lie: the user can tap through to Reports and check
/// every number this says. An assistant whose figures disagree with the
/// rest of the app is worse than no assistant, so the numbers come from
/// the same repositories those screens read.
///
/// ## The sixth file allowed to add up money
///
/// Shares, differences and "how much is left" are arithmetic on amounts,
/// which Architecture Rule 1 keeps out of the app. This class plays the
/// server; `test/transactions/architecture_test.dart` fails the build if
/// any of it leaks upward.
class MockAssistantRepository implements AssistantRepository {
  MockAssistantRepository({
    required this.now,
    required this.reports,
    required this.budgets,
    required this.savings,
    this.delay = MockDelay.think,
    this.dailyLimit = 20,
    this.shouldFail = false,
    AppStrings? strings,
  }) : strings = strings ?? DateLabels.fallback.strings;

  /// The words the answers are written in.
  ///
  /// Optional so a unit test can build the repository without wiring up
  /// localisation; the provider passes the user's own language.
  final AppStrings strings;

  final DateTime Function() now;
  final ReportRepository reports;
  final BudgetRepository budgets;
  final SavingsRepository savings;

  /// Long enough that the typing indicator is a real state. Tests pass
  /// zero.
  final Duration delay;

  /// A mock allowance. Nothing is billed or enforced.
  final int dailyLimit;

  /// Set by the review control in Settings, so the error state can be
  /// reached without breaking the app to see it.
  final bool shouldFail;

  int _asked = 0;

  @override
  Future<AssistantUsage> usage() async =>
      AssistantUsage(used: _asked, dailyLimit: dailyLimit);

  /// Conversations stay on the device with this repository, where the
  /// controller already keeps them. Answering here as well would mean
  /// two sources for one history.
  @override
  bool get isRemote => false;

  @override
  Future<List<Conversation>> conversations() async => const [];

  @override
  Future<List<ChatMessage>> messagesIn(String id) async => const [];

  @override
  Future<void> deleteConversation(String id) async {}

  @override
  Future<AssistantReply> ask({
    required String question,
    List<ChatMessage> history = const [],
    String? conversationId,
  }) async {
    await Future<void>.delayed(delay);

    if (shouldFail) {
      throw const AssistantUnavailable(
        "I couldn't work that out just now. Please try again.",
      );
    }

    _asked++;

    final intent = _intentOf(question);

    // The period the question named, or this month when it named none.
    // A comparison names its baseline rather than its subject, so those
    // intents keep the window they already mean.
    final asked = _comparisons.contains(intent)
        ? QuestionPeriod.thisMonth
        : periodOf(question) ?? QuestionPeriod.thisMonth;

    final snapshot = await FinancialSnapshot.gather(
      now: now(),
      reports: reports,
      budgets: budgets,
      savings: savings,
      period: asked,
    );

    if (snapshot.hasNothing) return _nothingRecorded();

    return switch (intent) {
      Intent.spendingTotal => _spendingTotal(snapshot),
      Intent.biggestCategory => _biggestCategory(snapshot),
      Intent.reduceSpending => _reduceSpending(snapshot),
      Intent.incomeTotal => _incomeTotal(snapshot),
      Intent.incomeComparison => _incomeComparison(snapshot),
      Intent.budgetStatus => _budgetStatus(snapshot),
      Intent.budgetPressure => _budgetPressure(snapshot),
      Intent.savingsTotal => _savingsTotal(snapshot),
      Intent.savingsAdvice => _savingsAdvice(snapshot),
      Intent.summary => _summary(snapshot),
      Intent.monthComparison => _monthComparison(snapshot),
      Intent.help => _help(),
    };
  }

  // ------------------------------------------------------- reading the
  // question

  /// What to call the window an answer measured.
  ///
  /// The month in progress keeps the conversational wording this screen
  /// has always used; any other period is named in a form that does not
  /// commit to a tense, because Kiswahili marks tense on the verb and
  /// "wiki iliyopita umetumia" is the right figure in the wrong time.
  String _periodLabel(QuestionPeriod period) => switch (period) {
    QuestionPeriod.thisMonth => strings.periodThisMonth,
    QuestionPeriod.lastMonth => strings.periodLastMonth,
    QuestionPeriod.thisYear => strings.periodThisYear,
    QuestionPeriod.lastYear => strings.periodLastYear,
    QuestionPeriod.thisWeek => strings.periodThisWeek,
    QuestionPeriod.lastWeek => strings.periodLastWeek,
    QuestionPeriod.today => strings.dateToday,
    QuestionPeriod.yesterday => strings.dateYesterday,
    QuestionPeriod.dayBefore => strings.periodDayBefore,
  };

  /// The same label inside a sentence rather than as a heading.
  ///
  /// The ARB entries are titles — "Last month" — because the insight
  /// cards use them as headings. Dropped into a sentence they read as
  /// "Spending for Last month", so the first letter comes back down.
  /// Safe for every period here: they are all common nouns in both
  /// languages, and no month is ever named by name on this path.
  String _inSentence(QuestionPeriod period) {
    final label = _periodLabel(period);
    return label.isEmpty
        ? label
        : label[0].toLowerCase() + label.substring(1);
  }

  /// Intents where a period named in the question is what is being
  /// compared against, not what is being asked about.
  ///
  /// "What changed compared with last month?" names last month as the
  /// baseline — the question is about now.
  static const _comparisons = {
    Intent.monthComparison,
    Intent.incomeComparison,
  };

  /// Which question this is, by the words in it.
  ///
  /// Order matters: "how much have I saved toward my goal" is about
  /// savings even though it contains "how much", so the specific
  /// readings are tried before the general ones.
  static Intent _intentOf(String question) {
    final text = question.toLowerCase();

    bool has(List<String> words) => words.any(text.contains);

    // Both languages, because the chips the screen offers are written
    // in whichever one the user reads — and Kiswahili marks person and
    // tense on the verb, so "spend" arrives as nimetumia, nilitumia or
    // plain tumia. All three are the same question. These mirror the
    // server's own reader, which this class stands in for.
    var aboutSavings = has([
      'saved',
      'saving',
      'savings',
      'goal',
      'goals',
      'akiba',
      'lengo',
      'malengo',
      'nimeokoa',
      'nimeweka akiba',
    ]);
    // "Save more" is about saving; "save money on food" is about
    // spending less and is read further down.
    if (has(['save']) && !has(['save money', 'save on'])) {
      aboutSavings = true;
    }
    final aboutBudget = has([
      'budget',
      'budgets',
      'limit',
      'bajeti',
      'kikomo',
    ]);
    // "Ingiza" is to bring in, and "nimeingiza kiasi gani?" is how
    // somebody asks what they earned. Its absence here sent that
    // question — one of the plainest there is — to the help text.
    final aboutIncome = has([
      'earn',
      'earned',
      'income',
      'salary',
      'mapato',
      'kipato',
      'nilipata',
      'nimepata',
      'mshahara',
      'nimeingiza',
      'niliingiza',
      'nitaingiza',
      'kuingiza',
      'ingizo',
      'pato',
    ]);
    // Paying is spending, and so is buying.
    final aboutSpending = has([
      'spend',
      'spent',
      'spending',
      'expense',
      'expenses',
      'cost',
      'costs',
      'paid',
      'pay',
      'matumizi',
      'nimetumia',
      'nilitumia',
      'nitatumia',
      'kutumia',
      'nimelipa',
      'nililipa',
      'nitalipa',
      'kulipa',
      'malipo',
      'nimenunua',
      'kununua',
      'gharama',
      'gharimu',
    ]);

    if (has([
      'summary',
      'overview',
      'how am i doing',
      'muhtasari',
      'summarise',
      'summarize',
      'my finances',
      'habari za fedha',
      'habari za pesa',
      'hali ya fedha',
    ])) {
      return Intent.summary;
    }
    // "Mwezi uliopita" was listed here and is not a comparison: it is
    // the period "nimetumia kiasi gani mwezi uliopita?" asks about, and
    // reading it as a comparison answered a question nobody asked. A
    // comparison says so — compare, versus, changed, linganisha.
    if (has([
          'changed',
          'compare',
          'compared with',
          'vs ',
          'versus',
          'kilibadilika',
          'linganisha',
        ]) &&
        !aboutIncome) {
      return Intent.monthComparison;
    }
    if (aboutSavings) {
      if (has([
        'faster',
        'how can i',
        'how should i',
        'how do i',
        'reach',
        'sooner',
        'advice',
        'plan',
        'monthly',
        'help me',
        'more',
        'jinsi',
        'haraka',
        'vipi',
        'nitafikia',
        'nisaidie',
        'ninawezaje',
        'zaidi',
      ])) {
        return Intent.savingsAdvice;
      }
      return Intent.savingsTotal;
    }
    if (aboutBudget) {
      // "ipi" and "lipi" are "which" — the word that turns "how are
      // my budgets" into "which budget needs me".
      if (has([
        'close',
        'near',
        'over',
        'exceed',
        'exceeded',
        'which',
        'warning',
        'ipi',
        'lipi',
        'inakaribia',
        'karibu',
      ])) {
        return Intent.budgetPressure;
      }
      return Intent.budgetStatus;
    }
    if (aboutIncome) {
      if (has([
        'compare',
        'last year',
        'versus',
        'vs',
        'linganisha',
        'mwaka uliopita',
      ])) {
        return Intent.incomeComparison;
      }
      return Intent.incomeTotal;
    }
    if (aboutSpending) {
      if (has([
        'reduce',
        'cut',
        'save money',
        'less',
        'lower',
        'punguza',
      ])) {
        return Intent.reduceSpending;
      }
      // "Kitu gani" is "what thing", which is how the category
      // question actually gets asked.
      if (has([
        'biggest',
        'most',
        'largest',
        'top',
        'highest',
        'category',
        'categories',
        'where',
        'going',
        'wapi',
        'kundi',
        'makundi',
        'kubwa',
        'kitu gani',
        'zaidi kwenye',
        'kinagharimu',
      ])) {
        return Intent.biggestCategory;
      }
      return Intent.spendingTotal;
    }
    // Periods used to be listed here as comparison signals. They are
    // not: "what about last month?" names a window, and the window is
    // read separately now.
    if (has(['compare', 'versus', 'linganisha'])) {
      return Intent.monthComparison;
    }

    return Intent.help;
  }

  // ---------------------------------------------------------- answers

  AssistantReply _nothingRecorded() => AssistantReply(
    text: strings.mockNothingRecorded,
    followUps: [strings.mockWhatCanYouHelpWith],
  );

  AssistantReply _spendingTotal(FinancialSnapshot snapshot) {
    final window = snapshot.asked;
    final running = snapshot.askedIsRunning;

    if (!snapshot.hasAsked) {
      return AssistantReply(
        text: running
            ? strings.mockNothingThisMonth
            : strings.mockNothingInPeriod(_inSentence(snapshot.askedPeriod)),
        followUps: [strings.mockSpentLastMonth],
      );
    }

    final top = snapshot.topCategory;
    final String text;
    if (running) {
      text = top == null
          ? strings.mockSpentThisMonth(window.expenses.format())
          : strings.mockSpentThisMonthWithTop(
              window.expenses.format(),
              _named(top.categoryId, top.label),
              top.percent,
            );
    } else {
      text = top == null
          ? strings.mockSpentInPeriod(
              _inSentence(snapshot.askedPeriod),
              window.expenses.format(),
            )
          : strings.mockSpentInPeriodWithTop(
              _inSentence(snapshot.askedPeriod),
              window.expenses.format(),
              _named(top.categoryId, top.label),
              top.percent,
            );
    }

    return AssistantReply(
      text: text,
      insights: [
        AssistantInsight(
          title: running
              ? strings.mockSpendingThisMonth
              : strings.mockSpendingInPeriod(_inSentence(snapshot.askedPeriod)),
          amount: window.expenses,
          caption: strings.mockTransactionsRecorded(window.transactionCount),
          rows: _categoryRows(window, take: 3),
        ),
      ],
      followUps: [strings.askBiggestCategory, strings.askWithinBudget],
    );
  }

  AssistantReply _biggestCategory(FinancialSnapshot snapshot) {
    final top = snapshot.topCategory;
    if (top == null) {
      return AssistantReply(text: strings.mockNoBiggestCategory);
    }

    return AssistantReply(
      text: snapshot.askedIsRunning
          ? strings.mockBiggestCategory(
              _named(top.categoryId, top.label),
              top.amount.format(),
              top.percent,
              top.transactionCount,
            )
          // The figure already came from the window asked about; this
          // is the sentence catching up with it.
          : strings.mockBiggestCategoryInPeriod(
              _named(top.categoryId, top.label),
              _inSentence(snapshot.askedPeriod),
              top.amount.format(),
              top.percent,
              top.transactionCount,
            ),
      insights: [
        AssistantInsight(
          title: snapshot.askedIsRunning
              ? strings.mockWhereItWentThisMonth
              : strings.mockWhereItWentInPeriod(
                  _inSentence(snapshot.askedPeriod),
                ),
          rows: _categoryRows(snapshot.asked, take: 5),
        ),
      ],
      followUps: [strings.askReduceExpenses],
    );
  }

  AssistantReply _reduceSpending(FinancialSnapshot snapshot) {
    final month = snapshot.asked;
    if (month.categories.isEmpty) {
      return AssistantReply(text: strings.mockNothingToLookThrough);
    }

    final top = month.categories.first;
    final unbudgeted = snapshot.budgets.unbudgetedSpending;

    final lines = <String>[
      strings.mockThreeLargest(
        month.categories
            .take(3)
            .map(
              (c) =>
                  '${_named(c.categoryId, c.label)} (${c.amount.format()})',
            )
            .join(', '),
      ),
      strings.mockEasiestChange(
        _named(top.categoryId, top.label),
        top.percent,
      ),
    ];

    if (unbudgeted.minorUnits > 0) {
      lines.add(strings.mockUnbudgetedAdvice(unbudgeted.format()));
    }

    return AssistantReply(
      text: lines.join('\n\n'),
      insights: [
        AssistantInsight(
          title: strings.mockLargestCategories,
          rows: _categoryRows(month, take: 3),
          tone: InsightTone.watch,
        ),
      ],
      followUps: [strings.askWithinBudget],
    );
  }

  AssistantReply _incomeTotal(FinancialSnapshot snapshot) {
    final month = snapshot.asked;
    final label = _periodLabel(snapshot.askedPeriod);

    if (!snapshot.hasAsked) {
      // A zero is not a nothing: an empty October is not an October in
      // which somebody earned nothing.
      return AssistantReply(
        text: snapshot.askedIsRunning
            ? strings.mockNothingThisMonth
            : strings.mockNoIncomeInPeriod(_inSentence(snapshot.askedPeriod)),
        followUps: [strings.askWithinBudget],
      );
    }

    return AssistantReply(
      text: snapshot.askedIsRunning
          ? strings.mockIncomeThisMonth(
              month.income.format(),
              month.expenses.format(),
              month.net.format(),
            )
          : strings.mockIncomeInPeriod(
              _inSentence(snapshot.askedPeriod),
              month.income.format(),
              month.expenses.format(),
              month.net.format(),
            ),
      insights: [
        AssistantInsight(
          title: label,
          amount: month.net,
          caption: strings.mockIncomeLessSpending,
          rows: [
            InsightRow(
              label: strings.dashMoneyIn,
              value: month.income.format(),
            ),
            InsightRow(
              label: strings.dashMoneyOut,
              value: month.expenses.format(),
            ),
          ],
          tone: month.net.isNegative ? InsightTone.warning : InsightTone.good,
        ),
      ],
      followUps: [strings.askCompareIncome],
    );
  }

  AssistantReply _incomeComparison(FinancialSnapshot snapshot) {
    final thisYear = snapshot.thisYear.income.minorUnits;
    final lastYear = snapshot.lastYear.income.minorUnits;

    if (lastYear == 0) {
      return AssistantReply(
        text: strings.mockIncomeNoLastYear(snapshot.thisYear.income.format()),
        insights: [
          AssistantInsight(
            title: strings.mockIncomeThisYear,
            amount: snapshot.thisYear.income,
            caption: strings.mockYearSoFar(snapshot.today.year),
          ),
        ],
      );
    }

    final difference = thisYear - lastYear;
    final share = (difference / lastYear * 100).abs().round();
    final direction = difference >= 0
        ? strings.mockMore
        : strings.mockLess;

    return AssistantReply(
      text: strings.mockIncomeComparison(
        snapshot.today.year,
        snapshot.thisYear.income.format(),
        snapshot.today.year - 1,
        snapshot.lastYear.income.format(),
        share,
        direction,
      ),
      insights: [
        AssistantInsight(
          title: strings.mockIncomeByYear,
          rows: [
            InsightRow(
              label: '${snapshot.today.year}',
              value: snapshot.thisYear.income.format(),
            ),
            InsightRow(
              label: '${snapshot.today.year - 1}',
              value: snapshot.lastYear.income.format(),
            ),
          ],
          tone: difference >= 0 ? InsightTone.good : InsightTone.watch,
        ),
      ],
      followUps: [strings.askSummary],
    );
  }

  AssistantReply _budgetStatus(FinancialSnapshot snapshot) {
    final overall = snapshot.budgets.overall;
    if (overall == null) {
      return AssistantReply(
        text: strings.mockNoOverallBudget,
        followUps: [strings.askBudgetNearLimit],
      );
    }

    final verdict = overall.isOver
        ? strings.mockOverBudgetVerdict
        : strings.mockWithinBudgetVerdict;

    return AssistantReply(
      text: overall.isOver
          ? strings.mockBudgetUsedOver(
              verdict,
              overall.percent,
              overall.spent.format(),
              overall.budget.amount.format(),
              overall.overspend.format(),
            )
          : strings.mockBudgetUsedLeft(
              verdict,
              overall.percent,
              overall.spent.format(),
              overall.budget.amount.format(),
              overall.remaining.format(),
            ),
      insights: [
        AssistantInsight(
          title: strings.dashMonthlyBudget,
          amount: overall.isOver ? overall.overspend : overall.remaining,
          caption: overall.isOver
              ? strings.mockOverTheLimit
              : strings.budgetLeftToSpend,
          ratio: overall.ratio > 1 ? 1 : overall.ratio,
          tone: overall.isOver ? InsightTone.warning : InsightTone.good,
          rows: [
            InsightRow(
              label: strings.budgetSpent,
              value: overall.spent.format(),
            ),
            InsightRow(
              label: strings.mockBudgetRow,
              value: overall.budget.amount.format(),
            ),
          ],
        ),
      ],
      followUps: [strings.askBudgetNearLimit],
    );
  }

  AssistantReply _budgetPressure(FinancialSnapshot snapshot) {
    final pressing = [
      for (final progress in snapshot.budgets.categories)
        if (progress.status.needsAttention) progress,
    ];

    if (snapshot.budgets.categories.isEmpty) {
      return AssistantReply(
        text: strings.mockNoCategoryBudgets,
        followUps: [strings.askBiggestCategory],
      );
    }

    if (pressing.isEmpty) {
      return AssistantReply(
        text: strings.mockNoBudgetNeedsAttention(
          snapshot.budgets.categories.length,
        ),
        insights: [
          AssistantInsight(
            title: strings.mockCategoryBudgets,
            rows: [
              for (final progress in snapshot.budgets.categories.take(3))
                InsightRow(
                  label: progress.budget.name(strings),
                  value: strings.mockPercentUsed(progress.percent),
                  share: progress.ratio > 1 ? 1 : progress.ratio,
                ),
            ],
            tone: InsightTone.good,
          ),
        ],
      );
    }

    final worst = pressing.first;
    return AssistantReply(
      text: worst.isOver
          ? strings.mockBudgetsNeedAttentionOver(
              pressing.length,
              worst.budget.name(strings),
              worst.percent,
              worst.overspend.format(),
            )
          : strings.mockBudgetsNeedAttentionLeft(
              pressing.length,
              worst.budget.name(strings),
              worst.percent,
              worst.remaining.format(),
            ),
      insights: [
        AssistantInsight(
          title: strings.mockNeedsAttention,
          tone: InsightTone.warning,
          rows: [
            for (final progress in pressing)
              InsightRow(
                label: progress.budget.name(strings),
                value:
                    '${progress.spent.format()} of ${progress.budget.amount.format()}',
                share: progress.ratio > 1 ? 1 : progress.ratio,
              ),
          ],
        ),
      ],
      followUps: [strings.askReduceExpenses],
    );
  }

  AssistantReply _savingsTotal(FinancialSnapshot snapshot) {
    final board = snapshot.savings;
    if (board.active.isEmpty && board.completed.isEmpty) {
      return AssistantReply(
        text: strings.mockNoGoals,
        followUps: [strings.askSummary],
      );
    }

    final leading = board.active.isEmpty ? null : board.active.first;
    final text = leading == null
        ? strings.mockAllGoalsComplete
        : strings.mockSavingsTotal(
            board.activeCount,
            board.totalSaved.format(),
            board.totalTarget.format(),
            leading.goal.name,
            leading.cappedPercent,
            leading.remaining.format(),
          );

    return AssistantReply(
      text: text,
      insights: [
        AssistantInsight(
          title: strings.dashSetAside,
          amount: board.totalSaved,
          caption: strings.mockAcrossActiveGoals,
          ratio: board.barValue,
          tone: InsightTone.good,
          rows: [
            for (final progress in board.active.take(3))
              InsightRow(
                label: progress.goal.name,
                value:
                    '${progress.saved.format()} of ${progress.goal.target.format()}',
                share: progress.barValue,
              ),
          ],
        ),
      ],
      followUps: [strings.askReachGoalFaster],
    );
  }

  AssistantReply _savingsAdvice(FinancialSnapshot snapshot) {
    final board = snapshot.savings;
    if (board.active.isEmpty) {
      return AssistantReply(text: strings.mockNoGoalInProgress);
    }

    final goal = board.active.first;
    final unbudgeted = snapshot.budgets.unbudgetedSpending;

    final lines = <String>[
      strings.mockGoalNeedsMore(
        goal.goal.name,
        goal.remaining.format(),
        goal.goal.target.format(),
      ),
      strings.mockNoDateGuess,
    ];

    if (unbudgeted.minorUnits > 0) {
      lines.add(strings.mockUnbudgetedBullet(unbudgeted.format()));
    }
    final top = snapshot.topCategory;
    if (top != null) {
      lines.add(
        strings.mockTopCategoryBullet(
          _named(top.categoryId, top.label),
          top.amount.format(),
        ),
      );
    }

    return AssistantReply(
      text: lines.join('\n'),
      insights: [
        AssistantInsight(
          title: goal.goal.name,
          amount: goal.remaining,
          caption: strings.mockStillToGo,
          ratio: goal.barValue,
          tone: InsightTone.neutral,
        ),
      ],
      followUps: [strings.askReduceExpenses],
    );
  }

  AssistantReply _summary(FinancialSnapshot snapshot) {
    final month = snapshot.thisMonth;
    final overall = snapshot.budgets.overall;
    final board = snapshot.savings;

    final lines = <String>[
      strings.mockSummaryOpening,
      strings.mockSummaryFlow(
        month.income.format(),
        month.expenses.format(),
        month.net.format(),
      ),
    ];

    final top = snapshot.topCategory;
    if (top != null) {
      lines.add(
        strings.mockSummaryTop(
          _named(top.categoryId, top.label),
          top.amount.format(),
          top.percent,
        ),
      );
    }
    if (overall != null) {
      lines.add(
        overall.isOver
            ? strings.mockSummaryBudgetOver(
                overall.percent,
                overall.overspend.format(),
              )
            : strings.mockSummaryBudgetLeft(
                overall.percent,
                overall.remaining.format(),
              ),
      );
    }
    if (board.active.isNotEmpty) {
      lines.add(
        strings.mockSummarySavings(
          board.activeCount,
          board.totalSaved.format(),
        ),
      );
    }

    return AssistantReply(
      text: lines.join('\n'),
      insights: [
        AssistantInsight(
          title: strings.mockThisMonth,
          amount: month.net,
          caption: strings.mockIncomeLessSpending,
          tone: month.net.isNegative ? InsightTone.warning : InsightTone.good,
          rows: [
            InsightRow(
              label: strings.dashMoneyIn,
              value: month.income.format(),
            ),
            InsightRow(
              label: strings.dashMoneyOut,
              value: month.expenses.format(),
            ),
            if (overall != null)
              InsightRow(
                label: strings.mockBudgetUsedRow,
                value: '${overall.percent}%',
                share: overall.ratio > 1 ? 1 : overall.ratio,
              ),
          ],
        ),
      ],
      followUps: [strings.askWhatChanged],
    );
  }

  AssistantReply _monthComparison(FinancialSnapshot snapshot) {
    final thisMonth = snapshot.thisMonth.expenses.minorUnits;
    final lastMonth = snapshot.lastMonth.expenses.minorUnits;

    if (lastMonth == 0) {
      return AssistantReply(
        text: strings.mockNoLastMonth(snapshot.thisMonth.expenses.format()),
      );
    }

    final difference = thisMonth - lastMonth;
    final share = (difference / lastMonth * 100).abs().round();
    final direction = difference >= 0
        ? strings.mockMore
        : strings.mockLess;
    final amount = Money(difference.abs());

    return AssistantReply(
      text: strings.mockMonthComparison(
        snapshot.thisMonth.expenses.format(),
        snapshot.lastMonth.expenses.format(),
        amount.format(),
        direction,
        share,
      ),
      insights: [
        AssistantInsight(
          title: strings.mockSpendingMonthOnMonth,
          rows: [
            InsightRow(
              label: strings.mockThisMonth,
              value: snapshot.thisMonth.expenses.format(),
            ),
            InsightRow(
              label: strings.mockLastMonth,
              value: snapshot.lastMonth.expenses.format(),
            ),
          ],
          tone: difference > 0 ? InsightTone.watch : InsightTone.good,
        ),
      ],
      followUps: [strings.askBiggestCategory],
    );
  }

  AssistantReply _help() => AssistantReply(
    text: strings.mockHelp,
    followUps: [
      strings.askSpendThisMonth,
      strings.askWithinBudget,
      strings.askSavedThisYear,
    ],
  );

  // ------------------------------------------------------------ helpers

  List<InsightRow> _categoryRows(ReportData report, {required int take}) => [
    for (final slice in report.categories.take(take))
      InsightRow(
        label: _named(slice.categoryId, slice.label),
        value: slice.amount.format(),
        share: slice.share,
      ),
  ];

  /// A category's name, in the reader's own language.
  ///
  /// The report hands over an id and whatever label it was built with;
  /// the id is the key the translation is looked up by, and the label
  /// is the fallback for one this build has not heard of.
  String _named(String id, String fallback) =>
      CategoryLabels.of(strings, id, fallback: fallback);
}
