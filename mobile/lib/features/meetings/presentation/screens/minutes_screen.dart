import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../domain/minutes.dart';
import '../providers/minutes_review.dart';
import '../widgets/meeting_widgets.dart';

/// What was decided — reviewed, corrected, and signed off.
///
/// ## Review before approve, and every item shows its evidence
///
/// The directive asks for *review-and-approve*, so the approve button sits
/// at the **bottom** of the list of items rather than in the app bar:
/// somebody has to scroll past what they are signing to reach it.
///
/// And every item carries its citation on screen — not behind a tap, not
/// collapsed. The citation is the only thing standing between an extracted
/// action item and an unverifiable claim, and an item whose evidence is one
/// tap away is an item most people will never check.
///
/// ## Approved minutes are read-only
///
/// The server refuses an edit with a 409; this does not offer one. A field
/// that invited typing and then showed a refusal would have invited
/// somebody to edit a document that cannot change.
class MinutesScreen extends ConsumerStatefulWidget {
  const MinutesScreen({required this.recordingId, super.key});

  final String recordingId;

  @override
  ConsumerState<MinutesScreen> createState() => _MinutesScreenState();
}

class _MinutesScreenState extends ConsumerState<MinutesScreen> {
  final TextEditingController _body = TextEditingController();

  /// Which item is open for editing, by id.
  String? _editing;

  /// Whether the body field has been filled from the loaded minutes.
  /// Without this, every poll would overwrite what somebody is typing.
  bool _bodyLoaded = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref.read(minutesReviewProvider.notifier).open(widget.recordingId),
    );
  }

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final state = ref.watch(minutesReviewProvider);

    if (state.minutes != null && !_bodyLoaded) {
      _body.text = state.minutes!.body;
      _bodyLoaded = true;
    }

    return Scaffold(
      appBar: AppTopBar(title: strings.meetMinutes, showBack: true),
      body: SafeArea(
        child: switch (state.status) {
          MinutesStatus.loading => const LoadingState(),
          MinutesStatus.failed => ErrorState(
            message: strings.meetMinutesLoadFailed,
            onRetry: () => ref.read(minutesReviewProvider.notifier).refresh(),
          ),
          MinutesStatus.working => _Drafting(message: state.message),
          MinutesStatus.absent => _Absent(
            state: state,
            recordingId: widget.recordingId,
          ),
          MinutesStatus.ready => _Review(
            state: state,
            body: _body,
            editing: _editing,
            onOpen: (id) => setState(() => _editing = id),
            onClose: () => setState(() => _editing = null),
          ),
        },
      ),
    );
  }
}

