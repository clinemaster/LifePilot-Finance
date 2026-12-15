import 'transaction.dart';

/// A transaction that is not finished yet.
///
/// Every field is optional, which is the point: a draft comes from
/// somewhere that may not know all of them — voice today, a shared
/// receipt or an SMS later — and the form fills in the rest. A
/// [Transaction] is a record of something that happened; this is what is
/// known so far.
class TransactionDraft {
  const TransactionDraft({
    this.type,
    this.magnitudeMinorUnits,
    this.categoryId,
    this.categoryLabel,
    this.date,
    this.description = '',
    this.notes = '',
    this.merchant = '',
    this.paymentMethodId,
    this.paymentMethodLabel,
  });

  /// Which side of the ledger, when that is known.
  final TransactionType? type;

  /// Always a positive magnitude. The type carries the sign, exactly as
  /// it does on the form — a draft never holds a signed amount, so there
  /// is no second place for the sign convention to be got wrong.
  final int? magnitudeMinorUnits;

  final String? categoryId;
  final String? categoryLabel;
  final DateTime? date;
  final String description;

  /// Release 2 Phase G's three. None of them can make a draft incomplete:
  /// a transaction is a type, an amount and a category, and these are
  /// things a sentence may or may not have mentioned.
  final String notes;
  final String merchant;
  final String? paymentMethodId;
  final String? paymentMethodLabel;

  bool get hasAmount => magnitudeMinorUnits != null;

  bool get hasCategory => (categoryId ?? '').isNotEmpty;

  /// Whether this could be saved without anyone filling anything in.
  bool get isComplete => type != null && hasAmount && hasCategory;

  TransactionDraft copyWith({
    TransactionType? type,
    int? magnitudeMinorUnits,
    bool clearAmount = false,
    String? categoryId,
    String? categoryLabel,
    bool clearCategory = false,
    DateTime? date,
    String? description,
    String? notes,
    String? merchant,
    String? paymentMethodId,
    bool clearPaymentMethod = false,
  }) => TransactionDraft(
    type: type ?? this.type,
    magnitudeMinorUnits: clearAmount
        ? null
        : (magnitudeMinorUnits ?? this.magnitudeMinorUnits),
    categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
    categoryLabel: clearCategory ? null : (categoryLabel ?? this.categoryLabel),
    date: date ?? this.date,
    description: description ?? this.description,
    notes: notes ?? this.notes,
    merchant: merchant ?? this.merchant,
    paymentMethodId: clearPaymentMethod
        ? null
        : (paymentMethodId ?? this.paymentMethodId),
    paymentMethodLabel: clearPaymentMethod ? null : paymentMethodLabel,
  );

  @override
  String toString() =>
      'TransactionDraft(${type?.name}, $magnitudeMinorUnits, $categoryId)';
}
