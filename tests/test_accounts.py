"""Identity: the user model, and what a Google token resolves to.

Phase 1B step 3. The behaviours pinned here are the ones a later step would
otherwise break quietly:

- an email that differs only in case must not produce a second account, and
  a second account would present as an empty ledger rather than as an error;
- the Google subject id is the join key, not the address, because an address
  can be reassigned to a different person;
- the owner gate still refuses everyone else, which between step 3 and step 5
  is a safety property and not a formality (see §4).
"""

from __future__ import annotations

import pytest

from lifepilot import refusals


def users():
    from django.contrib.auth import get_user_model

    return get_user_model()


@pytest.fixture
def model(ledger_path):
    """The user model, against this test's own database."""
    return users()


# --- the model ------------------------------------------------------------


def test_an_account_is_created_with_sensible_defaults(model):
    user = model.objects.create_user(email="amina.hassan@gmail.com")

    assert user.pk is not None
    assert user.email == "amina.hassan@gmail.com"
    assert user.country == "TZ"
    assert user.preferred_currency == "TZS"
    assert user.preferred_language == "en"
    assert user.is_active is True
    assert user.deleted_at is None
    assert user.is_usable is True


def test_an_account_has_no_usable_password(model):
    """Google Sign-In is the only credential.

    `AbstractBaseUser` carries the column; nothing may ever authenticate
    against it. `set_unusable_password` stores a value no hash matches.
    """
    user = model.objects.create_user(email="amina.hassan@gmail.com")

    assert user.has_usable_password() is False
    assert user.check_password("") is False
    assert user.check_password("hunter2") is False


def test_the_whole_address_is_folded_not_just_the_domain(model):
    """Django folds only the domain by default, which is wrong here.

    Google treats the address case-insensitively and is the only issuer of
    credentials, so `Amina@…` and `amina@…` are one person. Left unfolded,
    the same person signing in from a client that capitalises differently
    gets a second account — and a second account looks like an empty
    ledger, not like a bug.
    """
    user = model.objects.create_user(email="  Amina.Hassan@Gmail.COM ")

    assert user.email == "amina.hassan@gmail.com"


def test_an_account_needs_an_address(model):
    with pytest.raises(ValueError):
        model.objects.create_user(email="")


def test_an_email_is_unique(model):
    from django.db import IntegrityError

    model.objects.create_user(email="amina.hassan@gmail.com")
    with pytest.raises(IntegrityError):
        model.objects.create_user(email="amina.hassan@gmail.com")


def test_a_deactivated_account_is_not_usable(model):
    user = model.objects.create_user(email="amina.hassan@gmail.com", is_active=False)
    assert user.is_usable is False


def test_an_account_awaiting_deletion_is_not_usable(model):
    from django.utils import timezone

    user = model.objects.create_user(email="amina.hassan@gmail.com")
    user.deleted_at = timezone.now()
    assert user.is_usable is False


def test_an_account_prints_as_its_address(model):
    user = model.objects.create_user(email="amina.hassan@gmail.com")
    assert str(user) == "amina.hassan@gmail.com"


# --- resolving a Google token to an account -------------------------------


def claims(email="amina.hassan@gmail.com", sub="google-uid-1", name="Amina"):
    return {"email": email, "email_verified": True, "sub": sub, "name": name}


def test_a_first_sign_in_creates_the_account(model):
    user = model.objects.for_google_claims(claims())

    assert model.objects.count() == 1
    assert user.email == "amina.hassan@gmail.com"
    assert user.google_sub == "google-uid-1"
    assert user.display_name == "Amina"


def test_signing_in_again_reuses_the_account(model):
    first = model.objects.for_google_claims(claims())
    second = model.objects.for_google_claims(claims())

    assert first.pk == second.pk
    assert model.objects.count() == 1


def test_the_subject_is_the_join_key_not_the_address(model):
    """A Google account can change its email; it keeps its subject id.

    Matching on the address would hand this ledger to whoever the old
    address was reassigned to, and would strand the real owner with a new
    empty account.
    """
    first = model.objects.for_google_claims(claims(email="old@gmail.com"))
    second = model.objects.for_google_claims(claims(email="new@gmail.com"))

    assert first.pk == second.pk
    assert model.objects.count() == 1
    second.refresh_from_db()
    assert second.email == "new@gmail.com"


def test_a_different_subject_is_a_different_person(model):
    model.objects.for_google_claims(claims(email="amina@gmail.com", sub="uid-1"))
    model.objects.for_google_claims(claims(email="juma@gmail.com", sub="uid-2"))

    assert model.objects.count() == 2


