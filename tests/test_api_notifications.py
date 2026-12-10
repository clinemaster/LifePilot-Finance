"""Notifications, over HTTP.

The feature is easy to build and easy to get wrong in one specific way:
telling someone the same thing twice. Most of what is protected here is
that the second sync of an unchanged situation writes nothing, that
crossing the next threshold writes something different, and that a
channel the user turned off writes nothing at all.
"""

import re
from datetime import date
from pathlib import Path

import pytest

from lifepilot import db, notifications
from lifepilot.models import Transaction

#: The account every record in these tests belongs to.
#:
#: Ownership is a required argument since Phase 1B step 5 (Rule 5), so a
#: test has to name an owner like any other caller. One named constant
#: rather than a bare 1 at two hundred call sites, and the cross-account
#: tests in `test_isolation.py` pass their own ids instead.
OWNER = 1


INBOX = "/api/v1/notifications/"
SYNC = "/api/v1/notifications/sync/"
READ_ALL = "/api/v1/notifications/read-all/"
PREFERENCES = "/api/v1/notifications/preferences/"

TODAY = "2026-11-29"


def tx(day, amount, category, description="Thing", month=11, currency="TZS"):
    return Transaction(
        date=date(2026, month, day),
        description=description,
        amount_cents=amount,
        category=category,
        currency=currency,
    )


def sync(api, **extra):
    body = {"today": TODAY}
    body.update(extra)
    return api.post(SYNC, body, format="json")


def synced(api, **extra) -> dict:
    response = sync(api, **extra)
    assert response.status_code == 200, response.json()
    return response.json()


def inbox(api, **params) -> dict:
    return api.get(INBOX, params).json()


def prefer(api, **changes):
    return api.patch(PREFERENCES, changes, format="json")


@pytest.fixture
def money(ledger):
    """An account with a budget under pressure and a goal part-way."""
    for row in (
        tx(1, 1_900_000, "salary", "Salary"),
        tx(10, -450_000, "housing", "Rent"),
        tx(12, -18_500, "food", "Lunch"),
    ):
        db.add_transaction(ledger, row, owner_id=OWNER)

    db.add_budget_plan(ledger,
        kind="category",
        category="food",
        amount=20_000,
        currency="TZS",
        month="2026-11", owner_id=OWNER)
    db.add_budget_plan(ledger,
        kind="overall",
        category=None,
        amount=800_000,
        currency="TZS",
        month="2026-11", owner_id=OWNER)

    goal = db.add_savings_goal(ledger, name="Emergency fund", target=2_000_000, currency="TZS",
                               owner_id=OWNER)
    db.add_goal_movement(ledger,
        goal_id=goal,
        kind="contribution",
        amount=1_100_000,
        currency="TZS",
        date="2026-11-05", owner_id=OWNER)
    return ledger


# --- the thing that must not happen twice --------------------------------


class TestDuplicates:
    def test_the_second_sync_of_the_same_situation_writes_nothing(self, api, money):
        first = synced(api)
        assert first["new_count"] > 0

        assert synced(api)["new_count"] == 0
        assert synced(api)["new_count"] == 0

    def test_the_inbox_does_not_grow_on_a_repeat_sync(self, api, money):
        synced(api)
        before = inbox(api)["count"]

        synced(api)

        assert inbox(api)["count"] == before

    def test_crossing_the_next_threshold_is_a_new_notice(self, api, money, ledger):
        first = synced(api)
        assert any("nearly used" in row["title"] for row in first["new"])

        # 18,500 of 20,000 was near the limit; this passes it.
        db.add_transaction(ledger, tx(20, -5_000, "food", "Dinner"), owner_id=OWNER)

        second = synced(api)
        assert [row["title"] for row in second["new"]] == ["Food budget reached"]

    def test_spending_more_past_a_threshold_says_nothing_further(
        self, api, money, ledger
    ):
        """Passing a limit is told once, not once per purchase."""
        db.add_transaction(ledger, tx(20, -5_000, "food", "Dinner"), owner_id=OWNER)
        synced(api)

        db.add_transaction(ledger, tx(21, -5_000, "food", "More dinner"), owner_id=OWNER)

        assert synced(api)["new_count"] == 0

    def test_a_milestone_is_not_repeated_when_saving_continues(
        self, api, money, ledger
    ):
        synced(api)

        db.add_goal_movement(ledger,
            goal_id=1,
            kind="contribution",
            amount=50_000,
            currency="TZS",
            date="2026-11-10", owner_id=OWNER)

        # Still 50%-something: no new milestone, so nothing to say.
        assert synced(api)["new_count"] == 0

    def test_the_next_milestone_is_a_new_notice(self, api, money, ledger):
        synced(api)

        db.add_goal_movement(ledger,
            goal_id=1,
            kind="contribution",
            amount=450_000,
            currency="TZS",
            date="2026-11-10", owner_id=OWNER)

        # 1,550,000 of 2,000,000 is 77.5%, so the 75% quarter is newly
        # crossed — and the notice says 78%, where the goal actually is,
        # rather than 75%, which is only how it qualified to be sent.
        titles = [row["title"] for row in synced(api)["new"]]

        assert any("78%" in title for title in titles), titles

    def test_a_withdrawal_below_a_milestone_does_not_re_announce_it(
        self, api, money, ledger
    ):
        """Dropping below and climbing back is not news.

        The milestone was reached; saying so again would make a
        withdrawal feel like a punishment and a re-deposit like an
        achievement.
        """
        synced(api)

        db.add_goal_movement(ledger,
            goal_id=1,
            kind="withdrawal",
            amount=200_000,
            currency="TZS",
            date="2026-11-10", owner_id=OWNER)
        db.add_goal_movement(ledger,
            goal_id=1,
            kind="contribution",
            amount=200_000,
            currency="TZS",
            date="2026-11-11", owner_id=OWNER)

        assert synced(api)["new_count"] == 0


