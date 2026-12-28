"""Who is calling.

## There is a user table now

Decision D4 — no users table, because LifePilot was single-user — was
reversed by D11. Authentication's job has changed with it: the question is
no longer *"is this the owner?"* but *"which account is this?"*, and the
answer is a row.

`accounts.User.objects.for_google_claims` resolves a verified token to that
row, creating it on a first sign-in. Nothing else about the verification
changed: the signature, the expiry, the issuer and the audience are checked
exactly as before, and the claims only reach the account lookup once they
have passed.

## The owner gate is still here, and that is deliberate

Step 3 builds identity. Step 5 threads ownership through the engine so that
a query is scoped to the account that asked. **Between those two steps, an
account that is not the owner's must not be let in** — not because the
roadmap says so, but because there is nowhere yet for a second account's
records to live. Every finance query still reads the whole ledger, so
admitting a second user before step 5 would show them the first user's
money.

So `LIFEPILOT_OWNER_EMAIL` keeps refusing everyone else, and this file is
one of the two that step 5 revisits (`permissions.py` is the other). The
difference from before is underneath: the owner now *has* an account, with
a primary key that step 4's `user_id` column can point at.

## Two ways in

**A Google ID token** is the real one, and the one the Android app uses. It
is verified against Google's public keys on every request: signature,
expiry, issuer, and — the part that is easy to leave out and fatal to leave
out — the audience. An ID token is addressed to a particular OAuth client,
and a token minted for some other app would otherwise sail through.

**A static bearer token** exists for scripts and `curl` on the home server,
and is off unless `LIFEPILOT_API_TOKEN` is set. It is compared with
`secrets.compare_digest`, so the comparison takes the same time whatever the
first wrong byte is. It is deliberately the weaker path: a long-lived shared
secret cannot be revoked per device and does not expire.
"""

from __future__ import annotations

import logging
import secrets
from datetime import timedelta

from django.conf import settings
from django.utils import timezone
from rest_framework import authentication, exceptions

from lifepilot import refusals

from . import language

log = logging.getLogger(__name__)

#: How stale `last_seen_at` is allowed to get before it is rewritten. An
#: hour is fine for "is this account in use"; a write per request is not.
SEEN_INTERVAL = timedelta(hours=1)

#: How often one address can add a refused sign-in to the owner's trail.
#:
#: The caller decides how many refusals happen, so without a ceiling the
#: caller decides how long the owner's trail is. See `refusal_recorded`.
REFUSAL_INTERVAL = timedelta(hours=1)


def accounts():
    """The user model, imported late.

    `django.setup()` has to have run before a model class can be imported,
    and this module is imported while DRF is reading its settings. A
    module-level import would be a circular one.
    """
    from django.contrib.auth import get_user_model

    return get_user_model()


def touch(user) -> None:
    """Record that the account was seen, without a write per request.

    `last_seen_at` is worth having — it answers "is this account still in
    use" before a purge, and it is the only activity signal the service
    keeps. It is not worth an UPDATE on every request, so the write happens
    at most once an hour and never blocks the response.
    """
    now = timezone.now()
    if user.last_seen_at is not None and (now - user.last_seen_at) < SEEN_INTERVAL:
        return
    user.last_seen_at = now
    user.save(update_fields=["last_seen_at"])


