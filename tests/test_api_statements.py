"""Financial statements over the wire.

Release 2 Phase K. `tests/test_statements.py` holds the shaping rules and
`tests/test_posting.py` the ledger beneath them; this drives the
endpoints — the payloads a client reads, the documents §8 produces, the
copy §9 keeps, and the 404 somebody else's statement answers with.
"""

from __future__ import annotations

import pytest

from lifepilot import statements
from lifepilot_api import documents

from tests.test_isolation import two_accounts  # noqa: F401

INCOME = "/api/v1/statements/income/"
POSITION = "/api/v1/statements/position/"
COMPARATIVE = "/api/v1/statements/comparative/"
SAVED = "/api/v1/statements/saved/"
FORMATS = "/api/v1/statements/formats/"
ACCOUNTS = "/api/v1/position/accounts/"
TRANSACTIONS = "/api/v1/transactions/"

TODAY = "2026-12-20"


def an_account(client, *, name="CRDB current", opening=2_000_000, currency="TZS"):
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


def a_loan(client, outstanding=8_000_000):
    made = client.post(
        "/api/v1/position/liabilities/",
        {
            "name": "NMB home loan",
            "category": "bank_loan",
            "lender": "NMB",
            "currency": "TZS",
            "original_minor": 10_000_000,
            "outstanding_minor": outstanding,
            "interest_rate_bp": 1_550,
            "opened_on": "2026-01-01",
        },
        format="json",
    )
    assert made.status_code == 201, made.json()
    return made.json()


def an_asset(client, *, value=20_000_000, valued_on="2026-01-01"):
    made = client.post(
        "/api/v1/position/assets/",
        {
            "name": "Toyota Noah",
            "category": "vehicle",
            "currency": "TZS",
            "value_minor": value,
            "valued_on": valued_on,
        },
        format="json",
    )
    assert made.status_code == 201, made.json()
    return made.json()


def a_transaction(client, **overrides):
    body = {
        "type": "expense",
        "amount_minor": 600_000,
        "currency": "TZS",
        "category": "food",
        "date": "2026-02-12",
        "description": "Groceries",
    }
    body.update(overrides)
    made = client.post(TRANSACTIONS, body, format="json")
    assert made.status_code in (200, 201), made.json()
    return made.json()


def a_half_year(api):
    """A ledger with something on both sides of an income statement."""
    account = an_account(api)
    a_transaction(
        api,
        type="income",
        amount_minor=3_000_000,
        category="salary",
        date="2026-02-10",
        description="Salary",
        financial_account_id=account["id"],
    )
    a_transaction(api, financial_account_id=account["id"])
    return account


# --- §3: the income statement --------------------------------------------


