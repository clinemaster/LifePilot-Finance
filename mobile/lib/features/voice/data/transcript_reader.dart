import '../../budgets/domain/budget.dart';
import '../../budgets/domain/budget_draft.dart';
import '../../savings/domain/goal_draft.dart';
import '../../transactions/domain/transaction.dart';
import '../../transactions/domain/transaction_category.dart';
import '../../transactions/domain/transaction_draft.dart';
import '../domain/spoken_plan.dart';
import '../domain/voice_extraction.dart';

/// Reads a spoken sentence and says what it seems to describe — a
/// transaction, a budget, or a savings goal.
///
/// ## A keyword reader, not a model
///
/// This is the stand-in for the extraction service Phase 17 brings. It
/// knows a few hundred Kiswahili and English words — the verbs that say
/// which way money went, the number words up to a million, the things
/// people in the launch market actually spend on — and it marks anything
/// it cannot place rather than guessing. No model, no network, no
/// learning.
///
/// It is deliberately a real reader rather than a lookup of canned
/// sentences: the user can correct the transcript before anything is
/// extracted, and a canned table would ignore the correction, which is
/// the one thing that step exists for.
///
/// ## This file is allowed to add up money
///
/// Turning "elfu arobaini na tano" into 45,000 is arithmetic on an
/// amount, which Architecture Rule 1 keeps out of the app. It is here
/// because this class plays the server; `test/transactions/
/// architecture_test.dart` fails the build if it leaks upward.
abstract final class TranscriptReader {
  /// What [transcript] appears to describe.
  static VoiceExtraction read(VoiceTranscript transcript, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final words = _tokenise(transcript.text);
    final uncertain = <VoiceField>{};

    // How it was paid leaves the words first, exactly as the span does
    // for a budget and for the same two reasons: the server drops these
    // words before asking whether the sentence is a transfer, which is
    // what stops "by bank transfer" blanking the whole record, and a
    // reader that kept them would disagree with the one it is playing.
    final paid = _methodIn(words);
    final cased = _tokeniseCased(transcript.text);
    final aligned = cased.length == words.length ? cased : words;
    final kept = paid == null
        ? words
        : [...words.sublist(0, paid.start), ...words.sublist(paid.end)];
    // The same slice leaves both views, which is what keeps a capital
    // pointing at the word the speaker capitalised.
    final keptCased = paid == null
        ? aligned
        : [...aligned.sublist(0, paid.start), ...aligned.sublist(paid.end)];

    final type = _typeOf(kept);
    if (type == null) uncertain.add(VoiceField.type);

    final amount = _amountIn(kept);
    if (amount == null || amount <= 0) uncertain.add(VoiceField.amount);

    final match = _categoryIn(kept, type ?? TransactionType.expense);
    if (match == null) uncertain.add(VoiceField.category);

    final when = _dateIn(kept, today);
    if (when == null) uncertain.add(VoiceField.date);

    final merchant = _merchantIn(transcript.text, kept, keptCased);

    return VoiceExtraction(
      transcript: transcript,
      draft: TransactionDraft(
        type: type,
        magnitudeMinorUnits: amount,
        categoryId: match?.category.id,
        // Null, not a label: the id above is the key, and the review
        // screen names it in whichever language the user reads.
        categoryLabel: null,
        date: when ?? today,
        description: match?.description ?? '',
        // The sentence itself, which is the one note a reader can write
        // that is certainly not invented. The server does the same.
        notes: transcript.text,
        merchant: merchant,
        paymentMethodId: paid?.method,
        // Null for the same reason `categoryLabel` is: the id is the key
        // and this build writes its own word for it.
        paymentMethodLabel: null,
      ),
      uncertain: uncertain,
      // The server's own rule, mirrored: high only when nothing is
      // marked and nothing was merely *placed* -- a category that fell
      // through to `other`, or a name lifted out of free speech.
      isConfident:
          uncertain.isEmpty &&
          match?.category.id != 'other' &&
          merchant.isEmpty,
    );
  }

  // ------------------------------------------------------------- words

  static List<String> _tokenise(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9,.\- ]'), ' ')
      .replaceAll('-', ' ')
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .toList();

  /// The same tokens with the speaker's own capitals kept.
  ///
  /// Index-for-index with [_tokenise]: the cleanup and the splitting are
  /// the same and only the lowercasing is left out. `_merchantIn` reads
  /// capitals off this by position, so the alignment is the whole point.
  static List<String> _tokeniseCased(String text) => text
      .replaceAll(RegExp(r'[^A-Za-z0-9,.\- ]'), ' ')
      .replaceAll('-', ' ')
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .toList();

