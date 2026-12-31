import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app.dart';
import '../../../core/config/app_info.dart';
import '../../../core/platform/diagnostics.dart';
import '../../../core/api/api_client.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/l10n/app_language.dart';
import '../../notifications/data/mock_notification_repository.dart';
import '../../notifications/domain/notification_settings.dart';
import '../../notifications/presentation/providers/notification_providers.dart';
import '../../../core/design_system/design_system.dart';
import '../../../core/router/routes.dart';
import '../../assistant/presentation/providers/assistant_providers.dart';
import '../../account/data/mock_account_repository.dart';
import '../../meetings/data/mock_meetings_repository.dart';
import '../../meetings/presentation/providers/meetings_providers.dart';
import '../../account/presentation/providers/account_providers.dart';
import '../../notes/data/mock_notes_repository.dart';
import '../../notes/presentation/providers/notes_providers.dart';
import '../../wallet/data/mock_wallet_repository.dart';
import '../../wallet/presentation/providers/wallet_providers.dart';
import '../../dashboard/data/mock_dashboard_repository.dart';
import '../../dashboard/presentation/providers/dashboard_providers.dart';
import '../../onboarding/presentation/providers/auth_providers.dart';
import '../../onboarding/presentation/providers/onboarding_providers.dart';
import 'providers/settings_providers.dart';
import 'widgets/accent_picker.dart';
import 'widgets/settings_widgets.dart';
import '../../../core/review/broken_reads.dart';
import '../../voice/presentation/providers/voice_providers.dart';