# --- what is worth saying -------------------------------------------------


class TestBudgetAlerts:
    def test_a_budget_near_its_limit_is_reported(self, api, money):
        titles = [row["title"] for row in synced(api)["new"]]

        assert "Food budget nearly used" in titles

    def test_the_figure_matches_the_budgets_endpoint(self, api, money):
        board = api.get(
            "/api/v1/budgets/summary/", {"month": "2026-11", "today": TODAY}
        ).json()
        food = next(row for row in board["results"] if row["category"] == "food")

        notice = next(
            row for row in synced(api)["new"] if row["title"].startswith("Food")
        )

        assert f"{food['utilization_percent']}%" in notice["body"]

    def test_a_comfortable_budget_says_nothing(self, api, ledger):
        db.add_transaction(ledger, tx(10, -5_000, "food", "Lunch"), owner_id=OWNER)
        db.add_budget_plan(ledger,
            kind="category",
            category="food",
            amount=100_000,
            currency="TZS",
            month="2026-11", owner_id=OWNER)

        assert synced(api)["new_count"] == 0

    def test_an_account_with_no_budgets_is_not_told_about_budgets(self, api, ledger):
        """No budget set is not a budget of zero."""
        db.add_transaction(ledger, tx(10, -50_000, "food", "Groceries"), owner_id=OWNER)

        kinds = [row["kind"] for row in synced(api)["new"]]

        assert "budget" not in kinds
        assert "budget_period" not in kinds

    def test_an_empty_account_is_told_nothing_at_all(self, api, ledger):
        assert synced(api)["new_count"] == 0

    def test_a_budget_notice_points_at_the_budget(self, api, money):
        notice = next(
            row for row in synced(api)["new"] if row["kind"] == "budget"
        )

        assert notice["target"] == "budgets"
        assert notice["target_id"]


class TestSavingsMilestones:
    def test_a_milestone_is_reported_with_its_goal(self, api, money):
        notice = next(
            row
            for row in synced(api)["new"]
            if row["kind"] == "savings_milestone"
        )

        assert "Emergency fund" in notice["title"]
        # Where the goal actually stands, not the quarter it crossed.
        # The fixture sits at 55%, having passed 50%, and a notice
        # saying "50% there" beside a screen saying 55% is a figure the
        # reader can check and find wrong.
        assert "55%" in notice["title"]
        assert notice["params"]["percent"] == 55
        assert notice["target"] == "savings"

    def test_but_it_is_still_keyed_on_the_milestone(self, api, money, ledger):
        """Which is what keeps it one notice per quarter.

        Wording it with the balance and keying it with the balance are
        different things: the second would turn every contribution into
        a notification.
        """
        assert synced(api)["new_count"] >= 1

        db.add_goal_movement(ledger,
            goal_id=1,
            kind="contribution",
            amount=10_000,
            currency="TZS",
            date="2026-11-09", owner_id=OWNER)

        # Still inside the same quarter, so nothing new to say.
        milestones = [
            row
            for row in synced(api)["new"]
            if row["kind"] == "savings_milestone"
        ]
        assert milestones == []

    def test_a_goal_barely_started_says_nothing(self, api, ledger):
        goal = db.add_savings_goal(ledger, name="New laptop", target=1_000_000, currency="TZS",
                                   owner_id=OWNER)
        db.add_goal_movement(ledger,
            goal_id=goal,
            kind="contribution",
            amount=50_000,
            currency="TZS",
            date="2026-11-05", owner_id=OWNER)

        assert synced(api)["new_count"] == 0

    def test_a_finished_goal_is_congratulated_once(self, api, ledger):
        goal = db.add_savings_goal(ledger, name="School fees", target=100_000, currency="TZS",
                                   owner_id=OWNER)
        db.add_goal_movement(ledger,
            goal_id=goal,
            kind="contribution",
            amount=100_000,
            currency="TZS",
            date="2026-11-05", owner_id=OWNER)

        titles = [row["title"] for row in synced(api)["new"]]
        assert "School fees complete" in titles
        assert synced(api)["new_count"] == 0