  /// Verbs that say which way the money went.
  ///
  /// Kiswahili carries this in the verb — *nimetumia* (I spent),
  /// *nimepokea* (I received) — which is why the list is of verbs rather
  /// than of nouns.
  static const Set<String> _spent = {
    'nimetumia',
    'nimelipa',
    'nimelipia',
    'nimenunua',
    'nililipa',
    'nilitumia',
    'nimetoa',
    // Mirrors `voice._SPENT`, widened 2026-12-29 after a Kiswahili
    // corpus put fifteen ordinary sentences past both readers. The two
    // maps are kept word for word: this one plays the server in a build
    // with no backend, and two readers disagreeing about one verb is the
    // defect rather than a near miss (risk R108).
    //
    // `nimefanya` and `nimeweka` are absent here too, and for the server's
    // reason: *nimefanya kazi* is working and *nimeweka akiba* is saving.
    'nimechangia',
    'nilichangia',
    'nimetuma',
    'nilituma',
    'nimekata',
    'nimekula',
    'nilikula',
    'spent',
    'spend',
    'paid',
    'pay',
    'bought',
    'buy',
  };

  static const Set<String> _received = {
    'nimepokea',
    'nimepata',
    'nimelipwa',
    'nimeuza',
    'nilipokea',
    'nimeingiza',
    'niliingiza',
    'received',
    'receive',
    'earned',
    'earn',
    'got',
    'sold',
  };

  static TransactionType? _typeOf(List<String> words) {
    for (final word in words) {
      if (_spent.contains(word)) return TransactionType.expense;
      if (_received.contains(word)) return TransactionType.income;
    }
    return null;
  }

  // ----------------------------------------------------------- amounts

  static const Map<String, int> _units = {
    // Kiswahili
    'moja': 1,
    'mbili': 2,
    'tatu': 3,
    'nne': 4,
    'tano': 5,
    'sita': 6,
    'saba': 7,
    'nane': 8,
    'tisa': 9,
    'kumi': 10,
    'ishirini': 20,
    'thelathini': 30,
    'arobaini': 40,
    'hamsini': 50,
    'sitini': 60,
    'sabini': 70,
    'themanini': 80,
    'tisini': 90,
    // English
    'one': 1,
    'two': 2,
    'three': 3,
    'four': 4,
    'five': 5,
    'six': 6,
    'seven': 7,
    'eight': 8,
    'nine': 9,
    'ten': 10,
    'eleven': 11,
    'twelve': 12,
    'thirteen': 13,
    'fourteen': 14,
    'fifteen': 15,
    'sixteen': 16,
    'seventeen': 17,
    'eighteen': 18,
    'nineteen': 19,
    'twenty': 20,
    'thirty': 30,
    'forty': 40,
    'fifty': 50,
    'sixty': 60,
    'seventy': 70,
    'eighty': 80,
    'ninety': 90,
  };

  static const Map<String, int> _scales = {
    'mia': 100,
    'elfu': 1000,
    'laki': 100000,
    'milioni': 1000000,
    // Spoken Dar: both mean a thousand. `buku` is also an informal word
    // for a book, which is safe only because a scale needs a number in
    // front of it to contribute anything.
    'buku': 1000,
    'ngiri': 1000,
    'hundred': 100,
    'thousand': 1000,
    'million': 1000000,
  };

  static const Set<String> _joiners = {'na', 'and'};

  /// The amount in minor units, or null when nothing was said.
  ///
  /// Handles both word orders without being told which language it is
  /// reading: Kiswahili puts the scale first — *elfu kumi*, thousand ten
  /// — and English puts it last — *ten thousand*. A pending scale covers
  /// the first case and a filled group covers the second.
  static int? _amountIn(List<String> words) {
    var total = 0;
    var group = 0;
    int? pendingScale;
    var sawNumber = false;

    void flush() {
      if (pendingScale != null) {
        total += (group == 0 ? 1 : group) * pendingScale!;
      } else {
        total += group;
      }
      group = 0;
      pendingScale = null;
    }

    for (final word in words) {
      final digits = _digitsIn(word);
      if (digits != null) {
        flush();
        total += digits;
        sawNumber = true;
        continue;
      }

      final unit = _units[word];
      if (unit != null) {
        group += unit;
        sawNumber = true;
        continue;
      }

      final scale = _scales[word];
      if (scale != null) {
        sawNumber = true;
        if (group > 0) {
          // "ten thousand"
          total += group * scale;
          group = 0;
          pendingScale = null;
        } else {
          // "elfu kumi" — the multiplier has not been said yet.
          if (pendingScale != null) total += pendingScale!;
          pendingScale = scale;
        }
        continue;
      }

      if (_joiners.contains(word)) continue;

      // Any other word ends the number being spoken.
      if (pendingScale != null || group > 0) flush();
    }

    flush();
    return sawNumber && total > 0 ? total : null;
  }

