"""The signed-in account's own profile, and its own history.

Phase 2 Stage 1. Until now there were **no account endpoints at all**: an
account existed on the server, every record belonged to one, and a client
could not read or change a single thing about it. `API_REFERENCE.md` recorded
that as deliberate, and it stopped being so the moment the app needed to know
whose quota it was spending.

## What this is for first

Signing in on a second device. `accounts.User` carries the profile fields the
app collects during onboarding — name, phone, country, currency, language —
precisely so that a second device restores what was chosen on the first
instead of asking again, and nothing could read them. That is this endpoint's
first job and the reason it comes before the features that will extend it.

## `storage` arrived in Stage 2, as promised

Stage 1 left it out because there was nothing to compute it from, and said a
field answering zero for a release is worse than an absent one — a client
caches it, draws a quota meter at 0%, and nobody notices it is a placeholder.
Stage 2 gave it documents to measure, so it is here now, computed
server-side and authoritative (§8.3): *"a client that decides locally whether
a feature is paid for is a client that can be edited."*

**`entitlements` is still absent**, for the reason `storage` was: nothing in
this product bills, no plan exists, and a `{"ocr": false}` that is false
because the feature is unbuilt rather than unpaid-for would be a lie a client
would cache. It arrives with the subscription phase.

**Export and deletion.** `POST /account/export/` and `DELETE /account/` are
strategy §7's data rights and both are real features rather than endpoints —
an export has to contain something, and a purge has to know every table that
holds a person's records. Both wait for the tables they are about. The audit
events for them (`export_requested`, `deletion_requested`) are already named
and still unraised.

## The activity trail

`GET /account/activity/` is the read side of `audit.AuditEntry`, which has
been written to since Phase 1B step 7 and never readable. *"Who opened my
shared passport?"* is the question it was built for, and an audit trail
nobody can read answers nobody's question.

Entries are owner-scoped by `audit.trail.for_owner`, which has no
all-accounts accessor on purpose — the one that would be useful to an
administrator is the one that would be useful to an attacker, and this
product has no administrator.
"""

from __future__ import annotations

from rest_framework import serializers
from rest_framework.response import Response
from rest_framework.views import APIView

from rest_framework import status as http

from audit import trail
from audit.models import Event
from lifepilot import currencies
from lifepilot_api import quota

from . import language
from .errors import detail, refusal, refused
from .jobs_views import payload as job_payload
from .serializers import Refusing
from .views import BadRequest, _int_param

#: The languages an account may choose.
#:
#: The same two the whole product speaks, and not a free string: the app,
#: the CLI, the dashboard and every refusal are complete in both and in
#: nothing else, so a third value would be a language with no words.
LANGUAGES = ("en", "sw")

#: How many entries one page of the activity trail holds.
ACTIVITY_LIMIT = 50


def profile(user) -> dict:
    """One account, as its owner reads it.

    No `id`. A client has no use for the row id — the account comes from
    the credential — and a payload that carries one invites a request body
    that carries one too, which `API_REFERENCE.md` promises will never be
    read.
    """
    documents, files, recordings = quota.counts_for(user)
    return {
        "email": user.email,
        "display_name": user.display_name,
        "phone": user.phone,
        "country": user.country,
        "preferred_currency": user.preferred_currency,
        "preferred_language": user.preferred_language,
        "created_at": user.created_at.isoformat(timespec="seconds"),
        "last_seen_at": (
            user.last_seen_at.isoformat(timespec="seconds")
            if user.last_seen_at
            else None
        ),
        # Computed and authoritative. The app draws a meter from it and
        # decides nothing.
        "storage": quota.payload(
            used=quota.used_by(user),
            limit=quota.configured_quota(),
            document_count=documents,
            file_count=files,
            recording_count=recordings,
        ),
        # `null` unless this account has asked to be deleted. On the
        # payload rather than behind an endpoint of its own, because every
        # screen that shows the account has to be able to say *this is
        # being deleted on the 23rd* — a banner nobody can draw is a grace
        # window nobody can use.
        "deletion": deletion_payload(user),
    }


class ProfilePatch(Refusing):
    """What an account may change about itself.

    Email is absent, and that is the point: the address is the identifier
    and it comes from a verified Google token. Letting a PATCH change it
    would let a client rename the account to one that belongs to somebody
    else, and the account would then answer to a credential it was never
    issued.
    """

    display_name = serializers.CharField(max_length=120, required=False, allow_blank=True)
    phone = serializers.CharField(max_length=32, required=False, allow_blank=True)
    country = serializers.CharField(max_length=2, required=False)
    preferred_currency = serializers.CharField(max_length=3, required=False)
    preferred_language = serializers.CharField(max_length=2, required=False)


