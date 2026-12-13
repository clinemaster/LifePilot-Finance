from datetime import date

from lifepilot import categories, categorize, db
from lifepilot.models import UNCATEGORIZED, Rule, Transaction

#: The account every record in these tests belongs to.
#:
#: Ownership is a required argument since Phase 1B step 5 (Rule 5), so a
#: test has to name an owner like any other caller. One named constant
#: rather than a bare 1 at two hundred call sites, and the cross-account
#: tests in `test_isolation.py` pass their own ids instead.
OWNER = 1



def test_substring_match_is_case_insensitive():
    rules = [Rule(pattern="tesco", category="groceries", id=1)]
    assert categorize.categorize("TESCO SUPERMARKET 4417", rules) == "groceries"


def test_no_match_is_uncategorized():
    rules = [Rule(pattern="tesco", category="groceries", id=1)]
    assert categorize.categorize("Unknown merchant", rules) == UNCATEGORIZED


def test_regex_rule():
    rules = [Rule(pattern=r"uber\s*eats", category="dining", is_regex=True, id=1)]
    assert categorize.categorize("UBER EATS 1234", rules) == "dining"
    assert categorize.categorize("UBER TRIP 1234", rules) == UNCATEGORIZED


def test_lower_priority_number_wins():
    rules = [
        Rule(pattern="uber", category="transport", priority=100, id=1),
        Rule(pattern="uber eats", category="dining", priority=10, id=2),
    ]
    assert categorize.categorize("UBER EATS 99", rules) == "dining"


def test_broken_regex_does_not_crash():
    rules = [
        Rule(pattern="[unclosed", category="bad", is_regex=True, priority=1, id=1),
        Rule(pattern="coffee", category="dining", priority=2, id=2),
    ]
    assert categorize.categorize("Blue Bottle Coffee", rules) == "dining"


def test_seed_default_rules_is_idempotent(conn):
    first = categorize.seed_default_rules(conn, owner_id=OWNER)
    assert first == len(categorize.DEFAULT_RULES)
    assert categorize.seed_default_rules(conn, owner_id=OWNER) == 0


def test_apply_rules_fills_uncategorized(conn):
    categorize.seed_default_rules(conn, owner_id=OWNER)
    db.add_transactions(
        conn,
        [
            Transaction(
                date=date(2026, 11, 2),
                description="LUKU TOKEN 4417",
                amount_cents=-8235,
            ),
            Transaction(date=date(2026, 11, 3), description="Mystery", amount_cents=-1000),
        ],
     owner_id=OWNER)
    assert categorize.apply_rules(conn, owner_id=OWNER) == 1
    categories = {tx.description: tx.category for tx in db.list_transactions(conn,
                                                                             owner_id=OWNER)}
    assert categories["LUKU TOKEN 4417"] == "utilities"
    assert categories["Mystery"] == UNCATEGORIZED


def test_apply_rules_leaves_manual_categories_alone(conn):
    db.add_rule(conn, Rule(pattern="tesco", category="groceries"), owner_id=OWNER)
    tx_id = db.add_transaction(
        conn,
        Transaction(
            date=date(2026, 11, 2),
            description="TESCO 441",
            amount_cents=-8235,
            category="gifts",
        ),
     owner_id=OWNER)
    assert categorize.apply_rules(conn, owner_id=OWNER) == 0
    assert db.list_transactions(conn, owner_id=OWNER)[0].category == "gifts"
    # --all overrides the manual choice.
    assert categorize.apply_rules(conn, only_uncategorized=False, owner_id=OWNER) == 1
    assert db.list_transactions(conn, owner_id=OWNER)[0].category == "groceries"
    assert tx_id is not None


def test_apply_rules_without_rules_is_a_noop(conn):
    db.add_transaction(
        conn,
        Transaction(date=date(2026, 11, 2), description="TESCO", amount_cents=-100),
        owner_id=OWNER,
    )
    assert categorize.apply_rules(conn, owner_id=OWNER) == 0