  static int? _digitsIn(String word) {
    final cleaned = word.replaceAll(',', '').replaceAll('.', '');
    if (cleaned.isEmpty || !RegExp(r'^\d+$').hasMatch(cleaned)) return null;
    return int.tryParse(cleaned);
  }

  // -------------------------------------------------------- categories

  /// Spoken words, and the category they belong to.
  ///
  /// The value is the category id; the word the user actually said
  /// becomes the description, so "nimenunua groceries" files under Food
  /// and still says "Groceries" in the list.
  /// Public so a test can read it. `test/voice/transcript_reader_test.dart`
  /// fails the build on a word pointing at a **retired** category, which
  /// is the defect Phase F found here: ten of these aimed at `bills`
  /// after Phase E took that id out of every picker, so this reader
  /// filed a category the review screen could not show back.
  static const Map<String, String> categoryWords = {
    // Food
    'chakula': 'food',
    'chakula.': 'food',
    'food': 'food',
    'groceries': 'food',
    'manunuzi': 'shopping',
    'lunch': 'food',
    'chai': 'food',
    'mlo': 'food',
    'nyama': 'food',
    'mboga': 'food',
    // Transport
    'nauli': 'transport',
    'usafiri': 'transport',
    'transport': 'transport',
    'bajaji': 'transport',
    'daladala': 'transport',
    'taxi': 'transport',
    'bodaboda': 'transport',
    'mafuta': 'transport',
    'fuel': 'transport',
    // Power and water, then phone and data. These ten pointed at
    // `bills` until Release 2 Phase F. That id is `retired: true` — Phase
    // E took it out of every picker — so a review screen could not show
    // back what this reader had just filed, which is the one thing a
    // review screen is for.
    //
    // The **third** copy of this mistake: `categorize.py`'s seeded rules
    // were re-pointed by Phase E, `voice._CATEGORY_WORDS` by Phase F's
    // server half, and this map is the app's own. Destinations match
    // those, word for word.
    'umeme': 'utilities',
    'electricity': 'utilities',
    'maji': 'utilities',
    'water': 'utilities',
    'luku': 'utilities',
    'bill': 'utilities',
    'bills': 'utilities',
    'internet': 'internet',
    'vocha': 'internet',
    'airtime': 'internet',
    // The data bundle everybody actually buys. `vocha` and `airtime`
    // already point at internet and that is **correct** rather than a
    // mis-mapping: the catalogue has no `airtime` category, so internet
    // is the destination a picker can show.
    'bando': 'internet',
    // Insurance
    'bima': 'insurance',
    'insurance': 'insurance',
    // Housing
    'kodi': 'housing',
    'rent': 'housing',
    'nyumba': 'housing',
    'pango': 'housing',
    // Family. `mama` and `baba` are deliberately absent, as on the
    // server: they address a person as well as name one, and "Mama
    // Ntilie" is a food stall.
    'familia': 'family',
    'ndugu': 'family',
    'wazazi': 'family',
    'matanga': 'family',
    'harusi': 'family',
    // Health
    'dawa': 'health',
    'hospitali': 'health',
    'hospital': 'health',
    'health': 'health',
    'matibabu': 'health',
    // Education
    'ada': 'education',
    'shule': 'education',
    'school': 'education',
    'education': 'education',
    'books': 'education',
    // Shopping
    'nguo': 'shopping',
    'shopping': 'shopping',
    'clothes': 'shopping',
    'viatu': 'shopping',
    // Where the food was eaten, which is how the sentence is built.
    'mgahawani': 'food',
    'mgahawa': 'food',
    // Entertainment
    'burudani': 'entertainment',
    'entertainment': 'entertainment',
    'cinema': 'entertainment',
    'sinema': 'entertainment',
    // Income
    'mshahara': 'salary',
    'salary': 'salary',
    'wages': 'salary',
    'biashara': 'business',
    'business': 'business',
    'mauzo': 'business',
    'faida': 'business',
    'kamisheni': 'commission',
    'commission': 'commission',
    'mahindi': 'agriculture',
    'kilimo': 'agriculture',
    'mazao': 'agriculture',
    'shamba': 'agriculture',
    'freelance': 'freelance',
    'kazi': 'freelance',
    'zawadi': 'gift',
    'gift': 'gift',
  };

