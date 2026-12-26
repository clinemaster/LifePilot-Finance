import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../domain/dictation.dart';
import '../../domain/voice_language.dart';
import '../providers/dictation.dart';
import '../providers/voice_providers.dart';

/// The reusable voice input component.
///
/// Phase 2, §3. One sheet, opened from a microphone beside any field that
/// takes meaningful text, and the only place in the app that draws a
/// dictation. Every field gets the same controls, the same language picker,
/// the same provisional/finalised distinction and the same four failure
/// sentences — which is the point of a component: writing it per field is
/// how two of them end up subtly different, and three of these sentences
/// are the only place the app explains a microphone that will not work.
///
/// ## What it returns
///
/// The text, or null if the user cancelled. **Not** the field's new value:
/// joining is `joinDictation`'s job and the field's text belongs to the
/// screen, so a caller does `controller.text = result` with whatever rule
/// it wants. [DictationButton] below is the ordinary caller and applies
/// §3's default — append, never replace.
///
/// ## The listening indicator is drawn from one thing
///
/// `phase.isCapturing`, and nothing else. §3's *do not claim recording is
/// active when microphone access has failed* is a property of that getter:
/// no phase but `listening` can make it true, so a blocked microphone
/// cannot draw a pulsing dot however the rest of the screen is wired.
class DictationSheet extends ConsumerStatefulWidget {
  const DictationSheet({required this.existing, super.key});

  /// What is already in the field, shown so somebody can see what their
  /// words will be added to. Never modified here.
  final String existing;

  /// Open the sheet and answer with what to put in the field.
  static Future<String?> open(
    BuildContext context, {
    required String existing,
    required String fieldLabel,
  }) {
    return AppBottomSheet.show<String>(
      context,
      title: fieldLabel,
      child: DictationSheet(existing: existing),
    );
  }

  @override
  ConsumerState<DictationSheet> createState() => _DictationSheetState();
}

class _DictationSheetState extends ConsumerState<DictationSheet> {
  /// The transcript, as something the user can correct before inserting.
  ///
  /// §3's steps 8 and 9. A controller rather than a read-only `Text`,
  /// because *review and edit* is the step that makes the whole feature
  /// safe: correcting a misheard word here is far easier than correcting
  /// four fields derived from it later.
  final _editor = TextEditingController();

