"""Savings goals, over HTTP.

A goal is a plan; its balance is the sum of its movements, measured on
every read. Most of what can go wrong here is a balance that is right
once and wrong after the next movement, so these tests move money and
look again.

The other half is accounting separation: money set aside is not spent,
and money taken back out is not earned. Those tests live at the bottom
and check the dashboard, the reports and the budgets all stay out of it.
"""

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


GOALS = "/api/v1/savings-goals/"
SUMMARY = "/api/v1/savings-goals/summary/"

TODAY = "2026-11-29"


def url(goal_id: int, suffix: str = "") -> str:
    return f"{GOALS}{goal_id}/{suffix}"


def make(api, **overrides):
    body = {"name": "Emergency fund", "target_minor": 2_000_000, "currency": "TZS"}
    body.update(overrides)
    return api.post(f"{GOALS}?today={TODAY}", body, format="json")


def made(api, **overrides) -> dict:
    response = make(api, **overrides)
    assert response.status_code == 201, response.json()
    return response.json()


def put_in(api, goal_id: int, amount: int, *, day=TODAY, note=""):
    return api.post(
        f"{url(goal_id, 'contributions/')}?today={TODAY}",
        {"amount_minor": amount, "date": day, "note": note},
        format="json",
    )


def take_out(api, goal_id: int, amount: int, *, day=TODAY, note=""):
    return api.post(
        f"{url(goal_id, 'withdrawals/')}?today={TODAY}",
        {"amount_minor": amount, "date": day, "note": note},
        format="json",
    )


def read(api, goal_id: int) -> dict:
    response = api.get(url(goal_id))
    assert response.status_code == 200, response.json()
    return response.json()


def board(api, **params) -> dict:
    return api.get(SUMMARY, {"today": TODAY, **params}).json()


def named(body, name: str) -> dict:
    return next(row for row in body["results"] if row["name"] == name)


# --- creating -------------------------------------------------------------


class TestCreating:
    def test_a_goal_starts_empty(self, api):
        goal = made(api)

        assert goal["name"] == "Emergency fund"
        assert goal["target_minor"] == 2_000_000
        assert goal["saved_minor"] == 0
        assert goal["remaining_minor"] == 2_000_000
        assert goal["progress"] == 0
        assert goal["status"] == "active"
        assert goal["movement_count"] == 0

    def test_the_currency_defaults_to_the_account_one(self, api):
        goal = made(api, currency=None)

        assert goal["currency"] == "TZS"
        assert goal["currency_digits"] == 0

    def test_an_opening_amount_becomes_a_contribution(self, api):
        goal = made(api, initial_minor=300_000)

        assert goal["saved_minor"] == 300_000
        # Recorded, not stored on the goal: a goal that starts at
        # 300,000 has the same shape as one that got there by saving.
        assert goal["movement_count"] == 1

        history = api.get(url(goal["id"], "movements/")).json()
        assert history["results"][0]["note"] == "Already saved"
        assert history["results"][0]["movement_type"] == "contribution"

    def test_a_goal_can_carry_a_date_a_picture_and_a_note(self, api):
        goal = made(
            api,
            name="Trip to Zanzibar",
            target_minor=600_000,
            target_date="2027-06-30",
            icon="travel",
            description="Four days, off season",
        )

        assert goal["target_date"] == "2027-06-30"
        assert goal["icon"] == "travel"
        assert goal["description"] == "Four days, off season"

    def test_a_goal_with_no_date_is_a_goal(self, api):
        assert made(api)["target_date"] is None

    def test_the_timestamps_are_set(self, api):
        goal = made(api)

        assert goal["created_at"]
        assert goal["updated_at"]