class Account(APIView):
    """`GET`, `PATCH` and `DELETE /api/v1/account/`."""

    def get(self, request):
        return Response(profile(request.user))

    def delete(self, request):
        """Ask to be deleted. **Nothing is destroyed by this request.**

        Strategy §7 promises deletion, not instant deletion. This opens
        the grace window; `sweep_retention` carries the deletion out when
        the window closes, and `POST /account/restore/` cancels it until
        then.

        ## Why the account keeps working

        Because the person who asked has to be able to change their mind,
        and an account that cannot sign in cannot. `is_usable` is
        deliberately **not** false here — that is what `deleted_at` is
        for, and the purge sets it as it begins.

        Idempotent: asking twice returns the same window rather than
        restarting it, so a retried request cannot quietly extend
        somebody deadline.
        """
        from django.utils import timezone

        if request.user.deleted_at is not None:
            return detail(
                request, "account.deletion.in_progress", http.HTTP_409_CONFLICT
            )

        if request.user.deletion_requested_at is None:
            request.user.deletion_requested_at = timezone.now()
            request.user.save(update_fields=["deletion_requested_at"])
            trail.record(
                Event.DELETION_REQUESTED,
                user_id=request.user.pk,
                request=request,
            )

        return Response(profile(request.user), status=http.HTTP_202_ACCEPTED)

    def patch(self, request):
        form = ProfilePatch(data=request.data if isinstance(request.data, dict) else {})
        if not form.is_valid():
            return Response(form.errors, status=400)

        changes = dict(form.validated_data)

        if "preferred_currency" in changes:
            code = str(changes["preferred_currency"]).strip().upper()
            if not currencies.is_supported(code):
                # The engine's own code, rather than an `account.` copy of
                # it: a rule is worded once, and this is the same rule the
                # transaction endpoint applies to the same value.
                return refusal(request, "preferred_currency", "currency.unsupported", code=code)
            changes["preferred_currency"] = code

        if "preferred_language" in changes:
            tongue = str(changes["preferred_language"]).strip().lower()
            if tongue not in LANGUAGES:
                return refusal(
                    request,
                    "preferred_language",
                    "account.language.unsupported",
                    language=tongue,
                )
            changes["preferred_language"] = tongue

        if "country" in changes:
            country = str(changes["country"]).strip().upper()
            if len(country) != 2 or not country.isalpha():
                return refusal(request, "country", "account.country.invalid")
            changes["country"] = country

        if not changes:
            # Nothing to do, and nothing wrong. The profile as it stands is
            # the honest answer to "change nothing".
            return Response(profile(request.user))

        for field, value in changes.items():
            setattr(request.user, field, value)
        request.user.save(update_fields=list(changes))

        return Response(profile(request.user))


def deletion_payload(user) -> dict | None:
    """When this account asked to go, and how long it has to change its mind.

    `purge_after` is computed from the window in force rather than stored,
    so lengthening the grace period helps the people already inside it
    instead of only the next ones — and shortening it cannot move
    somebody deadline into the past, because the sweep reads the same
    window.
    """
    if user.deletion_requested_at is None:
        return None

    from lifepilot_api import retention

    window = retention.window_for("accounts")

    return {
        "requested_at": user.deletion_requested_at.isoformat(timespec="seconds"),
        "purge_after": (
            window.cutoff_from(user.deletion_requested_at).isoformat(
                timespec="seconds"
            )
            if window.enabled
            else None
        ),
        # The sweep is a timer somebody has to install (R59), so the
        # honest answer to *when* is "not before this" rather than "then".
        "can_cancel": True,
    }