class TestTheIncomeStatement:
    def test_it_totals_what_was_earned_and_spent(self, api):
        a_half_year(api)

        body = api.get(f"{INCOME}?period=months&from=2026-01-01&to=2026-06-01").json()
        one = body["statements"][0]

        assert one["total_income"]["amount_minor"] == 3_000_000
        assert one["total_expenses"]["amount_minor"] == 600_000
        assert one["net"]["amount_minor"] == 2_400_000
        assert one["is_surplus"] is True

    def test_the_period_comes_back_as_asked(self, api):
        a_half_year(api)

        body = api.get(f"{INCOME}?period=months&from=2026-01-01&to=2026-06-01").json()

        assert body["period"]["from"] == "2026-01-01"
        assert body["period"]["to"] == "2026-06-30"

    def test_categories_sit_under_their_sections(self, api):
        a_half_year(api)

        body = api.get(f"{INCOME}?period=months&from=2026-01-01&to=2026-06-01").json()
        one = body["statements"][0]

        earned = next(s for s in one["income"] if s["key"] == "earned")
        assert [line["key"] for line in earned["lines"]] == ["salary"]
        assert earned["label"]
        assert earned["lines"][0]["label"] == "Salary"
        # The id a drill-through takes, and a count so a client knows
        # whether expanding is worth a tap.
        assert earned["lines"][0]["ledger_account_id"] > 0
        assert earned["lines"][0]["count"] == 1

    def test_a_loan_is_not_income_and_its_principal_is_not_an_expense(self, api):
        """§3's exclusions, which are structural rather than a filter.

        Neither event posts to an income or expense account, so neither
        can reach a statement built from them. Only the **interest**
        does, which is the same sentence §3 asks for under loan interest.
        """
        account = an_account(api)
        loan = a_loan(api)
        a_transaction(
            api,
            type="income",
            amount_minor=1_000_000,
            category="other",
            date="2026-03-01",
            description="Loan advanced",
            financial_account_id=account["id"],
            counterpart_kind="liability",
            counterpart_id=loan["id"],
        )
        a_transaction(
            api,
            amount_minor=240_000,
            category="loans",
            date="2026-04-05",
            description="Instalment",
            financial_account_id=account["id"],
            counterpart_kind="liability",
            counterpart_id=loan["id"],
            interest_minor=40_000,
        )

        one = api.get(
            f"{INCOME}?period=months&from=2026-01-01&to=2026-06-01"
        ).json()["statements"][0]

        assert one["total_income"]["amount_minor"] == 0
        # The interest only. The 200,000 of principal reduced the debt.
        assert one["total_expenses"]["amount_minor"] == 40_000

    def test_a_transfer_is_on_neither_side(self, api):
        source = an_account(api, name="Cash")
        destination = an_account(api, name="Bank", opening=0)
        a_transaction(
            api,
            amount_minor=300_000,
            date="2026-03-02",
            financial_account_id=source["id"],
            counterpart_kind="account",
            counterpart_id=destination["id"],
        )

        one = api.get(
            f"{INCOME}?period=months&from=2026-01-01&to=2026-06-01"
        ).json()["statements"][0]

        assert one["total_income"]["amount_minor"] == 0
        assert one["total_expenses"]["amount_minor"] == 0

    def test_a_period_counts_only_what_moved_inside_it(self, api):
        account = an_account(api)
        a_transaction(
            api,
            type="income",
            amount_minor=500_000,
            category="salary",
            date="2026-02-10",
            financial_account_id=account["id"],
        )
        a_transaction(
            api,
            type="income",
            amount_minor=700_000,
            category="salary",
            date="2026-08-10",
            financial_account_id=account["id"],
        )

        first = api.get(f"{INCOME}?period=months&from=2026-01-01&to=2026-06-01").json()
        second = api.get(f"{INCOME}?period=months&from=2026-07-01&to=2026-12-01").json()

        assert first["statements"][0]["total_income"]["amount_minor"] == 500_000
        assert second["statements"][0]["total_income"]["amount_minor"] == 700_000

    @pytest.mark.parametrize("kind", ["day", "week"])
    def test_a_window_too_short_to_head_a_statement_is_refused(self, api, kind):
        an_account(api)

        refused = api.get(f"{INCOME}?period={kind}&anchor=2026-03-02")

        assert refused.status_code == 400
        assert "period" in refused.json()

    def test_every_statement_period_kind_resolves(self, api):
        a_half_year(api)

        for kind in ("month", "quarter", "half", "year"):
            answered = api.get(f"{INCOME}?period={kind}&anchor=2026-02-15")
            assert answered.status_code == 200, (kind, answered.json())


# --- §4: the statement of financial position ------------------------------