def permitted_to_sign_in(email: str, tongue: str, *, request=None) -> None:
    """The registration gate: who may have an account on this server.

    Reads `settings.LIFEPILOT_REGISTRATION`, which is one of two policies:

    - **`owner`** (the default): raises unless [email] is the configured
      owner's — one account per installation, by configuration.
    - **`open`**: admits any Google account, each getting its own account
      on first sign-in.

    ## This is a decision, not an unfinished job

    It was a blocker until 2026-12-07 and it is not one now. Phase 1B
    finished the work it was waiting on:

    - **step 5** scoped every query to the calling account, held per
      endpoint by `tests/test_isolation.py`;
    - **step 5a** fixed the three write-side constraints that were still
      single-user (decision D40) — a second account's identical transaction
      no longer vanishes, two accounts can hold the same rule, and
      preferences are per account.

    D50 (2026-12-07) kept the gate shut because **registration policy is a
    product decision**, not because opening it would break the scoping. It
    is now a *configured* decision rather than a compiled-in one, and the
    default is unchanged: a deployment that says nothing stays single-user.

    ## What `open` does and does not relax

    It decides **admission only**. Everything the caller still has to get
    past is in `GoogleIDTokenAuthentication` above and is unchanged:

    - the token is verified (signature, audience, expiry) by Google's own
      library, so an address cannot simply be asserted;
    - **`email_verified` must be true** — without it, anybody could claim
      anybody's address, which is the one failure that would make open
      registration unsafe rather than merely permissive;
    - a *second* Google identity presenting an address that already belongs
      to an account is refused (`AccountConflict`), so an account cannot be
      taken over by re-registering its address;
    - `_usable_or_refused` still refuses a deactivated or deleting account.

    And it relaxes nothing about **scoping**: ownership is a required
    keyword argument through the engine (Rule 5) and `OwnedManager` has no
    unscoped accessor, so two accounts admitted here still cannot read each
    other's records. `tests/test_isolation.py` drives exactly that, and
    since this change it drives it under the real gate in `open` mode
    rather than only under a stood-down one.

    ## Why it is a named function

    So the one place that decides who may have an account is one grep away
    rather than four lines inside an authenticator — and so
    `tests/test_isolation.py` can replace it to drive two accounts against
    the scoping, which has to stay correct whether or not anybody is
    admitted to use it.
    """
    policy = settings.LIFEPILOT_REGISTRATION
    if policy not in settings.REGISTRATION_POLICIES:
        # Not treated as the closed policy: a misspelt value that quietly
        # meant `owner` would keep every new person out while looking to
        # its operator like a server with registration switched on.
        log.error(
            "LIFEPILOT_REGISTRATION is %r, which is not one of %s: "
            "refusing every sign-in",
            policy,
            ", ".join(settings.REGISTRATION_POLICIES),
        )
        raise exceptions.AuthenticationFailed(
            refusals.written("auth.registration.unknown", tongue)
        )

    if policy == "open":
        # Any verified Google address. Nothing is recorded here: a first
        # sign-in is audited as `account_created` by the caller, which is
        # the moment an account actually comes into existence.
        return

    owner = settings.LIFEPILOT_OWNER_EMAIL
    if not owner:
        log.error("LIFEPILOT_OWNER_EMAIL is unset: refusing every request")
        raise exceptions.AuthenticationFailed(
            refusals.written("auth.owner.unset", tongue)
        )

    if email != owner:
        # Deliberately the same message as a bad token. Telling a stranger
        # "that account is valid, just not the right one" confirms which
        # address the server belongs to.
        log.info("Refused a verified token for a different account")
        # Recorded here rather than at the call site, so that the policy
        # and the record of enforcing it cannot be separated by a future
        # caller who forgets the second half (Stage 30).
        refusal_recorded(request)
        raise exceptions.AuthenticationFailed(
            refusals.written("auth.not_authorised", tongue)
        )


def audited(event: str, *, user_id: int, request=None) -> None:
    """Record an event, importing the trail late.

    `api.authentication` is imported while DRF reads its settings, before
    `django.setup()` has finished, so a module-level import of a model
    would be circular — the same reason `accounts()` exists above. It is
    also why the events here are **spelled as strings** while every other
    module names `Event.…`: the enum lives on a model module.

    `trail.record` swallows a failed write, so a full disk must not turn
    somebody's sign-in into a 500. It does **raise** for an event name it
    does not recognise, which is the one way this function can fail — so
    `tests/test_audit.py::TestTheVocabulary` reads these call sites and
    fails the build on a name the catalogue has never heard of, rather
    than leaving a typo here to be discovered as a 500 at a sign-in.
    """
    from audit import trail

    trail.record(event, user_id=user_id, request=request)