class TestRefusingBadGoals:
    def test_a_goal_needs_a_name(self, api):
        response = make(api, name="   ")

        assert response.status_code == 400
        assert "name" in response.json()

    def test_a_very_long_name_is_refused(self, api):
        response = make(api, name="x" * 41)

        assert response.status_code == 400
        assert "name" in response.json()

    def test_a_target_is_required(self, api):
        response = make(api, target_minor=None)

        assert response.status_code == 400
        assert "target_minor" in response.json()

    def test_a_zero_target_is_refused(self, api):
        response = make(api, target_minor=0)

        assert response.status_code == 400
        assert "target_minor" in response.json()

    def test_a_negative_target_is_refused(self, api):
        response = make(api, target_minor=-5000)

        assert response.status_code == 400

    def test_a_target_with_decimals_is_refused(self, api):
        response = make(api, target_minor=1500.75)

        assert response.status_code == 400
        assert "target_minor" in response.json()

    def test_an_absurd_target_is_refused(self, api):
        response = make(api, target_minor=10_000_000_001)

        assert response.status_code == 400

    def test_an_unsupported_currency_is_refused(self, api):
        response = make(api, currency="XYZ")

        assert response.status_code == 400
        assert "currency" in response.json()

    def test_a_date_in_the_past_is_refused(self, api):
        response = make(api, target_date="2020-01-01")

        assert response.status_code == 400
        assert "target_date" in response.json()

    def test_a_malformed_date_is_refused(self, api):
        response = make(api, target_date="next June")

        assert response.status_code == 400
        assert "target_date" in response.json()

    def test_a_date_beyond_the_horizon_is_refused(self, api):
        response = make(api, target_date="2099-01-01")

        assert response.status_code == 400

    def test_an_unknown_picture_is_refused(self, api):
        response = make(api, icon="unicorn")

        assert response.status_code == 400
        assert "icon" in response.json()

    def test_an_overlong_description_is_refused(self, api):
        response = make(api, description="x" * 121)

        assert response.status_code == 400
        assert "description" in response.json()

    def test_an_opening_amount_cannot_exceed_the_target(self, api):
        response = make(api, target_minor=100_000, initial_minor=150_000)

        assert response.status_code == 400
        assert "initial_minor" in response.json()

    def test_a_second_goal_with_the_same_name_is_refused_by_name(self, api):
        made(api)
        response = make(api)

        assert response.status_code == 400
        # A sentence a form can show, not a constraint violation.
        assert "already have a goal" in response.json()["name"][0]

    def test_the_duplicate_check_ignores_case(self, api):
        made(api, name="School fees")
        response = make(api, name="school FEES")

        assert response.status_code == 400
        assert "name" in response.json()


# --- contributing and withdrawing ----------------------------------------


class TestContributing:
    def test_money_in_moves_the_balance(self, api):
        goal = made(api)

        response = put_in(api, goal["id"], 150_000)

        assert response.status_code == 201
        body = response.json()
        assert body["movement"]["amount_minor"] == 150_000
        assert body["movement"]["movement_type"] == "contribution"
        # The goal comes back with the movement, so a client never has
        # to ask again for the balance it just changed.
        assert body["goal"]["saved_minor"] == 150_000
        assert body["goal"]["remaining_minor"] == 1_850_000

    def test_contributions_accumulate(self, api):
        goal = made(api)

        put_in(api, goal["id"], 300_000)
        put_in(api, goal["id"], 250_000)
        put_in(api, goal["id"], 200_000)

        after = read(api, goal["id"])
        assert after["saved_minor"] == 750_000
        assert after["contributed_minor"] == 750_000
        assert after["withdrawn_minor"] == 0
        assert after["movement_count"] == 3

    def test_a_note_is_kept(self, api):
        goal = made(api)

        put_in(api, goal["id"], 50_000, note="Payday")

        history = api.get(url(goal["id"], "movements/")).json()
        assert history["results"][0]["note"] == "Payday"

    def test_the_date_defaults_to_today(self, api):
        goal = made(api)

        body = api.post(
            f"{url(goal['id'], 'contributions/')}?today={TODAY}",
            {"amount_minor": 1000},
            format="json",
        ).json()

        assert body["movement"]["date"] == TODAY

    def test_a_zero_contribution_is_refused(self, api):
        goal = made(api)

        response = put_in(api, goal["id"], 0)

        assert response.status_code == 400
        assert "amount_minor" in response.json()

    def test_a_negative_contribution_is_refused(self, api):
        goal = made(api)

        response = put_in(api, goal["id"], -5000)

        assert response.status_code == 400

    def test_a_future_date_is_refused(self, api):
        goal = made(api)

        response = put_in(api, goal["id"], 1000, day="2027-01-01")

        assert response.status_code == 400
        assert "date" in response.json()

    def test_contributing_to_a_goal_that_is_gone_is_a_404(self, api):
        assert put_in(api, 9999, 1000).status_code == 404