  static _CategoryMatch? _categoryIn(List<String> words, TransactionType type) {
    for (final word in words) {
      final id = categoryWords[word];
      if (id == null) continue;

      final category = TransactionCategories.find(id, type);
      // A word from the other side of the ledger is not a match: "salary"
      // in a sentence about spending says nothing about the category.
      if (category == null) continue;

      final spoken = word[0].toUpperCase() + word.substring(1);
      return _CategoryMatch(
        category: category,
        // Only worth repeating when the user's word adds something the
        // category label does not already say.
        // Compared against the id rather than a label: the label is
        // translated, and "chakula" should still count as the word the
        // category already says.
        description: spoken.toLowerCase() == category.id ? '' : spoken,
      );
    }
    return null;
  }

  // -------------------------------------------------------------- dates

  static const Map<String, int> _daysAgo = {
    'leo': 0,
    'today': 0,
    'jana': 1,
    'yesterday': 1,
    'juzi': 2,
  };

  /// Words that name a day without naming which one.
  ///
  /// "Last week" is a real thing to say and an impossible thing to file,
  /// so the date is marked for review rather than quietly set to today.
  static const Set<String> _vagueDates = {
    'wiki',
    'mwezi',
    'week',
    'month',
    'ago',
    'iliyopita',
    'jumatatu',
    'jumanne',
    'jumatano',
    'alhamisi',
    'ijumaa',
    'jumamosi',
    'jumapili',
    'monday',
    'tuesday',
    'wednesday',
    'thursday',
    'friday',
    'saturday',
    'sunday',
  };

  // ------------------------------------------- how it was paid, and to whom

  /// How money moved, keyed on the word that says so.
  ///
  /// Public, and held to `voice._METHOD_WORDS` by
  /// `tests/test_api_voice_plans.py` the way [categoryWords] is held to
  /// `voice._CATEGORY_WORDS`: two keyword maps disagreeing about one word
  /// is the defect rather than a near miss, and this one decides what a
  /// build with no backend shows on the review screen.
  static const Map<String, String> paymentWords = {
    'cash': 'cash',
    'taslimu': 'cash',
    'mpesa': 'mobile',
    'tigopesa': 'mobile',
    'halopesa': 'mobile',
    'airtel': 'mobile',
    'mixx': 'mobile',
    'card': 'card',
    'kadi': 'card',
    'visa': 'card',
    'mastercard': 'card',
    'benki': 'bank',
    'bank': 'bank',
    'transfer': 'bank',
    'uhamisho': 'bank',
  };

  /// Two-word spellings. "M-Pesa" tokenises to `m` + `pesa`, and neither
  /// half means anything on its own.
  static const Map<String, String> paymentPhrases = {
    'm pesa': 'mobile',
    'tigo pesa': 'mobile',
    'halo pesa': 'mobile',
    'airtel money': 'mobile',
    'mobile money': 'mobile',
    'pesa taslimu': 'cash',
    'fedha taslimu': 'cash',
    'bank transfer': 'bank',
    'benki uhamisho': 'bank',
  };

  static const Set<String> _methodLead = {
    'by',
    'via',
    'through',
    'using',
    'with',
    'kwa',
    'kupitia',
    'na',
  };

  static const Set<String> _methodFiller = {
    'my',
    'the',
    'a',
    'an',
    'yangu',
    'wangu',
    'ya',
  };

  /// The methods that only count when something introduced them.
  ///
  /// The server's `_METHOD_NEEDS_LEAD`, and the reason is the same there:
  /// *bank* and *transfer* already mean a movement between somebody's own
  /// holdings, so "nimetoa benki elfu hamsini" has to stay a withdrawal
  /// while "by bank transfer" becomes a method.
  static const Set<String> _methodNeedsLead = {
    'bank',
    'benki',
    'transfer',
    'uhamisho',
  };