class TestTheStarterRulesFitTheCountry:
    """The seeded ruleset is for Tanzania, and assigns real categories.

    It used to do neither. It matched Tesco, Aldi, Lidl, council tax and
    DoorDash — in an app whose market is Dar es Salaam — and assigned
    `groceries`, `dining`, `utilities`, `subscriptions`, `insurance`,
    `income` and `cash`, none of which `categories.ALL` has ever
    contained. An imported statement therefore filled with categories
    the app could not name, the budget screen could not measure, and
    the reports screen showed as a raw id.
    """

    def test_every_category_it_assigns_exists(self):
        from lifepilot import categories

        # `transfers` is the one that is not a category: `reports.py`
        # excludes it from every total, because money moved between your
        # own holdings was never spent.
        known = {category.id for category in categories.ALL} | {"transfers"}
        assigned = {category for _, category in categorize.DEFAULT_RULES}

        assert assigned - known == set()

    def test_it_knows_what_people_here_actually_pay(self, conn):
        categorize.seed_default_rules(conn, owner_id=OWNER)
        rules = db.list_rules(conn, owner_id=OWNER)

        for description, expected in (
            # Release 2 Phase E re-pointed the twenty patterns that
            # used to say `bills`, because that category is retired
            # and a seeded rule pointing at it would file an import
            # under something no picker offers.
            ("LUKU TOKEN 1234567", "utilities"),
            ("Malipo ya DAWASA", "utilities"),
            ("VODACOM BUNDLE", "internet"),
            ("NHIF contribution", "health"),
            ("Mama Lishe lunch", "food"),
            ("Daladala to Posta", "transport"),
            ("BAJAJI mjini", "transport"),
            ("Boda boda", "transport"),
            ("Nauli ya mwendokasi", "transport"),
            ("Ada ya shule - Term 2", "education"),
            ("Muhimbili consultation", "health"),
            ("Mshahara Novemba", "salary"),
            ("Kariakoo", "shopping"),
        ):
            assert categorize.categorize(description, rules) == expected, description

    def test_and_still_knows_what_everybody_pays(self, conn):
        """A Tanzanian with a Netflix account is not an edge case."""
        categorize.seed_default_rules(conn, owner_id=OWNER)
        rules = db.list_rules(conn, owner_id=OWNER)

        for description, expected in (
            ("NETFLIX.COM", "entertainment"),
            ("UBER TRIP 8821", "transport"),
            ("Monthly rent", "housing"),
            ("ATM WITHDRAWAL", "transfers"),
        ):
            assert categorize.categorize(description, rules) == expected, description

    def test_a_specific_rule_beats_the_general_one_it_sits_inside(self, conn):
        """Order is behaviour, and this is the part that breaks silently.

        Seeded rules share a priority, so `match_rule` breaks the tie on
        id — insertion order. Put "duka" above "duka la dawa" and every
        pharmacy becomes a shop, with nothing to say so.
        """
        categorize.seed_default_rules(conn, owner_id=OWNER)
        rules = db.list_rules(conn, owner_id=OWNER)

        for description, expected in (
            ("Duka la dawa Kariakoo", "health"),
            ("Duka la vyakula", "food"),
            ("Duka la nguo", "shopping"),
            ("Azam Marine ferry", "transport"),
            ("AZAM TV monthly", "internet"),
            ("Bima ya afya", "health"),
            ("Bima ya gari", "insurance"),
        ):
            assert categorize.categorize(description, rules) == expected, description

    def test_nothing_it_does_not_know_is_guessed_at(self, conn):
        categorize.seed_default_rules(conn, owner_id=OWNER)
        rules = db.list_rules(conn, owner_id=OWNER)

        assert categorize.categorize("Something nobody wrote a rule for", rules) == (
            UNCATEGORIZED
        )


def test_no_seeded_rule_files_into_a_category_nobody_can_pick():
    """A seeded rule pointing at a retired category is an invisible mess.

    This is the defect Release 2 Phase E shipped and then fixed, and it
    was found by probing rather than by a test -- which is why this exists
    now. Retiring `bills` left the twenty keyword patterns that fed it
    pointing at it, so every new account's first CSV import filed its
    electricity and its airtime under a category no picker offers:
    correct in the database, unreachable in the app, and silent.

    Appending replacement rules could not have fixed it either, because
    `match_rule` breaks ties on insertion order and the originals come
    first. They had to move in place.

    `transfers` is the one deliberate exception and not an oversight:
    transfers are excluded from every report by design, so that category
    exists to be matched and never to be chosen.
    """
    offered = {c.id for c in categories.offered("expense")}
    offered |= {c.id for c in categories.offered("income")}
    offered.add("transfers")

    stray = sorted(
        {
            category
            for _pattern, category in categorize.DEFAULT_RULES
            if category not in offered
        }
    )

    assert not stray, (
        f"seeded rules file into {stray}, which no picker offers -- "
        "re-point them in place; appending cannot win on precedence"
    )
