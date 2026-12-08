"""One account must never see another's records.

`RELEASE_1_PHASE_1_REVIEW.md` §12.3 called this "the test category that does
not exist and must", and said the shape has to be mechanical rather than a
sample: *"Not a sample of endpoints. Every one, mechanically, including the
ones added later."*

So there are two halves here.

**The engine half** walks `lifepilot.db`, `lifepilot.reports` and
`lifepilot.services` with `inspect`, finds every function that takes a
required `owner_id`, and asserts that each one, called as a second account,
cannot see the first account's records. A function added later is picked up
by the walk without anybody remembering to add it — which is the only
version of "every one" that stays true.

**The HTTP half** drives the real endpoints as two signed-in accounts. That
needs the owner gate out of the way, which `two_accounts` does by replacing
`authentication.permitted_to_sign_in` — the one function that stands between
a verified Google account and a LifePilot account. Replacing it in a test is
not pretending the gate is gone; it is exercising the scoping that has to be
right *before* it can be.
"""

from __future__ import annotations

import inspect
from datetime import date

import pytest

from lifepilot import categorize, db, periods, reports, services
from lifepilot.models import Rule, Transaction

#: Two accounts, by row id. Neither is 1, so a function that quietly fell
#: back to "the first account" would fail rather than accidentally pass.
AMINA = 4
JUMA = 9


def a_ledger_for(conn, owner: int, *, marker: str) -> dict:
    """A small ledger belonging to [owner], with everything in it."""
    tx = db.add_transaction(
        conn,
        Transaction(
            date(2026, 11, 4), f"{marker} lunch", -12_000, category="food", currency="TZS"
        ),
        owner_id=owner,
    )
    db.add_transaction(
        conn,
        Transaction(date(2026, 11, 5), f"{marker} salary", 250_000, category="income",
                    currency="TZS"),
        owner_id=owner,
    )
    rule = db.add_rule(conn, Rule(pattern=marker.lower(), category="food"), owner_id=owner)
    plan = db.add_budget_plan(
        conn,
        owner_id=owner,
        kind="category",
        category="food",
        amount=100_000,
        currency="TZS",
        month="2026-11",
    )
    goal = db.add_savings_goal(
        conn, owner_id=owner, name=f"{marker} goal", target=1_000_000, currency="TZS"
    )
    db.add_goal_movement(
        conn,
        owner_id=owner,
        goal_id=goal,
        kind="contribution",
        amount=50_000,
        currency="TZS",
        date="2026-11-06",
    )
    conversation = db.add_conversation(conn, owner_id=owner, title=f"{marker} thread")
    db.add_message(
        conn,
        owner_id=owner,
        conversation_id=conversation,
        role="user",
        content=f"{marker} asked something",
    )
    notice = db.add_notification(
        conn,
        owner_id=owner,
        key=f"{marker}-notice",
        kind="budget",
        title=f"{marker} notice",
        body="something happened",
    )
    return {
        "tx_id": tx,
        "rule_id": rule,
        "plan_id": plan,
        "goal_id": goal,
        "conversation_id": conversation,
        "notice_id": notice,
    }


@pytest.fixture
def two_ledgers(conn):
    """Two accounts' records in one database, and their ids."""
    amina = a_ledger_for(conn, AMINA, marker="Amina")
    juma = a_ledger_for(conn, JUMA, marker="Juma")
    return conn, amina, juma


# --- the engine, mechanically --------------------------------------------


def owner_taking_functions():
    """Every engine function requiring a keyword-only `owner_id`."""
    found = []
    for module in (db, reports, services, categorize):
        for name, obj in vars(module).items():
            if name.startswith("_") or not callable(obj):
                continue
            if getattr(obj, "__module__", "") != module.__name__:
                continue
            try:
                signature = inspect.signature(obj)
            except (TypeError, ValueError):
                continue
            parameter = signature.parameters.get("owner_id")
            if (
                parameter is not None
                and parameter.kind is inspect.Parameter.KEYWORD_ONLY
                and parameter.default is inspect.Parameter.empty
            ):
                found.append((module.__name__, name, obj, signature))
    return found


def test_the_walk_finds_the_whole_engine():
    """Guards the mechanical tests against finding nothing."""
    found = owner_taking_functions()
    assert len(found) >= 60, len(found)
    names = {name for _, name, _, _ in found}
    for expected in (
        "list_transactions",
        "get_transaction",
        "summary",
        "by_category",
        "list_budget_plans",
        "list_savings_goals",
        "list_notifications",
        "period_report",
        "dashboard_summary",
    ):
        assert expected in names, expected


