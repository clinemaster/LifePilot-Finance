import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/platform/diagnostics.dart';
import '../../../../core/router/routes.dart';
import '../../../notes/presentation/providers/note_editor.dart';
import '../../domain/interpreted.dart';
import '../../domain/voice_extraction.dart';
import '../providers/dictation.dart';
import '../providers/voice_providers.dart';
import 'dictation_sheet.dart';

/// Speaking a note or a reminder into existence.
///
/// Phase 3, §4 and §5. Three steps, and each is something that already
/// exists:
///
/// 1. **The dictation sheet** hears the sentence (Phase 2).
/// 2. **`POST /voice/interpret/`** reads what it is about (Phase 3's
///    Stage B).
/// 3. **The note editor** shows it for review, and the user saves it
///    themselves.
///
/// So there is no new confirmation screen, which is §1's instruction and
/// §2's Stage C at the same time: the editor already displays a title, a
/// body and a reminder, already lets them be edited, and already saves
/// through the Notepad's own API with its own validation. A screen of this
/// feature's own would have been a second note form to keep in step.
///
/// ## Nothing is created before the editor opens
///
/// The route is `/notes/new`, which creates nothing — the editor holds a
/// draft until somebody saves. So a user who speaks a sentence, reads it and
/// backs out has created nothing at all, which is the prohibition §3 and §5
/// both rest on.
///
/// ## And a sentence that is not a note says so
///
/// `interpret` can answer `transaction`, `goal`, `question` or nothing for a
/// sentence spoken here, because somebody standing in the Notepad may still
/// say *"I spent twenty thousand on fuel"*. Rather than filing that as a
/// note titled with an expense, this says what it heard and offers the
/// screen that belongs — one tap, and nothing written in the wrong place.
class SpokenNoteButton extends ConsumerWidget {
  const SpokenNoteButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Absent where the server cannot do speech, like every other microphone
    // in this app: a button that explains nothing is worse than no button.
    final offered = switch (ref.watch(speechCapabilityProvider)) {
      AsyncData(:final value) => value.isAvailable,
      _ => false,
    };
    if (!offered) return const SizedBox.shrink();

    return AppIconButton(
      icon: AppIcons.voice,
      tooltip: context.strings.noteSpeakTooltip,
      onPressed: () => _speak(context, ref),
    );
  }

  Future<void> _speak(BuildContext context, WidgetRef ref) async {
    final strings = context.strings;

    final said = await DictationSheet.open(
      context,
      existing: '',
      fieldLabel: strings.noteSpeakTitle,
    );
    if (said == null || said.trim().isEmpty || !context.mounted) return;

    final Interpreted read;
    try {
      read = await ref
          .read(voiceRepositoryProvider)
          .interpret(
            VoiceTranscript(
              text: said,
              language: ref.read(dictationProvider).language,
            ),
          );
    } on ApiFailure catch (failure) {
      noteFailure('spokenNote.interpret', failure);
      if (!context.mounted) return;

      // The words are not lost: the editor opens with what was said as the
      // body, which is what the server would have produced for a sentence
      // it could not shorten. §8 of Phase 2's rule, kept — nothing captured
      // is discarded because a later request failed.
      _openEditor(context, ref, SpokenNoteDraft(title: said, body: said));
      return;
    }

    if (!context.mounted) return;

    switch (read.intent) {
      case SpokenIntent.note:
      case SpokenIntent.reminder:
        _openEditor(context, ref, read.note!);
      case SpokenIntent.transaction:
        _offer(context, strings.noteSpeakHeardMoney, Routes.addVoice);
      case SpokenIntent.budget:
        _offer(context, strings.noteSpeakHeardBudget, Routes.addVoiceBudget);
      case SpokenIntent.goal:
        _offer(context, strings.noteSpeakHeardGoal, Routes.addVoiceGoal);
      case SpokenIntent.question:
        _offer(context, strings.noteSpeakHeardQuestion, Routes.assistant);
      case SpokenIntent.unknown:
        // Kept as a note, because that is what the user asked for by
        // speaking here. The sentence becomes the title and the body, which
        // is a usable note and an honest one.
        _openEditor(
          context,
          ref,
          SpokenNoteDraft(title: read.transcription, body: read.transcription),
        );
    }
  }

  /// Open the editor and seed it, then let the user confirm by saving.
  void _openEditor(
    BuildContext context,
    WidgetRef ref,
    SpokenNoteDraft draft,
  ) {
    context.push(Routes.noteNew);

    // After the route, because the editor's own `initState` calls `open`
    // and would otherwise clear what was seeded. A post-frame callback is
    // what puts this after it — the same ordering the viewer's
    // `jumpToPage` needed in Phase R, and for the same reason.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final editor = ref.read(noteEditorProvider.notifier);
      editor.onTitle(draft.title);
      editor.onBody(draft.body);

      final when = draft.remindWhen;
      if (when != null) editor.onReminder(when);
    });
  }

  /// Say what was heard, and offer the screen it belongs to.
  void _offer(BuildContext context, String sentence, String route) {
    AppSnackbar.offer(
      context,
      sentence,
      actionLabel: context.strings.noteSpeakOpen,
      onPressed: () => context.push(route),
    );
  }
}
