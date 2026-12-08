"""Budgets, over HTTP.

A budget is a plan; what was spent against it is measured from the
transactions on every read. Most of what can go wrong here is a figure
that is right once and wrong after the next edit, so the measuring tests
change transactions and look again.
"""

from datetime import date

import pytest

from lifepilot import db
from lifepilot.models import Budget, Transaction

#: The account every record in these tests belongs to.
#:
#: Ownership is a required argument since Phase 1B step 5 (Rule 5), so a
#: test has to name an owner like any other caller. One named constant
#: rather than a bare 1 at two hundred call sites, and the cross-account
#: tests in `test_isolation.py` pass their own ids instead.
OWNER = 1


BUDGETS = "/api/v1/budgets/"
SUMMARY = "/api/v1/budgets/summary/"
MONTHS = "/api/v1/budgets/months/"
TRANSACTIONS = "/api/v1/transactions/"

TODAY = "2026-11-17"


def tx(day: int, amount: int, *, category="food", description="Thing", currency="TZS"):
    return Transaction(
        date=date(2026, 11, day),
        description=description,
        amount_cents=amount,
        category=category,
        currency=currency,
    )


def seed(ledger, *rows):
    for row in rows:
        db.add_transaction(ledger, row, owner_id=OWNER)


def get(api, url, **params):
    return api.get(url, {"today": TODAY, **params})


def make(api, **overrides):
    body = {
        "budget_type": "category",
        "category": "food",
        "amount_minor": 150_000,
        "currency": "TZS",
        "month": "2026-11",
    }
    body.update(overrides)
    return api.post(BUDGETS, body, format="json")


def board(api, **params):
    return get(api, SUMMARY, month="2026-11", **params).json()


def only(body, category: str) -> dict:
    return next(row for row in body["results"] if row["category"] == category)


# --- creating --------------------------------------------------------------


class TestCreating:
    def test_a_category_budget(self, api):
        response = make(api)

        assert response.status_code == 201
        body = response.json()
        assert body["budget_type"] == "category"
        assert body["category"] == "food"
        assert body["category_label"] == "Food"
        assert body["amount_minor"] == 150_000
        assert body["month"] == "2026-11"
        assert body["id"] > 0

    def test_an_overall_budget(self, api):
        response = make(api, budget_type="overall", category=None, amount_minor=800_000)

        assert response.status_code == 201
        assert response.json()["budget_type"] == "overall"
        assert response.json()["category"] is None
        assert response.json()["name"] == "Overall budget"

    def test_a_new_budget_starts_with_nothing_spent(self, api):
        body = make(api).json()

        assert body["spent_minor"] == 0
        assert body["remaining_minor"] == 150_000
        assert body["utilization"] == 0
        assert body["status"] == "on_track"

    def test_the_period_comes_back_with_it(self, api):
        body = make(api).json()

        assert body["period_start"] == "2026-11-01"
        assert body["period_end"] == "2026-11-30"
        assert body["period_type"] == "monthly"


class TestCreateValidation:
    @pytest.mark.parametrize("amount", [0, -5000, None, "", "lots"])
    def test_an_amount_that_is_not_an_amount_is_refused(self, api, amount):
        response = make(api, amount_minor=amount)

        assert response.status_code == 400
        assert "amount_minor" in response.json()

    def test_a_fractional_amount_is_refused(self, api):
        # Minor units are whole by definition.
        response = make(api, amount_minor=1500.5)

        assert response.status_code == 400

    def test_an_unsupported_currency_is_refused(self, api):
        response = make(api, currency="XYZ")

        assert response.status_code == 400
        assert "currency" in response.json()

    def test_a_category_that_is_not_a_spending_category_is_refused(self, api):
        response = make(api, category="salary")

        assert response.status_code == 400
        assert "category" in response.json()

    def test_a_category_budget_needs_a_category(self, api):
        response = make(api, category=None)

        assert response.status_code == 400

    def test_an_overall_budget_may_not_name_a_category(self, api):
        # Not silently dropped: a caller sending both has misunderstood
        # something, and the budget they would get is not the one meant.
        response = make(api, budget_type="overall", category="food")

        assert response.status_code == 400
        assert "category" in response.json()

    def test_an_unknown_type_is_refused(self, api):
        response = make(api, budget_type="weekly")

        assert response.status_code == 400
        assert "budget_type" in response.json()

    def test_a_month_that_is_not_a_month_is_refused(self, api):
        assert make(api, month="November").status_code == 400
        assert make(api, month="2026-13").status_code == 400