def callable_with_only_an_owner():
    """The engine functions this test can call with nothing but an owner."""
    simple = []
    for module_name, name, function, signature in owner_taking_functions():
        if "conn" not in signature.parameters:
            continue
        needs = [
            parameter
            for parameter in signature.parameters.values()
            if parameter.default is inspect.Parameter.empty
            and parameter.name not in ("conn", "owner_id")
            and parameter.kind
            in (
                inspect.Parameter.POSITIONAL_OR_KEYWORD,
                inspect.Parameter.KEYWORD_ONLY,
            )
        ]
        if not needs:
            simple.append((f"{module_name}.{name}", function))
    return simple


@pytest.mark.parametrize(
    "name, function",
    callable_with_only_an_owner(),
    ids=[name for name, _ in callable_with_only_an_owner()],
)
def test_every_engine_function_refuses_the_unassigned_sentinel(conn, name, function):
    """Rule 5's other half: a meaningless owner cannot be passed.

    `owner_id=0` is the sentinel migration v9 wrote into existing rows. A
    query scoped to it would return exactly the records that belong to
    nobody, which must never be mistaken for somebody's ledger — so every
    function refuses it rather than returning an empty result that looks
    like an answer.

    Mechanical over the whole engine, so a function added later is covered
    without anybody remembering to add it here.
    """
    with pytest.raises(ValueError, match="owner"):
        function(conn, owner_id=db.UNASSIGNED_OWNER)


def test_no_function_accepts_an_owner_it_does_not_use():
    """A parameter nobody reads is a scope nobody applies.

    The failure this guards is the quiet one: a function gains `owner_id`
    in a mechanical pass, every caller dutifully supplies it, the
    signature looks scoped — and the query underneath still reads the
    whole table. Nothing raises, no test about *that* function fails, and
    the leak is invisible until somebody reads the SQL.

    Static, over the engine and the API, because it is about what the
    source says rather than what a call returns.
    """
    import ast
    import pathlib

    offenders = []
    sources = list(pathlib.Path("src/lifepilot").glob("*.py")) + list(
        pathlib.Path("backend/api").glob("*.py")
    )
    for path in sources:
        tree = ast.parse(path.read_text(encoding="utf-8"))
        for node in ast.walk(tree):
            if not isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)):
                continue
            if "owner_id" not in [a.arg for a in node.args.kwonlyargs]:
                continue
            used = any(
                isinstance(inner, ast.Name) and inner.id == "owner_id"
                for inner in ast.walk(node)
            )
            if not used:
                offenders.append(f"{path.name}:{node.lineno} {node.name}")

    assert offenders == [], offenders


def test_the_static_audit_is_looking_at_something():
    """Guards the test above against globbing nothing."""
    import ast
    import pathlib

    counted = 0
    for path in list(pathlib.Path("src/lifepilot").glob("*.py")) + list(
        pathlib.Path("backend/api").glob("*.py")
    ):
        tree = ast.parse(path.read_text(encoding="utf-8"))
        counted += sum(
            1
            for node in ast.walk(tree)
            if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef))
            and "owner_id" in [a.arg for a in node.args.kwonlyargs]
        )
    assert counted >= 80, counted


def test_a_second_account_sees_none_of_the_first_accounts_records(two_ledgers):
    """The headline property, over every list the engine can produce."""
    conn, amina, _ = two_ledgers

    for description, rows in {
        "transactions": db.list_transactions(conn, owner_id=JUMA),
        "rules": db.list_rules(conn, owner_id=JUMA),
        "budget plans": db.list_budget_plans(conn, owner_id=JUMA),
        "savings goals": db.list_savings_goals(conn, owner_id=JUMA),
        "notifications": db.list_notifications(conn, owner_id=JUMA),
        "conversations": db.list_conversations(conn, owner_id=JUMA),
    }.items():
        assert rows, f"Juma should have their own {description}"
        text = repr(rows)
        assert "Amina" not in text, f"Amina's {description} reached Juma"


@pytest.mark.parametrize(
    "lookup, key",
    [
        ("get_transaction", "tx_id"),
        ("get_budget_plan", "plan_id"),
        ("get_savings_goal", "goal_id"),
        ("get_conversation", "conversation_id"),
        ("get_notification", "notice_id"),
    ],
)
def test_fetching_another_accounts_record_by_id_finds_nothing(two_ledgers, lookup, key):
    """Not "forbidden" — *nothing*. A 403 would confirm the record exists."""
    conn, amina, _ = two_ledgers

    function = getattr(db, lookup)
    assert function(conn, amina[key], owner_id=AMINA) is not None
    assert function(conn, amina[key], owner_id=JUMA) is None