class TestMonthlySummary:
    def test_it_reports_last_month_with_real_figures(self, api, ledger):
        prefer(api, channels={"monthly_summary": True})
        db.add_transaction(ledger, tx(5, 1_800_000, "salary", "Salary", month=10),
                           owner_id=OWNER)
        db.add_transaction(ledger, tx(15, -40_000, "food", "Groceries", month=10),
                           owner_id=OWNER)

        notice = next(
            row for row in synced(api)["new"] if row["kind"] == "monthly_summary"
        )

        assert "October" in notice["title"]
        assert "1,800,000" in notice["body"]
        assert "40,000" in notice["body"]
        assert notice["target"] == "reports"

    def test_a_month_with_nothing_in_it_is_not_summarised(self, api, ledger):
        prefer(api, channels={"monthly_summary": True})
        db.add_transaction(ledger, tx(10, -5_000, "food", "Lunch"), owner_id=OWNER)

        kinds = [row["kind"] for row in synced(api)["new"]]
        assert "monthly_summary" not in kinds

    def test_it_is_off_by_default(self, api, ledger):
        db.add_transaction(ledger, tx(5, 1_800_000, "salary", "Salary", month=10),
                           owner_id=OWNER)

        kinds = [row["kind"] for row in synced(api)["new"]]
        assert "monthly_summary" not in kinds


# --- the user's choices are obeyed ---------------------------------------


class TestPreferences:
    def test_the_defaults_are_the_two_that_act_on_money(self, api):
        body = api.get(PREFERENCES).json()

        assert body["channels"]["budget_alerts"] is True
        assert body["channels"]["savings_milestones"] is True
        assert body["channels"]["monthly_summary"] is False
        assert body["channels"]["transaction_reminders"] is False

    def test_turning_a_channel_off_stops_its_notices(self, api, money):
        prefer(api, channels={"budget_alerts": False})

        kinds = [row["kind"] for row in synced(api)["new"]]

        assert "budget" not in kinds
        # The others still arrive.
        assert "savings_milestone" in kinds

    def test_a_channel_that_is_off_writes_nothing_even_to_the_inbox(
        self, api, money
    ):
        """Off means not written, not written-and-hidden.

        An inbox that fills with things the user said they did not want
        is the same intrusion by a quieter route.
        """
        prefer(api, channels={"budget_alerts": False, "savings_milestones": False})
        synced(api)

        assert inbox(api)["count"] == 0

    def test_the_master_switch_stops_everything(self, api, money):
        prefer(api, enabled=False)

        assert synced(api)["new_count"] == 0
        assert inbox(api)["count"] == 0

    def test_a_change_is_partial_and_keeps_the_rest(self, api):
        prefer(api, channels={"monthly_summary": True})

        body = api.get(PREFERENCES).json()
        assert body["channels"]["monthly_summary"] is True
        assert body["channels"]["budget_alerts"] is True

    def test_the_reminder_time_is_stored_for_the_device_to_use(self, api):
        response = prefer(api, reminder_minute=19 * 60 + 30, reminder_days=[0, 2, 4])

        assert response.status_code == 200
        body = response.json()
        assert body["reminder_minute"] == 1170
        assert body["reminder_days"] == [0, 2, 4]

    def test_days_are_sorted_and_deduplicated(self, api):
        body = prefer(api, reminder_days=[4, 0, 4, 2]).json()

        assert body["reminder_days"] == [0, 2, 4]

    def test_an_impossible_time_is_refused(self, api):
        assert prefer(api, reminder_minute=2000).status_code == 400
        assert prefer(api, reminder_minute=-1).status_code == 400

    def test_an_impossible_day_is_refused(self, api):
        assert prefer(api, reminder_days=[9]).status_code == 400

    def test_an_unknown_channel_is_refused(self, api):
        response = prefer(api, channels={"marketing_blasts": True})

        assert response.status_code == 400
        assert "channels" in response.json()

    def test_a_non_boolean_switch_is_refused(self, api):
        assert prefer(api, channels={"budget_alerts": "yes"}).status_code == 400

    def test_an_empty_change_is_refused(self, api):
        assert api.patch(PREFERENCES, {}, format="json").status_code == 400


