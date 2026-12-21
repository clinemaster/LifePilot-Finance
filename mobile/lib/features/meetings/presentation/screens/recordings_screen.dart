import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../domain/recording.dart';
import '../providers/meetings_providers.dart';
import '../providers/recorder.dart';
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

            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenH,
                AppSpacing.md,
                AppSpacing.screenH,
                AppSpacing.sm,
              ),
              child: SearchField(
                controller: _search,
                hint: strings.meetSearchHint,
                onChanged: (words) =>
                    ref.read(recordingListProvider.notifier).find(words),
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

class _List extends ConsumerWidget {
  const _List({required this.page, required this.searching});

  final RecordingPage page;
  final bool searching;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;

    if (page.isEmpty) {
      // Two different empty screens, because they need two different
      // things: one is *search for something else*, the other is *record
      // your first meeting*.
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
      onRefresh: () => ref.read(recordingListProvider.notifier).refresh(),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenH,
          0,
          AppSpacing.screenH,
          AppSpacing.md,
        ),
        itemCount: page.recordings.length + (page.hasMore ? 1 : 0),
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
        itemBuilder: (context, index) {
          if (index >= page.recordings.length) {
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

          final recording = page.recordings[index];
          return RecordingTile(
            recording: recording,
            onTap: () => context.push(Routes.recordingDetail(recording.id)),
          );
        },
      ),
    );
  }
}
