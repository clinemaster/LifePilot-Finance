import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../../settings/presentation/widgets/settings_widgets.dart';
import '../../domain/minutes.dart';
import '../../domain/recording.dart';
import '../providers/meetings_providers.dart';

/// Choosing what an export holds, and then showing it.
///
/// ## Why the transcript is a switch and not a default
///
/// An export is the document somebody **forwards**, and ninety minutes of
/// verbatim speech attached to a one-page summary is how other people's
/// words end up in an email thread nobody meant to send them to. So it is
/// off, and the label says what turning it on means rather than only what
/// it is called.
///
/// ## Why the document is shown rather than saved
///
/// Writing a file needs a path, a permission and a platform plugin; the
/// honest thing this screen can do with no new dependency is put the text
/// where somebody can read and copy it. Saving and sharing to another app
/// are a platform capability this stage did not add — stated in
/// `docs/MEETINGS.md` rather than left for somebody to discover.
Future<void> showExportSheet(
  BuildContext context, {
  required Recording recording,
}) => AppBottomSheet.show<void>(
  context,
  title: context.strings.meetExport,
  child: _ExportSheet(recording: recording),
);

class _ExportSheet extends ConsumerStatefulWidget {
  const _ExportSheet({required this.recording});

  final Recording recording;

  @override
  ConsumerState<_ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends ConsumerState<_ExportSheet> {
  ExportFormat _format = ExportFormat.markdown;
  bool _withTranscript = false;
  String? _document;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;
    final export = ref.watch(exportProvider);

    if (_document case final text?) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            strings.meetExportReady,
            style: AppTypography.bodySmall.copyWith(
              color: finance.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Container(
            constraints: const BoxConstraints(maxHeight: 320),
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: finance.surfaceMuted,
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                text,
                style: AppTypography.caption.copyWith(fontFamily: 'monospace'),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            strings.meetExportCopyWhy,
            style: AppTypography.caption.copyWith(
              color: finance.textTertiary,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          AppButton(
            label: strings.actionDone,
            onPressed: () => Navigator.of(context).pop(),
            isFullWidth: true,
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(strings.meetExportFormat, style: AppTypography.label),
        const SizedBox(height: AppSpacing.sm),
        for (final format in ExportFormat.values)
          SettingsRow(
            title: format.label(strings),
            trailing: _format == format
                ? Icon(AppIcons.check, size: 18, color: finance.info)
                : null,
            onTap: () => setState(() => _format = format),
          ),
        const SizedBox(height: AppSpacing.md),

        SettingsRow(
          title: strings.meetIncludeTranscript,
          subtitle: strings.meetIncludeTranscriptWhy,
          trailing: Switch.adaptive(
            value: _withTranscript,
            onChanged: (on) => setState(() => _withTranscript = on),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

        AppButton(
          label: strings.meetExport,
          icon: AppIcons.share,
          onPressed: export.isLoading ? null : _render,
          isFullWidth: true,
        ),
      ],
    );
  }

  Future<void> _render() async {
    final text = await ref.read(exportProvider.notifier).render(
      widget.recording.id,
      format: _format,
      withTranscript: _withTranscript,
    );
    if (!mounted) return;

    if (text == null) {
      AppSnackbar.error(context, context.strings.meetExportFailed);
      return;
    }
    setState(() => _document = text);
  }
}
