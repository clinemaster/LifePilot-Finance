"""The dashboard and reporting endpoints, over HTTP."""

from datetime import date

import pytest

from lifepilot import db
from lifepilot.models import Transaction

#: The account every record in these tests belongs to.
#:
#: Ownership is a required argument since Phase 1B step 5 (Rule 5), so a
#: test has to name an owner like any other caller. One named constant
#: rather than a bare 1 at two hundred call sites, and the cross-account
#: tests in `test_isolation.py` pass their own ids instead.
OWNER = 1


DASHBOARD = "/api/v1/dashboard/summary/"
SUMMARY = "/api/v1/reports/summary/"
ANNUAL = "/api/v1/reports/annual/"
COMPARISON = "/api/v1/reports/comparison/"
CATEGORIES = "/api/v1/reports/categories/"
YEARS = "/api/v1/reports/years/"

#: Pinned, so "this month" is November 2026 in every test and nothing
#: depends on the day the suite happens to run.
TODAY = "2026-11-17"


def tx(
    day: date,
    amount: int,
    *,
    category: str = "food",
    description: str = "Thing",
    currency: str = "TZS",
) -> Transaction:
    return Transaction(
        date=day,
        description=description,
        amount_cents=amount,
        category=category,
        currency=currency,
    )


def seed(ledger, *rows):
    for row in rows:
        db.add_transaction(ledger, row, owner_id=OWNER)


@pytest.fixture
def november(ledger):
    """A month with both sides of the ledger in it."""
    seed(
        ledger,
        tx(date(2026, 11, 1), 1_900_000, category="salary", description="Salary"),
        tx(date(2026, 11, 3), -450_000, category="housing", description="Rent"),
        tx(date(2026, 11, 9), -12_000, category="food", description="Lunch"),
        tx(date(2026, 11, 9), -1_500, category="transport", description="Daladala"),
        tx(date(2026, 11, 16), -38_000, category="bills", description="LUKU"),
    )
    return ledger


def get(api, url, **params):
    return api.get(url, {"today": TODAY, **params})


# --- the figures -----------------------------------------------------------


class TestTotals:
    def test_income_expenses_and_net(self, api, november):
        body = get(api, SUMMARY, period="month", anchor="2026-11-09").json()

        assert body["totals"]["income_minor"] == 1_900_000
        assert body["totals"]["expense_minor"] == 501_500
        # Income minus expenses, from the server.
        assert body["totals"]["net_minor"] == 1_398_500
        assert body["totals"]["count"] == 5

    def test_expenses_are_a_positive_magnitude(self, api, november):
        body = get(api, SUMMARY, period="month", anchor="2026-11-09").json()

        assert body["totals"]["expense_minor"] > 0

    def test_net_can_be_negative(self, api, ledger):
        seed(ledger, tx(date(2026, 11, 2), -40_000))

        body = get(api, SUMMARY, period="month", anchor="2026-11-09").json()

        assert body["totals"]["net_minor"] == -40_000

    def test_an_empty_period_is_zero_rather_than_missing(self, api, november):
        body = get(api, SUMMARY, period="month", anchor="2020-04-09").json()

        assert body["totals"] == {
            "currency": "TZS",
            "income_minor": 0,
            "expense_minor": 0,
            "net_minor": 0,
            "count": 0,
        }
        assert body["categories"] == []

    def test_zero_income_does_not_break_anything(self, api, ledger):
        seed(ledger, tx(date(2026, 11, 2), -40_000))

        body = get(api, SUMMARY, period="month", anchor="2026-11-09").json()

        assert body["totals"]["income_minor"] == 0
        assert body["metrics"]["daily_average_income_minor"] == 0

    def test_zero_expenses_does_not_divide_by_zero(self, api, ledger):
        # The category breakdown divides by total spending. A month with
        # only income has none.
        seed(ledger, tx(date(2026, 11, 2), 900_000, category="salary"))

        body = get(api, SUMMARY, period="month", anchor="2026-11-09").json()

        assert body["totals"]["expense_minor"] == 0
        assert body["categories"] == []
        assert body["metrics"]["largest_category"] is None