class TestQuietContent:
    def test_every_notice_carries_a_figureless_version(self, api, money):
        for row in synced(api)["new"]:
            assert row["quiet_title"]
            assert row["quiet_body"]

    def test_the_quiet_version_names_no_amount_or_percentage(self, api, money):
        for row in synced(api)["new"]:
            quiet = f"{row['quiet_title']} {row['quiet_body']}"
            assert "%" not in quiet
            assert not any(character.isdigit() for character in quiet)

    def test_the_setting_travels_with_the_account(self, api):
        prefer(api, quiet_content=True)

        assert api.get(PREFERENCES).json()["quiet_content"] is True


# --- the inbox ------------------------------------------------------------


class TestInbox:
    def test_it_lists_what_was_written(self, api, money):
        written = synced(api)["new_count"]

        body = inbox(api)
        assert body["count"] == written
        assert body["unread_count"] == written

    def test_everything_starts_unread(self, api, money):
        synced(api)

        assert all(row["is_read"] is False for row in inbox(api)["results"])

    def test_one_can_be_marked_read(self, api, money):
        synced(api)
        first = inbox(api)["results"][0]

        response = api.patch(
            f"{INBOX}{first['id']}/", {"is_read": True}, format="json"
        )

        assert response.status_code == 200
        assert response.json()["is_read"] is True
        assert inbox(api)["unread_count"] < inbox(api)["count"]

    def test_marking_read_can_be_undone(self, api, money):
        synced(api)
        first = inbox(api)["results"][0]

        api.patch(f"{INBOX}{first['id']}/", {"is_read": True}, format="json")
        api.patch(f"{INBOX}{first['id']}/", {"is_read": False}, format="json")

        assert inbox(api)["unread_count"] == inbox(api)["count"]

    def test_all_can_be_marked_read_at_once(self, api, money):
        synced(api)

        response = api.post(READ_ALL, {}, format="json")

        assert response.status_code == 200
        assert response.json()["unread_count"] == 0
        assert inbox(api)["unread_count"] == 0

    def test_only_the_unread_can_be_listed(self, api, money):
        synced(api)
        first = inbox(api)["results"][0]
        api.patch(f"{INBOX}{first['id']}/", {"is_read": True}, format="json")

        body = inbox(api, unread="true")

        assert all(row["is_read"] is False for row in body["results"])

    def test_one_can_be_deleted(self, api, money):
        synced(api)
        first = inbox(api)["results"][0]

        assert api.delete(f"{INBOX}{first['id']}/").status_code == 204
        assert api.patch(
            f"{INBOX}{first['id']}/", {"is_read": True}, format="json"
        ).status_code == 404

    def test_the_whole_inbox_can_be_cleared(self, api, money):
        synced(api)

        response = api.delete(INBOX)

        assert response.status_code == 200
        assert inbox(api)["count"] == 0

    def test_a_deleted_notice_is_not_rewritten_by_the_next_sync(self, api, money):
        """Dismissing is a decision, not a pause.

        The key stays in the table only while the row does, so this is
        the one case where a notice can return — and it should not,
        because the user has already seen it and said no.
        """
        synced(api)
        api.delete(INBOX)

        assert synced(api)["new_count"] == 0

    def test_it_pages(self, api, money):
        synced(api)

        body = inbox(api, limit=1)

        assert len(body["results"]) == 1
        assert body["next_offset"] == 1

    def test_an_empty_inbox_is_empty_not_an_error(self, api):
        body = inbox(api)

        assert body["count"] == 0
        assert body["unread_count"] == 0
        assert body["results"] == []


# --- refusals and the door ------------------------------------------------


