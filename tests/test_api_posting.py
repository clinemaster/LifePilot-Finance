"""The endpoints Phase 2 added, and the ones it changed.

Release 2 Phase J. `tests/test_posting.py` drives the engine; this drives
the wire — the shapes a client reads, the refusals it gets in its own
language, and the 404 somebody else's rate answers with.
"""

from __future__ import annotations

from tests.test_isolation import two_accounts  # noqa: F401

POSITION = "/api/v1/position/"
ACCOUNTS = "/api/v1/position/accounts/"
RATES = "/api/v1/position/rates/"
RECONCILE = "/api/v1/position/reconcile/"
TRANSACTIONS = "/api/v1/transactions/"


def an_account(client, *, name="CRDB current", currency="TZS", opening=1_000_000):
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


def a_liability(client):
    made = client.post(
        "/api/v1/position/liabilities/",
        {
            "name": "NMB home loan",
            "category": "bank_loan",
            "lender": "NMB",
            "currency": "TZS",
            "original_minor": 20_000_000,
            "outstanding_minor": 10_000_000,
            "interest_rate_bp": 1_550,
            "opened_on": "2026-01-01",
        },
        format="json",
    )
    assert made.status_code == 201, made.json()
    return made.json()


def a_transaction(client, **overrides):
    body = {
        "type": "expense",
        "amount_minor": 120_000,
        "currency": "TZS",
        "category": "food",
        "date": "2026-03-10",
        "description": "Groceries",
    }
    body.update(overrides)
    made = client.post(TRANSACTIONS, body, format="json")
    assert made.status_code in (200, 201), made.json()
    return made.json()


def balance_of(client, account_id):
    return client.get(f"{ACCOUNTS}{account_id}/").json()["current_balance"][
        "amount_minor"
    ]


# --- the transaction payload ---------------------------------------------


class TestWhatATransactionCarries:
    def test_the_four_new_fields_come_back(self, api):
        account = an_account(api)

        body = a_transaction(api, financial_account_id=account["id"])

        assert body["financial_account_id"] == account["id"]
        assert body["counterpart_kind"] is None
        assert body["counterpart_id"] is None
        assert body["interest_minor"] == 0

    def test_a_client_that_sends_none_of_them_is_unchanged(self, api):
        """The migration's promise, kept at the edge.

        A build from before this phase sends no account and gets exactly
        what it used to: a transaction recorded, and nothing posted.
        """
        an_account(api)

        body = a_transaction(api)

        assert body["financial_account_id"] is None
        assert api.get(POSITION).json()["totals"][0]["assets_minor"] == 1_000_000

    def test_null_rather_than_zero_for_an_id_nobody_gave(self, api):
        """`schedule_id`'s arrangement, for `schedule_id`'s reason.

        The sentinel is the engine's business, and a client reading `0`
        would have to be told what zero means.
        """
        an_account(api)

        assert a_transaction(api)["counterpart_id"] is None

    def test_posting_moves_the_account_the_api_reports(self, api):
        account = an_account(api)

        a_transaction(api, financial_account_id=account["id"])

        assert balance_of(api, account["id"]) == 880_000

    def test_an_edit_moves_it_again(self, api):
        account = an_account(api)
        made = a_transaction(api, financial_account_id=account["id"])

        changed = api.patch(
            f"{TRANSACTIONS}{made['id']}/", {"amount_minor": 200_000}, format="json"
        )

        assert changed.status_code == 200, changed.json()
        assert balance_of(api, account["id"]) == 800_000

    def test_an_edit_that_says_nothing_about_the_account_keeps_it(self, api):
        """The silent failure v16 taught: a record rebuilt without a field
        takes that field off the row. Here it would orphan the entries."""
        account = an_account(api)
        made = a_transaction(api, financial_account_id=account["id"])

        api.patch(
            f"{TRANSACTIONS}{made['id']}/",
            {"description": "Groceries and fuel"},
            format="json",
        )

        body = api.get(f"{TRANSACTIONS}{made['id']}/").json()
        assert body["financial_account_id"] == account["id"]
        assert balance_of(api, account["id"]) == 880_000

    def test_deleting_puts_the_money_back(self, api):
        account = an_account(api)
        made = a_transaction(api, financial_account_id=account["id"])

        gone = api.delete(f"{TRANSACTIONS}{made['id']}/")

        assert gone.status_code == 204
        assert balance_of(api, account["id"]) == 1_000_000

    def test_a_transfer_is_recorded_against_two_accounts(self, api):
        source = an_account(api, name="Cash", opening=2_000_000)
        destination = an_account(api, name="Bank", opening=0)

        a_transaction(
            api,
            amount_minor=300_000,
            financial_account_id=source["id"],
            counterpart_kind="account",
            counterpart_id=destination["id"],
        )

        assert balance_of(api, source["id"]) == 1_700_000
        assert balance_of(api, destination["id"]) == 300_000

    def test_a_repayment_sends_its_interest(self, api):
        account = an_account(api)
        loan = a_liability(api)

        body = a_transaction(
            api,
            amount_minor=240_000,
            category="loans",
            financial_account_id=account["id"],
            counterpart_kind="liability",
            counterpart_id=loan["id"],
            interest_minor=40_000,
        )

        assert body["interest_minor"] == 40_000
        assert api.get(f"/api/v1/position/liabilities/{loan['id']}/").json()[
            "outstanding"
        ]["amount_minor"] == 9_800_000