class TestPeriods:
    @pytest.fixture(autouse=True)
    def records(self, ledger):
        seed(
            ledger,
            tx(date(2026, 11, 16), -1_000, description="Monday"),
            tx(date(2026, 11, 17), -2_000, description="Tuesday"),
            tx(date(2026, 11, 22), -4_000, description="Sunday"),
            tx(date(2026, 11, 23), -8_000, description="Next Monday"),
            tx(date(2026, 10, 15), -16_000, description="Last month"),
            tx(date(2025, 6, 1), -32_000, description="Last year"),
        )

    def test_a_day(self, api):
        body = get(api, SUMMARY, period="day", anchor="2026-11-17").json()

        assert body["totals"]["count"] == 1
        assert body["totals"]["expense_minor"] == 2_000
        assert body["period"]["from"] == body["period"]["to"] == "2026-11-17"

    def test_a_week_runs_monday_to_sunday(self, api):
        body = get(api, SUMMARY, period="week", anchor="2026-11-17").json()

        assert body["period"]["from"] == "2026-11-16"
        assert body["period"]["to"] == "2026-11-22"
        # The following Monday belongs to the next week, not this one.
        assert body["totals"]["expense_minor"] == 7_000

    def test_a_month(self, api):
        body = get(api, SUMMARY, period="month", anchor="2026-11-17").json()

        assert body["period"]["from"] == "2026-11-01"
        assert body["period"]["to"] == "2026-11-30"
        assert body["totals"]["expense_minor"] == 15_000

    def test_a_year(self, api):
        body = get(api, SUMMARY, period="year", anchor="2026-05-05").json()

        assert body["period"]["from"] == "2026-01-01"
        assert body["period"]["to"] == "2026-12-31"
        assert body["totals"]["expense_minor"] == 31_000

    def test_a_custom_range(self, api):
        body = get(api, SUMMARY, period="custom", **{"from": "2026-11-17", "to": "2026-11-22"}).json()

        assert body["totals"]["expense_minor"] == 6_000

    def test_a_historical_month_is_still_available(self, api):
        # Nothing expires. A year-old month answers exactly as it did.
        body = get(api, SUMMARY, period="month", anchor="2025-06-15").json()

        assert body["totals"]["expense_minor"] == 32_000

    def test_the_period_is_echoed_back(self, api):
        # So the screen labels what was actually computed rather than
        # what it thinks it asked for.
        body = get(api, SUMMARY, period="week", anchor="2026-11-17").json()

        assert body["period"]["kind"] == "week"
        assert body["period"]["days"] == 7

    def test_an_unknown_period_is_refused(self, api):
        response = get(api, SUMMARY, period="fortnight")

        assert response.status_code == 400
        assert "period" in response.json()

    def test_a_backwards_custom_range_is_refused(self, api):
        response = get(
            api, SUMMARY, period="custom", **{"from": "2026-11-20", "to": "2026-11-01"}
        )

        assert response.status_code == 400

    def test_a_custom_range_without_an_end_is_refused(self, api):
        response = get(api, SUMMARY, period="custom", **{"from": "2026-11-01"})

        assert response.status_code == 400


class TestWhatTodayMeans:
    """The client says what day it is, because it is where the user is."""

    def test_the_current_month_is_reported_as_in_progress(self, api, november):
        body = get(api, SUMMARY, period="month", anchor="2026-11-09").json()

        assert body["is_in_progress"] is True

    def test_a_finished_month_is_not(self, api, november):
        body = get(api, SUMMARY, period="month", anchor="2026-10-09").json()

        assert body["is_in_progress"] is False

    def test_a_phone_an_hour_ahead_of_the_server_gets_its_own_month(
        self, api, november
    ):
        # Midnight on the 1st in Dar es Salaam is still November in UTC.
        # Whoever is holding the phone is in December, and the report they
        # asked for is the one their own date names.
        body = api.get(
            SUMMARY, {"period": "month", "anchor": "2026-12-01", "today": "2026-12-01"}
        ).json()

        assert body["period"]["from"] == "2026-12-01"
        assert body["is_in_progress"] is True

    def test_without_a_date_the_server_still_answers(self, api, november):
        # Falls back to the server's configured timezone rather than
        # refusing: a script calling this should not have to supply one.
        response = api.get(SUMMARY, {"period": "month", "anchor": "2026-11-09"})

        assert response.status_code == 200


