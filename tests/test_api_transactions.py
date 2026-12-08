"""The transactions endpoint, end to end over HTTP."""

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


URL = "/api/v1/transactions/"


def post(api, **overrides):
    body = {
        "type": "expense",
        "amount_minor": 12000,
        "currency": "TZS",
        "category": "food",
        "date": "2026-11-20",
        "description": "Lunch at Mamboz",
    }
    body.update(overrides)
    return api.post(URL, body, format="json")


def seed(ledger, *rows):
    for row in rows:
        db.add_transaction(ledger, row, owner_id=OWNER)


def tx(day: int, cents: int, *, category="food", description="Thing", currency="TZS"):
    return Transaction(
        date=date(2026, 11, day),
        description=description,
        amount_cents=cents,
        category=category,
        currency=currency,
    )


# --- creating --------------------------------------------------------------


class TestCreating:
    def test_records_an_expense_as_a_negative_amount(self, api):
        response = post(api)

        assert response.status_code == 201
        body = response.json()
        assert body["type"] == "expense"
        # The client sent a magnitude; the sign comes from the type, in one
        # place, so a form cannot produce a positive expense.
        assert body["amount_minor"] == -12000
        assert body["currency"] == "TZS"
        assert body["category"] == "food"
        assert body["category_label"] == "Food"
        assert body["id"] > 0

    def test_records_income_as_a_positive_amount(self, api):
        response = post(
            api, type="income", category="salary", amount_minor=1_900_000
        )

        assert response.status_code == 201
        assert response.json()["amount_minor"] == 1_900_000

    def test_a_signed_amount_is_read_as_its_magnitude(self, api):
        # So that a response echoed straight back into a write does the
        # expected thing rather than flipping the sign.
        response = post(api, amount_minor=-12000)

        assert response.status_code == 201
        assert response.json()["amount_minor"] == -12000

    def test_stamps_created_and_updated(self, api):
        body = post(api).json()

        assert body["created_at"].startswith("20")
        assert body["updated_at"] == body["created_at"]

    def test_defaults_the_currency_to_the_launch_market(self, api):
        response = post(api, currency="")

        assert response.json()["currency"] == "TZS"

    def test_the_description_is_optional(self, api):
        response = post(api, description="")

        assert response.status_code == 201
        assert response.json()["description"] == ""


class TestCreateValidation:
    @pytest.mark.parametrize("amount", [0, "", None])
    def test_rejects_an_amount_that_is_not_an_amount(self, api, amount):
        response = post(api, amount_minor=amount)

        assert response.status_code == 400
        assert "amount_minor" in response.json()

    def test_rejects_a_fractional_amount(self, api):
        # Minor units are whole by definition. Accepting 12.5 cents would
        # mean deciding how to round it, and a ledger that rounds input is
        # a ledger that disagrees with the receipt.
        response = post(api, amount_minor=12.5)

        assert response.status_code == 400
        assert "amount_minor" in response.json()

    def test_rejects_an_unsupported_currency(self, api):
        response = post(api, currency="XYZ")

        assert response.status_code == 400
        assert "currency" in response.json()

    def test_rejects_a_category_from_the_other_side_of_the_ledger(self, api):
        response = post(api, type="expense", category="salary")

        assert response.status_code == 400
        assert "category" in response.json()

    def test_rejects_an_unknown_category(self, api):
        response = post(api, category="yachts")

        assert response.status_code == 400

    def test_rejects_a_date_that_is_not_a_date(self, api):
        response = post(api, date="the 20th")

        assert response.status_code == 400
        assert "date" in response.json()

    def test_rejects_an_unknown_type(self, api):
        response = post(api, type="transfer")

        assert response.status_code == 400
        assert "type" in response.json()

    def test_other_is_valid_on_both_sides(self, api):
        assert post(api, type="expense", category="other").status_code == 201
        assert post(api, type="income", category="other").status_code == 201


