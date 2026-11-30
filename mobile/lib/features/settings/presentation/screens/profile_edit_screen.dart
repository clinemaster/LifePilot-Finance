import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../onboarding/domain/country.dart';
import '../../../onboarding/domain/profile_validator.dart';
import '../../../onboarding/presentation/providers/auth_providers.dart';
import '../../../onboarding/presentation/providers/onboarding_providers.dart';
import '../widgets/settings_widgets.dart';

/// The details the user gave at setup, changeable afterwards.
///
/// ## Email is shown and not edited
///
/// It comes from the identity provider, and changing it here would
/// either be a lie or an account migration. It is displayed because
/// people check which account they are signed in to far more often than
/// they change anything on this screen.
class ProfileEditScreen extends ConsumerStatefulWidget {
  const ProfileEditScreen({super.key});

  @override
  ConsumerState<ProfileEditScreen> createState() => _ProfileEditScreenState();
}

class _ProfileEditScreenState extends ConsumerState<ProfileEditScreen> {
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late Country _country;

  bool _showErrors = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final profile = ref.read(onboardingControllerProvider).draft;

    _name = TextEditingController(text: profile?.name ?? '');
    _phone = TextEditingController(text: profile?.phone ?? '');
    _country = profile?.country ?? Country.initial;
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final strings = context.strings;
    final nameError = ProfileValidator.name(strings, _name.text);
    final phoneError = ProfileValidator.phone(strings, _phone.text);

    if (nameError != null || phoneError != null) {
      setState(() => _showErrors = true);
      return;
    }

    setState(() => _isSaving = true);

    final controller = ref.read(onboardingControllerProvider.notifier);
    controller
      ..updateName(_name.text.trim())
      ..updatePhone(_phone.text.trim())
      ..updateCountry(_country);

    if (!mounted) return;
    AppSnackbar.success(context, context.strings.profileUpdated);
    leaveSettings(context);
  }

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;
    final profile = ref.watch(onboardingControllerProvider).draft;
    final config = ref.watch(authConfigProvider);

    final nameError = _showErrors
        ? ProfileValidator.name(strings, _name.text)
        : null;
    final phoneError = _showErrors
        ? ProfileValidator.phone(strings, _phone.text)
        : null;

    return Scaffold(
      appBar: AppTopBar(
        title: strings.profileTitle,
        showBack: true,
        onBack: () => leaveSettings(context),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.screenH,
                  AppSpacing.lg,
                  AppSpacing.screenH,
                  AppSpacing.xxl,
                ),
                children: [
                  Center(
                    child: Column(
                      children: [
                        AppAvatar(
                          label: _name.text.trim().isEmpty
                              ? (profile?.name ?? '?')
                              : _name.text,
                          size: 88,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          strings.profileInitialsNote,
                          style: AppTypography.caption.copyWith(
                            color: finance.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),

                  PlaceholderNote(message: strings.profilePhotoNote),
                  const SizedBox(height: AppSpacing.xl),

                  AppTextField(
                    label: strings.profileName,
                    controller: _name,
                    hint: strings.profileNameHint,
                    error: nameError,
                    isRequired: true,
                    helper: strings.profileNameHelper,
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: AppSpacing.xl),

                  AppTextField(
                    label: strings.profilePhone,
                    controller: _phone,
                    hint: '${_country.dialCode} 712 345 678',
                    error: phoneError,
                    keyboardType: TextInputType.phone,
                    helper: strings.profilePhoneHelper,
                    onChanged: (_) {
                      if (_showErrors) setState(() {});
                    },
                  ),
                  const SizedBox(height: AppSpacing.xl),

                  AppDropdown<Country>(
                    label: strings.prefCountry,
                    items: Country.supported,
                    value: _country,
                    itemLabel: (country) => country.name,
                    onChanged: (country) {
                      if (country == null) return;
                      setState(() => _country = country);
                    },
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    strings.profileCountryNote,
                    style: AppTypography.caption.copyWith(
                      color: finance.textTertiary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xl),

                  AppCard(
                    // The badge sits under the address rather than beside
                    // it. "Akaunti ya majaribio" is half again the width
                    // of "Demo account", and a Row holding both
                    // overflowed by 39px on a 320px phone; nothing now
                    // competes for the same horizontal space, in either
                    // language. The fix is the layout's, not the
                    // translation's - see LOCALIZATION.md §7.
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          AppIcons.profile,
                          size: AppIconSize.md,
                          color: finance.textSecondary,
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                // The same word as onboarding's, and the
                                // same key: two keys for one label is two
                                // places to translate it and one of them
                                // eventually drifts.
                                context.strings.onbEmail,
                                style: AppTypography.caption.copyWith(
                                  color: finance.textSecondary,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.xxs),
                              Text(
                                profile?.email ?? '—',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.bodyMedium.copyWith(
                                  color: finance.textPrimary,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              // Says where the address came from, and
                              // does not claim Google on a build that
                              // never asked it.
                              AppBadge(
                                label: config.isMock
                                    ? context.strings.profileBadgeDemo
                                    : context.strings.profileBadgeGoogle,
                                tone: BadgeTone.neutral,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenH,
                AppSpacing.md,
                AppSpacing.screenH,
                AppSpacing.lg,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: AppButton.outlined(
                      label: strings.actionCancel,
                      onPressed: () => leaveSettings(context),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: AppButton.primary(
                      label: strings.actionSave,
                      isLoading: _isSaving,
                      onPressed: _isSaving ? null : _save,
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
}