class TestRefusals:
    def test_a_malformed_today_is_refused(self, api, money):
        response = api.post(SYNC, {"today": "Tuesday"}, format="json")

        assert response.status_code == 400

    def test_an_unsupported_currency_is_refused(self, api, money):
        assert sync(api, currency="XYZ").status_code == 400

    def test_a_notice_that_is_gone_is_a_404(self, api):
        assert api.delete(f"{INBOX}9999/").status_code == 404

    def test_a_non_boolean_read_flag_is_refused(self, api, money):
        synced(api)
        first = inbox(api)["results"][0]

        response = api.patch(
            f"{INBOX}{first['id']}/", {"is_read": "yes"}, format="json"
        )

        assert response.status_code == 400


class TestAuthentication:
    @pytest.mark.parametrize("path", [INBOX, PREFERENCES])
    def test_reading_needs_the_owner(self, anon, path):
        assert anon.get(path).status_code in (401, 403)

    def test_syncing_needs_the_owner(self, anon):
        assert anon.post(SYNC, {}, format="json").status_code in (401, 403)

    def test_changing_preferences_needs_the_owner(self, anon):
        response = anon.patch(PREFERENCES, {"enabled": False}, format="json")

        assert response.status_code in (401, 403)

    def test_a_stranger_is_turned_away(self, api):
        api.credentials(HTTP_AUTHORIZATION="Bearer stranger-token")

        assert api.get(INBOX).status_code in (401, 403)


# --- privacy --------------------------------------------------------------


def test_a_notice_title_is_not_logged(api, money, caplog):
    """A log is not exempt from the thing quiet content exists for."""
    import logging

    with caplog.at_level(logging.DEBUG):
        synced(api)

    assert "Food budget" not in caplog.text
    assert "Emergency fund" not in caplog.text
    assert "notification sync: new=" in caplog.text


# --- syncing reads; it never writes a financial record --------------------


def test_syncing_changes_no_financial_record(api, money):
    before = api.get("/api/v1/transactions/").json()["count"]
    budgets = api.get(
        "/api/v1/budgets/summary/", {"month": "2026-11", "today": TODAY}
    ).json()["budget_count"]
    goals = api.get("/api/v1/savings-goals/summary/").json()["goal_count"]

    synced(api)
    synced(api)

    assert api.get("/api/v1/transactions/").json()["count"] == before
    assert (
        api.get(
            "/api/v1/budgets/summary/", {"month": "2026-11", "today": TODAY}
        ).json()["budget_count"]
        == budgets
    )
    assert api.get("/api/v1/savings-goals/summary/").json()["goal_count"] == goals


class TestTheLockScreenIsPrivateByDefault:
    """Nobody has to opt in to not showing their balance to a stranger.

    This shipped the other way round in Phase 19 — the switch defaulted
    to off — and the completion report said it defaulted to on, which is
    how it survived review. The requirement is that a figure reaches a
    lock screen only when the user has explicitly permitted it, so the
    default has to be the quiet one, and these are the assertions that
    were missing.
    """

    def test_a_fresh_account_hides_amounts(self, api):
        body = api.get(PREFERENCES).json()

        assert body["quiet_content"] is True

    def test_the_engine_agrees_without_a_stored_row(self, ledger):
        from lifepilot import services

        assert services.notification_preferences(ledger,
                                                 owner_id=OWNER).quiet_content is True

    def test_a_notice_still_carries_both_wordings(self, api, money):
        """The quiet default must not cost the inbox its real sentence.

        Quiet is about what Android is handed, not about what the app
        shows once it is open: an inbox that said "Budget update" for
        every row would be useless.
        """
        api.post(SYNC, {"today": TODAY}, format="json")
        notices = api.get(INBOX).json()["results"]

        assert notices
        for notice in notices:
            assert notice["title"]
            assert notice["quiet_title"]
            assert notice["title"] != notice["quiet_title"]
            # The figure-free one has no figure in it.
            assert not any(ch.isdigit() for ch in notice["quiet_body"])

    def test_a_user_can_still_permit_the_detail(self, api):
        prefer(api, quiet_content=False)

        assert api.get(PREFERENCES).json()["quiet_content"] is False

    def test_an_upgraded_database_is_made_private(self, tmp_path):
        """A stored 0 was the old default, not a choice. It is flipped.

        See `db._to_v8`: this overrides somebody who turned it off
        deliberately, which is the lesser harm of the two directions.

        Now also a test of the **whole chain**. v8 flips the bit in the
        original one-row `notification_prefs`; v10 copies that table into
        the per-account `notification_settings` (decision D40). So the
        privacy default has to survive being set by one migration and moved
        by another, two versions later, and still be what the account reads.
        """
        from lifepilot import db

        path = tmp_path / "upgraded.db"
        conn = db.connect(path)
        # Written straight into the legacy table, which is what a database
        # at v7 actually had: `write_preferences` now writes the v10 table,
        # so going through it would skip the half this test is about.
        conn.execute(
            """INSERT INTO notification_prefs
                   (id, budget_alerts, quiet_content, reminder_minute,
                    reminder_days, enabled, updated_at)
               VALUES (1, 1, 0, 1200, '', 1, '')
               ON CONFLICT(id) DO UPDATE SET quiet_content = 0"""
        )
        conn.execute("DELETE FROM notification_settings")
        # Back to the version before the default changed.
        conn.dialect.set_schema_version(conn, 7)
        conn.commit()
        conn.close()

        again = db.connect(path)
        try:
            # Whatever the current version is, not the version this test was
            # written at: the assertion is that the rewind was undone, which
            # a hardcoded 8 stops saying the moment a v9 exists.
            assert again.dialect.schema_version(again) == db.SCHEMA_VERSION

            stored = db.read_preferences(again, owner_id=db.LOCAL_OWNER)
            assert stored is not None, "v10 should have carried the row across"
            assert stored["quiet_content"] is True
        finally:
            again.close()


