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

import logging

from django.http import HttpResponse, StreamingHttpResponse
from rest_framework import serializers
from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from rest_framework.views import APIView

from rest_framework import status as http

from audit import trail
from audit.models import Event
from lifepilot import currencies
from lifepilot_api import quota, sealed

from . import language
from .errors import detail, refusal, refused
from .files import FileTransferThrottle
from .jobs_views import payload as job_payload
from .serializers import Refusing, validated
from .views import BadRequest, _int_param

log = logging.getLogger(__name__)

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
        # Release 2 Phase L, §6. **Null for "each currency on its own"**,
        # not an empty string: a client reads null as *not set* and would
        # read "" as a currency code it cannot find. The column stores the
        # empty string because a `CharField` default cannot be null
        # without making every read ask which absence it is looking at.
        "reporting_currency": user.reporting_currency or None,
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

    #: §6. `allow_blank` because **clearing it is the point**: going back
    #: to each-currency-on-its-own is a thing somebody does, and it is the
    #: state every account starts in.
    reporting_currency = serializers.CharField(
        max_length=3, required=False, allow_blank=True
    )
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
        changes = dict(validated(ProfilePatch, request, partial=True))

        if "preferred_currency" in changes:
            code = str(changes["preferred_currency"]).strip().upper()
            if not currencies.is_supported(code):
                # The engine's own code, rather than an `account.` copy of
                # it: a rule is worded once, and this is the same rule the
                # transaction endpoint applies to the same value.
                return refusal(request, "preferred_currency", "currency.unsupported", code=code)
            changes["preferred_currency"] = code

        if "reporting_currency" in changes:
            code = str(changes["reporting_currency"]).strip().upper()
            # Blank clears it, which is the documented way back to
            # per-currency reporting. Anything else has to be a currency
            # this server can actually convert into, refused with the same
            # engine code the transaction endpoint uses for the same rule.
            if code and not currencies.is_supported(code):
                return refusal(
                    request, "reporting_currency", "currency.unsupported", code=code
                )
            changes["reporting_currency"] = code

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

        return Response(
            {
                "created_at": found.created_at.isoformat(timespec="seconds"),
                "byte_size": found.byte_size,
                "checksum_sha256": found.checksum_sha256,
                "content_type": sealed.PLAINTEXT_CONTENT_TYPE,
                # Signed and expiring, like every other way bytes leave
                # this service — and since Stage 17 it is **this
                # service's** link rather than the store's.
                #
                # The store's own link cannot be used any more, and the
                # reason is the whole shape of the fix: the object in the
                # store is sealed, so a link that hands over the store's
                # bytes hands over an envelope. Something has to open it,
                # and the only thing that can is a request this service
                # serves.
                #
                # The capability is identical — `storage.sign_key` over
                # the same key, honoured for the same five minutes — so a
                # link still works in a browser, which is the only way
                # anybody gets the file today (R56).
                "url": (
                    "/api/v1/account/export/"
                    f"{storage.sign_key(found.storage_key)}/"
                ),
                "expires_in_seconds": storage.DEFAULT_TTL,
            }
        )