class TestTheStatementOfPosition:
    def test_it_is_cumulative_rather_than_a_period_sum(self, api):
        """§4's own warning, driven.

        The opening balance was in January and the salary in February, so
        a June statement holds both — a figure that counted only what
        moved inside the chosen period would show the salary alone.
        """
        a_half_year(api)

        body = api.get(f"{POSITION}?as_of=2026-06-30").json()
        one = body["statements"][0]

        assert one["total_assets"]["amount_minor"] == 2_000_000 + 3_000_000 - 600_000
        assert body["as_of"] == "2026-06-30"

    def test_net_worth_is_assets_less_liabilities(self, api):
        an_account(api)
        a_loan(api)

        one = api.get(f"{POSITION}?as_of=2026-06-30").json()["statements"][0]

        assert one["total_assets"]["amount_minor"] == 2_000_000
        assert one["total_liabilities"]["amount_minor"] == 8_000_000
        assert one["net_worth"]["amount_minor"] == -6_000_000

    def test_the_books_balance_and_say_so(self, api):
        a_half_year(api)
        a_loan(api)

        one = api.get(f"{POSITION}?as_of=2026-06-30").json()["statements"][0]

        assert one["balances"] is True

    def test_records_are_sectioned_the_way_the_directive_lists_them(self, api):
        an_account(api)
        an_asset(api)
        a_loan(api)

        one = api.get(f"{POSITION}?as_of=2026-06-30").json()["statements"][0]

        assert [section["key"] for section in one["assets"]] == ["bank", "vehicles"]
        assert [section["key"] for section in one["liabilities"]] == ["loans"]
        assert all(section["label"] for section in one["assets"])

    def test_a_date_before_anything_happened_is_empty_rather_than_wrong(self, api):
        a_half_year(api)

        one = api.get(f"{POSITION}?as_of=2025-06-30").json()["statements"]

        assert one == []


# --- §10: what a reader is told -------------------------------------------


class TestDisclosures:
    def test_a_transaction_naming_no_account_is_named(self, api):
        a_half_year(api)
        # No `financial_account_id`: recorded, and not in the books.
        a_transaction(api, amount_minor=50_000, date="2026-03-01")

        body = api.get(f"{INCOME}?period=months&from=2026-01-01&to=2026-06-01").json()
        kinds = [one["kind"] for one in body["disclosures"]]

        assert "unposted_transactions" in kinds
        note = next(
            one for one in body["disclosures"]
            if one["kind"] == "unposted_transactions"
        )
        assert note["count"] == 1
        assert note["note"]

    def test_an_old_valuation_is_named(self, api):
        an_account(api)
        an_asset(api, valued_on="2023-01-01")

        body = api.get(f"{POSITION}?as_of=2026-06-30").json()

        assert "stale_valuation" in [one["kind"] for one in body["disclosures"]]

    def test_a_statement_with_notes_is_still_reliable(self, api):
        """§10 asks for missing information to be *identified*, not for a
        statement to be withheld. Only a ledger that does not balance
        makes one unreliable."""
        a_half_year(api)
        a_transaction(api, amount_minor=50_000, date="2026-03-01")

        body = api.get(f"{INCOME}?period=months&from=2026-01-01&to=2026-06-01").json()

        assert body["disclosures"]
        assert body["is_reliable"] is True

    def test_a_clean_ledger_has_nothing_to_disclose(self, api):
        a_half_year(api)

        body = api.get(f"{INCOME}?period=months&from=2026-01-01&to=2026-06-01").json()

        assert body["disclosures"] == []


# --- §6: comparing two periods --------------------------------------------