  static _Paid? _methodIn(List<String> words) {
    var index = 0;
    while (index < words.length) {
      final pair = index + 1 < words.length
          ? '${words[index]} ${words[index + 1]}'
          : '';
      var found = paymentPhrases[pair];
      var width = 2;
      if (found == null) {
        found = paymentWords[words[index]];
        width = 1;
      }
      if (found == null) {
        index += 1;
        continue;
      }

      var start = index;
      var lead = false;
      while (start > 0 && _methodFiller.contains(words[start - 1])) {
        start -= 1;
      }
      if (start > 0 && _methodLead.contains(words[start - 1])) {
        start -= 1;
        lead = true;
      } else {
        start = index;
      }

      if (!lead &&
          words.sublist(index, index + width).any(_methodNeedsLead.contains)) {
        index += width;
        continue;
      }

      return _Paid(start: start, end: index + width, method: found);
    }
    return null;
  }

  /// Words that may introduce a merchant or a recipient.
  ///
  /// "Kwa" is here because the capital letter is — the server's reasoning,
  /// mirrored. It marks a purpose, a method and a rate as well as a place,
  /// and a capital separates those without a word list: *chakula* and
  /// *mwezi* are never capitalised mid-sentence and *Tanesco* is.
  static const Set<String> _merchantLead = {
    'at',
    'from',
    'to',
    'kwa',
    'kwenye',
    'kutoka',
    'dukani',
  };

  /// How far past the marker a name may start. The server's
  /// `MERCHANT_LOOKAHEAD`, held to it by a test.
  static const int _merchantLookahead = 2;

  /// Kiswahili's associative particles — "duka **la** Kariakoo", "shule
  /// **ya** Mlimani", "mama **wa** Neema".
  ///
  /// They carry no meaning of their own: they join a common noun to a
  /// name, which is the construction risk R114 named. Kiswahili only, as
  /// on the server — English's *of* is left out, and it is what stops "at
  /// the end **of** the month" reaching a capital further along.
  static const Set<String> _genitive = {
    'la',
    'ya',
    'wa',
    'za',
    'cha',
    'vya',
  };

  /// Whether the scan for a name may step over the word at [position].
  ///
  /// Not "step over anything": reaching past a word that means something
  /// is how a scan finds a capital belonging to a different clause. A
  /// word may be stepped over when it belongs to nothing else, or when it
  /// is part of the associative construction — a particle, or the noun
  /// immediately in front of one.
  static bool _steppable(List<String> words, int position) {
    if (!_claimed(words[position])) return true;
    if (_genitive.contains(words[position])) return true;
    final following = position + 1 < words.length ? words[position + 1] : '';
    return _genitive.contains(following);
  }

  /// Words that end a name without being part of it.
  static const Set<String> _merchantStop = {
    'for',
    'towards',
    'ajili',
    'then',
    'so',
  };

  /// Who the money went to, in the user's own words.
  ///
  /// Read only after a marker, from a word the speaker **capitalised**,
  /// and only from words no other reading claimed. Never invented:
  /// silence gives an empty string.
  ///
  /// The capital is risk R113's answer and it is the server's, measured
  /// there on forty sentences — a word list cannot separate a name from a
  /// noun, so "at the end of the month" produced a merchant called *end*.
  /// Mirrored here because this reader decides what a build with no
  /// backend shows, and a mock that reads a sentence differently from the
  /// server makes every such screen reviewable against behaviour that
  /// does not ship.
  ///
  /// [cased] must be [words] with the same slices removed — the payment
  /// method leaves before this runs — or a capital points at the wrong
  /// word. Different lengths read no name, which is the safe failure.
  static String _merchantIn(
    String text,
    List<String> words,
    List<String> cased,
  ) {
    if (cased.length != words.length) return '';

    bool isName(int position) =>
        cased[position].isNotEmpty &&
        cased[position][0].toUpperCase() == cased[position][0] &&
        cased[position][0].toLowerCase() != cased[position][0] &&
        !_claimed(words[position]);

    for (var index = 0; index < words.length; index += 1) {
      if (!_merchantLead.contains(words[index])) continue;

      var start = index + 1;
      while (start < words.length && _methodFiller.contains(words[start])) {
        start += 1;
      }

      int? begin;
      for (
        var position = start;
        position < words.length && position <= start + _merchantLookahead;
        position += 1
      ) {
        // The words stepped over have to earn it -- see [_steppable].
        if (position > start && !_steppable(words, position - 1)) break;
        if (isName(position)) {
          begin = position;
          break;
        }
      }
      if (begin == null) continue;

      final taken = <String>[];
      var position = begin;
      while (position < words.length && taken.length < 3 && isName(position)) {
        taken.add(words[position]);
        position += 1;
      }
      if (taken.isNotEmpty) return _asSpoken(text, taken);
    }
    return '';
  }

