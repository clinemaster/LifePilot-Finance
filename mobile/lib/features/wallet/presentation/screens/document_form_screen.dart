import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/locale_providers.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/time/clock.dart';
import '../../domain/document.dart';
import '../../domain/document_kind_labels.dart';
import '../../domain/education_levels.dart';
import '../../domain/wallet_repository.dart';
import '../providers/wallet_providers.dart';

/// Filing a document, or correcting one.
///
/// ## One form for both, and why the number behaves oddly
///
/// On a new document the number field starts empty and whatever is typed is
/// what gets stored. On an edit it starts empty **too**, because the stored
/// number is encrypted and this screen was given a mask — and a field
/// pre-filled with `••••7781` would save those bullets as somebody's NIDA
/// number the first time they corrected a typo in the title.
///
/// So an untouched field means "leave what is stored alone", and the only
/// way to remove a number is the button that says so. `DocumentDraft`
/// carries that distinction as `null` versus `''`.
///
/// ## Almost nothing is validated here
///
/// A blank name is caught, because sending one teaches nobody anything. The
/// kind, the order of the dates and the reminder ceiling are the server's
/// rules, refused with a sentence already written in the reader's language —
/// a second copy here would be a second set of rules to keep in step, and
/// one of them would eventually be wrong.
class DocumentFormScreen extends ConsumerStatefulWidget {
  const DocumentFormScreen({super.key, this.documentId});

  /// Null for a new document.
  final String? documentId;

  bool get isEditing => documentId != null;

  @override
  ConsumerState<DocumentFormScreen> createState() => _DocumentFormScreenState();
}

class _DocumentFormScreenState extends ConsumerState<DocumentFormScreen> {
  /// Thirty days, matching `expiry.DEFAULT_REMIND_DAYS`.
  static const int _defaultRemindDays = 30;

  /// The windows worth offering, all inside the server's two-year ceiling.
  ///
  /// A week for something renewed at a counter, a year for a passport —
  /// which is the case the per-document window exists for.
  static const List<int> _remindOptions = [7, 14, 30, 60, 90, 180, 365];

  final _title = TextEditingController();
  final _number = TextEditingController();
  final _authority = TextEditingController();
  final _notes = TextEditingController();

  /// **Initialised to the kind that is actually saved**, so the picker
  /// cannot show one thing and file another.
  ///
  /// It was nullable, and the two halves disagreed about what null meant:
  /// the dropdown displayed `ids.first` — *National ID (NIDA)*, since the
  /// list is ordered by how often a wallet holds one — and `_save` sent
  /// `_kind ?? other`. So a document filed without touching the picker
  /// was shown as a national ID and stored as *Other document*. Found by
  /// filling the form against a real server and reading back what it
  /// stored.
  ///
  /// `other` is the right default rather than the first entry, and the
  /// server says why: *somebody photographing a letter from their
  /// employer should not have to classify it before the scan is safe, and
  /// a kind is one tap to correct afterwards* (`kinds.DEFAULT`).
  String _kind = DocumentKindLabels.other;

  /// Empty means *not stated*, which is what almost every document is.
  String _level = EducationLevels.unset;
  DateTime? _issuedOn;
  DateTime? _expiresOn;
  int? _remindDaysBefore;

  bool _clearNumber = false;
  bool _isSaving = false;
  bool _filled = false;
  String? _titleError;

  @override
  void dispose() {
    _title.dispose();
    _number.dispose();
    _authority.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final kinds = ref.watch(documentKindsProvider);

    // An edit needs the document before the fields mean anything.
    final existing = widget.isEditing
        ? ref.watch(documentByIdProvider(widget.documentId!))
        : const AsyncValue<Document?>.data(null);

    if (existing case AsyncData(value: final document?) when !_filled) {
      _fill(document);
    }

    return Scaffold(
      appBar: AppTopBar(
        title: widget.isEditing ? strings.walletEdit : strings.walletAdd,
        showBack: true,
      ),
      body: SafeArea(
        child: switch (existing) {
          AsyncError(:final error) => ErrorState(
            message: apiMessage(strings, error),
            onRetry: () =>
                ref.invalidate(documentByIdProvider(widget.documentId!)),
          ),
          AsyncLoading() when widget.isEditing => const LoadingState(),
          _ => _form(context, switch (kinds) {
            AsyncData(:final value) => value,
            _ => const <DocumentKind>[],
          }),
        },
      ),
    );
  }

