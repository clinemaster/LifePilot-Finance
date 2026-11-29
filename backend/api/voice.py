"""Voice: text in, a suggested transaction out.

## This endpoint cannot create anything

It reads a sentence and returns what it understood, with the parts it is
unsure of named. The user reviews it, corrects it, and posts it to
`/transactions/` themselves — which validates everything again, on its
own account, because an extraction is a suggestion no matter how
confident it looks.

That separation is the whole safety property of the feature. A voice
path that could write to the ledger is one mis-hearing away from filing
money nobody meant to file.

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

from lifepilot import currencies, voice

from .extraction import ProviderUnavailable, provider, validate
from .views import BadRequest, _date_param

log = logging.getLogger(__name__)


class VoiceExtractionThrottle(UserRateThrottle):
    """A ceiling on how often a sentence can be read.

    Generous for a person — nobody speaks thirty transactions a minute —
    and low enough that a loop in a client, or a stolen token, cannot run
    up a bill against a provider that charges per request. The rate is a
    setting so a deployment can lower it.

    Keyed by the account's email rather than by `user.pk`, because this
    service has no ORM and `AccountOwner` has no primary key. The email
    is hashed into the cache key for the same reason it is kept out of
    logs: a cache backend is not a place to leave an address lying
    around.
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
            raise BadRequest("today", "A date looks like 2026-11-29.") from None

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
        raise BadRequest(
            "language",
            f"This reads English and Kiswahili. {raw} is not one of them.",
        )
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
        },
        "uncertain": sorted(extraction.uncertain),
        "questions": voice.questions_for(extraction),
        "confidence": {
            "overall": extraction.overall_confidence,
            **{
                name: extraction.confidence_for(name)
                for name in (voice.TYPE, voice.AMOUNT, voice.CATEGORY, voice.DATE)
            },
        },
        # Always true. It is a constant rather than a computed flag
        # because there is no extraction good enough to skip the user,
        # and a client reading this field must never find it false.
        "requires_review": True,
        "warnings": list(extraction.warnings),
        "engine": engine.name,
        # So a client can tell the user whether their sentence left the
        # server, rather than leaving them to assume.
        "text_left_server": engine.sends_text_offsite,
    }


class VoiceExtract(APIView):
    """`POST /api/v1/voice/transactions/extract/`.

    Returns a suggestion. Creates nothing.
    """

    throttle_classes = [VoiceExtractionThrottle]

    def post(self, request):
        data = request.data if isinstance(request.data, dict) else {}

        try:
            today = _today(request.query_params, data)
            language = _language(data)
        except BadRequest as error:
            return Response(
                {error.field: [error.message]}, status=http.HTTP_400_BAD_REQUEST
            )

        transcription = data.get("transcription")
        if not isinstance(transcription, str):
            return Response(
                {"transcription": ["Send the text that was spoken."]},
                status=http.HTTP_400_BAD_REQUEST,
            )

        requested_currency = data.get("currency")
        if requested_currency is not None and not currencies.is_supported(
            str(requested_currency)
        ):
            return Response(
                {"currency": [f"Unsupported currency: {requested_currency}."]},
                status=http.HTTP_400_BAD_REQUEST,
            )

        try:
            engine = provider()
        except ProviderUnavailable as unavailable:
            # 503 rather than 500: nothing is broken, the server simply
            # cannot do this right now, and the client should offer the
            # form instead of a retry loop.
            return Response(
                {"detail": unavailable.message},
                status=http.HTTP_503_SERVICE_UNAVAILABLE,
            )

        try:
            # voice.extract raises only for text that is not a sentence —
            # empty, or longer than one transaction. A sentence it cannot
            # understand comes back marked, not refused.
            read = engine.extract(
                transcription,
                today=today,
                language=language,
                currency=str(requested_currency) if requested_currency else None,
            )
        except voice.InvalidTranscription as refusal:
            return Response(
                {refusal.field: [refusal.message]},
                status=http.HTTP_400_BAD_REQUEST,
            )
        except Exception:
            # A provider's own failure must not become a stack trace in
            # someone's phone, and must not be mistaken for a refusal of
            # the input.
            log.warning(
                "voice extraction failed: provider=%s length=%d",
                engine.name,
                len(transcription),
            )
            return Response(
                {
                    "detail": "We couldn't read that just now. Please try "
                    "again, or enter the transaction yourself."
                },
                status=http.HTTP_503_SERVICE_UNAVAILABLE,
            )

        checked = validate(read, today=today)

        # Length and provider only. The sentence itself is about
        # somebody's money and does not belong in a log file.
        log.info(
            "voice extraction: provider=%s length=%d unsure=%d",
            engine.name,
            len(transcription),
            len(checked.uncertain),
        )

        return Response(_payload(checked, engine=engine))