  static bool _claimed(String word) =>
      _spent.contains(word) ||
      _received.contains(word) ||
      categoryWords.containsKey(word) ||
      paymentWords.containsKey(word) ||
      _methodLead.contains(word) ||
      _merchantLead.contains(word) ||
      _merchantStop.contains(word) ||
      _daysAgo.containsKey(word) ||
      _vagueDates.contains(word) ||
      _scales.containsKey(word) ||
      _units.containsKey(word) ||
      _agreeingUnits.containsKey(word) ||
      _joiners.contains(word) ||
      _spanDays.containsKey(word) ||
      _spanMonths.containsKey(word) ||
      _repetition.contains(word) ||
      _spanLead.contains(word) ||
      _digitsIn(word) != null;

  // ------------------------------------------------- budgets and goals

  /// What [transcript] appears to say about a spending limit.
  ///
  /// One language behind the server's reader, like the rest of this
  /// class: the same shape of answer from a smaller vocabulary.
  static SpokenBudget readBudget(VoiceTranscript transcript, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final words = _tokenise(transcript.text);
    final uncertain = <VoiceField>{};

    // The span leaves first. A duration is made of numbers and
    // [_amountIn] adds up the number groups it finds, so "laki tatu kwa
    // miezi sita" would otherwise be three hundred thousand and six.
    final span = _spanIn(words);
    final money = _without(words, span);

    final limit = _amountIn(money);
    if (limit == null || limit <= 0) uncertain.add(VoiceField.amount);

    final overall = words.any(_overallWords.contains);
    final match = overall
        ? null
        : _categoryIn(money, TransactionType.expense);
    if (!overall && match == null) uncertain.add(VoiceField.category);

    return SpokenBudget(
      transcript: transcript,
      draft: BudgetDraft(
        kind: overall ? BudgetKind.overall : BudgetKind.category,
        limitMinorUnits: limit != null && limit > 0 ? limit : null,
        categoryId: match?.category.id,
        month: _monthIn(words, today),
      ),
      uncertain: uncertain,
    );
  }

  /// What [transcript] appears to say about something being saved for.
  static SpokenGoal readGoal(VoiceTranscript transcript, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final words = _tokenise(transcript.text);
    final uncertain = <VoiceField>{};

    final span = _spanIn(words);
    final money = _without(words, span);

    final target = _amountIn(money);
    if (target == null || target <= 0) uncertain.add(VoiceField.target);

    final name = _nameIn(transcript.text, money);
    if (name.isEmpty) uncertain.add(VoiceField.name);

    var deadline = _deadlineFrom(span, today);
    if (deadline == null && words.any(_vagueSpans.contains)) {
      uncertain.add(VoiceField.deadline);
    }

    return SpokenGoal(
      transcript: transcript,
      draft: GoalDraft(
        name: name,
        targetMinorUnits: target != null && target > 0 ? target : null,
        targetDate: deadline,
      ),
      uncertain: uncertain,
      // A name that was found is *placed*, never certain — D402. The
      // server says so with `confidence.name == 'medium'`; here it is
      // simply whether one was found at all.
      nameWasPlaced: name.isNotEmpty,
    );
  }

  static const Set<String> _overallWords = {
    'overall',
    'total',
    'jumla',
    'yote',
  };

  static const Map<String, int> _spanDays = {
    'siku': 1,
    'day': 1,
    'days': 1,
    'wiki': 7,
    'week': 7,
    'weeks': 7,
  };

  static const Map<String, int> _spanMonths = {
    'mwezi': 1,
    'miezi': 1,
    'month': 1,
    'months': 1,
    'mwaka': 12,
    'miaka': 12,
    'year': 12,
    'years': 12,
  };

  /// Kiswahili agrees a number with the class of the noun it counts, and
  /// a duration is where this reader meets the agreeing forms. [_units]
  /// holds the citation forms, which is right for money: a shilling
  /// takes *mbili*, a year takes *miwili*.
  static const Map<String, int> _agreeingUnits = {
    'mmoja': 1,
    'miwili': 2,
    'mitatu': 3,
    'minne': 4,
    'mitano': 5,
    'minane': 8,
  };

  static const Set<String> _spanLead = {
    'within',
    'in',
    'for',
    'next',
    'by',
    'ndani',
    'ya',
    'kwa',
  };