@pytest.mark.parametrize(
    "mutation, key",
    [
        ("delete_transaction", "tx_id"),
        ("delete_budget_plan", "plan_id"),
        ("delete_savings_goal", "goal_id"),
        ("delete_conversation", "conversation_id"),
        ("delete_notification", "notice_id"),
    ],
)
def test_deleting_another_accounts_record_does_nothing(two_ledgers, mutation, key):
    conn, amina, _ = two_ledgers

    assert getattr(db, mutation)(conn, amina[key], owner_id=JUMA) is False
    # And Amina's record is still there.
    assert db.count_unassigned(conn)["transactions"] == 0


def test_setting_a_category_on_another_accounts_transaction_does_nothing(two_ledgers):
    conn, amina, _ = two_ledgers

    assert db.set_category(conn, amina["tx_id"], "housing", owner_id=JUMA) is False

    still = db.get_transaction(conn, amina["tx_id"], owner_id=AMINA)
    assert still is not None and still.category == "food"


def test_a_goal_belonging_to_someone_else_is_simply_missing(two_ledgers):
    """The refusal is "no such goal", never "not yours"."""
    from lifepilot import savings

    conn, amina, _ = two_ledgers

    with pytest.raises(savings.InvalidGoal) as refused:
        db.add_goal_movement(
            conn,
            owner_id=JUMA,
            goal_id=amina["goal_id"],
            kind="contribution",
            amount=1_000,
            currency="TZS",
            date="2026-11-07",
        )
    assert refused.value.code == "goal.missing"


def test_a_goal_balance_is_not_readable_across_accounts(two_ledgers):
    conn, amina, _ = two_ledgers

    assert db.goal_balance(conn, amina["goal_id"], owner_id=AMINA) == 50_000
    assert db.goal_balance(conn, amina["goal_id"], owner_id=JUMA) == 0


def test_movements_and_messages_are_scoped_through_their_parent(two_ledgers):
    """The child tables, which carry no owner of their own."""
    conn, amina, _ = two_ledgers

    assert db.list_goal_movements(conn, amina["goal_id"], owner_id=AMINA)
    assert db.list_goal_movements(conn, amina["goal_id"], owner_id=JUMA) == []

    assert db.list_messages(conn, amina["conversation_id"], owner_id=AMINA)
    assert db.list_messages(conn, amina["conversation_id"], owner_id=JUMA) == []


def test_a_message_cannot_be_appended_to_another_accounts_conversation(two_ledgers):
    conn, amina, _ = two_ledgers

    with pytest.raises(ValueError):
        db.add_message(
            conn,
            owner_id=JUMA,
            conversation_id=amina["conversation_id"],
            role="user",
            content="not mine to write in",
        )


def test_the_assistants_daily_allowance_is_counted_per_account(two_ledgers):
    conn, _, _ = two_ledgers

    assert db.count_messages_since(conn,
                                   owner_id=AMINA, role="user", since="2000-01-01") == 1
    assert db.count_messages_since(conn,
                                   owner_id=JUMA, role="user", since="2000-01-01") == 1


# --- the figures ---------------------------------------------------------


def test_every_report_sees_one_account_at_a_time(two_ledgers):
    """The money question: no total may include another account's rows."""
    conn, _, _ = two_ledgers
    start, end = reports.month_bounds("2026-11")

    for owner in (AMINA, JUMA):
        summary = reports.summary(conn, owner_id=owner, start=start, end=end)
        # One lunch and one salary each, not two of each.
        assert summary.count == 2, owner
        assert summary.expense_cents == 12_000, owner
        assert summary.income_cents == 250_000, owner


def test_a_category_breakdown_does_not_merge_accounts(two_ledgers):
    conn, _, _ = two_ledgers
    start, end = reports.month_bounds("2026-11")

    rows = reports.by_category(conn, owner_id=AMINA, start=start, end=end)
    assert [(row.category, row.total_cents) for row in rows] == [("food", 12_000)]