class TestWithdrawing:
    def test_money_out_moves_the_balance_back(self, api):
        goal = made(api, initial_minor=500_000)

        response = take_out(api, goal["id"], 50_000, note="Hospital deposit")

        assert response.status_code == 201
        body = response.json()
        # A magnitude; the type carries the direction.
        assert body["movement"]["amount_minor"] == 50_000
        assert body["movement"]["movement_type"] == "withdrawal"
        assert body["goal"]["saved_minor"] == 450_000
        assert body["goal"]["withdrawn_minor"] == 50_000

    def test_several_withdrawals_accumulate(self, api):
        goal = made(api, initial_minor=500_000)

        take_out(api, goal["id"], 100_000)
        take_out(api, goal["id"], 100_000)

        after = read(api, goal["id"])
        assert after["saved_minor"] == 300_000
        assert after["contributed_minor"] == 500_000
        assert after["withdrawn_minor"] == 200_000
        assert after["movement_count"] == 3

    def test_a_withdrawal_larger_than_the_balance_is_refused(self, api):
        goal = made(api, initial_minor=100_000)

        response = take_out(api, goal["id"], 150_000)

        assert response.status_code == 400
        assert "more than this goal holds" in response.json()["amount_minor"][0]

    def test_the_refused_withdrawal_leaves_nothing_behind(self, api):
        goal = made(api, initial_minor=100_000)

        take_out(api, goal["id"], 150_000)

        after = read(api, goal["id"])
        assert after["saved_minor"] == 100_000
        assert after["movement_count"] == 1

    def test_taking_the_whole_balance_is_allowed(self, api):
        goal = made(api, initial_minor=100_000)

        assert take_out(api, goal["id"], 100_000).status_code == 201
        assert read(api, goal["id"])["saved_minor"] == 0

    def test_an_empty_goal_has_nothing_to_take(self, api):
        goal = made(api)

        response = take_out(api, goal["id"], 1000)

        assert response.status_code == 400
        assert "nothing in this goal" in response.json()["amount_minor"][0]

    def test_a_zero_withdrawal_is_refused(self, api):
        goal = made(api, initial_minor=100_000)

        assert take_out(api, goal["id"], 0).status_code == 400

    def test_a_balance_cannot_be_driven_negative_by_repetition(self, api):
        """The guard holds across calls, not just within one.

        Two withdrawals that are each affordable alone but not together
        is the shape the race would take, and the second must see the
        first.
        """
        goal = made(api, initial_minor=100_000)

        assert take_out(api, goal["id"], 60_000).status_code == 201
        assert take_out(api, goal["id"], 60_000).status_code == 400
        assert read(api, goal["id"])["saved_minor"] == 40_000


def test_the_balance_check_and_the_insert_are_one_transaction(ledger):
    """The storage guard, at the level the race would happen.

    `add_goal_movement` opens an IMMEDIATE transaction before reading
    the balance, so a second writer waits rather than reading a figure
    the first is about to invalidate. Here it is exercised directly,
    below HTTP, because that is the layer that has to hold.
    """
    goal_id = db.add_savings_goal(ledger, name="Emergency fund", target=1_000_000, currency="TZS",
                                  owner_id=OWNER)
    db.add_goal_movement(ledger,
        goal_id=goal_id,
        kind="contribution",
        amount=100_000,
        currency="TZS",
        date="2026-11-01", owner_id=OWNER)

    from lifepilot.savings import InvalidGoal

    with pytest.raises(InvalidGoal):
        db.add_goal_movement(ledger,
            goal_id=goal_id,
            kind="withdrawal",
            amount=100_001,
            currency="TZS",
            date="2026-11-02", owner_id=OWNER)

    assert db.goal_balance(ledger, goal_id, owner_id=OWNER) == 100_000
    assert db.count_goal_movements(ledger, goal_id, owner_id=OWNER) == 1


# --- progress and completion ---------------------------------------------


