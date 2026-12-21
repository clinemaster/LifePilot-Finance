"""One shape for every failure, in the language that asked.

DRF already returns sensible JSON for its own exceptions. This adds
three things: the domain's `InvalidTransaction` is translated into the
same field-keyed 400 a serializer produces, so a client has one error
format to parse rather than two; an unexpected exception is logged with
its stack and answered with a flat 500 that says nothing about the
inside of the server; and every sentence on the way out is written in
the language the request asked for.

## Why the words are chosen here

A refusal is decided deep — `savings.py` knows a past target date
cannot become a goal — and read at the edge. Only the edge knows who is
reading. So the engine raises a *code* and its parts
(`lifepilot.refusals`), and this module turns that into words using
`Accept-Language`. It is the same split Phase 19 made for notifications:
the engine states the shape, the reader's language decides the words.

## Why the response shape did not change

A refusal still arrives as `{"field": ["sentence"]}`. Sending the code
alongside it was tempting — the app could then word its own — but the
app would have to know every rule the engine enforces to do that, and
two copies of a rule is one copy too many. The server knows the rule,
so the server writes the sentence.
"""

from __future__ import annotations

import logging

from django.http import Http404
from rest_framework import status
from rest_framework.exceptions import ErrorDetail, Throttled
from rest_framework.response import Response
from rest_framework.views import exception_handler as drf_exception_handler

from lifepilot import refusals
from lifepilot.budgets import InvalidBudget
from lifepilot.periods import InvalidPeriod
from lifepilot.categories import InvalidCategory
from lifepilot.recurrence import InvalidSchedule
from lifepilot.savings import InvalidGoal
from lifepilot.assistant import InvalidQuestion
from lifepilot.notifications import InvalidPreference
from lifepilot.exchange import InvalidRate
from lifepilot.positions import InvalidPosition
from lifepilot.statements import InvalidStatement
from lifepilot_api.documents import ExportUnavailable
from lifepilot_api.rates import RateUnavailable
from lifepilot.voice import InvalidTranscription
from lifepilot.services import InvalidTransaction

from . import language

#: Domain refusals that name the field they are about.
#:
#: Each is raised deep in the engine, where there is no HTTP, and each
#: means the same thing at the edge: the request was understood and will
#: not be carried out, for a reason the user can act on.
#: Every engine refusal that names a field, listed so the handler can
#: turn it into a field-keyed 400 in the reader's language.
#:
#: Named one by one rather than caught as `refusals.Refused`, because the
#: base class is also raised for things that are not about a field. The
#: cost of that is a gap nobody notices: a new subclass that is missing
#: here does not answer in English -- it answers **500**, which is how
#: Phase C found `InvalidSchedule` absent. So
#: `tests/test_api_refusals.py` walks `Refused.__subclasses__()` and
#: fails the build on one this tuple does not name.
FIELD_ERRORS = (
    InvalidTransaction,
    InvalidBudget,
    InvalidGoal,
    InvalidTranscription,
    InvalidQuestion,
    InvalidPreference,
    InvalidPeriod,
    InvalidSchedule,
    InvalidCategory,
    InvalidPosition,
    # Release 2 Phase J. A rate is not a position -- the same refusal
    # shape raised about a different subject -- so it gets its own class
    # and has to be named here too. `TestEveryRefusalReachesTheEdge` is
    # what caught its absence, which is the gate doing exactly what
    # `InvalidSchedule` taught it to do: a refusal the handler does not
    # know about answers 500.
    InvalidRate,
    # Release 2 Phase K. A statement is not a position and not a rate --
    # the same refusal shape about a third subject, so it is named here
    # too. A refusal the handler does not know about answers 500.
    InvalidStatement,
    # A writer this server does not have. The remedy is an operator's
    # rather than a user's, which is why it is its own class -- and it is
    # named here so the answer is a sentence in the reader's language
    # rather than a 500 from the middle of a render.
    ExportUnavailable,
    # Release 2 Phase L, §5. A rate that could not be fetched is a
    # field refusal with a way forward in it -- *record one yourself
    # and it will be used* -- not a 500 and not a silent guess.
    RateUnavailable,
)

#: What DRF calls its own refusals, and what this project calls them.
#:
#: Every `ErrorDetail` DRF produces carries a `code`. Mapping by code
#: rather than by text means a Django or DRF upgrade that rewords a
#: message cannot quietly turn a Kiswahili sentence back into English —
#: it would have to change the code, which a test would catch.
#:
#: Three codes are missing on purpose. `max_length` needs a number, and
#: `invalid` on a date field means something different from `invalid` on
#: an integer one, and `invalid_choice` has to quote the value it
#: refused — all three need the form that raised them, so
#: `serializers.Refusing` words those and stamps its own code on them.
#: An unrecognised code is left exactly as it came, which is how a
#: message this project has already written passes through untouched.
DRF_CODES = {
    "required": "field.required",
    "null": "field.null",
    "blank": "field.blank",
    "invalid": "field.invalid",
    "not_found": "not_found",
    "method_not_allowed": "method.not_allowed",
    "not_authenticated": "not_authenticated",
    # `IsAccountOwner` is the only permission class in the project, so a
    # `permission_denied` here always means that one thing. The generic
    # wording stays in the catalogue for the day that stops being true.
    "permission_denied": "auth.wrong_account",
    # Reworded to `throttled.wait` when the exception says how long,
    # which DRF's own English always does and `_parts_of` recovers.
    "throttled": "throttled",
    "unsupported_media_type": "unsupported_media_type",
    "parse_error": "parse_error",
}

