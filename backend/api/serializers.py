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
from rest_framework.exceptions import ErrorDetail

from lifepilot import categories, currencies, payments, positions, refusals, services, recurrence


class Refusing(serializers.Serializer):
    """A serializer whose refusals are written in the reader's language.

    DRF words its own field errors — a missing field, an unparseable
    date, a string past its limit — in English, at the moment they are
    raised. It does attach a `code` to each one, which is the hook this
    uses: a code survives a rewording upstream, and it is enough to look
    the sentence up in `lifepilot.refusals`.

    Three of them need more than the code, which is why they are
    reworded here rather than in `api.errors`:

    - `max_length` knows 500 and the `ErrorDetail` does not. The field
      does, and `self.fields[name]` is still in reach.
    - `invalid` means something different on a date field than on an
      integer one, and only the form knows which it was.
    - `invalid_choice` quotes the value it rejected. The *submitted
      data* has that value; the message has it only inside an English
      sentence, and picking it back out of prose is the kind of thing
      that works until someone rewords the prose.

    English is passed through untouched, so a client that has been
    parsing these sentences for a release sees exactly what it saw
    before.
    """

    #: The part each of DRF's codes needs, and the field attribute it
    #: comes from. A code absent here takes no part at all.
    PARTS = {
        "max_length": "max_length",
        "min_length": "min_length",
    }

    #: DRF's code for the refusal, and this project's name for it.
    CODES = {
        "max_length": "field.max_length",
        "min_length": "field.min_length",
        "invalid_choice": "field.invalid_choice",
    }

    #: What `invalid` means, by the kind of field that raised it. A field
    #: not listed gets the general wording.
    INVALID = {
        serializers.DateField: "field.invalid_date",
        serializers.IntegerField: "field.invalid_integer",
    }

    #: The code this form stamps on a message it has already written.
    #:
    #: It exists so `api.errors` can tell the difference. DRF rewraps a
    #: plain string as `ErrorDetail(code="invalid")` on its way out, so
    #: "already translated" cannot be signalled by the type — the error
    #: handler would see `invalid`, look it up, and replace a sentence
    #: that was right with one that was general.
    WORDED = "worded"

    @property
    def language(self) -> str:
        """The language this form was asked in, English if not told."""
        return self.context.get("language") or refusals.ENGLISH

    def refuse(self, code: str, /, **params) -> ErrorDetail:
        """One of this form's own refusals, worded and stamped.

        The stamp matters: DRF rewraps a plain string as
        `ErrorDetail(code="invalid")`, and `api.errors` would then look
        `invalid` up and replace a sentence that named the problem with
        one that does not.
        """
        return ErrorDetail(
            refusals.written(code, self.language, **params), code=self.WORDED
        )

    def run_validation(self, data=serializers.empty):
        tongue = self.language
        try:
            return super().run_validation(data)
        except serializers.ValidationError as error:
            if tongue == refusals.ENGLISH:
                raise
            raise serializers.ValidationError(
                self._worded(error.detail, tongue, data=data)
            ) from None

    def _code_for(self, detail: ErrorDetail, field) -> str | None:
        """This project's name for what DRF just refused."""
        if detail.code == "invalid":
            for kind, code in self.INVALID.items():
                if isinstance(field, kind):
                    return code
            return None
        return self.CODES.get(detail.code)

    def _worded(self, payload, tongue: str, *, data=None, field_name=None):
        """Rewrite the messages this form can word better than the edge."""
        if isinstance(payload, dict):
            return {
                key: self._worded(value, tongue, data=data, field_name=key)
                for key, value in payload.items()
            }
        if isinstance(payload, list):
            return [
                self._worded(item, tongue, data=data, field_name=field_name)
                for item in payload
            ]
        if not isinstance(payload, ErrorDetail):
            return payload

        field = self.fields.get(field_name) if field_name else None
        code = self._code_for(payload, field)
        if code is None:
            # Left as it came, for `api.errors` to translate by code.
            return payload

        parts = {}
        part = self.PARTS.get(payload.code)
        if part is not None:
            limit = getattr(field, part, None)
            if limit is None:
                return payload
            parts["limit"] = limit
        if payload.code == "invalid_choice":
            sent = data.get(field_name) if isinstance(data, dict) else None
            parts["input"] = sent

        return ErrorDetail(
            refusals.written(code, tongue, **parts), code=self.WORDED
        )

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
    merchant = serializers.CharField(read_only=True)
    payment_method = serializers.CharField(read_only=True, allow_null=True)
    payment_method_label = serializers.CharField(read_only=True, allow_null=True)
    account = serializers.CharField(read_only=True)
    date = serializers.CharField(read_only=True)
    created_at = serializers.CharField(read_only=True)
    updated_at = serializers.CharField(read_only=True)
    status = serializers.CharField(read_only=True)
    schedule_id = serializers.IntegerField(read_only=True, allow_null=True)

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
            # Release 2 Phase J. Null rather than zero for all three ids,
            # which is the arrangement `schedule_id` already has and for
            # its reason: the sentinel is the engine's business
            # (`models.UNPOSTED`), and a client reading `0` would have to
            # be told what zero means.
            "financial_account_id": tx.financial_account_id or None,
            "counterpart_kind": tx.counterpart_kind or None,
            "counterpart_id": tx.counterpart_id or None,
            "interest_minor": tx.interest_minor,
            "date": tx.date.isoformat(),
            # Falls back to the transaction date for rows written before
            # the timestamp columns existed, so a client can always sort
            # and display something true rather than an empty string.
            "created_at": tx.created_at or tx.date.isoformat(),
            "updated_at": tx.updated_at or tx.created_at or tx.date.isoformat(),
            # Release 2 Phase B/C, both additive. `status` says whether
            # this is a record of money that moved or a forecast somebody
            # has to confirm, and `schedule_id` is what makes the
            # directive's "identify recurring transactions separately
            # from manually entered transactions" an id rather than a
            # guess.
            #
            # Null rather than zero for a hand-entered row: the sentinel
            # is the engine's business (`models.MANUAL`, which is what
            # keeps the column NOT NULL with a default), and a client
            # reading `schedule_id: 0` would have to be told what zero
            # means.
            "status": tx.status,
            "schedule_id": tx.schedule_id or None,
            # Release 2 Phase G, additive. Null rather than "" for the
            # method, for `schedule_id`'s reason: the empty string is
            # the column's sentinel for *nobody was asked*, and a client
            # reading `payment_method: ""` would have to be told what
            # the empty string means. The merchant stays a string
            # because it is free text and "" is simply short.
            "merchant": tx.merchant,
            "payment_method": tx.payment_method or None,
            "payment_method_label": payments.label_for(tx.payment_method),
        }