class TestProgress:
    def test_progress_is_a_ratio_and_a_percent(self, api):
        goal = made(api, target_minor=200_000, initial_minor=50_000)

        assert read(api, goal["id"])["progress"] == pytest.approx(0.25)
        assert read(api, goal["id"])["progress_percent"] == 25

    def test_an_untouched_goal_is_at_zero(self, api):
        goal = made(api)

        assert read(api, goal["id"])["progress"] == 0
        assert read(api, goal["id"])["progress_percent"] == 0

    def test_remaining_is_the_shortfall(self, api):
        goal = made(api, target_minor=200_000, initial_minor=50_000)

        assert read(api, goal["id"])["remaining_minor"] == 150_000

    def test_reaching_the_target_completes_the_goal(self, api):
        goal = made(api, target_minor=200_000, initial_minor=150_000)

        put_in(api, goal["id"], 50_000)

        after = read(api, goal["id"])
        assert after["is_complete"] is True
        assert after["status"] == "completed"
        assert after["remaining_minor"] == 0
        assert after["progress"] == pytest.approx(1.0)

    def test_exactly_the_target_is_complete(self, api):
        goal = made(api, target_minor=100_000, initial_minor=100_000)

        assert read(api, goal["id"])["is_complete"] is True

    def test_one_shilling_short_is_not(self, api):
        goal = made(api, target_minor=100_000, initial_minor=99_999)

        assert read(api, goal["id"])["is_complete"] is False
        assert read(api, goal["id"])["status"] == "active"

    def test_saving_past_the_target_is_reported_honestly(self, api):
        goal = made(api, target_minor=100_000, initial_minor=100_000)

        put_in(api, goal["id"], 50_000)

        after = read(api, goal["id"])
        assert after["saved_minor"] == 150_000
        # Not capped: someone who saved more than they planned has done
        # better than planned, and the figure says so.
        assert after["progress"] == pytest.approx(1.5)
        assert after["progress_percent"] == 150
        # Never a misleading negative target.
        assert after["remaining_minor"] == 0

    def test_a_completed_goal_says_when_it_finished(self, api):
        goal = made(api, target_minor=100_000)

        put_in(api, goal["id"], 60_000, day="2026-11-10")
        put_in(api, goal["id"], 40_000, day="2026-11-20")

        assert read(api, goal["id"])["completed_on"] == "2026-11-20"

    def test_withdrawing_below_the_target_makes_it_active_again(self, api):
        goal = made(api, target_minor=100_000, initial_minor=100_000)
        assert read(api, goal["id"])["status"] == "completed"

        take_out(api, goal["id"], 20_000)

        after = read(api, goal["id"])
        assert after["status"] == "active"
        assert after["is_complete"] is False
        # The completion was undone, so the date is gone with it.
        assert after["completed_on"] is None
        assert after["remaining_minor"] == 20_000

    def test_a_goal_can_be_completed_twice(self, api):
        goal = made(api, target_minor=100_000)
        put_in(api, goal["id"], 100_000, day="2026-11-05")
        take_out(api, goal["id"], 50_000, day="2026-11-10")
        put_in(api, goal["id"], 50_000, day="2026-11-20")

        after = read(api, goal["id"])
        assert after["status"] == "completed"
        # The most recent crossing, not the first.
        assert after["completed_on"] == "2026-11-20"

    def test_the_last_movement_date_is_reported(self, api):
        goal = made(api)

        put_in(api, goal["id"], 1000, day="2026-11-05")
        put_in(api, goal["id"], 1000, day="2026-11-25")

        assert read(api, goal["id"])["last_movement_on"] == "2026-11-25"

    def test_lowering_the_target_can_complete_a_goal(self, api):
        goal = made(api, target_minor=1_000_000, initial_minor=400_000)

        api.patch(url(goal["id"]), {"target_minor": 400_000}, format="json")

        after = read(api, goal["id"])
        assert after["status"] == "completed"
        # Lowering a target must never rewrite what was actually saved.
        assert after["contributed_minor"] == 400_000
        assert after["movement_count"] == 1


# --- editing and deleting -------------------------------------------------


class TestEditing:
    def test_a_name_can_change(self, api):
        goal = made(api)

        response = api.patch(url(goal["id"]), {"name": "Rainy day"}, format="json")

        assert response.status_code == 200
        assert response.json()["name"] == "Rainy day"

    def test_editing_leaves_the_history_alone(self, api):
        goal = made(api, initial_minor=300_000)

        api.patch(url(goal["id"]), {"name": "Rainy day"}, format="json")

        after = read(api, goal["id"])
        assert after["saved_minor"] == 300_000
        assert after["movement_count"] == 1

    def test_a_date_can_be_cleared(self, api):
        goal = made(api, target_date="2027-06-30")

        response = api.patch(url(goal["id"]), {"target_date": None}, format="json")

        assert response.json()["target_date"] is None

    def test_an_untouched_past_date_is_kept(self, api, ledger):
        """A date that has quietly passed stays.

        It was true when it was set, and erasing it on an unrelated edit
        would lose what the user planned.
        """
        goal_id = db.add_savings_goal(ledger,
            name="School fees",
            target=900_000,
            currency="TZS",
            target_date="2020-12-20", owner_id=OWNER)

        response = api.patch(url(goal_id), {"name": "School fees 2020"}, format="json")

        assert response.status_code == 200
        assert response.json()["target_date"] == "2020-12-20"

    def test_a_newly_chosen_past_date_is_refused(self, api):
        goal = made(api)

        response = api.patch(
            f"{url(goal['id'])}?today={TODAY}",
            {"target_date": "2020-01-01"},
            format="json",
        )

        assert response.status_code == 400
        assert "target_date" in response.json()

    def test_renaming_onto_another_goal_is_refused(self, api):
        made(api, name="Emergency fund")
        other = made(api, name="New laptop", target_minor=1_500_000)

        response = api.patch(
            url(other["id"]), {"name": "Emergency fund"}, format="json"
        )

        assert response.status_code == 400
        assert "name" in response.json()

    def test_a_goal_may_keep_its_own_name(self, api):
        goal = made(api)

        response = api.patch(
            url(goal["id"]), {"name": "Emergency fund"}, format="json"
        )

        assert response.status_code == 200

    def test_an_empty_patch_is_refused(self, api):
        goal = made(api)

        assert api.patch(url(goal["id"]), {}, format="json").status_code == 400

    def test_editing_a_goal_that_is_gone_is_a_404(self, api):
        assert api.patch(url(9999), {"name": "x"}, format="json").status_code == 404


