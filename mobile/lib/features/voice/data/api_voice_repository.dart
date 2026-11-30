import '../../../core/api/api_client.dart';
import '../../transactions/domain/transaction.dart';
import '../../transactions/domain/transaction_draft.dart';
import '../domain/voice_extraction.dart';
import '../domain/voice_language.dart';
import '../domain/voice_repository.dart';

import '../../../core/l10n/date_labels.dart';
import '../../../core/l10n/strings.dart';

/// Reading a transcript, on the server.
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
/// The endpoint cannot create a transaction, and neither can this. What
/// comes back is a suggestion the user reviews, corrects and confirms;
/// the save is a separate request they make from the review screen.
class ApiVoiceRepository implements VoiceRepository {
  ApiVoiceRepository({
    required this.client,
    required this.now,
    AppStrings? strings,
  }) : strings = strings ?? DateLabels.fallback.strings;

  final ApiClient client;
  final DateTime Function() now;

  /// What to say when the server cannot be reached, or when there was
  /// nothing to send it. A repository that threw an English sentence
  /// into a Kiswahili screen is the half-translated state this project
  /// treats as worse than no translation at all.
  final AppStrings strings;

  static const String _path = '/voice/transactions/extract/';

  @override
  Future<VoiceExtraction> extract(VoiceTranscript transcript) async {
    if (transcript.isEmpty) {
      throw VoiceFailure(strings.voiceErrorNothingHeard);
    }

    final Map<String, dynamic> body;
    try {
      body = await client.post(_path, {
        'transcription': transcript.text,
        if (!transcript.language.isAutomatic)
          'language': transcript.language.subtag,
        // The device's date, so "today" and "yesterday" mean the user's
        // day rather than the server's.
        'today': _dateOnly(now()),
      });
    } on ApiRejected catch (rejection) {
      // A refusal names a field and carries a sentence meant for the
      // user; the screen shows it rather than a status code.
      throw VoiceFailure(
        rejection.forField('transcription') ??
            rejection.forField('language') ??
            rejection.message,
      );
    } on ApiUnreachable {
      throw VoiceFailure(strings.voiceErrorUnreachable);
    }

    return _extractionFrom(body, transcript);
  }

  VoiceExtraction _extractionFrom(
    Map<String, dynamic> body,
    VoiceTranscript spoken,
  ) {
    final row = body['transaction'] as Map<String, dynamic>? ?? const {};

    return VoiceExtraction(
      transcript: spoken.copyWith(
        // The server reports which language it read the sentence as,
        // which with Automatic is the part it had to work out.
        language: VoiceLanguage.fromSubtag('${body['language']}'),
      ),
      draft: TransactionDraft(
        type: _typeFrom(row['type']),
        magnitudeMinorUnits: _intOrNull(row['amount_minor']),
        categoryId: row['category'] as String?,
        categoryLabel: row['category_label'] as String?,
        date: _dateFrom(row['date']) ?? now(),
        description: '${row['description'] ?? ''}',
      ),
      // The server decided what it is unsure about. Re-deciding here
      // would be a second opinion formed with less information.
      uncertain: _fieldsFrom(body['uncertain']),
      questions: _questionsFrom(body['questions']),
      warnings: [
        for (final warning in (body['warnings'] as List<Object?>? ?? const []))
          '$warning',
      ],
      // Disclosed, not assumed: a user is entitled to know whether the
      // sentence they spoke left the server that read it.
      textLeftServer: body['text_left_server'] == true,
    );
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
  };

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
}
