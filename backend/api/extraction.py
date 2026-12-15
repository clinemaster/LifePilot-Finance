"""Where a spoken sentence gets turned into a suggested record.

A transaction, a budget, or a savings goal — three shapes behind one
seam, because they differ in what they describe and not at all in how a
sentence is read. One provider answers all three.

## One seam, so the reader can be replaced without touching the app

The app posts text and renders what comes back. Which engine produced it
is settled here, by `LIFEPILOT_EXTRACTION_PROVIDER`, and nothing in
Flutter knows or needs to know. Swapping the rule reader for a model is
a setting and a new class in this file.

## The default costs nothing and sends nothing anywhere

`rules` is `lifepilot.voice` — a few hundred Kiswahili and English words
and the number systems of both languages. It runs in-process, needs no
credentials, has no per-request cost, and the user's sentence never
leaves this server. That is why it is the default rather than a
placeholder: for the sentences this feature exists to handle it is
genuinely good, and it is the only option that can promise the privacy
the feature needs.

## Provider output is untrusted, including the default's

`validate`, `validate_budget` and `validate_goal` re-check everything a
provider returns before it is allowed near a response: the side of the
ledger, the amount, the category against the real catalogue, the
currency, the date. A model asked for JSON will eventually invent a
category id, and the one place that must not happen is the one that
fills in a form the user is about to confirm.

Each of the three has the same discipline, stated once here: **a value
the save endpoint would refuse must never reach the review screen**. The
user confirms what they were shown, so a name too long or a date too far
ahead would fail on save for a reason nothing on screen ever named.

And confirming is still required. Nothing in this module writes
anything; `services.create_transaction`, `services.create_budget` and
`services.create_goal` do, after the user says so, and each validates
everything again on its own account.

## Credentials

No provider's key is ever read by Flutter, returned in a response, or
written to a log. A provider that needs one reads it from the server's
environment, and `docs/VOICE.md` says how to configure it.
"""

from __future__ import annotations

from datetime import date as Date
from typing import Protocol

from django.conf import settings

from lifepilot import budgets, categories as catalogue
from lifepilot import currencies, payments, savings, services, voice
from lifepilot import refusals

#: A ceiling on a single spoken amount. Not a business rule — the
#: transaction API has its own — but a reader that produces nine
#: trillion from a mis-heard word should be stopped before a user is
#: asked to confirm it.
MAX_AMOUNT_MINOR = 1_000_000_000_000


class ProviderUnavailable(Exception):
    """The configured extractor cannot answer right now.

    Carries a sentence for the user. The screen offers manual entry
    rather than pretending: a fabricated extraction is worse than none,
    because the user has no way to tell it apart from a real one.
    """

    def __init__(self, code: str, /, **params: object) -> None:
        self.code = code
        self.params = params
        self.message = refusals.written(code, refusals.ENGLISH, **params)
        super().__init__(self.message)

    def worded(self, language: str | None) -> str:
        """The same sentence, for a reader of `language`."""
        return refusals.written(self.code, language, **self.params)


class ExtractionProvider(Protocol):
    """Anything that can read a sentence about money."""

    #: Reported in the response so a reviewer can tell which engine
    #: produced a suggestion. Never a key, a model name, or a URL.
    name: str

    #: Whether the user's text leaves this server to be read. Disclosed
    #: to the client, because sending a sentence about someone's money to
    #: a third party is their decision to understand.
    sends_text_offsite: bool

    def extract(
        self,
        transcription: str,
        *,
        today: Date,
        language: str | None,
        currency: str | None,
    ) -> voice.Extraction: ...

    def extract_budget(
        self,
        transcription: str,
        *,
        today: Date,
        language: str | None,
        currency: str | None,
    ) -> voice.BudgetExtraction: ...

    def extract_goal(
        self,
        transcription: str,
        *,
        today: Date,
        language: str | None,
        currency: str | None,
    ) -> voice.GoalExtraction: ...


class RuleBasedExtractor:
    """`lifepilot.voice`, in-process.

    No network, no credentials, no cost, and nothing to disclose.
    """

    name = "rules"
    sends_text_offsite = False

    def extract(
        self,
        transcription: str,
        *,
        today: Date,
        language: str | None,
        currency: str | None,
    ) -> voice.Extraction:
        return voice.extract(
            transcription, today=today, language=language, currency=currency
        )

    def extract_budget(
        self,
        transcription: str,
        *,
        today: Date,
        language: str | None,
        currency: str | None,
    ) -> voice.BudgetExtraction:
        return voice.extract_budget(
            transcription, today=today, language=language, currency=currency
        )

    def extract_goal(
        self,
        transcription: str,
        *,
        today: Date,
        language: str | None,
        currency: str | None,
    ) -> voice.GoalExtraction:
        return voice.extract_goal(
            transcription, today=today, language=language, currency=currency
        )