# --- the shape of a report -------------------------------------------------


class TestCategories:
    def test_ranked_largest_first(self, api, november):
        body = get(api, SUMMARY, period="month", anchor="2026-11-09").json()

        amounts = [c["amount_minor"] for c in body["categories"]]
        assert amounts == sorted(amounts, reverse=True)
        assert body["categories"][0]["category"] == "housing"
        assert body["categories"][0]["rank"] == 1

    def test_shares_are_computed_and_add_up(self, api, november):
        body = get(api, SUMMARY, period="month", anchor="2026-11-09").json()

        shares = [c["share"] for c in body["categories"]]
        assert sum(shares) == pytest.approx(1.0)
        assert body["categories"][0]["share"] == pytest.approx(450_000 / 501_500)

    def test_each_entry_carries_a_label_and_a_count(self, api, november):
        body = get(api, SUMMARY, period="month", anchor="2026-11-09").json()

        housing = body["categories"][0]
        assert housing["label"] == "Housing"
        assert housing["count"] == 1

    def test_income_is_not_in_the_spending_breakdown(self, api, november):
        body = get(api, SUMMARY, period="month", anchor="2026-11-09").json()

        assert "salary" not in {c["category"] for c in body["categories"]}

    def test_the_drill_down_endpoint_agrees_with_the_report(self, api, november):
        report = get(api, SUMMARY, period="month", anchor="2026-11-09").json()
        drill = get(api, CATEGORIES, period="month", anchor="2026-11-09").json()

        assert drill["categories"] == report["categories"]
        assert drill["totals"] == report["totals"]


class TestTrendPoints:
    def test_a_week_has_seven(self, api, november):
        body = get(api, SUMMARY, period="week", anchor="2026-11-17").json()

        assert len(body["points"]) == 7

    def test_a_day_has_none(self, api, november):
        body = get(api, SUMMARY, period="day", anchor="2026-11-17").json()

        assert body["points"] == []

    def test_a_month_has_six(self, api, november):
        body = get(api, SUMMARY, period="month", anchor="2026-11-09").json()

        assert len(body["points"]) == 6

    def test_a_bucket_with_nothing_in_it_is_null_not_zero(self, api, ledger):
        # A day with no records is not a day on which nothing was spent
        # — the app draws null as a break in the line.
        seed(ledger, tx(date(2026, 11, 16), -1_000))

        body = get(api, SUMMARY, period="week", anchor="2026-11-17").json()

        assert body["points"][0]["expense_minor"] == 1_000
        assert body["points"][1]["expense_minor"] is None

    def test_days_that_have_not_happened_are_null(self, api, ledger):
        # Even if something is dated into them: a transaction recorded
        # for next Friday must not make next Friday look like it has been
        # and gone.
        seed(ledger, tx(date(2026, 11, 20), -5_000))

        body = get(api, SUMMARY, period="week", anchor="2026-11-17").json()

        friday = body["points"][4]
        assert friday["expense_minor"] is None

    def test_the_points_carry_their_own_dates(self, api, november):
        # The client labels them; it should not have to re-derive which
        # days a column covers.
        body = get(api, SUMMARY, period="month", anchor="2026-11-09").json()

        assert body["points"][0]["from"] == "2026-11-01"
        assert body["points"][-1]["to"] == "2026-11-30"


