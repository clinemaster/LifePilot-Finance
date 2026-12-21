"""Exchanging one of somebody's own currencies for another.

Release 2 Phase L, §10. The eighth posting event, and the only one that
spans two currencies.

Everything here turns on one sentence from the directive — *the exchange
must be recorded as one linked financial event with balanced accounting
entries* — against one rule from Phase I: **an entry is
single-currency**. The resolution is two entries bridged by
`positions.FX_CLEARING`, and these tests exist to hold that it really
does balance rather than merely look as though it does.
"""

from __future__ import annotations

from datetime import date as Date

import pytest

from lifepilot import db, positions, services

OWNER = 1
TODAY = Date(2026, 12, 21)


def an_account(conn, *, name: str, currency: str, opening: int) -> dict:
    made = services.create_financial_account(
        conn,
        name=name,
        account_type="bank",
        currency=currency,
        opened_on="2026-01-01",
        opening_balance_minor=opening,
        today=TODAY,
        owner_id=OWNER,
    )
    return made


@pytest.fixture
def two_currencies(conn):
    """A shilling account and a dollar account, both funded."""
    shillings = an_account(
        conn, name="CRDB current", currency="TZS", opening=5_000_000
    )
    dollars = an_account(conn, name="Offshore", currency="USD", opening=0)
    return conn, shillings, dollars


class TestItBalancesInBothCurrencies:
    """The property the design exists for."""

    def test_each_half_balances_on_its_own(self, two_currencies):
        conn, shillings, dollars = two_currencies

        made = services.record_currency_exchange(
            conn,
            from_account_id=int(shillings["id"]),
            to_account_id=int(dollars["id"]),
            from_minor=2_700_000,
            to_minor=100_000,
            effective_on=TODAY,
            today=TODAY,
            owner_id=OWNER,
        )

        entries = db.entries_in_exchange(
            conn, made["exchange_of"], owner_id=OWNER
        )
        assert len(entries) == 2

        for entry in entries:
            lines = db.journal_lines_of(conn, entry["id"], owner_id=OWNER)
            debits = sum(line["debit_minor"] for line in lines)
            credits = sum(line["credit_minor"] for line in lines)
            assert debits == credits, entry

    def test_the_two_halves_are_in_different_currencies(self, two_currencies):
        """Which is what makes it an exchange rather than a transfer."""
        conn, shillings, dollars = two_currencies

        made = services.record_currency_exchange(
            conn,
            from_account_id=int(shillings["id"]),
            to_account_id=int(dollars["id"]),
            from_minor=2_700_000,
            to_minor=100_000,
            effective_on=TODAY,
            today=TODAY,
            owner_id=OWNER,
        )

        entries = db.entries_in_exchange(
            conn, made["exchange_of"], owner_id=OWNER
        )
        assert {e["currency"] for e in entries} == {"TZS", "USD"}

    def test_both_halves_carry_the_group(self, two_currencies):
        """Including the first, which points at itself.

        So every entry in the group carries it and none of them is a
        special case a reader has to know about.
        """
        conn, shillings, dollars = two_currencies

        made = services.record_currency_exchange(
            conn,
            from_account_id=int(shillings["id"]),
            to_account_id=int(dollars["id"]),
            from_minor=2_700_000,
            to_minor=100_000,
            effective_on=TODAY,
            today=TODAY,
            owner_id=OWNER,
        )

        entries = db.entries_in_exchange(
            conn, made["exchange_of"], owner_id=OWNER
        )
        for entry in entries:
            assert entry["exchange_of"] == made["exchange_of"]

    def test_the_accounts_move_by_what_was_exchanged(self, two_currencies):
        conn, shillings, dollars = two_currencies

        services.record_currency_exchange(
            conn,
            from_account_id=int(shillings["id"]),
            to_account_id=int(dollars["id"]),
            from_minor=2_700_000,
            to_minor=100_000,
            effective_on=TODAY,
            today=TODAY,
            owner_id=OWNER,
        )

        balances = db.ledger_balances(conn, owner_id=OWNER)
        assert balances[int(shillings["ledger_account_id"])] == 2_300_000
        assert balances[int(dollars["ledger_account_id"])] == 100_000