class TestComparing:
    def test_it_compares_against_the_window_before(self, api):
        account = an_account(api)
        a_transaction(
            api,
            type="income",
            amount_minor=200_000,
            category="salary",
            date="2025-08-10",
            financial_account_id=account["id"],
        )
        a_transaction(
            api,
            type="income",
            amount_minor=250_000,
            category="salary",
            date="2026-02-10",
            financial_account_id=account["id"],
        )

        body = api.get(
            f"{COMPARATIVE}?period=months&from=2026-01-01&to=2026-06-01"
        ).json()

        assert body["against"]["from"] == "2025-07-01"
        assert body["against"]["to"] == "2025-12-31"

        row = body["changes"][0]
        assert row["income"]["was"]["amount_minor"] == 200_000
        assert row["income"]["now"]["amount_minor"] == 250_000
        assert row["income"]["difference"]["amount_minor"] == 50_000
        assert row["income"]["percent"] == pytest.approx(25.0)

    def test_a_percentage_with_no_baseline_is_null(self, api):
        """§6: *avoid misleading percentages when the comparison baseline
        is zero or unavailable.* All three available lies are worse than
        silence, and the absolute difference beside it is always true."""
        account = an_account(api)
        a_transaction(
            api,
            type="income",
            amount_minor=400_000,
            category="salary",
            date="2026-02-10",
            financial_account_id=account["id"],
        )

        row = api.get(
            f"{COMPARATIVE}?period=months&from=2026-01-01&to=2026-06-01"
        ).json()["changes"][0]

        assert row["income"]["percent"] is None
        assert row["income"]["difference"]["amount_minor"] == 400_000

    def test_net_worth_is_compared_at_two_dates(self, api):
        a_half_year(api)

        row = api.get(
            f"{COMPARATIVE}?period=months&from=2026-01-01&to=2026-06-01"
        ).json()["changes"][0]

        # Nothing existed before 2026, so the earlier reading is nil.
        assert row["net_worth"]["was"]["amount_minor"] == 0
        assert row["net_worth"]["now"]["amount_minor"] == 4_400_000

    def test_an_explicit_comparison_window_is_honoured(self, api):
        a_half_year(api)

        body = api.get(
            f"{COMPARATIVE}?period=months&from=2026-07-01&to=2026-12-01"
            "&against_from=2026-01-01&against_to=2026-06-01"
        ).json()

        assert body["against"]["from"] == "2026-01-01"
        assert body["against"]["to"] == "2026-06-30"

    def test_section_trends_come_back(self, api):
        a_half_year(api)

        row = api.get(
            f"{COMPARATIVE}?period=months&from=2026-01-01&to=2026-06-01"
        ).json()["changes"][0]

        assert any(
            one["key"] == "everyday" for one in row["expense_sections"]
        )


# --- §3: expanding a category ---------------------------------------------


class TestDrillingIn:
    def test_a_category_opens_onto_its_postings(self, api):
        account = a_half_year(api)

        body = api.get(f"{INCOME}?period=months&from=2026-01-01&to=2026-06-01").json()
        line = body["statements"][0]["income"][0]["lines"][0]

        found = api.get(
            f"/api/v1/statements/lines/{line['ledger_account_id']}/"
            "?from=2026-01-01&to=2026-06-30"
        ).json()

        assert found["count"] == 1
        row = found["results"][0]
        assert row["entry_date"] == "2026-02-10"
        assert row["source"] == "income"
        # The string a client turns back into a transaction it can open.
        assert row["reference"].startswith("transaction:")
        assert row["credit"]["amount_minor"] == 3_000_000
        assert account["id"]

    def test_a_ledger_account_that_is_not_yours_is_a_404(self, two_accounts):
        mine, theirs = two_accounts
        an_account(theirs, name="Hers")
        hers = theirs.get(f"{POSITION}?as_of=2026-06-30").json()
        account_id = hers["statements"][0]["assets"][0]["lines"][0][
            "ledger_account_id"
        ]

        assert mine.get(f"/api/v1/statements/lines/{account_id}/").status_code == 404


# --- §8: the exports ------------------------------------------------------