class TestDuplicates:
    def test_a_second_budget_for_the_same_category_and_month_is_refused(self, api):
        make(api)

        response = make(api, amount_minor=99_000)

        assert response.status_code == 400
        # Named, not a constraint violation: this is something a form can
        # show next to the category.
        assert "already" in response.json()["category"][0]

    def test_a_second_overall_budget_for_the_month_is_refused(self, api):
        make(api, budget_type="overall", category=None)

        response = make(api, budget_type="overall", category=None)

        assert response.status_code == 400

    def test_the_same_category_in_another_month_is_fine(self, api):
        make(api)

        assert make(api, month="2026-12").status_code == 201

    def test_another_category_in_the_same_month_is_fine(self, api):
        make(api)

        assert make(api, category="transport").status_code == 201


# --- measuring -------------------------------------------------------------


class TestSpending:
    @pytest.fixture(autouse=True)
    def records(self, ledger):
        seed(
            ledger,
            tx(1, 1_900_000, category="salary", description="Salary"),
            tx(3, -450_000, category="housing", description="Rent"),
            tx(9, -120_000, category="food", description="Market"),
            tx(14, -60_000, category="food", description="Lunches"),
            tx(20, -38_000, category="bills", description="LUKU"),
        )

    def test_a_category_budget_counts_only_its_own_category(self, api):
        make(api, category="food", amount_minor=200_000)

        food = only(board(api), "food")
        assert food["spent_minor"] == 180_000
        assert food["remaining_minor"] == 20_000
        assert food["transaction_count"] == 2

    def test_an_overall_budget_counts_the_whole_month(self, api):
        make(api, budget_type="overall", category=None, amount_minor=800_000)

        overall = board(api)["overall"]
        assert overall["spent_minor"] == 668_000
        assert overall["remaining_minor"] == 132_000

    def test_income_is_not_spending(self, api):
        make(api, budget_type="overall", category=None, amount_minor=800_000)

        # 1,900,000 came in and none of it is against the budget.
        assert board(api)["overall"]["spent_minor"] == 668_000

    def test_a_budget_with_no_spending_is_at_zero(self, api):
        make(api, category="education", amount_minor=50_000)

        education = only(board(api), "education")
        assert education["spent_minor"] == 0
        assert education["utilization"] == 0
        assert education["status"] == "on_track"

    def test_spending_outside_the_month_does_not_count(self, api, ledger):
        db.add_transaction(
            ledger,
            Transaction(
                date=date(2026, 10, 30),
                description="Last month",
                amount_cents=-500_000,
                category="food",
                currency="TZS",
            ),
         owner_id=OWNER)
        make(api, category="food", amount_minor=200_000)

        assert only(board(api), "food")["spent_minor"] == 180_000

    def test_the_month_before_has_its_own_figures(self, api, ledger):
        db.add_transaction(
            ledger,
            Transaction(
                date=date(2026, 10, 30),
                description="Last month",
                amount_cents=-90_000,
                category="food",
                currency="TZS",
            ),
         owner_id=OWNER)
        make(api, category="food", amount_minor=200_000, month="2026-10")

        october = get(api, SUMMARY, month="2026-10").json()
        assert only(october, "food")["spent_minor"] == 90_000

    def test_unbudgeted_spending_is_reported(self, api):
        # A category list that adds up to less than the month's spending
        # looks broken without it.
        make(api, category="food", amount_minor=200_000)

        assert board(api)["unbudgeted_spending_minor"] == 488_000

    def test_the_totals_cover_the_month(self, api):
        make(api, category="food", amount_minor=200_000)
        make(api, category="housing", amount_minor=500_000)

        body = board(api)
        assert body["total_budgeted_minor"] == 700_000
        assert body["total_spent_minor"] == 668_000


