import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/l10n/strings.dart';
import '../../domain/audio_recorder.dart';
import '../../domain/minutes.dart';
import '../../domain/recording.dart';

/// `25:14`, or `1:02:14` past the hour.
///
/// **A format, not a derivation.** The milliseconds are the server's
/// figure (or, while recording, the one clock the app legitimately owns),
/// and turning them into a label is what a widget is for — the same line
/// `wallet_widgets.dart` draws for a byte count.
String clockLabel(int milliseconds) {
  final total = (milliseconds < 0 ? 0 : milliseconds) ~/ 1000;
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final seconds = total % 60;

  final mm = minutes.toString().padLeft(hours > 0 ? 2 : 1, '0');
  final ss = seconds.toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
}

/// How long a meeting was, in words: *25 min*, *1 h 02*.
///
/// Different from [clockLabel] because a list row wants a length and a
/// recorder wants a stopwatch, and `47:00` in a list reads as a time of
/// day.
String lengthLabel(AppStrings strings, int milliseconds) {
  final total = (milliseconds < 0 ? 0 : milliseconds) ~/ 1000;
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;

  if (hours > 0) return strings.meetLengthHours(hours, minutes);
  if (minutes > 0) return strings.meetLengthMinutes(minutes);
  return strings.meetLengthSeconds(total);
}

/// One recording, as a row in the list.
class RecordingTile extends StatelessWidget {
  const RecordingTile({
    required this.recording,
    required this.onTap,
    super.key,
  });

  final Recording recording;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;
    final dates = DateLabels.of(context);

    return AppCard(
      onTap: onTap,
      child: Row(
        children: [
          // **The design system's badge**, which this row predates. It was
          // a hand-rolled 44x44 square with a literal `size: 22` glyph in
          // it — two numbers invented in a feature widget, which is the
          // thing `AppIconSize` exists to stop, and four points taller
          // than the badge every other hub and list row uses.
          AppIconBadge(
            icon: AppIcons.meeting,
            tone: AppIconTone.forModule('recordings'),
            size: AppIconBadgeSize.md,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  recording.title,
                  style: AppTypography.label,
                  // One line. A meeting's title is a name, and a name
                  // that needs two lines on a list row needs the detail
                  // screen it opens.
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  '${dates.short(recording.startedAt)} · '
                  '${lengthLabel(strings, recording.durationMs)}',
                  style: AppTypography.caption.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    TranscriptionChip(state: recording.transcriptionState),
                    if (recording.minutes case final summary?)
                      MinutesChip(summary: summary),
                  ],
                ),
              ],
            ),
          ),
          Icon(
            AppIcons.chevronRight,
            size: 20,
            color: finance.textTertiary,
          ),
        ],
      ),
    );
  }
}

/// Whether anything has listened to a recording.
class TranscriptionChip extends StatelessWidget {
  const TranscriptionChip({required this.state, super.key});

  final TranscriptionState state;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;

    // The `*Text` ink and not the mark, which is what this read until
    // Phase 2 Stage 39. `income` is documented in `app_colors.dart` as
    // **non-text only** — 3.30:1 — and this chip is a label on the tint
    // that colour is made for, which is the one pairing a mark must not
    // be used on.
    final (background, foreground) = switch (state) {
      TranscriptionState.done => (finance.incomeSurface, finance.incomeText),
      TranscriptionState.queued ||
      TranscriptionState.running => (finance.infoSurface, finance.infoText),
      TranscriptionState.failed => (
        finance.expenseSurface,
        finance.expenseText,
      ),
      TranscriptionState.unsupported ||
      TranscriptionState.none => (finance.surfaceMuted, finance.textSecondary),
    };

    return _Chip(
      label: state.label(strings),
      icon: AppIcons.transcript,
      background: background,
      foreground: foreground,
    );
  }
}

/// Whether a meeting's minutes are drafted or signed off.
class MinutesChip extends StatelessWidget {
  const MinutesChip({required this.summary, super.key});

  final MinutesSummary summary;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;

    return _Chip(
      label: summary.isApproved
          ? strings.meetMinutesApproved
          // The open actions, because that is the thing somebody wants
          // from a list of past meetings: what is still owed.
          : strings.meetMinutesDraftWithOpen(summary.openActions),
      icon: AppIcons.minutes,
      background: summary.isApproved
          ? finance.incomeSurface
          : finance.warningSurface,
      foreground: summary.isApproved ? finance.income : finance.warning,
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.icon,
    required this.background,
    required this.foreground,
  });

  final String label;
  final IconData icon;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.sm,
      vertical: AppSpacing.xxs,
    ),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(AppRadius.pill),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: foreground),
        const SizedBox(width: AppSpacing.xxs),
        // `Flexible`, because a chip is a label and a label may be
        // longer than the card at 1.3× text — *Haijanakiliwa* on a
        // 360-wide phone overflowed by 50 pixels, which
        // `layout_test.dart` is there to catch. Ellipsising a chip at an
        // extreme scale is right; pushing it off the screen is not.
        Flexible(
          child: Text(
            label,
            style: AppTypography.labelSmall.copyWith(color: foreground),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
  );
}