class TestDeleting:
    def test_a_goal_can_be_deleted(self, api):
        goal = made(api)

        assert api.delete(url(goal["id"])).status_code == 204
        assert api.get(url(goal["id"])).status_code == 404

    def test_its_movements_go_with_it(self, api, ledger):
        goal = made(api, initial_minor=100_000)
        put_in(api, goal["id"], 50_000)

        api.delete(url(goal["id"]))

        assert db.count_goal_movements(ledger, goal["id"], owner_id=OWNER) == 0

    def test_other_goals_are_untouched(self, api):
        first = made(api)
        second = made(api, name="New laptop", target_minor=1_500_000)
        put_in(api, second["id"], 200_000)

        api.delete(url(first["id"]))

        assert read(api, second["id"])["saved_minor"] == 200_000

    def test_deleting_twice_is_a_404(self, api):
        goal = made(api)

        api.delete(url(goal["id"]))
        assert api.delete(url(goal["id"])).status_code == 404


# --- the movement history -------------------------------------------------


class TestMovements:
    def test_the_history_is_newest_first(self, api):
        goal = made(api)

        put_in(api, goal["id"], 1000, day="2026-11-01", note="first")
        put_in(api, goal["id"], 2000, day="2026-11-20", note="second")
        put_in(api, goal["id"], 3000, day="2026-11-10", note="third")

        rows = api.get(url(goal["id"], "movements/")).json()["results"]
        assert [row["note"] for row in rows] == ["second", "third", "first"]

    def test_it_holds_both_directions(self, api):
        goal = made(api, initial_minor=100_000)
        take_out(api, goal["id"], 20_000)

        rows = api.get(url(goal["id"], "movements/")).json()["results"]
        assert {row["movement_type"] for row in rows} == {
            "contribution",
            "withdrawal",
        }

    def test_it_can_be_filtered_by_direction(self, api):
        goal = made(api, initial_minor=100_000)
        take_out(api, goal["id"], 20_000)

        body = api.get(
            url(goal["id"], "movements/"), {"movement_type": "withdrawal"}
        ).json()

        assert body["count"] == 1
        assert body["results"][0]["amount_minor"] == 20_000

    def test_an_unknown_direction_is_refused(self, api):
        goal = made(api)

        response = api.get(
            url(goal["id"], "movements/"), {"movement_type": "sideways"}
        )

        assert response.status_code == 400

    def test_it_pages(self, api):
        goal = made(api)
        for day in range(1, 6):
            put_in(api, goal["id"], 1000, day=f"2026-11-0{day}")

        body = api.get(url(goal["id"], "movements/"), {"limit": 2}).json()

        assert body["count"] == 5
        assert len(body["results"]) == 2
        assert body["next_offset"] == 2

    def test_the_last_page_says_so(self, api):
        goal = made(api)
        put_in(api, goal["id"], 1000)

        body = api.get(url(goal["id"], "movements/"), {"limit": 5}).json()

        assert body["next_offset"] is None

    def test_a_goal_with_no_history_returns_an_empty_page(self, api):
        goal = made(api)

        body = api.get(url(goal["id"], "movements/")).json()

        assert body["count"] == 0
        assert body["results"] == []

    def test_history_for_a_goal_that_is_gone_is_a_404(self, api):
        assert api.get(url(9999, "movements/")).status_code == 404

    def test_there_is_no_way_to_edit_or_delete_one(self, api):
        """The ledger is immutable through the API.

        A contribution that happened, happened. A mistake is corrected
        by a movement the other way, which leaves both facts visible,
        rather than by quietly rewriting the record.
        """
        goal = made(api, initial_minor=100_000)
        movement = api.get(url(goal["id"], "movements/")).json()["results"][0]

        path = f"{url(goal['id'], 'movements/')}{movement['id']}/"
        assert api.patch(path, {"amount_minor": 1}, format="json").status_code == 404
        assert api.delete(path).status_code == 404