  /// A span introduced by one of these says *how often*, not *by when*.
  static const Set<String> _repetition = {'kila', 'every', 'each', 'per', 'a'};

  static const Set<String> _vagueSpans = {
    'soon',
    'eventually',
    'someday',
    'mwakani',
    'baadaye',
  };

  static const Set<String> _thisMonth = {'this', 'huu', 'sasa'};
  static const Set<String> _nextMonth = {'next', 'ujao', 'kesho'};

  static bool _isNumberWord(String word) =>
      _units.containsKey(word) ||
      _agreeingUnits.containsKey(word) ||
      _digitsIn(word) != null;

  /// A plain counting number — no scales, no currency.
  static int? _plainNumber(List<String> run) {
    var total = 0;
    var seen = false;
    for (final word in run) {
      if (_joiners.contains(word)) continue;
      final value =
          _agreeingUnits[word] ?? _units[word] ?? _digitsIn(word);
      if (value == null) return null;
      total += value;
      seen = true;
    }
    return seen ? total : null;
  }

  /// Whether the word at [index] names a particular month rather than a
  /// length of time. "mwezi huu" is December, not one month.
  static bool _qualifiedMonth(List<String> words, int index) {
    if (!const {'mwezi', 'miezi', 'month', 'months'}.contains(words[index])) {
      return false;
    }
    final neighbours = <String>{
      if (index > 0) words[index - 1],
      if (index + 1 < words.length) words[index + 1],
    };
    return neighbours.any(_thisMonth.contains) ||
        neighbours.any(_nextMonth.contains);
  }

  static _Span? _spanIn(List<String> words) {
    for (var index = 0; index < words.length; index++) {
      final word = words[index];
      final perDay = _spanDays[word];
      final perMonth = _spanMonths[word];
      if (perDay == null && perMonth == null) continue;
      if (_qualifiedMonth(words, index)) continue;

      var start = index;
      while (start > 0 &&
          (_isNumberWord(words[start - 1]) ||
              _joiners.contains(words[start - 1]))) {
        start--;
      }
      var before = words.sublist(start, index);
      while (before.isNotEmpty && _joiners.contains(before.first)) {
        start++;
        before = before.sublist(1);
      }
      // A number sitting on a scale word belongs to the amount: in "laki
      // nne mwezi huu" the *nne* multiplies the laki.
      if (before.isNotEmpty && start > 0 && _scales.containsKey(words[start - 1])) {
        start = index;
        before = const [];
      }

      var end = index + 1;
      while (end < words.length &&
          (_isNumberWord(words[end]) || _joiners.contains(words[end]))) {
        end++;
      }
      while (end - 1 > index && _joiners.contains(words[end - 1])) {
        end--;
      }
      final after = words.sublist(index + 1, end);

      final kiswahili = const {
        'siku',
        'wiki',
        'mwezi',
        'miezi',
        'mwaka',
        'miaka',
      }.contains(word);
      final count =
          _plainNumber(kiswahili ? after : before) ??
          _plainNumber(kiswahili ? before : after) ??
          1;

      if (before.isEmpty) start = index;
      if (after.isEmpty) end = index + 1;

      var rhythm = false;
      while (start > 0 &&
          (_spanLead.contains(words[start - 1]) ||
              _repetition.contains(words[start - 1]))) {
        start--;
        if (_repetition.contains(words[start])) rhythm = true;
      }

      return _Span(
        start: start,
        end: end,
        days: perDay == null ? 0 : perDay * count,
        months: perMonth == null ? 0 : perMonth * count,
        isRhythm: rhythm,
      );
    }
    return null;
  }

  static List<String> _without(List<String> words, _Span? span) {
    if (span == null) return words;
    return [...words.sublist(0, span.start), ...words.sublist(span.end)];
  }

  static DateTime? _deadlineFrom(_Span? span, DateTime today) {
    if (span == null || span.isRhythm) return null;
    if (span.months > 0) {
      // Clamped into the month it lands in: one month from 31 January is
      // 28 February, never 3 March.
      final index = today.year * 12 + (today.month - 1) + span.months;
      final year = index ~/ 12;
      final month = index % 12 + 1;
      final lastDay = DateTime(year, month + 1, 0).day;
      return DateTime(year, month, today.day < lastDay ? today.day : lastDay);
    }
    if (span.days > 0) return today.add(Duration(days: span.days));
    return null;
  }