class TestStatus:
    """The four levels, and the boundaries between them."""

    @pytest.mark.parametrize(
        "spent,expected",
        [
            (0, "on_track"),
            (74_000, "on_track"),
            (75_000, "approaching"),
            (89_000, "approaching"),
            (90_000, "near_limit"),
            (100_000, "near_limit"),
            (100_001, "over"),
            (150_000, "over"),
        ],
    )
    def test_each_band(self, api, ledger, spent, expected):
        if spent:
            seed(ledger, tx(9, -spent, category="food"))
        make(api, category="food", amount_minor=100_000)

        assert only(board(api), "food")["status"] == expected

    def test_spending_the_last_shilling_is_not_overspending(self, api, ledger):
        seed(ledger, tx(9, -100_000, category="food"))
        make(api, category="food", amount_minor=100_000)

        food = only(board(api), "food")
        assert food["remaining_minor"] == 0
        assert food["status"] == "near_limit"
        assert food["overspend_minor"] == 0

    def test_utilization_is_not_capped_at_the_limit(self, api, ledger):
        # Rounding 150% down to 100% would hide the overspend this
        # feature exists to surface.
        seed(ledger, tx(9, -150_000, category="food"))
        make(api, category="food", amount_minor=100_000)

        food = only(board(api), "food")
        assert food["utilization"] == pytest.approx(1.5)
        assert food["utilization_percent"] == 150
        assert food["remaining_minor"] == -50_000
        assert food["overspend_minor"] == 50_000


class TestChangingTransactions:
    """A plan stores no total, so nothing needs recalculating — but the
    next read has to tell the truth, and that is what these check."""

    @pytest.fixture(autouse=True)
    def budget(self, api):
        make(api, category="food", amount_minor=100_000)

    def test_recording_an_expense_moves_the_budget(self, api):
        assert only(board(api), "food")["spent_minor"] == 0

        api.post(
            TRANSACTIONS,
            {
                "type": "expense",
                "amount_minor": 30_000,
                "category": "food",
                "date": "2026-11-09",
                "currency": "TZS",
            },
            format="json",
        )

        assert only(board(api), "food")["spent_minor"] == 30_000

    def test_recording_income_does_not(self, api):
        api.post(
            TRANSACTIONS,
            {
                "type": "income",
                "amount_minor": 500_000,
                "category": "salary",
                "date": "2026-11-09",
                "currency": "TZS",
            },
            format="json",
        )

        assert only(board(api), "food")["spent_minor"] == 0

    def test_editing_the_amount_moves_it(self, api):
        created = api.post(
            TRANSACTIONS,
            {
                "type": "expense",
                "amount_minor": 30_000,
                "category": "food",
                "date": "2026-11-09",
            },
            format="json",
        ).json()

        api.patch(
            f"{TRANSACTIONS}{created['id']}/", {"amount_minor": 80_000}, format="json"
        )

        assert only(board(api), "food")["spent_minor"] == 80_000

    def test_recategorising_moves_it_to_the_other_budget(self, api):
        make(api, category="transport", amount_minor=50_000)
        created = api.post(
            TRANSACTIONS,
            {
                "type": "expense",
                "amount_minor": 30_000,
                "category": "food",
                "date": "2026-11-09",
            },
            format="json",
        ).json()

        api.patch(
            f"{TRANSACTIONS}{created['id']}/", {"category": "transport"}, format="json"
        )

        body = board(api)
        assert only(body, "food")["spent_minor"] == 0
        assert only(body, "transport")["spent_minor"] == 30_000

    def test_deleting_the_expense_gives_the_budget_back(self, api):
        created = api.post(
            TRANSACTIONS,
            {
                "type": "expense",
                "amount_minor": 30_000,
                "category": "food",
                "date": "2026-11-09",
            },
            format="json",
        ).json()

        api.delete(f"{TRANSACTIONS}{created['id']}/")

        assert only(board(api), "food")["spent_minor"] == 0

    def test_moving_an_expense_out_of_the_month_removes_it(self, api):
        created = api.post(
            TRANSACTIONS,
            {
                "type": "expense",
                "amount_minor": 30_000,
                "category": "food",
                "date": "2026-11-09",
            },
            format="json",
        ).json()

        api.patch(
            f"{TRANSACTIONS}{created['id']}/", {"date": "2026-12-02"}, format="json"
        )

        assert only(board(api), "food")["spent_minor"] == 0


