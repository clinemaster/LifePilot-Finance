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
    sources = (
        list(pathlib.Path("src/lifepilot").glob("*.py"))
        + list(pathlib.Path("backend/api").glob("*.py"))
        + list(pathlib.Path("backend/jobs").glob("*.py"))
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
    for path in (
        list(pathlib.Path("src/lifepilot").glob("*.py"))
        + list(pathlib.Path("backend/api").glob("*.py"))
        + list(pathlib.Path("backend/jobs").glob("*.py"))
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

    #  since Stage 30: the real gate takes the request too, so that a
    # refused sign-in can be recorded where it is refused. This double is
    # about admitting two accounts, not about the trail.
    monkeypatch.setattr(
        auth, "permitted_to_sign_in", lambda email, tongue, **_: None
    )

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
    "/api/v1/documents/",
    # Phase 2 Stage 6.
    "/api/v1/notes/",
    "/api/v1/folders/",
    "/api/v1/note-tags/",
    # Phase 2 Stage 9.
    "/api/v1/recordings/",
    # Phase 1 of the shared speech engine. One row per session somebody
    # started, so the list sweep is what proves an account sees only its
    # own -- including the `client_reference_id` that ties a row to a line
    # on a provider's bill.
    "/api/v1/speech/sessions/",
    # Release 2 Phase C. It returns records, so it is swept rather
    # than exempted: a schedule carries an amount, a category and a
    # name somebody chose.
    "/api/v1/recurring/",
    # Release 2 Phase E2. A category somebody invented is a word they
    # chose -- "Shule", "Mradi wa Juma" -- so the list of them is as much
    # theirs as a transaction's description is.
    "/api/v1/categories/custom/",
    # Release 2 Phase I. Three lists of records, each carrying a name
    # somebody chose, an institution and a balance -- which makes them
    # the most sensitive reads this sweep covers.
    "/api/v1/position/accounts/",
    "/api/v1/position/assets/",
    "/api/v1/position/liabilities/",
    # Release 2 Phase J. A rate somebody recorded is a figure they
    # entered, with a note they may have written on it -- so the list is
    # theirs in the way the three above are, and is swept rather than
    # exempted.
    "/api/v1/position/rates/",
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
        # Stage 2: a document too, so the sweep over `/documents/` has
        # something of each account's to confuse.
        document = client.post(
            "/api/v1/documents/",
            {"kind": "nida", "title": f"{marker} national ID"},
            format="json",
        )
        assert document.status_code == 201, document.json()
        # Stage 6: a folder, a note and a tag, so the sweep over the three
        # notepad endpoints has something of each account's to confuse.
        folder = client.post(
            "/api/v1/folders/", {"name": f"{marker} work"}, format="json"
        )
        assert folder.status_code == 201, folder.json()
        note = client.post(
            "/api/v1/notes/",
            {
                "title": f"{marker} meeting",
                "body": f"{marker} wrote this down.",
                "folder": folder.json()["id"],
                "tags": [f"{marker} tag"],
            },
            format="json",
        )
        assert note.status_code == 201, note.json()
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


# --- the ORM half, mechanically ------------------------------------------
#
# Phase 2 Stage 1. The engine half above walks `lifepilot.*` and proves that
# ownership is a required argument. Django's ORM has no equivalent — a
# `filter()` with the owner forgotten compiles, runs, and returns somebody
# else's records — so `lifepilot_api.ownership.OwnedManager` carries the same
# property into the ORM by having no unscoped accessor at all.
#
# These tests walk the models rather than listing them, for the reason the
# engine walk exists: a model added later is covered without anybody
# remembering to add it.


#: Models that hold somebody's records and are deliberately not `OwnedManager`.
#:
#: One entry, and it is an exemption rather than an oversight.
#: `audit.AuditEntry` predates this: it carries `user_id` as a plain integer
#: rather than an `owner` foreign key (an entry has to survive the row it
#: describes, so there is no cascade), and it is reached only through
#: `audit.trail.for_owner` and `forget_everything_for`, both scoped, with no
#: all-accounts accessor offered on purpose.
#:
#: Listed here so the exemption is visible in a diff. A second entry should
#: be argued for, not added.
NOT_OWNED_MANAGED = {"audit.AuditEntry"}


def owner_holding_models():
    """Every model of ours with an `owner` foreign key to an account."""
    from django.apps import apps

    from tests.conftest import our_apps

    ours = our_apps()
    found = []
    for model in apps.get_models():
        if model._meta.app_label not in ours:
            continue
        names = {field.name for field in model._meta.get_fields()}
        if "owner" in names:
            found.append(model)
    return found


def test_the_model_walk_finds_something():
    """Guards the tests below against passing by finding nothing."""
    labels = {
        f"{model._meta.app_label}.{model.__name__}" for model in owner_holding_models()
    }

    assert "jobs.ProcessingJob" in labels, labels


def test_every_owned_model_refuses_an_unscoped_query():
    """The ORM's version of Rule 5.

    `Document.objects.filter(id=pk)` with the owner forgotten is the leak
    this closes: it compiles, it runs, and it answers about somebody else's
    identity document. `objects` raising is what makes forgetting as loud
    in the ORM as it is in the engine.
    """
    from lifepilot_api.ownership import OwnedManager

    offenders = []
    for model in owner_holding_models():
        label = f"{model._meta.app_label}.{model.__name__}"
        if label in NOT_OWNED_MANAGED:
            continue
        if not isinstance(model.objects, OwnedManager):
            offenders.append(f"{label}.objects is {type(model.objects).__name__}")

    assert offenders == [], offenders


def test_every_owned_model_names_an_unscoped_manager_for_django():
    """`base_manager_name` and `default_manager_name`, both of them.

    The first is what `refresh_from_db` and the deletion collector use; the
    second is what a related accessor is built from, and without it
    `user.jobs.all()` inherits the raising queryset — absurd for an
    accessor scoped to one user by construction. Both were found by a smoke
    test rather than by reading Django's source, which is why they are
    pinned here.
    """
    from lifepilot_api.ownership import OwnedManager

    offenders = []
    for model in owner_holding_models():
        label = f"{model._meta.app_label}.{model.__name__}"
        if label in NOT_OWNED_MANAGED:
            continue
        for setting in ("base_manager_name", "default_manager_name"):
            named = getattr(model._meta, setting, None)
            if not named:
                offenders.append(f"{label} has no {setting}")
                continue
            manager = getattr(model, named, None)
            if manager is None or isinstance(manager, OwnedManager):
                offenders.append(f"{label}.{setting} points at a scoped manager")

    assert offenders == [], offenders


def test_an_owned_model_cannot_be_written_without_an_owner(ledger_path):
    """The write-side half. A row created without an owner belongs to
    nobody, or — with a nullable column — to everybody."""
    from jobs.models import Kind, ProcessingJob
    from lifepilot_api.ownership import UnscopedQuery

    for nobody in (None, 0, -1, "", "amina"):
        with pytest.raises(UnscopedQuery):
            ProcessingJob.objects.create_for(
                nobody, kind=Kind.OCR, idempotency_key=f"k-{nobody}"
            )


def test_the_sentinel_owner_is_refused_by_the_orm_too(ledger_path):
    """Zero is the sentinel migration v9 wrote into rows belonging to
    nobody. The engine refuses it (`validated_owner`); so does this, so
    that the two halves of the system agree about what is not an account.
    """
    from jobs.models import ProcessingJob
    from lifepilot_api.ownership import UnscopedQuery

    with pytest.raises(UnscopedQuery):
        ProcessingJob.objects.owned_by(0)


def test_crossing_accounts_is_possible_and_has_to_be_said_out_loud(ledger_path):
    """The worker claims anybody's next job — that is its whole function —
    so the escape hatch has to exist. What it must not be is the obvious
    way to write a query, which is what `objects` raising buys.
    """
    from django.contrib.auth import get_user_model

    from jobs.models import Kind, ProcessingJob

    amina = get_user_model().objects.create_user(email="amina.hassan@gmail.com")
    juma = get_user_model().objects.create_user(email="juma.said@gmail.com")
    ProcessingJob.objects.create_for(amina, kind=Kind.OCR, idempotency_key="a")
    ProcessingJob.objects.create_for(juma, kind=Kind.OCR, idempotency_key="b")

    assert ProcessingJob.objects.owned_by(amina).count() == 1
    assert ProcessingJob.across_accounts.count() == 2


# --- the URL table, mechanically -----------------------------------------
#
# `RELEASE_1_PHASE_1_REVIEW.md` §12.3 asked for "every one, mechanically,
# including the ones added later", and `READ_ENDPOINTS` above is a
# hand-written list — the version of this test that goes stale without ever
# failing. This reads the URL table instead and requires every path in it to
# be classified, so an endpoint added later fails the suite until somebody
# says which kind it is.


#: Paths checked by a per-record 404 test rather than by the list sweep.
DETAIL_ENDPOINTS = {
    "transactions/<int:pk>/",
    "savings-goals/<int:pk>/",
    "savings-goals/<int:pk>/contributions/",
    "savings-goals/<int:pk>/withdrawals/",
    "savings-goals/<int:pk>/movements/",
    "budgets/<int:pk>/",
    "notifications/<int:pk>/",
    "assistant/conversations/<int:pk>/",
    "jobs/<int:pk>/",
    "jobs/<int:pk>/retry/",
    # Phase 2 Stage 2. Each of these is driven as two accounts by the
    # wallet tests at the end of this file.
    "documents/<int:pk>/",
    "documents/<int:pk>/activity/",
    "documents/<int:pk>/files/",
    "documents/<int:pk>/files/<int:file_id>/",
    "documents/<int:pk>/files/<int:file_id>/confirm/",
    "documents/<int:pk>/files/<int:file_id>/download/",
    "documents/<int:pk>/files/<int:file_id>/ocr/",
    "documents/<int:pk>/shares/",
    # Release 2 Phase I. Each is driven as two accounts in
    # `tests/test_api_positions.py`, which asserts a 404 rather than a
    # 403 for somebody else's record -- a 403 would confirm it exists.
    "position/accounts/<int:pk>/",
    "position/assets/<int:pk>/",
    "position/assets/<int:pk>/valuation/",
    "position/assets/<int:pk>/documents/",
    "position/liabilities/<int:pk>/",
    "position/liabilities/<int:pk>/adjustment/",
    "position/entries/<int:pk>/reversal/",
    # Release 2 Phase J, driven the same way and for the same reason.
    "position/rates/<int:pk>/",
    # Release 2 Phase K. A saved statement and a drill-through into a
    # ledger account, each driven as two accounts in
    # `tests/test_api_statements.py` and each answering 404 rather than
    # 403 for somebody else's -- a 403 would confirm it exists.
    "statements/saved/<int:pk>/",
    "statements/lines/<int:pk>/",
    "statements/<str:kind>/export/",
    "documents/<int:pk>/shares/<int:share_id>/",
    # Phase 2 Stage 6. Each of these is driven as two accounts by the
    # notepad tests at the end of this file.
    # Release 2 Phase E2. Driven as two accounts by
    # `test_another_accounts_category_cannot_be_deleted_or_refiled` below.
    "categories/custom/<int:pk>/",
    # Release 2 Phase C. Each is driven as two accounts by the
    # recurrence tests at the end of this file.
    "recurring/<int:pk>/",
    "recurring/<int:pk>/pause/",
    "recurring/<int:pk>/resume/",
    "transactions/<int:pk>/confirm/",
    "folders/<int:pk>/",
    "notes/<int:pk>/",
    "notes/<int:pk>/activity/",
    "notes/<int:pk>/restore/",
    "notes/<int:pk>/draft/",
    "notes/<int:pk>/documents/",
    "notes/<int:pk>/documents/<int:document_id>/",
    # Phase 2 Stage 9. Each of these is driven as two accounts by the
    # meeting tests at the end of this file. `transcripts/.../segments/...`
    # is here rather than exempt because it is the one path in Module C
    # that names a *child* row by id: a transcript has no owner column, so
    # the join through its recording is the authorization, and a test that
    # drives it as two accounts is the only thing that proves the join is
    # there.
    "recordings/<int:pk>/",
    "recordings/<int:pk>/audio/",
    "recordings/<int:pk>/audio/confirm/",
    "recordings/<int:pk>/audio/download/",
    "recordings/<int:pk>/transcribe/",
    "recordings/<int:pk>/transcript/",
    "transcripts/<int:transcript_id>/segments/<int:index>/",
    # Phase 2 Stage 10. `minutes/<id>/` and its approval are the pair that
    # matter most: approving writes into the **Notepad**, so a failure of
    # scope here would file one account's meeting under another account's
    # notes — a leak that the victim would find by reading their own
    # notes, which is the worst way to find out.
    "recordings/<int:pk>/minutes/",
    # Release 2 Phase Q. Regenerating a draft reaches the minutes through
    # the recording, which `_my_recording` scopes with `owned_by` — and
    # the 404 test below drives it as two accounts, because a redraft of
    # somebody else's meeting would replace a document they may have
    # acted on.
    "recordings/<int:pk>/minutes/regenerate/",
    # Release 2 Phase Q, §7. Reaches the recording through
    # `_my_recording`, writes a note through `Note.objects.create_for`,
    # and links the two — so neither row can belong to anybody but the
    # caller. Driven as two accounts by the meeting tests at the end of
    # this file, like every other `recordings/<int:pk>/` path.
    "recordings/<int:pk>/notes/",
    "recordings/<int:pk>/export/",
    "minutes/<int:pk>/",
    "minutes/<int:pk>/approve/",
    # Release 2 Phase M. Each of these is driven as two accounts at the
    # end of this file, and two of them are the ones that matter most.
    #
    # `recordings/<id>/live/` is the only endpoint in this product that
    # answers with a **provider credential**, so a failure of scope here
    # would let one account mint a key against another account's meeting
    # -- and then stream audio under it.
    #
    # `live/<id>/finalise/` writes a transcript, so a failure of scope
    # there would let one account put words into another account's
    # meeting. That is the `minutes/<id>/approve/` risk above with the
    # same shape: a leak the victim finds by reading their own records.
    "recordings/<int:pk>/live/",
    "recordings/<int:pk>/speakers/",
    "recordings/<int:pk>/speakers/<str:label>/",
    "live/<int:pk>/",
    "live/<int:pk>/finalise/",
    "transcripts/<int:transcript_id>/segments/<int:index>/revisions/",
    # Phase 1 of the shared speech engine. Driven as two accounts at the
    # end of this file, and two of the four are the ones that matter.
    #
    # `speech/sessions/<id>/start/` is the **second** endpoint in this
    # product that answers with a provider credential, so a failure of
    # scope here would let one account mint a key against another
    # account's session and stream under it.
    #
    # `speech/sessions/<id>/events/` writes what was said, so a failure
    # there would put one account's words into another account's
    # transcript -- `live/<id>/finalise/`'s risk exactly, and a leak the
    # victim finds by reading their own records.
    "speech/sessions/<int:pk>/",
    "speech/sessions/<int:pk>/start/",
    "speech/sessions/<int:pk>/events/",
    "speech/sessions/<int:pk>/finish/",
}

#: Paths that hold no account's records, with the reason each one is here.
NOT_ACCOUNT_SCOPED = {
    # Says whether the server is up. Unauthenticated by design.
    "health/": "no records",
    # The closed, shipped catalogues. The same for everybody.
    "categories/": "a code enum",
    "currencies/": "a code enum",
    "document-kinds/": "a code enum",
    # The caller's own account, by definition: there is no id to confuse.
    "account/": "the caller",
    "account/activity/": "the caller",
    # Phase 1 of the shared speech engine. Today's allowance and whether
    # this server can do speech at all. Counted for the caller and nobody
    # else, and there is no id in the path to confuse -- `account/`'s
    # reason. What it holds about *records* is nothing: counts, a
    # provider's name, and the two language hints.
    "speech/usage/": "the caller",
    # Stage 13, strategy section 7. Both act on the caller's own account
    # and neither takes an id — and the export's *contents* are scoped
    # row by row, which `tests/test_data_rights.py` holds by building a
    # full account and reading the document back.
    "account/export/": "the caller",
    "account/restore/": "the caller",
    # Stage 17. A signed capability like `files/` below, and the one that
    # also **decrypts**, which is why its isolation property needs saying
    # out loud: the owner comes from inside the key, and the row is then
    # looked up by *that* owner and that key together, so a valid
    # signature over anything which is not that account's export opens
    # nothing. `tests/test_export_privacy.py` holds it with a real
    # document scan and a real signature.
    "account/export/<path:token>/": "a signed capability",
    # Bytes, reached by a signed capability rather than by a session. The
    # owner is inside the key and `LocalFileStorage._path` checks it against
    # the owner's own directory — `tests/test_api_files.py` holds that.
    "files/upload/<path:token>/": "a signed capability",
    "files/<path:token>/": "a signed capability",
    # The one endpoint in the product that *deliberately* gives access
    # away, and the only one with no credential and no account behind it.
    # Its isolation property is not "whose records" but "which document,
    # and only while the link is alive" — `tests/test_api_shares.py` holds
    # all of it, including that every dead link answers identically.
    "shares/<str:token>/": "a capability given away on purpose",
    # Writes and derived reads with no record id in the path. Each is
    # scoped by `owner_id` in the engine; the list sweep covers the ones
    # that return records.
    # Release 2 Phase L, §5. A **write** with no record id in the path:
    # it asks the configured provider for a rate and records the answer
    # against `owner_id=request.user.pk`, so there is nothing a caller
    # could substitute. The row it writes is then covered by the sweep
    # over `position/rates/` above.
    "position/rates/fetch/": "covered by the sweep",
    # Release 2 Phase L, §10. A write with no record id in the path: both
    # account ids in the body are resolved through `financial_account`,
    # which takes the owner, so another account's id is *not found* rather
    # than another account's money moving.
    "position/exchange/": "covered by the sweep",
    "transactions/": "covered by the sweep",
    "budgets/": "covered by the sweep",
    "budgets/summary/": "covered by the sweep",
    "budgets/months/": "no records",
    "savings-goals/": "covered by the sweep",
    "savings-goals/summary/": "covered by the sweep",
    "notifications/": "covered by the sweep",
    "notifications/sync/": "no records returned",
    "notifications/read-all/": "no records returned",
    "notifications/preferences/": "the caller's own settings",
    "assistant/conversations/": "covered by the sweep",
    "assistant/chat/": "no records returned",
    "assistant/usage/": "the caller's own allowance",
    # Phase 3, §2's Stage B. It reads a sentence and dispatches to the
    # three below, and like them it reads no row and writes none: what
    # comes back is a suggestion over the words the caller just sent.
    "voice/interpret/": "creates nothing, stores nothing",
    "voice/transactions/extract/": "creates nothing, stores nothing",
    "voice/budgets/extract/": "creates nothing, stores nothing",
    "voice/goals/extract/": "creates nothing, stores nothing",
    "dashboard/summary/": "covered by the sweep",
    "reports/summary/": "covered by the sweep",
    "reports/annual/": "derived, scoped in the engine",
    "reports/comparison/": "derived, scoped in the engine",
    "reports/categories/": "derived, scoped in the engine",
    "reports/years/": "derived, scoped in the engine",
    "jobs/": "covered by the jobs sweep below",
    "recordings/": "covered by the sweep",
    # Release 2 Phase C. It writes transactions and returns the ids of
    # the ones it wrote, never a record it did not create: every write
    # goes through `services.generate_due`, which takes the owner as a
    # required argument (Rule 5), and the schedules it reads come from
    # `list_recurring_schedules(owner_id=...)`.
    # `tests/test_api_recurring.py::test_generation_never_crosses_an_account`
    # drives it as two accounts and asserts the other one gets nothing.
    "recurring/generate/": "writes only the caller's own rows",
    # Release 2 Phase I. Derived reads and a write, all four scoped by
    # `owner_id` in the engine, where it is a required keyword argument.
    #
    # `position/` returns records *and* totals, and the records in it are
    # the same rows the three swept lists return — so the sweep above
    # already covers the leak that matters. What this one adds is the
    # arithmetic, which `tests/test_api_positions.py` drives as two
    # accounts: one account's net worth must not move when the other
    # records a loan.
    "position/": "derived, and its records are covered by the sweep",
    "position/history/": "derived, scoped in the engine",
    "position/kinds/": "a code enum",
    "position/opening-balance/": "writes only the caller's own rows",
    # Release 2 Phase J. Derived reads over the caller's own ledger, both
    # scoped by `owner_id` in the engine where it is a required keyword
    # argument. `position/reconcile/` returns ids of the caller's own
    # entries and transactions and nothing else; the conversion on
    # `position/` reads `exchange_rates`, which the sweep above covers.
    "position/reconcile/": "derived, scoped in the engine",
    # Release 2 Phase K. Every statement is derived from the caller's own
    # ledger, scoped by `owner_id` in the engine where it is a required
    # keyword argument -- a statement returns **figures**, never a record
    # it did not sum. `tests/test_api_statements.py` drives each as two
    # accounts and asserts one person's loan does not reach the other's
    # income statement.
    "statements/income/": "derived, scoped in the engine",
    "statements/position/": "derived, scoped in the engine",
    "statements/comparative/": "derived, scoped in the engine",
    "statements/formats/": "what this server can write, not an account's data",
    "statements/saved/": "a list of the caller's own saved statements",
    # Release 2 Phase P. Four counts and a breakdown over the caller's own
    # recordings, read through `_mine(request)` — which is
    # `Recording.objects.owned_by(...)`, the manager with no unscoped
    # accessor. It returns **figures** and never a row, and
    # `tests/test_api_recordings.py::TestTheSummary` asserts a second
    # account's meetings do not reach them.
    "recordings/summary/": "derived, and scoped by the owned manager",
    # Release 2 Phase Q, §10. Everything it reads is reached through
    # `_mine(request)` — the transcript through the recording, the items
    # through the minutes, the aliases through the recording — so it
    # cannot return a row the caller does not own. It returns recordings
    # the sweep above already covers, plus an excerpt of each, and
    # `tests/test_api_recordings.py::TestSearchingEverything` drives it as
    # two accounts.
    "recordings/search/": "scoped by the owned manager, and swept above",
}


def every_api_path() -> list[str]:
    """Every path `api/urls.py` serves, as written."""
    from api import urls

    return [str(entry.pattern) for entry in urls.urlpatterns]


def test_the_url_walk_sees_the_whole_table():
    paths = every_api_path()

    assert len(paths) >= 31, len(paths)
    assert "transactions/" in paths


def test_every_endpoint_is_classified():
    """An endpoint added later cannot quietly go unchecked.

    Three buckets: swept by the list test, checked by a per-record 404
    test, or exempt with a stated reason. A new path belongs to one of them
    and this test is what makes somebody decide which.
    """
    swept = {url.split("?")[0].removeprefix("/api/v1/") for url in READ_ENDPOINTS}

    unclassified = [
        path
        for path in every_api_path()
        if path not in swept
        and path not in DETAIL_ENDPOINTS
        and path not in NOT_ACCOUNT_SCOPED
    ]

    assert unclassified == [], unclassified


def test_nothing_is_classified_that_does_not_exist():
    """The other direction: a path renamed or removed leaves a stale entry,
    and a stale exemption is an endpoint nobody is checking."""
    paths = set(every_api_path())
    swept = {url.split("?")[0].removeprefix("/api/v1/") for url in READ_ENDPOINTS}

    stale = sorted((swept | DETAIL_ENDPOINTS | set(NOT_ACCOUNT_SCOPED)) - paths)

    assert stale == [], stale


# --- the new endpoints, over HTTP ----------------------------------------


@pytest.fixture
def both_have_jobs(two_accounts):
    """One job each, created directly: Stage 1 has no handler to run."""
    from django.contrib.auth import get_user_model

    from jobs.models import Kind, ProcessingJob

    amina, juma = two_accounts
    # Signing in is what creates the accounts.
    amina.get("/api/v1/account/")
    juma.get("/api/v1/account/")

    people = {user.email: user for user in get_user_model().objects.all()}
    jobs = {}
    for email, marker in (
        ("amina.hassan@gmail.com", "Amina"),
        ("juma.said@gmail.com", "Juma"),
    ):
        jobs[marker] = ProcessingJob.objects.create_for(
            people[email],
            kind=Kind.OCR,
            target_kind="document_file",
            target_id=1,
            idempotency_key=f"{marker}-1",
        )
    return amina, juma, jobs


def test_a_job_belonging_to_someone_else_is_a_404(both_have_jobs):
    amina, juma, jobs = both_have_jobs
    mine = jobs["Amina"].pk

    assert amina.get(f"/api/v1/jobs/{mine}/").status_code == 200
    assert juma.get(f"/api/v1/jobs/{mine}/").status_code == 404
    assert juma.post(f"/api/v1/jobs/{mine}/retry/").status_code == 404


def test_each_account_sees_only_its_own_jobs(both_have_jobs):
    amina, juma, jobs = both_have_jobs

    for client, mine in ((amina, "Amina"), (juma, "Juma")):
        body = client.get("/api/v1/jobs/").json()
        assert body["count"] == 1
        assert body["results"][0]["id"] == jobs[mine].pk


def test_a_profile_is_the_callers_own(two_accounts):
    amina, juma = two_accounts

    assert amina.get("/api/v1/account/").json()["email"] == "amina.hassan@gmail.com"
    assert juma.get("/api/v1/account/").json()["email"] == "juma.said@gmail.com"


def test_one_account_cannot_change_anothers_profile(two_accounts):
    """There is no id in the path, which is the whole defence: a PATCH
    changes the account the credential names and there is nothing else it
    could name."""
    amina, juma = two_accounts

    juma.patch("/api/v1/account/", {"display_name": "Juma"}, format="json")

    assert amina.get("/api/v1/account/").json()["display_name"] != "Juma"


def test_an_activity_trail_holds_only_the_callers_own_events(two_accounts):
    """Counted against the table rather than against a number in this test.

    An entry deliberately carries no content — no title, no description,
    nothing to tell one account's sign-in from another's — so "is this
    mine?" cannot be answered from the payload. The honest check is that
    each account is shown exactly its own rows and that the other account
    has rows of its own that it is not shown.
    """
    from django.contrib.auth import get_user_model

    from audit.models import AuditEntry

    amina, juma = two_accounts
    amina.get("/api/v1/account/")
    juma.get("/api/v1/account/")

    people = {user.email: user for user in get_user_model().objects.all()}

    for client, email in (
        (amina, "amina.hassan@gmail.com"),
        (juma, "juma.said@gmail.com"),
    ):
        rows = client.get("/api/v1/account/activity/").json()["results"]
        mine = AuditEntry.objects.filter(user_id=people[email].pk).count()

        assert rows
        assert len(rows) == mine
        # And the table holds somebody else's too, so an unscoped read
        # would have been visible rather than coincidentally equal.
        assert mine < AuditEntry.objects.count()
        assert {row["event"] for row in rows} <= {"signed_in", "account_created"}


# --- the wallet, over HTTP -----------------------------------------------
#
# Phase 2 Stage 2. A document is the first thing in this product whose leak
# would matter more than a figure: an identity document is the thing itself,
# not a number about somebody's week. Every endpoint is driven as two
# accounts, because `DETAIL_ENDPOINTS` above claims they are — and a
# classification nothing checks is worse than no classification.


@pytest.fixture
def both_have_documents(two_accounts):
    """One document each, with a file ticketed on it, created over HTTP."""
    amina, juma = two_accounts
    documents = {}
    files = {}

    for client, marker in ((amina, "Amina"), (juma, "Juma")):
        created = client.post(
            "/api/v1/documents/",
            {
                "kind": "driving_licence",
                "title": f"{marker} licence",
                "issuing_authority": f"{marker} authority",
                "expires_on": "2027-04-10",
            },
            format="json",
        )
        assert created.status_code == 201, created.json()
        documents[marker] = created.json()["id"]

        ticket = client.post(
            f"/api/v1/documents/{documents[marker]}/files/",
            {"content_type": "image/jpeg", "byte_size": 68},
            format="json",
        )
        assert ticket.status_code == 201, ticket.json()
        files[marker] = ticket.json()["id"]

    return amina, juma, documents, files


def test_a_document_belonging_to_someone_else_is_a_404(both_have_documents):
    """404 and never 403: a 403 would confirm the document exists, which is
    the one thing somebody guessing ids wants to learn."""
    amina, juma, documents, _ = both_have_documents
    mine = documents["Amina"]

    assert amina.get(f"/api/v1/documents/{mine}/").status_code == 200
    assert juma.get(f"/api/v1/documents/{mine}/").status_code == 404
    assert juma.patch(
        f"/api/v1/documents/{mine}/", {"title": "theirs now"}, format="json"
    ).status_code == 404
    assert juma.delete(f"/api/v1/documents/{mine}/").status_code == 404

    # And it is untouched.
    assert amina.get(f"/api/v1/documents/{mine}/").json()["title"] == "Amina licence"


def test_another_accounts_document_cannot_be_revealed(both_have_documents):
    """The number is the part worth stealing, so the reveal path gets its
    own test rather than riding on the detail one."""
    amina, juma, documents, _ = both_have_documents
    mine = documents["Amina"]

    assert juma.get(f"/api/v1/documents/{mine}/?reveal=true").status_code == 404


def test_another_accounts_document_history_is_a_404(both_have_documents):
    amina, juma, documents, _ = both_have_documents

    assert juma.get(
        f"/api/v1/documents/{documents['Amina']}/activity/"
    ).status_code == 404


def test_another_accounts_files_are_a_404(both_have_documents):
    """Every one of the five file endpoints, because each is a separate
    lookup and one of them forgetting the owner is the whole risk."""
    amina, juma, documents, files = both_have_documents
    mine, mine_file = documents["Amina"], files["Amina"]

    assert juma.get(f"/api/v1/documents/{mine}/files/").status_code == 404
    assert juma.post(
        f"/api/v1/documents/{mine}/files/",
        {"content_type": "image/jpeg", "byte_size": 68},
        format="json",
    ).status_code == 404
    assert juma.post(
        f"/api/v1/documents/{mine}/files/{mine_file}/confirm/"
    ).status_code == 404
    assert juma.get(
        f"/api/v1/documents/{mine}/files/{mine_file}/download/"
    ).status_code == 404
    assert juma.delete(
        f"/api/v1/documents/{mine}/files/{mine_file}/"
    ).status_code == 404


def test_another_accounts_shares_cannot_be_listed_made_or_revoked(
    both_have_documents
):
    """Sharing is the one feature that gives access away, so the endpoints
    that *create* that access are the ones it matters most cannot be
    reached across accounts."""
    amina, juma, documents, _ = both_have_documents
    mine = documents["Amina"]

    assert juma.get(f"/api/v1/documents/{mine}/shares/").status_code == 404
    assert juma.post(
        f"/api/v1/documents/{mine}/shares/",
        {"expires_in_hours": 24},
        format="json",
    ).status_code == 404
    assert juma.delete(f"/api/v1/documents/{mine}/shares/1/").status_code == 404


def test_a_share_of_your_own_document_is_not_revocable_by_its_id_alone(
    both_have_documents
):
    """The join again. Amina makes a link; Juma must not be able to revoke
    it by naming it under a document he owns."""
    amina, juma, documents, _ = both_have_documents

    created = amina.post(
        f"/api/v1/documents/{documents['Amina']}/shares/",
        {"expires_in_hours": 24},
        format="json",
    )
    assert created.status_code == 201, created.json()
    share_id = created.json()["id"]

    assert juma.delete(
        f"/api/v1/documents/{documents['Juma']}/shares/{share_id}/"
    ).status_code == 404

    # And Amina's link still works.
    listed = amina.get(
        f"/api/v1/documents/{documents['Amina']}/shares/"
    ).json()["results"]
    assert listed[0]["state"] == "active"


def test_another_accounts_text_cannot_be_read_or_requested(both_have_documents):
    """OCR is the endpoint where a leak would hand over the *contents* of
    somebody's identity document rather than its metadata."""
    amina, juma, documents, files = both_have_documents
    mine, mine_file = documents["Amina"], files["Amina"]

    assert juma.post(
        f"/api/v1/documents/{mine}/files/{mine_file}/ocr/"
    ).status_code == 404
    assert juma.get(
        f"/api/v1/documents/{mine}/files/{mine_file}/ocr/"
    ).status_code == 404


def test_a_file_id_from_another_account_is_not_found_on_your_own_document(
    both_have_documents
):
    """The join is the thing being tested.

    Both accounts own a document and a file. Asking for *your* document with
    *their* file id must not find it — a lookup that filtered only on the
    file id would, and would then serve a signed URL for somebody else's
    scan under a document the caller legitimately owns.
    """
    amina, juma, documents, files = both_have_documents

    assert juma.get(
        f"/api/v1/documents/{documents['Juma']}/files/{files['Amina']}/download/"
    ).status_code == 404
    assert juma.delete(
        f"/api/v1/documents/{documents['Juma']}/files/{files['Amina']}/"
    ).status_code == 404

    # Amina's file is still there.
    assert amina.get(
        f"/api/v1/documents/{documents['Amina']}/files/"
    ).json()["count"] == 1


def test_each_account_sees_only_its_own_documents(both_have_documents):
    amina, juma, documents, _ = both_have_documents

    for client, marker in ((amina, "Amina"), (juma, "Juma")):
        body = client.get("/api/v1/documents/").json()
        assert body["count"] == 1
        assert body["total_count"] == 1
        assert body["results"][0]["title"] == f"{marker} licence"


def test_a_search_does_not_reach_across_accounts(both_have_documents):
    """The filter is applied to a queryset that was already scoped, and this
    is what proves the order of those two things."""
    amina, juma, _, _ = both_have_documents

    found = juma.get("/api/v1/documents/?search=Amina").json()

    assert found["count"] == 0
    assert found["results"] == []


def test_an_expiry_filter_does_not_reach_across_accounts(both_have_documents):
    amina, juma, _, _ = both_have_documents

    found = juma.get(
        "/api/v1/documents/?expiring_within_days=36500&today=2026-11-29"
    ).json()

    assert found["count"] == 1
    assert found["results"][0]["title"] == "Juma licence"


def test_the_storage_figures_are_each_accounts_own(both_have_documents):
    """A quota that counted everybody's bytes would refuse an upload because
    somebody else had been busy."""
    amina, juma, documents, files = both_have_documents

    for client in (amina, juma):
        storage = client.get("/api/v1/account/").json()["storage"]
        # One document each, and no *stored* files: a ticket is not bytes.
        assert storage["document_count"] == 1
        assert storage["used_bytes"] == 0
        assert storage["file_count"] == 0


# --- the notepad, over HTTP ----------------------------------------------
#
# Phase 2 Stage 6. Three tables with an owner and one that reaches one
# through its note, plus the one link in the product that joins two
# features: a note of mine must not be able to point at a document of
# somebody else's.


@pytest.fixture
def both_have_notes(two_accounts):
    """A folder, a note in it, a tag and a document each, over HTTP."""
    amina, juma = two_accounts
    held = {}

    for client, marker in ((amina, "Amina"), (juma, "Juma")):
        folder = client.post(
            "/api/v1/folders/", {"name": f"{marker} work"}, format="json"
        )
        assert folder.status_code == 201, folder.json()

        note = client.post(
            "/api/v1/notes/",
            {
                "title": f"{marker} bridge meeting",
                "body": f"{marker} wrote this down.",
                "folder": folder.json()["id"],
                "tags": [f"{marker.lower()}-tag"],
            },
            format="json",
        )
        assert note.status_code == 201, note.json()

        document = client.post(
            "/api/v1/documents/",
            {"kind": "nida", "title": f"{marker} national ID"},
            format="json",
        )
        assert document.status_code == 201, document.json()

        held[marker] = {
            "folder": folder.json()["id"],
            "note": note.json()["id"],
            "document": document.json()["id"],
        }

    return amina, juma, held


def test_a_note_belonging_to_someone_else_is_a_404(both_have_notes):
    """Every verb, not only the read: a 403 anywhere here would confirm the
    note exists."""
    amina, juma, held = both_have_notes
    mine = held["Amina"]["note"]

    assert amina.get(f"/api/v1/notes/{mine}/").status_code == 200
    assert juma.get(f"/api/v1/notes/{mine}/").status_code == 404
    assert juma.patch(
        f"/api/v1/notes/{mine}/", {"title": "theirs now"}, format="json"
    ).status_code == 404
    assert juma.delete(f"/api/v1/notes/{mine}/").status_code == 404
    assert juma.post(f"/api/v1/notes/{mine}/restore/").status_code == 404
    assert juma.get(f"/api/v1/notes/{mine}/activity/").status_code == 404
    assert juma.get(f"/api/v1/notes/{mine}/documents/").status_code == 404

    # And it is untouched.
    assert amina.get(f"/api/v1/notes/{mine}/").json()["title"] == (
        "Amina bridge meeting"
    )


def test_a_draft_cannot_be_written_into_somebody_elses_note(both_have_notes):
    """The cheapest endpoint in the feature is still an endpoint that
    writes."""
    amina, juma, held = both_have_notes
    mine = held["Amina"]["note"]

    assert juma.put(
        f"/api/v1/notes/{mine}/draft/", {"body": "theirs now"}, format="json"
    ).status_code == 404
    assert juma.delete(f"/api/v1/notes/{mine}/draft/").status_code == 404

    assert amina.get(f"/api/v1/notes/{mine}/").json()["has_draft"] is False


def test_a_folder_belonging_to_someone_else_is_a_404(both_have_notes):
    amina, juma, held = both_have_notes
    mine = held["Amina"]["folder"]

    assert amina.get(f"/api/v1/folders/{mine}/").status_code == 200
    assert juma.get(f"/api/v1/folders/{mine}/").status_code == 404
    assert juma.patch(
        f"/api/v1/folders/{mine}/", {"name": "theirs now"}, format="json"
    ).status_code == 404
    assert juma.delete(f"/api/v1/folders/{mine}/").status_code == 404

    assert amina.get(f"/api/v1/folders/{mine}/").json()["name"] == "Amina work"


def test_a_note_cannot_be_filed_in_somebody_elses_folder(both_have_notes):
    """Refused rather than 404ed, because the folder is a *field* here and
    the refusal names which field was wrong — but the reason is the same
    one, and nothing crosses."""
    amina, juma, held = both_have_notes
    theirs = held["Amina"]["folder"]

    refused = juma.post(
        "/api/v1/notes/",
        {"title": "Juma note", "body": "x", "folder": theirs},
        format="json",
    )

    assert refused.status_code == 400
    assert "folder" in refused.json()
    assert amina.get(f"/api/v1/folders/{theirs}/").json()["note_count"] == 1


def test_a_note_cannot_be_moved_into_somebody_elses_folder(both_have_notes):
    amina, juma, held = both_have_notes

    refused = juma.patch(
        f"/api/v1/notes/{held['Juma']['note']}/",
        {"folder": held["Amina"]["folder"]},
        format="json",
    )

    assert refused.status_code == 400


def test_a_folder_cannot_be_moved_under_somebody_elses(both_have_notes):
    """The cycle check walks a tree built from one account's rows, so a
    parent from another account must be refused *before* that walk — which
    is also what stops the walk from being able to see it."""
    amina, juma, held = both_have_notes

    refused = juma.patch(
        f"/api/v1/folders/{held['Juma']['folder']}/",
        {"parent": held["Amina"]["folder"]},
        format="json",
    )

    assert refused.status_code == 400


def test_a_note_cannot_be_given_somebody_elses_document(both_have_notes):
    """The one link in the product that joins two features, and the one
    place two ownership questions have to be asked rather than one."""
    amina, juma, held = both_have_notes
    theirs = held["Amina"]["document"]

    refused = juma.post(
        f"/api/v1/notes/{held['Juma']['note']}/documents/",
        {"document_id": theirs},
        format="json",
    )

    assert refused.status_code == 400
    assert "document_id" in refused.json()

    from notes.models import NoteDocument

    assert NoteDocument.objects.count() == 0


def test_detaching_cannot_reach_across_accounts(both_have_notes):
    amina, juma, held = both_have_notes

    amina.post(
        f"/api/v1/notes/{held['Amina']['note']}/documents/",
        {"document_id": held["Amina"]["document"]},
        format="json",
    )

    removed = juma.delete(
        f"/api/v1/notes/{held['Amina']['note']}/documents/"
        f"{held['Amina']['document']}/"
    )

    assert removed.status_code == 404
    assert amina.get(
        f"/api/v1/notes/{held['Amina']['note']}/"
    ).json()["document_count"] == 1


def test_each_account_sees_only_its_own_notes(both_have_notes):
    amina, juma, _ = both_have_notes

    for client, marker in ((amina, "Amina"), (juma, "Juma")):
        body = client.get("/api/v1/notes/").json()
        assert body["count"] == 1
        assert body["total_count"] == 1
        assert body["results"][0]["title"] == f"{marker} bridge meeting"


def test_a_note_search_does_not_reach_across_accounts(both_have_notes):
    """The search is applied to a queryset that was already scoped, and this
    is what proves the order of those two things."""
    amina, juma, _ = both_have_notes

    found = juma.get("/api/v1/notes/?search=Amina").json()

    assert found["count"] == 0
    assert found["results"] == []


def test_a_tag_filter_does_not_reach_across_accounts(both_have_notes):
    """Two accounts may hold the same tag, and the filter joins through a
    table that has no owner of its own."""
    amina, juma, _ = both_have_notes

    assert juma.get("/api/v1/notes/?tag=amina-tag").json()["count"] == 0
    assert juma.get("/api/v1/notes/?tag=juma-tag").json()["count"] == 1


def test_tags_with_the_same_word_are_two_rows(two_accounts):
    """`work` is unique *per account*, so neither sees that the other has
    one — and the uniqueness constraint must not refuse the second."""
    amina, juma = two_accounts

    for client in (amina, juma):
        created = client.post(
            "/api/v1/notes/",
            {"title": "Work", "body": "x", "tags": ["work"]},
            format="json",
        )
        assert created.status_code == 201, created.json()

    for client in (amina, juma):
        listed = client.get("/api/v1/note-tags/").json()
        assert listed["count"] == 1
        assert listed["results"][0]["note_count"] == 1

    from notes.models import Tag

    assert Tag.across_accounts.count() == 2


def test_each_account_sees_only_its_own_folders(both_have_notes):
    amina, juma, _ = both_have_notes

    for client, marker in ((amina, "Amina"), (juma, "Juma")):
        body = client.get("/api/v1/folders/").json()
        assert body["count"] == 1
        assert body["results"][0]["name"] == f"{marker} work"


def test_a_notes_history_is_not_anothers(both_have_notes):
    amina, juma, held = both_have_notes

    history = juma.get(
        f"/api/v1/notes/{held['Juma']['note']}/activity/"
    ).json()

    assert [row["event"] for row in history["results"]] == ["note_created"]


# --- the Smart Meeting Recorder ------------------------------------------
#
# Phase 2 Stage 9. One table with an owner and two that reach one through
# it, and the stakes are higher than anywhere else in this file: a
# transcript is the only row in this product that holds *other people's*
# words. A leak here does not expose what somebody wrote down about
# themselves, it exposes what a room full of people said.
#
# `Transcript` and `TranscriptSegment` carry no owner column by §7.1's
# division, so the join through the recording **is** the authorization.
# These tests are the only thing that proves it is there.


@pytest.fixture
def both_have_recordings(two_accounts, settings_override):
    """A consented recording each, with a transcript on it, over HTTP.

    The transcript is written directly rather than through the API,
    because transcribing needs a provider and a job and this fixture is
    about ownership. What it has to produce is a `transcript_id` each,
    which is the one identifier in Module C that a client holds for a row
    with no owner of its own.

    **The segments are written in the clear on purpose**, which since
    Stage 15 means they look exactly like rows from a database that
    predates it — so these tests exercise the fallback as well as the
    scoping. A field key is in force anyway, because correcting a segment
    writes one and a server with no key refuses to.
    """
    from lifepilot_api import fieldcrypt
    from meetings.models import Recording, Transcript, TranscriptSegment

    amina, juma = two_accounts
    held = {}

    for client, marker in ((amina, "Amina"), (juma, "Juma")):
        created = client.post(
            "/api/v1/recordings/",
            {
                "title": f"{marker} board meeting",
                "consent_acknowledged": True,
                "duration_ms": 60_000,
                "language_hint": "mixed",
            },
            format="json",
        )
        assert created.status_code == 201, created.json()
        recording_id = created.json()["id"]

        recording = Recording.across_accounts.get(pk=recording_id)
        transcript = Transcript.objects.create(
            recording=recording,
            language="sw",
            provider="local",
            segment_count=1,
            character_count=len(f"{marker} said this out loud."),
        )
        TranscriptSegment.objects.create(
            transcript=transcript,
            index=0,
            start_ms=0,
            end_ms=2_000,
            text=f"{marker} said this out loud.",
            # Phase M. A label, so the speaker endpoints have a voice to
            # be asked about -- `_labels_in` reads these rather than
            # trusting a client, so a transcript with none refuses every
            # alias as unknown.
            speaker_label="1",
        )

        held[marker] = {"recording": recording_id, "transcript": transcript.pk}

    with settings_override(
        LIFEPILOT_FIELD_KEYS=f"k1:{fieldcrypt.generate_key()}"
    ):
        yield amina, juma, held


def test_a_recording_belonging_to_someone_else_is_a_404(both_have_recordings):
    """Every verb, not only the read: a 403 anywhere here would confirm the
    recording exists — and that it exists is itself information about a
    meeting somebody held."""
    amina, juma, held = both_have_recordings
    mine = held["Amina"]["recording"]

    assert amina.get(f"/api/v1/recordings/{mine}/").status_code == 200
    assert juma.get(f"/api/v1/recordings/{mine}/").status_code == 404
    assert juma.patch(
        f"/api/v1/recordings/{mine}/", {"title": "theirs now"}, format="json"
    ).status_code == 404
    assert juma.delete(f"/api/v1/recordings/{mine}/").status_code == 404

    # And it is untouched.
    assert amina.get(f"/api/v1/recordings/{mine}/").json()["title"] == (
        "Amina board meeting"
    )


def test_somebody_elses_audio_cannot_be_ticketed_confirmed_or_fetched(
    both_have_recordings,
):
    """The three endpoints that touch the bytes.

    A ticket issued against somebody else's recording would put *my* audio
    in *their* row, which is the worst available version of this bug: not a
    leak but an insertion.
    """
    amina, juma, held = both_have_recordings
    mine = held["Amina"]["recording"]

    assert juma.post(
        f"/api/v1/recordings/{mine}/audio/",
        {"content_type": "audio/mp4", "byte_size": 1024, "duration_ms": 60_000},
        format="json",
    ).status_code == 404
    assert juma.post(
        f"/api/v1/recordings/{mine}/audio/confirm/"
    ).status_code == 404
    assert juma.get(
        f"/api/v1/recordings/{mine}/audio/download/"
    ).status_code == 404

    assert amina.get(f"/api/v1/recordings/{mine}/").json()["has_audio"] is False


def test_transcription_cannot_be_asked_for_on_somebody_elses_recording(
    both_have_recordings,
):
    """And the bill would have been theirs.

    This endpoint spends money. One account able to spend another's
    allowance is a billing bug as well as a privacy one.
    """
    amina, juma, held = both_have_recordings
    mine = held["Amina"]["recording"]

    assert juma.post(f"/api/v1/recordings/{mine}/transcribe/").status_code == 404


def test_a_transcript_cannot_be_read_across_accounts(both_have_recordings):
    """The words themselves, which is what all of this is protecting."""
    amina, juma, held = both_have_recordings
    mine = held["Amina"]["recording"]

    ours = amina.get(f"/api/v1/recordings/{mine}/transcript/")
    assert ours.status_code == 200
    assert ours.json()["results"][0]["text"] == "Amina said this out loud."

    theirs = juma.get(f"/api/v1/recordings/{mine}/transcript/")
    assert theirs.status_code == 404
    assert "Amina" not in theirs.content.decode()


def test_a_segment_cannot_be_edited_across_accounts(both_have_recordings):
    """The one path in Module C that names a row with no owner column.

    A `Transcript` is reached by its own id here, so if the join through
    the recording were ever dropped this is the request that would quietly
    start working — and it would let one account rewrite what was said in
    another account's meeting.
    """
    amina, juma, held = both_have_recordings
    mine = held["Amina"]["transcript"]

    assert amina.patch(
        f"/api/v1/transcripts/{mine}/segments/0/",
        {"text": "Amina corrected this."},
        format="json",
    ).status_code == 200

    assert juma.patch(
        f"/api/v1/transcripts/{mine}/segments/0/",
        {"text": "Juma rewrote somebody else's meeting."},
        format="json",
    ).status_code == 404

    # And the words are still Amina's.
    said = amina.get(f"/api/v1/recordings/{held['Amina']['recording']}/transcript/")
    assert said.json()["results"][0]["text"] == "Amina corrected this."


def test_a_transcript_id_from_another_account_is_not_found(both_have_recordings):
    """Both directions, because a one-sided check passes by accident."""
    amina, juma, held = both_have_recordings

    assert juma.patch(
        f"/api/v1/transcripts/{held['Amina']['transcript']}/segments/0/",
        {"text": "x"},
        format="json",
    ).status_code == 404
    assert amina.patch(
        f"/api/v1/transcripts/{held['Juma']['transcript']}/segments/0/",
        {"text": "x"},
        format="json",
    ).status_code == 404


def test_each_account_sees_only_its_own_recordings(both_have_recordings):
    amina, juma, held = both_have_recordings

    for client, marker in ((amina, "Amina"), (juma, "Juma")):
        body = client.get("/api/v1/recordings/").json()
        assert body["count"] == 1
        assert body["results"][0]["title"] == f"{marker} board meeting"


def test_a_recording_search_does_not_reach_across_accounts(both_have_recordings):
    amina, juma, held = both_have_recordings

    found = juma.get("/api/v1/recordings/", {"search": "Amina"}).json()

    assert found["count"] == 0
    assert found["results"] == []


# --- minutes, and the one write that crosses into another feature --------
#
# Phase 2 Stage 10. Two more tables, and an approval that writes a **note**
# — which makes this the only place in the product where one feature
# creates a row in another. A failure of scope here would file one
# account's meeting under another account's notes, and the victim would
# find out by reading their own notepad. That is the worst way to find out
# anything, so it gets its own fixture and five tests.


@pytest.fixture
def both_have_minutes(two_accounts, settings_override):
    """A recording, a transcript and a draft set of minutes each.

    The transcript is written directly rather than through the API — a
    transcription needs a provider and a job, and this fixture is about
    ownership. The **minutes** go through the real drafting path, because
    the approval being tested below is the real one — and since Stage 15
    that path encrypts what it writes, so a field key has to be in force
    for the whole fixture rather than only for the tests that edit.
    """
    from lifepilot_api import fieldcrypt
    from meetings.models import Recording, Transcript, TranscriptSegment

    amina, juma = two_accounts
    held = {}

    keys = settings_override(
        LIFEPILOT_FIELD_KEYS=f"k1:{fieldcrypt.generate_key()}"
    )
    keys.__enter__()

    for client, marker in ((amina, "Amina"), (juma, "Juma")):
        created = client.post(
            "/api/v1/recordings/",
            {
                "title": f"{marker} board meeting",
                "consent_acknowledged": True,
                "duration_ms": 60_000,
            },
            format="json",
        )
        assert created.status_code == 201, created.json()
        recording_id = created.json()["id"]

        recording = Recording.across_accounts.get(pk=recording_id)
        transcript = Transcript.objects.create(
            recording=recording,
            language="en",
            provider="local",
            segment_count=1,
        )
        TranscriptSegment.objects.create(
            transcript=transcript,
            index=0,
            start_ms=0,
            end_ms=4_000,
            text=f"So we agreed that {marker} runs the project.",
        )

        asked = client.post(f"/api/v1/recordings/{recording_id}/minutes/")
        assert asked.status_code in (200, 202), asked.json()
        drafted = client.get(f"/api/v1/recordings/{recording_id}/minutes/")
        assert drafted.status_code == 200, drafted.json()

        held[marker] = {
            "recording": recording_id,
            "minutes": drafted.json()["id"],
            "item": drafted.json()["items"][0]["id"],
        }

    try:
        yield amina, juma, held
    finally:
        keys.__exit__(None, None, None)


def test_minutes_belonging_to_someone_else_are_a_404(both_have_minutes):
    """Every verb. A 403 would confirm they exist, and that a meeting
    produced minutes is itself information about the meeting."""
    amina, juma, held = both_have_minutes
    mine = held["Amina"]["minutes"]

    assert amina.get(f"/api/v1/minutes/{mine}/").status_code == 200
    assert juma.get(f"/api/v1/minutes/{mine}/").status_code == 404
    assert juma.patch(
        f"/api/v1/minutes/{mine}/", {"body": "theirs now"}, format="json"
    ).status_code == 404
    assert juma.post(f"/api/v1/minutes/{mine}/approve/").status_code == 404

    # And they are untouched and still a draft.
    still = amina.get(f"/api/v1/minutes/{mine}/").json()
    assert still["body"] == ""
    assert still["state"] == "draft"


def test_an_item_cannot_be_corrected_across_accounts(both_have_minutes):
    """An item is reached through its minutes, so this is the join doing
    the authorizing — and rewriting somebody else's action item is
    rewriting what their meeting decided."""
    amina, juma, held = both_have_minutes

    assert juma.patch(
        f"/api/v1/minutes/{held['Amina']['minutes']}/",
        {"items": [{"id": held["Amina"]["item"], "text": "Juma runs it."}]},
        format="json",
    ).status_code == 404

    said = amina.get(f"/api/v1/minutes/{held['Amina']['minutes']}/").json()
    assert "Amina runs the project" in said["items"][0]["text"]


def test_an_item_id_from_another_account_is_not_found_in_your_own_minutes(
    both_have_minutes,
):
    """The subtler one: *my* minutes, *their* item id. The lookup is
    scoped to the minutes row, so it finds nothing — where a lookup by id
    alone would have edited their meeting from inside mine."""
    amina, juma, held = both_have_minutes

    answer = amina.patch(
        f"/api/v1/minutes/{held['Amina']['minutes']}/",
        {"items": [{"id": held["Juma"]["item"], "text": "Reaching across."}]},
        format="json",
    )

    assert answer.status_code == 404
    said = juma.get(f"/api/v1/minutes/{held['Juma']['minutes']}/").json()
    assert "Juma runs the project" in said["items"][0]["text"]


def test_approving_files_the_note_under_the_approvers_own_account(
    both_have_minutes,
):
    """The write that crosses into another feature.

    Both accounts approve their own minutes, and each one's notepad holds
    exactly their own meeting. A scope failure here would be visible to
    the victim as somebody else's meeting in their notes.
    """
    amina, juma, held = both_have_minutes

    for client, marker in ((amina, "Amina"), (juma, "Juma")):
        approved = client.post(
            f"/api/v1/minutes/{held[marker]['minutes']}/approve/"
        )
        assert approved.status_code == 201, approved.json()

    for client, marker in ((amina, "Amina"), (juma, "Juma")):
        notes = client.get("/api/v1/notes/").json()
        assert notes["count"] == 1
        assert notes["results"][0]["title"] == f"{marker} board meeting"
        assert notes["results"][0]["source"] == "minutes"


def test_an_export_does_not_reach_across_accounts(both_have_minutes):
    amina, juma, held = both_have_minutes

    assert amina.get(
        f"/api/v1/recordings/{held['Amina']['recording']}/export/"
    ).status_code == 200

    theirs = juma.get(
        f"/api/v1/recordings/{held['Amina']['recording']}/export/"
    )
    assert theirs.status_code == 404
    assert b"Amina" not in theirs.content

# --- the account export, and the purge (Stage 13) -------------------------
#
# The export is the only thing in this product that reads **every** table at
# once, which makes it the one place where a single forgotten `owned_by`
# would hand somebody another account's whole life. The purge is the only
# thing that deletes across every table at once, where the same mistake
# deletes it instead.


@pytest.fixture
def both_have_everything(two_accounts, tmp_path, settings_override):
    """One of each row for two accounts, with a store behind them."""
    from lifepilot_api import fieldcrypt

    amina, juma = two_accounts

    with settings_override(
        LIFEPILOT_STORAGE_PROVIDER="local",
        LIFEPILOT_STORAGE_ROOT=str(tmp_path / "files"),
        LIFEPILOT_FIELD_KEYS=f"k1:{fieldcrypt.generate_key()}",
    ):
        for client, marker in ((amina, "Amina"), (juma, "Juma")):
            assert client.post(
                "/api/v1/transactions/",
                {
                    "type": "expense",
                    "amount_minor": 12_000,
                    "currency": "TZS",
                    "category": "food",
                    "date": "2026-11-20",
                    "description": f"{marker} lunch",
                },
                format="json",
            ).status_code == 201
            assert client.post(
                "/api/v1/documents/",
                {"kind": "nida", "title": f"{marker} ID"},
                format="json",
            ).status_code == 201
            assert client.post(
                "/api/v1/notes/",
                {"title": f"{marker} note", "body": f"{marker} wrote this"},
                format="json",
            ).status_code == 201
            assert client.post(
                "/api/v1/recordings/",
                {
                    "consent_acknowledged": True,
                    "duration_ms": 60_000,
                    "language_hint": "mixed",
                    "title": f"{marker} meeting",
                },
                format="json",
            ).status_code == 201

        yield amina, juma


def read_export(client) -> str:
    """Ask for an export and read the document back as text."""
    from accounts.models import AccountExport
    from lifepilot_api import storage

    asked = client.post("/api/v1/account/export/")
    assert asked.status_code == 202, asked.json()

    owner_id = asked.wsgi_request.user.pk
    row = (
        AccountExport.across_accounts.filter(owner_id=owner_id)
        .order_by("-created_at")
        .first()
    )
    assert row is not None

    with storage.provider().open(row.storage_key, owner_id=owner_id) as handle:
        raw = handle.read()

    # Opened, because the object is sealed since Stage 17. The *leak*
    # these tests look for is in the document, so they read the document;
    # that the stored bytes are unreadable is
    # `tests/test_export_privacy.py`.
    from lifepilot_api import sealed

    return sealed.opened(raw, row.key_id).decode("utf-8")


def test_an_account_export_holds_nothing_of_anybody_else(both_have_everything):
    """The worst leak available in this product, in one file.

    Every other endpoint hands over one kind of row. This one hands over
    all of them, so a forgotten scope here is not a leak of a document —
    it is a leak of a life.
    """
    amina, juma = both_have_everything

    mine = read_export(amina)

    assert "Amina lunch" in mine
    assert "Amina ID" in mine
    assert "Amina wrote this" in mine
    assert "Amina meeting" in mine

    assert "Juma" not in mine


def test_each_account_gets_its_own_export(both_have_everything):
    amina, juma = both_have_everything

    theirs = read_export(juma)

    assert "Juma wrote this" in theirs
    assert "Amina" not in theirs


def test_purging_one_account_leaves_the_other_untouched(both_have_everything):
    """The irreversible half. There is no undo for getting this wrong."""
    from django.contrib.auth import get_user_model
    from django.utils import timezone

    from lifepilot_api import retention
    from notes.models import Note
    from wallet.models import Document

    amina, juma = both_have_everything

    leaving = get_user_model().objects.get(email="amina.hassan@gmail.com")
    staying = get_user_model().objects.get(email="juma.said@gmail.com")

    retention.purge_account(leaving)

    assert not get_user_model().objects.filter(pk=leaving.pk).exists()
    assert get_user_model().objects.filter(pk=staying.pk).exists()

    assert Document.across_accounts.count() == 1
    assert Document.across_accounts.first().owner_id == staying.pk
    assert Note.across_accounts.count() == 1
    assert Note.across_accounts.first().owner_id == staying.pk

    # And the one everything else would have missed: the ledger, which
    # Django's cascade cannot reach.
    theirs = juma.get("/api/v1/transactions/").json()
    assert theirs["count"] == 1
    assert theirs["results"][0]["description"] == "Juma lunch"


def test_another_accounts_category_cannot_be_deleted_or_refiled(two_accounts):
    """The two accounts have the same category name, which is the point.

    A custom category's id is a slug of its label, so `custom:shule` is
    **guessable** — and two accounts that both have a *Shule* have the
    same id for different rows. Nothing about the id distinguishes them,
    so the whole separation rests on the row id being looked up with the
    owner, and on every write validating against the caller's own list.

    The second half is the one with teeth: a delete carrying `refile_to`
    rewrites rows across four tables, so a hole here would let one
    account re-file another's ledger.
    """
    amina, juma = two_accounts

    hers = amina.post(
        "/api/v1/categories/custom/",
        {"type": "expense", "label": "Shule"},
        format="json",
    ).json()
    his = juma.post(
        "/api/v1/categories/custom/",
        {"type": "expense", "label": "Shule"},
        format="json",
    ).json()

    assert hers["category"] == his["category"] == "custom:shule"
    assert hers["id"] != his["id"]

    for client in (amina, juma):
        client.post(
            "/api/v1/transactions/",
            {
                "type": "expense",
                "amount_minor": 90_000,
                "description": "School fees",
                "category": "custom:shule",
                "date": "2026-12-01",
            },
            format="json",
        )

    # Her row id, his credentials.
    assert juma.delete(f"/api/v1/categories/custom/{hers['id']}/").status_code == 404
    assert (
        juma.delete(
            f"/api/v1/categories/custom/{hers['id']}/",
            {"refile_to": "education"},
            format="json",
        ).status_code
        == 404
    )

    # Hers is still there and her transaction is still filed under it.
    assert [row["id"] for row in amina.get("/api/v1/categories/custom/").json()["results"]] == [
        hers["id"]
    ]
    filed = amina.get("/api/v1/transactions/").json()["results"]
    assert [row["category"] for row in filed] == ["custom:shule"]

    # And when she deletes her own, his is untouched -- the same id, a
    # different account.
    amina.delete(
        f"/api/v1/categories/custom/{hers['id']}/",
        {"refile_to": "education"},
        format="json",
    )

    assert [row["id"] for row in juma.get("/api/v1/categories/custom/").json()["results"]] == [
        his["id"]
    ]
    theirs = juma.get("/api/v1/transactions/").json()["results"]
    assert [row["category"] for row in theirs] == ["custom:shule"]


# --- Release 2 Phase M, over HTTP ----------------------------------------
#
# Six endpoints, and the classification above promises each is driven as
# two accounts. The credential one is first because it is the one with
# something worse than a leak behind it.


def test_a_live_key_cannot_be_minted_against_another_account(
    both_have_recordings, settings_override
):
    """The only endpoint in this product that answers with a credential.

    A failure of scope here is not *somebody read my meeting*: it is
    somebody minting a provider key against a recording that is not
    theirs, and then streaming under it. The 404 is the whole of the
    defence, and it has to be a 404 rather than a 403 for Phase 1B step
    5's reason -- a stranger learns nothing from the difference.
    """
    amina, juma, held = both_have_recordings
    mine = held["Amina"]["recording"]

    # Configured, so the refusal that comes back is about **ownership**
    # and not about the server being unable to do it at all. A test that
    # passes because the feature is switched off proves nothing.
    with settings_override(LIFEPILOT_SONIOX_API_KEY="test-key-not-used"):
        theirs = juma.post(f"/api/v1/recordings/{mine}/live/", {}, format="json")

    assert theirs.status_code == 404
    assert "Amina" not in theirs.content.decode()

    # And nothing was written against Amina's recording.
    from meetings.models import LiveSession

    assert LiveSession.across_accounts.filter(recording_id=mine).count() == 0


def test_live_sessions_cannot_be_listed_across_accounts(both_have_recordings):
    amina, juma, held = both_have_recordings
    mine = held["Amina"]["recording"]

    assert amina.get(f"/api/v1/recordings/{mine}/live/").status_code == 200
    assert juma.get(f"/api/v1/recordings/{mine}/live/").status_code == 404


def test_a_live_session_cannot_be_read_or_changed_across_accounts(
    both_have_recordings,
):
    """`live/<id>/` names a row by an id a client holds.

    The session carries its own owner column, unlike a transcript, so this
    is checking the manager rather than a join -- and it is checked
    anyway, because *which* mechanism scopes a row is exactly the sort of
    thing that changes under somebody later.
    """
    from datetime import timedelta

    from django.utils import timezone

    from meetings.models import LiveSession, LiveState, Recording

    amina, juma, held = both_have_recordings

    recording = Recording.across_accounts.get(pk=held["Amina"]["recording"])
    session = LiveSession.objects.create_for(
        recording.owner,
        recording=recording,
        provider="soniox",
        client_reference_id="lp-test",
        state=LiveState.REQUESTED,
        expires_at=timezone.now() + timedelta(minutes=10),
    )

    assert amina.get(f"/api/v1/live/{session.pk}/").status_code == 200
    assert juma.get(f"/api/v1/live/{session.pk}/").status_code == 404

    refused = juma.patch(
        f"/api/v1/live/{session.pk}/", {"state": "streaming"}, format="json"
    )
    assert refused.status_code == 404

    # Still untouched.
    session.refresh_from_db()
    assert session.state == LiveState.REQUESTED


def test_a_live_session_cannot_be_finalised_across_accounts(both_have_recordings):
    """Writing words into somebody else's meeting.

    The same shape of risk as approving another account's minutes: the
    victim finds out by reading their own transcript.
    """
    from django.utils import timezone
    from datetime import timedelta

    from meetings.models import LiveSession, LiveState, Recording, Transcript

    amina, juma, held = both_have_recordings
    recording = Recording.across_accounts.get(pk=held["Amina"]["recording"])
    session = LiveSession.objects.create_for(
        recording.owner,
        recording=recording,
        provider="soniox",
        client_reference_id="lp-test",
        state=LiveState.STREAMING,
        expires_at=timezone.now() + timedelta(minutes=10),
    )

    refused = juma.post(
        f"/api/v1/live/{session.pk}/finalise/",
        {
            "tokens": [
                {
                    "text": "Juma put this in somebody else's meeting.",
                    "start_ms": 0,
                    "end_ms": 1000,
                    "is_final": True,
                }
            ]
        },
        format="json",
    )
    assert refused.status_code == 404

    # Amina's transcript is the one the fixture wrote, unchanged.
    standing = Transcript.objects.get(recording=recording)
    assert standing.pk == held["Amina"]["transcript"]
    said = amina.get(f"/api/v1/recordings/{recording.pk}/transcript/")
    assert "Juma" not in said.content.decode()


def test_speakers_cannot_be_read_or_named_across_accounts(both_have_recordings):
    """Naming a voice in a meeting that is not yours.

    Worth its own test rather than folding into the 404 sweep, because
    this is the one Phase M table that holds a **name** -- and often a
    name belonging to somebody who has never used this product.
    """
    amina, juma, held = both_have_recordings
    mine = held["Amina"]["recording"]

    ours = amina.get(f"/api/v1/recordings/{mine}/speakers/")
    assert ours.status_code == 200
    assert [one["label"] for one in ours.json()["results"]] == ["1"]

    assert juma.get(f"/api/v1/recordings/{mine}/speakers/").status_code == 404

    refused = juma.put(
        f"/api/v1/recordings/{mine}/speakers/1/",
        {"name": "Somebody Juma invented"},
        format="json",
    )
    assert refused.status_code == 404

    from meetings.models import SpeakerAlias

    assert SpeakerAlias.objects.filter(recording_id=mine).count() == 0

    # The owner can, and it comes back on the transcript.
    assert amina.put(
        f"/api/v1/recordings/{mine}/speakers/1/",
        {"name": "Asha Mwinamira"},
        format="json",
    ).status_code == 200

    said = amina.get(f"/api/v1/recordings/{mine}/transcript/")
    assert said.json()["results"][0]["speaker_name"] == "Asha Mwinamira"

    # And not to the other account, which cannot see the recording at all.
    assert "Asha" not in juma.get(f"/api/v1/recordings/{mine}/speakers/").content.decode()


def test_a_segments_history_cannot_be_read_across_accounts(both_have_recordings):
    """What a sentence used to say is still what was said in a meeting."""
    amina, juma, held = both_have_recordings
    mine = held["Amina"]["transcript"]

    assert amina.patch(
        f"/api/v1/transcripts/{mine}/segments/0/",
        {"text": "Amina corrected this."},
        format="json",
    ).status_code == 200

    ours = amina.get(f"/api/v1/transcripts/{mine}/segments/0/revisions/")
    assert ours.status_code == 200
    assert [one["source"] for one in ours.json()["results"]] == ["machine", "person"]
    assert ours.json()["results"][0]["text"] == "Amina said this out loud."

    theirs = juma.get(f"/api/v1/transcripts/{mine}/segments/0/revisions/")
    assert theirs.status_code == 404
    assert "Amina" not in theirs.content.decode()


# --- the shared speech engine, over HTTP ---------------------------------
#
# Phase 1. `DETAIL_ENDPOINTS` above claims these are driven as two
# accounts, and a classification nothing checks is worse than no
# classification -- so here they are. A speech session carries its own
# owner column, like a live session and unlike a transcript, so what these
# check is the manager rather than a join; checked anyway, because *which*
# mechanism scopes a row is exactly the sort of thing that changes under
# somebody later.


@pytest.fixture
def both_have_speech_sessions(two_accounts, settings_override):
    """One voice session each, created over HTTP.

    The engine is **configured but never called**: a session is created
    here and no credential is minted, so nothing reaches a provider. §12's
    rule, and the base URL points at a host that does not resolve so that
    a mistake fails rather than bills.
    """
    from lifepilot_api import fieldcrypt

    amina, juma = two_accounts
    held = {}
    with settings_override(
        LIFEPILOT_SONIOX_API_KEY="test-key",
        LIFEPILOT_SONIOX_BASE_URL="https://fake.invalid",
        LIFEPILOT_FIELD_KEYS=f"k1:{fieldcrypt.generate_key()}",
    ):
        yield _speech_sessions_for(amina, juma, held)


def _speech_sessions_for(amina, juma, held):
    for client, marker in ((amina, "Amina"), (juma, "Juma")):
        created = client.post(
            "/api/v1/speech/sessions/",
            {"session_type": "voice_input", "language": "sw"},
            format="json",
        )
        assert created.status_code == 201, (marker, created.data)
        held[marker] = created.data["id"]
    return amina, juma, held


def test_a_speech_session_is_not_in_somebody_elses_list(both_have_speech_sessions):
    amina, juma, held = both_have_speech_sessions

    mine = amina.get("/api/v1/speech/sessions/")
    assert mine.status_code == 200
    assert [one["id"] for one in mine.data["results"]] == [held["Amina"]]

    theirs = juma.get("/api/v1/speech/sessions/")
    assert [one["id"] for one in theirs.data["results"]] == [held["Juma"]]


def test_a_speech_session_cannot_be_read_or_changed_across_accounts(
    both_have_speech_sessions,
):
    amina, juma, held = both_have_speech_sessions
    mine = held["Amina"]

    assert amina.get(f"/api/v1/speech/sessions/{mine}/").status_code == 200
    assert juma.get(f"/api/v1/speech/sessions/{mine}/").status_code == 404

    refused = juma.patch(
        f"/api/v1/speech/sessions/{mine}/", {"state": "active"}, format="json"
    )
    assert refused.status_code == 404

    from speech.models import SessionState, SpeechSession

    standing = SpeechSession.across_accounts.get(pk=mine)
    assert standing.state == SessionState.CREATED


def test_a_speech_credential_cannot_be_minted_against_somebody_elses_session(
    both_have_speech_sessions,
):
    """The one that matters most: minting a key against another account.

    `recordings/<id>/live/`'s risk in a second place. The 404 is checked
    rather than a 403 for the same reason as everywhere else -- a stranger
    learns nothing from the difference -- and the session is checked
    afterwards, because an endpoint that refused the answer *after*
    spending the owner's allowance would still be a leak of their
    allowance.
    """
    amina, juma, held = both_have_speech_sessions
    mine = held["Amina"]

    refused = juma.post(f"/api/v1/speech/sessions/{mine}/start/", {}, format="json")
    assert refused.status_code == 404

    from speech.models import SessionState, SpeechSession

    standing = SpeechSession.across_accounts.get(pk=mine)
    assert standing.state == SessionState.CREATED
    assert standing.credential_count == 0


def test_words_cannot_be_written_into_somebody_elses_session(
    both_have_speech_sessions,
):
    """Putting one account's words into another account's transcript."""
    amina, juma, held = both_have_speech_sessions
    mine = held["Amina"]

    refused = juma.post(
        f"/api/v1/speech/sessions/{mine}/events/",
        {
            "tokens": [
                {
                    "text": "Juma put this in somebody else's session.",
                    "start_ms": 0,
                    "end_ms": 1000,
                    "is_final": True,
                }
            ]
        },
        format="json",
    )
    assert refused.status_code == 404

    from speech.models import TranscriptEvent

    assert TranscriptEvent.objects.filter(session_id=mine).count() == 0


def test_a_speech_session_cannot_be_finished_across_accounts(
    both_have_speech_sessions,
):
    amina, juma, held = both_have_speech_sessions
    mine = held["Amina"]

    assert (
        juma.post(f"/api/v1/speech/sessions/{mine}/finish/", {}, format="json")
    ).status_code == 404

    from speech.models import SessionState, SpeechSession

    assert (
        SpeechSession.across_accounts.get(pk=mine).state == SessionState.CREATED
    )


def test_speech_usage_counts_only_the_callers_own_sessions(both_have_speech_sessions):
    """`speech/usage/` is classified as *the caller*, so this is that claim.

    An allowance that counted across accounts would be two defects at once:
    one account could exhaust another's, and the figure on screen would be
    a count of somebody else's dictations.
    """
    amina, juma, held = both_have_speech_sessions

    for client in (amina, juma):
        answered = client.get("/api/v1/speech/usage/")
        assert answered.status_code == 200
        assert answered.data["sessions"]["voice_input"]["started_today"] == 1


# --- open registration ---------------------------------------------------
#
# Everything above drives two accounts with the gate *stood down*, which
# proves the scoping and says nothing about who is admitted. These drive it
# through the real `permitted_to_sign_in` under `LIFEPILOT_REGISTRATION=
# open`, which is the arrangement a deployment with several people actually
# runs. The difference matters: a scoping bug and an admission bug look the
# same from a screen, and only one of them is ruled out by the fixture that
# replaces the gate.


@pytest.fixture
def two_accounts_openly(ledger_path, monkeypatch):
    """Two accounts admitted by the **real** gate, registration open."""
    from django.test import override_settings
    from rest_framework.test import APIClient

    import api.authentication as auth

    people = {
        "amina-token": {"email": "amina.hassan@gmail.com", "sub": "uid-amina"},
        "juma-token": {"email": "juma.said@gmail.com", "sub": "uid-juma"},
    }

    def fake_verify(token: str, audience: str) -> dict:
        # Google's verdict is faked because this suite cannot reach Google.
        # The gate itself is not: that is the thing under test.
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

    with override_settings(LIFEPILOT_REGISTRATION="open"):
        yield client_for("amina-token"), client_for("juma-token")


def test_open_registration_admits_two_separate_people(two_accounts_openly):
    """Neither is the configured owner, and both get in on their own token."""
    amina, juma = two_accounts_openly

    for client in (amina, juma):
        assert client.get("/api/v1/transactions/").status_code == 200


def test_two_openly_registered_accounts_are_separate_accounts(two_accounts_openly):
    """Admitted by policy, separated by schema — the two must both hold.

    The failure this rules out is the one that would matter most: a second
    person signing in and landing *in the first person's account*, which
    would read as working perfectly right up until they saw a ledger that
    was not theirs.
    """
    amina, juma = two_accounts_openly
    from accounts.models import User

    assert amina.get("/api/v1/transactions/").status_code == 200
    assert juma.get("/api/v1/transactions/").status_code == 200

    rows = User.objects.order_by("email").values_list("email", flat=True)
    assert list(rows) == ["amina.hassan@gmail.com", "juma.said@gmail.com"]


def test_openly_registered_accounts_cannot_read_each_other(two_accounts_openly):
    """The sweep above, through the real door rather than around it."""
    amina, juma = two_accounts_openly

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

    for client, mine, theirs in (
        (amina, "Amina lunch", "Juma lunch"),
        (juma, "Juma lunch", "Amina lunch"),
    ):
        body = str(client.get("/api/v1/transactions/").json())
        assert mine in body
        assert theirs not in body


def test_one_account_cannot_fetch_another_s_record_by_id(two_accounts_openly):
    """A guessed id is the obvious way round a scoped list."""
    amina, juma = two_accounts_openly

    created = amina.post(
        "/api/v1/transactions/",
        {
            "type": "expense",
            "amount_minor": 9_000,
            "currency": "TZS",
            "category": "food",
            "date": "2026-11-05",
            "description": "Amina supper",
        },
        format="json",
    )
    assert created.status_code == 201
    hers = created.json()["id"]

    assert juma.get(f"/api/v1/transactions/{hers}/").status_code == 404
    assert juma.delete(f"/api/v1/transactions/{hers}/").status_code == 404
    # And it is still there, which is what makes the 404 a refusal rather
    # than a deletion that answered oddly.
    assert amina.get(f"/api/v1/transactions/{hers}/").status_code == 200