class TestWhatTheEdgeRefuses:
    def test_a_counterpart_kind_nobody_knows_is_a_400(self, api):
        account = an_account(api)

        refused = api.post(
            TRANSACTIONS,
            {
                "type": "expense",
                "amount_minor": 1_000,
                "currency": "TZS",
                "category": "food",
                "date": "2026-03-10",
                "financial_account_id": account["id"],
                "counterpart_kind": "goat",
            },
            format="json",
        )

        assert refused.status_code == 400
        assert "counterpart_kind" in refused.json()

    def test_somebody_elses_account_is_refused_rather_than_posted(self, two_accounts):
        mine, theirs = two_accounts
        hers = an_account(theirs, name="Hers")

        refused = mine.post(
            TRANSACTIONS,
            {
                "type": "expense",
                "amount_minor": 1_000,
                "currency": "TZS",
                "category": "food",
                "date": "2026-03-10",
                "financial_account_id": hers["id"],
            },
            format="json",
        )

        assert refused.status_code == 400
        assert mine.get(TRANSACTIONS).json()["count"] == 0

    def test_an_account_in_another_currency_refuses_in_the_readers_language(
        self, api
    ):
        account = an_account(api, currency="TZS")

        body = {
            "type": "expense",
            "amount_minor": 1_000,
            "currency": "USD",
            "category": "food",
            "date": "2026-03-10",
            "financial_account_id": account["id"],
        }
        english = api.post(TRANSACTIONS, body, format="json")
        swahili = api.post(
            TRANSACTIONS, body, format="json", HTTP_ACCEPT_LANGUAGE="sw"
        )

        assert english.status_code == swahili.status_code == 400
        assert english.json() != swahili.json()


# --- §5: reading the position as it was -----------------------------------


class TestAsOf:
    def test_the_position_is_the_one_that_was_true_then(self, api):
        account = an_account(api, opening=1_000_000)
        a_transaction(
            api,
            type="income",
            amount_minor=500_000,
            category="salary",
            date="2026-03-10",
            financial_account_id=account["id"],
        )

        march = api.get(f"{POSITION}?as_of=2026-02-01").json()
        after = api.get(f"{POSITION}?as_of=2026-03-31").json()

        assert march["totals"][0]["assets_minor"] == 1_000_000
        assert after["totals"][0]["assets_minor"] == 1_500_000

    def test_it_says_which_date_it_answered_for(self, api):
        an_account(api)

        assert api.get(POSITION).json()["as_of"] is None
        assert api.get(f"{POSITION}?as_of=2026-06-01").json()["as_of"] == "2026-06-01"

    def test_a_record_that_did_not_exist_yet_is_named(self, api):
        an_account(api, name="Older")
        later = api.post(
            ACCOUNTS,
            {
                "name": "Opened in June",
                "account_type": "bank",
                "currency": "TZS",
                "opened_on": "2026-06-01",
                "opening_balance_minor": 0,
            },
            format="json",
        ).json()

        body = api.get(f"{POSITION}?as_of=2026-03-01").json()

        assert body["opened_after"] == [later["id"]]
        assert len(body["accounts"]) == 2

    def test_a_future_date_is_refused(self, api):
        an_account(api)

        refused = api.get(f"{POSITION}?as_of=2099-01-01")

        # A field refusal comes back keyed by its field, in the reader's
        # language -- `errors.FIELD_ERRORS`' shape, which every engine
        # refusal in this product takes.
        assert refused.status_code == 400
        assert "as_of" in refused.json()


# --- §8: a reporting currency ---------------------------------------------


class TestReportingCurrency:
    def test_the_keys_are_absent_unless_a_currency_was_asked_for(self, api):
        """So a client that did not ask has nothing to ignore, and one
        that did can tell *no rate* from *not requested*."""
        an_account(api)

        assert "converted" not in api.get(POSITION).json()
        assert "converted" in api.get(f"{POSITION}?currency=TZS").json()

    def test_a_converted_figure_carries_its_rate(self, api):
        an_account(api, name="Dollars", currency="USD", opening=120_000)
        made = api.post(
            RATES,
            {
                "source": "USD",
                "target": "TZS",
                "from_minor": 100,
                "to_minor": 2_550,
                "effective_on": "2026-01-01",
            },
            format="json",
        )
        assert made.status_code == 201, made.json()

        body = api.get(f"{POSITION}?currency=TZS").json()
        row = next(r for r in body["converted"] if r["from_currency"] == "USD")

        assert row["assets_minor"] == 3_060_000
        assert row["rate"]["to_minor"] == 2_550
        assert row["rate"]["effective_on"] == "2026-01-01"
        # The original is untouched beside it.
        assert body["totals"][0]["assets_minor"] == 120_000

    def test_a_missing_rate_withholds_the_total(self, api):
        an_account(api, currency="TZS", opening=5_000_000)
        an_account(api, name="Dollars", currency="USD", opening=120_000)

        body = api.get(f"{POSITION}?currency=TZS").json()

        assert body["combined"] is None
        assert body["unconvertible"] == [
            {"from_currency": "USD", "to_currency": "TZS"}
        ]


