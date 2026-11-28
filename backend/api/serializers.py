"""The JSON contract.

## Integer minor units, never floats

Architecture Rule 2: amounts cross every boundary as integers, in the
currency's own minor units — `amount_minor`, never `amount`. JSON numbers
are IEEE-754 doubles in most parsers, so a decimal amount would arrive
already rounded, and a ledger that rounds on the wire is a ledger that
disagrees with itself. TZS has no subunit, so 12500 is TSh 12,500; USD has
two, so 12500 is $125.00. The currency is what makes the integer readable,
which is why it is never optional in a response.

## Signed on the way out, a magnitude on the way in

A stored amount is signed: negative is money out. That is what a response
carries, because the client colours and prefixes from the sign and should
not have to pair two fields to know which way round a figure goes.

A request is the other way round. The form collects a magnitude and a type,
and the server applies the sign — one line, in one place, that cannot be
got wrong by a client sending a negative income. A request that does send a
signed amount is not rejected for it: the magnitude is taken and `type`
decides, so echoing a response straight back into a PATCH does the
expected thing rather than flipping the sign.
"""

from __future__ import annotations

from rest_framework import serializers

from lifepilot import categories, currencies, services


class TransactionSerializer(serializers.Serializer):
    """One stored transaction, on the way out."""

    id = serializers.IntegerField(read_only=True)
    type = serializers.CharField(read_only=True)
    amount_minor = serializers.IntegerField(read_only=True)
    currency = serializers.CharField(read_only=True)
    currency_digits = serializers.IntegerField(read_only=True)
    category = serializers.CharField(read_only=True)
    category_label = serializers.CharField(read_only=True)
    description = serializers.CharField(read_only=True)
    notes = serializers.CharField(read_only=True)
    account = serializers.CharField(read_only=True)
    date = serializers.CharField(read_only=True)
    created_at = serializers.CharField(read_only=True)
    updated_at = serializers.CharField(read_only=True)

    @staticmethod
    def represent(tx) -> dict:
        """A stored record as the client sees it.

        Hand-written rather than generated from a model, because there is
        no Django model — and because the three derived fields (`type`,
        `currency_digits`, `category_label`) are exactly the things a
        client would otherwise have to re-derive, each one an opportunity
        to derive it differently.
        """
        kind = services.kind_of(tx)
        currency = currencies.get(tx.currency)

        return {
            "id": tx.id,
            "type": kind,
            "amount_minor": tx.amount_cents,
            "currency": currency.code,
            # Sent so a client can format an amount it has never seen a
            # currency for, rather than guessing two decimal places.
            "currency_digits": currency.decimal_digits,
            "category": tx.category,
            "category_label": categories.label_for(tx.category, kind),
            "description": tx.description,
            "notes": tx.notes,
            "account": tx.account,
            "date": tx.date.isoformat(),
            # Falls back to the transaction date for rows written before
            # the timestamp columns existed, so a client can always sort
            # and display something true rather than an empty string.
            "created_at": tx.created_at or tx.date.isoformat(),
            "updated_at": tx.updated_at or tx.created_at or tx.date.isoformat(),
        }


class TransactionWriteSerializer(serializers.Serializer):
    """What a client may send when creating a transaction."""

    type = serializers.ChoiceField(choices=[categories.INCOME, categories.EXPENSE])
    amount_minor = serializers.IntegerField()
    date = serializers.DateField()
    category = serializers.CharField(max_length=64)
    currency = serializers.CharField(max_length=3, required=False, allow_blank=True)
    description = serializers.CharField(
        max_length=500, required=False, allow_blank=True, default=""
    )
    notes = serializers.CharField(
        max_length=2000, required=False, allow_blank=True, default=""
    )
    account = serializers.CharField(max_length=100, required=False, allow_blank=True)

    #: Makes a retried save idempotent. The app sends one per save attempt,
    #: so a request that times out and is retried returns the record the
    #: first attempt created instead of recording the same coffee twice.
    idempotency_key = serializers.CharField(
        max_length=128, required=False, allow_blank=True
    )

    def validate_amount_minor(self, value: int) -> int:
        # The sign comes from `type`, so a signed amount here is taken as
        # the magnitude it describes rather than refused.
        magnitude = abs(value)
        if magnitude == 0:
            raise serializers.ValidationError("Amount must be greater than zero.")
        return magnitude

    def validate_currency(self, value: str) -> str:
        if not value:
            return ""
        if not currencies.is_supported(value):
            raise serializers.ValidationError(f"Unsupported currency: {value}.")
        return currencies.normalize(value)

    def validate(self, attrs: dict) -> dict:
        # Cross-field, because a category is only valid relative to a side
        # of the ledger: "salary" is not an expense, and "other" is both.
        kind = attrs["type"]
        if not categories.is_valid(attrs.get("category"), kind):
            raise serializers.ValidationError(
                {"category": [f"{attrs.get('category')} is not a {kind} category."]}
            )
        return attrs


class TransactionPatchSerializer(TransactionWriteSerializer):
    """A partial edit: every field optional, nothing assumed.

    `type` and `category` interact — changing one can invalidate the other
    — so the combined check happens in `services.replace_transaction`,
    which has the stored row to compare against. Validating it here would
    mean reading the database from a serializer.
    """

    type = serializers.ChoiceField(
        choices=[categories.INCOME, categories.EXPENSE], required=False
    )
    amount_minor = serializers.IntegerField(required=False)
    date = serializers.DateField(required=False)
    category = serializers.CharField(max_length=64, required=False)
    description = serializers.CharField(
        max_length=500, required=False, allow_blank=True
    )
    notes = serializers.CharField(max_length=2000, required=False, allow_blank=True)

    def validate(self, attrs: dict) -> dict:
        return attrs


class CategorySerializer(serializers.Serializer):
    id = serializers.CharField()
    label = serializers.CharField()
    type = serializers.CharField()

    @staticmethod
    def represent(category) -> dict:
        return {"id": category.id, "label": category.label, "type": category.kind}