class TestCurrencies:
    def test_a_budget_only_counts_its_own_currency(self, api, ledger):
        # Never added together: there is no rate, and inventing one
        # would make up a figure.
        seed(
            ledger,
            tx(9, -50_000, category="food", currency="TZS"),
            tx(10, -1_599, category="food", currency="USD"),
        )
        make(api, category="food", amount_minor=100_000, currency="TZS")

        assert only(board(api), "food")["spent_minor"] == 50_000

    def test_a_board_can_be_asked_for_another_currency(self, api, ledger):
        seed(ledger, tx(10, -1_599, category="food", currency="USD"))
        make(api, category="food", amount_minor=5_000, currency="USD")

        body = board(api, currency="USD")
        assert body["currency"] == "USD"
        assert body["currency_digits"] == 2
        assert only(body, "food")["spent_minor"] == 1_599

    def test_the_budgets_decide_the_currency_not_the_transactions(
        self, api, ledger
    ):
        # Someone whose budgets are in shillings and who happened to
        # record one dollar expense is still budgeting in shillings.
        seed(ledger, tx(10, -1_599, category="food", currency="USD"))
        make(api, category="food", amount_minor=100_000, currency="TZS")

        assert board(api)["currency"] == "TZS"


# --- reading ---------------------------------------------------------------


class TestListing:
    def test_an_account_with_no_budgets_is_empty_rather_than_absent(self, api):
        body = board(api)

        assert body["results"] == []
        assert body["overall"] is None
        assert body["budget_count"] == 0
        assert body["total_budgeted_minor"] == 0

    def test_the_most_pressing_come_first(self, api, ledger):
        # A list ordered by name would bury the budget at 140%.
        seed(
            ledger,
            tx(9, -95_000, category="food"),
            tx(9, -10_000, category="transport"),
        )
        make(api, category="food", amount_minor=100_000)
        make(api, category="transport", amount_minor=100_000)

        assert [row["category"] for row in board(api)["results"]] == [
            "food",
            "transport",
        ]

    def test_the_overall_budget_is_called_out_separately(self, api):
        make(api, budget_type="overall", category=None, amount_minor=800_000)
        make(api, category="food", amount_minor=100_000)

        body = board(api)
        assert body["overall"]["budget_type"] == "overall"
        assert [row["category"] for row in body["results"]] == ["food"]

    def test_filtering_by_status(self, api, ledger):
        seed(ledger, tx(9, -150_000, category="food"))
        make(api, category="food", amount_minor=100_000)
        make(api, category="transport", amount_minor=100_000)

        body = get(api, BUDGETS, month="2026-11", status="over").json()

        assert [row["category"] for row in body["results"]] == ["food"]

    def test_filtering_by_type(self, api):
        make(api, budget_type="overall", category=None, amount_minor=800_000)
        make(api, category="food", amount_minor=100_000)

        body = get(api, BUDGETS, month="2026-11", budget_type="overall").json()

        assert len(body["results"]) == 1
        assert body["results"][0]["budget_type"] == "overall"

    def test_filtering_by_category(self, api):
        make(api, category="food", amount_minor=100_000)
        make(api, category="transport", amount_minor=100_000)

        body = get(api, BUDGETS, month="2026-11", category="transport").json()

        assert len(body["results"]) == 1

    def test_an_unknown_status_is_refused(self, api):
        assert get(api, BUDGETS, status="doomed").status_code == 400

    def test_an_unknown_month_is_refused(self, api):
        assert get(api, BUDGETS, month="November").status_code == 400


class TestSummaryCounts:
    def test_counts_by_state(self, api, ledger):
        seed(
            ledger,
            tx(9, -150_000, category="food"),
            tx(9, -92_000, category="transport"),
            tx(9, -10_000, category="bills"),
        )
        make(api, category="food", amount_minor=100_000)
        make(api, category="transport", amount_minor=100_000)
        make(api, category="bills", amount_minor=100_000)

        counts = board(api)["counts"]

        assert counts == {
            "on_track": 1,
            "approaching": 0,
            "near_limit": 1,
            "over": 1,
        }

    def test_the_overall_budget_is_counted_too(self, api, ledger):
        seed(ledger, tx(9, -50_000, category="food"))
        make(api, budget_type="overall", category=None, amount_minor=100_000)

        assert board(api)["counts"]["on_track"] == 1
        assert board(api)["budget_count"] == 1


