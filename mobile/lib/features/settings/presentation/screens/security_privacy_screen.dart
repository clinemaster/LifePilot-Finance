import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/l10n/locale_providers.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/platform/open_link.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../account/presentation/providers/account_providers.dart';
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
///
/// ## Two of these controls are real as of Stage 13
///
/// *A copy of your data* and *Delete my account* were honest placeholders
/// from Stage 5 to Stage 12 — they said what they would do and that they
/// did not do it yet, which was true while there was no server endpoint
/// behind either. Strategy §7 built both, so the placeholders would now
/// be the lie they were written to avoid.
///
/// The app lock and the biometrics switch above them are **still** inert,
/// and still say so. A lock that looks enabled and does not lock is worse
/// than none at all.
class SecurityPrivacyScreen extends ConsumerStatefulWidget {
  const SecurityPrivacyScreen({super.key});

  @override
  ConsumerState<SecurityPrivacyScreen> createState() =>
      _SecurityPrivacyScreenState();
}

class _SecurityPrivacyScreenState
    extends ConsumerState<SecurityPrivacyScreen> {
  @override
  void initState() {
    super.initState();
    // Both answers come from the account, so they are read once when the
    // screen opens rather than when a row is tapped: somebody arriving
    // here with a deletion pending has to see it without touching
    // anything.
    Future.microtask(() => ref.read(dataRightsProvider.notifier).load());
  }

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;
    final api = ref.watch(apiConfigProvider);
    final profile = ref.watch(onboardingControllerProvider).draft;
    final config = ref.watch(authConfigProvider);
    final rights = ref.watch(dataRightsProvider);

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
                  title: strings.accountCopyTitle,
                  subtitle: _copySubtitle(strings, rights),
                  icon: AppIcons.download,
                  onTap: rights.isAsking ? null : () => _copy(context),
                ),
                // Stage 31. The trail has been written to since Phase 1B
                // and readable over the API since Stage 13; this is the
                // first way into it that is not a data export.
                SettingsRow(
                  title: strings.activityTitle,
                  subtitle: strings.activityWhy,
                  icon: AppIcons.history,
                  onTap: () => context.push(Routes.settingsActivity),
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
                if (rights.isLeaving)
                  SettingsRow(
                    title: strings.accountLeavingTitle,
                    subtitle: _leavingOn(strings, rights),
                    icon: AppIcons.warning,
                    isDestructive: true,
                    onTap: rights.isAsking ? null : () => _stay(context),
                  )
                else
                  SettingsRow(
                    title: strings.accountLeaveTitle,
                    subtitle: strings.accountLeaveBody,
                    icon: AppIcons.delete,
                    isDestructive: true,
                    onTap: rights.isAsking ? null : () => _leave(context),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),

            Text(
              rights.isLeaving
                  ? strings.accountLeavingNote
                  : strings.secDeleteNote,
              style: AppTypography.caption.copyWith(
                color: finance.textTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// What the copy row says underneath its name.
  String _copySubtitle(AppStrings strings, DataRights rights) =>
      switch (rights.copy) {
        CopyStatus.loading => strings.accountCopyNone,
        CopyStatus.working => strings.accountCopyWorking,
        CopyStatus.ready => strings.accountCopyReady,
        CopyStatus.failed => strings.accountExportFailed,
        CopyStatus.none => strings.accountCopyNone,
      };

  String _leavingOn(AppStrings strings, DataRights rights) {
    final when = rights.deletion?.purgeAfter;
    if (when == null) return strings.accountLeavingNoDate;
    return strings.accountLeavingOn(
      ref.read(dateLabelsProvider).full(when),
    );
  }

  Future<void> _copy(BuildContext context) async {
    final strings = context.strings;

    await AppBottomSheet.show<void>(
      context,
      title: strings.accountCopyTitle,
      // The sheet watches, so asking for a copy and waiting for it both
      // happen without leaving the screen — which is the point of a job
      // the client polls.
      child: Consumer(
        builder: (context, ref, _) {
          final rights = ref.watch(dataRightsProvider);
          return _CopySheet(rights: rights, strings: strings);
        },
      ),
    );
  }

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

  Future<void> _leave(BuildContext context) async {
    final strings = context.strings;

    final confirmed = await AppDialog.confirm(
      context,
      title: strings.accountLeaveQuestion,
      // What goes, and that nothing goes today. Both sentences matter:
      // the first is the consequence and the second is the reason this
      // is survivable.
      message: '${strings.accountLeaveBody}\n\n${strings.accountLeaveExplain}',
      confirmLabel: strings.accountLeaveConfirm,
      isDestructive: true,
      icon: AppIcons.delete,
    );
    if (confirmed != true || !context.mounted) return;

    final asked = await ref.read(dataRightsProvider.notifier).askToLeave();
    if (!context.mounted) return;

    final rights = ref.read(dataRightsProvider);
    if (asked) {
      AppSnackbar.info(context, _leavingOn(strings, rights));
    } else {
      AppSnackbar.error(
        context,
        rights.error.isEmpty ? strings.accountRightsFailed : rights.error,
      );
    }
  }

  Future<void> _stay(BuildContext context) async {
    final strings = context.strings;

    final confirmed = await AppDialog.confirm(
      context,
      title: strings.accountLeavingKeep,
      message: strings.accountLeavingNote,
      confirmLabel: strings.accountLeavingKeep,
      icon: AppIcons.success,
    );
    if (confirmed != true || !context.mounted) return;

    final kept = await ref.read(dataRightsProvider.notifier).stay();
    if (!context.mounted) return;

    if (kept) {
      AppSnackbar.success(context, strings.accountLeavingKept);
    } else {
      final error = ref.read(dataRightsProvider).error;
      AppSnackbar.error(
        context,
        error.isEmpty ? strings.accountRightsFailed : error,
      );
    }
  }
}

/// The copy, in whatever state it is in.
///
/// One sheet and four states, rather than four sheets: *ask*, *waiting*,
/// *here is the link* and *it failed* are the same question answered at
/// different moments, and a user who asked and waited should not watch
/// the screen change shape underneath them.
class _CopySheet extends ConsumerWidget {
  const _CopySheet({required this.rights, required this.strings});

  final DataRights rights;
  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          switch (rights.copy) {
            CopyStatus.ready => strings.accountCopyLink,
            CopyStatus.working => strings.accountCopyWorkingBody,
            CopyStatus.failed => strings.accountExportFailed,
            _ => strings.accountCopyNone,
          },
          style: AppTypography.bodyMedium.copyWith(
            color: finance.textSecondary,
          ),
        ),

        if (rights.copy == CopyStatus.ready) ...[
          const SizedBox(height: AppSpacing.md),
          // The warning the document carries in its own header, said
          // again here: somebody about to open a file holding their NIDA
          // number in plain text should be told before they do, not
          // inside it.
          StatusIndicator(
            label: strings.accountCopyWarning,
            tone: StatusTone.warning,
          ),
          const SizedBox(height: AppSpacing.md),
          SelectableText(
            rights.available!.url,
            style: AppTypography.bodySmall.copyWith(
              color: finance.textPrimary,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          // **The button R56 was about.** Strategy §7 promises somebody a
          // copy of everything they own, and until Stage 21 the only way
          // to collect it was to read a signed URL off this screen and
          // find a browser inside five minutes. The link stays visible —
          // Stage 11's point, that handing a capability to a browser is
          // the user's decision, is honoured by making it a tap rather
          // than by withholding the tap.
          AppButton(
            label: strings.linkOpen,
            icon: AppIcons.link,
            onPressed: () => openLink(context, ref, rights.available!.url),
            variant: AppButtonVariant.secondary,
            isFullWidth: false,
          ),
        ],

        if (rights.copy == CopyStatus.working) ...[
          const SizedBox(height: AppSpacing.md),
          const LoadingState(),
        ],

        const SizedBox(height: AppSpacing.lg),
        AppButton(
          label: switch (rights.copy) {
            CopyStatus.ready => strings.accountCopyAgain,
            CopyStatus.failed => strings.accountCopyFailedAction,
            _ => strings.accountCopyAsk,
          },
          icon: AppIcons.download,
          isLoading: rights.isAsking,
          onPressed: rights.copy == CopyStatus.working
              ? null
              : () => ref.read(dataRightsProvider.notifier).askForCopy(),
        ),
      ],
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