# --- the board ------------------------------------------------------------


class TestTheBoard:
    def test_an_account_with_no_goals_is_empty_not_zeroed(self, api):
        body = board(api)

        assert body["results"] == []
        assert body["goal_count"] == 0
        assert body["active_count"] == 0
        assert body["total_target_minor"] == 0

    def test_it_separates_active_from_completed(self, api):
        made(api, name="Emergency fund", target_minor=200_000, initial_minor=50_000)
        made(api, name="School fees", target_minor=100_000, initial_minor=100_000)

        body = board(api)

        assert [row["name"] for row in body["active"]] == ["Emergency fund"]
        assert [row["name"] for row in body["completed"]] == ["School fees"]
        assert body["active_count"] == 1
        assert body["completed_count"] == 1
        assert body["counts"] == {"active": 1, "completed": 1}

    def test_the_closest_to_done_comes_first(self, api):
        made(api, name="Far", target_minor=1_000_000, initial_minor=100_000)
        made(api, name="Near", target_minor=100_000, initial_minor=90_000)
        made(api, name="Middle", target_minor=200_000, initial_minor=100_000)

        assert [row["name"] for row in board(api)["active"]] == [
            "Near",
            "Middle",
            "Far",
        ]

    def test_the_totals_cover_the_active_goals_only(self, api):
        made(api, name="Emergency fund", target_minor=200_000, initial_minor=50_000)
        made(api, name="School fees", target_minor=100_000, initial_minor=100_000)

        body = board(api)

        # Rolling the finished one in would make the headline climb the
        # moment a goal completes, which reads as progress on what is
        # left when it is the opposite.
        assert body["total_target_minor"] == 200_000
        assert body["total_saved_minor"] == 50_000
        assert body["total_remaining_minor"] == 150_000
        assert body["progress"] == pytest.approx(0.25)
        assert body["progress_percent"] == 25

    def test_the_list_can_be_filtered_by_status(self, api):
        made(api, name="Emergency fund", target_minor=200_000, initial_minor=50_000)
        made(api, name="School fees", target_minor=100_000, initial_minor=100_000)

        body = api.get(GOALS, {"status": "completed"}).json()

        assert [row["name"] for row in body["results"]] == ["School fees"]
        assert body["goal_count"] == 1

    def test_an_unknown_status_is_refused(self, api):
        assert api.get(GOALS, {"status": "paused"}).status_code == 400

    def test_the_list_can_be_filtered_by_due_date(self, api):
        made(api, name="Soon", target_date="2026-12-31")
        made(api, name="Later", target_minor=500_000, target_date="2027-12-31")
        made(api, name="Undated", target_minor=400_000)

        body = api.get(GOALS, {"due_before": "2027-01-31"}).json()

        # An undated goal is not "due" at all, so it is not in an answer
        # about what is coming up.
        assert [row["name"] for row in body["results"]] == ["Soon"]


class TestCurrency:
    def test_a_board_is_about_one_currency(self, api):
        made(api, name="Shillings", target_minor=100_000, currency="TZS")
        made(api, name="Dollars", target_minor=50_000, currency="USD")
        made(api, name="More shillings", target_minor=200_000, currency="TZS")

        body = board(api)

        assert body["currency"] == "TZS"
        # Both are at zero, so the larger target leads — the order is
        # by progress, not by when they were made.
        assert [row["name"] for row in body["results"]] == [
            "More shillings",
            "Shillings",
        ]

    def test_the_other_currencies_are_named_never_added(self, api):
        made(api, name="Shillings", target_minor=100_000, currency="TZS")
        made(api, name="Dollars", target_minor=50_000, currency="USD")

        body = board(api)

        assert body["other_currencies"] == [{"currency": "USD", "goal_count": 1}]
        # 100,000 shillings and 50,000 cents were never summed.
        assert body["total_target_minor"] == 100_000

    def test_a_currency_can_be_asked_for(self, api):
        made(api, name="Shillings", target_minor=100_000, currency="TZS")
        made(api, name="Dollars", target_minor=50_000, currency="USD")

        body = board(api, currency="USD")

        assert body["currency"] == "USD"
        assert [row["name"] for row in body["results"]] == ["Dollars"]

    def test_an_unsupported_currency_is_refused(self, api):
        assert api.get(SUMMARY, {"currency": "XYZ"}).status_code == 400

    def test_a_movement_takes_the_goals_currency(self, api):
        goal = made(api, currency="USD", target_minor=100_000)

        body = put_in(api, goal["id"], 25_000).json()

        # Never converted: accepting another currency would mean an
        # exchange rate, and there are none in this system.
        assert body["movement"]["currency"] == "USD"