class TestOneBudget:
    def test_comes_back_by_id_with_its_spending(self, api, ledger):
        seed(ledger, tx(9, -40_000, category="food"))
        created = make(api, category="food", amount_minor=100_000).json()

        body = api.get(f"{BUDGETS}{created['id']}/", {"today": TODAY}).json()

        assert body["spent_minor"] == 40_000
        assert body["status"] == "on_track"

    def test_a_budget_that_is_not_there(self, api):
        assert api.get(f"{BUDGETS}999/").status_code == 404


class TestEditing:
    def test_changing_the_amount_remeasures_the_status(self, api, ledger):
        seed(ledger, tx(9, -80_000, category="food"))
        created = make(api, category="food", amount_minor=200_000).json()
        assert created["status"] == "on_track"

        body = api.patch(
            f"{BUDGETS}{created['id']}/", {"amount_minor": 80_000}, format="json"
        ).json()

        assert body["amount_minor"] == 80_000
        assert body["status"] == "near_limit"
        assert body["spent_minor"] == 80_000

    def test_changing_the_category_moves_the_spending(self, api, ledger):
        seed(
            ledger,
            tx(9, -80_000, category="food"),
            tx(9, -10_000, category="transport"),
        )
        created = make(api, category="food", amount_minor=100_000).json()

        body = api.patch(
            f"{BUDGETS}{created['id']}/", {"category": "transport"}, format="json"
        ).json()

        assert body["category"] == "transport"
        assert body["spent_minor"] == 10_000

    def test_moving_onto_an_occupied_slot_is_refused(self, api):
        make(api, category="food", amount_minor=100_000)
        created = make(api, category="transport", amount_minor=100_000).json()

        response = api.patch(
            f"{BUDGETS}{created['id']}/", {"category": "food"}, format="json"
        )

        assert response.status_code == 400

    def test_an_empty_patch_is_refused(self, api):
        created = make(api).json()

        assert api.patch(f"{BUDGETS}{created['id']}/", {}, format="json").status_code == 400

    def test_a_budget_that_is_not_there(self, api):
        response = api.patch(f"{BUDGETS}999/", {"amount_minor": 1000}, format="json")

        assert response.status_code == 404


class TestDeleting:
    def test_removes_it(self, api):
        created = make(api).json()

        assert api.delete(f"{BUDGETS}{created['id']}/").status_code == 204
        assert board(api)["results"] == []

    def test_deleting_a_budget_leaves_the_transactions_alone(self, api, ledger):
        seed(ledger, tx(9, -40_000, category="food"))
        created = make(api).json()

        api.delete(f"{BUDGETS}{created['id']}/")

        assert db.count_transactions(ledger, owner_id=OWNER) == 1

    def test_a_budget_that_is_already_gone(self, api):
        created = make(api).json()
        api.delete(f"{BUDGETS}{created['id']}/")

        assert api.delete(f"{BUDGETS}{created['id']}/").status_code == 404


# --- the CLI's standing budgets -------------------------------------------


class TestStandingBudgets:
    """The CLI sets a limit per category with no month. One table."""

    def test_a_standing_budget_appears_in_every_month(self, api, ledger):
        db.set_budget(ledger, Budget(category="food", monthly_cents=100_000),
                      owner_id=OWNER)

        for month in ("2026-10", "2026-11", "2027-03"):
            body = get(api, SUMMARY, month=month).json()
            assert only(body, "food")["amount_minor"] == 100_000
            assert only(body, "food")["is_recurring"] is True

    def test_a_budget_written_for_the_month_wins(self, api):
        make(api, category="food", amount_minor=100_000, month=None)
        make(api, category="food", amount_minor=250_000, month="2026-11")

        november = only(get(api, SUMMARY, month="2026-11").json(), "food")
        december = only(get(api, SUMMARY, month="2026-12").json(), "food")

        assert november["amount_minor"] == 250_000
        assert december["amount_minor"] == 100_000

    def test_the_app_and_the_cli_see_the_same_budgets(self, api, ledger):
        make(api, category="food", amount_minor=250_000, month=None)

        assert [b.category for b in db.list_budgets(ledger, owner_id=OWNER)] == ["food"]
        assert db.list_budgets(ledger, owner_id=OWNER)[0].monthly_cents == 250_000