def refusal_recorded(request=None) -> None:
    """Record that somebody else's verified token was turned away.

    Phase 2 Stage 30. `Event.SIGN_IN_REFUSED` has existed since Phase 1B
    step 7, and `trail.ADDRESS_MATTERS` has named it since the same day as
    one of the two events *where the caller's address is the point of the
    entry* — and **nothing ever wrote it**. So the most security-bearing
    thing this server does, refusing a verified Google account that is not
    the owner's, left no record anywhere a person could read: not in the
    trail, not in the export, nowhere but a log line on the host.

    Three decisions in it, and each is about what *not* to keep:

    * the entry goes on the **owner's** trail, because the owner is whom
      it concerns and the stranger has no account here;
    * it carries the caller's address and **nothing else**. The attempted
      email is deliberately not stored: `audit.AuditEntry` has no
      free-text column on purpose, and a stranger's address is a third
      party's personal data that this account has no reason to hold;
    * it is skipped when no owner account exists yet, because a trail
      belongs to an account and there is nothing to attach it to. A
      server nobody has ever signed in to records nothing about the
      people knocking on it.

    ## One an hour, per address

    A refusal is caused by whoever is calling, which means the caller
    decides how many rows get written. Somebody looping over tokens could
    otherwise fill the owner's trail — and the trail is the thing that
    has to stay readable for the attempt to be worth recording at all.

    So the same address is recorded at most once an hour, the way `touch`
    rewrites `last_seen_at` at most once an hour: enough to answer *is
    somebody trying*, and bounded whatever the caller does. The honest
    cost is that attempts eleven through a thousand in the same hour from
    the same address are not individually counted.

    ## It reverses a decision from Phase 1B step 7

    That step wrote the event, named it in `ADDRESS_MATTERS`, and then
    added a test that nothing may be recorded: *"a stranger's attempt
    must not appear in the owner's trail… the owner did nothing."* The
    argument treats the trail as a record of the owner's **actions**, and
    it is not one — `SHARE_RESOLVED`, the other half of that same
    frozenset, records **somebody else** opening a document the owner
    shared, because that is an event concerning the account. A stranger
    presenting a verified token for this installation is the same kind of
    event, and it is the one a person most wants to know about.

    What survives from the original decision is the half that was right:
    the attempted **email** is still not stored.
    """
    owner = settings.LIFEPILOT_OWNER_EMAIL
    if not owner:
        return

    holder = (
        accounts().objects.filter(email=owner).values_list("pk", flat=True).first()
    )
    if holder is None:
        return

    from audit import trail
    from audit.models import AuditEntry, Event

    address = trail.address_of(request)
    since = timezone.now() - REFUSAL_INTERVAL
    # `objects` because `AuditEntry` holds `user_id` as a plain column
    # rather than a relation — an entry has to survive the row it
    # describes — so it has no `OwnedManager` and this filter is the
    # scoping, written out.
    already = AuditEntry.objects.filter(
        user_id=holder,
        event=Event.SIGN_IN_REFUSED,
        source_address=address,
        at__gte=since,
    ).exists()
    if already:
        return

    audited("sign_in_refused", user_id=holder, request=request)


def _usable_or_refused(user, tongue: str):
    """Refuse an account that exists but may not be used."""
    if not user.is_usable:
        log.info("Refused a valid token for an account that is not usable")
        raise exceptions.AuthenticationFailed(
            refusals.written("auth.account.inactive", tongue)
        )
    return user


def verify_google_id_token(token: str, audience: str) -> dict:
    """Verify [token] against Google and return its claims.

    Split out as a module-level function so a test can replace it without a
    network call and without a real Google account. Everything it does —
    fetching Google's keys, checking the signature, the expiry, the issuer
    and the audience — belongs to the library; the value of wrapping it is
    the seam.
    """
    from google.auth.transport import requests as google_requests
    from google.oauth2 import id_token as google_id_token

    return google_id_token.verify_oauth2_token(
        token, google_requests.Request(), audience=audience
    )


def _bearer(request) -> str | None:
    header = authentication.get_authorization_header(request).decode("latin-1")
    if not header:
        return None
    scheme, _, value = header.partition(" ")
    if scheme.lower() != "bearer":
        return None
    return value.strip() or None