class TestThePrincipalIsNeitherIncomeNorExpense:
    """§10's own emphasis, kept structurally."""

    def test_no_line_touches_an_income_or_expense_account(self, two_currencies):
        """`FX_CLEARING` is equity, so neither half can reach a statement.

        The same structural guarantee a transfer has: money moving between
        your own holdings earns nothing and spends nothing, and the way to
        make that true is for the contra account to be one no income
        statement reads.
        """
        conn, shillings, dollars = two_currencies

        made = services.record_currency_exchange(
            conn,
            from_account_id=int(shillings["id"]),
            to_account_id=int(dollars["id"]),
            from_minor=2_700_000,
            to_minor=100_000,
            effective_on=TODAY,
            today=TODAY,
            owner_id=OWNER,
        )

        chart = {
            row["id"]: row
            for row in db.list_ledger_accounts(conn, owner_id=OWNER)
        }
        for entry in db.entries_in_exchange(
            conn, made["exchange_of"], owner_id=OWNER
        ):
            for line in db.journal_lines_of(conn, entry["id"], owner_id=OWNER):
                classification = chart[line["ledger_account_id"]]["classification"]
                assert classification not in positions.RESULT_CLASSIFICATIONS

    def test_the_clearing_account_is_equity(self, two_currencies):
        assert positions.SYSTEM_ACCOUNTS[positions.FX_CLEARING] == positions.EQUITY


class TestAFee:
    """§10: *record applicable exchange fees separately as expenses.*"""

    def test_it_is_a_third_entry_and_it_is_an_expense(self, two_currencies):
        conn, shillings, dollars = two_currencies

        made = services.record_currency_exchange(
            conn,
            from_account_id=int(shillings["id"]),
            to_account_id=int(dollars["id"]),
            from_minor=2_700_000,
            to_minor=100_000,
            fee_minor=15_000,
            fee_category="other",
            effective_on=TODAY,
            today=TODAY,
            owner_id=OWNER,
        )

        entries = db.entries_in_exchange(
            conn, made["exchange_of"], owner_id=OWNER
        )
        assert len(entries) == 3
        assert made["fee_entry_id"]

        chart = {
            row["id"]: row
            for row in db.list_ledger_accounts(conn, owner_id=OWNER)
        }
        fee_lines = db.journal_lines_of(
            conn, made["fee_entry_id"], owner_id=OWNER
        )
        classifications = {
            chart[line["ledger_account_id"]]["classification"]
            for line in fee_lines
        }
        assert positions.EXPENSE in classifications

    def test_the_fee_leaves_the_source_account(self, two_currencies):
        """In the source currency, because that is where it was taken from."""
        conn, shillings, dollars = two_currencies

        services.record_currency_exchange(
            conn,
            from_account_id=int(shillings["id"]),
            to_account_id=int(dollars["id"]),
            from_minor=2_700_000,
            to_minor=100_000,
            fee_minor=15_000,
            effective_on=TODAY,
            today=TODAY,
            owner_id=OWNER,
        )

        balances = db.ledger_balances(conn, owner_id=OWNER)
        # 5,000,000 - 2,700,000 - 15,000
        assert balances[int(shillings["ledger_account_id"])] == 2_285_000

    def test_no_fee_is_two_entries(self, two_currencies):
        conn, shillings, dollars = two_currencies

        made = services.record_currency_exchange(
            conn,
            from_account_id=int(shillings["id"]),
            to_account_id=int(dollars["id"]),
            from_minor=2_700_000,
            to_minor=100_000,
            effective_on=TODAY,
            today=TODAY,
            owner_id=OWNER,
        )

        assert made["fee_entry_id"] is None
        assert len(db.entries_in_exchange(conn, made["exchange_of"], owner_id=OWNER)) == 2


