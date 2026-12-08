"""There is a ceiling on every endpoint now, not only on the two that cost money.

Before this there was no `DEFAULT_THROTTLE_CLASSES`: `voice` and `assistant`
opted in because each can spend money per request, and everything else — the
whole ledger, every report, every write — was unthrottled (finding A8). One
authenticated account on a home server made that tolerable. An upload path and
an unauthenticated share endpoint do not.

## What these tests pin

The floor exists and is enforced; it counts **per account** rather than per
process, so one busy caller cannot refuse everybody else; an anonymous caller
is counted by address, because that is the only key such a caller has; and the
two stricter per-view ceilings still win where they apply.

Each test lowers the ceiling to a handful of requests. Spending 180 of them to
prove a limit of 180 would make the suite slow in order to assert a number
that is a setting anyway — what matters is that the mechanism is wired and
keyed correctly, and a rate of three shows that as well as a rate of a hundred
and eighty. How the lowering is done is itself worth reading: see `throttled`.
"""

from __future__ import annotations

import pytest

CATEGORIES = "/api/v1/categories/"
HEALTH = "/api/v1/health/"


@pytest.fixture
def throttled(monkeypatch):
    """`throttled("3/min")` — the default ceiling, lowered for one test.

    ## Why this patches the class and not the setting

    `override_settings(REST_FRAMEWORK=…)` does not work here, and the way it
    fails is worth recording because it looks like it works.
    `rest_framework.throttling.SimpleRateThrottle` binds
    `THROTTLE_RATES = api_settings.DEFAULT_THROTTLE_RATES` as a **class
    attribute, evaluated once when the module is imported**. DRF imports the
    throttle class lazily, on the first request that needs it — so the rate
    every throttle reads is frozen to whatever the settings said at that
    moment, and an override entered later changes the setting and nothing
    else.

    The symptom was that this file's first test set 3/min and every test
    after it silently ran at 3/min too, whatever it asked for, so four tests
    failed by position rather than by behaviour. Patching the attribute the
    throttle actually reads is both correct and honest about what is being
    changed.

    None of this affects the server: a setting read once at import is exactly
    right for a process that reads its configuration at startup.
    """

    def at(rate: str) -> None:
        from api.throttling import AccountRateThrottle

        monkeypatch.setattr(
            AccountRateThrottle,
            "THROTTLE_RATES",
            {**AccountRateThrottle.THROTTLE_RATES, "account": rate},
            raising=False,
        )

    return at


# --- the floor ------------------------------------------------------------


def test_a_plain_endpoint_has_a_ceiling(api, throttled):
    """An endpoint nobody thought to throttle is throttled anyway.

    This is the whole point of a default: the protection does not depend on
    the author of the next view remembering to ask for it.
    """
    throttled("3/min")

    codes = [api.get(CATEGORIES).status_code for _ in range(4)]

    assert codes == [200, 200, 200, 429]


def test_the_refusal_says_how_long_to_wait(api, throttled):
    throttled("1/min")

    api.get(CATEGORIES)
    refused = api.get(CATEGORIES)

    assert refused.status_code == 429
    assert "60 seconds" in refused.json()["detail"]


def test_the_refusal_is_written_in_the_readers_language(api, throttled):
    """A throttle is a refusal, and a refusal is worded twice (Rule: one
    rule, two languages). It goes through `refusals` like every other."""
    throttled("1/min")

    api.get(CATEGORIES, HTTP_ACCEPT_LANGUAGE="sw")
    refused = api.get(CATEGORIES, HTTP_ACCEPT_LANGUAGE="sw")

    assert refused.status_code == 429
    detail = refused.json()["detail"]
    # The English of `throttled.wait` is deliberately word-for-word DRF's
    # own, so only the Kiswahili proves the sentence came from `refusals`
    # rather than from the framework.
    assert "Ombi lilizuiliwa" in detail
    assert "Request was throttled" not in detail


def test_a_write_is_throttled_too(api, throttled):
    """Not only reads. A loop posting transactions is the case that would
    fill somebody's ledger fastest."""
    throttled("2/min")

    body = {
        "type": "expense",
        "amount_minor": 12000,
        "currency": "TZS",
        "category": "food",
        "date": "2026-11-20",
        "description": "Lunch at Mamboz",
    }
    written = api.post("/api/v1/transactions/", body, format="json")
    assert written.status_code == 201

    # One allowance left, then the ceiling.
    assert api.get("/api/v1/transactions/").status_code == 200
    assert api.get("/api/v1/transactions/").status_code == 429