class TransactionWriteSerializer(Refusing):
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
    merchant = serializers.CharField(
        max_length=services.MAX_MERCHANT,
        required=False,
        allow_blank=True,
        default="",
    )
    #: A choice rather than a string, so a method this app has no word
    #: for is refused by the form in the reader's own language rather
    #: than reaching the engine. `services._valid_payment_method` still
    #: checks it, because the CLI does not come through here.
    payment_method = serializers.ChoiceField(
        choices=sorted(payments.IDS),
        required=False,
        allow_blank=True,
        default="",
    )
    account = serializers.CharField(max_length=100, required=False, allow_blank=True)

    #: Makes a retried save idempotent. The app sends one per save attempt,
    #: so a request that times out and is retried returns the record the
    #: first attempt created instead of recording the same coffee twice.
    idempotency_key = serializers.CharField(
        max_length=128, required=False, allow_blank=True
    )

    # --- Release 2 Phase J: what this moved, and against what -----------
    #
    # All four optional, and that is the migration's promise kept at the
    # edge: a client written before this phase sends none of them and gets
    # exactly the behaviour it got before -- a transaction recorded, and
    # nothing posted to the books.
    #
    # `IntegerField`, never a string, for Rule 2's reason extended to an
    # id: `interest_minor` is money and the other two are keys, and a
    # client sending `"4"` would be a client this server taught to send
    # text where it means a number.
    financial_account_id = serializers.IntegerField(
        required=False, allow_null=True, min_value=0
    )
    counterpart_kind = serializers.ChoiceField(
        choices=sorted(positions.COUNTERPARTS),
        required=False,
        allow_blank=True,
        default="",
    )
    counterpart_id = serializers.IntegerField(
        required=False, allow_null=True, min_value=0
    )
    interest_minor = serializers.IntegerField(
        required=False, allow_null=True, min_value=0
    )

    def validate_amount_minor(self, value: int) -> int:
        # The sign comes from `type`, so a signed amount here is taken as
        # the magnitude it describes rather than refused.
        magnitude = abs(value)
        if magnitude == 0:
            raise serializers.ValidationError(
                self.refuse("transaction.amount.not_positive")
            )
        return magnitude

    def validate_currency(self, value: str) -> str:
        if not value:
            return ""
        if not currencies.is_supported(value):
            raise serializers.ValidationError(
                self.refuse("currency.unsupported", code=value)
            )
        return currencies.normalize(value)

    # There is deliberately no cross-field `validate` here any more.
    #
    # It used to check the category against the side of the ledger, which
    # was right until Release 2 Phase E2: an account may now have
    # categories of its own, and whether `custom:shule` is a real category
    # depends on **whose** ledger this is. A serializer cannot answer that
    # without reading the database, and the sibling below has said so since
    # it was written — *"validating it here would mean reading the database
    # from a serializer"*.
    #
    # So the one authority is `services._valid_category`, which has the
    # owner and therefore the list. It raises `InvalidTransaction` with the
    # same field and the same code, and `errors.FIELD_ERRORS` turns it into
    # the same field-keyed 400 in the same language — which is why removing
    # this changed no response except the one that was wrong.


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
    merchant = serializers.CharField(
        max_length=services.MAX_MERCHANT, required=False, allow_blank=True
    )
    payment_method = serializers.ChoiceField(
        choices=sorted(payments.IDS), required=False, allow_blank=True
    )

    def validate(self, attrs: dict) -> dict:
        return attrs


