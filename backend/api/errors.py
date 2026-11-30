"""One shape for every failure.

DRF already returns sensible JSON for its own exceptions. This adds two
things: the domain's `InvalidTransaction` is translated into the same
field-keyed 400 a serializer produces, so a client has one error format to
parse rather than two; and an unexpected exception is logged with its stack
and answered with a flat 500 that says nothing about the inside of the
server.
"""

from __future__ import annotations

import logging

from django.http import Http404
from rest_framework import status
from rest_framework.response import Response
from rest_framework.views import exception_handler as drf_exception_handler

from lifepilot.budgets import InvalidBudget
from lifepilot.periods import InvalidPeriod
from lifepilot.savings import InvalidGoal
from lifepilot.assistant import InvalidQuestion
from lifepilot.notifications import InvalidPreference
from lifepilot.voice import InvalidTranscription
from lifepilot.services import InvalidTransaction

#: Domain refusals that name the field they are about.
#:
#: Each is raised deep in the engine, where there is no HTTP, and each
#: means the same thing at the edge: the request was understood and will
#: not be carried out, for a reason the user can act on.
FIELD_ERRORS = (
    InvalidTransaction,
    InvalidBudget,
    InvalidGoal,
    InvalidTranscription,
    InvalidQuestion,
    InvalidPreference,
    InvalidPeriod,
)

log = logging.getLogger(__name__)


def exception_handler(exc, context):
    if isinstance(exc, FIELD_ERRORS):
        return Response({exc.field: [exc.message]}, status=status.HTTP_400_BAD_REQUEST)

    response = drf_exception_handler(exc, context)
    if response is not None:
        return response

    if isinstance(exc, Http404):
        return Response({"detail": "Not found."}, status=status.HTTP_404_NOT_FOUND)

    # Anything that reaches here is a bug. The client gets a sentence; the
    # detail goes to the log, where it is useful and not public.
    log.exception("Unhandled error in %s", context.get("view"))
    return Response(
        {"detail": "Something went wrong on the server."},
        status=status.HTTP_500_INTERNAL_SERVER_ERROR,
    )