class TestWhatTheMilestoneSays:
    """Keyed on the quarter, worded with the balance.

    They were the same number until Phase 22's end-to-end run put the
    two side by side: the goals screen said 60% and the notice one tap
    away said "50% there". Both were true about different things, and
    only one of them was what the reader could check.
    """

    @staticmethod
    def goal_at(ledger, saved, target=1_000_000):
        goal = db.add_savings_goal(ledger, name="Pikipiki", target=target, currency="TZS",
                                   owner_id=OWNER)
        db.add_goal_movement(ledger,
            goal_id=goal,
            kind="contribution",
            amount=saved,
            currency="TZS",
            date="2026-11-05", owner_id=OWNER)
        return goal

    def milestone(self, api):
        return next(
            (
                row
                for row in synced(api)["new"]
                if row["kind"] == "savings_milestone"
            ),
            None,
        )

    def test_it_says_where_the_goal_is(self, api, ledger):
        self.goal_at(ledger, 600_000)

        notice = self.milestone(api)

        assert notice is not None
        assert "60%" in notice["title"]
        assert notice["params"]["percent"] == 60

    def test_a_goal_exactly_on_a_quarter_says_the_quarter(self, api, ledger):
        self.goal_at(ledger, 250_000)

        notice = self.milestone(api)

        assert "25%" in notice["title"]

    def test_an_all_but_finished_goal_never_says_it_is_finished(
        self, api, ledger
    ):
        """999,999 of 1,000,000 rounds to 100, and is not complete.

        This is the edge the change introduced: wording with the balance
        means the balance's rounding is now the app's problem. A goal
        one shilling short that announces itself complete is the kind of
        claim this project exists not to make.
        """
        self.goal_at(ledger, 999_999)

        notice = self.milestone(api)

        assert "99%" in notice["title"]
        assert notice["params"]["percent"] == 99
        assert "100%" not in notice["title"]
        assert "complete" not in notice["title"].lower()

    def test_and_a_finished_one_says_so_without_a_figure(self, api, ledger):
        self.goal_at(ledger, 1_000_000)

        notice = self.milestone(api)

        assert "complete" in notice["title"].lower()
        # Past the target is still complete, not "120% there".
        assert "%" not in notice["title"]

    def test_saving_past_the_target_is_still_just_complete(self, api, ledger):
        self.goal_at(ledger, 1_200_000)

        notice = self.milestone(api)

        assert "complete" in notice["title"].lower()
        assert "120" not in notice["title"]


# --- the wallet and the notepad, through the same endpoint ----------------


