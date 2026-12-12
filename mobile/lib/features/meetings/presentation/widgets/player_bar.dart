import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../providers/playback.dart';
import 'meeting_widgets.dart';
import '../../../../core/platform/forget.dart';

/// Listening to a recording: one button, one clock, one scrubber.
///
/// Phase 2 Stage 19, closing risk **R55**.
///
/// ## Why it is this small
///
/// The directive asks for screens that are *simple, mobile-first and not
/// overcrowded*, and this sits above a transcript somebody is reading and
/// correcting. So it is the three controls that make a timestamped
/// transcript usable — play, where am I, go there — and nothing else. No
/// speed control, no skip-back-fifteen, no waveform.
///
/// ## One unflexible child, and no breakpoint
///
/// Five screens' worth of layout sweeps have now found the same defect
/// five times: a `Row` of unflexible children at 2.0x text on a 320-wide
/// phone. This bar was the fifth, and the first attempt at it is worth
/// recording because it is the wrong instinct — a `LayoutBuilder` that
/// switched to two lines below 260 logical pixels. The available width
/// was never the problem: the *clock* grows with the text scale, and a
/// guessed threshold was 11 pixels wrong.
///
/// So there is no threshold. The button is the only child that cannot
/// shrink, and everything else lives in the `Expanded` beside it — the
/// clock above the scrubber, in a column that is as wide as whatever is
/// left. It cannot overflow at any scale, which is a better property
/// than a breakpoint that happens to be right today.
class PlayerBar extends ConsumerWidget {
  const PlayerBar({
    required this.recordingId,
    this.showTapHint = false,
    super.key,
  });

  final String recordingId;

  /// Whether to say that a line can be tapped.
  ///
  /// Only on the transcript, where the affordance exists and is not
  /// discoverable: a timestamp does not look like a button. The detail
  /// screen has no lines to tap, and a hint about something that is not
  /// on screen is noise.
  final bool showTapHint;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final finance = context.finance;
    final state = ref.watch(playbackProvider);
    final player = ref.read(playbackProvider.notifier);

    // Said here rather than in `initState`, because this widget is cheap
    // and the controller's `open` is idempotent and silent — it fetches
    // nothing until somebody taps.
    if (state.recordingId != recordingId) {
      // `open` is synchronous, so the microtask is the only reason
      // this is a discarded future at all — and it subscribes to a
      // seam's stream, which is the part that could throw.
      //
      // The microtask is **kept**, not replaced by `Future.sync`: `open`
      // sets provider state, and running it synchronously here runs it
      // during `build`. Seven playback tests said so immediately, which
      // is the deferral earning its place.
      forget(
        Future.microtask(() => player.open(recordingId)),
        what: 'opening a recording for playback',
      );
    }

    final head = state.head;
    final label = head.isPlaying
        ? strings.meetPause
        : head.hasEnded
        ? strings.meetPlayAgain
        : strings.meetPlay;

    // **Not `AppCard.semanticLabel`**, which is the obvious thing and the
    // wrong one: it wraps the card in `Semantics(excludeSemantics: true)`
    // so that a summary card is read as one sentence instead of a dozen
    // fragments. On a card containing a *button*, that hides the button —
    // a screen reader would announce "Listen to the recording" and offer
    // no way to do it.
    //
    // So the group is named here, with the children left announceable.
    return Semantics(
      container: true,
      // **And its children stay their own nodes.** Without this a
      // container merges what is under it into one node, which is the
      // same defect as `excludeSemantics` by a different route: the bar
      // would announce as one run-on label and the play button would
      // not be separately reachable. `playback_test.dart` asserts both
      // the group's name and the button's.
      explicitChildNodes: true,
      label: strings.meetListen,
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _Button(
                  label: label,
                  isPlaying: head.isPlaying,
                  isLoading: head.isLoading,
                  onPressed: player.toggle,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${clockLabel(head.positionMs)} / '
                        '${clockLabel(head.durationMs)}',
                        style: AppTypography.labelSmall.copyWith(
                          color: finance.textSecondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      _Scrubber(
                        positionMs: head.positionMs,
                        durationMs: head.durationMs,
                        onSeek: (at) => player.seekTo(at),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            if (showTapHint && !state.hasFailed) ...[
              const SizedBox(height: AppSpacing.xxs),
              Text(
                strings.meetPlayTapSegment,
                style: AppTypography.caption.copyWith(
                  color: finance.textTertiary,
                ),
              ),
            ],

            if (state.hasFailed) ...[
              const SizedBox(height: AppSpacing.sm),
              StatusIndicator(label: state.error, tone: StatusTone.warning),
              if (state.canTryAgain) ...[
                const SizedBox(height: AppSpacing.xs),
                AppButton(
                  label: strings.actionRetry,
                  onPressed: player.tryAgain,
                  variant: AppButtonVariant.text,
                  isFullWidth: false,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _Button extends StatelessWidget {
  const _Button({
    required this.label,
    required this.isPlaying,
    required this.isLoading,
    required this.onPressed,
  });

  final String label;
  final bool isPlaying;
  final bool isLoading;
  final Future<void> Function() onPressed;

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      // A spinner where the button was, rather than beside it: two
      // controls appearing for one action reads as two actions.
      return const SizedBox(
        width: 48,
        height: 48,
        child: Center(
          child: SizedBox(width: 20, height: 20, child: LoadingState()),
        ),
      );
    }

    return IconButton(
      onPressed: () => onPressed(),
      // The label is the accessible name as well as the tooltip: a
      // screen reader on an icon button with neither announces "button".
      tooltip: label,
      icon: Icon(isPlaying ? AppIcons.pause : AppIcons.play),
      iconSize: 28,
      color: context.finance.textPrimary,
    );
  }
}

/// Where the playhead is, and how to move it.
class _Scrubber extends StatelessWidget {
  const _Scrubber({
    required this.positionMs,
    required this.durationMs,
    required this.onSeek,
  });

  final int positionMs;
  final int durationMs;
  final void Function(int positionMs) onSeek;

  @override
  Widget build(BuildContext context) {
    // Before the player knows how long the audio is there is nothing to
    // scrub along, and a slider from 0 to 0 throws.
    if (durationMs <= 0) {
      return Semantics(
        label: context.strings.meetPlay,
        child: const SizedBox(height: 24),
      );
    }

    final at = positionMs.clamp(0, durationMs).toDouble();

    return Slider(
      value: at,
      max: durationMs.toDouble(),
      // The spoken value is a time, not "1 of 5400000".
      semanticFormatterCallback: (value) => clockLabel(value.round()),
      onChanged: (to) => onSeek(to.round()),
    );
  }
}
