"""Who gets in, and who does not.

LifePilot is single-user, so these two questions are the same question:
authentication establishes that the caller is *the* account owner, and that
is the whole of the authorisation model. There is no `owner` column to scope
a query by because there is nobody else to scope against — which makes the
door the only thing standing between a stranger and the ledger, and worth
this many tests.
"""

import pytest
from django.test import override_settings
from rest_framework.test import APIClient

from lifepilot import db
from lifepilot.models import Transaction

#: The account every record in these tests belongs to.
#:
#: Ownership is a required argument since Phase 1B step 5 (Rule 5), so a
#: test has to name an owner like any other caller. One named constant
#: rather than a bare 1 at two hundred call sites, and the cross-account
#: tests in `test_isolation.py` pass their own ids instead.
OWNER = 1


URL = "/api/v1/transactions/"


def a_lunch() -> Transaction:
    from datetime import date

    return Transaction(
        date=date(2026, 11, 20),
        description="Lunch at Mamboz",
        amount_cents=-12000,
        category="food",
        currency="TZS",
    )


@pytest.fixture
def client_with(monkeypatch):
    """A client whose Google verifier is under the test's control."""

    def build(token: str | None, claims=None, raises=None):
        import api.authentication as auth

        def fake_verify(value: str, audience: str) -> dict:
            if raises is not None:
                raise raises
            return claims or {}

        monkeypatch.setattr(auth, "verify_google_id_token", fake_verify)

        client = APIClient()
        if token is not None:
            client.credentials(HTTP_AUTHORIZATION=f"Bearer {token}")
        return client

    return build


class TestTheDoor:
    def test_no_credentials_is_401(self, ledger_path, client_with):
        response = client_with(None).get(URL)

        assert response.status_code == 401

    def test_a_token_google_rejects_is_401(self, ledger_path, client_with):
        client = client_with("nonsense", raises=ValueError("bad signature"))

        assert client.get(URL).status_code == 401

    def test_a_verified_token_for_another_account_is_refused(
        self, ledger_path, client_with
    ):
        # The signature is valid and the account is real. It is simply not
        # this server's account, and this server belongs to one person.
        client = client_with(
            "stranger",
            claims={"email": "someone.else@gmail.com", "email_verified": True},
        )

        assert client.get(URL).status_code == 401

    def test_an_unverified_email_is_refused(self, ledger_path, client_with):
        # An unverified address proves nothing: anyone can put it on an
        # account they created a minute ago.
        client = client_with(
            "unverified",
            claims={"email": "amina.hassan@gmail.com", "email_verified": False},
        )

        assert client.get(URL).status_code == 401

    def test_the_owner_gets_in(self, ledger_path, client_with):
        client = client_with(
            "owner", claims={"email": "amina.hassan@gmail.com", "email_verified": True}
        )

        assert client.get(URL).status_code == 200

    def test_the_owner_comparison_ignores_case(self, ledger_path, client_with):
        client = client_with(
            "owner", claims={"email": "Amina.Hassan@Gmail.com", "email_verified": True}
        )

        assert client.get(URL).status_code == 200

    def test_a_non_bearer_scheme_is_not_accepted(self, ledger_path, client_with):
        client = client_with(None)
        client.credentials(HTTP_AUTHORIZATION="Basic YWRtaW46aHVudGVyMg==")

        assert client.get(URL).status_code == 401


class TestEveryEndpointIsBehindIt:
    """A door on the front and an open window at the side is not a door."""

    @pytest.mark.parametrize(
        "method,url",
        [
            ("get", URL),
            ("post", URL),
            ("get", f"{URL}1/"),
            ("patch", f"{URL}1/"),
            ("delete", f"{URL}1/"),
            ("get", "/api/v1/categories/"),
            ("get", "/api/v1/currencies/"),
        ],
    )
    def test_requires_credentials(self, ledger_path, client_with, method, url):
        client = client_with(None)

        response = getattr(client, method)(url, {}, format="json")

        assert response.status_code == 401

    def test_a_stranger_cannot_read_a_record_that_exists(
        self, ledger, client_with
    ):
        # Seeded through the database rather than the API so that the only
        # credential in play is the stranger's.
        tx_id = db.add_transaction(ledger, a_lunch(), owner_id=OWNER)

        stranger = client_with(
            "stranger",
            claims={"email": "someone.else@gmail.com", "email_verified": True},
        )

        assert stranger.get(f"{URL}{tx_id}/").status_code == 401

    def test_a_stranger_cannot_delete_a_record_that_exists(
        self, ledger, client_with
    ):
        tx_id = db.add_transaction(ledger, a_lunch(), owner_id=OWNER)

        stranger = client_with(
            "stranger",
            claims={"email": "someone.else@gmail.com", "email_verified": True},
        )
        stranger.delete(f"{URL}{tx_id}/")

        assert db.get_transaction(ledger, tx_id, owner_id=OWNER) is not None


