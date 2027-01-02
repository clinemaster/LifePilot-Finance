import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/app_language.dart';
import '../../../../core/geo/country.dart';
import '../../../onboarding/presentation/providers/onboarding_providers.dart';
import '../../domain/app_timezone.dart';
import '../providers/settings_providers.dart';
import '../widgets/settings_widgets.dart';
import '../../../voice/domain/voice_language.dart';
import '../../../voice/presentation/providers/voice_providers.dart';

/// Language, money, place and appearance.
///
/// Four settings that between them decide how every figure and date in
/// the app reads. They sit on one screen because a user changing one of
/// them — moving country, say — usually wants to change the next.
class PreferencesScreen extends ConsumerWidget {
  const PreferencesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final strings = context.strings;
    final profile = ref.watch(onboardingControllerProvider).draft;
    final onboarding = ref.read(onboardingControllerProvider.notifier);
    final timezone = ref.watch(timezoneProvider);
    final themeMode = ref.watch(themeModeProvider);
    final trustedSave = ref.watch(trustedVoiceSaveProvider);
    final voiceLanguage = ref.watch(preferredVoiceLanguageProvider);

    return Scaffold(
      appBar: AppTopBar(
        title: strings.settingsPreferences,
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
            AppDropdown<AppLanguage>(
              label: strings.prefLanguage,
              items: AppLanguage.values,
              value: profile?.language ?? AppLanguage.initial,
              // Each language named in itself, which is how a speaker
              // finds their own in a list they cannot otherwise read.
              itemLabel: (language) => language.label,
              onChanged: (language) {
                if (language == null) return;
                onboarding.updateLanguage(language);
              },
            ),
            const SizedBox(height: AppSpacing.sm),
            // No longer a placeholder: the choice takes effect on the
            // next frame, so what this says is simply what happens.
            Text(
              strings.prefLanguageNote,
              style: AppTypography.caption.copyWith(
                color: finance.textTertiary,
              ),
            ),
            const SizedBox(height: AppSpacing.xl),

            CountryField(
              label: strings.prefCountry,
              value: profile?.country ?? Country.initial,
              onChanged: (country) {
                if (country == null) return;
                onboarding.updateCountry(country);
              },
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              strings.prefCountryNote,
              style: AppTypography.caption.copyWith(
                color: finance.textTertiary,
              ),
            ),
            const SizedBox(height: AppSpacing.xl),

            // Searchable since Release 2 Phase L. This was the last
            // `AppDropdown<Currency>` in the app, and at 155 currencies it
            // was the worst of them: the preferred currency is the one
            // setting every form inherits.
            CurrencyField(
              label: strings.currencyLabel,
              value: profile?.currency ?? Currency.tzs,
              onChanged: (currency) {
                if (currency == null) return;
                onboarding.updateCurrency(currency);
              },
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              strings.prefCurrencyNote,
              style: AppTypography.caption.copyWith(
                color: finance.textTertiary,
              ),
            ),
            const SizedBox(height: AppSpacing.xl),

            AppDropdown<AppTimezone>(
              label: strings.prefTimezone,
              items: AppTimezone.supported,
              value: timezone,
              itemLabel: (zone) => zone.label,
              onChanged: (zone) {
                if (zone == null) return;
                ref.read(timezoneProvider.notifier).select(zone);
              },
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              strings.prefTimezoneNote,
              style: AppTypography.caption.copyWith(
                color: finance.textTertiary,
              ),
            ),
            const SizedBox(height: AppSpacing.xl),

            AppDropdown<ThemeMode>(
              label: strings.settingsAppearance,
              items: ThemeMode.values,
              value: themeMode,
              itemLabel: (mode) => switch (mode) {
                ThemeMode.system => strings.themeSystem,
                ThemeMode.light => strings.themeLight,
                ThemeMode.dark => strings.themeDark,
              },
              onChanged: (mode) {
                if (mode == null) return;
                ref.read(themeModeProvider.notifier).set(mode);
              },
            ),
            const SizedBox(height: AppSpacing.xl),

            // Phase 2 of the shared speech engine, §4's *application-level
            // preferred voice language*. A preference and not a review
            // control: it is a fact about the person using the app, and
            // the per-session override in the dictation sheet starts from
            // it rather than replacing it — so correcting one misheard
            // sentence does not quietly re-aim every future dictation.
            AppDropdown<VoiceLanguage>(
              label: strings.dictatePreferredLanguage,
              items: VoiceLanguage.values,
              value: voiceLanguage,
              itemLabel: (one) => one.label(strings),
              onChanged: (one) {
                if (one == null) return;
                ref.read(preferredVoiceLanguageProvider.notifier).choose(one);
              },
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              strings.dictatePreferredLanguageNote,
              style: AppTypography.caption.copyWith(
                color: finance.textTertiary,
              ),
            ),
            const SizedBox(height: AppSpacing.xl),

            // Release 2 Phase G. A preference rather than a review
            // control, because it is not a stand-in for anything: it
            // changes what the app does with somebody's money, which is
            // why it is off until they come here and say otherwise.
            SettingsRow(
              title: strings.settingsTrustedSave,
              subtitle: strings.settingsTrustedSaveHelp,
              icon: AppIcons.voice,
              trailing: AppSwitch(
                value: trustedSave,
                onChanged: (on) =>
                    ref.read(trustedVoiceSaveProvider.notifier).set(on),
              ),
              // The whole row toggles it, like every other switch row in
              // this tree. Without it the control is a 40-point target on
              // a screen whose other rows are the full width.
              onTap: () =>
                  ref.read(trustedVoiceSaveProvider.notifier).set(!trustedSave),
            ),
          ],
        ),
      ),
    );
  }
}