class TestIdempotency:
    def test_a_retry_with_the_same_key_returns_the_first_record(self, api):
        first = post(api, idempotency_key="save-1")
        second = post(api, idempotency_key="save-1")

        assert first.status_code == 201
        # 200, not 201: the request succeeded, but nothing was created this
        # time. A phone retrying after a dropped connection gets the record
        # it already made rather than a second coffee.
        assert second.status_code == 200
        assert second.json()["id"] == first.json()["id"]

    def test_two_identical_entries_without_a_key_are_two_entries(self, api):
        # A second identical coffee on the same day is a real coffee.
        first = post(api)
        second = post(api)

        assert first.json()["id"] != second.json()["id"]

    def test_a_different_key_records_a_second_entry(self, api):
        first = post(api, idempotency_key="save-1")
        second = post(api, idempotency_key="save-2")

        assert first.json()["id"] != second.json()["id"]


# --- reading ---------------------------------------------------------------


class TestListing:
    def test_an_empty_ledger_is_empty_rather_than_absent(self, api):
        body = api.get(URL).json()

        assert body["results"] == []
        assert body["count"] == 0
        assert body["total_count"] == 0
        assert body["totals"] == []

    def test_returns_newest_first(self, api, ledger):
        seed(ledger, tx(1, -100), tx(20, -200), tx(10, -300))

        dates = [row["date"] for row in api.get(URL).json()["results"]]

        assert dates == ["2026-11-20", "2026-11-10", "2026-11-01"]

    def test_totals_cover_the_whole_filtered_set(self, api, ledger):
        seed(
            ledger,
            tx(1, 1_900_000, category="salary"),
            tx(2, -12_000),
            tx(3, -8_000),
        )

        totals = api.get(URL).json()["totals"]

        assert len(totals) == 1
        assert totals[0] == {
            "currency": "TZS",
            "currency_digits": 0,
            "income_minor": 1_900_000,
            # A positive magnitude: "spent 20,000" reads better than
            # "spent -20,000", and matches the reporting contract.
            "expense_minor": 20_000,
            "net_minor": 1_880_000,
            "count": 3,
        }

    def test_totals_are_grouped_by_currency_and_never_added_together(
        self, api, ledger
    ):
        # Shillings and dollars need an exchange rate to combine, and
        # inventing one in a totals query would make up a number.
        seed(ledger, tx(1, -12_000, currency="TZS"), tx(2, -1_599, currency="USD"))

        totals = {t["currency"]: t for t in api.get(URL).json()["totals"]}

        assert totals["TZS"]["expense_minor"] == 12_000
        assert totals["USD"]["expense_minor"] == 1_599
        assert totals["TZS"]["currency_digits"] == 0
        assert totals["USD"]["currency_digits"] == 2

    def test_reports_both_counts_so_empty_can_be_told_from_no_matches(
        self, api, ledger
    ):
        seed(ledger, tx(1, -100, description="Rent"), tx(2, -200, description="Bus"))

        body = api.get(URL, {"search": "rent"}).json()

        assert body["count"] == 1
        assert body["total_count"] == 2