class RecurringWriteSerializer(Refusing):
    """What a client may send when setting up a repeating entry.

    Release 2 Phase C. The field-level checks here are the shapes a form
    can judge on its own -- a choice, a length, a date. Everything that
    needs the fields **together** is left to `recurrence.validate`, which
    is the one place that knows an interval belongs to a custom repeat and
    a weekday to a weekly one, and which the CLI reaches too.

    That split is deliberate rather than lazy: a rule enforced here and in
    the engine would be two copies, and the engine's is the one that
    cannot be bypassed.
    """

    type = serializers.ChoiceField(choices=[categories.INCOME, categories.EXPENSE])
    name = serializers.CharField(max_length=recurrence.MAX_NAME)
    category = serializers.CharField(max_length=64)
    amount_minor = serializers.IntegerField()
    frequency = serializers.ChoiceField(choices=list(recurrence.FREQUENCIES))
    start_date = serializers.DateField()

    currency = serializers.CharField(max_length=3, required=False, allow_blank=True)
    interval_days = serializers.IntegerField(required=False, allow_null=True)
    day_of_month = serializers.IntegerField(required=False, allow_null=True)
    day_of_week = serializers.IntegerField(required=False, allow_null=True)
    month_of_year = serializers.IntegerField(required=False, allow_null=True)
    end_date = serializers.DateField(required=False, allow_null=True)
    autoconfirm = serializers.BooleanField(required=False, default=False)
    note = serializers.CharField(
        max_length=2000, required=False, allow_blank=True, default=""
    )

    def validate_amount_minor(self, value: int) -> int:
        # The side of the ledger comes from `type`, as it does for a
        # transaction, so a signed amount is read as the magnitude it
        # describes rather than refused.
        magnitude = abs(value)
        if magnitude == 0:
            raise serializers.ValidationError(
                self.refuse("recurring.amount.not_positive")
            )
        return magnitude

    def validate_currency(self, value: str) -> str:
        if not value:
            return ""
        if not currencies.is_supported(value):
            raise serializers.ValidationError(
                self.refuse("currency.unsupported", code=value)
            )
        return currencies.normalize(value)


