import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../onboarding/presentation/providers/auth_providers.dart';
import '../../../onboarding/presentation/providers/onboarding_providers.dart';
import '../widgets/settings_widgets.dart';

/// How you get in, what is kept, and how to leave.
///
/// ## Security and privacy on one screen
///
/// They are the same question from two sides — who can see this, and
/// what is there to see — and splitting them means a user looking for
/// "delete my account" has two places to guess between.
class SecurityPrivacyScreen extends ConsumerWidget {
  const SecurityPrivacyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final strings = context.strings;
    final api = ref.watch(apiConfigProvider);
    final profile = ref.watch(onboardingControllerProvider).draft;
    final config = ref.watch(authConfigProvider);

    return Scaffold(
      appBar: AppTopBar(
        title: strings.settingsSecurityPrivacy,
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
              title: strings.secSigningIn,
              subtitle: config.isMock
                  ? strings.secSigningInMock
                  : strings.secSigningInReal,
              rows: [
                SettingsRow(
                  title: strings.secSignedInAs,
                  subtitle: profile?.email ?? strings.secNotSignedIn,
                  icon: AppIcons.profile,
                  value: config.isMock ? strings.secDemo : 'Google',
                ),
                SettingsRow(
                  title: strings.secNoPasswordTitle,
                  subtitle: strings.secNoPasswordBody,
                  icon: AppIcons.insurance,
                ),
                // Worth a row of its own: it is the one piece of security
                // in the app that is already real, on a screen where the
                // app lock above it is not.
                if (!config.isMock)
                  SettingsRow(
                    title: strings.secKeystoreTitle,
                    subtitle: strings.secKeystoreBody,
                    icon: AppIcons.hidden,
                  ),
              ],
            ),
            if (config.isMock) ...[
              const SizedBox(height: AppSpacing.md),
              PlaceholderNote(
                message: strings.secMockBuildNote,
                icon: AppIcons.profile,
              ),
            ],
            const SizedBox(height: AppSpacing.sectionGap),

            SettingsSection(
              title: strings.secLockingTitle,
              rows: [
                SettingsRow(
                  title: strings.secRequireUnlock,
                  subtitle: strings.secRequireUnlockBody,
                  icon: AppIcons.hidden,
                  // Switched off and inert on purpose: a lock that looks
                  // enabled and does not lock is worse than none at all.
                  trailing: Switch.adaptive(value: false, onChanged: null),
                ),
                SettingsRow(
                  title: strings.secBiometrics,
                  subtitle: strings.secBiometricsBody,
                  icon: AppIcons.success,
                  trailing: Switch.adaptive(value: false, onChanged: null),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            PlaceholderNote(message: strings.secLockNote),
            const SizedBox(height: AppSpacing.sectionGap),

            SettingsSection(
              title: strings.settingsYourData,
              subtitle: strings.secDataSubtitle,
              rows: [
                SettingsRow(
                  title: strings.secOnThisPhoneTitle,
                  // "No server has them, because there is no server
                  // yet" was written when that was true. It is the
                  // flattest statement in the app and the one a user is
                  // most likely to rely on, so it has to follow the
                  // build it is shown in.
                  subtitle: api.isUsable
                      ? strings.secOnServerBody(api.uri?.host ?? '')
                      : strings.secOnThisPhoneBody,
                  icon: AppIcons.hidden,
                ),
                SettingsRow(
                  title: strings.secExport,
                  subtitle: strings.secExportSubtitle,
                  icon: AppIcons.download,
                  onTap: () => _export(context),
                ),
                SettingsRow(
                  title: strings.secPrivacyPolicy,
                  icon: AppIcons.info,
                  onTap: () => _policy(context),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sectionGap),

            SettingsSection(
              title: strings.secLeaving,
              rows: [
                SettingsRow(
                  title: strings.settingsDeleteAccount,
                  subtitle: strings.secDeleteSubtitle,
                  icon: AppIcons.delete,
                  isDestructive: true,
                  onTap: () => _deleteAccount(context, ref),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),

            Text(
              strings.secDeleteNote,
              style: AppTypography.caption.copyWith(
                color: finance.textTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _export(BuildContext context) => AppBottomSheet.show<void>(
    context,
    title: context.strings.secExport,
    child: _Placeholder(
      lines: [context.strings.secExportBody, context.strings.secExportNote],
    ),
  );

  Future<void> _policy(BuildContext context) => AppBottomSheet.show<void>(
    context,
    title: context.strings.secPrivacyPolicy,
    child: _Placeholder(
      lines: [
        context.strings.secPrivacyPolicyBody,
        context.strings.secPrivacyTodayNote,
      ],
    ),
  );

  Future<void> _deleteAccount(BuildContext context, WidgetRef ref) async {
    final strings = context.strings;
    final confirmed = await AppDialog.confirm(
      context,
      title: strings.secDeleteQuestion,
      message: strings.secDeleteBody,
      confirmLabel: strings.settingsDeleteAccount,
      isDestructive: true,
      icon: AppIcons.delete,
    );
    if (confirmed != true || !context.mounted) return;

    // Confirmed, and still nothing is deleted. The confirmation is the
    // part being reviewed; the deletion needs an account service to
    // delete from, and pretending otherwise would be a lie about
    // someone's data.
    await AppBottomSheet.show<void>(
      context,
      title: strings.secNothingDeletedTitle,
      child: _Placeholder(
        lines: [
          strings.secNothingDeletedBody,
          strings.secNothingDeletedNote,
        ],
      ),
    );
  }
}

/// A sheet that says what a control will do, and that it does not do it
/// yet.
class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.lines});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final line in lines) ...[
          Text(
            line,
            style: AppTypography.bodyMedium.copyWith(
              color: finance.textSecondary,
            ),
          ),
          if (line != lines.last) const SizedBox(height: AppSpacing.md),
        ],
        const SizedBox(height: AppSpacing.lg),
        AppButton.primary(
          label: context.strings.actionClose,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}