class TestFiltering:
    @pytest.fixture(autouse=True)
    def records(self, ledger):
        seed(
            ledger,
            tx(1, 1_900_000, category="salary", description="November salary"),
            tx(5, -12_000, category="food", description="Lunch at Mamboz"),
            tx(9, -45_000, category="transport", description="Daladala top up"),
            tx(14, -9_900, category="food", description="Mamboz again"),
            tx(20, -1_599, category="shopping", description="Book", currency="USD"),
        )

    def test_by_type(self, api):
        assert api.get(URL, {"type": "income"}).json()["count"] == 1
        assert api.get(URL, {"type": "expense"}).json()["count"] == 4

    def test_by_one_category(self, api):
        assert api.get(URL, {"category": "food"}).json()["count"] == 2

    def test_by_several_categories(self, api):
        comma = api.get(URL, {"category": "food,transport"}).json()
        repeated = api.get(URL + "?category=food&category=transport").json()

        assert comma["count"] == 3
        assert repeated["count"] == 3

    def test_by_currency(self, api):
        assert api.get(URL, {"currency": "USD"}).json()["count"] == 1

    def test_by_date_range(self, api):
        # The 5th, the 9th and the 14th; the 1st and the 20th are outside.
        body = api.get(URL, {"from": "2026-11-05", "to": "2026-11-14"}).json()

        assert body["count"] == 3

    def test_the_range_bounds_are_inclusive(self, api):
        body = api.get(URL, {"from": "2026-11-05", "to": "2026-11-05"}).json()

        assert body["count"] == 1

    def test_search_matches_description_or_category(self, api):
        assert api.get(URL, {"search": "mamboz"}).json()["count"] == 2
        assert api.get(URL, {"search": "transport"}).json()["count"] == 1

    def test_every_word_has_to_match(self, api):
        # A second word narrows, which is what someone typing one expects.
        assert api.get(URL, {"search": "mamboz lunch"}).json()["count"] == 1

    def test_search_is_not_confused_by_wildcards(self, api):
        # "%" is a LIKE wildcard; unescaped it would match everything.
        assert api.get(URL, {"search": "%"}).json()["count"] == 0

    def test_filters_combine(self, api):
        body = api.get(URL, {"type": "expense", "category": "food", "search": "again"}).json()

        assert body["count"] == 1

    def test_totals_follow_the_filter(self, api):
        totals = api.get(URL, {"category": "food"}).json()["totals"]

        assert totals[0]["expense_minor"] == 21_900
        assert totals[0]["count"] == 2

    def test_rejects_a_type_it_does_not_recognise(self, api):
        # Rather than silently returning everything, which looks like a
        # data problem rather than the typo it is.
        response = api.get(URL, {"type": "expence"})

        assert response.status_code == 400
        assert "type" in response.json()

    def test_rejects_a_malformed_date(self, api):
        assert api.get(URL, {"from": "20-11-2026"}).status_code == 400

    def test_rejects_a_backwards_range(self, api):
        response = api.get(URL, {"from": "2026-11-20", "to": "2026-11-01"})

        assert response.status_code == 400


class TestPaging:
    @pytest.fixture(autouse=True)
    def records(self, ledger):
        seed(ledger, *(tx(day, -1000 * day) for day in range(1, 26)))

    def test_pages_and_says_where_the_next_one_starts(self, api):
        first = api.get(URL, {"limit": 10}).json()

        assert len(first["results"]) == 10
        assert first["count"] == 25
        assert first["next_offset"] == 10

    def test_the_last_page_says_there_is_no_next(self, api):
        last = api.get(URL, {"limit": 10, "offset": 20}).json()

        assert len(last["results"]) == 5
        assert last["next_offset"] is None

    def test_pages_do_not_repeat_or_skip_rows(self, api):
        seen = []
        offset = 0
        while offset is not None:
            page = api.get(URL, {"limit": 7, "offset": offset}).json()
            seen.extend(row["id"] for row in page["results"])
            offset = page["next_offset"]

        assert len(seen) == 25
        assert len(set(seen)) == 25

    def test_totals_do_not_change_as_the_user_scrolls(self, api):
        first = api.get(URL, {"limit": 5}).json()["totals"]
        third = api.get(URL, {"limit": 5, "offset": 10}).json()["totals"]

        assert first == third

    def test_caps_a_greedy_limit(self, api):
        body = api.get(URL, {"limit": 100000}).json()

        assert body["limit"] == 200

    def test_rejects_a_limit_that_is_not_a_number(self, api):
        assert api.get(URL, {"limit": "lots"}).status_code == 400


class TestOrdering:
    @pytest.fixture(autouse=True)
    def records(self, ledger):
        seed(ledger, tx(1, -500), tx(2, -100), tx(3, -900))

    def test_by_amount(self, api):
        amounts = [r["amount_minor"] for r in api.get(URL, {"ordering": "amount"}).json()["results"]]

        assert amounts == sorted(amounts)

    def test_by_oldest_first(self, api):
        dates = [r["date"] for r in api.get(URL, {"ordering": "date"}).json()["results"]]

        assert dates == sorted(dates)

    def test_rejects_an_ordering_it_cannot_do(self, api):
        response = api.get(URL, {"ordering": "description"})

        assert response.status_code == 400
        assert "ordering" in response.json()


# --- one transaction -------------------------------------------------------


class TestDetail:
    def test_returns_one_record(self, api):
        created = post(api).json()

        body = api.get(f"{URL}{created['id']}/").json()

        assert body == created

    def test_404_for_something_that_is_not_there(self, api):
        assert api.get(f"{URL}999/").status_code == 404


