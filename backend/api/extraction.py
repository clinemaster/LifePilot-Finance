"""Where a spoken sentence gets turned into a suggested transaction.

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

`validate` re-checks everything a provider returns before it is allowed
near a response: the side of the ledger, the amount, the category
against the real catalogue, the currency, the date. A model asked for
JSON will eventually invent a category id, and the one place that must
not happen is the one that fills in a form the user is about to confirm.

And confirming is still required. Nothing in this module writes a
transaction; `services.create_transaction` does, after the user says so,
and it validates everything again on its own account.

## Credentials

No provider's key is ever read by Flutter, returned in a response, or
written to a log. A provider that needs one reads it from the server's
environment, and `docs/VOICE.md` says how to configure it.
"""

from __future__ import annotations

from datetime import date as Date
from typing import Protocol

from django.conf import settings

from lifepilot import categories as catalogue
from lifepilot import currencies, voice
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

    return voice.Extraction(
        transcription=extraction.transcription,
        language=extraction.language,
        kind=kind,
        amount=amount,
        currency=code,
        category=category,
        date=date or today.isoformat(),
        description=str(extraction.description or "")[:120],
        uncertain=frozenset(uncertain),
        warnings=tuple(dict.fromkeys(warnings)),
    )
