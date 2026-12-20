"""A financial position over HTTP.

Release 2 Phase I. The engine's rules are `test_positions.py`'s and what
two accounts cannot do to each other is held both here and by the sweep in
`test_isolation.py`. What is here is what HTTP adds: the shapes on the
wire, the status codes, and the fact that every figure arrives computed.

`position/accounts/{id}/` and its six siblings are classified as **detail
endpoints** in `test_isolation.py`, which is a claim that something drives
them as two accounts. This file is that something.
"""

from __future__ import annotations

import pytest

from lifepilot import positions

from tests.test_isolation import two_accounts  # noqa: F401

POSITION = "/api/v1/position/"
ACCOUNTS = "/api/v1/position/accounts/"
ASSETS = "/api/v1/position/assets/"
LIABILITIES = "/api/v1/position/liabilities/"


def an_account(client, **overrides) -> dict:
    body = {
        "name": "CRDB current",
        "account_type": "bank",
        "institution": "CRDB",
        "currency": "TZS",
        "opened_on": "2026-01-15",
        "opening_balance_minor": 400_000,
    }
    body.update(overrides)
    made = client.post(ACCOUNTS, body, format="json")
    assert made.status_code == 201, made.json()
    return made.json()


def an_asset(client, **overrides) -> dict:
    body = {
        "name": "Plot, Mbezi",
        "category": "land",
        "currency": "TZS",
        "value_minor": 25_000_000,
        "valued_on": "2026-02-01",
    }
    body.update(overrides)
    made = client.post(ASSETS, body, format="json")
    assert made.status_code == 201, made.json()
    return made.json()


def a_liability(client, **overrides) -> dict:
    body = {
        "name": "NMB home loan",
        "category": "mortgage",
        "lender": "NMB",
        "currency": "TZS",
        "original_minor": 40_000_000,
        "outstanding_minor": 12_000_000,
        "interest_rate_bp": 1550,
        "opened_on": "2021-03-01",
    }
    body.update(overrides)
    made = client.post(LIABILITIES, body, format="json")
    assert made.status_code == 201, made.json()
    return made.json()


# --- what arrives on the wire --------------------------------------------


def test_an_account_comes_back_with_the_balance_the_ledger_gives(api):
    made = an_account(api)

    assert made["current_balance"]["amount_minor"] == 400_000
    assert made["current_balance"]["currency"] == "TZS"
    # TZS has no subunit, and a client that assumed two would render this
    # as 4,000.00 shillings.
    assert made["current_balance"]["currency_digits"] == 0


def test_several_accounts_of_one_type_are_allowed(api):
    """§4: "Allow users to create multiple accounts of the same type"."""
    an_account(api, name="NMB savings", account_type="savings")
    an_account(api, name="CRDB savings", account_type="savings")

    listed = api.get(ACCOUNTS).json()
    assert listed["count"] == 2


def test_a_liability_keeps_both_figures_and_its_rate(api):
    made = a_liability(api)

    assert made["original"]["amount_minor"] == 40_000_000
    assert made["outstanding"]["amount_minor"] == 12_000_000
    # Basis points: 15.5%. Not a float, anywhere on this wire.
    assert made["interest_rate_bp"] == 1550


def test_the_position_adds_up_and_says_that_it_balances(api):
    an_account(api)
    an_asset(api)
    a_liability(api)

    found = api.get(POSITION).json()
    totals = found["totals"][0]

    assert totals["currency"] == "TZS"
    assert totals["assets_minor"] == 25_400_000
    assert totals["liabilities_minor"] == 12_000_000
    assert totals["net_worth_minor"] == 13_400_000
    assert totals["balances"] is True


def test_an_empty_position_says_so_rather_than_reporting_zero(api):
    found = api.get(POSITION).json()

    assert found["is_empty"] is True
    assert found["totals"] == []


def test_two_currencies_are_two_totals_never_a_sum(api):
    an_account(api)
    an_account(
        api,
        name="USD savings",
        account_type="savings",
        currency="USD",
        opening_balance_minor=120_050,
        opened_on="2025-05-05",
    )

    totals = api.get(POSITION).json()["totals"]

    assert [row["currency"] for row in totals] == ["TZS", "USD"]
    assert [row["currency_digits"] for row in totals] == [0, 2]


def test_the_vocabulary_is_served_in_the_language_that_asked(api):
    english = api.get("/api/v1/position/kinds/").json()
    swahili = api.get(
        "/api/v1/position/kinds/", headers={"Accept-Language": "sw"}
    ).json()

    assert {row["id"] for row in english["account_types"]} == {
        row["id"] for row in swahili["account_types"]
    }
    mortgage = [
        row for row in english["liability_categories"] if row["id"] == "mortgage"
    ][0]
    mortgage_sw = [
        row for row in swahili["liability_categories"] if row["id"] == "mortgage"
    ][0]
    assert mortgage["label"] == "Mortgage"
    assert mortgage_sw["label"] == "Rehani"


