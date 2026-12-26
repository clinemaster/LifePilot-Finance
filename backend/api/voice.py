"""Voice: text in, a suggested transaction, budget or goal out.

## None of these endpoints can create anything

Each reads a sentence and returns what it understood, with the parts it
is unsure of named. The user reviews it, corrects it, and posts it to
`/transactions/`, `/budgets/` or `/goals/` themselves — which validates
everything again, on its own account, because an extraction is a
suggestion no matter how confident it looks.

That separation is the whole safety property of the feature. A voice
path that could write to the ledger is one mis-hearing away from filing
money nobody meant to file. The same holds for the other two with a
different consequence: a budget nobody set changes what the app calls
overspending, and a goal nobody set is a promise somebody did not make.

## What is logged

That a request happened, how long the text was, and which provider
answered. Never the transcription, never the extracted amount, never a
credential. Someone reading the server log should not learn what the
user spent money on.
"""

from __future__ import annotations

import hashlib
import logging
from datetime import date as Date

from rest_framework import status as http
from rest_framework.response import Response
from rest_framework.throttling import UserRateThrottle
from rest_framework.views import APIView

from lifepilot import currencies, intent, payments, spoken_notes, voice

from .errors import detail, refusal, refused
from .extraction import (
    ProviderUnavailable,
    provider,
    validate,
    validate_budget,
    validate_goal,
)
from .views import BadRequest, _date_param

log = logging.getLogger(__name__)


class VoiceExtractionThrottle(UserRateThrottle):
    """A ceiling on how often a sentence can be read.

    Generous for a person — nobody speaks thirty transactions a minute —
    and low enough that a loop in a client, or a stolen token, cannot run
    up a bill against a provider that charges per request. The rate is a
    setting so a deployment can lower it.

    Keyed by the account's email rather than by `user.pk`. The account now
    has a primary key — step 3 gave it one — but the email is the better
    key anyway: it is stable across a database restore, and it is what the
    throttle meant all along. The email is hashed into the cache key for
    the same reason it is kept out of logs: a cache backend is not a place
    to leave an address lying around.
    """

    scope = "voice"

    def get_cache_key(self, request, view):
        user = getattr(request, "user", None)
        identity = getattr(user, "email", "") if user else ""

        if not identity:
            # Unreachable while the permission class stands, and the
            # right answer anyway if it ever stops standing.
            return self.cache_format % {
                "scope": self.scope,
                "ident": self.get_ident(request),
            }

        digest = hashlib.sha256(identity.encode()).hexdigest()[:16]
        return self.cache_format % {"scope": self.scope, "ident": digest}


def _today(params, data) -> Date:
    """The device's date.

    Sent by the client because "today" and "yesterday" have to mean the
    user's day. A phone in Dar es Salaam just past midnight is on
    tomorrow's date relative to UTC, and filing its owner's dinner under
    the wrong day is exactly the kind of small wrongness that makes
    someone stop trusting a ledger.
    """
    sent = _date_param(params, "today") or (data or {}).get("today")
    if sent:
        try:
            return Date.fromisoformat(str(sent))
        except (ValueError, TypeError):
            raise BadRequest("today", "date.format", example="2026-11-29") from None

    from django.utils import timezone

    return timezone.localdate()


def _language(data) -> str | None:
    """The language the client says was spoken, if it says.

    Optional: the reader can tell the two apart well enough from the
    words themselves. An unrecognised value is refused rather than
    ignored, because a client asking for a language this does not read
    needs to find out now.
    """
    raw = (data.get("language") or "").strip().lower() or None
    if raw is None:
        return None

    # "sw-TZ" and "en-US" are what a speech recogniser reports; the part
    # before the dash is what this reads.
    base = raw.split("-")[0]
    if base not in voice.LANGUAGES:
        raise BadRequest("language", "voice.language.unsupported", raw=raw)
    return base