  @override
  void dispose() {
    _editor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final finance = context.finance;
    final state = ref.watch(dictationProvider);
    final control = ref.read(dictationProvider.notifier);

    // The transcript flows into the editor while the engine is talking, and
    // stops the moment the user touches it: `edited` being non-null is what
    // says they have, and overwriting their correction with a later frame
    // is the one thing this must never do.
    if (state.edited == null && _editor.text != state.settled) {
      _editor.text = state.settled;
      _editor.selection = TextSelection.collapsed(offset: _editor.text.length);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Status(state: state),
        const SizedBox(height: AppSpacing.md),

        if (state.phase == DictationPhase.idle) ...[
          Text(
            strings.dictatePrompt,
            style: AppTypography.bodySmall.copyWith(color: finance.textSecondary),
          ),
          const SizedBox(height: AppSpacing.md),
          _LanguagePicker(state: state),
          const SizedBox(height: AppSpacing.md),
        ],

        if (state.hasWords || state.phase.mayInsert) ...[
          _Transcript(state: state, editor: _editor, onEdited: control.edit),
          const SizedBox(height: AppSpacing.sm),
        ],

        if (state.error != null) ...[
          _Problem(state: state),
          const SizedBox(height: AppSpacing.md),
        ],

        _Controls(
          state: state,
          existing: widget.existing,
          onInsert: (text) => Navigator.of(context).pop(text),
          onCancelled: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}

/// §3's listening indicator, connection status and selected language.
class _Status extends StatelessWidget {
  const _Status({required this.state});

  final DictationState state;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final finance = context.finance;

    final (String label, Color tone) = switch (state.phase) {
      DictationPhase.idle => (strings.dictateTitle, finance.textSecondary),
      DictationPhase.preparing => (strings.dictatePreparing, finance.textSecondary),
      DictationPhase.connecting => (strings.dictateConnecting, finance.textSecondary),
      DictationPhase.listening when state.isPaused => (
        strings.dictatePaused,
        finance.textSecondary,
      ),
      DictationPhase.listening => (strings.dictateListening, finance.expense),
      DictationPhase.settling => (strings.dictateSettling, finance.textSecondary),
      DictationPhase.ready => (strings.dictateTitle, finance.textSecondary),
      DictationPhase.blocked => (strings.dictateTitle, finance.textSecondary),
      DictationPhase.failed => (strings.dictateTitle, finance.textSecondary),
    };

    return Row(
      children: [
        // The dot is the indicator, and it is drawn from `isCapturing`
        // alone. Paused keeps it — a paused dictation still holds the
        // microphone, which is the recorder's rule and the honest one.
        if (state.phase.isCapturing)
          Container(
            width: 10,
            height: 10,
            margin: const EdgeInsets.only(right: AppSpacing.sm),
            decoration: BoxDecoration(
              color: state.isPaused ? finance.textSecondary : finance.expense,
              shape: BoxShape.circle,
            ),
          ),
        Flexible(
          child: Text(
            label,
            style: AppTypography.label.copyWith(color: tone),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const Spacer(),
        if (state.phase.isCapturing || state.phase == DictationPhase.settling)
          Flexible(
            child: Text(
              switch (state.link) {
                DictationLink.opening => strings.dictateLinkOpening,
                DictationLink.open => strings.dictateLinkOpen,
                DictationLink.lost => strings.dictateLinkLost,
              },
              style: AppTypography.caption.copyWith(color: finance.textSecondary),
              textAlign: TextAlign.end,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    );
  }
}

/// §4's language choice for this attempt.
class _LanguagePicker extends ConsumerWidget {
  const _LanguagePicker({required this.state});

  final DictationState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final finance = context.finance;
    final control = ref.read(dictationProvider.notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          strings.dictateLanguage,
          style: AppTypography.label.copyWith(color: finance.textPrimary),
        ),
        const SizedBox(height: AppSpacing.xs),
        // Wrap rather than a Row: three chips plus a label overflow a 320px
        // screen at 2.0x text, and a wrapped line is better than a yellow
        // stripe — `AppTextField`'s own lesson, two widgets along.
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            for (final one in VoiceLanguage.values)
              AppChoiceChip(
                label: one.label(strings),
                isSelected: state.language == one,
                onTap: () => control.chooseLanguage(one),
              ),
          ],
        ),
      ],
    );
  }
}

/// The transcript: settled words, the tail, and the user's corrections.
class _Transcript extends StatelessWidget {
  const _Transcript({
    required this.state,
    required this.editor,
    required this.onEdited,
  });

  final DictationState state;
  final TextEditingController editor;
  final ValueChanged<String> onEdited;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final finance = context.finance;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppTextField(
          label: strings.dictateTitle,
          controller: editor,
          maxLines: 4,
          onChanged: onEdited,
          enabled: !state.phase.isBusy,
        ),
        if (state.provisional.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
          // The provisional tail, drawn **outside** the field and faintly.
          // §3 asks that it be distinguishable; putting it in the field
          // would make it editable, and a word the next second may revise
          // is not something somebody can usefully correct.
          Text(
            state.provisional,
            style: AppTypography.bodySmall.copyWith(
              color: finance.textSecondary,
              fontStyle: FontStyle.italic,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            strings.dictateProvisionalNote,
            style: AppTypography.caption.copyWith(color: finance.textSecondary),
          ),
        ],
        // §4's *clearly indicate the selected or detected language*, and the
        // half that matters more: *allow users to correct language
        // selection when recognition is inaccurate*. Saying what was heard
        // without saying what to do about it would be the first half only.
        if (state.detected.isNotEmpty &&
            VoiceLanguage.fromSubtag(state.detected) != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            strings.dictateHeardAs(
              VoiceLanguage.fromSubtag(state.detected)!.label(strings),
            ),
            style: AppTypography.caption.copyWith(color: finance.textSecondary),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            strings.dictateHeardAsWrong,
            style: AppTypography.caption.copyWith(color: finance.textSecondary),
          ),
        ],
      ],
    );
  }
}

/// What went wrong, and the one thing to do about it.
class _Problem extends ConsumerWidget {
  const _Problem({required this.state});