# --- nothing here is income ----------------------------------------------


def test_nothing_a_position_posts_reaches_the_reports(api):
    """The mandatory decision in §2, asserted at the edge.

    Somebody who has banked for fifteen years has a balance, not fifteen
    years of income — so none of this may move a figure in the ledger.
    """
    an_account(api)
    an_asset(api)
    a_liability(api)

    assert api.get("/api/v1/transactions/").json()["count"] == 0

    # And the month's report shows nothing moved, because no
    # `transactions` row exists for it to read.
    summary = api.get("/api/v1/reports/summary/?month=2026-01").json()
    assert summary["totals"]["income_minor"] == 0
    assert summary["totals"]["expense_minor"] == 0
    assert summary["totals"]["net_minor"] == 0


# --- setting up in stages -------------------------------------------------


def test_a_record_can_be_opened_empty_and_filled_in_later(api):
    """§7: skip an optional category and complete setup later."""
    account = an_account(api, opening_balance_minor=0)
    assert account["current_balance"]["amount_minor"] == 0

    filled = api.post(
        "/api/v1/position/opening-balance/",
        {
            "kind": "account",
            "record_id": account["id"],
            "amount_minor": 250_000,
            "effective_on": "2026-03-01",
        },
        format="json",
    )

    assert filled.status_code == 200, filled.json()
    assert filled.json()["current_balance"]["amount_minor"] == 250_000


def test_a_second_opening_balance_is_refused_and_says_what_to_do(api):
    account = an_account(api)

    again = api.post(
        "/api/v1/position/opening-balance/",
        {
            "kind": "account",
            "record_id": account["id"],
            "amount_minor": 1,
            "effective_on": "2026-03-01",
        },
        format="json",
    )

    assert again.status_code == 400
    assert "adjustment" in str(again.json()).lower()


def test_an_opening_balance_for_somebody_elses_record_is_a_404(two_clients):
    mine, theirs_client = two_clients
    account = an_account(mine)

    theirs = theirs_client.post(
        "/api/v1/position/opening-balance/",
        {
            "kind": "account",
            "record_id": account["id"],
            "amount_minor": 1,
            "effective_on": "2026-03-01",
        },
        format="json",
    )

    assert theirs.status_code == 404
    assert (
        mine.get(f"{ACCOUNTS}{account['id']}/").json()["current_balance"][
            "amount_minor"
        ]
        == 400_000
    )


# --- restating, and the history it leaves --------------------------------


def test_a_valuation_restates_and_keeps_the_figure_before_it(api):
    asset = an_asset(api)

    after = api.post(
        f"{ASSETS}{asset['id']}/valuation/",
        {
            "value_minor": 31_000_000,
            "valued_on": "2026-11-01",
            "memo": "Agent's estimate",
        },
        format="json",
    )

    assert after.status_code == 200, after.json()
    assert after.json()["value"]["amount_minor"] == 31_000_000
    assert after.json()["valued_on"] == "2026-11-01"

    history = api.get("/api/v1/position/history/").json()
    assert [row["source"] for row in history["results"]] == ["valuation", "opening"]
    # The difference, not the figure — posting the whole new value would
    # show a plot of land bought twice.
    lines = history["results"][0]["lines"]
    assert sum(line["debit_minor"] for line in lines) == 6_000_000


def test_an_adjustment_restates_what_is_left_to_pay(api):
    loan = a_liability(api)

    after = api.post(
        f"{LIABILITIES}{loan['id']}/adjustment/",
        {"outstanding_minor": 11_000_000, "effective_on": "2026-12-01"},
        format="json",
    )

    assert after.status_code == 200, after.json()
    assert after.json()["outstanding"]["amount_minor"] == 11_000_000


def test_a_reversal_posts_its_mirror_and_keeps_both(api):
    account = an_account(api)
    entry = api.get("/api/v1/position/history/").json()["results"][0]

    undone = api.post(
        f"/api/v1/position/entries/{entry['id']}/reversal/", {}, format="json"
    )

    assert undone.status_code == 201, undone.json()
    assert undone.json()["source"] == "reversal"
    assert undone.json()["reverses_id"] == entry["id"]

    assert api.get("/api/v1/position/history/").json()["total_count"] == 2
    assert (
        api.get(f"{ACCOUNTS}{account['id']}/").json()["current_balance"][
            "amount_minor"
        ]
        == 0
    )


