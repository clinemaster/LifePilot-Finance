from datetime import date

from lifepilot import db
from lifepilot.models import Budget, Rule, Transaction

#: The account every record in these tests belongs to.
#:
#: Ownership is a required argument since Phase 1B step 5 (Rule 5), so a
#: test has to name an owner like any other caller. One named constant
#: rather than a bare 1 at two hundred call sites, and the cross-account
#: tests in `test_isolation.py` pass their own ids instead.
OWNER = 1



def _tx(day=1, desc="Coffee", cents=-540, **kw):
    return Transaction(date=date(2026, 11, day), description=desc, amount_cents=cents, **kw)


def test_add_and_list(conn):
    assert db.add_transaction(conn, _tx(), owner_id=OWNER) is not None
    txs = db.list_transactions(conn, owner_id=OWNER)
    assert len(txs) == 1
    assert txs[0].description == "Coffee"
    assert txs[0].amount_cents == -540


def test_duplicate_is_skipped(conn):
    assert db.add_transaction(conn, _tx(), owner_id=OWNER) is not None
    assert db.add_transaction(conn, _tx(), owner_id=OWNER) is None
    assert len(db.list_transactions(conn, owner_id=OWNER)) == 1


def test_bulk_insert_counts_duplicates(conn):
    inserted, skipped = db.add_transactions(conn, [_tx(1), _tx(1), _tx(2)], owner_id=OWNER)
    assert (inserted, skipped) == (2, 1)


def test_list_filters(conn):
    db.add_transactions(conn,
        [
            _tx(1, "Rent", -115000, category="housing"),
            _tx(5, "Tesco", -8235, category="groceries", account="visa"),
            _tx(20, "Salary", 320000, category="income"),
        ], owner_id=OWNER)
    assert len(db.list_transactions(conn, category="groceries", owner_id=OWNER)) == 1
    assert len(db.list_transactions(conn, account="visa", owner_id=OWNER)) == 1
    assert len(db.list_transactions(conn, start="2026-11-04", end="2026-11-10",
                                    owner_id=OWNER)) == 1
    assert len(db.list_transactions(conn, search="esc", owner_id=OWNER)) == 1
    assert len(db.list_transactions(conn, limit=2, owner_id=OWNER)) == 2


def test_list_is_newest_first(conn):
    db.add_transactions(conn, [_tx(1, "First"), _tx(9, "Last")], owner_id=OWNER)
    assert [tx.description for tx in db.list_transactions(conn,
                                                          owner_id=OWNER)] == ["Last", "First"]


def test_set_category_and_delete(conn):
    tx_id = db.add_transaction(conn, _tx(), owner_id=OWNER)
    assert db.set_category(conn, tx_id, "dining", owner_id=OWNER)
    assert db.list_transactions(conn, owner_id=OWNER)[0].category == "dining"
    assert db.delete_transaction(conn, tx_id, owner_id=OWNER)
    assert db.list_transactions(conn, owner_id=OWNER) == []


def test_missing_rows_report_false(conn):
    assert not db.set_category(conn, 999, "dining", owner_id=OWNER)
    assert not db.delete_transaction(conn, 999, owner_id=OWNER)
    assert not db.delete_rule(conn, 999, owner_id=OWNER)
    assert not db.delete_budget(conn, "nope", owner_id=OWNER)


def test_rules_crud(conn):
    rule_id = db.add_rule(conn, Rule(pattern="tesco", category="groceries"), owner_id=OWNER)
    assert rule_id is not None
    assert db.add_rule(conn, Rule(pattern="tesco", category="groceries"),
                       owner_id=OWNER) is None
    assert [r.pattern for r in db.list_rules(conn, owner_id=OWNER)] == ["tesco"]
    assert db.delete_rule(conn, rule_id, owner_id=OWNER)
    assert db.list_rules(conn, owner_id=OWNER) == []


def test_rules_listed_by_priority(conn):
    db.add_rule(conn, Rule(pattern="late", category="b", priority=200), owner_id=OWNER)
    db.add_rule(conn, Rule(pattern="early", category="a", priority=10), owner_id=OWNER)
    assert [r.pattern for r in db.list_rules(conn, owner_id=OWNER)] == ["early", "late"]


def test_budget_set_is_upsert(conn):
    db.set_budget(conn, Budget(category="groceries", monthly_cents=40000), owner_id=OWNER)
    db.set_budget(conn, Budget(category="groceries", monthly_cents=45000), owner_id=OWNER)
    budgets = db.list_budgets(conn, owner_id=OWNER)
    assert len(budgets) == 1
    assert budgets[0].monthly_cents == 45000