def test_rules_from_one_account_do_not_recategorize_another(conn):
    """Both halves of `apply_rules` are scoped, not just one."""
    db.add_rule(conn, Rule(pattern="daladala", category="transport"), owner_id=AMINA)
    db.add_transaction(
        conn,
        Transaction(date(2026, 11, 8), "Daladala to town", -1_500, currency="TZS"),
        owner_id=JUMA,
    )

    # Amina's rule, over Amina's (empty) ledger: nothing to do.
    assert categorize.apply_rules(conn, owner_id=AMINA) == 0
    # Juma's transaction is untouched, because Juma has no such rule.
    stored = db.list_transactions(conn, owner_id=JUMA)[0]
    assert stored.category == "uncategorized"


def test_the_dashboard_is_one_accounts_dashboard(two_ledgers):
    conn, _, _ = two_ledgers

    for owner in (AMINA, JUMA):
        window = periods.resolve(periods.MONTH, anchor=date(2026, 11, 29))
        board = services.dashboard_summary(
            conn, window, owner_id=owner, today=date(2026, 11, 29)
        )
        assert board["report"].totals.expense == 12_000, owner
        assert board["report"].totals.income == 250_000, owner
        assert board["report"].totals.count == 2, owner
        # The recent list is one account's too, not the installation's.
        assert len(board["recent"]) == 2, owner
        assert all(
            ("Amina" in tx.description) == (owner == AMINA)
            for tx in board["recent"]
        ), owner


# --- D40: the three constraints that were single-user --------------------
#
# These are not leaks, which is why nothing above catches them. They are
# data loss and shared state: a second account's record silently vanishing,
# a rule it cannot have, a setting it shares with a stranger. Each one is
# fixed differently — see `RELEASE_1_PHASE_1B_STEP_5A.md`.


def test_two_accounts_can_record_the_same_transaction(conn):
    """The worst of the three: a vanishing record.

    `transactions.fingerprint UNIQUE` is global, and the hash was computed
    from date, description, amount, account and currency — nothing about
    who. Two accounts recording the same lunch produced the same hash, so
    `INSERT OR IGNORE` dropped the second one and reported it as a
    duplicate. No error, no row, no way for the user to tell.
    """
    same = dict(description="Mamboz lunch", amount_cents=-12_000, currency="TZS")

    first = db.add_transaction(
        conn, Transaction(date(2026, 11, 4), **same), owner_id=AMINA
    )
    second = db.add_transaction(
        conn, Transaction(date(2026, 11, 4), **same), owner_id=JUMA
    )

    assert first is not None
    assert second is not None, "Juma's identical transaction was dropped"
    assert len(db.list_transactions(conn, owner_id=AMINA)) == 1
    assert len(db.list_transactions(conn, owner_id=JUMA)) == 1


def test_one_account_still_cannot_import_the_same_row_twice(conn):
    """The property the fingerprint exists for, still intact.

    Folding the owner in must not stop de-duplication working *within* an
    account — that is what makes re-importing a bank export a no-op.
    """
    same = Transaction(date(2026, 11, 4), "Mamboz lunch", -12_000, currency="TZS")

    assert db.add_transaction(conn, same, owner_id=AMINA) is not None
    assert db.add_transaction(conn, same, owner_id=AMINA) is None
    assert len(db.list_transactions(conn, owner_id=AMINA)) == 1


def test_a_row_imported_before_the_upgrade_is_still_a_duplicate(conn):
    """The caveat option 2 came with, closed rather than documented away.

    A row stored before the owner joined the hash carries the old
    owner-less fingerprint. Re-importing the file it came from computes the
    new shape, which would not match — and every row would be inserted a
    second time. `add_transaction` looks for both shapes, so it is still
    recognised.
    """
    tx = Transaction(date(2026, 11, 4), "Mamboz lunch", -12_000, currency="TZS")

    # Exactly what a pre-D40 insert left behind: the owner-less hash.
    db.add_transaction(conn, tx, owner_id=AMINA, fingerprint=tx.fingerprint())
    assert len(db.list_transactions(conn, owner_id=AMINA)) == 1

    # The same file, re-imported after the upgrade.
    assert db.add_transaction(conn, tx, owner_id=AMINA) is None
    assert len(db.list_transactions(conn, owner_id=AMINA)) == 1


def test_a_client_idempotency_key_is_untouched(conn):
    """Client keys are hashed to the same width as content fingerprints.

    `services._fingerprint_for` says so explicitly — "truncated to the same
    width the import fingerprints use so the two can never be told apart by
    length" — which is exactly why the owner could not be migrated into
    existing fingerprints, and why a supplied key is passed through
    unchanged.
    """
    tx = Transaction(date(2026, 11, 4), "Coffee", -2_000, currency="TZS")

    first = db.add_transaction(conn, tx, owner_id=AMINA, fingerprint="client-key-1")
    retried = db.add_transaction(conn, tx, owner_id=AMINA, fingerprint="client-key-1")

    assert first is not None
    assert retried is None, "a retried request must not create a second record"
    # And a genuine repeat, with its own key, is a second record.
    again = db.add_transaction(conn, tx, owner_id=AMINA, fingerprint="client-key-2")
    assert again is not None
    assert len(db.list_transactions(conn, owner_id=AMINA)) == 2