class TestMisconfiguration:
    def test_no_configured_owner_refuses_everyone(self, ledger_path, client_with):
        # A server that has not been told whose it is must not decide that
        # the first caller with a valid Google account owns it.
        client = client_with(
            "owner", claims={"email": "amina.hassan@gmail.com", "email_verified": True}
        )

        with override_settings(LIFEPILOT_OWNER_EMAIL=""):
            assert client.get(URL).status_code == 401

    def test_no_configured_audience_refuses_google_tokens(
        self, ledger_path, client_with
    ):
        # Without an audience there is nothing to check a token against,
        # and an unchecked ID token is any app's ID token.
        client = client_with(
            "owner", claims={"email": "amina.hassan@gmail.com", "email_verified": True}
        )

        with override_settings(GOOGLE_SERVER_CLIENT_ID=""):
            assert client.get(URL).status_code == 401


class TestTheStaticToken:
    """For scripts on the home server. Off unless configured."""

    def test_is_off_by_default(self, ledger_path, client_with):
        client = client_with("some-token", raises=ValueError("not a google token"))

        with override_settings(LIFEPILOT_API_TOKEN=""):
            assert client.get(URL).status_code == 401

    def test_lets_a_script_in_when_configured(self, ledger_path, client_with):
        client = client_with("script-token", raises=ValueError("not a google token"))

        with override_settings(LIFEPILOT_API_TOKEN="script-token"):
            assert client.get(URL).status_code == 200

    def test_the_wrong_static_token_is_still_refused(self, ledger_path, client_with):
        client = client_with("guess", raises=ValueError("not a google token"))

        with override_settings(LIFEPILOT_API_TOKEN="script-token"):
            assert client.get(URL).status_code == 401


class TestHealth:
    def test_is_answerable_without_credentials(self, ledger_path, client_with):
        # So the app can tell "the server is down" from "your sign-in
        # expired" — two problems with different answers for the user.
        response = client_with(None).get("/api/v1/health/")

        assert response.status_code == 200
        assert response.json()["status"] == "ok"

    def test_says_nothing_about_the_account_or_the_data(
        self, ledger_path, client_with
    ):
        body = client_with(None).get("/api/v1/health/").json()

        assert "amina" not in str(body).lower()
        assert set(body) == {"status", "version", "google_sign_in", "owner_configured"}


class TestOpenRegistration:
    """`LIFEPILOT_REGISTRATION=open`: anybody Google vouches for.

    The policy decides **admission only**. Each test below is one of the
    things it must *not* relax, because open registration is the setting
    where getting any of them wrong stops being theoretical: with the gate
    shut, a stranger never reached the code these guard.
    """

    def test_the_default_policy_is_still_closed(self):
        # The shipped default is what a deployment gets when it says
        # nothing, and D50's decision was that saying nothing means
        # single-user. Opening registration has to be deliberate.
        from django.conf import settings

        assert settings.LIFEPILOT_REGISTRATION == "owner"

    @override_settings(LIFEPILOT_REGISTRATION="open")
    def test_a_stranger_gets_their_own_account(self, ledger_path, client_with):
        client = client_with(
            "stranger",
            claims={"email": "someone.else@gmail.com", "email_verified": True},
        )

        assert client.get(URL).status_code == 200

    @override_settings(LIFEPILOT_REGISTRATION="open")
    def test_an_unverified_email_is_still_refused(self, ledger_path, client_with):
        # The one that would make open registration unsafe rather than
        # merely permissive: an unverified address can be anybody's, so
        # admitting it would let a stranger claim somebody else's.
        client = client_with(
            "unverified",
            claims={"email": "someone.else@gmail.com", "email_verified": False},
        )

        assert client.get(URL).status_code == 401

    @override_settings(LIFEPILOT_REGISTRATION="open")
    def test_a_token_google_rejects_is_still_refused(self, ledger_path, client_with):
        # Open registration trusts Google's verdict; it does not replace it.
        client = client_with("forged", raises=ValueError("bad signature"))

        assert client.get(URL).status_code == 401

    @override_settings(LIFEPILOT_REGISTRATION="open")
    def test_the_owner_still_gets_in(self, ledger_path, client_with):
        # Opening the door must not close it on the person it was open for.
        client = client_with(
            "owner",
            claims={"email": "amina.hassan@gmail.com", "email_verified": True},
        )

        assert client.get(URL).status_code == 200

    @override_settings(LIFEPILOT_REGISTRATION="open", LIFEPILOT_OWNER_EMAIL="")
    def test_no_configured_owner_does_not_block_open_registration(
        self, ledger_path, client_with
    ):
        # `owner` mode refuses everyone without an owner, deliberately. In
        # `open` mode there is no owner to be missing for a Google caller,
        # so that refusal must not fire — it would be a server that cannot
        # be used and does not say why.
        client = client_with(
            "stranger",
            claims={"email": "someone.else@gmail.com", "email_verified": True},
        )

        assert client.get(URL).status_code == 200

    @override_settings(LIFEPILOT_REGISTRATION="opne")
    def test_an_unrecognised_policy_refuses_everyone(self, ledger_path, client_with):
        # Not treated as the closed policy. A typo that silently meant
        # `owner` would keep every new person out while looking, to the
        # operator who set it, like a server with registration switched on.
        client = client_with(
            "owner",
            claims={"email": "amina.hassan@gmail.com", "email_verified": True},
        )

        assert client.get(URL).status_code == 401