class TestMetrics:
    def test_the_averages_are_computed_on_the_server(self, api, november):
        body = get(api, SUMMARY, period="month", anchor="2026-11-09").json()

        assert body["metrics"]["transaction_count"] == 5
        # 501,500 over 30 days.
        assert body["metrics"]["daily_average_expense_minor"] == round(501_500 / 30)

    def test_the_biggest_category_is_named(self, api, november):
        body = get(api, SUMMARY, period="month", anchor="2026-11-09").json()

        assert body["metrics"]["largest_category"] == "housing"
        assert body["metrics"]["largest_category_share"] == pytest.approx(
            450_000 / 501_500
        )


# --- comparisons -----------------------------------------------------------


class TestThePreviousPeriod:
    @pytest.fixture(autouse=True)
    def records(self, ledger):
        seed(
            ledger,
            tx(date(2026, 11, 9), -30_000),
            tx(date(2026, 10, 9), -20_000),
            tx(date(2026, 10, 1), 500_000, category="salary"),
        )

    def test_a_report_carries_the_window_before_it(self, api):
        body = get(api, SUMMARY, period="month", anchor="2026-11-09").json()

        assert body["previous"]["expense_minor"] == 20_000
        assert body["previous"]["income_minor"] == 500_000
        assert body["previous_period"]["from"] == "2026-10-01"

    def test_january_compares_against_december(self, api):
        body = get(api, SUMMARY, period="month", anchor="2026-01-09").json()

        assert body["previous_period"]["from"] == "2025-12-01"


class TestComparingYears:
    @pytest.fixture(autouse=True)
    def records(self, ledger):
        seed(
            ledger,
            tx(date(2025, 3, 1), 1_000_000, category="salary"),
            tx(date(2025, 3, 2), -400_000, category="housing"),
            tx(date(2025, 7, 2), -100_000, category="food"),
            tx(date(2026, 3, 1), 1_500_000, category="salary"),
            tx(date(2026, 3, 2), -500_000, category="housing"),
        )

    def test_returns_both_sides_and_the_movement(self, api):
        body = get(api, COMPARISON, earlier="2025", later="2026").json()

        lines = {line["key"]: line for line in body["lines"]}
        assert lines["income"]["earlier_minor"] == 1_000_000
        assert lines["income"]["later_minor"] == 1_500_000
        assert lines["income"]["delta_minor"] == 500_000
        assert lines["income"]["percent_change"] == pytest.approx(0.5)

    def test_expenses_and_net_are_there_too(self, api):
        body = get(api, COMPARISON, earlier="2025", later="2026").json()

        keys = {line["key"] for line in body["lines"]}
        assert keys == {"income", "expense", "net"}

    def test_a_zero_baseline_has_no_percentage(self, api):
        # "Up 100% from nothing" is not a fact.
        body = get(api, COMPARISON, earlier="2020", later="2026").json()

        lines = {line["key"]: line for line in body["lines"]}
        assert lines["income"]["earlier_minor"] == 0
        assert lines["income"]["percent_change"] is None
        assert lines["income"]["delta_minor"] == 1_500_000

    def test_categories_are_compared_too(self, api):
        body = get(api, COMPARISON, earlier="2025", later="2026").json()

        housing = next(c for c in body["categories"] if c["category"] == "housing")
        assert housing["earlier_minor"] == 400_000
        assert housing["later_minor"] == 500_000

    def test_a_category_that_only_appears_in_one_year_shows_as_a_move_from_zero(
        self, api
    ):
        body = get(api, COMPARISON, earlier="2025", later="2026").json()

        food = next(c for c in body["categories"] if c["category"] == "food")
        assert food["earlier_minor"] == 100_000
        assert food["later_minor"] == 0

    def test_an_unfinished_year_is_marked_as_such(self, api):
        # Measuring a complete year against eleven months of another
        # produces a confident number that means nothing.
        body = get(api, COMPARISON, earlier="2025", later="2026").json()

        assert body["earlier"]["is_complete"] is True
        assert body["later"]["is_complete"] is False

    def test_a_year_with_no_records_is_not_complete_either(self, api):
        body = get(api, COMPARISON, earlier="2020", later="2025").json()

        assert body["earlier"]["is_complete"] is False
        assert body["later"]["is_complete"] is True

    def test_months_can_be_compared_with_the_same_endpoint(self, api):
        body = get(
            api, COMPARISON, period="month", earlier="2026-02-01", later="2026-03-01"
        ).json()

        lines = {line["key"]: line for line in body["lines"]}
        assert lines["expense"]["later_minor"] == 500_000
        assert body["later"]["period"]["from"] == "2026-03-01"

    def test_a_missing_year_is_refused(self, api):
        response = get(api, COMPARISON, earlier="2025")

        assert response.status_code == 400

    def test_a_year_that_is_not_a_year_is_refused(self, api):
        response = get(api, COMPARISON, earlier="last", later="2026")

        assert response.status_code == 400