class TestTheSyncSweepsTwoMoreThings:
    """Phase 2 Stage 8. A document running out, and a reminder on a note.

    They come through `sync` rather than through an endpoint of their own
    because this is the only thing that reliably runs: the scheduled job
    added in the same stage is an option an installation may never add,
    and a notice that only a cron line can produce is a feature that
    silently does not exist on most installations.

    The sweep itself is `tests/test_sweeps.py`. What is checked here is
    that the endpoint reaches it, scopes it, and returns it in the shape
    the app already handles.
    """

    @staticmethod
    def account(api, email="amina.hassan@gmail.com"):
        """The owner's row, which exists once a request has been made."""
        from django.contrib.auth import get_user_model

        api.get(INBOX)
        return get_user_model().objects.get(email=email)

    @staticmethod
    def document(owner, *, expires_in, title="Passport"):
        from datetime import timedelta

        from wallet.models import Document

        return Document.objects.create_for(
            owner,
            kind="passport",
            title=title,
            expires_on=date(2026, 11, 29) + timedelta(days=expires_in),
            remind_days_before=30,
        )

    @staticmethod
    def note(owner, *, hours_ago, title="Call the clinic"):
        from datetime import timedelta

        from django.utils import timezone

        from notes.models import Note

        return Note.objects.create_for(
            owner,
            title=title,
            body="Ask about the results.",
            remind_at=timezone.now() - timedelta(hours=hours_ago),
        )

    def test_an_expiring_document_arrives_as_a_notice(self, api, ledger):
        owner = self.account(api)
        document = self.document(owner, expires_in=9)

        [notice] = [
            row for row in synced(api)["new"] if row["kind"] == "document_expiry"
        ]

        assert notice["target"] == "documents"
        assert notice["target_id"] == str(document.pk)
        assert notice["params"]["days"] == 9
        assert notice["params"]["kind"] == "passport"

    def test_a_due_note_reminder_arrives_as_a_notice(self, api, ledger):
        owner = self.account(api)
        note = self.note(owner, hours_ago=2)

        [notice] = [
            row for row in synced(api)["new"] if row["kind"] == "note_reminder"
        ]

        assert notice["target"] == "notes"
        assert notice["target_id"] == str(note.pk)

    def test_the_second_sync_returns_neither_again(self, api, ledger):
        owner = self.account(api)
        self.document(owner, expires_in=9)
        self.note(owner, hours_ago=2)

        first = synced(api)["new"]
        again = synced(api)["new"]

        assert len(first) >= 2
        assert again == []

    def test_both_land_in_the_inbox_beside_everything_else(self, api, ledger):
        owner = self.account(api)
        self.document(owner, expires_in=9)
        self.note(owner, hours_ago=2)

        synced(api)

        kinds = {row["kind"] for row in inbox(api)["results"]}
        assert {"document_expiry", "note_reminder"} <= kinds

    def test_a_switched_off_channel_writes_neither(self, api, ledger):
        owner = self.account(api)
        self.document(owner, expires_in=9)
        self.note(owner, hours_ago=2)

        prefer(api, channels={"document_expiry": False, "note_reminders": False})

        assert synced(api)["new"] == []

    def test_both_channels_are_on_before_anybody_chooses(self, api):
        """Which is what makes the feature exist for somebody who never
        opens the settings screen."""
        preferences = api.get(PREFERENCES).json()

        assert preferences["channels"]["document_expiry"] is True
        assert preferences["channels"]["note_reminders"] is True

    def test_a_document_title_does_not_reach_the_log(self, api, ledger, caplog):
        import logging

        owner = self.account(api)
        self.document(owner, expires_in=9, title="Amina's passport")
        self.note(owner, hours_ago=2, title="Call the clinic back")

        with caplog.at_level(logging.DEBUG):
            synced(api)

        assert "Amina" not in caplog.text
        assert "clinic" not in caplog.text

    def test_a_stranger_never_sees_the_owner_s_expiry(self, api, ledger):
        """The endpoint sweeps `request.user`, and nothing else.

        Worth asserting here rather than only in `test_sweeps.py` because
        this is the one place the owner comes from a *token* rather than
        from a test's own argument.
        """
        from django.contrib.auth import get_user_model

        owner = self.account(api)
        self.document(owner, expires_in=9)

        api.credentials(HTTP_AUTHORIZATION="Bearer stranger-token")
        response = sync(api)

        # The stranger is refused the door entirely (D50), so there is no
        # sweep to scope — and no notice either way.
        assert response.status_code in (401, 403)
        assert not get_user_model().objects.filter(
            email="someone.else@gmail.com"
        ).exists()


# --- the app's side of the same rules -------------------------------------


