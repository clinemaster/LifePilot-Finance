import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../domain/recording.dart';
import '../providers/meetings_providers.dart';
import '../providers/recorder.dart';
import '../widgets/meeting_filter_sheet.dart';
import '../widgets/meeting_uploads_sheet.dart';
import '../widgets/meeting_widgets.dart';

/// Every meeting the account has recorded.
///
/// ## The record button is the screen's only job
///
/// Everything else here — the list, the search, the filter — is for
/// finding a meeting that already happened. The thing somebody opens this
/// screen to *do* is record one, so the button is a full-width primary
/// action at the bottom and not a small icon in the header.
///
/// It opens the recorder, which asks for consent. Nothing on this screen
/// starts a recording.
class RecordingsScreen extends ConsumerStatefulWidget {
  const RecordingsScreen({super.key});

  @override
  ConsumerState<RecordingsScreen> createState() => _RecordingsScreenState();
}

class _RecordingsScreenState extends ConsumerState<RecordingsScreen> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final page = ref.watch(recordingListProvider);
    final capture = ref.watch(recorderProvider);
    final filter = ref.read(recordingListProvider.notifier).filter;

    return Scaffold(
      appBar: AppTopBar(title: strings.meetTitle, showBack: true),
      body: SafeArea(
        child: Column(
          children: [
            // Above everything, including the search field: a recording in
            // progress is the most important thing on any screen it can be
            // seen from. **The gate.**
            if (capture.isLive)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.screenH,
                  AppSpacing.sm,
                  AppSpacing.screenH,
                  0,
                ),
                child: GestureDetector(
                  onTap: () => context.push(Routes.recorder),
                  child: RecordingIndicator(
                    elapsedMs: capture.elapsedMs,
                    isPaused: capture.state == CaptureState.paused,
                    amplitude: capture.amplitude,
                  ),
                ),
              ),

            // Release 2 Phase P, §7. Below the recording indicator and
            // above everything else: a meeting this phone is holding is
            // more urgent than finding an old one, and less urgent than
            // one being recorded right now.
            const WaitingMeetingsRow(),

            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenH,
                AppSpacing.md,
                AppSpacing.screenH,
                AppSpacing.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SearchField(
                      controller: _search,
                      hint: strings.meetSearchHint,
                      onChanged: (words) => ref
                          .read(recordingListProvider.notifier)
                          .find(words),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  // An icon and not a labelled button: the field beside
                  // it is what this row is for, and a *Filter* word would
                  // take a third of the width from it. The badge is what
                  // says a filter is on, which is the one thing somebody
                  // has to see without opening it.
                  _FilterButton(count: filter.count),
                ],
              ),
            ),

            Expanded(
              child: switch (page) {
                AsyncLoading() => const LoadingState(),
                AsyncError() => ErrorState(
                  message: strings.meetLoadFailed,
                  onRetry: () =>
                      ref.read(recordingListProvider.notifier).refresh(),
                ),
                AsyncData(:final value) => _List(
                  page: value,
                  searching: _search.text.trim().isNotEmpty,
                  filtered: filter.isOn,
                ),
              },
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenH,
                AppSpacing.sm,
                AppSpacing.screenH,
                AppSpacing.lg,
              ),
              child: Column(
                children: [
                  AppButton(
                    label: capture.isLive
                        ? strings.meetBackToRecording
                        : strings.meetRecordMeeting,
                    icon: capture.isLive ? AppIcons.meeting : AppIcons.record,
                    onPressed: () => context.push(Routes.recorder),
                    isFullWidth: true,
                  ),
                  // Release 2 Phase N. **The way in**, and it is here
                  // rather than anywhere cleverer because a screen with
                  // no way in is a screen nobody reaches —
                  // `/position/rates` shipped in Phase J tested, swept
                  // and unreachable, and no gate caught it because every
                  // gate asks *is this screen correct?* and none asks
                  // *can anybody get to it?*.
                  //
                  // Hidden while a recording is in progress: two
                  // captures cannot run at once, and a button that would
                  // be refused is a button that should not be there.
                  if (!capture.isLive) ...[
                    const SizedBox(height: AppSpacing.sm),
                    AppButton(
                      label: strings.meetTranscribeLive,
                      icon: AppIcons.transcript,
                      variant: AppButtonVariant.secondary,
                      onPressed: () =>
                          context.push(Routes.liveTranscription),
                      isFullWidth: true,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The four figures §3 asks for.
///
/// Release 2 Phase P. **Every one of them is the server's**, from
/// `GET /recordings/summary/` — the app holds one page of a list and
/// cannot add up what it has not been sent, which is the reason no screen
/// in this product sums money either.
///
/// Draws nothing while the read is in flight and nothing if it fails. Four
/// skeletons above a list that has already arrived would be placeholders
/// for figures nobody opened the screen to read, and an error state here
/// would report a summary failure over a list that loaded.
class _Stats extends ConsumerWidget {
  const _Stats();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(meetingStatsProvider).value;
    if (stats == null || stats.total == 0) return const SizedBox.shrink();

    final strings = context.strings;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenH,
        AppSpacing.md,
        AppSpacing.screenH,
        0,
      ),
      child: Row(
        children: [
          _Stat(label: strings.meetStatsTotal, value: '${stats.total}'),
          _Stat(
            label: strings.meetStatsRecorded,
            value: _length(context, stats.totalDurationMs),
          ),
          _Stat(
            label: strings.meetStatsAwaiting,
            value: '${stats.awaitingTranscription}',
          ),
          _Stat(
            label: strings.meetStatsTranscribed,
            value: '${stats.completed}',
          ),
        ],
      ),
    );
  }

  /// Minutes. Formatting of a figure the server computed, which is what a
  /// screen is allowed to do with one — and the same sentence
  /// `RecordingTile` already uses for one meeting's length.
  static String _length(BuildContext context, int ms) =>
      context.strings.meetLengthMinutes(ms ~/ 60000);
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    // `Expanded` rather than a width: four figures across 320 logical
    // pixels at 2.0x text is the exact shape every layout sweep in this
    // repository has found an overflow in.
    return Expanded(
      child: Semantics(
        label: '$label: $value',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: AppTypography.titleSection.copyWith(
                color: finance.textPrimary,
              ),
            ),
            Text(
              label,
              style: AppTypography.caption.copyWith(
                color: finance.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the filter sheet, and says when one is on.
class _FilterButton extends StatelessWidget {
  const _FilterButton({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;
    final isOn = count > 0;

    return Semantics(
      button: true,
      label: strings.meetFilterButton,
      excludeSemantics: true,
      child: Material(
        color: isOn ? context.colors.primary : finance.surfaceMuted,
        borderRadius: AppRadius.cardAll,
        child: InkWell(
          onTap: () => MeetingFilterSheet.show(context),
          borderRadius: AppRadius.cardAll,
          child: Container(
            constraints: const BoxConstraints(
              minWidth: AppSpacing.minTouchTarget,
              minHeight: AppSpacing.minTouchTarget,
            ),
            alignment: Alignment.center,
            child: Icon(
              AppIcons.filter,
              size: 20,
              color: isOn ? context.colors.onPrimary : finance.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _List extends ConsumerWidget {
  const _List({
    required this.page,
    required this.searching,
    required this.filtered,
  });

  final RecordingPage page;
  final bool searching;
  final bool filtered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;

    if (page.isEmpty) {
      // Three different empty screens now, because they need three
      // different things: one is *widen the filter*, one is *search for
      // something else*, and the other is *record your first meeting*.
      //
      // The filter comes first deliberately. Somebody who has narrowed
      // the list and typed a word has done two things, and the one they
      // are most likely to have forgotten is the one that is not on the
      // screen in front of them.
      if (filtered) {
        // The figures stay: *no meeting matches this filter* is a
        // sentence somebody reads next to *you have eleven meetings*,
        // and the pair is what tells them the filter is the problem.
        return Column(
          children: [
            const _Stats(),
            Expanded(
              child: EmptyState(
                icon: AppIcons.filter,
                title: strings.meetNoneFound,
                message: strings.meetFilterWhenNote,
              ),
            ),
          ],
        );
      }

      return searching
          ? EmptyState(
              icon: AppIcons.search,
              title: strings.meetNoneFound,
              message: strings.meetNoneFoundWhy,
            )
          : EmptyState(
              icon: AppIcons.meeting,
              title: strings.meetNoneYet,
              message: strings.meetNoneYetWhy,
            );
    }

    return RefreshIndicator(
      onRefresh: () async {
        // Both, because the figures are part of what somebody pulled down
        // to refresh. The provider is `autoDispose` and re-reads when this
        // screen is opened; this is for while they are already on it.
        await ref.read(recordingListProvider.notifier).refresh();
        await ref.read(meetingStatsProvider.notifier).refresh();
      },
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenH,
          0,
          AppSpacing.screenH,
          AppSpacing.md,
        ),
        itemCount: page.recordings.length + 1 + (page.hasMore ? 1 : 0),
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
        itemBuilder: (context, index) {
          // §3's four figures, as the list's first row.
          //
          // **Not pinned above it**, which is where they were written and
          // where they do not fit: at 2.0x text on a 320px phone the
          // header stack came to 65 pixels more than the viewport, and
          // `test/meetings/layout_test.dart` failed on exactly that. The
          // search field and the filter stay pinned because they are what
          // somebody reaches for on line 300; a total is read once, at the
          // top, which is where it still is.
          if (index == 0) return const _Stats();

          final at = index - 1;
          if (at >= page.recordings.length) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
              child: AppButton(
                label: strings.meetMoreOfTranscript,
                onPressed: () =>
                    ref.read(recordingListProvider.notifier).more(),
                variant: AppButtonVariant.text,
                isFullWidth: true,
              ),
            );
          }

          final recording = page.recordings[at];
          return RecordingTile(
            recording: recording,
            onTap: () => context.push(Routes.recordingDetail(recording.id)),
          );
        },
      ),
    );
  }
}