class TestYearsWithRecords:
    def test_lists_only_years_that_hold_something(self, api, ledger):
        seed(ledger, tx(date(2024, 5, 1), -100), tx(date(2026, 5, 1), -100))

        body = get(api, YEARS).json()

        assert body["results"] == [2026, 2024]

    def test_an_empty_ledger_lists_nothing(self, api):
        assert get(api, YEARS).json()["results"] == []


# --- the annual report -----------------------------------------------------


class TestAnnual:
    @pytest.fixture(autouse=True)
    def records(self, ledger):
        seed(
            ledger,
            tx(date(2026, 2, 1), 800_000, category="salary"),
            tx(date(2026, 2, 3), -200_000, category="housing"),
            tx(date(2026, 7, 1), 900_000, category="salary"),
            tx(date(2026, 7, 4), -350_000, category="food"),
            tx(date(2025, 7, 4), -50_000, category="food"),
        )

    def test_always_twelve_months(self, api):
        # Including the ones with nothing in them, and the ones that have
        # not happened: a chart needs twelve slots to line up with twelve
        # names.
        body = get(api, ANNUAL, year="2026").json()

        assert len(body["months"]) == 12

    def test_a_month_with_no_records_is_null_not_zero(self, api):
        body = get(api, ANNUAL, year="2026").json()

        assert body["months"][0] is None
        assert body["months"][1]["expense_minor"] == 200_000

    def test_the_year_totals(self, api):
        body = get(api, ANNUAL, year="2026").json()

        assert body["totals"]["income_minor"] == 1_700_000
        assert body["totals"]["expense_minor"] == 550_000
        assert body["totals"]["net_minor"] == 1_150_000

    def test_the_superlatives(self, api):
        body = get(api, ANNUAL, year="2026").json()

        assert body["metrics"]["highest_expense_month"] == 7
        assert body["metrics"]["highest_expense_month_minor"] == 350_000
        assert body["metrics"]["highest_income_month"] == 7

    def test_averages_cover_the_months_with_records(self, api):
        # Not twelve: a year with two months of data has an average of
        # those two, and dividing by twelve would report a sixth of it.
        body = get(api, ANNUAL, year="2026").json()

        assert body["metrics"]["months_with_records"] == 2
        assert body["metrics"]["monthly_average_expense_minor"] == 275_000

    def test_the_previous_year_comes_with_it(self, api):
        body = get(api, ANNUAL, year="2026").json()

        assert body["previous"]["expense_minor"] == 50_000

    def test_a_year_with_nothing_in_it_is_all_nulls(self, api):
        body = get(api, ANNUAL, year="2019").json()

        assert body["months"] == [None] * 12
        assert body["totals"]["count"] == 0
        assert body["metrics"]["monthly_average_expense_minor"] == 0
        assert body["metrics"]["highest_expense_month"] is None

    def test_the_running_year_says_so(self, api):
        assert get(api, ANNUAL, year="2026").json()["is_in_progress"] is True
        assert get(api, ANNUAL, year="2025").json()["is_in_progress"] is False

    def test_a_category_breakdown_for_the_whole_year(self, api):
        body = get(api, ANNUAL, year="2026").json()

        assert [c["category"] for c in body["categories"]] == ["food", "housing"]