class RecurringPatchSerializer(RecurringWriteSerializer):
    """A partial edit: every field optional, nothing assumed.

    The fields interact, so the combined check happens in
    `services.replace_schedule`, which has the stored row to compare
    against -- the same reasoning as `TransactionPatchSerializer`.

    `status` is **not** here. Pausing, resuming and cancelling go through
    their own endpoints, because resuming is not a field write: it moves
    the schedule's cursor so the paused window produces nothing, and an
    edit that could set the status would be an edit that could silently
    deliver three months of rent.
    """

    type = serializers.ChoiceField(
        choices=[categories.INCOME, categories.EXPENSE], required=False
    )
    name = serializers.CharField(max_length=recurrence.MAX_NAME, required=False)
    category = serializers.CharField(max_length=64, required=False)
    amount_minor = serializers.IntegerField(required=False)
    frequency = serializers.ChoiceField(
        choices=list(recurrence.FREQUENCIES), required=False
    )
    start_date = serializers.DateField(required=False)


class CustomCategorySerializer(Refusing):
    """One category an account is asking for.

    Two fields, and the length limit is stated here as well as in
    `services.create_custom_category` on purpose: this one words itself
    through `Refusing` in the reader's language with the number in the
    sentence, and the engine's is what protects the CLI and anything else
    that never passes a serializer. Two enforcements of one rule is the
    shape this project already uses wherever an edge and the engine both
    have to hold a limit.
    """

    type = serializers.ChoiceField(choices=[categories.INCOME, categories.EXPENSE])
    label = serializers.CharField(max_length=categories.MAX_LABEL)


class CategorySerializer(serializers.Serializer):
    id = serializers.CharField()
    label = serializers.CharField()
    type = serializers.CharField()
    group = serializers.CharField()
    retired = serializers.BooleanField()

    @staticmethod
    def represent(category) -> dict:
        return {
            "id": category.id,
            "label": category.label,
            "type": category.kind,
            # Release 2 Phase E, both additive.
            #
            # `group` is where a twenty-item list gets its order from, and
            # it is the server's so both sides order it the same way.
            #
            # `retired` is why the list still has twenty-two expense
            # categories while a picker offers twenty: a category stops
            # being offered long before it stops being readable, because
            # its id is stored on every row that was ever filed under it.
            "group": category.group,
            "retired": category.retired,
            # Release 2 Phase E2, additive. Derived rather than stored: the
            # prefix on the id is what makes a category the account's own,
            # and a second field that could disagree with it would be a
            # second definition of the same fact.
            "custom": categories.is_custom(category.id),
        }


# --- a financial position -------------------------------------------------
#
# Release 2 Phase I. These check **shape**, never accounting: whether an
# account type is one this server knows, whether an effective date is in
# the future and whether an entry balances are all the engine's, worded in
# `refusals.py` and raised from `services`. A second copy here would be a
# second set of rules, one of which would eventually be wrong.
#
# Every amount is `IntegerField`. Rule 2 at the door: a client sending
# `400000.5` is refused rather than rounded, because a half-shilling
# arriving from a form means something upstream has already used a float.


class FinancialAccountWriteSerializer(Refusing):
    """Opening or correcting an account.

    `currency` is write-once and is simply ignored on a PATCH — see
    `services.update_financial_account` for why: entries are already
    posted in it, and relabelling the ledger would relabel every figure
    behind it without converting one of them.
    """

    name = serializers.CharField(max_length=80, required=False)
    account_type = serializers.CharField(max_length=20, required=False)
    institution = serializers.CharField(
        max_length=120, required=False, allow_blank=True
    )
    currency = serializers.CharField(max_length=3, required=False, allow_blank=True)
    description = serializers.CharField(
        max_length=500, required=False, allow_blank=True
    )
    opened_on = serializers.DateField(required=False)
    opening_balance_minor = serializers.IntegerField(required=False)
    is_active = serializers.BooleanField(required=False)