# --- what it is keyed by --------------------------------------------------


def test_an_unauthenticated_caller_is_counted_by_address(anon, throttled):
    """`/health/` takes no credential, so there is no account to count
    against — the address is the only key such a caller has, and it is the
    one the unauthenticated share endpoint will need."""
    throttled("2/min")

    codes = [anon.get(HEALTH).status_code for _ in range(3)]

    assert codes == [200, 200, 429]


def test_an_account_is_counted_separately_from_an_anonymous_caller(api, throttled):
    """One bucket per identity. An authenticated account spending its
    allowance must not refuse a health check from somewhere else.

    The anonymous client is built here rather than taken from the `anon`
    fixture: both fixtures replace the Google verifier, and the second one
    set up would win, leaving the authenticated client holding a token
    nothing would verify.
    """
    from rest_framework.test import APIClient

    throttled("1/min")

    api.get(CATEGORIES)
    assert api.get(CATEGORIES).status_code == 429

    # Different identity, own allowance.
    assert APIClient().get(HEALTH).status_code == 200


def test_the_cache_key_names_no_address(api):
    """A cache backend is not a place to leave somebody's email lying
    around, so the key is a digest of it rather than the thing itself."""
    from api.throttling import account_ident

    class Caller:
        class user:
            email = "amina.hassan@gmail.com"

    ident = account_ident(Caller)

    assert ident is not None
    assert "amina" not in ident
    assert "@" not in ident
    assert len(ident) == 16


def test_an_anonymous_request_has_no_account_identity(api):
    """None rather than an empty string, so every anonymous caller in the
    world does not share one bucket named `""`."""
    from api.throttling import account_ident

    class Anonymous:
        user = None

    assert account_ident(Anonymous) is None


def test_the_same_account_shares_one_bucket_across_endpoints(api, throttled):
    """The limit is on the caller, not on the path. A loop that walked four
    endpoints in turn would otherwise get four allowances."""
    throttled("3/min")

    api.get(CATEGORIES)
    api.get("/api/v1/currencies/")
    api.get("/api/v1/transactions/")
    refused = api.get("/api/v1/budgets/")

    assert refused.status_code == 429


# --- the stricter ceilings still win --------------------------------------


def test_the_voice_ceiling_is_not_loosened_by_the_default(api, ledger_path, throttled):
    """`throttle_classes` on a view **replaces** the default rather than
    adding to it, which is DRF's semantics and the behaviour wanted here:
    voice stays at its own low rate whatever the floor is set to.

    The consequence worth stating: a voice request is counted in the `voice`
    bucket and not in the `account` one, so an account's total possible
    request rate is the floor plus the per-view ceilings. That is deliberate.
    The per-view limits exist to bound a provider bill, not to bound traffic.
    """
    throttled("2/min")

    spoken = {"transcription": "I spent five thousand on food"}
    codes = [
        api.post(
            "/api/v1/voice/transactions/extract/", spoken, format="json"
        ).status_code
        for _ in range(4)
    ]

    # Four voice requests, against a floor of two — and none of them refused,
    # because the floor does not apply to a view with its own throttle.
    assert 429 not in codes


# --- the header that would have made it pointless -------------------------


def test_an_anonymous_caller_cannot_buy_a_fresh_allowance_with_a_header(
    anon, throttled
):
    """`X-Forwarded-For` is whatever the client said.

    DRF's own `get_ident` returns that header verbatim when `NUM_PROXIES` is
    unset — and it is unset here — so keying on it would let anyone rotate
    the header and never be throttled at all. The throttle in front of the
    unauthenticated share endpoint is the strictest one in the product, and
    it is the one this would have disabled.

    `audit.trail.address_of` refuses the same header for the same reason, and
    the two agree on purpose.
    """
    throttled("2/min")

    codes = [
        anon.get(HEALTH, HTTP_X_FORWARDED_FOR=f"10.1.1.{n}").status_code
        for n in range(3)
    ]

    assert codes == [200, 200, 429]


def test_the_address_falls_back_to_something_rather_than_nothing(api):
    """A request with no `REMOTE_ADDR` must not key every caller to `""`."""
    from api.throttling import source_address

    class Nowhere:
        META: dict = {}

    assert source_address(Nowhere) == "unknown"