def test_the_history_names_the_ledger_accounts_a_line_moved(api):
    an_account(api)

    entry = api.get("/api/v1/position/history/").json()["results"][0]
    classifications = {line["classification"] for line in entry["lines"]}

    assert classifications == {"asset", "equity"}
    assert all(line["ledger_account_name"] for line in entry["lines"])


def test_a_system_accounts_name_is_a_sentence_and_not_its_key(api):
    """A reader must never be shown `opening_balances`.

    Two kinds of ledger account meet on an entry: the record's own, named
    by whoever recorded it, and a **system** one whose `name` column holds
    its key because the engine has no reader to word it for. Sending that
    column through was live for one commit, and the history screen read
    *opening_balances* in both languages -- which no refusal gate and no
    language sweep looks at, since it is neither a refusal nor a label
    anybody declared.
    """
    an_account(api)

    for tongue, expected in (("en", "Opening balances"), ("sw", "Salio za kuanzia")):
        entry = api.get(
            "/api/v1/position/history/", HTTP_ACCEPT_LANGUAGE=tongue
        ).json()["results"][0]
        names = {line["ledger_account_name"] for line in entry["lines"]}

        # The owner's own words are never translated; the engine's always
        # are.
        assert expected in names
        assert not any(name in positions.SYSTEM_EQUITY for name in names)


# --- refusals -------------------------------------------------------------


def test_a_name_is_required_and_refused_by_field(api):
    """The defect this covers answered **500** before the language sweep
    caught it: `name` is optional on the serializer so a PATCH may omit
    it, and reading it as required turned a nameless POST into a crash."""
    refused = api.post(ACCOUNTS, {"currency": "TZS"}, format="json")

    assert refused.status_code == 400
    assert "name" in refused.json()


def test_an_unknown_account_type_is_refused(api):
    refused = api.post(
        ACCOUNTS,
        {"name": "Crypto", "account_type": "wallet", "currency": "TZS",
         "opened_on": "2026-01-15"},
        format="json",
    )

    assert refused.status_code == 400
    assert "account_type" in refused.json()


def test_an_effective_date_in_the_future_is_refused(api):
    refused = api.post(
        ACCOUNTS,
        {"name": "CRDB", "currency": "TZS", "opened_on": "2099-01-01"},
        format="json",
    )

    assert refused.status_code == 400


def test_a_fractional_amount_is_refused_rather_than_rounded(api):
    """§8: decimal-safe, no floating point. DRF refuses it at the field."""
    refused = api.post(
        ACCOUNTS,
        {
            "name": "CRDB",
            "currency": "TZS",
            "opened_on": "2026-01-15",
            "opening_balance_minor": 400_000.5,
        },
        format="json",
    )

    assert refused.status_code == 400
    assert "opening_balance_minor" in refused.json()


def test_a_refusal_is_written_in_the_language_that_asked(api):
    english = api.post(ACCOUNTS, {"currency": "TZS"}, format="json")
    swahili = api.post(
        ACCOUNTS,
        {"currency": "TZS"},
        format="json",
        headers={"Accept-Language": "sw"},
    )

    assert english.json()["name"] != swahili.json()["name"]


# --- two accounts in one database ----------------------------------------


@pytest.fixture
def two_clients(two_accounts):
    """Two signed-in clients, each with a position of their own.

    `two_accounts` is `test_isolation.py`'s fixture: it stands the
    single-user gate down for the length of the test so two identities can
    sign in, which is what makes the scoping testable *before* that gate
    is ever removed for real.
    """
    return two_accounts


def test_somebody_elses_account_is_a_404(two_clients):
    mine, theirs = two_clients
    account = an_account(mine)

    assert theirs.get(f"{ACCOUNTS}{account['id']}/").status_code == 404


def test_somebody_elses_account_cannot_be_changed(two_clients):
    mine, theirs = two_clients
    account = an_account(mine)

    changed = theirs.patch(
        f"{ACCOUNTS}{account['id']}/", {"name": "Mine now"}, format="json"
    )

    assert changed.status_code == 404
    assert mine.get(f"{ACCOUNTS}{account['id']}/").json()["name"] == "CRDB current"


def test_somebody_elses_asset_cannot_be_revalued(two_clients):
    mine, theirs = two_clients
    asset = an_asset(mine)

    revalued = theirs.post(
        f"{ASSETS}{asset['id']}/valuation/",
        {"value_minor": 1, "valued_on": "2026-11-01"},
        format="json",
    )

    assert revalued.status_code == 404
    assert (
        mine.get(f"{ASSETS}{asset['id']}/").json()["value"]["amount_minor"]
        == 25_000_000
    )