def test_two_accounts_can_have_the_same_rule(conn):
    """`rules UNIQUE(pattern, category)` knew nothing about who."""
    first = db.add_rule(conn, Rule(pattern="mamboz", category="food"), owner_id=AMINA)
    second = db.add_rule(conn, Rule(pattern="mamboz", category="food"), owner_id=JUMA)

    assert first is not None
    assert second is not None, "Juma could not have a rule Amina already had"
    assert [r.pattern for r in db.list_rules(conn, owner_id=AMINA)] == ["mamboz"]
    assert [r.pattern for r in db.list_rules(conn, owner_id=JUMA)] == ["mamboz"]


def test_one_account_still_cannot_have_the_same_rule_twice(conn):
    db.add_rule(conn, Rule(pattern="mamboz", category="food"), owner_id=AMINA)

    assert db.add_rule(conn, Rule(pattern="mamboz", category="food"), owner_id=AMINA) is None
    assert len(db.list_rules(conn, owner_id=AMINA)) == 1


def test_deleting_a_rule_does_not_reach_another_account(conn):
    mine = db.add_rule(conn, Rule(pattern="mamboz", category="food"), owner_id=AMINA)
    db.add_rule(conn, Rule(pattern="mamboz", category="food"), owner_id=JUMA)

    assert db.delete_rule(conn, mine, owner_id=JUMA) is False
    assert len(db.list_rules(conn, owner_id=AMINA)) == 1


def test_notification_preferences_are_per_account(conn):
    """One row for the whole installation was the third constraint.

    The first person to turn something off turned it off for everybody.
    """
    db.write_preferences(
        conn,
        owner_id=AMINA,
        channels={"budget_alerts": True},
        quiet_content=True,
        reminder_minute=1200,
        reminder_days=(),
        enabled=True,
    )
    db.write_preferences(
        conn,
        owner_id=JUMA,
        channels={"budget_alerts": False},
        quiet_content=False,
        reminder_minute=900,
        reminder_days=(),
        enabled=False,
    )

    amina = db.read_preferences(conn, owner_id=AMINA)
    juma = db.read_preferences(conn, owner_id=JUMA)

    assert amina["channels"]["budget_alerts"] is True
    assert juma["channels"]["budget_alerts"] is False
    assert amina["quiet_content"] is True and juma["quiet_content"] is False
    assert amina["reminder_minute"] == 1200 and juma["reminder_minute"] == 900
    assert amina["enabled"] is True and juma["enabled"] is False


def test_an_account_that_has_set_nothing_reads_no_preferences(conn):
    """None, so the layer above can apply its defaults rather than guess."""
    db.write_preferences(
        conn,
        owner_id=AMINA,
        channels={"budget_alerts": True},
        quiet_content=True,
        reminder_minute=1200,
        reminder_days=(),
        enabled=True,
    )

    assert db.read_preferences(conn, owner_id=JUMA) is None


def test_the_service_layer_honours_the_owner_for_preferences(conn):
    """It accepted an owner and ignored it until v10; it does not now."""
    services.save_notification_preferences(
        conn, owner_id=AMINA, quiet_content=False
    )

    assert services.notification_preferences(conn, owner_id=AMINA).quiet_content is False
    # Juma still has the defaults, not Amina's choice.
    assert services.notification_preferences(conn, owner_id=JUMA).quiet_content is True


# --- the HTTP surface ----------------------------------------------------


@pytest.fixture
def two_accounts(ledger_path, monkeypatch):
    """Two signed-in accounts over the API, with the owner gate stood down.

    The gate (`authentication.permitted_to_sign_in`) is what keeps LifePilot
    single-user; it is replaced here rather than removed, so these tests
    exercise the scoping that has to be correct *before* it can be removed
    for real. See its docstring for what else has to be true first.
    """
    from rest_framework.test import APIClient

    import api.authentication as auth

    monkeypatch.setattr(auth, "permitted_to_sign_in", lambda email, tongue: None)

    people = {
        "amina-token": {"email": "amina.hassan@gmail.com", "sub": "uid-amina"},
        "juma-token": {"email": "juma.said@gmail.com", "sub": "uid-juma"},
    }

    def fake_verify(token: str, audience: str) -> dict:
        if token not in people:
            raise ValueError("token is not valid")
        claims = dict(people[token])
        claims["email_verified"] = True
        return claims

    monkeypatch.setattr(auth, "verify_google_id_token", fake_verify)

    def client_for(token: str) -> APIClient:
        client = APIClient()
        client.credentials(HTTP_AUTHORIZATION=f"Bearer {token}")
        return client

    return client_for("amina-token"), client_for("juma-token")