class TestExports:
    def test_this_server_says_what_it_can_write(self, api):
        body = api.get(FORMATS).json()

        assert {one["id"] for one in body["formats"]} == {"pdf", "xlsx"}
        assert all(one["available"] for one in body["formats"])

    def test_an_income_statement_as_a_pdf(self, api):
        a_half_year(api)

        answered = api.get(
            "/api/v1/statements/income/export/"
            "?format=pdf&period=months&from=2026-01-01&to=2026-06-01"
        )

        assert answered.status_code == 200
        assert answered["Content-Type"] == "application/pdf"
        assert answered.content.startswith(b"%PDF-")
        assert "attachment" in answered["Content-Disposition"]

    def test_the_exported_figures_are_the_endpoints_figures(self, api):
        """§8's last requirement, read off the document itself.

        Both paths call the same `services` function with the same
        parameters, so this is checking a property of the code rather
        than of a renderer — which is why it can be checked at all.
        """
        from pypdf import PdfReader
        import io as _io

        a_half_year(api)

        answered = api.get(
            "/api/v1/statements/income/export/"
            "?format=pdf&period=months&from=2026-01-01&to=2026-06-01"
        )
        text = "".join(
            page.extract_text() for page in PdfReader(_io.BytesIO(answered.content)).pages
        )

        body = api.get(f"{INCOME}?period=months&from=2026-01-01&to=2026-06-01").json()
        total = body["statements"][0]["total_income"]["amount_minor"]

        assert f"{total:,}" in text
        assert "Income Statement" in text
        assert "LifePilot Finance" in text

    def test_a_statement_of_position_as_a_workbook(self, api):
        from openpyxl import load_workbook
        import io as _io

        a_half_year(api)

        answered = api.get(
            f"/api/v1/statements/position/export/?format=xlsx&as_of=2026-06-30"
        )

        assert answered.status_code == 200
        assert answered.content[:2] == b"PK"

        sheet = load_workbook(_io.BytesIO(answered.content)).active
        rendered = [
            str(row[0]) for row in sheet.iter_rows(values_only=True) if row[0]
        ]
        assert any("Statement of Financial Position" in one for one in rendered)
        assert any("Net worth" in one for one in rendered)

    def test_a_format_nobody_writes_is_refused_by_name(self, api):
        a_half_year(api)

        refused = api.get("/api/v1/statements/income/export/?format=csv")

        assert refused.status_code == 400
        assert refused.json()["code"] == "statement.format.unknown"

    def test_the_document_carries_what_the_directive_asks_for(self, api):
        """§8's list: branding, the reader, the title, the period, the
        currency, the categories, the totals and the notes."""
        from pypdf import PdfReader
        import io as _io

        a_half_year(api)
        a_transaction(api, amount_minor=50_000, date="2026-03-01")

        answered = api.get(
            "/api/v1/statements/income/export/"
            "?format=pdf&period=months&from=2026-01-01&to=2026-06-01"
        )
        text = "".join(
            page.extract_text() for page in PdfReader(_io.BytesIO(answered.content)).pages
        )

        for expected in (
            "LifePilot Finance",
            "Income Statement",
            "2026-01-01",
            "TZS",
            "Salary",
            "Total income",
            "Notes",
        ):
            assert expected in text, expected


# --- §9: a statement somebody issued --------------------------------------


class TestSavedStatements:
    def test_saving_one_keeps_the_figures_it_said(self, api):
        a_half_year(api)

        made = api.post(
            SAVED,
            {
                "kind": "income",
                "title": "First half 2026",
                "period": "months",
                "from": "2026-01-01",
                "to": "2026-06-01",
            },
            format="json",
        )

        assert made.status_code == 201, made.json()
        body = made.json()
        assert body["title"] == "First half 2026"
        assert body["figures"]["TZS"]["total_income_minor"] == 3_000_000
        assert body["generated_at"]

    def test_a_later_correction_does_not_change_it_silently(self, api):
        """§9's whole point.

        A reversal is posted at the **original** entry's date, so putting
        a February mistake right in December genuinely changes what a
        February statement says. That is correct bookkeeping, and a
        reader of the earlier copy has to be told.
        """
        account = an_account(api)
        first = a_transaction(api, financial_account_id=account["id"])

        saved = api.post(
            SAVED,
            {
                "kind": "income",
                "period": "months",
                "from": "2026-01-01",
                "to": "2026-06-01",
            },
            format="json",
        ).json()

        api.patch(
            f"{TRANSACTIONS}{first['id']}/", {"amount_minor": 900_000}, format="json"
        )

        again = api.get(f"{SAVED}{saved['id']}/").json()

        assert again["saved"]["figures"]["TZS"]["total_expenses_minor"] == 600_000
        assert again["now"]["TZS"]["total_expenses_minor"] == 900_000
        assert again["differs"] is True

    def test_an_untouched_statement_still_agrees(self, api):
        a_half_year(api)

        saved = api.post(
            SAVED,
            {
                "kind": "position",
                "as_of": "2026-06-30",
            },
            format="json",
        ).json()

        again = api.get(f"{SAVED}{saved['id']}/").json()

        assert again["differs"] is False

    def test_there_is_no_way_to_edit_one(self, api):
        """§9 exists to stop an issued report changing, and an endpoint
        that edited one would be the hole in it."""
        a_half_year(api)
        saved = api.post(
            SAVED, {"kind": "position", "as_of": "2026-06-30"}, format="json"
        ).json()

        assert api.patch(f"{SAVED}{saved['id']}/", {}, format="json").status_code == 405

    def test_removing_one(self, api):
        a_half_year(api)
        saved = api.post(
            SAVED, {"kind": "position", "as_of": "2026-06-30"}, format="json"
        ).json()

        assert api.delete(f"{SAVED}{saved['id']}/").status_code == 204
        assert api.get(SAVED).json()["count"] == 0

    def test_somebody_elses_saved_statement_is_a_404(self, two_accounts):
        mine, theirs = two_accounts
        an_account(theirs, name="Hers")
        hers = theirs.post(
            SAVED, {"kind": "position", "as_of": "2026-06-30"}, format="json"
        ).json()

        assert mine.get(f"{SAVED}{hers['id']}/").status_code == 404
        assert mine.delete(f"{SAVED}{hers['id']}/").status_code == 404
        assert mine.get(SAVED).json()["count"] == 0


