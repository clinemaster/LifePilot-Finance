import 'spoken_plan.dart';
import 'voice_extraction.dart';

/// What a spoken sentence turned out to be about.
///
/// Phase 3, §2's Stage B on this side of the wire. `POST /voice/interpret/`
/// answers with an intent and the reading for that intent, and this is that
/// answer as one value a screen can switch on.
///
/// ## Why one class rather than six
///
/// A sealed hierarchy would be tidier Dart and worse here: every screen
/// that reads this has to handle *the intent it wanted* and *everything
/// else*, and the everything-else branch is the same three lines in each —
/// tell the user what was heard and offer the right destination. One class
/// with nullable readings keeps that branch in one place, and the `is`
/// checks a sealed type would give are replaced by [intent], which is the
/// server's own word for it.
///
/// ## Nothing here is a record
///
/// Every field is a **suggestion**. The user reviews it on the screen the
/// intent routes to, edits it, and saves it themselves — which validates
/// everything again, on its own account. That separation is §2's Stage C
/// and the whole safety property of the feature: a voice path that could
/// write is one mis-hearing away from filing money nobody meant to file.
enum SpokenIntent {
  transaction,
  budget,
  goal,
  note,
  reminder,
  question,

  /// The sentence carried no cue the server recognised.
  ///
  /// **Not an error.** The app offers the choice in a tap, which is cheaper
  /// for somebody than cancelling a form they did not want — the server's
  /// `intent.read` makes the same decision for the same reason.
  unknown;

  static SpokenIntent fromWire(Object? value) => switch ('$value') {
    'transaction' => SpokenIntent.transaction,
    'budget' => SpokenIntent.budget,
    'goal' => SpokenIntent.goal,
    'note' => SpokenIntent.note,
    'reminder' => SpokenIntent.reminder,
    'question' => SpokenIntent.question,
    _ => SpokenIntent.unknown,
  };

  /// Whether this intent produces a record somebody has to confirm.
  ///
  /// False for a question, which is answered rather than saved, and for
  /// `unknown`, which is a choice rather than a draft.
  bool get isDraft => switch (this) {
    SpokenIntent.question || SpokenIntent.unknown => false,
    _ => true,
  };
}

/// A note or a reminder, as the server read it.
///
/// One class for both, because the difference is a time and not a form: a
/// reminder is a note with [remindOn] set, which is the owner's decision for
/// this phase — there is no Tasks module and §1 forbids duplicating one that
/// does not exist.
class SpokenNoteDraft {
  const SpokenNoteDraft({
    required this.title,
    required this.body,
    this.remindOn,
    this.remindAt,
    this.unclear = const [],
  });

  /// The sentence with its lead-in removed: *"Remind me to submit the
  /// report on Monday"* titles as *"Submit the report"*.
  final String title;

  /// Every word that was said. Nothing is dropped to make a title, so a
  /// user who disagrees with the shortening still has what they said.
  final String body;

  final DateTime? remindOn;

  /// The hour, where one was said. Separate from [remindOn] because *"on
  /// Monday"* has a day and no hour, and inventing one would be the guess
  /// §5 asks to be put to the user instead.
  final Duration? remindAt;

  /// What the server could not settle — an ambiguous hour, an assumed week.
  /// §5's *if a date or time is ambiguous, ask the user to clarify*, and
  /// this is what the screen asks about.
  final List<String> unclear;

  /// The two halves put together, where there is enough of them.
  ///
  /// A date with no hour is nine in the morning, which is a **product**
  /// decision rather than a reading: the server deliberately did not invent
  /// an hour, and somewhere has to choose one before a notification can be
  /// laid. Nine is the start of a working day and is visible on the
  /// confirmation screen, where it can be changed in a tap.
  DateTime? get remindWhen {
    final day = remindOn;
    if (day == null) return null;

    final hour = remindAt ?? const Duration(hours: 9);
    return DateTime(
      day.year,
      day.month,
      day.day,
    ).add(hour);
  }

  bool get hasReminder => remindOn != null;
}

/// One sentence, read.
class Interpreted {
  const Interpreted({
    required this.intent,
    required this.transcription,
    this.transaction,
    this.budget,
    this.goal,
    this.note,
  });

  const Interpreted.unknown(this.transcription)
    : intent = SpokenIntent.unknown,
      transaction = null,
      budget = null,
      goal = null,
      note = null;

  final SpokenIntent intent;

  /// What was heard, word for word, whatever the intent. Always present:
  /// a screen that cannot place a sentence still has to be able to show it.
  final String transcription;

  final VoiceExtraction? transaction;
  final SpokenBudget? budget;
  final SpokenGoal? goal;
  final SpokenNoteDraft? note;

  /// Whether this reading has something to confirm.
  ///
  /// An intent with no reading behind it is a server that answered an
  /// intent this build does not know how to draw — additive, like every
  /// other unknown value in this app, and handled as *unknown* rather than
  /// as an error.
  bool get hasDraft => switch (intent) {
    SpokenIntent.transaction => transaction != null,
    SpokenIntent.budget => budget != null,
    SpokenIntent.goal => goal != null,
    SpokenIntent.note || SpokenIntent.reminder => note != null,
    _ => false,
  };
}