/// Being drafted. The controller is polling.
class _Drafting extends StatelessWidget {
  const _Drafting({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: AppSpacing.lg),
            Text(
              strings.meetDrafting,
              style: AppTypography.titleSection,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              message.isEmpty ? strings.meetDraftingWhy : message,
              style: AppTypography.bodySmall.copyWith(
                color: context.finance.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

/// There are no minutes, and the next step is one of two things.
class _Absent extends ConsumerWidget {
  const _Absent({required this.state, required this.recordingId});

  final MinutesState state;
  final String recordingId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;

    // Transcribing and drafting are two different buttons, not two
    // different sentences — the controller reads which from the refusal's
    // code.
    if (state.needsTranscript) {
      return EmptyState(
        icon: AppIcons.transcript,
        title: strings.meetNeedsTranscriptTitle,
        message: state.message,
        actionLabel: strings.meetOpenRecording,
        actionIcon: AppIcons.forward,
        onAction: () => context.pop(),
      );
    }

    return EmptyState(
      icon: AppIcons.minutes,
      title: strings.meetNoMinutesYet,
      // **The message has to add something the title did not.**
      //
      // It used to be the refusal's own sentence, falling back to
      // `meetDraftWhy` only when that was empty — and the refusal for
      // *nothing has been drafted* says exactly what the title says. On a
      // mock build the two were word for word identical: *"No minutes
      // yet"* above *"No minutes yet"*. Found by running it.
      //
      // `canDraft` is the right question to ask, because it separates the
      // two things a reader needs here. When a draft is possible they
      // need to know **what the button will do**; when it is not, they
      // need to know **why there is no button**, and that is precisely
      // what the refusal's sentence says — the allowance is spent, or
      // nothing in this reads as a decision.
      message: state.canDraft || state.message.isEmpty
          ? strings.meetDraftWhy
          : state.message,
      // Not offered where the answer will not change — *nothing in this
      // reads as a decision* — nor where the day's allowance is spent.
      actionLabel: state.canDraft ? strings.meetDraftMinutes : null,
      actionIcon: AppIcons.minutes,
      onAction: state.canDraft
          ? () => ref.read(minutesReviewProvider.notifier).draft()
          : null,
    );
  }
}

class _Review extends ConsumerWidget {
  const _Review({
    required this.state,
    required this.body,
    required this.editing,
    required this.onOpen,
    required this.onClose,
  });

  final MinutesState state;
  final TextEditingController body;
  final String? editing;
  final void Function(String id) onOpen;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final strings = context.strings;
    final minutes = state.minutes!;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenH,
        AppSpacing.md,
        AppSpacing.screenH,
        AppSpacing.xxxl,
      ),
      children: [
        if (minutes.isApproved)
          _ApprovedNote(minutes: minutes)
        else
          _DraftNote(minutes: minutes),
        const SizedBox(height: AppSpacing.sectionGap),

        // The reviewer's own summary. Empty when the draft arrives,
        // because only somebody who was there can say what the meeting
        // was about.
        SectionHeader(title: strings.meetSummary),
        const SizedBox(height: AppSpacing.sm),
        if (minutes.isEditable) ...[
          AppTextField(
            controller: body,
            label: strings.meetSummaryLabel,
            hint: strings.meetSummaryHint,
            maxLines: 8,
          ),
          const SizedBox(height: AppSpacing.sm),
          AppButton(
            label: strings.actionSave,
            isFullWidth: false,
            onPressed: state.isSaving
                ? null
                : () async {
                    final saved = await ref
                        .read(minutesReviewProvider.notifier)
                        .saveBody(body.text);
                    if (!context.mounted) return;
                    if (saved) {
                      AppSnackbar.success(context, strings.meetSummarySaved);
                    }
                  },
            variant: AppButtonVariant.secondary,
            size: AppButtonSize.small,
          ),
        ] else
          Text(
            minutes.body.trim().isEmpty
                ? strings.meetNoSummary
                : minutes.body,
            style: AppTypography.bodyMedium,
          ),
        const SizedBox(height: AppSpacing.sectionGap),

        for (final kind in ItemKind.readingOrder)
          if (minutes.ofKind(kind).isNotEmpty) ...[
            SectionHeader(
              title: kind.heading(strings),
              // The server's count, not a `.length` on the list: the
              // figure and the rows come from the same payload and this
              // is the one that is authoritative.
              subtitle: '${minutes.counts.of(kind)}',
            ),
            const SizedBox(height: AppSpacing.sm),
            for (final item in minutes.ofKind(kind)) ...[
              ItemCard(
                item: item,
                isEditable: minutes.isEditable,
                isEditing: editing == item.id,
                onOpen: () => onOpen(item.id),
                onClose: onClose,
                onCite: () => context.push(
                  Routes.transcript(minutes.recordingId),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            const SizedBox(height: AppSpacing.md),
          ],

        if (minutes.counts.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
            child: Text(
              strings.meetNoItems,
              style: AppTypography.bodySmall.copyWith(
                color: finance.textSecondary,
              ),
            ),
          ),

        if (state.error.trim().isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            state.error,
            style: AppTypography.bodySmall.copyWith(color: finance.expense),
          ),
        ],

        const SizedBox(height: AppSpacing.sectionGap),

        // At the bottom, past everything being signed. There is no
        // approve action in the app bar, deliberately.
        if (!minutes.isApproved)
          AppButton(
            label: strings.meetApprove,
            icon: AppIcons.check,
            onPressed: state.isApproving
                ? null
                : () => _approve(context, ref),
            isFullWidth: true,
          )
        else if (minutes.hasNote)
          AppButton(
            label: strings.meetOpenNote,
            icon: AppIcons.note,
            onPressed: () => context.push(Routes.noteEditor(minutes.noteId!)),
            variant: AppButtonVariant.secondary,
            isFullWidth: true,
          ),
      ],
    );
  }

  Future<void> _approve(BuildContext context, WidgetRef ref) async {
    final strings = context.strings;
    final minutes = state.minutes!;

    final sure = await AppDialog.confirm(
      context,
      title: strings.meetApproveTitle,
      // Says what approval *does*, because it does two things somebody
      // would not guess: it makes a note, and it closes the minutes to
      // further editing.
      message: strings.meetApproveWhy(minutes.counts.total),
      confirmLabel: strings.meetApprove,
      icon: AppIcons.check,
    );
    if (sure != true || !context.mounted) return;

    final noteId = await ref.read(minutesReviewProvider.notifier).approve();
    if (!context.mounted) return;

    if (noteId == null) {
      AppSnackbar.error(context, strings.meetApproveFailed);
      return;
    }
    AppSnackbar.success(context, strings.meetApproved);
  }
}

/// A draft: what it was made by, and what to do with it.
class _DraftNote extends StatelessWidget {
  const _DraftNote({required this.minutes});

  final Minutes minutes;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: finance.warningSurface,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(AppIcons.minutes, size: 18, color: finance.warning),
              const SizedBox(width: AppSpacing.sm),
              Text(strings.meetDraftTitle, style: AppTypography.label),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            // Says plainly that a machine wrote it and a person has to
            // check it. The honest claim for the extractive drafter is
            // *this is a start*.
            strings.meetDraftNote,
            style: AppTypography.bodySmall.copyWith(
              color: finance.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _ApprovedNote extends StatelessWidget {
  const _ApprovedNote({required this.minutes});

  final Minutes minutes;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;
    final dates = DateLabels.of(context);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: finance.incomeSurface,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(AppIcons.check, size: 18, color: finance.income),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              minutes.approvedAt == null
                  ? strings.meetApproved
                  : strings.meetApprovedOn(dates.full(minutes.approvedAt!)),
              style: AppTypography.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

/// One item, with its evidence under it.
class ItemCard extends ConsumerStatefulWidget {
  const ItemCard({
    required this.item,
    required this.isEditable,
    required this.isEditing,
    required this.onOpen,
    required this.onClose,
    required this.onCite,
    super.key,
  });

  final MinutesItem item;
  final bool isEditable;
  final bool isEditing;
  final VoidCallback onOpen;
  final VoidCallback onClose;
  final VoidCallback onCite;

  @override
  ConsumerState<ItemCard> createState() => _ItemCardState();
}

class _ItemCardState extends ConsumerState<ItemCard> {
  TextEditingController? _text;
  TextEditingController? _who;

  @override
  void initState() {
    super.initState();
    if (widget.isEditing) _openFields();
  }

  @override
  void didUpdateWidget(ItemCard old) {
    super.didUpdateWidget(old);
    if (widget.isEditing && _text == null) {
      _openFields();
    } else if (!widget.isEditing && _text != null) {
      _closeFields();
    }
  }

  void _openFields() {
    _text = TextEditingController(text: widget.item.text);
    _who = TextEditingController(text: widget.item.responsibleName);
  }

  void _closeFields() {
    _text?.dispose();
    _who?.dispose();
    _text = null;
    _who = null;
  }

  @override
  void dispose() {
    _closeFields();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;
    final item = widget.item;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(item.kind.icon, size: 16, color: finance.textSecondary),
              const SizedBox(width: AppSpacing.xs),
              Text(
                item.kind.label(strings),
                style: AppTypography.labelSmall.copyWith(
                  color: finance.textSecondary,
                ),
              ),
              const Spacer(),
              // Release 2 Phase Q, §11: a reader is entitled to know how
              // much of what they are looking at a person has checked.
              //
              // Shown for every state including `pending`, which is the
              // half that matters — an unchecked item that looked
              // identical to a confirmed one is the thing §11 exists to
              // prevent, and silence reads as *fine*.
              Text(
                item.review.label(strings),
                style: AppTypography.caption.copyWith(
                  color: switch (item.review) {
                    ItemReview.confirmed => finance.incomeText,
                    ItemReview.rejected => finance.expenseText,
                    ItemReview.pending => finance.textTertiary,
                  },
                ),
              ),
              if (item.isEdited) ...[
                const SizedBox(width: AppSpacing.sm),
                Text(
                  strings.meetEdited,
                  style: AppTypography.caption.copyWith(
                    color: finance.textTertiary,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.xs),

          if (widget.isEditing) ...[
            AppTextField(
              controller: _text!,
              label: strings.meetItemText,
              maxLines: 4,
              autofocus: true,
            ),
            const SizedBox(height: AppSpacing.sm),
            AppTextField(
              controller: _who!,
              label: strings.meetWho,
              // The one place the app says out loud that a name here is
              // a name and not an account.
              helper: strings.meetWhoWhy,
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: AppButton(
                    label: strings.actionCancel,
                    onPressed: widget.onClose,
                    variant: AppButtonVariant.text,
                    size: AppButtonSize.small,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: AppButton(
                    label: strings.actionSave,
                    onPressed: _save,
                    size: AppButtonSize.small,
                  ),
                ),
              ],
            ),
          ] else ...[
            if (item.hasTopic)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                child: Text(
                  // §4's related topic: the heading this was said under.
                  item.topic,
                  style: AppTypography.caption.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
              ),
            GestureDetector(
              onTap: widget.isEditable ? widget.onOpen : null,
              child: Text(item.text, style: AppTypography.bodyMedium),
            ),
            if (item.hasDetail) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                // §4's description. Below the title, which is what makes
                // the title a title.
                item.detail,
                style: AppTypography.bodySmall.copyWith(
                  color: finance.textSecondary,
                ),
              ),
            ],
            if (item.hasResponsible || item.dueOn != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  if (item.hasResponsible)
                    Text(
                      strings.meetWhoIs(item.responsibleName),
                      style: AppTypography.caption.copyWith(
                        color: finance.info,
                      ),
                    ),
                  if (item.dueOn case final due?)
                    Text(
                      strings.meetDueBy(DateLabels.of(context).short(due)),
                      style: AppTypography.caption.copyWith(
                        color: finance.warning,
                      ),
                    ),
                ],
              ),
            ],
            // §4 and §5: confirm or reject. Offered for **every** kind,
            // because every kind is a model's reading of a sentence and
            // §11 asks that all of it be reviewable — a topic a model
            // invented is as wrong as a decision it invented.
            //
            // The option somebody has already chosen is disabled rather
            // than hidden, so the control does not move under a thumb and
            // the current answer is visible without reading the header.
            if (widget.isEditable) ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final to in const [
                    ItemReview.confirmed,
                    ItemReview.rejected,
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: AppSpacing.xs),
                      child: AppButton(
                        label: to.label(strings),
                        onPressed: item.review == to
                            ? null
                            : () => ref
                                  .read(minutesReviewProvider.notifier)
                                  .review(item.id, to),
                        variant: item.review == to
                            ? AppButtonVariant.secondary
                            : AppButtonVariant.text,
                        size: AppButtonSize.small,
                        isFullWidth: false,
                      ),
                    ),
                ],
              ),
            ],
            // §5's priority, on actions only: a priority on a topic is a
            // field with nothing to mean.
            if (item.kind == ItemKind.action && widget.isEditable) ...[
              const SizedBox(height: AppSpacing.xs),
              // **`Wrap`, not `Row`.** A label plus three buttons is four
              // intrinsic children, and a `Row` with intrinsic children
              // overflows the moment they are wider than it — which they
              // were, by 48 pixels at 1.0x on a 320px phone. The layout
              // sweep found it; no screenshot would have.
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: AppSpacing.xs),
                    child: Text(
                      strings.meetPriority,
                      style: AppTypography.caption.copyWith(
                        color: finance.textSecondary,
                      ),
                    ),
                  ),
                  for (final to in ItemPriority.values)
                    Padding(
                      padding: const EdgeInsets.only(right: AppSpacing.xs),
                      child: AppButton(
                        label: to.label(strings),
                        onPressed: item.priority == to
                            ? null
                            : () => ref
                                  .read(minutesReviewProvider.notifier)
                                  .prioritise(item.id, to),
                        variant: item.priority == to
                            ? AppButtonVariant.secondary
                            : AppButtonVariant.text,
                        size: AppButtonSize.small,
                        isFullWidth: false,
                      ),
                    ),
                ],
              ),
            ],
            if (item.kind == ItemKind.action && widget.isEditable) ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                children: [
                  for (final to in ItemState.values)
                    Padding(
                      padding: const EdgeInsets.only(right: AppSpacing.xs),
                      child: AppButton(
                        label: to.label(strings),
                        onPressed: item.state == to
                            ? null
                            : () => ref
                                  .read(minutesReviewProvider.notifier)
                                  .setState(item.id, to),
                        variant: item.state == to
                            ? AppButtonVariant.secondary
                            : AppButtonVariant.text,
                        size: AppButtonSize.small,
                        // Three of them in a `Row`, so each sizes to its
                        // own label.
                        isFullWidth: false,
                      ),
                    ),
                ],
              ),
            ],
          ],

          const SizedBox(height: AppSpacing.sm),

          // Always on screen. See the screen's docstring.
          CitationLine(source: item.source, onTap: widget.onCite),
        ],
      ),
    );
  }

  Future<void> _save() async {
    final saved = await ref.read(minutesReviewProvider.notifier).saveItem(
      ItemEdit(
        id: widget.item.id,
        text: _text!.text,
        responsibleName: _who!.text,
      ),
    );
    // A refused edit stays open, so it is not mistaken for a saved one.
    if (saved) widget.onClose();
  }
}