# --- isolation ------------------------------------------------------------


class TestOneAccountsStatementsAreNotAnothers:
    def test_a_statement_holds_only_the_callers_figures(self, two_accounts):
        mine, theirs = two_accounts
        my_account = an_account(mine, name="Mine")
        her_account = an_account(theirs, name="Hers", opening=9_000_000)

        a_transaction(
            mine,
            type="income",
            amount_minor=100_000,
            category="salary",
            date="2026-02-10",
            financial_account_id=my_account["id"],
        )
        a_transaction(
            theirs,
            type="income",
            amount_minor=500_000,
            category="salary",
            date="2026-02-10",
            financial_account_id=her_account["id"],
        )

        window = "?period=months&from=2026-01-01&to=2026-06-01"
        assert mine.get(f"{INCOME}{window}").json()["statements"][0]["total_income"][
            "amount_minor"
        ] == 100_000
        assert theirs.get(f"{INCOME}{window}").json()["statements"][0]["total_income"][
            "amount_minor"
        ] == 500_000

    def test_a_position_is_one_persons(self, two_accounts):
        mine, theirs = two_accounts
        an_account(mine, name="Mine", opening=1_000_000)
        an_account(theirs, name="Hers", opening=9_000_000)

        assert mine.get(f"{POSITION}?as_of=2026-06-30").json()["statements"][0][
            "net_worth"
        ]["amount_minor"] == 1_000_000
        assert theirs.get(f"{POSITION}?as_of=2026-06-30").json()["statements"][0][
            "net_worth"
        ]["amount_minor"] == 9_000_000


# --- authorisation --------------------------------------------------------


@pytest.mark.parametrize(
    "method,url",
    [
        ("get", INCOME),
        ("get", POSITION),
        ("get", COMPARATIVE),
        ("get", FORMATS),
        ("get", SAVED),
        ("post", SAVED),
        ("get", f"{SAVED}1/"),
        ("delete", f"{SAVED}1/"),
        ("get", "/api/v1/statements/lines/1/"),
        ("get", "/api/v1/statements/income/export/"),
    ],
)
def test_every_statement_endpoint_needs_credentials(anon, ledger, method, url):
    """All ten, listed rather than swept.

    A statement is the most concentrated thing this product produces — one
    document holding every figure at once — so the list is spelled out and
    an eleventh has to be added here too.
    """
    assert getattr(anon, method)(url, {}, format="json").status_code == 401


def test_every_format_the_seam_names_can_be_rendered():
    """The seam's own list, against what is installed.

    `.[dev]` carries both writers so this runs on CI rather than being
    skipped everywhere — a test skipped everywhere reads as covered and
    is not.
    """
    assert set(documents.FORMATS) == set(documents.CONTENT_TYPES)
    for fmt in documents.FORMATS:
        assert documents.available(fmt), fmt


# --- the app's half -------------------------------------------------------


