import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/l10n/app_language.dart';
import '../providers/onboarding_providers.dart';
import '../widgets/onboarding_scaffold.dart';

/// Step 2 — where the user is and what they want to see.
///
/// Every field here already holds a sensible answer, so a user who agrees
/// with all three can continue without touching anything. That is deliberate:
/// the screen exists to let people disagree, not to make them choose.
class PreferencesSetupScreen extends ConsumerWidget {
  const PreferencesSetupScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final draft = ref.watch(onboardingControllerProvider).draft;
    if (draft == null) return const SizedBox.shrink();

    final controller = ref.read(onboardingControllerProvider.notifier);
    final finance = context.finance;

    return OnboardingScaffold(
      step: 2,
      totalSteps: 3,
      title: strings.onbPreferencesTitle,
      subtitle: strings.onbPreferencesSubtitle,
      onBack: () => context.go(Routes.onboardingProfile),
      footer: AppButton.primary(
        label: strings.actionContinue,
        onPressed: () => context.go(Routes.onboardingComplete),
      ),
      children: [
        // Searchable since Release 2 Phase L: §2 took the table from
        // five countries to 184, and a dropdown of 184 is not a picker.
        CountryField(
          label: strings.prefCountry,
          value: draft.country,
          onChanged: (country) {
            if (country != null) controller.updateCountry(country);
          },
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          strings.onbCountryNote,
          style: AppTypography.caption.copyWith(color: finance.textTertiary),
        ),
        const SizedBox(height: AppSpacing.xl),

        CurrencyField(
          value: draft.currency,
          onChanged: (currency) {
            if (currency != null) controller.updateCurrency(currency);
          },
        ),
        const SizedBox(height: AppSpacing.xl),

        AppDropdown<AppLanguage>(
          label: strings.prefLanguage,
          items: AppLanguage.values,
          value: draft.language,
          itemLabel: (language) => language.label,
          onChanged: (language) {
            if (language != null) controller.updateLanguage(language);
          },
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          strings.onbLanguageNote,
          style: AppTypography.caption.copyWith(color: finance.textTertiary),
        ),
      ],
    );
  }
}