class AssetWriteSerializer(Refusing):
    """Recording or correcting something somebody owns."""

    name = serializers.CharField(max_length=80, required=False)
    category = serializers.CharField(max_length=24, required=False)
    description = serializers.CharField(
        max_length=500, required=False, allow_blank=True
    )
    currency = serializers.CharField(max_length=3, required=False, allow_blank=True)
    value_minor = serializers.IntegerField(required=False, min_value=0)
    valued_on = serializers.DateField(required=False)
    acquired_on = serializers.DateField(required=False, allow_null=True)
    is_active = serializers.BooleanField(required=False)


class LiabilityWriteSerializer(Refusing):
    """Recording or correcting something somebody owes.

    Two amounts, because they are two facts: `original_minor` is what was
    borrowed and does not move, `outstanding_minor` is what is left and is
    what the opening entry posts.

    `interest_rate_bp` is **basis points** — 12.5% is 1250 — which is the
    one field on a loan that would otherwise have been a float.
    """

    name = serializers.CharField(max_length=80, required=False)
    category = serializers.CharField(max_length=24, required=False)
    lender = serializers.CharField(max_length=120, required=False, allow_blank=True)
    currency = serializers.CharField(max_length=3, required=False, allow_blank=True)
    original_minor = serializers.IntegerField(required=False, min_value=0)
    outstanding_minor = serializers.IntegerField(required=False, min_value=0)
    interest_rate_bp = serializers.IntegerField(required=False, min_value=0)
    repayment = serializers.CharField(
        max_length=500, required=False, allow_blank=True
    )
    description = serializers.CharField(
        max_length=500, required=False, allow_blank=True
    )
    opened_on = serializers.DateField(required=False)
    is_active = serializers.BooleanField(required=False)


class OpeningBalanceSerializer(Refusing):
    """An opening balance for a record that was set up without one.

    `kind` is one of the three `services.OPENING_TARGETS` keys. It is a
    `ChoiceField` because the set is closed and small, and a wrong value
    here is worth refusing by name rather than passing through to a
    lookup that returns nothing.
    """

    kind = serializers.ChoiceField(choices=("account", "asset", "liability"))
    record_id = serializers.IntegerField(min_value=1)
    amount_minor = serializers.IntegerField()
    effective_on = serializers.DateField(required=False)


class SavedStatementSerializer(Refusing):
    """A statement somebody is keeping a copy of.

    Release 2 Phase K §9. Shape only -- whether the period resolves and
    whether the figures are reachable is `services`, raised as
    `InvalidStatement` or `InvalidPeriod` and worded at the edge like
    every other engine refusal.

    There is no `figures` field: a client does not get to say what the
    statement said. The server re-reads it from the ledger and stores
    **its own** answer, which is what makes a saved copy evidence rather
    than an assertion.
    """

    kind = serializers.ChoiceField(choices=("income", "position"))
    title = serializers.CharField(max_length=80, required=False, allow_blank=True)
    period = serializers.CharField(max_length=20, required=False, allow_blank=True)
    anchor = serializers.DateField(required=False)
    currency = serializers.CharField(max_length=3, required=False, allow_blank=True)
    as_of = serializers.DateField(required=False)

    # `from` is a Python keyword, so the field is declared under the name
    # the wire uses and read back by it -- the same trick the reports
    # endpoints already use for their range.
    def to_internal_value(self, data):
        found = super().to_internal_value(data)
        for wire, name in (("from", "from"), ("to", "to")):
            raw = data.get(wire)
            if raw:
                field = serializers.DateField()
                found[name] = field.run_validation(raw)
        return found


class ExchangeRateSerializer(Refusing):
    """One recorded exchange rate.

    Release 2 Phase J. Shape only -- whether the two currencies are
    supported, whether the pair is a pair rather than one currency against
    itself, and whether the figures are positive are `exchange.Rate`'s
    rules, raised as `InvalidRate` and worded at the edge like every other
    engine refusal.

    Both sides are integers in their own currency's minor unit, which is
    Rule 2 applied to something that is not money: *1 USD = 2,550 TZS* is
    `from_minor=100, to_minor=2550`, and no scale has to be agreed on.
    """

    source = serializers.CharField(max_length=3)
    target = serializers.CharField(max_length=3)
    from_minor = serializers.IntegerField(min_value=1)
    to_minor = serializers.IntegerField(min_value=1)
    effective_on = serializers.DateField()
    note = serializers.CharField(max_length=500, required=False, allow_blank=True)