class TestTheAppHasWordsForEverySection:
    """`statement_labels.dart` against `statements.LABELS`.

    ## Why the app words these at all

    The server already translates a section name — `label_for` takes the
    request's language — so unlike an audit event this is not risk R78's
    shape, and the app could have shown `section.label` and stopped.

    The **mock** could not. A build with no backend has no reader to
    translate for, and a mock that wrote English would make the Kiswahili
    review build a build nobody can read — which is the inbox's lesson
    (`mock_notification_repository` sends templates and params, never
    sentences). So the mock sends the key with an empty label and the
    app's own catalogue supplies the words.

    That makes the app's catalogue a second copy of this one, and this
    gate is the price of it: a section the server gains and the app has no
    word for would read as a key on a Kiswahili screen, which is exactly
    what R78 was.
    """

    def labels(self) -> str:
        import pathlib

        root = pathlib.Path(__file__).resolve().parent.parent
        return (
            root / "mobile/lib/features/statements/domain/statement_labels.dart"
        ).read_text(encoding="utf-8")

    def sections(self) -> set[str]:
        return (
            set(statements.INCOME_GROUPS)
            | set(statements.EXPENSE_GROUPS)
            | {key for key, _ in statements.ASSET_SECTIONS}
            | {key for key, _ in statements.LIABILITY_SECTIONS}
        )

    def worded(self) -> set[str]:
        """The keys `StatementLabels.known` names, and only those.

        Scoped to that one method rather than to the file, because the
        same `'key' => strings.x` shape words the period kinds and the
        figure names a few lines below — reading the whole file would
        make this gate pass for the wrong reason and then fail for one.
        """
        import re

        source = self.labels()
        start = source.index("static String? known(")
        end = source.index("static String note(", start)

        return set(re.findall(r"'([a-z_]+)' => strings\.", source[start:end]))

    def test_the_app_names_every_section_the_server_sends(self):
        missing = sorted(self.sections() - self.worded())

        assert missing == [], (
            "a section the server sends and the app has no word for: in a "
            "build with no backend it would read as a key, and in a "
            "Kiswahili build it would read as English — add it to "
            f"`StatementLabels.known` and to both ARB files — {missing}"
        )

    def test_the_app_names_nothing_the_server_does_not_send(self):
        """The other direction, which rots quietly.

        A key the app words and the server never sends is a translated
        string nobody reads — the dead-ARB-key defect, which looks
        finished and is where the next person writes a second copy.
        """
        invented = sorted(self.worded() - self.sections())
        assert invented == [], (
            f"the app words a section the server has no such key for: {invented}"
        )

    def test_every_disclosure_kind_has_a_sentence_in_the_app(self):
        """All four, because the app shows its own rather than the server's.

        The counts are the server's — a fact about somebody's ledger — and
        the sentences are the app's, a fact about their language. A kind
        with no sentence falls back to the server's, which is English
        always in a mock build and correct in an API one, so the failure
        is quiet in exactly the build this product is reviewed in.
        """
        import pathlib
        import re

        root = pathlib.Path(__file__).resolve().parent.parent
        domain = (
            root / "mobile/lib/features/statements/domain/statement.dart"
        ).read_text(encoding="utf-8")

        # The app spells each kind as a named constant, so the gate reads
        # the constant's **value** rather than guessing its name: a rename
        # on either side should fail here loudly, and a camel-case guess
        # would fail for the wrong reason.
        named = {
            value: name
            for name, value in re.findall(
                r"static const String (\w+) = '([a-z_]+)';", domain
            )
        }

        source = self.labels()
        for kind in statements.DISCLOSURES:
            assert kind in named, (
                f"the app has no constant for the disclosure {kind}"
            )
            assert f"StatementNote.{named[kind]}" in source, kind


# --- §8: the workbook holds figures, not sentences about figures ---------