class TestMonthsWithBudgets:
    def test_lists_the_months_that_have_one(self, api):
        make(api, month="2026-11")
        make(api, category="transport", month="2026-09")

        assert get(api, MONTHS).json()["results"] == ["2026-11", "2026-09"]

    def test_standing_budgets_are_not_months(self, api):
        make(api, month=None)

        assert get(api, MONTHS).json()["results"] == []


# --- the door --------------------------------------------------------------


class TestAuthentication:
    @pytest.mark.parametrize(
        "method,url",
        [
            ("get", BUDGETS),
            ("post", BUDGETS),
            ("get", SUMMARY),
            ("get", MONTHS),
            ("get", f"{BUDGETS}1/"),
            ("patch", f"{BUDGETS}1/"),
            ("delete", f"{BUDGETS}1/"),
        ],
    )
    def test_every_budget_endpoint_needs_credentials(self, anon, ledger, method, url):
        assert getattr(anon, method)(url, {}, format="json").status_code == 401

    def test_a_stranger_cannot_read_a_budget_that_exists(self, ledger, anon):
        # Seeded through the database so the only credential in play is
        # the stranger's.
        plan_id = db.add_budget_plan(ledger,
            kind="category",
            category="food",
            amount=100_000,
            currency="TZS",
            month="2026-11", owner_id=OWNER)

        assert anon.get(f"{BUDGETS}{plan_id}/").status_code == 401

    def test_a_stranger_cannot_delete_one(self, ledger, anon):
        plan_id = db.add_budget_plan(ledger,
            kind="category",
            category="food",
            amount=100_000,
            currency="TZS",
            month="2026-11", owner_id=OWNER)

        anon.delete(f"{BUDGETS}{plan_id}/")

        assert db.get_budget_plan(ledger, plan_id, owner_id=OWNER) is not None


# --- money -----------------------------------------------------------------


class TestPrecision:
    def test_amounts_are_integers(self, api, ledger):
        seed(ledger, tx(9, -33_333, category="food"))
        make(api, category="food", amount_minor=100_000)

        food = only(board(api), "food")
        for key, value in food.items():
            if key.endswith("_minor"):
                assert isinstance(value, int), key

    def test_a_large_budget_survives(self, api):
        body = make(api, amount_minor=9_007_199_254_740_993).json()

        assert body["amount_minor"] == 9_007_199_254_740_993

    def test_a_whole_unit_currency_keeps_its_digits(self, api):
        assert make(api).json()["currency_digits"] == 0


class TestLegacyBudgetsFromTheCli:
    """The CLI's budgets are in the legacy two-decimal currency.

    Someone who used the terminal first and the app later has budgets in
    both; the board picks one currency and shows that one, because
    adding shillings to dollars needs a rate nobody has.
    """

    def test_a_cli_budget_is_stamped_with_the_legacy_currency(self, ledger):
        db.set_budget(ledger, Budget(category="food", monthly_cents=100_000),
                      owner_id=OWNER)

        stored = db.list_budget_plans(ledger, owner_id=OWNER)
        assert stored[0].currency == "USD"
        assert stored[0].is_recurring is True

    def test_it_is_visible_in_its_own_currency(self, api, ledger):
        db.set_budget(ledger, Budget(category="food", monthly_cents=100_000),
                      owner_id=OWNER)

        body = get(api, SUMMARY, month="2026-11", currency="USD").json()

        assert only(body, "food")["amount_minor"] == 100_000

    def test_setting_the_same_category_twice_replaces_it(self, ledger):
        db.set_budget(ledger, Budget(category="food", monthly_cents=100_000),
                      owner_id=OWNER)
        db.set_budget(ledger, Budget(category="food", monthly_cents=120_000),
                      owner_id=OWNER)

        assert len(db.list_budgets(ledger, owner_id=OWNER)) == 1
        assert db.list_budgets(ledger, owner_id=OWNER)[0].monthly_cents == 120_000