class TestEditing:
    def test_changes_only_what_was_sent(self, api):
        created = post(api).json()

        body = api.patch(
            f"{URL}{created['id']}/", {"description": "Lunch at Mamboz Corner"}, format="json"
        ).json()

        assert body["description"] == "Lunch at Mamboz Corner"
        assert body["amount_minor"] == created["amount_minor"]
        assert body["category"] == created["category"]

    def test_changes_the_amount(self, api):
        created = post(api).json()

        body = api.patch(
            f"{URL}{created['id']}/", {"amount_minor": 13500}, format="json"
        ).json()

        assert body["amount_minor"] == -13500

    def test_moving_a_record_to_the_other_side_needs_a_category_that_exists_there(
        self, api
    ):
        created = post(api).json()

        response = api.patch(f"{URL}{created['id']}/", {"type": "income"}, format="json")

        assert response.status_code == 400
        assert "category" in response.json()

    def test_moves_a_record_to_the_other_side_with_a_valid_category(self, api):
        created = post(api).json()

        body = api.patch(
            f"{URL}{created['id']}/",
            {"type": "income", "category": "gift"},
            format="json",
        ).json()

        assert body["type"] == "income"
        assert body["amount_minor"] == 12000

    def test_an_edit_moves_updated_at_and_leaves_created_at(self, api, ledger):
        created = post(api).json()
        # Force a distinguishable timestamp: the stamp has second
        # resolution and a test is faster than that.
        db.update_transaction(ledger,
            created["id"],
            db.get_transaction(ledger, created["id"], owner_id=OWNER),
            now="2030-01-01T00:00:00+00:00", owner_id=OWNER)

        body = api.get(f"{URL}{created['id']}/").json()

        assert body["created_at"] == created["created_at"]
        assert body["updated_at"] == "2030-01-01T00:00:00+00:00"

    def test_rejects_an_empty_patch(self, api):
        created = post(api).json()

        response = api.patch(f"{URL}{created['id']}/", {}, format="json")

        assert response.status_code == 400

    def test_404_for_something_that_is_not_there(self, api):
        assert api.patch(f"{URL}999/", {"description": "x"}, format="json").status_code == 404


class TestDeleting:
    def test_removes_the_record(self, api):
        created = post(api).json()

        response = api.delete(f"{URL}{created['id']}/")

        assert response.status_code == 204
        assert api.get(f"{URL}{created['id']}/").status_code == 404
        assert api.get(URL).json()["total_count"] == 0

    def test_404_for_something_that_is_already_gone(self, api):
        created = post(api).json()
        api.delete(f"{URL}{created['id']}/")

        assert api.delete(f"{URL}{created['id']}/").status_code == 404


# --- money -----------------------------------------------------------------


class TestAmountsSurviveTheRoundTrip:
    @pytest.mark.parametrize(
        "amount",
        [1, 99, 100, 12_500, 999_999, 2_147_483_648, 9_007_199_254_740_993],
    )
    def test_an_amount_comes_back_exactly(self, api, amount):
        # Including values past 2^31 and past the largest integer a double
        # can represent: JSON numbers are doubles in many parsers, and an
        # amount that loses its last digit in transit is the defect integer
        # minor units exist to prevent.
        created = post(api, amount_minor=amount, type="income", category="salary")

        assert created.json()["amount_minor"] == amount

    def test_nothing_in_the_response_is_a_float(self, api):
        post(api)

        body = api.get(URL).json()
        row = body["results"][0]

        assert isinstance(row["amount_minor"], int)
        for figure in body["totals"][0].values():
            assert not isinstance(figure, float)

    def test_a_whole_unit_currency_is_not_divided_by_a_hundred(self, api):
        # TSh 12,500 is 12500 minor units, not 1,250,000. The digit count
        # travels with it so a client formats it correctly.
        body = post(api, amount_minor=12_500, currency="TZS").json()

        assert body["amount_minor"] == -12_500
        assert body["currency_digits"] == 0

    def test_a_two_decimal_currency_keeps_its_cents(self, api):
        body = post(api, amount_minor=1_599, currency="USD").json()

        assert body["amount_minor"] == -1_599
        assert body["currency_digits"] == 2