  final DictationState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: finance.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(AppIcons.warning, size: AppIconSize.sm, color: finance.expense),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              state.error ?? '',
              style: AppTypography.bodySmall.copyWith(
                color: finance.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Start, pause, resume, stop, cancel, clear, add, replace.
///
/// §3's nine operations, less *insert* and *append* which are the same
/// button: appending is what Add does, and replacing is the second button
/// beside it — offered only once there is text, because *replace* before
/// anybody has spoken is an offer to delete the field's contents for
/// nothing.
class _Controls extends ConsumerWidget {
  const _Controls({
    required this.state,
    required this.existing,
    required this.onInsert,
    required this.onCancelled,
  });

  final DictationState state;
  final String existing;
  final ValueChanged<String> onInsert;
  final VoidCallback onCancelled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final control = ref.read(dictationProvider.notifier);

    Future<void> cancel() async {
      await control.cancel();
      onCancelled();
    }

    void insert(InsertMode mode) {
      final joined = control.textFor(existing, mode);
      control.done();
      onInsert(joined);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state.phase == DictationPhase.listening)
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: state.isPaused
                      ? strings.dictateResume
                      : strings.dictatePause,
                  onPressed: state.isPaused ? control.resume : control.pause,
                  variant: AppButtonVariant.secondary,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: AppButton(
                  label: strings.dictateStop,
                  onPressed: control.stop,
                ),
              ),
            ],
          )
        else if (state.phase.mayInsert && state.text.isNotEmpty)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppButton(
                label: strings.dictateAdd,
                onPressed: () => insert(InsertMode.append),
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: AppButton(
                      label: strings.dictateReplace,
                      onPressed: () => insert(InsertMode.replace),
                      variant: AppButtonVariant.secondary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: AppButton(
                      label: strings.dictateClear,
                      onPressed: control.clear,
                      variant: AppButtonVariant.secondary,
                    ),
                  ),
                ],
              ),
              // Said beside Replace rather than inside it, because it is a
              // warning about what that button does to text somebody
              // already had — §3's *do not erase existing text* is about
              // starting dictation, and this is the one place where erasing
              // is on offer at all.
              if (existing.trim().isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  strings.dictateReplaceNote,
                  style: AppTypography.caption.copyWith(
                    color: context.finance.textSecondary,
                  ),
                ),
              ],
            ],
          )
        else
          // One label for starting and for trying again, deliberately: the
          // sentence above already says what went wrong, and *Try again* on
          // a button under *we could not reach LifePilot* says it twice.
          //
          // **Absent where trying again cannot work.** A microphone the
          // system has permanently refused and an engine this server does
          // not have are both answered by Settings or by the keyboard, not
          // by a second tap — so the button is not offered, which is the
          // same rule the recorder follows for a refused permission and
          // what `mayRetry` is for.
          if (state.mayRetry ||
              (state.phase != DictationPhase.failed &&
                  state.phase != DictationPhase.blocked))
            AppButton(
              label: strings.dictateStart,
              icon: AppIcons.voice,
              onPressed: state.phase.isBusy ? null : control.start,
            ),

        const SizedBox(height: AppSpacing.sm),
        AppButton(
          label: strings.dictateCancel,
          onPressed: cancel,
          variant: AppButtonVariant.text,
        ),

        // Said once, at the bottom, and always: somebody is entitled to
        // know their voice leaves this deployment before they speak, which
        // is the reason `sends_audio_offsite` is on the server's Protocol
        // and reaches the client at all.
        const SizedBox(height: AppSpacing.sm),
        Text(
          strings.dictateOffsiteNote,
          style: AppTypography.caption.copyWith(
            color: context.finance.textSecondary,
          ),
        ),
      ],
    );
  }
}

/// The microphone that goes beside a field.
///
/// Phase 2, §3. Sized and labelled for the field's `suffix` slot, and it is
/// the **only** way dictation is offered: a widget rather than a pattern, so
/// a field that wants it adds one line and inherits every control, every
/// sentence and the rule that nothing is erased.
///
/// It disappears where the server cannot do speech, rather than being drawn
/// and refusing — asked once per build through [speechCapabilityProvider],
/// which is cached, so twenty fields cost one request.
class DictationButton extends ConsumerWidget {
  const DictationButton({
    required this.controller,
    required this.fieldLabel,
    super.key,
    this.onInserted,
  });

  /// The field's own controller. Written to on insert, **never cleared**:
  /// §3's *do not erase existing text when a user starts dictation*, and
  /// the reason the existing text is passed into the sheet rather than the
  /// sheet reaching for it.
  final TextEditingController controller;

  /// What the field is called, shown as the sheet's title so somebody can
  /// see which field they are speaking into.
  final String fieldLabel;

  /// Called after the text lands, for a form that has to react — marking
  /// itself dirty, or re-validating.
  final ValueChanged<String>? onInserted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Absent rather than disabled while the answer is unknown or negative.
    // A disabled microphone invites a tap that explains nothing; a field
    // with no microphone is simply a field, and the keyboard is right
    // there. A **loading** answer draws nothing either, which is why this is
    // a switch and not a null check: a microphone that appears a moment
    // after a form opens is better than one that appears and then cannot be
    // used.
    final offered = switch (ref.watch(speechCapabilityProvider)) {
      AsyncData(:final value) => value.isAvailable,
      _ => false,
    };
    if (!offered) return const SizedBox.shrink();

    return AppIconButton(
      icon: AppIcons.voice,
      tooltip: context.strings.dictateFieldHint(fieldLabel),
      size: AppIconSize.md,
      onPressed: () async {
        final text = await DictationSheet.open(
          context,
          existing: controller.text,
          fieldLabel: fieldLabel,
        );
        if (text == null) return;

        controller.text = text;
        controller.selection = TextSelection.collapsed(
          offset: controller.text.length,
        );
        onInserted?.call(text);
      },
    );
  }
}