def test_somebody_elses_liability_cannot_be_adjusted(two_clients):
    mine, theirs = two_clients
    loan = a_liability(mine)

    adjusted = theirs.post(
        f"{LIABILITIES}{loan['id']}/adjustment/",
        {"outstanding_minor": 0, "effective_on": "2026-12-01"},
        format="json",
    )

    assert adjusted.status_code == 404


def test_somebody_elses_entry_cannot_be_reversed(two_clients):
    mine, theirs = two_clients
    an_account(mine)
    entry = mine.get("/api/v1/position/history/").json()["results"][0]

    undone = theirs.post(
        f"/api/v1/position/entries/{entry['id']}/reversal/", {}, format="json"
    )

    assert undone.status_code == 404
    assert mine.get("/api/v1/position/history/").json()["total_count"] == 1


def test_one_accounts_loan_does_not_move_the_others_net_worth(two_clients):
    """The arithmetic half of isolation, which the list sweep cannot see.

    A leak here would not show up as somebody else's record appearing in a
    list; it would show up as a **total** that is wrong, which is the
    harder thing to notice.
    """
    mine, theirs = two_clients
    an_asset(mine)
    before = mine.get(POSITION).json()["totals"][0]["net_worth_minor"]

    a_liability(theirs)

    after = mine.get(POSITION).json()["totals"][0]["net_worth_minor"]
    assert after == before == 25_000_000


def test_the_history_shows_only_the_callers_entries(two_clients):
    mine, theirs = two_clients
    an_account(mine)
    an_asset(theirs)

    assert mine.get("/api/v1/position/history/").json()["total_count"] == 1
    assert theirs.get("/api/v1/position/history/").json()["total_count"] == 1


# --- supporting documents -------------------------------------------------


def test_an_asset_can_point_at_one_of_the_owners_documents(api):
    asset = an_asset(api)
    document = api.post(
        "/api/v1/documents/",
        {"kind": "other", "title": "Title deed"},
        format="json",
    )
    assert document.status_code == 201, document.json()

    linked = api.post(
        f"{ASSETS}{asset['id']}/documents/",
        {"document_id": document.json()["id"]},
        format="json",
    )

    assert linked.status_code == 200, linked.json()
    assert linked.json()["document_ids"] == [document.json()["id"]]


@pytest.mark.parametrize(
    "method,url",
    [
        ("get", POSITION),
        ("get", "/api/v1/position/history/"),
        ("get", "/api/v1/position/kinds/"),
        ("post", "/api/v1/position/opening-balance/"),
        ("get", ACCOUNTS),
        ("post", ACCOUNTS),
        ("get", f"{ACCOUNTS}1/"),
        ("patch", f"{ACCOUNTS}1/"),
        ("get", ASSETS),
        ("post", ASSETS),
        ("get", f"{ASSETS}1/"),
        ("patch", f"{ASSETS}1/"),
        ("post", f"{ASSETS}1/valuation/"),
        ("post", f"{ASSETS}1/documents/"),
        ("delete", f"{ASSETS}1/documents/"),
        ("get", LIABILITIES),
        ("post", LIABILITIES),
        ("get", f"{LIABILITIES}1/"),
        ("patch", f"{LIABILITIES}1/"),
        ("post", f"{LIABILITIES}1/adjustment/"),
        ("post", "/api/v1/position/entries/1/reversal/"),
    ],
)
def test_every_position_endpoint_needs_credentials(anon, ledger, method, url):
    """All twenty-one of them, listed rather than swept.

    `IsAccountOwner` is the only permission class in this product, so this
    holds for the same reason it holds everywhere -- but a position is the
    most sensitive thing this product stores about somebody's money, and a
    view added later with the permission forgotten would answer 200. The
    list is spelled out so a twenty-second has to be added here too.
    """
    assert getattr(anon, method)(url, {}, format="json").status_code == 401


def test_a_document_that_is_not_the_owners_is_a_404(two_clients):
    """The one cross-runner check in this feature.

    `asset_documents` holds an id and no foreign key, so *is this document
    yours* has to be asked somewhere that can see both sets of tables.
    """
    mine, theirs = two_clients
    asset = an_asset(mine)
    document = theirs.post(
        "/api/v1/documents/",
        {"kind": "other", "title": "Theirs"},
        format="json",
    )

    linked = mine.post(
        f"{ASSETS}{asset['id']}/documents/",
        {"document_id": document.json()["id"]},
        format="json",
    )

    assert linked.status_code == 404
    assert mine.get(f"{ASSETS}{asset['id']}/").json()["document_ids"] == []