/// Everything about the account, in one place.
///
/// ## A hub, not a pile
///
/// Seven sections, each a row that opens one screen. The alternative —
/// every switch in the app on one scrolling page — is how a settings
/// screen becomes the place nobody can find anything. It is also why the
/// rows carry their current value: someone checking which currency they
/// are on should not have to open a screen to find out.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final profile = ref.watch(onboardingControllerProvider).draft;
    final strings = context.strings;
    final themeMode = ref.watch(themeModeProvider);
    final notices = ref.watch(notificationsProvider).settings;
    final subscription = ref.watch(subscriptionProvider);
    final dataMode = ref.watch(mockDataModeProvider);

    return Scaffold(
      // Transparent so the canvas runs behind the bar and under the
      // status bar, which is what makes it read as one surface rather
      // than a coloured panel below a white strip.
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: true,
      appBar: AppTopBar(
        title: strings.settingsTitle,
        showBack: true,
        onBack: () => leaveSettings(context, fallback: Routes.home),
        backgroundColor: Colors.transparent,
      ),
      body: AppBackdrop(
        child: SafeArea(
          child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenH,
            AppSpacing.md,
            AppSpacing.screenH,
            AppSpacing.xxl,
          ),
          children: [
            if (profile != null)
              AppCard(
                onTap: () => context.push(Routes.settingsProfile),
                child: Row(
                  children: [
                    AppAvatar(label: profile.name, size: AppIconSize.huge),
                    const SizedBox(width: AppSpacing.lg),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            profile.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.titleCard.copyWith(
                              color: finance.textPrimary,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xxs),
                          Text(
                            profile.email,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.bodySmall.copyWith(
                              color: finance.textSecondary,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Row(
                            children: [
                              AppBadge(
                                label: subscription.plan.label(strings),
                                tone: subscription.isPremium
                                    ? BadgeTone.income
                                    : BadgeTone.neutral,
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Flexible(
                                child: Text(
                                  '${profile.country.name} · '
                                  '${profile.currency.code}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.caption.copyWith(
                                    color: finance.textTertiary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      AppIcons.chevronRight,
                      size: AppIconSize.md,
                      color: finance.textTertiary,
                    ),
                  ],
                ),
              ),
            const SizedBox(height: AppSpacing.sectionGap),

            SettingsSection(
              title: strings.settingsPreferences,
              icon: AppIcons.settings,
              rows: [
                SettingsRow(
                  title: strings.settingsRegionRow,
                  icon: AppIcons.language,
                  value:
                      '${(profile?.language ?? AppLanguage.initial).label} · '
                      '${profile?.currency.code ?? 'TZS'}',
                  onTap: () => context.push(Routes.settingsPreferences),
                ),
                SettingsRow(
                  title: strings.settingsAppearance,
                  icon: AppIcons.visible,
                  value: switch (themeMode) {
                    ThemeMode.system => strings.themeSystem,
                    ThemeMode.light => strings.themeLight,
                    ThemeMode.dark => strings.themeDark,
                  },
                  onTap: () => context.push(Routes.settingsPreferences),
                ),
                // The one control that lives on the hub rather than
                // behind a row. It belongs here because picking a
                // colour is a glance-and-tap, and because the effect is
                // visible on this very screen — the tiles and headings
                // either side of it repaint as you choose.
                SettingsRow(
                  title: strings.settingsAccent,
                  subtitle: strings.settingsAccentSubtitle,
                  icon: AppIcons.palette,
                ),
                const Padding(
                  padding: EdgeInsets.only(bottom: AppSpacing.sm),
                  child: AccentPicker(),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sectionGap),

            SettingsSection(
              title: strings.navNotifications,
              icon: AppIcons.notifications,
              rows: [
                SettingsRow(
                  title: strings.settingsAlertsRow,
                  icon: AppIcons.pending,
                  value: notices.enabled
                      ? strings.noticeOnCount(
                          notices.onCount,
                          NoticeChannel.values.length,
                        )
                      : strings.noticeAllOff,
                  onTap: () => context.push(Routes.settingsNotifications),
                ),
                SettingsRow(
                  // Here rather than under Security & privacy, though it
                  // is partly a privacy screen: what somebody comes
                  // looking for is *why does dictation not work*, and
                  // that is a feature question.
                  title: strings.speechTitle,
                  subtitle: strings.speechSubtitle,
                  // `voice` is the microphone and belongs to the
                  // dictation-language row further down. This screen is
                  // about the **words that come out**, which is what the
                  // transcript icon says.
                  icon: AppIcons.transcript,
                  onTap: () => context.push(Routes.settingsSpeech),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sectionGap),

            SettingsSection(
              title: strings.settingsSecurityPrivacy,
              icon: AppIcons.insurance,
              rows: [
                SettingsRow(
                  title: strings.settingsSecurity,
                  subtitle: strings.settingsSecuritySubtitle,
                  icon: AppIcons.lock,
                  onTap: () => context.push(Routes.settingsPrivacy),
                ),
                SettingsRow(
                  title: strings.settingsYourData,
                  subtitle: strings.settingsYourDataSubtitle,
                  icon: AppIcons.download,
                  onTap: () => context.push(Routes.settingsPrivacy),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sectionGap),

            SettingsSection(
              title: strings.settingsSubscription,
              icon: AppIcons.subscriptions,
              rows: [
                SettingsRow(
                  title: strings.settingsYourPlan,
                  subtitle: subscription.isPremium
                      ? strings.settingsPlanPremium
                      : strings.settingsPlanFree,
                  icon: AppIcons.success,
                  value: subscription.plan.label(strings),
                  onTap: () => context.push(Routes.settingsSubscription),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sectionGap),

            SettingsSection(
              title: strings.settingsHelpSupport,
              icon: AppIcons.help,
              rows: [
                SettingsRow(
                  title: strings.settingsHelpRow,
                  icon: AppIcons.contact,
                  onTap: () => context.push(Routes.settingsHelp),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sectionGap),

            SettingsSection(
              title: strings.settingsAbout,
              icon: AppIcons.info,
              rows: [
                SettingsRow(
                  title: strings.settingsVersionRow,
                  subtitle: strings.settingsVersionSubtitle,
                  icon: AppIcons.airtime,
                  value: strings.appVersionDisplay(AppInfo.version, AppInfo.build),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sectionGap),

            // ------------------------------------------------ review only
            SectionHeader(
              title: strings.settingsReviewControls,
              subtitle: strings.settingsReviewControlsSubtitle,
              padding: EdgeInsets.zero,
            ),
            const SizedBox(height: AppSpacing.md),
            AppCard(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.cardPadding,
                vertical: AppSpacing.xs,
              ),
              child: Column(
                children: [
                  SettingsRow(
                    title: strings.settingsEmptyDashboard,
                    subtitle: strings.settingsEmptyDashboardSubtitle,
                    trailing: Switch.adaptive(
                      value: dataMode == MockDataMode.empty,
                      onChanged: (isEmpty) => ref
                          .read(mockDataModeProvider.notifier)
                          .select(
                            isEmpty
                                ? MockDataMode.empty
                                : MockDataMode.populated,
                          ),
                    ),
                  ),
                  const AppDivider(),
                  // **One switch for nine error states** (Stage 23, risk
                  // R72). Every list in this app has an error state and
                  // three of twelve mocks could reach one, so nine
                  // screens shipped a state nobody had looked at.
                  //
                  // One row rather than a scenario per module: *the read
                  // failed* is the same state everywhere, and the way a
                  // reviewer wants it is to flip it once and walk the
                  // app.
                  SettingsRow(
                    title: strings.settingsBreakReads,
                    subtitle: strings.settingsBreakReadsSubtitle,
                    trailing: Switch.adaptive(
                      value: ref.watch(brokenReadsProvider),
                      onChanged: (broken) => ref
                          .read(brokenReadsProvider.notifier)
                          .select(broken),
                    ),
                  ),
                  const AppDivider(),
                  SettingsRow(
                    title: strings.settingsFailAssistant,
                    subtitle: strings.settingsFailAssistantSubtitle,
                    trailing: Switch.adaptive(
                      value: ref.watch(assistantShouldFailProvider),
                      onChanged: (shouldFail) => ref
                          .read(assistantShouldFailProvider.notifier)
                          .set(shouldFail: shouldFail),
                    ),
                  ),
                  const AppDivider(),
                  // My Wallet has four states a reviewer cannot reach by
                  // using the app: you cannot fill a quota with a demo
                  // wallet, and you cannot make an upload fail on purpose.
                  SettingsRow(
                    title: strings.settingsWalletScenario,
                    subtitle: _walletScenarioLabel(
                      strings,
                      ref.watch(mockWalletScenarioProvider),
                    ),
                    onTap: () => _pickWalletScenario(context, ref),
                  ),
                  const AppDivider(),
                  // Notepad's are the states a reviewer cannot type their
                  // way into: a draft waiting to be recovered needs the
                  // app to have been killed at the right moment, and a
                  // failure needs a server that is down.
                  SettingsRow(
                    title: strings.settingsNotesScenario,
                    subtitle: _notesScenarioLabel(
                      strings,
                      ref.watch(mockNotesScenarioProvider),
                    ),
                    onTap: () => _pickNotesScenario(context, ref),
                  ),
                  const AppDivider(),
                  // Module C's seven states, wired in Stage 14 — risk
                  // R61, which was that Stage 11 wrote them and never
                  // gave a reviewer a way to choose one. Not one of them
                  // can be produced by using the app: a server with no
                  // Whisper binary, a meeting with nothing decided in
                  // it, a day's allowance spent, an account out of
                  // space.
                  SettingsRow(
                    title: strings.settingsMeetingsScenario,
                    subtitle: _meetingsScenarioLabel(
                      strings,
                      ref.watch(mockMeetingsScenarioProvider),
                    ),
                    onTap: () => _pickMeetingsScenario(context, ref),
                  ),
                  const AppDivider(),
                  // Phase 2 of the shared speech engine. *Speaking is not
                  // set up on this server* is the **default** state of a
                  // real deployment — the backend ships with no provider
                  // key — and nothing a reviewer does in the app can
                  // produce it, so without this switch the sentence would
                  // ship unread and the microphone's absence from every
                  // field would never be seen.
                  SettingsRow(
                    title: strings.dictatePreferredLanguage,
                    subtitle: ref.watch(mockSpeechConfiguredProvider)
                        ? strings.dictateLinkOpen
                        : strings.dictateUnavailable,
                    icon: AppIcons.voice,
                    trailing: Switch(
                      value: ref.watch(mockSpeechConfiguredProvider),
                      onChanged: (on) => ref
                          .read(mockSpeechConfiguredProvider.notifier)
                          .set(on),
                    ),
                    onTap: () => ref
                        .read(mockSpeechConfiguredProvider.notifier)
                        .set(!ref.read(mockSpeechConfiguredProvider)),
                  ),
                  const AppDivider(),
                  // The data rights (Stage 13). Three of the four states
                  // cannot be produced by using the app at all: a copy
                  // that never finishes needs a server with no worker, and
                  // a purge that has begun locks the account out, so a
                  // client can never see that answer on a real server.
                  SettingsRow(
                    title: strings.settingsAccountScenario,
                    subtitle: _accountScenarioLabel(
                      strings,
                      ref.watch(mockAccountScenarioProvider),
                    ),
                    onTap: () => _pickAccountScenario(context, ref),
                  ),
                  const AppDivider(),
                  // The inbox (Stage 28, risk R48). Until that stage a
                  // build with no backend had no notices at all, so this
                  // row's first scenario is the one a reviewer could not
                  // reach and the second is the one they were stuck
                  // with — and the third, a setting that cannot be
                  // saved, needs a server that answers.
                  SettingsRow(
                    title: strings.settingsNoticesScenario,
                    subtitle: _noticesScenarioLabel(
                      strings,
                      ref.watch(mockNotificationScenarioProvider),
                    ),
                    onTap: () => _pickNoticesScenario(context, ref),
                  ),
                  const AppDivider(),
                  // **What the app noticed about itself** (Stage 50, risk
                  // R90). A forgotten failure used to go to `debugPrint`
                  // and nowhere else, under a comment claiming that line
                  // was compiled out of a release build — it is not, and
                  // a line in a device log is a trace nobody holding the
                  // phone can reach either way. The record is in memory
                  // and holds exactly what the release log holds: a time,
                  // the label the call site wrote, and the error's type.
                  ValueListenableBuilder<List<NotedFailure>>(
                    valueListenable: failures,
                    builder: (context, noted, _) => SettingsRow(
                      title: strings.settingsRecentFailures,
                      subtitle: strings.settingsRecentFailuresCount(
                        noted.length,
                      ),
                      onTap: () => _showRecentFailures(context),
                    ),
                  ),
                  const AppDivider(),
                  SettingsRow(
                    title: strings.settingsShowcase,
                    onTap: () => context.go(Routes.showcase),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sectionGap),

            SettingsSection(
              title: strings.settingsAccount,
              icon: AppIcons.profile,
              rows: [
                SettingsRow(
                  title: strings.settingsSignOut,
                  icon: AppIcons.signOut,
                  onTap: () => _signOut(context, ref),
                ),
                SettingsRow(
                  title: strings.settingsDeleteAccount,
                  subtitle: strings.settingsDeleteAccountSubtitle,
                  icon: AppIcons.delete,
                  isDestructive: true,
                  onTap: () => context.push(Routes.settingsPrivacy),
                ),
              ],
            ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final strings = context.strings;

    final confirmed = await AppDialog.confirm(
      context,
      title: strings.settingsSignOutQuestion,
      message: ref.read(apiConfigProvider).isUsable
          ? strings.settingsSignOutServerBody
          : strings.settingsSignOutBody,
      confirmLabel: strings.settingsSignOut,
    );
    if (confirmed != true) return;

    ref.read(onboardingControllerProvider.notifier).reset();
    await ref.read(authControllerProvider.notifier).signOut();
  }
}

/// What a wallet scenario is called.
String _walletScenarioLabel(AppStrings strings, MockWalletScenario scenario) =>
    switch (scenario) {
      MockWalletScenario.normal => strings.settingsWalletScenarioNormal,
      MockWalletScenario.quotaFull => strings.settingsWalletScenarioQuotaFull,
      MockWalletScenario.uploadFails =>
        strings.settingsWalletScenarioUploadFails,
      MockWalletScenario.ocrFails => strings.settingsWalletScenarioOcrFails,
    };

/// Offers the four, and keeps the seeded wallet while switching between
/// them — see `MockWalletScenarioController.select`.
/// What the app has noticed going wrong, newest first.
///
/// Diagnostic lines, deliberately untranslated: each names a call site
/// and a class rather than addressing the reader. See
/// `core/platform/diagnostics.dart`.
Future<void> _showRecentFailures(BuildContext context) {
  final strings = context.strings;
  final noted = failures.value;

  return AppDialog.info(
    context,
    title: strings.settingsRecentFailures,
    message: noted.isEmpty
        ? strings.settingsRecentFailuresNone
        : noted.map((failure) => failure.line).join('\n'),
  );
}

Future<void> _pickWalletScenario(BuildContext context, WidgetRef ref) async {
  final strings = context.strings;
  final chosen = await AppBottomSheet.show<MockWalletScenario>(
    context,
    title: strings.settingsWalletScenario,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final scenario in MockWalletScenario.values)
            SettingsRow(
              title: _walletScenarioLabel(strings, scenario),
              onTap: () => Navigator.of(context).pop(scenario),
            ),
        ],
      ),
    ),
  );

  if (chosen == null) return;
  ref.read(mockWalletScenarioProvider.notifier).select(chosen);
}

/// What a notepad scenario is called.
String _notesScenarioLabel(AppStrings strings, MockNotesScenario scenario) =>
    switch (scenario) {
      MockNotesScenario.normal => strings.settingsNotesScenarioNormal,
      MockNotesScenario.draftWaiting => strings.settingsNotesScenarioDraft,
      MockNotesScenario.savingFails => strings.settingsNotesScenarioSaving,
    };

String _meetingsScenarioLabel(
  AppStrings strings,
  MockMeetingsScenario scenario,
) => switch (scenario) {
  MockMeetingsScenario.normal => strings.settingsMeetingsScenarioNormal,
  MockMeetingsScenario.loadingFails =>
    strings.settingsMeetingsScenarioLoading,
  MockMeetingsScenario.transcriptionUnavailable =>
    strings.settingsMeetingsScenarioNoTranscriber,
  MockMeetingsScenario.nothingSpoken =>
    strings.settingsMeetingsScenarioSilent,
  MockMeetingsScenario.outOfAllowance =>
    strings.settingsMeetingsScenarioAllowance,
  MockMeetingsScenario.nothingToDraft =>
    strings.settingsMeetingsScenarioNothing,
  MockMeetingsScenario.uploadFails => strings.settingsMeetingsScenarioUpload,
  MockMeetingsScenario.outOfSpace => strings.settingsMeetingsScenarioNoSpace,
  // Release 2 Phase N.
  MockMeetingsScenario.liveUnavailable =>
    strings.settingsMeetingsScenarioLiveOff,
  MockMeetingsScenario.liveOutOfAllowance =>
    strings.settingsMeetingsScenarioLiveLimit,
};

/// Offers Module C's eight, keeping the seeded meetings while switching —
/// see `MockMeetingsScenarioController.select`.
Future<void> _pickMeetingsScenario(BuildContext context, WidgetRef ref) async {
  final strings = context.strings;
  final chosen = await AppBottomSheet.show<MockMeetingsScenario>(
    context,
    title: strings.settingsMeetingsScenario,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final scenario in MockMeetingsScenario.values)
            SettingsRow(
              title: _meetingsScenarioLabel(strings, scenario),
              onTap: () => Navigator.of(context).pop(scenario),
            ),
        ],
      ),
    ),
  );

  if (chosen == null) return;
  ref.read(mockMeetingsScenarioProvider.notifier).select(chosen);
}

String _accountScenarioLabel(
  AppStrings strings,
  MockAccountScenario scenario,
) => switch (scenario) {
  MockAccountScenario.normal => strings.settingsAccountScenarioNormal,
  MockAccountScenario.exportNeverFinishes =>
    strings.settingsAccountScenarioSlow,
  MockAccountScenario.exportFails => strings.settingsAccountScenarioFails,
  MockAccountScenario.deletionStarted =>
    strings.settingsAccountScenarioPurging,
};

/// Offers the four states of the two rights that take or destroy
/// everything. The mock keeps whatever has been asked for while
/// switching, like the other two pickers.
Future<void> _pickAccountScenario(BuildContext context, WidgetRef ref) async {
  final strings = context.strings;
  final chosen = await AppBottomSheet.show<MockAccountScenario>(
    context,
    title: strings.settingsAccountScenario,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final scenario in MockAccountScenario.values)
            SettingsRow(
              title: _accountScenarioLabel(strings, scenario),
              onTap: () => Navigator.of(context).pop(scenario),
            ),
        ],
      ),
    ),
  );

  if (chosen == null) return;
  ref.read(mockAccountScenarioProvider.notifier).select(chosen);
}

String _noticesScenarioLabel(
  AppStrings strings,
  MockNotificationScenario scenario,
) => switch (scenario) {
  MockNotificationScenario.normal => strings.settingsNoticesScenarioNormal,
  MockNotificationScenario.emptyInbox => strings.settingsNoticesScenarioEmpty,
  MockNotificationScenario.savingFails =>
    strings.settingsNoticesScenarioSaving,
};

/// Offers the three, keeping the inbox while switching between them —
/// see `MockNotificationScenarioController.select`.
Future<void> _pickNoticesScenario(BuildContext context, WidgetRef ref) async {
  final strings = context.strings;
  final chosen = await AppBottomSheet.show<MockNotificationScenario>(
    context,
    title: strings.settingsNoticesScenario,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final scenario in MockNotificationScenario.values)
            SettingsRow(
              title: _noticesScenarioLabel(strings, scenario),
              onTap: () => Navigator.of(context).pop(scenario),
            ),
        ],
      ),
    ),
  );

  if (chosen == null) return;
  ref.read(mockNotificationScenarioProvider.notifier).select(chosen);
}

/// Offers the four, keeping the notebook while switching between them —
/// see `MockNotesScenarioController.select`.
Future<void> _pickNotesScenario(BuildContext context, WidgetRef ref) async {
  final strings = context.strings;
  final chosen = await AppBottomSheet.show<MockNotesScenario>(
    context,
    title: strings.settingsNotesScenario,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final scenario in MockNotesScenario.values)
            SettingsRow(
              title: _notesScenarioLabel(strings, scenario),
              onTap: () => Navigator.of(context).pop(scenario),
            ),
        ],
      ),
    ),
  );

  if (chosen == null) return;
  ref.read(mockNotesScenarioProvider.notifier).select(chosen);
}