# --- accounting separation ------------------------------------------------
#
# The rule this feature lives or dies by: money set aside is not spent,
# and money taken back is not earned.


def an_expense(day: int, amount: int, category="food"):
    return Transaction(
        date=date(2026, 11, day),
        description="Thing",
        amount_cents=amount,
        category=category,
        currency="TZS",
    )


class TestSavingsAreNotTransactions:
    def test_a_contribution_creates_no_transaction(self, api, ledger):
        goal = made(api)

        put_in(api, goal["id"], 150_000)

        assert api.get("/api/v1/transactions/").json()["count"] == 0

    def test_a_withdrawal_creates_no_transaction(self, api):
        goal = made(api, initial_minor=150_000)

        take_out(api, goal["id"], 50_000)

        assert api.get("/api/v1/transactions/").json()["count"] == 0

    def test_contributions_do_not_become_expenses_on_the_dashboard(self, api, ledger):
        db.add_transaction(ledger, an_expense(10, -20_000), owner_id=OWNER)
        goal = made(api)

        put_in(api, goal["id"], 500_000)

        totals = api.get(
            "/api/v1/dashboard/summary/", {"today": TODAY, "anchor": TODAY}
        ).json()["totals"]
        assert totals["expense_minor"] == 20_000

    def test_withdrawals_do_not_become_income(self, api, ledger):
        db.add_transaction(ledger, an_expense(10, 100_000, category="salary"),
                           owner_id=OWNER)
        goal = made(api, initial_minor=500_000)

        take_out(api, goal["id"], 300_000)

        totals = api.get(
            "/api/v1/dashboard/summary/", {"today": TODAY, "anchor": TODAY}
        ).json()["totals"]
        assert totals["income_minor"] == 100_000

    def test_net_movement_is_not_distorted(self, api, ledger):
        db.add_transaction(ledger, an_expense(10, 100_000, category="salary"),
                           owner_id=OWNER)
        db.add_transaction(ledger, an_expense(11, -40_000), owner_id=OWNER)
        goal = made(api, initial_minor=500_000)
        take_out(api, goal["id"], 100_000)

        totals = api.get(
            "/api/v1/dashboard/summary/", {"today": TODAY, "anchor": TODAY}
        ).json()["totals"]
        assert totals["net_minor"] == 60_000

    def test_contributions_do_not_fill_a_budget_bar(self, api, ledger):
        db.add_transaction(ledger, an_expense(10, -20_000), owner_id=OWNER)
        api.post(
            "/api/v1/budgets/",
            {
                "budget_type": "category",
                "category": "food",
                "amount_minor": 100_000,
                "currency": "TZS",
                "month": "2026-11",
            },
            format="json",
        )
        goal = made(api)

        put_in(api, goal["id"], 80_000)

        budgets = api.get(
            "/api/v1/budgets/summary/", {"today": TODAY, "month": "2026-11"}
        ).json()
        food = next(row for row in budgets["results"] if row["category"] == "food")
        assert food["spent_minor"] == 20_000
        assert food["status"] == "on_track"

    def test_an_overall_budget_ignores_savings_too(self, api, ledger):
        db.add_transaction(ledger, an_expense(10, -20_000), owner_id=OWNER)
        api.post(
            "/api/v1/budgets/",
            {
                "budget_type": "overall",
                "amount_minor": 100_000,
                "currency": "TZS",
                "month": "2026-11",
            },
            format="json",
        )
        goal = made(api)
        put_in(api, goal["id"], 500_000)

        budgets = api.get(
            "/api/v1/budgets/summary/", {"today": TODAY, "month": "2026-11"}
        ).json()
        assert budgets["overall"]["spent_minor"] == 20_000

    def test_reports_do_not_see_savings(self, api, ledger):
        db.add_transaction(ledger, an_expense(10, -20_000), owner_id=OWNER)
        goal = made(api)
        put_in(api, goal["id"], 500_000)

        report = api.get(
            "/api/v1/reports/summary/",
            {"today": TODAY, "period": "month", "anchor": TODAY},
        ).json()
        assert report["totals"]["expense_minor"] == 20_000

    def test_a_separately_recorded_expense_still_counts(self, api, ledger):
        """Nothing is deduplicated.

        If the user records the matching expense themselves, it is a
        real transaction, because they said so. The goal movement is
        still not one.
        """
        goal = made(api)
        put_in(api, goal["id"], 50_000)
        db.add_transaction(ledger, an_expense(10, -50_000, category="other"),
                           owner_id=OWNER)

        totals = api.get(
            "/api/v1/dashboard/summary/", {"today": TODAY, "anchor": TODAY}
        ).json()["totals"]
        assert totals["expense_minor"] == 50_000
        assert read(api, goal["id"])["saved_minor"] == 50_000

    def test_a_transaction_never_moves_a_goal(self, api, ledger):
        goal = made(api, initial_minor=50_000)

        db.add_transaction(ledger, an_expense(10, -20_000), owner_id=OWNER)

        assert read(api, goal["id"])["saved_minor"] == 50_000
        assert read(api, goal["id"])["movement_count"] == 1

    def test_no_payload_calls_a_goal_balance_cash(self, api):
        """A goal balance is not a bank balance.

        Nothing here knows where the money physically is, so no field
        may imply that it does.
        """
        goal = made(api, initial_minor=50_000)
        body = read(api, goal["id"])

        forbidden = ("balance", "cash", "account_balance", "bank")
        assert not [key for key in body if any(word in key for word in forbidden)]


