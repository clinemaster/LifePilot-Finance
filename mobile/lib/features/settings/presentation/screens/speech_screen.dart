import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/speech/domain/model_catalogue.dart';
import '../../../../core/speech/domain/model_download.dart';
import '../../../../core/speech/presentation/model_download_controller.dart';
import '../widgets/settings_widgets.dart';

/// What LifePilot does with somebody's voice, and the one thing they can
/// decide about it.
///
/// ## Why this screen exists at all
///
/// Two reasons, and the second is the one that made it a screen rather
/// than a line of help text.
///
/// **A claim should be checkable.** The product says recognition happens
/// on the phone; somewhere has to say so plainly, in both languages, to
/// somebody who did not read a design document.
///
/// **A 69 MB download is a decision.** §4 of the directive forbids
/// fetching a model automatically, and the honest reading of that is not
/// *ask once in a dialogue* — it is *put the size on screen, let them
/// start it, let them stop it, and let them take it back off the phone
/// afterwards*. All four are here.
class SpeechScreen extends ConsumerWidget {
  const SpeechScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final state = ref.watch(modelDownloadProvider);

    return Scaffold(
      appBar: AppTopBar(
        title: strings.speechTitle,
        showBack: true,
        onBack: () => leaveSettings(context),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenH,
            AppSpacing.lg,
            AppSpacing.screenH,
            AppSpacing.xxl,
          ),
          children: [
            _Explainer(
              heading: strings.speechOnDeviceHeading,
              body: strings.speechOnDeviceBody,
              icon: AppIcons.lock,
            ),
            const SizedBox(height: AppSpacing.lg),
            _ModelSection(state: state),
            const SizedBox(height: AppSpacing.lg),
            _Explainer(
              heading: strings.speechSwahiliHeading,
              body: strings.speechSwahiliBody,
              icon: AppIcons.info,
            ),
          ],
        ),
      ),
    );
  }
}

class _Explainer extends StatelessWidget {
  const _Explainer({
    required this.heading,
    required this.body,
    required this.icon,
  });

  final String heading;
  final String body;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final text = context.text;

    return AppCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppIconBadge(icon: icon, tone: AppIconTone.neutral),
          const SizedBox(width: AppSpacing.md),
          // `Expanded` on the text and nothing intrinsic beside it: the
          // shape Stage 32 found nine overflows in was a `Row` with one
          // `Expanded` child and one that was not.
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(heading, style: text.titleSmall),
                const SizedBox(height: AppSpacing.xs),
                Text(body, style: text.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The model: what it costs, how far along, and how to undo it.
class _ModelSection extends ConsumerWidget {
  const _ModelSection({required this.state});

  final ModelDownloadState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final text = context.text;
    final controller = ref.read(modelDownloadProvider.notifier);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(strings.speechModelHeading, style: text.titleSmall),
          const SizedBox(height: AppSpacing.sm),
          ..._bodyFor(context, state, strings),
          const SizedBox(height: AppSpacing.md),
          ..._actionsFor(context, state, strings, controller),
        ],
      ),
    );
  }

  List<Widget> _bodyFor(
    BuildContext context,
    ModelDownloadState state,
    AppStrings strings,
  ) {
    final text = context.text;

    return switch (state.phase) {
      DownloadPhase.ready => [
        Text(strings.speechModelReady, style: text.bodySmall),
      ],
      DownloadPhase.downloading => [
        Text(
          strings.speechModelDownloading(
            strings.speechMegabytes(megabytes(state.received)),
            strings.speechMegabytes(megabytes(state.total)),
          ),
          style: text.bodySmall,
        ),
        const SizedBox(height: AppSpacing.sm),
        AppProgressBar(value: state.progress ?? 0),
      ],
      DownloadPhase.checking || DownloadPhase.installing => [
        Text(strings.speechModelInstalling, style: text.bodySmall),
        const SizedBox(height: AppSpacing.sm),
        const AppProgressBar(value: 0),
      ],
      DownloadPhase.cancelled => [
        Text(strings.speechModelCancelled, style: text.bodySmall),
      ],
      DownloadPhase.failed => [
        Text(_whyFailed(strings, state.blocker), style: text.bodySmall),
      ],
      DownloadPhase.offered => [
        Text(strings.speechModelOffered, style: text.bodySmall),
        const SizedBox(height: AppSpacing.xs),
        // The size, before anybody agrees to it. The whole point of
        // §4's *do not download automatically* is that this number is
        // visible first.
        Text(
          strings.speechModelSize(
            strings.speechMegabytes(
              megabytes(SpeechModelCatalogue.englishBytes),
            ),
          ),
          style: text.labelSmall,
        ),
      ],
    };
  }

  List<Widget> _actionsFor(
    BuildContext context,
    ModelDownloadState state,
    AppStrings strings,
    ModelDownloadController controller,
  ) {
    return switch (state.phase) {
      DownloadPhase.ready => [
        AppButton(
          label: strings.speechModelRemove,
          variant: AppButtonVariant.text,
          onPressed: controller.remove,
        ),
      ],
      DownloadPhase.downloading ||
      DownloadPhase.checking ||
      DownloadPhase.installing => [
        AppButton(
          label: strings.speechModelCancel,
          variant: AppButtonVariant.text,
          onPressed: controller.cancel,
        ),
      ],
      DownloadPhase.failed || DownloadPhase.cancelled => [
        AppButton(
          label: strings.speechModelRetry,
          onPressed: controller.download,
        ),
      ],
      DownloadPhase.offered => [
        AppButton(
          label: strings.speechModelDownload,
          onPressed: controller.download,
        ),
      ],
    };
  }

  /// One sentence per blocker, because each leads somewhere different:
  /// clear some space, check the connection, or simply try again.
  static String _whyFailed(AppStrings strings, DownloadBlocker blocker) =>
      switch (blocker) {
        DownloadBlocker.noRoom => strings.speechModelFailedRoom,
        DownloadBlocker.unreachable => strings.speechModelFailedNetwork,
        DownloadBlocker.refused => strings.speechModelFailedRefused,
        DownloadBlocker.truncated => strings.speechModelFailedTruncated,
        DownloadBlocker.cannotWrite => strings.speechModelFailedWrite,
        DownloadBlocker.none => strings.speechModelFailedNetwork,
      };
}

/// Bytes as a whole number of megabytes.
///
/// Whole, because a progress line reading *41.3 MB of 69.3 MB* changes
/// four characters a second and is harder to read than one that changes
/// one.
///
/// The unit comes from the catalogue rather than being written here.
/// *MB is MB in both languages* was the first version's reasoning and
/// `untranslated_literals_test` was right to refuse it: the gate cannot
/// tell a unit from a sentence, and a screen allowed to build one string
/// in Dart is a screen that will build a second.
int megabytes(int bytes) => (bytes / (1024 * 1024)).round();