  static String? _monthIn(List<String> words, DateTime today) {
    for (var index = 0; index < words.length; index++) {
      if (!_qualifiedMonth(words, index)) continue;
      final neighbours = <String>{
        if (index > 0) words[index - 1],
        if (index + 1 < words.length) words[index + 1],
      };
      if (neighbours.any(_nextMonth.contains)) {
        final year = today.month == 12 ? today.year + 1 : today.year;
        final month = today.month == 12 ? 1 : today.month + 1;
        return '${year.toString().padLeft(4, '0')}-'
            '${month.toString().padLeft(2, '0')}';
      }
      return '${today.year.toString().padLeft(4, '0')}-'
          '${today.month.toString().padLeft(2, '0')}';
    }
    return null;
  }

  /// Words that are never part of a goal's name, trimmed from its
  /// **edges** and never from the middle.
  ///
  /// Edges only is the whole trick, and it is the server's measurement
  /// rather than a guess: *ya* is structural in front of an amount
  /// (*akiba ya milioni mbili*) and part of the phrase inside a name
  /// (*ada ya shule*), and a word list applied anywhere in the sentence
  /// cannot tell those apart.
  static const Set<String> _notAName = {
    'save', 'saving', 'savings', 'goal', 'target', 'of', 'i', 'want', 'to',
    'put', 'aside', 'need', 'my', 'money', 'shillings', 'a', 'an',
    'nataka', 'kuweka', 'kujiwekea', 'akiba', 'lengo', 'la', 'langu', 'ya',
    'ni', 'na', 'pesa', 'shilingi', 'within', 'in', 'by', 'ndani', 'kwa',
  };

  /// Longest first, so "kwa ajili ya" is tried before the "kwa" in it.
  static const List<String> _purpose = [
    'kwa ajili ya',
    'kwa ajili',
    'towards',
    'for',
    'kwa',
  ];

  static List<String> _trimmed(List<String> words) {
    bool filler(String word) =>
        _notAName.contains(word) ||
        _units.containsKey(word) ||
        _agreeingUnits.containsKey(word) ||
        _scales.containsKey(word) ||
        _vagueSpans.contains(word) ||
        _digitsIn(word) != null;

    var kept = [...words];
    while (kept.isNotEmpty && filler(kept.first)) {
      kept = kept.sublist(1);
    }
    while (kept.isNotEmpty && filler(kept.last)) {
      kept = kept.sublist(0, kept.length - 1);
    }
    return kept;
  }

  static String _nameIn(String text, List<String> words) {
    final spoken = words.join(' ');

    for (final marker in _purpose) {
      final found = RegExp(
        '(?:^|\\s)${RegExp.escape(marker)}\\s',
      ).firstMatch(spoken);
      if (found == null) continue;
      final tail = _trimmed(spoken.substring(found.end).split(' '));
      if (tail.isNotEmpty) return _asSpoken(text, tail);
    }

    final whole = _trimmed(words);
    return whole.isEmpty ? '' : _asSpoken(text, whole);
  }

  /// The user's own capitals and punctuation back, where they can be
  /// found. Joined on any run of non-word characters rather than on
  /// whitespace, because the tokeniser turns "my sister's wedding" into
  /// three words and the apostrophe is still in the sentence.
  static String _asSpoken(String text, List<String> tokens) {
    final pattern = tokens.map(RegExp.escape).join(r'\W+');
    final found = RegExp(pattern, caseSensitive: false).firstMatch(text);
    return found?.group(0) ?? tokens.join(' ');
  }

  // -------------------------------------------------------------- dates

  static DateTime? _dateIn(List<String> words, DateTime today) {
    final midnight = DateTime(today.year, today.month, today.day);

    for (final word in words) {
      final ago = _daysAgo[word];
      if (ago != null) return midnight.subtract(Duration(days: ago));
    }

    for (final word in words) {
      if (_vagueDates.contains(word)) return null;
    }

    // Nothing about time was said at all, which almost always means now.
    return midnight;
  }
}

class _CategoryMatch {
  const _CategoryMatch({required this.category, required this.description});

  final TransactionCategory category;
  final String description;
}

/// How money moved, and the words that said so.
class _Paid {
  const _Paid({required this.start, required this.end, required this.method});

  final int start;
  final int end;
  final String method;
}

/// A duration found in a sentence, and where it sat in the words.
class _Span {
  const _Span({
    required this.start,
    required this.end,
    this.days = 0,
    this.months = 0,
    this.isRhythm = false,
  });

  final int start;
  final int end;
  final int days;
  final int months;

  /// Whether it says how often rather than by when.
  final bool isRhythm;
}