def _payload(extraction, *, engine) -> dict:
    """The response, shaped for a review screen.

    Both forms of "how sure is this" are here on purpose. `uncertain` is
    what the app acts on — it marks those fields and refuses to call the
    draft ready — and `confidence` is the same judgement spelled out for
    any other client. `questions` is what to actually show a person:
    plain sentences, never a score.
    """
    currency = currencies.get(extraction.currency)

    return {
        "transcription": extraction.transcription,
        "language": extraction.language,
        "transaction": {
            "type": extraction.kind,
            # Integer minor units, like every amount in this API. A JSON
            # number is a double in most parsers, and money that has been
            # through a double is money with a rounding error waiting.
            "amount_minor": extraction.amount,
            "currency": currency.code,
            "currency_digits": currency.decimal_digits,
            "category": extraction.category,
            "category_label": extraction.category_label,
            "date": extraction.date,
            "description": extraction.description,
            # Release 2 Phase G. All three are additive, and all three
            # are fields `POST /transactions/` now takes -- a review
            # screen that showed a merchant the save could not carry
            # would be showing the user something about to be thrown
            # away.
            "merchant": extraction.merchant,
            "payment_method": extraction.payment_method or None,
            # English, like `category_label` and an audit entry's: the
            # app writes its own word for a method it knows, and this is
            # the fallback for a client reading a newer server.
            "payment_method_label": payments.label_for(
                extraction.payment_method
            ),
            "notes": extraction.notes,
        },
        "uncertain": sorted(extraction.uncertain),
        "questions": voice.questions_for(extraction),
        "confidence": {
            "overall": extraction.overall_confidence,
            **{
                name: extraction.confidence_for(name)
                for name in (
                    voice.TYPE,
                    voice.AMOUNT,
                    voice.CATEGORY,
                    voice.DATE,
                    # Never `high` when one was found, and `high` when
                    # none was: a name lifted out of free speech is
                    # *placed*, and "nobody said" is a thing this reader
                    # is entirely sure of. Decision D402's level.
                    voice.MERCHANT,
                )
            },
        },
        # Always true, and it stayed a constant through Release 2 Phase
        # G, which is the phase that added a way to save without
        # stopping. That is not a contradiction: this field is the
        # **server** declining to authorise a save it did not watch
        # anybody approve, and no reading is ever good enough for it to
        # say otherwise. What Phase G added is a *device* setting, which
        # this server does not know about and must not appear to.
        #
        # A client offering that setting gates on `confidence.overall`
        # and `uncertain` -- what the server actually knows and already
        # says -- rather than on this. A client reading this field still
        # must never find it false.
        "requires_review": True,
        "warnings": list(extraction.warnings),
        "engine": engine.name,
        # So a client can tell the user whether their sentence left the
        # server, rather than leaving them to assume.
        "text_left_server": engine.sends_text_offsite,
    }


def _budget_payload(extraction, *, engine) -> dict:
    """The response, shaped for a review screen that saves a budget."""
    currency = currencies.get(extraction.currency)

    return {
        "transcription": extraction.transcription,
        "language": extraction.language,
        "budget": {
            "budget_type": extraction.kind,
            "amount_minor": extraction.amount,
            "currency": currency.code,
            "currency_digits": currency.decimal_digits,
            "category": extraction.category,
            "category_label": extraction.category_label,
            # Null means a budget that stands every month, which is what
            # `BudgetPlan.is_recurring` already calls the default — not a
            # field the reader failed to fill in.
            "month": extraction.month,
        },
        "uncertain": sorted(extraction.uncertain),
        "questions": voice.questions_for(extraction),
        "confidence": {
            "overall": extraction.overall_confidence,
            **{
                name: extraction.confidence_for(name)
                for name in (voice.AMOUNT, voice.CATEGORY, voice.MONTH)
            },
        },
        "requires_review": True,
        "warnings": list(extraction.warnings),
        "engine": engine.name,
        "text_left_server": engine.sends_text_offsite,
    }


def _goal_payload(extraction, *, engine) -> dict:
    """The response, shaped for a review screen that saves a goal."""
    currency = currencies.get(extraction.currency)

    return {
        "transcription": extraction.transcription,
        "language": extraction.language,
        "goal": {
            "name": extraction.name,
            "target_minor": extraction.target,
            "currency": currency.code,
            "currency_digits": currency.decimal_digits,
            "target_date": extraction.target_date,
        },
        "uncertain": sorted(extraction.uncertain),
        "questions": voice.questions_for(extraction),
        "confidence": {
            "overall": extraction.overall_confidence,
            **{
                name: extraction.confidence_for(name)
                for name in (voice.NAME, voice.TARGET, voice.DEADLINE)
            },
        },
        "requires_review": True,
        "warnings": list(extraction.warnings),
        "engine": engine.name,
        "text_left_server": engine.sends_text_offsite,
    }


