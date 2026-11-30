"""Who is calling, and whether they are the account owner.

## Why there is no user table

LifePilot is a single-user product (decision D4, 2026-11-26). There is one
person, one ledger, and no concept of sharing — so a users table would hold
exactly one row whose only job is to be joined against every query. What
authentication has to establish here is not *which* user is calling but
whether the caller is *the* user.

That makes the check a comparison against one configured email address, and
it makes authentication and authorisation the same step: a correctly signed
Google token belonging to somebody else is a valid token for the wrong
person, and is refused.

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
from dataclasses import dataclass

from django.conf import settings
from rest_framework import authentication, exceptions

from lifepilot import refusals

from . import language

log = logging.getLogger(__name__)


@dataclass(frozen=True, slots=True)
class AccountOwner:
    """The one person this installation belongs to.

    Stands in for `django.contrib.auth`'s user without a database behind
    it. DRF only asks two things of `request.user` — whether it is
    authenticated, and how to print it — so that is all this provides.
    """

    email: str

    #: "google" or "token". Useful in a log line when working out which way
    #: a request got in.
    method: str

    #: The Google subject id, when there is one. Stable per account.
    subject: str = ""

    display_name: str = ""

    @property
    def is_authenticated(self) -> bool:
        return True

    @property
    def is_anonymous(self) -> bool:
        return False

    def __str__(self) -> str:
        return self.email or self.method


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

        owner = settings.LIFEPILOT_OWNER_EMAIL
        if not owner:
            log.error("LIFEPILOT_OWNER_EMAIL is unset: refusing every request")
            raise exceptions.AuthenticationFailed(
                refusals.written("auth.owner.unset", tongue)
            )

        if email != owner:
            # Deliberately the same message as a bad token. Telling a
            # stranger "that account is valid, just not the right one"
            # confirms which address the server belongs to.
            log.info("Refused a verified token for a different account")
            raise exceptions.AuthenticationFailed(
                refusals.written("auth.not_authorised", tongue)
            )

        user = AccountOwner(
            email=email,
            method="google",
            subject=str(claims.get("sub", "")),
            display_name=str(claims.get("name", "")),
        )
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

        owner = settings.LIFEPILOT_OWNER_EMAIL or "owner@localhost"
        return (AccountOwner(email=owner, method="token"), token)

    def authenticate_header(self, request) -> str:
        # Makes DRF answer 401 rather than 403 for an unauthenticated
        # request, which is the honest status when credentials are missing.
        return 'Bearer realm="api"'