# --- the dashboard ---------------------------------------------------------


class TestDashboard:
    def test_carries_the_figures_for_the_period(self, api, november):
        body = get(api, DASHBOARD, period="month", anchor="2026-11-09").json()

        assert body["totals"]["net_minor"] == 1_398_500
        assert body["period"]["kind"] == "month"

    def test_carries_a_trend(self, api, november):
        body = get(api, DASHBOARD, period="month", anchor="2026-11-09").json()

        assert len(body["points"]) == 6

    def test_carries_the_most_recent_transactions(self, api, november):
        body = get(api, DASHBOARD, period="month", anchor="2026-11-09").json()

        assert len(body["recent"]) == 5
        assert body["recent"][0]["date"] == "2026-11-16"

    def test_recent_ignores_the_period(self, api, ledger):
        # "Recent activity" means recent. Someone switching to the year
        # view is not asking to see January again.
        seed(ledger, tx(date(2026, 11, 16), -1_000, description="This month"))

        body = get(api, DASHBOARD, period="day", anchor="2020-01-01").json()

        assert body["totals"]["count"] == 0
        assert body["recent"][0]["description"] == "This month"

    def test_one_request_answers_the_whole_screen(self, api, november):
        body = get(api, DASHBOARD, period="month", anchor="2026-11-09").json()

        assert {"totals", "points", "recent", "categories", "period"} <= set(body)


# --- currencies ------------------------------------------------------------


class TestCurrencies:
    @pytest.fixture(autouse=True)
    def records(self, ledger):
        seed(
            ledger,
            tx(date(2026, 11, 2), -12_000, currency="TZS"),
            tx(date(2026, 11, 3), -8_000, currency="TZS"),
            tx(date(2026, 11, 4), -1_599, currency="USD"),
        )

    def test_a_report_is_about_one_currency(self, api):
        body = get(api, SUMMARY, period="month", anchor="2026-11-09").json()

        # Shillings and dollars are never added: 20,000 TZS, and the
        # dollars are named rather than folded in.
        assert body["currency"] == "TZS"
        assert body["totals"]["expense_minor"] == 20_000
        assert body["other_currencies"] == ["USD"]

    def test_the_busiest_currency_is_chosen_when_none_is_asked_for(self, api):
        assert get(api, SUMMARY, period="month", anchor="2026-11-09").json()["currency"] == "TZS"

    def test_a_currency_can_be_asked_for(self, api):
        body = get(api, SUMMARY, period="month", anchor="2026-11-09", currency="USD").json()

        assert body["currency"] == "USD"
        assert body["totals"]["expense_minor"] == 1_599
        assert body["other_currencies"] == ["TZS"]

    def test_the_decimal_places_travel_with_the_currency(self, api):
        # So a client can render a currency it has no table for, rather
        # than assuming two.
        tzs = get(api, SUMMARY, period="month", anchor="2026-11-09").json()
        usd = get(api, SUMMARY, period="month", anchor="2026-11-09", currency="USD").json()

        assert tzs["currency_digits"] == 0
        assert usd["currency_digits"] == 2

    def test_an_unsupported_currency_is_refused(self, api):
        response = get(api, SUMMARY, period="month", currency="XYZ")

        assert response.status_code == 400

    def test_a_single_currency_account_reports_no_others(self, api, ledger):
        db.delete_transaction(ledger, 3, owner_id=OWNER)

        body = get(api, SUMMARY, period="month", anchor="2026-11-09").json()

        assert body["other_currencies"] == []

    def test_the_annual_report_is_currency_aware_too(self, api):
        body = get(api, ANNUAL, year="2026", currency="USD").json()

        assert body["totals"]["expense_minor"] == 1_599


# --- money -----------------------------------------------------------------