class TestTheAppAgreesWithTheServer:
    """A test that reads the Dart, the way the wallet's does.

    The convention from `tests/test_api_documents.py`: a rule the app
    reproduces is held to the server's copy by a test that reads both
    sides. Three closed lists live on both sides of this feature — the
    kinds, the channels and the templates — and a disagreement in any of
    them is invisible until somebody has something to be told.

    The app side is a *superset* in each case, not an equal: it has to
    carry a build newer than its server, and an unknown name has a
    documented fallback either way. What must never happen is the other
    direction — a server kind the app has never heard of, which lands in
    the inbox as the wrong icon, the wrong screen, or a sentence with a
    hole in it.
    """

    MOBILE = Path(__file__).resolve().parent.parent / "mobile/lib"

    def dart(self, path: str) -> str:
        return (self.MOBILE / path).read_text(encoding="utf-8")

    def test_the_app_knows_every_kind_the_server_sends(self):
        source = self.dart("features/notifications/domain/app_notification.dart")

        known = set(re.findall(r"'([a-z_]+)' => NoticeKind\.", source))

        assert set(notifications.KINDS) <= known, (
            set(notifications.KINDS) - known
        )

    def test_the_app_knows_every_channel_the_server_stores(self):
        source = self.dart(
            "features/notifications/domain/notification_settings.dart"
        )

        # `[,;]` because the last member of a Dart enum ends the list.
        known = set(re.findall(r"\w+\('([a-z_]+)'\)[,;]", source))

        assert set(notifications.ALL_CHANNELS) <= known, (
            set(notifications.ALL_CHANNELS) - known
        )

    def test_the_app_words_every_template_the_server_writes(self):
        """A template with no case falls back to the server's English.

        Which is right for a *newer* server and wrong for this one: it
        would mean a notice this build can word arriving in one language
        regardless of who is reading it.
        """
        source = self.dart("features/notifications/domain/notice_wording.dart")

        worded = set(re.findall(r"'([a-z_]+)' (?:\|\||=>)", source))

        assert set(notifications.TEMPLATES) <= worded, (
            set(notifications.TEMPLATES) - worded
        )

    def test_the_app_can_open_every_target_the_server_names(self):
        source = self.dart("features/notifications/domain/notice_destination.dart")

        known = set(re.findall(r"'([a-z]+)' =>", source))

        assert set(notifications.TARGETS.values()) <= known, (
            set(notifications.TARGETS.values()) - known
        )

    def test_the_two_sides_start_with_the_same_switches_on(self):
        """The default is a product decision and there are two copies of it.

        The server's is what a fresh account gets; the app's is what the
        settings screen shows before the first fetch answers. They
        disagreeing means a switch that appears to flip itself.
        """
        source = self.dart(
            "features/notifications/domain/notification_settings.dart"
        )
        block = re.search(r"initial = NotificationSettings\((.*?)\n  \);", source, re.S)
        assert block, "NotificationSettings.initial is no longer declared"

        app = {
            name: value == "true"
            for name, value in re.findall(
                r"NoticeChannel\.(\w+): (true|false),", block.group(1)
            )
        }

        # The Dart names are camelCase and the server's are snake_case, so
        # they are matched through `NoticeChannel`'s own declared key.
        keys = dict(re.findall(r"(\w+)\('([a-z_]+)'\)[,;]", source))
        by_channel = {keys[name]: on for name, on in app.items() if name in keys}

        assert by_channel == dict(notifications.DEFAULT_CHANNELS)

    def test_the_mock_inbox_only_plays_notices_this_server_can_write(self):
        """The other direction, and the one a mock gets wrong.

        Phase 2 Stage 28 gave the inbox its second repository (risk R48),
        seeded with one notice for every sentence the app can write. The
        tests above check the app can *read* everything the server sends;
        this checks the mock does not invent something the server never
        does — a seeded template nobody writes would be a screen reviewed
        against behaviour that cannot ship, which is the whole reason the
        wallet's and the notepad's mocks are read by this suite too.

        The app's own `test/notifications/inbox_test.dart` holds the
        other half: a template the app words and the mock never shows.
        """
        source = self.dart(
            "features/notifications/data/mock_notification_repository.dart"
        )

        templates = set(re.findall(r"template: '([a-z_]+)'", source))
        assert templates, "the seeded notices no longer declare templates"
        assert templates <= set(notifications.TEMPLATES), (
            templates - set(notifications.TEMPLATES)
        )

        kinds = set(re.findall(r"kind: NoticeKind\.(\w+)", source))
        camel = {
            "".join(
                part if index == 0 else part.title()
                for index, part in enumerate(name.split("_"))
            )
            for name in notifications.KINDS
        }
        assert kinds <= camel, kinds - camel

        targets = set(re.findall(r"target: '([a-z]+)'", source))
        assert targets <= set(notifications.TARGETS.values()), (
            targets - set(notifications.TARGETS.values())
        )