# --- the door -------------------------------------------------------------


class TestAuthentication:
    @pytest.mark.parametrize(
        "path",
        [GOALS, SUMMARY, f"{GOALS}1/", f"{GOALS}1/movements/"],
    )
    def test_reading_needs_the_owner(self, anon, path):
        assert anon.get(path).status_code in (401, 403)

    def test_writing_needs_the_owner(self, anon):
        response = anon.post(
            GOALS, {"name": "Theirs", "target_minor": 1000}, format="json"
        )

        assert response.status_code in (401, 403)

    def test_contributing_needs_the_owner(self, anon):
        response = anon.post(
            f"{GOALS}1/contributions/", {"amount_minor": 1000}, format="json"
        )

        assert response.status_code in (401, 403)

    def test_deleting_needs_the_owner(self, anon):
        assert anon.delete(f"{GOALS}1/").status_code in (401, 403)

    def test_a_stranger_is_turned_away(self, api):
        api.credentials(HTTP_AUTHORIZATION="Bearer stranger-token")

        assert api.get(GOALS).status_code in (401, 403)

    def test_the_owner_is_never_taken_from_the_request(self, api, ledger):
        """A client cannot nominate whose goal this is.

        There is no owner field to send, and sending one changes
        nothing: the account is decided by the verified token at the
        door, not by the body.
        """
        response = api.post(
            f"{GOALS}?today={TODAY}",
            {
                "name": "Emergency fund",
                "target_minor": 100_000,
                "user": 99,
                "user_id": 99,
                "owner": "someone.else@gmail.com",
            },
            format="json",
        )

        assert response.status_code == 201
        assert "user" not in response.json()
        assert "owner" not in response.json()


# --- precision ------------------------------------------------------------


def test_amounts_are_integers_end_to_end(api):
    """No float ever touches money.

    Saving 0.1 + 0.2 of anything and reading back 0.30000000000000004
    is the bug this rule exists to make impossible.
    """
    goal = made(api, target_minor=1_000_000_000)

    put_in(api, goal["id"], 333_333_333)
    put_in(api, goal["id"], 333_333_333)
    put_in(api, goal["id"], 333_333_333)

    body = read(api, goal["id"])
    assert body["saved_minor"] == 999_999_999
    assert isinstance(body["saved_minor"], int)
    assert body["remaining_minor"] == 1


def test_a_half_percent_rounds_the_way_the_app_does(api):
    """The server and the screen must not differ by one.

    850,000 of 2,000,000 is exactly 42.5%. Python's built-in round
    rounds halves to even and would say 42; Dart rounds half away from
    zero and the app shows 43. `money.percent` matches Dart, so the
    figure sent and the figure displayed are the same figure.
    """
    goal = made(api, target_minor=2_000_000, initial_minor=850_000)

    assert read(api, goal["id"])["progress"] == pytest.approx(0.425)
    assert read(api, goal["id"])["progress_percent"] == 43