def test_the_subject_is_bound_to_an_account_that_predates_it(model):
    """The static-token path can create an account before any sign-in.

    When that account's owner first signs in with Google, the subject has
    to attach to the row that already exists rather than colliding with
    its unique email.
    """
    made = model.objects.create_user(email="amina.hassan@gmail.com")
    assert made.google_sub is None

    signed_in = model.objects.for_google_claims(claims())

    assert signed_in.pk == made.pk
    assert signed_in.google_sub == "google-uid-1"
    assert model.objects.count() == 1


def test_a_name_already_set_is_not_overwritten(model):
    """Google's name is a default, not the authority.

    Once the profile has a name — which the app's onboarding collects and
    a later step will let the user edit — Google must not overwrite it on
    the next sign-in.
    """
    model.objects.for_google_claims(claims(name="Amina"))
    user = model.objects.for_google_claims(claims(name="A. H. Mwinamira"))

    assert user.display_name == "Amina"


def test_a_missing_name_is_filled_in_when_google_offers_one(model):
    model.objects.create_user(email="amina.hassan@gmail.com")
    user = model.objects.for_google_claims(claims(name="Amina"))

    assert user.display_name == "Amina"


def test_a_second_identity_cannot_take_over_an_address(model):
    """Rebinding the subject would hand the account to a different identity.

    Only reachable in theory while the owner gate stands — the address has
    to be the configured owner's — but it stops being theoretical the
    moment step 5 opens registration, so it is closed now.
    """
    from accounts.models import AccountConflict

    model.objects.for_google_claims(claims(sub="uid-original"))

    with pytest.raises(AccountConflict):
        model.objects.for_google_claims(claims(sub="uid-impostor"))

    assert model.objects.get().google_sub == "uid-original"


# --- through the door -----------------------------------------------------


def test_signing_in_through_the_api_creates_the_account(api, owner_email):
    """The whole path: a verified token arrives and an account exists after.

    Uses the real authentication class with the verifier replaced, so the
    audience check, the verified-email check and the owner comparison all
    still run — only Google's signature check is stubbed.
    """
    model = users()
    assert model.objects.count() == 0

    assert api.get("/api/v1/transactions/").status_code == 200

    assert model.objects.count() == 1
    account = model.objects.get()
    assert account.email == owner_email
    assert account.google_sub == "uid-1"
    assert account.last_seen_at is not None


def test_a_stranger_is_refused_and_leaves_no_account(ledger_path, owner_email, monkeypatch):
    """The owner gate, which step 5 removes and step 3 must keep.

    Between step 3 and step 5 there is no per-row ownership: every finance
    query still reads the whole ledger. Admitting a second account here
    would show that account the owner's money, so a verified token for
    anyone else is refused — and refused *before* it reaches the database,
    so it cannot even leave a row behind.
    """
    from rest_framework.test import APIClient

    import api.authentication as auth

    monkeypatch.setattr(
        auth,
        "verify_google_id_token",
        lambda token, audience: {
            "email": "someone.else@gmail.com",
            "email_verified": True,
            "sub": "uid-2",
        },
    )

    client = APIClient()
    client.credentials(HTTP_AUTHORIZATION="Bearer stranger-token")
    response = client.get("/api/v1/transactions/")

    assert response.status_code == 401
    assert users().objects.count() == 0


def test_a_deactivated_owner_is_refused_in_their_own_language(api, owner_email):
    """A real account that may not be used says so, and says it in Kiswahili."""
    model = users()
    assert api.get("/api/v1/transactions/").status_code == 200

    account = model.objects.get()
    account.is_active = False
    account.save(update_fields=["is_active"])

    response = api.get("/api/v1/transactions/", headers={"Accept-Language": "sw"})

    assert response.status_code == 401
    assert response.json()["detail"] == refusals.written("auth.account.inactive", "sw")


def test_the_inactive_refusal_exists_in_both_languages():
    english = refusals.written("auth.account.inactive", "en")
    swahili = refusals.written("auth.account.inactive", "sw")

    assert english and swahili
    assert english != swahili


def test_last_seen_is_not_rewritten_on_every_request(api):
    """One UPDATE per hour, not one per request."""
    assert api.get("/api/v1/transactions/").status_code == 200
    first = users().objects.get().last_seen_at

    assert api.get("/api/v1/transactions/").status_code == 200
    assert users().objects.get().last_seen_at == first


def test_the_static_token_resolves_to_the_owners_account(
    ledger_path, owner_email, settings_override
):
    """A script's token is the owner's, and writes against a real account."""
    from rest_framework.test import APIClient

    with settings_override(LIFEPILOT_API_TOKEN="a-script-token"):
        client = APIClient()
        client.credentials(HTTP_AUTHORIZATION="Bearer a-script-token")
        assert client.get("/api/v1/transactions/").status_code == 200

    account = users().objects.get()
    assert account.email == owner_email
    assert account.has_usable_password() is False
