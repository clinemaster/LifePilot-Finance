import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/design_system/design_system.dart';
import '../widgets/settings_widgets.dart';

/// Where to go when the app is not enough.
///
/// Every row here opens a sheet saying what it will do and that it does
/// not do it yet. A help centre link that goes nowhere is the oldest
/// broken promise in software; saying so costs a sentence.
class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  /// Kept beside `pubspec.yaml`'s version by hand.
  ///
  /// Reading the real one needs a plugin and a platform channel, which
  /// is more machinery than a line of text is worth before there is a
  /// release to track.
  static const String appVersion = '1.0.0 (build 1)';

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;

    return Scaffold(
      appBar: AppTopBar(
        title: strings.settingsHelpSupport,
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
            SettingsSection(
              title: strings.helpGettingHelp,
              rows: [
                SettingsRow(
                  title: strings.helpCentre,
                  subtitle: strings.helpCentreSubtitle,
                  icon: AppIcons.info,
                  onTap: () => _sheet(
                    context,
                    strings.helpCentre,
                    strings.helpCentreBody,
                  ),
                ),
                SettingsRow(
                  title: strings.helpFaq,
                  subtitle: strings.helpFaqSubtitle,
                  icon: AppIcons.assistant,
                  onTap: () => _sheet(
                    context,
                    strings.helpFaq,
                    strings.helpFaqBody,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sectionGap),

            SettingsSection(
              title: strings.helpGettingInTouch,
              rows: [
                SettingsRow(
                  title: strings.helpContact,
                  subtitle: strings.helpContactSubtitle,
                  icon: AppIcons.profile,
                  onTap: () => _sheet(
                    context,
                    strings.helpContact,
                    strings.helpContactBody,
                  ),
                ),
                SettingsRow(
                  title: strings.helpFeedback,
                  subtitle: strings.helpFeedbackSubtitle,
                  icon: AppIcons.edit,
                  onTap: () => _sheet(
                    context,
                    strings.helpFeedback,
                    strings.helpFeedbackBody,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sectionGap),

            SettingsSection(
              title: strings.helpLegal,
              rows: [
                SettingsRow(
                  title: strings.helpTerms,
                  icon: AppIcons.transactions,
                  onTap: () => _sheet(
                    context,
                    strings.helpTerms,
                    strings.helpTermsBody,
                  ),
                ),
                SettingsRow(
                  title: strings.secPrivacyPolicy,
                  icon: AppIcons.insurance,
                  onTap: () => _sheet(
                    context,
                    strings.secPrivacyPolicy,
                    strings.secPrivacyTodayNote,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sectionGap),

            AppCard(
              child: Column(
                children: [
                  Text(
                    'LifePilot Finance',
                    style: AppTypography.titleCard.copyWith(
                      color: finance.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    strings.helpVersion(appVersion),
                    style: AppTypography.bodySmall.copyWith(
                      color: finance.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    strings.appTagline,
                    style: AppTypography.caption.copyWith(
                      color: finance.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _sheet(BuildContext context, String title, String body) =>
      AppBottomSheet.show<void>(
        context,
        title: title,
        child: Builder(
          builder: (context) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                body,
                style: AppTypography.bodyMedium.copyWith(
                  color: context.finance.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              PlaceholderNote(message: context.strings.helpNotWiredUp),
              const SizedBox(height: AppSpacing.lg),
              AppButton.primary(
                label: context.strings.actionClose,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      );
}
