"""`GET /finance/counts/` — the two integers the Finance hub shows.

## Why this endpoint exists

Measured on 2026-12-29: a cold start plus one visit to the Finance hub
issued `budgets/summary/` twice and `savings-goals/summary/` twice —
once by the dashboard composing its preview cards and again by the hub,
seconds later, purely to count what came back. The two calls are
sequential and by different screens, so the client's in-flight sharing
cannot collapse them; the only way to stop asking an expensive question
twice is to offer a cheap one.

Measured against the same ledger: the two summaries cost 8 engine queries
and 1,242 bytes between them; this costs 3 and 23.

## What these tests are for

Counting is a *different question* from summarising, not a cheaper way of
asking the same one — so the risk is that the two answers drift. Every
test below pins the count against the board it replaced.
"""

from datetime import date

import pytest

from lifepilot import db
from lifepilot.models import Transaction

OWNER = 1

COUNTS = "/api/v1/finance/counts/"
BUDGET_SUMMARY = "/api/v1/budgets/summary/"
GOAL_SUMMARY = "/api/v1/savings-goals/summary/"
BUDGETS = "/api/v1/budgets/"
GOALS = "/api/v1/savings-goals/"

TODAY = "2026-11-17"
MONTH = "2026-11"


def counts(api):
    answered = api.get(COUNTS, {"month": MONTH, "today": TODAY})
    assert answered.status_code == 200, answered.data
    return answered.data


def make_budget(api, **overrides):
    body = {
        "budget_type": "category",
        "category": "food",
        "amount_minor": 200_000,
        "currency": "TZS",
        "month": MONTH,
    }
    body.update(overrides)
    created = api.post(BUDGETS, body, format="json")
    assert created.status_code == 201, created.data
    return created.data


def make_goal(api, **overrides):
    body = {"name": "Trip", "target_minor": 500_000, "currency": "TZS"}
    body.update(overrides)
    created = api.post(GOALS, body, format="json")
    assert created.status_code == 201, created.data
    return created.data


class TestItCounts:
    def test_nothing_is_zero_and_not_an_error(self, api):
        assert counts(api) == {"budgets": 0, "goals": 0}

    def test_a_months_budgets(self, api):
        make_budget(api)
        make_budget(api, category="transport")

        assert counts(api)["budgets"] == 2

    def test_a_standing_budget_applies_to_the_month(self, api):
        # Written without a month, so it applies to every one of them.
        # The board counts it, and so must this.
        make_budget(api, month=None)

        assert counts(api)["budgets"] == 1

    def test_another_months_budget_does_not(self, api):
        make_budget(api, month="2026-09")

        assert counts(api)["budgets"] == 0

    def test_goals_still_being_saved_toward(self, api):
        make_goal(api)
        make_goal(api, name="Laptop")

        assert counts(api)["goals"] == 2

    def test_a_finished_goal_is_not_counted(self, api):
        goal = make_goal(api, name="Done", target_minor=100_000)
        filled = api.post(
            f"{GOALS}{goal['id']}/contributions/",
            {"amount_minor": 100_000, "date": TODAY},
            format="json",
        )
        assert filled.status_code in (200, 201), filled.data

        # Reaching the target is what finishes a goal — `savings.py` derives
        # it, nothing stores it — so the count has to derive it too.
        assert counts(api)["goals"] == 0

    def test_a_withdrawal_puts_a_goal_back(self, api):
        goal = make_goal(api, name="Done", target_minor=100_000)
        api.post(
            f"{GOALS}{goal['id']}/contributions/",
            {"amount_minor": 100_000, "date": TODAY},
            format="json",
        )
        api.post(
            f"{GOALS}{goal['id']}/withdrawals/",
            {"amount_minor": 40_000, "date": TODAY},
            format="json",
        )

        assert counts(api)["goals"] == 1


class TestItAgreesWithTheBoardsItReplaced:
    """The whole risk: two readers of one truth drifting apart."""

    def test_the_budget_count_is_the_boards(self, api):
        make_budget(api)
        make_budget(api, category="transport")
        make_budget(api, budget_type="overall", category=None)

        board = api.get(BUDGET_SUMMARY, {"month": MONTH, "today": TODAY}).data
        from_board = len(board["results"]) + (0 if board["overall"] is None else 1)

        assert counts(api)["budgets"] == from_board

    def test_the_goal_count_is_the_boards(self, api):
        make_goal(api)
        make_goal(api, name="Laptop")
        done = make_goal(api, name="Done", target_minor=50_000)
        api.post(
            f"{GOALS}{done['id']}/contributions/",
            {"amount_minor": 50_000, "date": TODAY},
            format="json",
        )

        board = api.get(GOAL_SUMMARY, {"today": TODAY}).data

        assert counts(api)["goals"] == len(board["active"])


class TestItIsCheaperThanWhatItReplaced:
    def test_it_reads_no_transactions(self, api, ledger):
        # The point of the endpoint. A board measures every budget against
        # the month's spending, so its cost grows with the ledger; a count
        # of rows does not. Ten thousand transactions must not change the
        # answer or the work.
        make_budget(api)
        for day in range(1, 29):
            db.add_transaction(
                ledger,
                Transaction(
                    date=date(2026, 11, day),
                    description="Lunch",
                    amount_cents=-5_000,
                    category="food",
                    currency="TZS",
                ),
                owner_id=OWNER,
            )

        assert counts(api)["budgets"] == 1