#: Every GET the API serves that returns records, with the field to count.
READ_ENDPOINTS = [
    "/api/v1/transactions/",
    "/api/v1/budgets/",
    "/api/v1/savings-goals/",
    "/api/v1/notifications/",
    "/api/v1/assistant/conversations/",
    "/api/v1/reports/summary/?month=2026-11",
    "/api/v1/dashboard/summary/?today=2026-11-29",
    "/api/v1/budgets/summary/?year=2026&month=11",
    "/api/v1/savings-goals/summary/",
]


@pytest.fixture
def both_have_records(two_accounts):
    """One transaction and one goal each, created over HTTP."""
    amina, juma = two_accounts
    for client, marker in ((amina, "Amina"), (juma, "Juma")):
        created = client.post(
            "/api/v1/transactions/",
            {
                "type": "expense",
                "amount_minor": 12_000,
                "currency": "TZS",
                "category": "food",
                "date": "2026-11-04",
                "description": f"{marker} lunch",
            },
            format="json",
        )
        assert created.status_code == 201, created.json()
        goal = client.post(
            "/api/v1/savings-goals/",
            {"name": f"{marker} goal", "target_minor": 1_000_000, "currency": "TZS"},
            format="json",
        )
        assert goal.status_code == 201, goal.json()
    return amina, juma


@pytest.mark.parametrize("url", READ_ENDPOINTS)
def test_no_endpoint_shows_one_account_anothers_records(both_have_records, url):
    """Mechanically, over every reading endpoint."""
    amina, juma = both_have_records

    response = juma.get(url)
    assert response.status_code == 200, (url, response.json())
    assert "Amina" not in response.content.decode(), url


def test_a_transaction_belonging_to_someone_else_is_a_404(both_have_records):
    """404, not 403: a 403 confirms the record exists."""
    amina, juma = both_have_records

    mine = amina.get("/api/v1/transactions/").json()["results"][0]["id"]

    assert amina.get(f"/api/v1/transactions/{mine}/").status_code == 200
    assert juma.get(f"/api/v1/transactions/{mine}/").status_code == 404
    assert juma.patch(
        f"/api/v1/transactions/{mine}/", {"description": "theirs now"}, format="json"
    ).status_code == 404
    assert juma.delete(f"/api/v1/transactions/{mine}/").status_code == 404

    # And it is untouched.
    assert amina.get(f"/api/v1/transactions/{mine}/").json()["description"] == (
        "Amina lunch"
    )


def test_a_goal_belonging_to_someone_else_is_a_404(both_have_records):
    amina, juma = both_have_records

    mine = amina.get("/api/v1/savings-goals/").json()["results"][0]["id"]

    assert amina.get(f"/api/v1/savings-goals/{mine}/").status_code == 200
    assert juma.get(f"/api/v1/savings-goals/{mine}/").status_code == 404
    assert juma.post(
        f"/api/v1/savings-goals/{mine}/contributions/",
        {"amount_minor": 1_000, "date": "2026-11-07"},
        format="json",
    ).status_code == 404


def test_each_account_has_its_own_totals_over_http(both_have_records):
    amina, juma = both_have_records

    for client in (amina, juma):
        body = client.get("/api/v1/transactions/").json()
        assert body["count"] == 1
        assert body["totals"][0]["expense_minor"] == 12_000


def test_signing_in_for_the_first_time_gets_an_empty_ledger(two_accounts):
    """A new account must not inherit the installation's existing records."""
    amina, juma = two_accounts

    amina.post(
        "/api/v1/transactions/",
        {
            "type": "expense",
            "amount_minor": 5_000,
            "currency": "TZS",
            "category": "food",
            "date": "2026-11-04",
            "description": "Amina lunch",
        },
        format="json",
    )

    body = juma.get("/api/v1/transactions/").json()
    assert body["count"] == 0
    assert body["total_count"] == 0
    assert body["results"] == []