class TestWhatItRefuses:
    """Each one a different mistake, each its own code."""

    def test_two_accounts_in_one_currency_is_a_transfer(self, conn):
        """And the refusal says so, which is the useful half.

        A transfer needs no rate and no clearing account, and routing one
        through here would post two entries where one is right.
        """
        first = an_account(conn, name="A", currency="TZS", opening=1_000_000)
        second = an_account(conn, name="B", currency="TZS", opening=0)

        with pytest.raises(positions.InvalidPosition) as refused:
            services.record_currency_exchange(
                conn,
                from_account_id=int(first["id"]),
                to_account_id=int(second["id"]),
                from_minor=1_000,
                to_minor=1_000,
                effective_on=TODAY,
                today=TODAY,
                owner_id=OWNER,
            )
        assert refused.value.code == "position.exchange.same_currency"

    def test_the_same_account_twice(self, two_currencies):
        conn, shillings, _ = two_currencies

        with pytest.raises(positions.InvalidPosition):
            services.record_currency_exchange(
                conn,
                from_account_id=int(shillings["id"]),
                to_account_id=int(shillings["id"]),
                from_minor=1_000,
                to_minor=1_000,
                effective_on=TODAY,
                today=TODAY,
                owner_id=OWNER,
            )

    @pytest.mark.parametrize(
        ("out", "back"), [(0, 100), (100, 0), (-1, 100), (100, -1)]
    )
    def test_an_exchange_of_nothing(self, two_currencies, out, back):
        """Zero would post two empty entries that balance and say nothing."""
        conn, shillings, dollars = two_currencies

        with pytest.raises(positions.InvalidPosition):
            services.record_currency_exchange(
                conn,
                from_account_id=int(shillings["id"]),
                to_account_id=int(dollars["id"]),
                from_minor=out,
                to_minor=back,
                effective_on=TODAY,
                today=TODAY,
                owner_id=OWNER,
            )

    def test_an_account_that_is_not_this_owner_s(self, two_currencies):
        conn, shillings, _ = two_currencies

        with pytest.raises(positions.InvalidPosition):
            services.record_currency_exchange(
                conn,
                from_account_id=int(shillings["id"]),
                to_account_id=9_999,
                from_minor=1_000,
                to_minor=1_000,
                effective_on=TODAY,
                today=TODAY,
                owner_id=OWNER,
            )

    def test_a_refused_exchange_leaves_nothing_behind(self, two_currencies):
        """The atomicity §10 needs and Phase J's nesting makes possible.

        A half-written exchange is the worst shape an inconsistency can
        take: each entry it managed to write balances on its own, so every
        per-entry check passes and only the event is wrong.
        """
        conn, shillings, dollars = two_currencies
        before = len(db.list_journal_entries(conn, owner_id=OWNER))

        with pytest.raises(positions.InvalidPosition):
            services.record_currency_exchange(
                conn,
                from_account_id=int(shillings["id"]),
                to_account_id=int(dollars["id"]),
                from_minor=2_700_000,
                to_minor=0,
                effective_on=TODAY,
                today=TODAY,
                owner_id=OWNER,
            )

        assert len(db.list_journal_entries(conn, owner_id=OWNER)) == before


# --- over the wire --------------------------------------------------------


EXCHANGE = "/api/v1/position/exchange/"
ACCOUNTS = "/api/v1/position/accounts/"


def an_api_account(client, *, name: str, currency: str, opening: int) -> dict:
    made = client.post(
        ACCOUNTS,
        {
            "name": name,
            "account_type": "bank",
            "currency": currency,
            "opened_on": "2026-01-01",
            "opening_balance_minor": opening,
        },
        format="json",
    )
    assert made.status_code == 201, made.json()
    return made.json()