#: name -> how to build it. A provider that needs configuration checks
#: for it in its own constructor and raises ProviderUnavailable with a
#: sentence naming the setting that is missing.
PROVIDERS: dict[str, type] = {
    RuleBasedExtractor.name: RuleBasedExtractor,
}


def provider() -> ExtractionProvider:
    """The configured extractor.

    An unknown name is a configuration mistake, and it fails loudly here
    rather than quietly falling back — a server silently reading with
    something other than what it was told to use is worse than one that
    says it cannot.
    """
    configured = getattr(
        settings, "LIFEPILOT_EXTRACTION_PROVIDER", RuleBasedExtractor.name
    )

    built = PROVIDERS.get(configured)
    if built is None:
        raise ProviderUnavailable("voice.unconfigured")

    return built()


# --- treating the answer as untrusted -------------------------------------


def validate(extraction: voice.Extraction, *, today: Date) -> voice.Extraction:
    """Re-check a provider's answer, marking anything that fails.

    Nothing is dropped silently: a field that does not survive this is
    cleared *and* marked uncertain, so the review screen asks the user
    instead of showing them something that was quietly thrown away.
    """
    uncertain = set(extraction.uncertain)
    warnings = list(extraction.warnings)

    kind = extraction.kind
    if kind not in (catalogue.INCOME, catalogue.EXPENSE):
        kind = None
        uncertain.add(voice.TYPE)

    amount = extraction.amount
    if amount is not None and (
        isinstance(amount, bool)
        or not isinstance(amount, int)
        or amount <= 0
        or amount > MAX_AMOUNT_MINOR
    ):
        amount = None
        uncertain.add(voice.AMOUNT)
        warnings.append(
            refusals.written("voice.amount.unclear", extraction.language)
        )

    code = extraction.currency
    if not currencies.is_supported(code):
        code = currencies.DEFAULT_CURRENCY
        uncertain.add(voice.CURRENCY)

    # A category id is the field most worth distrusting: it is the one a
    # model would invent, and an invented one would be saved as a real
    # category by a user who had no reason to doubt it.
    category = extraction.category
    if category is not None and (
        kind is None or catalogue.find(category, kind) is None
    ):
        category = None
        uncertain.add(voice.CATEGORY)

    date = extraction.date
    if date is not None:
        try:
            parsed = Date.fromisoformat(date)
        except (ValueError, TypeError):
            parsed = None
        if parsed is None or parsed > today:
            # A date in the future is a misheard date, not a plan.
            date = today.isoformat()
            uncertain.add(voice.DATE)

    merchant = str(extraction.merchant or "").strip()[:services.MAX_MERCHANT]

    method = extraction.payment_method
    if not payments.is_valid(method):
        method = payments.UNSTATED

    return voice.Extraction(
        transcription=extraction.transcription,
        language=extraction.language,
        kind=kind,
        amount=amount,
        currency=code,
        category=category,
        date=date or today.isoformat(),
        description=str(extraction.description or "")[:120],
        # Release 2 Phase G's three, and each is checked the way its own
        # shape deserves.
        #
        # A **merchant** is free text, so it is cut to what
        # `services.create_transaction` would store rather than refused:
        # this module's rule is that a value the save endpoint would
        # reject must never reach the review screen, and the save cuts
        # it too. It is not marked, because a cut name is still the
        # right name with a tail missing and the user is looking at it.
        merchant=merchant,
        # A **payment method** is a closed vocabulary, which makes it the
        # one field here a model could invent outright -- there is no
        # such thing as a nearly-right method id. Cleared, and not
        # marked: nothing was said about how this was paid is a complete
        # answer, and asking would invent a question the sentence did
        # not raise.
        payment_method=method,
        # A **note** is the sentence, so the only thing to check is that
        # a provider did not put something else there. Cut to the same
        # ceiling the transcription itself has.
        notes=str(extraction.notes or "")[: voice.MAX_TRANSCRIPTION],
        uncertain=frozenset(uncertain),
        warnings=tuple(dict.fromkeys(warnings)),
    )