class FetchRateSerializer(Refusing):
    """Which pair to go and ask about (Release 2 Phase L, §5).

    A pair and a date, and **no figures**: the point of fetching is that
    the client does not know them. A client that did would POST to
    `/position/rates/` instead, which is still the way a person records
    what a bureau told them.

    `effective_on` is optional and defaults to the device's today, which
    is what *what is it worth now* means. It is a `DateField` rather than
    free text so a malformed date is a field refusal in the reader's own
    language rather than something the provider has to interpret.
    """

    source = serializers.CharField(max_length=3)
    target = serializers.CharField(max_length=3)
    effective_on = serializers.DateField(required=False)


class CurrencyExchangeSerializer(Refusing):
    """Changing one of somebody's own currencies for another (§10).

    Both amounts, because an exchange has **two** of them and neither can
    be derived from the other without the rate — and asking for the rate
    instead would make the stored figures depend on arithmetic done at the
    edge. What somebody was actually given is the fact worth storing; the
    rate it implies is readable from the two.

    The fee is optional and is in the **source** account's currency, which
    is where it was taken from. `fee_category` is optional too and
    defaults to `other`, because a fee is an expense either way and has to
    land somewhere a picker offers.
    """

    from_account_id = serializers.IntegerField(min_value=1)
    to_account_id = serializers.IntegerField(min_value=1)
    from_minor = serializers.IntegerField(min_value=1)
    to_minor = serializers.IntegerField(min_value=1)
    effective_on = serializers.DateField()
    fee_minor = serializers.IntegerField(min_value=0, required=False)
    fee_category = serializers.CharField(
        max_length=64, required=False, allow_blank=True
    )
    memo = serializers.CharField(max_length=500, required=False, allow_blank=True)


class PositionRevalueSerializer(Refusing):
    """A dated restatement of what an asset is worth."""

    value_minor = serializers.IntegerField(min_value=0)
    valued_on = serializers.DateField(required=False)
    memo = serializers.CharField(max_length=500, required=False, allow_blank=True)


class PositionAdjustSerializer(Refusing):
    """A dated restatement of what is left to pay."""

    outstanding_minor = serializers.IntegerField(min_value=0)
    effective_on = serializers.DateField(required=False)
    memo = serializers.CharField(max_length=500, required=False, allow_blank=True)


def validated(form_class, request, *, partial: bool = False):
    """One validated form, or a refusal already in the reader's language.

    **The single way a view may read a body.** Phase 2 Stage 20, closing
    risk R42: three modules each had a private copy of this function and
    the two that predate it had none, so `api/documents.py` and
    `api/account.py` answered a Kiswahili client in English.

    Two details, and both are about where a sentence gets written.

    **The language goes in the context**, because [Refusing] words the
    three refusals only a form can word — a length limit knows its
    number, `invalid` means something different on a date than on an
    integer, and `invalid_choice` has to quote what it refused — and it
    needs to know which language to write them in. A form built without
    this context words them in English however the request asked.

    **DRF's refusals are raised, not returned.** `Response(form.errors)`
    skips `errors.exception_handler`, and the handler is what turns DRF's
    `required` and `blank` into this project's catalogue. A view that
    returns them answers *"This field may not be blank."* in English to a
    client that asked in Kiswahili, which is the one thing this project's
    localization tests exist to prevent.

    Both halves have to be right, which is why this is a function and not
    a convention: `tests/test_api_language.py` sweeps every write endpoint
    in both languages and fails on a sentence that comes back the same,
    and it also fails the build on a `Response(…errors)` anywhere under
    `backend/api/`.
    """
    from . import language

    form = form_class(
        data=request.data if isinstance(request.data, dict) else {},
        partial=partial,
        context={"language": language.requested(request)},
    )
    form.is_valid(raise_exception=True)
    return form.validated_data