class TestPrecision:
    def test_totals_are_exact_over_many_records(self, api, ledger):
        # A hundred and one records of 1 minor unit. Any float in the
        # path and this comes back as 100.99999999999999.
        #
        # Each needs its own description: identical rows on the same day
        # are what the import fingerprint exists to collapse, and seeding
        # through the storage layer goes down that path.
        seed(ledger, *(tx(date(2026, 11, 2), -1, description=f"Item {n}") for n in range(101)))

        body = get(api, SUMMARY, period="month", anchor="2026-11-09").json()

        assert body["totals"]["expense_minor"] == 101

    def test_large_amounts_survive(self, api, ledger):
        seed(ledger, tx(date(2026, 11, 2), 9_007_199_254_740_993, category="salary"))

        body = get(api, SUMMARY, period="month", anchor="2026-11-09").json()

        assert body["totals"]["income_minor"] == 9_007_199_254_740_993

    def test_every_money_field_is_an_integer(self, api, november):
        body = get(api, SUMMARY, period="month", anchor="2026-11-09").json()

        for key, value in body["totals"].items():
            if key.endswith("_minor"):
                assert isinstance(value, int), key
        for point in body["points"]:
            assert point["expense_minor"] is None or isinstance(
                point["expense_minor"], int
            )


# --- the door --------------------------------------------------------------


class TestAuthentication:
    @pytest.mark.parametrize(
        "url", [DASHBOARD, SUMMARY, ANNUAL, COMPARISON, CATEGORIES, YEARS]
    )
    def test_every_reporting_endpoint_needs_credentials(self, anon, ledger, url):
        # A door on the transactions and an open window on the totals is
        # not a door: a summary is the whole ledger in four numbers.
        assert anon.get(url).status_code == 401

    def test_a_date_filter_cannot_reach_around_the_door(self, anon, ledger):
        seed(ledger, tx(date(2026, 11, 2), -12_000))

        response = anon.get(
            SUMMARY, {"period": "custom", "from": "1900-01-01", "to": "2200-01-01"}
        )

        assert response.status_code == 401


class TestAYearSummary:
    """`/reports/summary/?period=year` is the screen's year view."""

    @pytest.fixture(autouse=True)
    def records(self, ledger):
        seed(
            ledger,
            tx(date(2026, 2, 3), -200_000, category="housing"),
            tx(date(2026, 7, 1), 900_000, category="salary"),
            tx(date(2026, 7, 4), -350_000, category="food"),
        )

    def test_carries_monthly_averages_rather_than_daily_ones(self, api):
        # A year is summarised by its months: "about 275,000 a month" is
        # a figure someone can act on, "about 9,000 a day" is not.
        body = get(api, SUMMARY, period="year", anchor="2026-05-05").json()

        assert body["metrics"]["monthly_average_expense_minor"] == 275_000
        assert body["metrics"]["monthly_average_income_minor"] == 450_000
        assert body["metrics"]["months_with_records"] == 2

    def test_a_shorter_window_has_no_monthly_average(self, api):
        body = get(api, SUMMARY, period="month", anchor="2026-07-05").json()

        assert "monthly_average_expense_minor" not in body["metrics"]
        assert body["metrics"]["daily_average_expense_minor"] > 0

    def test_an_empty_year_averages_zero_rather_than_dividing_by_it(self, api):
        body = get(api, SUMMARY, period="year", anchor="2019-05-05").json()

        assert body["metrics"]["monthly_average_expense_minor"] == 0
        assert body["metrics"]["months_with_records"] == 0

    def test_it_agrees_with_the_annual_endpoint(self, api):
        # Two paths to the same figures; a user switching between them
        # must not see two different years.
        summary = get(api, SUMMARY, period="year", anchor="2026-05-05").json()
        annual = get(api, ANNUAL, year="2026").json()

        assert summary["totals"] == annual["totals"]
        assert (
            summary["metrics"]["monthly_average_expense_minor"]
            == annual["metrics"]["monthly_average_expense_minor"]
        )