class TestRates:
    def test_recording_one_and_reading_it_back(self, api):
        made = api.post(
            RATES,
            {
                "source": "USD",
                "target": "TZS",
                "from_minor": 100,
                "to_minor": 2_550,
                "effective_on": "2026-01-01",
                "note": "NMB bureau",
            },
            format="json",
        )

        assert made.status_code == 201, made.json()
        body = made.json()
        assert body["source_digits"] == 2
        assert body["target_digits"] == 0
        assert body["note"] == "NMB bureau"

        listed = api.get(RATES).json()
        assert listed["count"] == 1

    def test_a_rate_against_itself_is_refused(self, api):
        refused = api.post(
            RATES,
            {
                "source": "TZS",
                "target": "TZS",
                "from_minor": 1,
                "to_minor": 1,
                "effective_on": "2026-01-01",
            },
            format="json",
        )

        assert refused.status_code == 400
        assert "target" in refused.json()

    def test_an_unsupported_currency_is_refused(self, api):
        refused = api.post(
            RATES,
            {
                "source": "ZZZ",
                "target": "TZS",
                "from_minor": 1,
                "to_minor": 1,
                "effective_on": "2026-01-01",
            },
            format="json",
        )

        assert refused.status_code == 400

    def test_removing_one(self, api):
        made = api.post(
            RATES,
            {
                "source": "USD",
                "target": "TZS",
                "from_minor": 100,
                "to_minor": 2_550,
                "effective_on": "2026-01-01",
            },
            format="json",
        ).json()

        gone = api.delete(f"{RATES}{made['id']}/")

        assert gone.status_code == 204
        assert api.get(RATES).json()["count"] == 0

    def test_somebody_elses_rate_is_a_404(self, two_accounts):
        """A 404 rather than a 403, for Phase 1's reason: a 403 would
        confirm the row exists."""
        mine, theirs = two_accounts
        hers = theirs.post(
            RATES,
            {
                "source": "USD",
                "target": "TZS",
                "from_minor": 100,
                "to_minor": 2_550,
                "effective_on": "2026-01-01",
            },
            format="json",
        ).json()

        assert mine.delete(f"{RATES}{hers['id']}/").status_code == 404
        assert mine.get(RATES).json()["count"] == 0
        assert theirs.get(RATES).json()["count"] == 1


# --- §7: reconciliation ----------------------------------------------------


class TestReconcileEndpoint:
    def test_a_healthy_ledger_reports_itself_reconciled(self, api):
        account = an_account(api)
        a_transaction(api, financial_account_id=account["id"])

        body = api.get(RECONCILE).json()

        assert body["is_reconciled"] is True
        assert body["checked"]["entries"] == 2
        assert body["unposted_transactions"] == []

    def test_it_reports_a_transaction_that_never_reached_the_books(
        self, api, ledger
    ):
        """What a crashed worker or a restored backup looks like.

        Built with raw SQL through the `ledger` fixture -- a connection to
        the same file the API is serving -- because nothing in the product
        can produce this state, which is the point of checking for it.
        """
        account = an_account(api)
        made = a_transaction(api, financial_account_id=account["id"])

        ledger.execute(
            "DELETE FROM journal_entries WHERE reference = ?",
            (f"transaction:{made['id']}",),
        )
        ledger.commit()

        body = api.get(RECONCILE).json()

        assert body["is_reconciled"] is False
        assert [row["transaction_id"] for row in body["unposted_transactions"]] == [
            made["id"]
        ]

    def test_there_is_no_way_to_make_it_fix_anything(self, api):
        """§7: *investigate an imbalance instead of silently adjusting it*.

        The absence is the feature, so it is asserted rather than assumed.
        """
        an_account(api)

        assert api.post(RECONCILE, {}, format="json").status_code == 405

    def test_it_sees_only_the_callers_books(self, two_accounts):
        mine, theirs = two_accounts
        an_account(mine)
        hers = an_account(theirs, name="Hers")
        a_transaction(theirs, financial_account_id=hers["id"])

        body = mine.get(RECONCILE).json()

        assert body["is_reconciled"] is True
        assert body["checked"]["entries"] == 1