  Widget _form(BuildContext context, List<DocumentKind> kinds) {
    final finance = context.finance;
    final strings = context.strings;
    final dates = ref.watch(dateLabelsProvider);
    final today = ref.watch(clockProvider)();

    // The kinds come from the server. Until they arrive the picker offers
    // the one kind every version of this product has, so the form stays
    // usable rather than empty.
    final ids = kinds.isEmpty
        ? const [DocumentKindLabels.other]
        : [for (final kind in kinds) kind.id];

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenH,
        AppSpacing.md,
        AppSpacing.screenH,
        AppSpacing.xxxl,
      ),
      children: [
        AppDropdown<String>(
          label: strings.walletKindLabel,
          items: ids,
          value: ids.contains(_kind) ? _kind : DocumentKindLabels.other,
          itemLabel: (id) => DocumentKindLabels.of(strings, id),
          onChanged: (id) =>
              setState(() => _kind = id ?? DocumentKindLabels.other),
        ),
        const SizedBox(height: AppSpacing.lg),

        AppTextField(
          label: strings.walletTitleLabel,
          hint: strings.walletTitleHint,
          controller: _title,
          error: _titleError,
          isRequired: true,
        ),
        const SizedBox(height: AppSpacing.lg),

        AppTextField(
          label: strings.walletNumberLabel,
          controller: _number,
          hint: widget.isEditing ? strings.walletNumberKeep : null,
          helper: strings.walletNumberHelper,
          enabled: !_clearNumber,
        ),
        if (widget.isEditing) ...[
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: _clearNumber
                ? Text(
                    strings.walletNumberWillClear,
                    style: AppTypography.caption.copyWith(
                      color: finance.warningText,
                    ),
                  )
                : AppButton.text(
                    label: strings.walletNumberClear,
                    onPressed: () => setState(() => _clearNumber = true),
                  ),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),

        AppTextField(
          label: strings.walletAuthorityLabel,
          controller: _authority,
        ),
        const SizedBox(height: AppSpacing.lg),

        // **Below the name and the number**, with the other optional
        // descriptions, rather than second in the form. It was second
        // when it was written and that put a field most documents never
        // use above the one field that is required, pushing `Name it`
        // down for everybody filing a passport.
        //
        // Offered on every kind rather than only on a certificate, which
        // is `issuing_authority`'s arrangement — the field directly above
        // — and for the same reason: a level is as plausible on a
        // professional certificate as on an academic one, and a form that
        // hid the field until the kind was right would make the owner
        // guess which kinds count.
        //
        // `Not stated` is the first entry and the default, so nothing is
        // claimed by inattention — and it is not a level, which is why
        // `EducationLevels.ids` does not contain it.
        AppDropdown<String>(
          label: strings.walletEducationLevel,
          items: const [EducationLevels.unset, ...EducationLevels.ids],
          value: _level,
          itemLabel: (id) => id.isEmpty
              ? strings.walletEducationLevelNone
              : EducationLevels.of(strings, id),
          onChanged: (id) =>
              setState(() => _level = id ?? EducationLevels.unset),
        ),
        const SizedBox(height: AppSpacing.lg),

        DateField(
          label: strings.walletIssuedLabel,
          value: _issuedOn == null ? null : dates.full(_issuedOn!),
          // Nothing was issued in the future, and sixty years back covers a
          // birth certificate.
          firstDate: DateTime(today.year - 60),
          lastDate: today,
          onChanged: (date) => setState(() => _issuedOn = date),
        ),
        const SizedBox(height: AppSpacing.lg),

        DateField(
          label: strings.walletExpiresLabel,
          value: _expiresOn == null ? null : dates.full(_expiresOn!),
          // Both directions are open: an expiry is in the future on a
          // document being filed and in the past on one about to be
          // renewed, and the second is the case this module exists for.
          firstDate: DateTime(today.year - 20),
          lastDate: DateTime(today.year + 20),
          onChanged: (date) => setState(() => _expiresOn = date),
        ),

        if (_expiresOn != null) ...[
          const SizedBox(height: AppSpacing.lg),
          AppDropdown<int>(
            label: strings.walletRemindLabel,
            items: _remindOptions,
            value: _remindOptions.contains(_remindDaysBefore)
                ? _remindDaysBefore
                : _defaultRemindDays,
            itemLabel: strings.walletRemindDays,
            onChanged: (days) => setState(() => _remindDaysBefore = days),
          ),
        ],

        const SizedBox(height: AppSpacing.lg),
        AppTextField(
          label: strings.walletNotesLabel,
          controller: _notes,
          maxLines: 3,
        ),

        const SizedBox(height: AppSpacing.sectionGap),
        AppButton.primary(
          label: strings.walletSave,
          isLoading: _isSaving,
          onPressed: _isSaving ? null : _save,
        ),
      ],
    );
  }

  void _fill(Document document) {
    _filled = true;
    _title.text = document.title;
    _authority.text = document.issuingAuthority;
    _notes.text = document.notes;
    _kind = document.kind;
    _level = document.educationLevel;
    _issuedOn = document.issuedOn;
    _expiresOn = document.expiresOn;
    _remindDaysBefore = document.remindDaysBefore;
    // The number is deliberately **not** filled. See the class docstring.
  }

  Future<void> _save() async {
    final strings = context.strings;
    final typed = _number.text.trim();

    final draft = DocumentDraft(
      kind: _kind,
      educationLevel: _level,
      title: _title.text,
      // Three intentions, two of which look alike in a text field: typed
      // means "store this", the clear button means "remove what is
      // stored", and an untouched field on an edit means "leave it alone".
      documentNumber: _clearNumber
          ? ''
          : typed.isNotEmpty
          ? typed
          : widget.isEditing
          ? null
          : '',
      issuingAuthority: _authority.text,
      issuedOn: _issuedOn,
      expiresOn: _expiresOn,
      remindDaysBefore: _expiresOn == null ? null : _remindDaysBefore,
      notes: _notes.text,
    );

    if (!draft.hasTitle) {
      setState(() => _titleError = strings.walletTitleRequired);
      return;
    }

    setState(() {
      _titleError = null;
      _isSaving = true;
    });

    try {
      final actions = ref.read(walletActionsProvider);
      final saved = widget.isEditing
          ? await actions.update(widget.documentId!, draft)
          : await actions.create(draft);

      if (!mounted) return;
      AppSnackbar.success(context, strings.walletSaved);

      if (widget.isEditing) {
        context.pop();
        return;
      }

      // The detail screen *replaces* the form rather than sitting on top
      // of it, so Back from there lands on the list rather than on a form
      // for a document that now exists.
      //
      // It is also where the scan is added from, and the sheet is not
      // opened for them: a sheet pushed from here would be pushed from a
      // context that is being disposed, which is the kind of thing that
      // works until it does not. The detail screen invites the scan
      // instead — see `_Files`, which leads with the button when a
      // document has none.
      context.pushReplacement(Routes.documentDetail(saved.id));
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      AppSnackbar.error(context, apiMessageIn(context, error));
    }
  }
}
