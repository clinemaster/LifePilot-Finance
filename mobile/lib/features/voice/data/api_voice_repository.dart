import '../../../core/api/api_client.dart';
import '../../budgets/domain/budget.dart';
import '../../budgets/domain/budget_draft.dart';
import '../../savings/domain/goal_draft.dart';
import '../../transactions/domain/transaction.dart';
import '../../transactions/domain/transaction_draft.dart';
import '../domain/interpreted.dart';
import '../domain/spoken_plan.dart';
import '../domain/voice_extraction.dart';
import '../domain/voice_language.dart';
import '../domain/voice_repository.dart';

import '../../../core/l10n/date_labels.dart';
import '../../../core/l10n/strings.dart';

/// Reading a transcript, on the server — a transaction, a budget or a goal.
///
/// ## Text goes out; audio never does
///
/// The phone's own recogniser turns speech into words, and only those
/// words are posted. No audio leaves the device, and nothing is stored:
/// the server reads the sentence, answers, and keeps none of it.
///
/// ## Every figure arrives read
///
/// The amount, the side of the ledger, the category and the day are
/// worked out in Python — "elfu arobaini na tano" is 45,000, and that is
/// arithmetic on an amount, which Architecture Rule 1 keeps out of the
/// app. This class maps a response onto a draft and does no reasoning of
/// its own.
///
/// ## Nothing here saves anything
///
/// None of the three endpoints can create anything, and neither can
/// this. What comes back is a suggestion the user reviews, corrects and
/// confirms; the save is a separate request they make from the review
/// screen.
class ApiVoiceRepository implements VoiceRepository {
  ApiVoiceRepository({
    required this.client,
    required this.now,
    required this.currency,
    AppStrings? strings,
  }) : strings = strings ?? DateLabels.fallback.strings;

  final ApiClient client;
  final DateTime Function() now;

  /// The account's own currency, as an ISO code.
  ///
  /// Phase 3, §3: *do not assume all spoken amounts are in TZS; use the
  /// user's selected currency unless the user explicitly specifies
  /// another.* The server has taken a `currency` since Release 2 Phase L
  /// and **this app never sent one**, so every spoken amount was read as
  /// shillings whatever the profile said — a Kenyan account's *"I spent
  /// forty five thousand"* came back as TZS 45,000.
  ///
  /// A function rather than a value so the repository does not have to be
  /// rebuilt when somebody changes their currency mid-session.
  final String Function() currency;

  /// What to say when the server cannot be reached, or when there was
  /// nothing to send it. A repository that threw an English sentence
  /// into a Kiswahili screen is the half-translated state this project
  /// treats as worse than no translation at all.
  final AppStrings strings;

  static const String _path = '/voice/transactions/extract/';
  static const String _budgetPath = '/voice/budgets/extract/';
  static const String _goalPath = '/voice/goals/extract/';
  static const String _interpretPath = '/voice/interpret/';

  @override
  Future<VoiceExtraction> extract(VoiceTranscript transcript) async =>
      _extractionFrom(await _read(_path, transcript), transcript);

  VoiceExtraction _extractionFrom(
    Map<String, dynamic> body,
    VoiceTranscript spoken,
  ) {
    final row = body['transaction'] as Map<String, dynamic>? ?? const {};

    return VoiceExtraction(
      // The server reports which language it read the sentence as, which
      // with Automatic is the part it had to work out.
      transcript: _spoken(spoken, body),
      draft: TransactionDraft(
        type: _typeFrom(row['type']),
        magnitudeMinorUnits: _intOrNull(row['amount_minor']),
        categoryId: row['category'] as String?,
        categoryLabel: row['category_label'] as String?,
        date: _dateFrom(row['date']) ?? now(),
        description: '${row['description'] ?? ''}',
        // Release 2 Phase G. Carried onto the draft so the review screen
        // can show them and the save can keep them -- a field shown and
        // then dropped is the shape this project keeps refusing.
        notes: '${row['notes'] ?? ''}',
        merchant: '${row['merchant'] ?? ''}',
        paymentMethodId: row['payment_method'] == null
            ? null
            : '${row['payment_method']}',
        paymentMethodLabel: row['payment_method_label'] == null
            ? null
            : '${row['payment_method_label']}',
      ),
      // The server decided what it is unsure about. Re-deciding here
      // would be a second opinion formed with less information.
      uncertain: _fieldsFrom(body['uncertain']),
      questions: _questionsFrom(body['questions']),
      warnings: _warningsFrom(body['warnings']),
      // Disclosed, not assumed: a user is entitled to know whether the
      // sentence they spoke left the server that read it.
      textLeftServer: body['text_left_server'] == true,
      // What the server itself says about how sure it is, read rather
      // than recomputed. This is what the trusted-save setting gates on
      // (Release 2 Phase G): `requires_review` is a constant and stays
      // one, because it is the **server** declining to authorise a save
      // it did not watch anybody approve. Whether to skip the review is
      // a device setting, and the thing it is allowed to consult is the
      // server's own judgement.
      isConfident: _confidenceFrom(body) == 'high',
    );
  }