/// What was said, as the evidence behind an item.
///
/// Drawn everywhere an item is, and never collapsed away: the citation is
/// the only thing standing between an extracted action and an
/// unverifiable claim, so it is on screen rather than behind a tap.
class CitationLine extends StatelessWidget {
  const CitationLine({required this.source, this.onTap, super.key});

  final ItemSource source;

  /// Opens the transcript at this segment. Null where there is nowhere to
  /// go — a minutes screen reached without a transcript, which cannot
  /// happen, and an export preview, which has no router.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    final body = Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: finance.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border(
          left: BorderSide(color: finance.border, width: 3),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            clockLabel(source.startMs),
            style: AppTypography.labelSmall.copyWith(
              color: finance.textSecondary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              source.text,
              style: AppTypography.caption.copyWith(
                color: finance.textSecondary,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: AppSpacing.xs),
            Icon(AppIcons.chevronRight, size: 16, color: finance.textTertiary),
          ],
        ],
      ),
    );

    if (onTap == null) return body;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: body,
    );
  }
}

/// The notice that has to be on screen the whole time capture is live.
///
/// **This is the acceptance gate made visible.** The directive prohibits
/// covert recording, and §8.6's second requirement is a persistent
/// indicator. It is drawn from `CaptureState.isLive` and from nothing
/// else, which means a paused recorder still shows it — a paused recorder
/// is still a recorder in the room.
///
/// It is deliberately loud: a red dot, a label, and the elapsed time. An
/// indicator somebody can mistake for decoration is not an indicator.
class RecordingIndicator extends StatelessWidget {
  const RecordingIndicator({
    required this.elapsedMs,
    required this.isPaused,
    this.amplitude,
    super.key,
  });

  final int elapsedMs;
  final bool isPaused;

  /// 0..1, or null where the platform does not say — drawn as a steady
  /// dot, because one that stopped moving would read as a recording that
  /// had stopped.
  final double? amplitude;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;

    // The dot grows with the level, between two bounds that keep it
    // obviously a dot. An animation, not a figure.
    final level = (amplitude ?? 0.45).clamp(0.0, 1.0);
    final size = 10.0 + (isPaused ? 0.0 : level * 6.0);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: finance.expenseSurface,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: finance.expense.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 400),
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: finance.expense,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            child: Text(
              isPaused ? strings.meetPaused : strings.meetRecordingNow,
              style: AppTypography.labelSmall.copyWith(
                color: finance.expense,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Text(
            clockLabel(elapsedMs),
            style: AppTypography.label.copyWith(
              color: finance.expense,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// What to say when the microphone cannot be used, and what to offer.
///
/// Four sentences and three different next steps, which is why
/// [RecorderBlocker] is an enum and not a boolean.
class MicrophoneBlockedNote extends StatelessWidget {
  const MicrophoneBlockedNote({
    required this.blocker,
    required this.onAllow,
    required this.onOpenSettings,
    super.key,
  });

  final RecorderBlocker blocker;

  /// Asking again, which only helps when the refusal was not permanent.
  final VoidCallback onAllow;

  /// The system settings, which is the only thing that undoes a permanent
  /// refusal.
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;

    final (said, action, onPressed) = switch (blocker) {
      RecorderBlocker.permissionDenied => (
        strings.meetMicDenied,
        strings.meetMicAllow,
        onAllow,
      ),
      RecorderBlocker.permissionPermanentlyDenied => (
        strings.meetMicBlocked,
        strings.meetOpenSettings,
        onOpenSettings,
      ),
      RecorderBlocker.noMicrophone => (
        strings.meetNoMicrophone,
        null,
        null,
      ),
      RecorderBlocker.unavailable ||
      RecorderBlocker.unknown => (
        strings.meetMicUnavailable,
        strings.actionRetry,
        onAllow,
      ),
    };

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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(AppIcons.warning, size: 18, color: finance.warning),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  said,
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          if (action != null && onPressed != null) ...[
            const SizedBox(height: AppSpacing.sm),
            AppButton(
              label: action,
              onPressed: onPressed,
              variant: AppButtonVariant.secondary,
              size: AppButtonSize.small,
              isFullWidth: false,
            ),
          ],
        ],
      ),
    );
  }
}