class AccountExportView(APIView):
    """`POST` and `GET /api/v1/account/export/` — strategy §7, portability.

    ## Why asking and fetching are two requests

    Building the document reads every table the account owns, which is a
    job (`lifepilot_api/export_job.py`) rather than something to do inside
    a request — the directive's *long-running tasks must not block API
    requests*, and the same arrangement OCR, transcription and minutes
    already use. So `POST` queues and answers immediately, and `GET`
    reports where it got to.

    ## One copy a day

    The idempotency key is `export:<date>`, so a client that asks twice
    gets the same job back rather than a second pass over everything. A
    copy of an entire account is the most expensive read in the product
    and the most sensitive object it writes; a fresh one every tap would
    be both bills at once.
    """

    def post(self, request):
        from datetime import timezone as tz

        from django.utils import timezone
        from jobs import queue
        from jobs.models import Kind, ProcessingJob, State

        today = timezone.now().astimezone(tz.utc).date()
        key = f"export:{today.isoformat()}"

        asked_before = (
            ProcessingJob.objects.owned_by(request.user)
            .filter(idempotency_key=key)
            .exists()
        )

        try:
            job = queue.enqueue(
                owner=request.user,
                kind=Kind.EXPORT,
                idempotency_key=key,
            )
        except queue.JobRefused as refused_job:
            return detail(
                request,
                refused_job.code,
                http.HTTP_503_SERVICE_UNAVAILABLE,
                **refused_job.params,
            )

        if asked_before:
            # Asking again has to do something, the same way asking for
            # minutes again does: a failed job is retried and a queued one
            # is handed to the runner, because a job sitting at `queued` on
            # a deployment with no worker standing by is a job nothing will
            # pick up.
            if job.state == State.FAILED:
                job = queue.retry(job)
            elif job.state == State.QUEUED:
                queue.submit(job)
            job.refresh_from_db()

        trail.record(
            Event.EXPORT_REQUESTED, user_id=request.user.pk, request=request
        )

        return Response(
            {"job": job_payload(job, tongue=language.requested(request))},
            status=http.HTTP_202_ACCEPTED,
        )

    def get(self, request):
        from accounts.models import AccountExport
        from jobs.models import Kind, ProcessingJob, State
        from lifepilot_api import storage

        found = (
            AccountExport.objects.owned_by(request.user)
            .order_by("-created_at")
            .first()
        )

        if found is None:
            job = (
                ProcessingJob.objects.owned_by(request.user)
                .filter(kind=Kind.EXPORT)
                .order_by("-requested_at")
                .first()
            )
            if job is None:
                return detail(
                    request, "account.export.none", http.HTTP_404_NOT_FOUND
                )
            if job.state in (State.QUEUED, State.RUNNING):
                answer = detail(
                    request, "account.export.pending", http.HTTP_409_CONFLICT
                )
                # The same convention the transcript and the minutes use:
                # a client told to wait is told how long for.
                answer["Retry-After"] = "5"
                return answer
            return detail(
                request,
                job.failure_code or "account.export.failed",
                http.HTTP_409_CONFLICT,
            )

        trail.record(
            Event.EXPORT_DOWNLOADED, user_id=request.user.pk, request=request
        )

        return Response(
            {
                "created_at": found.created_at.isoformat(timespec="seconds"),
                "byte_size": found.byte_size,
                "checksum_sha256": found.checksum_sha256,
                "content_type": "application/json",
                # Signed and expiring, like every other way bytes leave
                # this service. An export is not a document, so this is
                # the store's own link rather than the wallet's download
                # endpoint.
                "url": storage.provider().url(
                    found.storage_key, owner_id=request.user.pk
                ),
                "expires_in_seconds": storage.DEFAULT_TTL,
            }
        )


class AccountRestore(APIView):
    """`POST /api/v1/account/restore/` — changing your mind.

    Idempotent, and deliberately not a refusal when there is nothing to
    cancel: *do not delete my account* is a sentence whose answer should
    be the account, however many times it is said.

    It stops working once the purge has begun, which is what `deleted_at`
    means. By then there is nothing left to restore.
    """

    def post(self, request):
        if request.user.deleted_at is not None:
            return detail(
                request, "account.deletion.in_progress", http.HTTP_409_CONFLICT
            )

        if request.user.deletion_requested_at is not None:
            request.user.deletion_requested_at = None
            request.user.save(update_fields=["deletion_requested_at"])
            trail.record(
                Event.DELETION_CANCELLED,
                user_id=request.user.pk,
                request=request,
            )

        return Response(profile(request.user))


class AccountActivity(APIView):
    """`GET /api/v1/account/activity/` — what has happened to this account."""

    def get(self, request):
        try:
            limit = _int_param(
                request.query_params, "limit", ACTIVITY_LIMIT, minimum=1, maximum=200
            )
        except BadRequest as error:
            return refused(request, error)

        entries = trail.for_owner(request.user.pk, limit=limit)

        return Response(
            {
                "count": len(entries),
                "limit": limit,
                "results": [_entry(entry) for entry in entries],
            }
        )


#: One entry, as its owner reads it.
#:
#: `event` is the machine value and `label` is the English, and the app
#: writes the Kiswahili from the first of those — the notification pattern
#: exactly (`docs/NOTIFICATIONS.md` §5), chosen for the same reason. An
#: entry is written once and read later, possibly after the reader has
#: switched language, so the server records *what happened* and the reader
#: decides the words.
#:
#: The alternative — eleven `audit.event.*` refusal codes looked up by a
#: name built at runtime — is also the thing `CLAUDE.md` warns against: a
#: code assembled from a variable is invisible to the test that proves
#: every code exists, so the eleven would have been unverifiable in both
#: languages at once.
def _entry(entry) -> dict:
    return {
        "event": entry.event,
        "label": _english_label(entry.event),
        "target_kind": entry.target_kind,
        "target_id": entry.target_id,
        # Only where it is the point of the entry — see `audit.trail`.
        "source_address": entry.source_address,
        "at": entry.at.isoformat(timespec="seconds"),
    }


def _english_label(event: str) -> str:
    """The event's own label, which `audit.Event` already carries.

    A server with no app attached has to be able to say what happened, the
    same way a notification carries its English sentence beside its shape.
    An event this build has never heard of reads as itself rather than as
    nothing.
    """
    return str(Event(event).label) if event in Event.values else event