class TestTheWorkbookIsASpreadsheet:
    """Every amount in the workbook is a **number**, and it is the JSON's.

    This class is Phase K's own defect written down. `_xlsx` wrote
    `row.amount` — the formatted string the PDF shows — under a docstring
    that said the amounts were numbers and explained why that mattered:
    *a figure they can sum, sort and chart*, which is the whole reason
    somebody asks for a spreadsheet. Every cell was text, and nothing
    noticed, because the existing tests checked the status, the media
    type, the filename and the byte count — all of which were correct.

    It was found by **opening a produced workbook and reading it**, which
    is the only way it could have been. So this reads one too.
    """

    def a_quarter(self, api):
        account = an_account(api, opening=2_000_000)
        for month in (10, 11, 12):
            a_transaction(
                api,
                type="income",
                amount_minor=3_000_000,
                category="salary",
                date=f"2026-{month:02d}-05",
                description="Salary",
                financial_account_id=account["id"],
            )
            a_transaction(
                api,
                amount_minor=600_000,
                category="food",
                date=f"2026-{month:02d}-08",
                financial_account_id=account["id"],
            )

    def opened(self, api, url: str):
        import io

        from openpyxl import load_workbook

        answer = api.get(url)
        assert answer.status_code == 200, answer.content[:200]
        return load_workbook(io.BytesIO(answer.content)).active

    def test_every_amount_is_an_integer(self, api):
        self.a_quarter(api)
        sheet = self.opened(
            api,
            f"{INCOME.replace('income/', 'income/export/')}"
            "?format=xlsx&period=quarter&anchor=2026-11-15",
        )

        # Skipped: the banner row, whose B cell is the **currency code**
        # and whose A cell is empty. It is a column heading rather than a
        # figure, which is why the scan reads rows that have a label.
        figures = [
            row[1]
            for row in sheet.iter_rows(min_col=1, max_col=2, values_only=True)
            if row[1] is not None and row[0]
        ]

        assert figures, "the workbook has no figures at all"
        for value in figures:
            assert isinstance(value, int), (
                f"{value!r} is {type(value).__name__}, so a spreadsheet "
                "cannot sum it — Rule 2's integer minor units have to reach "
                "the cell, not a sentence about them"
            )

    def test_the_figures_are_the_ones_the_json_sends(self, api):
        """§8's *exported figures match the backend report calculations*.

        Asserted against a **read workbook** rather than against the code
        path, because the code path was already right when every figure in
        the file was text: both halves called the same `services`
        function, and the renderer then turned the answer into something
        nobody could calculate with.
        """
        self.a_quarter(api)
        window = "period=quarter&anchor=2026-11-15"

        body = api.get(f"{INCOME}?{window}").json()["statements"][0]
        sheet = self.opened(
            api, f"/api/v1/statements/income/export/?format=xlsx&{window}"
        )

        by_label = {
            str(row[0]).strip(): row[1]
            for row in sheet.iter_rows(min_col=1, max_col=2, values_only=True)
            if row[0] is not None
        }

        assert by_label["Total income"] == body["total_income"]["amount_minor"]
        assert (
            by_label["Total expenses"] == body["total_expenses"]["amount_minor"]
        )
        assert by_label["Net surplus"] == body["net"]["amount_minor"]

    def test_a_shilling_figure_is_not_shown_with_decimals(self, api):
        """TZS has no subunit, and a display format must not invent one.

        Rule 2's `currency_digits` arriving in a spreadsheet: `#,##0.00`
        over 9,000,000 shillings would read as *9,000,000.00*, which is
        the factor-of-a-hundred mistake wearing a decimal point.
        """
        self.a_quarter(api)
        sheet = self.opened(
            api,
            "/api/v1/statements/income/export/"
            "?format=xlsx&period=quarter&anchor=2026-11-15",
        )

        formats = {
            cell.number_format
            for row in sheet.iter_rows(min_col=2, max_col=2)
            for cell in row
            if isinstance(cell.value, int)
        }
        assert formats == {"#,##0"}, formats

    def test_a_heading_holds_no_figure_at_all(self, api):
        """Not a zero, and not an empty string.

        A column of numbers with `""` in the gaps is a column Excel reads
        as text, which is the same defect arriving through a different
        door.
        """
        self.a_quarter(api)
        sheet = self.opened(
            api,
            "/api/v1/statements/income/export/"
            "?format=xlsx&period=quarter&anchor=2026-11-15",
        )

        for row in sheet.iter_rows(min_col=1, max_col=2, values_only=True):
            if row[0] in ("Income", "Expenses"):
                assert row[1] is None, row
