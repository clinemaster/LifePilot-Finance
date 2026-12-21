"""Where a rate comes from, and what happens when nothing can say.

Release 2 Phase L, §5. The seventh provider seam, and the one clause of
§5 that was not already built: live retrieval.

The other six clauses — historical retrieval, manual entry, caching,
source identification, effective date and timestamp, history — are
`exchange_rates` doing what it has done since Phase J, and
`tests/test_api_positions.py` holds them.
"""

from __future__ import annotations

from datetime import date as Date

import pytest

from lifepilot import refusals
from lifepilot_api import rates

RATES = "/api/v1/position/rates/"
FETCH = "/api/v1/position/rates/fetch/"


class TestTheSeam:
    """The shape every one of the seven keeps."""

    def test_the_default_provider_fetches_nothing(self):
        """And that is the answer, not a stub.

        A deployment with no rate service configured should **say so**: an
        invented rate converts somebody's net worth into a number nobody
        can check, which is the opposite of what §5 asks for in the same
        breath as source identification.
        """
        assert isinstance(rates.provider(), rates.Manual)

        with pytest.raises(rates.RateUnavailable):
            rates.provider().quote(source="USD", target="TZS", on=Date(2026, 12, 21))

    def test_no_provider_in_this_product_invents_a_rate(self):
        """§14's *do not introduce mock exchange rates into production*.

        Kept structurally rather than carefully: there is exactly one
        provider and it fetches nothing, so there is nothing to configure
        a server to that would make up a number. A test may register a
        fake; production has no such name to point at.
        """
        assert set(rates.PROVIDERS) == {"manual"}

    def test_an_unknown_provider_fails_loudly(self):
        """The rule all seven seams keep.

        A server quietly converting somebody's money with something other
        than what it was told to use is worse than one that says it
        cannot.
        """
        from django.test import override_settings

        with override_settings(LIFEPILOT_RATE_PROVIDER="nothing-like-this"):
            with pytest.raises(rates.RateUnavailable):
                rates.provider()

    def test_the_refusal_is_a_refusal(self):
        """So it reaches the edge as a worded 400 rather than a 500.

        `backend/api/errors.py` names it in `FIELD_ERRORS`, which
        `tests/test_api_refusals.py` holds for every `Refused` subclass.
        """
        assert issubclass(rates.RateUnavailable, refusals.Refused)

    def test_a_quote_is_an_integer_pair(self):
        """`exchange.Rate`'s shape, for `exchange.Rate`'s reasons.

        No scale to agree on, no special case for a currency with no
        subunit, and exactly what a bureau's board says. A provider
        holding a float converts it where the rounding is visible.
        """
        quote = rates.Quote(
            source="USD",
            target="TZS",
            from_minor=100,
            to_minor=2_550,
            effective_on=Date(2026, 12, 21),
            origin="somewhere",
        )

        assert isinstance(quote.from_minor, int)
        assert isinstance(quote.to_minor, int)
        assert quote.origin


class TestFetching:
    """`POST /position/rates/fetch/`."""

    def test_it_refuses_with_a_way_forward(self, api):
        """The state every deployment of this product is in.

        Not a 500, and not a silent nothing: the sentence says *record one
        yourself and it will be used*, which is the only advice that is
        both true and actionable.
        """
        refused = api.post(
            FETCH, {"source": "USD", "target": "TZS"}, format="json"
        )

        assert refused.status_code == 400
        body = refused.json()
        assert "USD/TZS" in str(body)

    def test_it_refuses_in_the_reader_s_language(self, api):
        refused = api.post(
            FETCH,
            {"source": "USD", "target": "TZS"},
            format="json",
            HTTP_ACCEPT_LANGUAGE="sw",
        )

        assert refused.status_code == 400
        assert "Rekodi" in str(refused.json())

    def test_a_bad_pair_is_a_field_refusal_before_any_fetch(self, api):
        """Shape first, so a provider is never asked a nonsense question."""
        refused = api.post(FETCH, {"source": "USD"}, format="json")

        assert refused.status_code == 400
        assert "target" in refused.json()

    def test_it_needs_credentials(self, anon):
        assert anon.post(FETCH, {}, format="json").status_code == 401


class TestWhatARecordedRateCarries:
    """§5's source identification, over the wire."""

    def a_rate(self, api, **overrides):
        body = {
            "source": "USD",
            "target": "TZS",
            "from_minor": 100,
            "to_minor": 2_550,
            "effective_on": "2026-12-01",
        }
        body.update(overrides)
        made = api.post(RATES, body, format="json")
        assert made.status_code == 201, made.json()
        return made.json()

    def test_a_hand_entered_rate_says_nobody_else_said_it(self, api):
        """**Null**, not an empty string.

        A client reads null as *nobody else said this*; it would read `""`
        as a provider whose name it cannot find.
        """
        assert self.a_rate(api)["rate_source"] is None

    def test_the_column_survives_a_round_trip(self, api):
        self.a_rate(api)

        listed = api.get(RATES).json()["results"]
        assert listed[0]["rate_source"] is None

    def test_the_engine_stores_whatever_said_so(self, conn):
        """Not validated against a list of providers, deliberately.

        Which services exist is a deployment's business, and a rate from a
        provider this build has never heard of is still a rate whose
        provenance a reader should see.
        """
        from lifepilot import services

        made = services.record_exchange_rate(
            conn,
            source="USD",
            target="TZS",
            from_minor=100,
            to_minor=2_550,
            effective_on="2026-12-01",
            rate_source="a-service-nobody-has-heard-of",
            today="2026-12-21",
            owner_id=1,
        )

        assert made["rate_source"] == "a-service-nobody-has-heard-of"