class AccountExportDownload(APIView):
    """`GET /api/v1/account/export/{token}/` — the copy itself.

    Stage 17. The one endpoint in this product that **decrypts something
    on the way out**, and it exists because the artefact is sealed in the
    store (risk R62): the bytes the store holds are an envelope, and
    something has to open it.

    ## Why it takes no credential

    Because it is the same capability `api/files.py` has served since
    Stage 2 — `storage.sign_key` over one key, signed with `SECRET_KEY`,
    refused after five minutes — and that is deliberate rather than
    convenient. A copy of your own data is not much use if the only thing
    that can fetch it is the app's HTTP client: somebody wants it in a
    file on a computer, and a link that works in a browser is how they
    get one. R56 is still open, and this at least does not make it worse.

    The exposure is exactly what it was before this stage, when the link
    went to the store instead. What changed is what is sitting at rest at
    the other end of it.

    ## Why it is not `FileDownload`

    That view serves bytes and says nothing about what they mean, which is
    the right shape for a scan and the wrong one here — it would hand over
    the envelope. It also must not learn to open envelopes, because then
    one unauthenticated endpoint could be asked to decrypt any key it is
    handed a valid token for.

    So this one checks the key names an **`AccountExport` row** before it
    opens anything. A token for a document's scan is a 404 here even
    though the signature is perfectly good, and that check is the reason
    this view can be allowed to decrypt at all.
    """

    authentication_classes: list = []
    permission_classes = [AllowAny]
    throttle_classes = [FileTransferThrottle]

    def get(self, request, token: str):
        from accounts.models import AccountExport
        from lifepilot_api import storage
        from lifepilot_api.storage import StorageRefused

        try:
            key = storage.unsign_key(token)
            owner_id = storage.owner_of(key)
        except StorageRefused as refused_link:
            log.info("An export link was refused: %s", refused_link.code)
            return detail(
                request,
                refused_link.code,
                http.HTTP_404_NOT_FOUND,
                **refused_link.params,
            )

        # Across accounts by name, and then narrowed by the owner the key
        # itself names: the only row this can reach is an export whose key
        # the caller holds a valid signature for.
        found = AccountExport.across_accounts.filter(
            storage_key=key, owner_id=owner_id
        ).first()
        if found is None:
            # A valid signature over something that is not an export — a
            # scan, a recording — or a row the retention sweep has already
            # taken. Same answer for both: there is nothing here.
            return detail(
                request, "account.export.none", http.HTTP_404_NOT_FOUND
            )

        try:
            handle = storage.provider().open(key, owner_id=owner_id)
        except StorageRefused as missing:
            return detail(
                request,
                missing.code,
                http.HTTP_404_NOT_FOUND,
                **missing.params,
            )

        # Opened a frame at a time since Stage 49 (risk R91), because the
        # artefact is framed: reading it whole here would put the memory
        # ceiling back at the one end of the journey still holding the
        # document, and this one runs in a request worker.
        pieces = sealed.opened_stream(handle, found.key_id)

        # The first frame is opened **before the response begins**, which
        # is what keeps the 409 possible: a key that is no longer
        # configured must be a status code, and a status cannot be
        # changed once bytes are on the wire.
        try:
            first = next(pieces, b"")
        except sealed.CannotOpen as unreadable:
            # The key that sealed it is no longer configured. Asking again
            # produces one sealed with a key that is, which is what the
            # sentence tells them to do.
            handle.close()
            return detail(request, unreadable.code, http.HTTP_409_CONFLICT)

        # Recorded **here**, where the bytes actually leave, rather than
        # where the link is handed out. Stage 13 put it on the metadata
        # request because that was the last point this service was
        # involved; now that the file passes through, the event can mean
        # what its name says.
        trail.record(Event.EXPORT_DOWNLOADED, user_id=owner_id, request=request)

        def document():
            # A later frame that will not open cannot happen to an object
            # written in one pass with one key, and if it ever does the
            # exception is **not** swallowed: the response ends short and
            # aborted rather than short and apparently complete, which
            # with `Content-Length` below is a failure the client can see.
            try:
                yield first
                yield from pieces
            finally:
                handle.close()

        response = StreamingHttpResponse(
            document(), content_type=sealed.PLAINTEXT_CONTENT_TYPE
        )
        # The row knows the **plaintext** size, which is exactly what is
        # being streamed, so the length is still declared — a browser gets
        # a progress bar, and a truncated download is detectable instead
        # of looking like a smaller file. `tests/test_export_frames.py`
        # holds the figure against the bytes.
        response["Content-Length"] = str(found.byte_size)
        # A name somebody can find again on their own machine, built from
        # the date and from nothing inside the file. One export per
        # account per day, so the date is what distinguishes two of them.
        stamp = found.created_at.date().isoformat()
        response["Content-Disposition"] = (
            f'attachment; filename="lifepilot-export-{stamp}.json"'
        )
        response["X-Content-Type-Options"] = "nosniff"
        response["Cache-Control"] = "private, no-store"
        return response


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