  static String _confidenceFrom(Map<String, dynamic> body) {
    final confidence = body['confidence'] as Map<String, dynamic>? ?? const {};
    return '${confidence['overall'] ?? ''}';
  }

  static TransactionType? _typeFrom(Object? value) => switch (value) {
    'expense' => TransactionType.expense,
    'income' => TransactionType.income,
    _ => null,
  };

  static Set<VoiceField> _fieldsFrom(Object? value) => {
    for (final name in (value as List<Object?>? ?? const []))
      ?_byName['$name'],
  };

  static Map<VoiceField, String> _questionsFrom(Object? value) {
    final sent = value as Map<String, dynamic>? ?? const {};
    return {
      for (final entry in sent.entries)
        ?_byName[entry.key]: '${entry.value}',
    };
  }

  static const Map<String, VoiceField> _byName = {
    'type': VoiceField.type,
    'amount': VoiceField.amount,
    'category': VoiceField.category,
    'date': VoiceField.date,
    'description': VoiceField.description,
    'currency': VoiceField.currency,
    'name': VoiceField.name,
    'target': VoiceField.target,
    'deadline': VoiceField.deadline,
    'month': VoiceField.month,
  };
  // Deliberately no entry for `merchant` or `payment_method`. Neither is
  // ever marked uncertain -- a method is a closed vocabulary and a
  // merchant nobody mentioned is a transaction with no merchant -- so an
  // enum member for each would bring a question string nothing ever
  // shows, which is the dead-key shape `translations_test.dart` exists to
  // fail. An unknown name here is dropped, so a provider that started
  // marking one would be ignored rather than crash.


  @override
  Future<SpokenBudget> extractBudget(VoiceTranscript transcript) async {
    return _budgetFrom(await _read(_budgetPath, transcript), transcript);
  }

  /// One `budget` payload, read.
  ///
  /// Shared with `interpret`, which answers with the same shape because the
  /// server delegates to the same reader. A second mapper would be a second
  /// place to get `month: null` right, and that null is the difference
  /// between a budget that stands every month and one pinned to this one.
  SpokenBudget _budgetFrom(
    Map<String, dynamic> body,
    VoiceTranscript transcript,
  ) {
    final row = body['budget'] as Map<String, dynamic>? ?? const {};

    return SpokenBudget(
      transcript: _spoken(transcript, body),
      draft: BudgetDraft(
        // `category` when the server does not say, which is what it
        // sends for a sentence that named no category — the budget is a
        // category one whose category has still to be chosen (D403).
        kind: _kindFrom(row['budget_type']),
        limitMinorUnits: _intOrNull(row['amount_minor']),
        currency: row['currency'] as String?,
        categoryId: row['category'] as String?,
        categoryLabel: row['category_label'] as String?,
        // Null stays null: a budget that stands every month. Defaulting
        // it to the current month here would quietly turn every spoken
        // budget into a one-month one.
        month: row['month'] as String?,
      ),
      uncertain: _fieldsFrom(body['uncertain']),
      questions: _questionsFrom(body['questions']),
      warnings: _warningsFrom(body['warnings']),
      textLeftServer: body['text_left_server'] == true,
    );
  }

  @override
  Future<SpokenGoal> extractGoal(VoiceTranscript transcript) async {
    return _goalFrom(await _read(_goalPath, transcript), transcript);
  }

  /// One `goal` payload, read. Shared with `interpret`; see `_budgetFrom`.
  SpokenGoal _goalFrom(
    Map<String, dynamic> body,
    VoiceTranscript transcript,
  ) {
    final row = body['goal'] as Map<String, dynamic>? ?? const {};
    final confidence =
        body['confidence'] as Map<String, dynamic>? ?? const {};

    return SpokenGoal(
      transcript: _spoken(transcript, body),
      draft: GoalDraft(
        name: '${row['name'] ?? ''}',
        targetMinorUnits: _intOrNull(row['target_minor']),
        currency: row['currency'] as String?,
        // Null is not a gap. A goal with no date is a goal all the same,
        // so this is never filled in with today the way a transaction's
        // date is.
        targetDate: _dateFrom(row['target_date']),
      ),
      uncertain: _fieldsFrom(body['uncertain']),
      questions: _questionsFrom(body['questions']),
      warnings: _warningsFrom(body['warnings']),
      textLeftServer: body['text_left_server'] == true,
      // Read from the server's own judgement rather than inferred from
      // the name being non-empty: *placed* is a level the server decides
      // and this class does no reasoning of its own.
      nameWasPlaced: confidence['name'] == 'medium',
    );
  }