def _note_payload(spoken, *, intent_name: str) -> dict:
    """A note or a reminder, shaped for the same review screen.

    One shape for both, because the difference between them is a time and
    not a form: a reminder is a note with `remind_on` set, which is the
    owner's decision for this phase — there is no Tasks module and §1
    forbids duplicating one that does not exist.

    `unclear` is passed through untouched. §5 asks that an ambiguous date or
    time be put to the user, and the reader deliberately did not resolve it:
    resolving it here would remove the thing the screen has to ask about.
    """
    return {
        "transcription": spoken.body,
        "language": spoken.language,
        "note": {
            "title": spoken.title,
            # Word for word, so nothing somebody said is dropped to make a
            # title. See `spoken_notes.read`.
            "body": spoken.body,
            "remind_on": spoken.remind_on.isoformat() if spoken.remind_on else None,
            "remind_at": (
                spoken.remind_at.isoformat(timespec="minutes")
                if spoken.remind_at
                else None
            ),
        },
        # What the reader could not settle, for the screen to ask about.
        "unclear": list(spoken.unclear),
        "uncertain": sorted(spoken.uncertain),
        "is_reminder": intent_name == intent.REMINDER,
    }


class _VoiceExtract(APIView):
    """What the three extraction endpoints have in common, which is all of it.

    Each one differs in exactly three things — which reader on the
    provider to call, which re-check to run over the answer, and how to
    shape the response — so those are the three class attributes and
    nothing else is repeated. Three copies of the throttle, the date, the
    language and the provider's unavailability was the alternative, and
    the 503-rather-than-500 decision is the part that would have drifted.
    """

    throttle_classes = [VoiceExtractionThrottle]

    #: The provider method to call, by name.
    reader: str = "extract"

    #: The re-check to run over whatever it returns.
    checker = staticmethod(validate)

    #: How to shape the answer.
    shaper = staticmethod(_payload)

    def post(self, request):
        data = request.data if isinstance(request.data, dict) else {}

        try:
            today = _today(request.query_params, data)
            language = _language(data)
        except BadRequest as error:
            return refused(request, error)

        transcription = data.get("transcription")
        if not isinstance(transcription, str):
            return refusal(request, "transcription", "transcription.required")

        requested_currency = data.get("currency")
        if requested_currency is not None and not currencies.is_supported(
            str(requested_currency)
        ):
            return refusal(
                request, "currency", "currency.unsupported", code=requested_currency
            )

        try:
            engine = provider()
        except ProviderUnavailable as unavailable:
            # 503 rather than 500: nothing is broken, the server simply
            # cannot do this right now, and the client should offer the
            # form instead of a retry loop.
            return detail(
                request,
                unavailable.code,
                http.HTTP_503_SERVICE_UNAVAILABLE,
                **unavailable.params,
            )

        try:
            # The readers raise only for text that is not a sentence —
            # empty, or longer than one record. A sentence they cannot
            # understand comes back marked, not refused.
            read = getattr(engine, self.reader)(
                transcription,
                today=today,
                language=language,
                currency=str(requested_currency) if requested_currency else None,
            )
        except voice.InvalidTranscription as error:
            return refused(request, error)
        except Exception:
            # A provider's own failure must not become a stack trace in
            # someone's phone, and must not be mistaken for a refusal of
            # the input.
            log.warning(
                "voice extraction failed: provider=%s reader=%s length=%d",
                engine.name,
                self.reader,
                len(transcription),
            )
            return detail(
                request, "voice.unreadable", http.HTTP_503_SERVICE_UNAVAILABLE
            )

        checked = self.checker(read, today=today)

        # Length, reader and provider only. The sentence itself is about
        # somebody's money and does not belong in a log file.
        log.info(
            "voice extraction: provider=%s reader=%s length=%d unsure=%d",
            engine.name,
            self.reader,
            len(transcription),
            len(checked.uncertain),
        )

        return Response(self.shaper(checked, engine=engine))


class VoiceExtract(_VoiceExtract):
    """`POST /api/v1/voice/transactions/extract/`.

    Returns a suggestion. Creates nothing.
    """

    reader = "extract"
    checker = staticmethod(validate)
    shaper = staticmethod(_payload)