def validate_budget(
    extraction: voice.BudgetExtraction, *, today: Date
) -> voice.BudgetExtraction:
    """Re-check a provider's answer about a limit.

    The same rule as [validate] and for the same reason: a field that
    does not survive is cleared *and* marked, never dropped in silence.

    Two of the checks exist only because a provider could be a model. The
    rule reader cannot produce a `kind` outside `budgets.KINDS`, and
    cannot produce a month key it did not build itself — but the one
    place an invented value must not reach is the form a user is about to
    confirm, and `validate`'s own docstring is already the argument.
    """
    uncertain = set(extraction.uncertain)
    warnings = list(extraction.warnings)

    kind = extraction.kind
    if kind not in budgets.KINDS:
        # A budget whose side is unreadable is a category budget whose
        # category has still to be chosen — which is the same state as a
        # sentence that named no category, and the form already shows it.
        kind = budgets.CATEGORY
        uncertain.add(voice.CATEGORY)

    amount = extraction.amount
    if amount is not None and (
        isinstance(amount, bool)
        or not isinstance(amount, int)
        or amount <= 0
        or amount > MAX_AMOUNT_MINOR
    ):
        amount = None
        uncertain.add(voice.AMOUNT)
        warnings.append(
            refusals.written("voice.amount.unclear", extraction.language)
        )

    code = extraction.currency
    if not currencies.is_supported(code):
        code = currencies.DEFAULT_CURRENCY
        uncertain.add(voice.CURRENCY)

    # Expenses only, because `budgets.validate` covers expenses only. A
    # category from the income side is as wrong here as an invented one.
    category = extraction.category
    if kind == budgets.OVERALL:
        # Not marked: an overall budget having no category is the answer,
        # not a gap in one.
        category = None
    elif category is not None and catalogue.find(category, catalogue.EXPENSE) is None:
        category = None
        uncertain.add(voice.CATEGORY)
    elif category is None:
        uncertain.add(voice.CATEGORY)

    month = extraction.month
    if month is not None:
        try:
            year_text, month_text = str(month).split("-")
            Date(int(year_text), int(month_text), 1)
        except (ValueError, TypeError):
            month = None
            uncertain.add(voice.MONTH)

    return voice.BudgetExtraction(
        transcription=extraction.transcription,
        language=extraction.language,
        kind=kind,
        amount=amount,
        currency=code,
        category=category,
        month=month,
        uncertain=frozenset(uncertain),
        warnings=tuple(dict.fromkeys(warnings)),
    )


def validate_goal(
    extraction: voice.GoalExtraction, *, today: Date
) -> voice.GoalExtraction:
    """Re-check a provider's answer about something being saved for.

    The date check runs the opposite way round from [validate]'s. A
    transaction's date in the **future** is a misheard date; a goal's
    date in the **past** is the misheard one, because a goal is a thing
    somebody intends. Both are the same rule stated honestly: the reader
    must not hand a review screen a value the save endpoint would then
    refuse.
    """
    uncertain = set(extraction.uncertain)
    warnings = list(extraction.warnings)

    name = str(extraction.name or "").strip()
    if len(name) > savings.MAX_NAME:
        name = name[: savings.MAX_NAME].rstrip()
        uncertain.add(voice.NAME)
    if not name:
        uncertain.add(voice.NAME)

    target = extraction.target
    if target is not None and (
        isinstance(target, bool)
        or not isinstance(target, int)
        or target <= 0
        or target > MAX_AMOUNT_MINOR
        or target > savings.MAX_MINOR_UNITS
    ):
        target = None
        uncertain.add(voice.TARGET)
        warnings.append(
            refusals.written("voice.amount.unclear", extraction.language)
        )

    code = extraction.currency
    if not currencies.is_supported(code):
        code = currencies.DEFAULT_CURRENCY
        uncertain.add(voice.CURRENCY)

    target_date = extraction.target_date
    if target_date is not None:
        try:
            chosen = Date.fromisoformat(str(target_date))
        except (ValueError, TypeError):
            chosen = None
        if (
            chosen is None
            or chosen < today
            or chosen.year > today.year + savings.MAX_YEARS_AHEAD
        ):
            target_date = None
            uncertain.add(voice.DEADLINE)
        else:
            target_date = chosen.isoformat()

    return voice.GoalExtraction(
        transcription=extraction.transcription,
        language=extraction.language,
        name=name,
        target=target,
        currency=code,
        target_date=target_date,
        uncertain=frozenset(uncertain),
        warnings=tuple(dict.fromkeys(warnings)),
    )