class GoogleIDTokenAuthentication(authentication.BaseAuthentication):
    """`Authorization: Bearer <google id token>`."""

    keyword = "Bearer"

    def authenticate(self, request):
        token = _bearer(request)
        if token is None:
            return None

        # The door answers in the language of the knock. There is no
        # profile to consult yet — that is the point of the door — so
        # the header is the only thing there is to go on.
        tongue = language.requested(request)

        audience = settings.GOOGLE_SERVER_CLIENT_ID
        if not audience:
            # No audience configured means no token can be checked properly.
            # Returning None here would hand the request to the next
            # authenticator, and an unconfigured server would quietly accept
            # whatever that one allowed. Better to say what is wrong.
            log.warning("Google sign-in is not configured: GOOGLE_SERVER_CLIENT_ID is unset")
            return None

        try:
            claims = verify_google_id_token(token, audience)
        except Exception as error:  # the library raises several types
            # The token itself is never logged: it is a live credential for
            # the duration of its validity.
            log.info("Rejected a Google token: %s", type(error).__name__)
            raise exceptions.AuthenticationFailed(
                refusals.written("auth.token.invalid", tongue)
            )

        email = str(claims.get("email", "")).strip().lower()
        if not email or not claims.get("email_verified"):
            raise exceptions.AuthenticationFailed(
                refusals.written("auth.email.unverified", tongue)
            )

        permitted_to_sign_in(email, tongue, request=request)

        # Only now, with the token verified and the account authorised, do
        # the claims reach the database.
        from accounts.models import AccountConflict

        # Read before the lookup, which creates the row on a first sign-in:
        # afterwards there is no way to tell the two apart.
        existing = accounts().objects.filter(email=email).exists()

        try:
            user = accounts().objects.for_google_claims(claims)
        except AccountConflict:
            # A second Google identity presenting an address that already
            # belongs to an account. Refused with the same message as any
            # other unauthorised token: the caller learns nothing about who
            # holds the address.
            log.warning("Refused a token whose address belongs to another identity")
            # The same event as the wrong-account refusal, and the more
            # alarming of the two: a different Google identity presenting
            # the owner's own address.
            refusal_recorded(request)
            raise exceptions.AuthenticationFailed(
                refusals.written("auth.not_authorised", tongue)
            )
        _usable_or_refused(user, tongue)
        touch(user)

        # Recorded after the account is known to be usable, so a refused
        # sign-in is not filed as a successful one. `existing` was read
        # before `for_google_claims`, which creates the row.
        if not existing:
            audited("account_created", user_id=user.pk, request=request)
        audited("signed_in", user_id=user.pk, request=request)
        return (user, token)


class StaticTokenAuthentication(authentication.BaseAuthentication):
    """`Authorization: Bearer <LIFEPILOT_API_TOKEN>`, when one is configured."""

    def authenticate(self, request):
        configured = settings.LIFEPILOT_API_TOKEN
        if not configured:
            return None

        token = _bearer(request)
        if token is None:
            return None

        if not secrets.compare_digest(token, configured):
            # Not an error: the Google authenticator above may have already
            # declined this token, and this one declining it too should
            # produce the single 401 the view layer raises, not a louder
            # one that leaks which path was closer to succeeding.
            return None

        # The static token is the owner's, by definition — it is a secret
        # the owner put in the environment. It resolves to the owner's
        # account, created on first use so that a script run before the
        # first sign-in still writes against a real account rather than
        # against nobody.
        owner = settings.LIFEPILOT_OWNER_EMAIL or "owner@localhost"
        model = accounts()
        user = model.objects.filter(email=owner).first()
        if user is None:
            user = model.objects.create_user(email=owner)
        tongue = language.requested(request)
        _usable_or_refused(user, tongue)
        touch(user)
        return (user, token)

    def authenticate_header(self, request) -> str:
        # Makes DRF answer 401 rather than 403 for an unauthenticated
        # request, which is the honest status when credentials are missing.
        return 'Bearer realm="api"'