class VoiceBudgetExtract(_VoiceExtract):
    """`POST /api/v1/voice/budgets/extract/`.

    Returns a suggested limit. Creates nothing — the user reviews it and
    posts it to `/budgets/` themselves, which validates it again.
    """

    reader = "extract_budget"
    checker = staticmethod(validate_budget)
    shaper = staticmethod(_budget_payload)


class VoiceGoalExtract(_VoiceExtract):
    """`POST /api/v1/voice/goals/extract/`.

    Returns a suggested goal. Creates nothing — the user reviews it and
    posts it to `/goals/` themselves, which validates it again.
    """

    reader = "extract_goal"
    checker = staticmethod(validate_goal)
    shaper = staticmethod(_goal_payload)


#: Which reader, re-check and shape each money intent uses.
#:
#: The same three things `_VoiceExtract`'s subclasses set, in a table, so
#: `VoiceInterpret` dispatches rather than repeating them. A fourth entry
#: added here is a fourth intent routed, with no fourth copy of the
#: throttle, the date or the 503-rather-than-500 rule.
_FOR_MONEY = {
    intent.TRANSACTION: ("extract", validate, _payload),
    intent.BUDGET: ("extract_budget", validate_budget, _budget_payload),
    intent.GOAL: ("extract_goal", validate_goal, _goal_payload),
}


class VoiceInterpret(_VoiceExtract):
    """`POST /api/v1/voice/interpret/`.

    Phase 3, §2's Stage B: one sentence in, **which part of LifePilot it is
    about** and the reading for that part out. Creates nothing, like the
    three endpoints it dispatches to.

    ## Why this is one endpoint and not a fourth reader

    The three extraction endpoints each answer *read this as a transaction /
    a budget / a goal* — the **screen** chose which, because until this
    phase the user chose it by tapping *Add expense* or *Create goal*. §2
    asks for the sentence itself to say, which is a different question and
    the only new one: everything after it is the readers that already exist.

    So this reads the intent and then delegates, and the response is the
    delegate's own payload with `intent` added beside it. A client that
    already handles `/voice/transactions/extract/` therefore handles this
    too, which is what makes the review screens reusable.

    ## A question is routed and not answered

    `intent: question` comes back with the sentence and **no answer**. The
    assistant answers questions, through its own endpoint, with its own
    permissions and its own usage allowance — §11 asks that speech
    recognition costs and AI interpretation costs be distinguished, and two
    endpoints is how that distinction is kept honest. This one never calls
    it.

    ## And an unreadable sentence is answered honestly

    `intent: null`, with the transcription, and nothing else. The app offers
    the choice in a tap rather than filing the sentence under whichever
    intent is commonest — `intent.read`'s own rule, for its reason.
    """

    def post(self, request):
        data = request.data if isinstance(request.data, dict) else {}

        transcription = data.get("transcription")
        if not isinstance(transcription, str):
            return refusal(request, "transcription", "transcription.required")

        try:
            today = _today(request.query_params, data)
        except BadRequest as error:
            return refused(request, error)

        words = voice._tokenise(transcription)
        kind = intent.read(words)

        if kind == intent.QUESTION:
            # Handed back for the client to send to the assistant. Nothing
            # is read out of it here: a question is not a record, and the
            # readers below would find an amount in "how much did I spend".
            return Response(
                {
                    "intent": intent.QUESTION,
                    "transcription": transcription,
                    "language": _language(data) or "",
                }
            )

        if kind in (intent.NOTE, intent.REMINDER):
            spoken = spoken_notes.read(
                transcription,
                language=_language(data),
                today=today,
            )
            answer = _note_payload(spoken, intent_name=kind)
            answer["intent"] = kind
            return Response(answer)

        if kind is None:
            return Response(
                {
                    "intent": None,
                    "transcription": transcription,
                    "language": _language(data) or "",
                }
            )

        # Money. Delegated to the reader that already does this, with the
        # intent added beside its answer.
        reader, checker, shaper = _FOR_MONEY[kind]
        self.reader = reader
        self.checker = staticmethod(checker).__func__
        self.shaper = staticmethod(shaper).__func__

        answered = super().post(request)
        if answered.status_code == http.HTTP_200_OK and isinstance(
            answered.data, dict
        ):
            answered.data["intent"] = kind
        return answered