  /// The one request all three readings make.
  ///
  /// Written once because the parts that are easy to get subtly wrong —
  /// the device's date, the language subtag, which field a refusal names,
  /// and the sentence shown when the server cannot be reached — are the
  /// same for all three, and three copies would be three places for the
  /// Kiswahili one to go missing from.
  Future<Map<String, dynamic>> _read(
    String path,
    VoiceTranscript transcript,
  ) async {
    if (transcript.isEmpty) {
      throw VoiceFailure(strings.voiceErrorNothingHeard);
    }

    try {
      return await client.post(path, {
        'transcription': transcript.text,
        if (!transcript.language.isAutomatic)
          'language': transcript.language.subtag,
        'today': _dateOnly(now()),
        // What the sentence says still wins — `voice._currency_in` prefers
        // a currency named out loud over this one — so sending it is what
        // makes *"I spent forty five thousand"* read in the account's own
        // money and *"forty five thousand shillings"* read in shillings.
        'currency': currency(),
      });
    } on ApiRejected catch (rejection) {
      throw VoiceFailure(
        rejection.forField('transcription') ??
            rejection.forField('language') ??
            rejection.message,
      );
    } on ApiUnreachable {
      throw VoiceFailure(strings.voiceErrorUnreachable);
    }
  }

  VoiceTranscript _spoken(VoiceTranscript sent, Map<String, dynamic> body) =>
      sent.copyWith(language: VoiceLanguage.fromSubtag('${body['language']}'));

  static BudgetKind _kindFrom(Object? value) => switch (value) {
    'overall' => BudgetKind.overall,
    _ => BudgetKind.category,
  };

  static List<String> _warningsFrom(Object? value) => [
    for (final warning in (value as List<Object?>? ?? const [])) '$warning',
  ];

  static int? _intOrNull(Object? value) => switch (value) {
    final int number => number,
    final String text => int.tryParse(text),
    _ => null,
  };

  static DateTime? _dateFrom(Object? value) {
    if (value is! String || value.isEmpty) return null;
    return DateTime.tryParse(value);
  }

  static String _dateOnly(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';

  @override
  Future<Interpreted> interpret(VoiceTranscript transcript) async {
    final body = await _read(_interpretPath, transcript);
    final intent = SpokenIntent.fromWire(body['intent']);
    final said = '${body['transcription'] ?? transcript.text}';

    // Each branch reuses the mapper the matching endpoint already has, which
    // is the whole reason the server answers with those shapes: a client
    // that handles `/voice/transactions/extract/` handles this too, so the
    // review screens are reused rather than rewritten.
    return switch (intent) {
      SpokenIntent.transaction => Interpreted(
        intent: intent,
        transcription: said,
        transaction: _extractionFrom(body, transcript),
      ),
      SpokenIntent.budget => Interpreted(
        intent: intent,
        transcription: said,
        budget: _budgetFrom(body, transcript),
      ),
      SpokenIntent.goal => Interpreted(
        intent: intent,
        transcription: said,
        goal: _goalFrom(body, transcript),
      ),
      SpokenIntent.note || SpokenIntent.reminder => Interpreted(
        intent: intent,
        transcription: said,
        note: _noteFrom(body),
      ),
      // A question is handed back unread: the assistant answers it, through
      // its own endpoint and its own allowance. §11 asks that speech costs
      // and AI costs stay distinguishable, and two endpoints is how.
      SpokenIntent.question ||
      SpokenIntent.unknown => Interpreted(intent: intent, transcription: said),
    };
  }

  SpokenNoteDraft? _noteFrom(Map<String, dynamic> body) {
    final row = body['note'];
    if (row is! Map) return null;

    final note = row.cast<String, Object?>();
    return SpokenNoteDraft(
      title: '${note['title'] ?? ''}',
      body: '${note['body'] ?? ''}',
      remindOn: _dayFrom(note['remind_on']),
      remindAt: _hourFrom(note['remind_at']),
      unclear: switch (body['unclear']) {
        final List<Object?> reasons => [for (final one in reasons) '$one'],
        _ => const [],
      },
    );
  }

  /// `2026-12-17` as a date, with no time on it.
  static DateTime? _dayFrom(Object? value) {
    if (value is! String || value.isEmpty) return null;
    return DateTime.tryParse(value);
  }

  /// `10:00` as a duration into the day.
  ///
  /// Not a `TimeOfDay`: that is a Material type and this is domain code,
  /// which `FLUTTER_ARCHITECTURE.md`'s §1 keeps apart — and a `Duration`
  /// composes with a date without either of them knowing about a widget.
  static Duration? _hourFrom(Object? value) {
    if (value is! String) return null;
    final parts = value.split(':');
    if (parts.length < 2) return null;

    final hours = int.tryParse(parts[0]);
    final minutes = int.tryParse(parts[1]);
    if (hours == null || minutes == null) return null;

    return Duration(hours: hours, minutes: minutes);
  }
}