class TestTheEndpoint:
    """`POST /position/exchange/`."""

    def accounts(self, api):
        shillings = an_api_account(
            api, name="CRDB current", currency="TZS", opening=5_000_000
        )
        dollars = an_api_account(api, name="Offshore", currency="USD", opening=0)
        return shillings, dollars

    def test_it_records_both_halves_and_names_them(self, api):
        shillings, dollars = self.accounts(api)

        made = api.post(
            EXCHANGE,
            {
                "from_account_id": shillings["id"],
                "to_account_id": dollars["id"],
                "from_minor": 2_700_000,
                "to_minor": 100_000,
                "effective_on": "2026-12-21",
            },
            format="json",
        )

        assert made.status_code == 201, made.json()
        body = made.json()
        assert body["from_currency"] == "TZS"
        assert body["to_currency"] == "USD"
        assert body["from_entry_id"] and body["to_entry_id"]
        assert body["fee_entry_id"] is None
        assert body["exchange_of"] == body["from_entry_id"]

    def test_the_position_shows_both_currencies_moved(self, api):
        shillings, dollars = self.accounts(api)

        api.post(
            EXCHANGE,
            {
                "from_account_id": shillings["id"],
                "to_account_id": dollars["id"],
                "from_minor": 2_700_000,
                "to_minor": 100_000,
                "effective_on": "2026-12-21",
            },
            format="json",
        )

        totals = {
            row["currency"]: row
            for row in api.get("/api/v1/position/").json()["totals"]
        }
        assert totals["TZS"]["assets_minor"] == 2_300_000
        assert totals["USD"]["assets_minor"] == 100_000
        # And both still balance, which is the half that would break if an
        # exchange posted one entry and not the other.
        assert totals["TZS"]["balances"] is True
        assert totals["USD"]["balances"] is True

    def test_both_currencies_still_balance_afterwards(self, api):
        """The property §10 asks for, read back through the server's own check.

        `reconcile` is the endpoint that asks *does this ledger agree with
        itself*, and an exchange is the event most able to break it: two
        entries, two currencies, one of them written after the other.
        """
        shillings, dollars = self.accounts(api)

        api.post(
            EXCHANGE,
            {
                "from_account_id": shillings["id"],
                "to_account_id": dollars["id"],
                "from_minor": 2_700_000,
                "to_minor": 100_000,
                "fee_minor": 15_000,
                "effective_on": "2026-12-21",
            },
            format="json",
        )

        checked = api.get("/api/v1/position/reconcile/").json()
        assert checked["is_reconciled"] is True, checked

    def test_two_accounts_in_one_currency_is_refused_with_advice(self, api):
        first = an_api_account(api, name="A", currency="TZS", opening=1_000_000)
        second = an_api_account(api, name="B", currency="TZS", opening=0)

        refused = api.post(
            EXCHANGE,
            {
                "from_account_id": first["id"],
                "to_account_id": second["id"],
                "from_minor": 1_000,
                "to_minor": 1_000,
                "effective_on": "2026-12-21",
            },
            format="json",
        )

        assert refused.status_code == 400
        assert "transfer" in str(refused.json()).lower()

    def test_an_account_that_is_not_this_owner_s_is_refused(self, api):
        """Not a 403, which would confirm the account exists."""
        refused = api.post(
            EXCHANGE,
            {
                "from_account_id": 999_999,
                "to_account_id": 999_998,
                "from_minor": 1_000,
                "to_minor": 1_000,
                "effective_on": "2026-12-21",
            },
            format="json",
        )

        assert refused.status_code == 400

    def test_it_needs_credentials(self, anon):
        assert anon.post(EXCHANGE, {}, format="json").status_code == 401

    def test_it_is_on_the_trail(self, api):
        shillings, dollars = self.accounts(api)

        api.post(
            EXCHANGE,
            {
                "from_account_id": shillings["id"],
                "to_account_id": dollars["id"],
                "from_minor": 2_700_000,
                "to_minor": 100_000,
                "effective_on": "2026-12-21",
            },
            format="json",
        )

        events = [
            row["event"]
            for row in api.get("/api/v1/account/activity/").json()["results"]
        ]
        assert "position_exchanged" in events