#: The same refusal, worded for when its parts are known.
#:
#: DRF's English throttle message always says how long to wait, and
#: dropping that from the Kiswahili would make the Kiswahili the worse
#: of the two.
WITH_PARTS = {"throttled": "throttled.wait"}

log = logging.getLogger(__name__)


def refused(request, error, *, status_code: int = status.HTTP_400_BAD_REQUEST):
    """A domain or query refusal, as the field-keyed 400 clients expect."""
    return Response(
        {error.field: [error.worded(language.requested(request))]},
        status=status_code,
    )


def refusal(request, field: str, code: str, /, **params):
    """The same, for a refusal a view decides on the spot.

    Saves a view inventing an exception to raise and catch one line
    later, which is what the inline `Response({...})` sites used to do
    with an f-string.
    """
    return Response(
        {field: [refusals.written(code, language.requested(request), **params)]},
        status=status.HTTP_400_BAD_REQUEST,
    )


def detail(request, code: str, status_code: int, /, **params):
    """A failure with no field to blame: 404, 500, a provider that is down.

    ## Why the code travels as well as the sentence

    Added in Phase 2 Stage 11, and additively: `detail` is the sentence
    and has always been, and `code` sits beside it.

    Almost every refusal in this product needs one thing from a client —
    *show this*. A handful need the client to do something **different**,
    and Module C has three of them: a transcript that is not ready means
    keep polling, one that never will means stop and offer nothing, and
    minutes asked for before a transcription means offer to transcribe.
    Those are three different screens, not three different sentences.

    The app had no way to tell them apart. The first version of
    `ApiMeetingsRepository` matched on **phrases from the sentence in both
    languages**, which is a second copy of the refusal catalogue living in
    Dart — the exact thing `CLAUDE.md` forbids, and one that would break
    the next time somebody improved a wording.

    So the code comes down the wire. It is the server's internal name and
    there is nothing sensitive in it; what it replaces is a client reading
    prose to work out what happened.
    """
    return Response(
        {
            "detail": refusals.written(code, language.requested(request), **params),
            "code": code,
        },
        status=status_code,
    )


def _reworded(payload, tongue: str, parts: dict | None = None):
    """Walk a DRF error body, rewriting each message by its code.

    DRF nests: a body is a dict of field names, a list of messages, or a
    bare `ErrorDetail`, and a nested serializer makes it all three at
    once. Anything that is not an `ErrorDetail`, and any code this does
    not recognise, is left exactly as it came — a message already
    written from this project's own catalogue has nothing left to
    translate, and re-translating it would lose the parts the form
    filled in.
    """
    if isinstance(payload, ErrorDetail):
        code = DRF_CODES.get(payload.code)
        if code is None:
            return payload
        if parts and code in WITH_PARTS:
            code = WITH_PARTS[code]
        return ErrorDetail(
            refusals.written(code, tongue, **(parts or {})), code=payload.code
        )
    if isinstance(payload, dict):
        return {key: _reworded(value, tongue, parts) for key, value in payload.items()}
    if isinstance(payload, list):
        return [_reworded(item, tongue, parts) for item in payload]
    return payload


def _parts_of(exc) -> dict:
    """Anything in the exception that its sentence needs.

    Only `Throttled` has any: how long to wait. It is on the exception
    and not on the `ErrorDetail`, which is why it has to be collected
    here rather than inside the walk.
    """
    if isinstance(exc, Throttled) and exc.wait is not None:
        return {"seconds": int(exc.wait)}
    return {}


def exception_handler(exc, context):
    request = context.get("request")
    tongue = language.requested(request) if request is not None else refusals.ENGLISH

    if isinstance(exc, FIELD_ERRORS):
        return Response(
            {exc.field: [exc.worded(tongue)]}, status=status.HTTP_400_BAD_REQUEST
        )

    response = drf_exception_handler(exc, context)
    if response is not None:
        # Everything DRF refuses on our behalf — a wrong method, a
        # missing field, an unparseable body, a throttle — passes
        # through here, which is the only place that sees all of them.
        if tongue != refusals.ENGLISH:
            response.data = _reworded(response.data, tongue, _parts_of(exc))
        return response

    if isinstance(exc, Http404):
        return Response(
            {"detail": refusals.written("not_found", tongue)},
            status=status.HTTP_404_NOT_FOUND,
        )

    # Anything that reaches here is a bug. The client gets a sentence; the
    # detail goes to the log, where it is useful and not public.
    log.exception("Unhandled error in %s", context.get("view"))
    return Response(
        {"detail": refusals.written("server_error", tongue)},
        status=status.HTTP_500_INTERNAL_SERVER_ERROR,
    )
