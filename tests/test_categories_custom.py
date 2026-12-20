"""The categories an account invents for itself.

Release 2 Phase E2. The engine half of §2's *"configurable without
application code changes for every new category"*.

The test worth reading first is
`test_deleting_one_a_schedule_points_at_refiles_the_schedule_too`. The
proposal for this phase described the merge story as being about
transactions and budgets, and it was written before Phase C existed — so
a schedule left pointing at a deleted category would have gone on
generating transactions into something no picker offers, every month,
which is Phase E1's R99 arriving through a different door.

The second is `test_every_table_holding_a_category_is_classified`, which
is why that cannot happen again: the registry is held to the schema, so a
seventh table that starts carrying a category is counted the day it is
added rather than the day somebody notices.
"""

import re
from datetime import date
from pathlib import Path

import pytest

from lifepilot import categories, db, services

#: `db.py`'s source, for the registry gate. The same trick
#: `tests/test_dialect.py` uses, and for the same reason: the module is
#: the authority on what tables exist, and reading it catches a table the
#: day it is declared rather than the day somebody migrates.
DB_SOURCE = Path(db.__file__).read_text(encoding="utf-8")

OWNER = 1
OTHER = 2

CATEGORIES = "/api/v1/categories/"
CUSTOM = "/api/v1/categories/custom/"


def mine(ledger, label="Shule", kind="expense", owner=OWNER):
    return services.create_custom_category(
        ledger, owner_id=owner, kind=kind, label=label
    )


# --- the id ---------------------------------------------------------------


class TestTheId:
    """What a row carries when it is filed under one of these.

    The whole design rests on this: the id holds a slug of the label, so
    `label_for` reads it without a database — which is what makes the ten
    call sites that cannot reach one degrade to a readable word instead
    of showing `custom:7`.
    """

    @pytest.mark.parametrize(
        "label, expected",
        [
            ("Shule", "custom:shule"),
            ("Shule ya Juma", "custom:shule-ya-juma"),
            ("  Shule  ", "custom:shule"),
            ("Mama's shop", "custom:mama-s-shop"),
            ("Boda 2024", "custom:boda-2024"),
        ],
    )
    def test_the_id_is_a_slug_of_the_label(self, label, expected):
        assert categories.custom_id(label) == expected

    def test_a_label_with_nothing_in_it_has_no_id(self):
        """Which is why creating one is refused rather than given a number."""
        assert categories.custom_id("!!!") == ""
        assert categories.custom_id("   ") == ""

    def test_no_system_id_could_ever_collide(self):
        """So somebody may name their own category Food."""
        for shipped in categories.ALL:
            assert not categories.is_custom(shipped.id)

    def test_the_label_is_readable_without_the_account_s_list(self):
        """The property the whole design depends on.

        Not *exact* — the capitalisation of a multi-word label is lost —
        but readable, which is the difference between a degraded call
        site and a broken one.
        """
        assert categories.label_for("custom:shule", "expense") == "Shule"
        assert (
            categories.label_for("custom:shule-ya-juma", "expense")
            == "Shule Ya Juma"
        )

    def test_and_exact_with_it(self):
        one = categories.custom_category("Shule ya Juma", "expense")
        assert (
            categories.label_for("custom:shule-ya-juma", "expense", custom=[one])
            == "Shule ya Juma"
        )


# --- creating -------------------------------------------------------------


class TestCreating:
    def test_it_comes_back_as_an_ordinary_category(self, ledger):
        made = mine(ledger)

        assert made.id == "custom:shule"
        assert made.label == "Shule"
        assert made.kind == "expense"
        assert made.group == categories.CUSTOM_GROUP

    def test_it_joins_what_the_account_is_offered(self, ledger):
        made = mine(ledger)
        offered = categories.offered(
            "expense", custom=services.own_categories(ledger, owner_id=OWNER)
        )

        assert made.id in [one.id for one in offered]
        assert offered[-1].id == made.id, "the account's own come last"

    def test_but_not_what_the_shipped_list_offers(self, ledger):
        mine(ledger)

        assert "custom:shule" not in [one.id for one in categories.offered("expense")]

    def test_nor_another_account_s(self, ledger):
        mine(ledger, owner=OWNER)

        assert services.own_categories(ledger, owner_id=OTHER) == []


class TestRefusals:
    """Five, in the order a person hits them."""

    def test_a_name_with_no_letters_or_digits(self, ledger):
        with pytest.raises(categories.InvalidCategory) as refused:
            mine(ledger, label="!!!")

        assert refused.value.code == "category.custom.unreadable"
        assert refused.value.field == "label"

    def test_a_name_too_long_for_a_tile(self, ledger):
        with pytest.raises(categories.InvalidCategory) as refused:
            mine(ledger, label="x" * (categories.MAX_LABEL + 1))

        assert refused.value.code == "category.custom.too_long"

    def test_the_same_name_twice(self, ledger):
        mine(ledger, label="Shule")

        with pytest.raises(categories.InvalidCategory) as refused:
            mine(ledger, label="shule")

        assert refused.value.code == "category.custom.duplicate"

    def test_a_name_the_shipped_list_already_uses(self, ledger):
        """`custom:food` would not collide with `food`, and is still refused.

        Nothing would break — they are different ids — but two tiles
        reading *Food* is a worse outcome for the person looking at them
        than being told the name is taken.
        """
        with pytest.raises(categories.InvalidCategory) as refused:
            mine(ledger, label="Food")

        assert refused.value.code == "category.custom.duplicate"

    def test_a_name_matching_a_shipped_label_rather_than_an_id(self, ledger):
        """`utilities` is labelled *Power and water*, and that is taken too."""
        with pytest.raises(categories.InvalidCategory) as refused:
            mine(ledger, label="Power and water")

        assert refused.value.code == "category.custom.duplicate"

    def test_the_ceiling(self, ledger):
        for number in range(categories.MAX_CUSTOM):
            mine(ledger, label=f"Kundi {number}")

        with pytest.raises(categories.InvalidCategory) as refused:
            mine(ledger, label="One more")

        assert refused.value.code == "category.custom.limit"

    def test_the_two_sides_are_counted_separately(self, ledger):
        """The ceiling is per side, which the sentence says."""
        for number in range(categories.MAX_CUSTOM):
            mine(ledger, label=f"Kundi {number}")

        income = mine(ledger, label="Kundi 0", kind="income")
        assert income.id == "custom:kundi-0"

    def test_the_same_name_on_both_sides_is_two_categories(self, ledger):
        """Exactly as `other` is two categories, for the same reason."""
        expense = mine(ledger, label="Mradi", kind="expense")
        income = mine(ledger, label="Mradi", kind="income")

        assert expense.id == income.id
        assert expense.kind != income.kind


# --- using one ------------------------------------------------------------


class TestUsingOne:
    def test_a_transaction_can_be_filed_under_it(self, ledger):
        mine(ledger)

        made = services.create_transaction(
            ledger,
            kind="expense",
            amount_minor=90_000,
            description="School fees",
            category="custom:shule",
            date=date(2026, 12, 1),
            owner_id=OWNER,
        )
        stored = made[0] if isinstance(made, tuple) else made

        assert stored.category == "custom:shule"

    def test_so_can_a_budget(self, ledger):
        mine(ledger)

        plan = services.create_budget(
            ledger,
            kind="category",
            amount_minor=90_000,
            currency="TZS",
            category="custom:shule",
            month="2026-12",
            owner_id=OWNER,
        )

        assert plan.category == "custom:shule"

    def test_and_a_schedule(self, ledger):
        mine(ledger)

        view = services.create_schedule(
            ledger,
            kind="expense",
            name="School fees",
            category="custom:shule",
            amount_minor=90_000,
            currency="TZS",
            frequency="monthly",
            start_date=date(2026, 1, 15),
            owner_id=OWNER,
        )
        schedule = view.schedule if hasattr(view, "schedule") else view

        assert schedule.category == "custom:shule"

    def test_another_account_cannot_file_under_it(self, ledger):
        """The security property, and the reason validation needs the owner.

        A custom id is a **name**, not a row id, so `custom:shule` is
        guessable. What stops one account using another's category is
        that every write validates against the list belonging to the
        account doing the writing.
        """
        mine(ledger, owner=OWNER)

        with pytest.raises(Exception) as refused:
            services.create_transaction(
                ledger,
                kind="expense",
                amount_minor=90_000,
                description="School fees",
                category="custom:shule",
                date=date(2026, 12, 1),
                owner_id=OTHER,
            )

        assert getattr(refused.value, "code", "") == (
            "transaction.category.not_expense"
        )

    def test_nor_under_one_on_the_other_side(self, ledger):
        mine(ledger, label="Mradi", kind="income")

        with pytest.raises(Exception) as refused:
            services.create_transaction(
                ledger,
                kind="expense",
                amount_minor=1_000,
                description="x",
                category="custom:mradi",
                date=date(2026, 12, 1),
                owner_id=OWNER,
            )

        assert getattr(refused.value, "code", "") == (
            "transaction.category.not_expense"
        )


# --- deleting -------------------------------------------------------------


def a_transaction(ledger, category="custom:shule", owner=OWNER):
    return services.create_transaction(
        ledger,
        kind="expense",
        amount_minor=90_000,
        description="School fees",
        category=category,
        date=date(2026, 12, 1),
        owner_id=owner,
    )


class TestDeleting:
    def test_one_nothing_points_at_just_goes(self, ledger):
        mine(ledger)

        removal = services.delete_custom_category(ledger, 1, owner_id=OWNER)

        assert removal is not None
        assert removal.moved == {}
        assert services.own_categories(ledger, owner_id=OWNER) == []

    def test_one_with_rows_is_refused_with_the_count(self, ledger):
        mine(ledger)
        a_transaction(ledger)
        a_transaction(ledger)

        with pytest.raises(categories.InvalidCategory) as refused:
            services.delete_custom_category(ledger, 1, owner_id=OWNER)

        assert refused.value.code == "category.custom.in_use"
        assert refused.value.params["count"] == 2
        assert refused.value.params["label"] == "Shule"

    def test_and_the_category_survives_the_refusal(self, ledger):
        mine(ledger)
        a_transaction(ledger)

        with pytest.raises(categories.InvalidCategory):
            services.delete_custom_category(ledger, 1, owner_id=OWNER)

        assert [one.id for one in services.own_categories(ledger, owner_id=OWNER)] == [
            "custom:shule"
        ]

    def test_a_refile_moves_the_rows_and_then_deletes(self, ledger):
        mine(ledger)
        a_transaction(ledger)

        removal = services.delete_custom_category(
            ledger, 1, owner_id=OWNER, refile_to="education"
        )

        assert removal.moved == {"transactions": 1}
        assert removal.total_moved == 1
        assert services.own_categories(ledger, owner_id=OWNER) == []

        rows = db.list_transactions(ledger, owner_id=OWNER)
        assert [row.category for row in rows] == ["education"]

    def test_deleting_one_a_schedule_points_at_refiles_the_schedule_too(
        self, ledger
    ):
        """The one the proposal for this phase would have missed.

        A transaction pointing at a category that no longer exists is a
        row with an odd label. An **active schedule** pointing at one goes
        on writing such rows, every month, for as long as it is active —
        so the registry has to reach it, and this is the test that says
        it does.
        """
        mine(ledger)
        services.create_schedule(
            ledger,
            kind="expense",
            name="School fees",
            category="custom:shule",
            amount_minor=90_000,
            currency="TZS",
            frequency="monthly",
            start_date=date(2026, 1, 15),
            owner_id=OWNER,
        )

        removal = services.delete_custom_category(
            ledger, 1, owner_id=OWNER, refile_to="education"
        )

        assert removal.moved == {"recurring_schedules": 1}

        schedules = db.list_recurring_schedules(ledger, owner_id=OWNER)
        assert [one.category for one in schedules] == ["education"]

    def test_a_refile_to_nowhere_is_refused(self, ledger):
        mine(ledger)
        a_transaction(ledger)

        with pytest.raises(Exception) as refused:
            services.delete_custom_category(
                ledger, 1, owner_id=OWNER, refile_to="not-a-category"
            )

        assert "category" in getattr(refused.value, "field", "")

    def test_a_refile_into_the_category_being_deleted_is_refused(self, ledger):
        """Otherwise the rows would be left pointing at nothing."""
        mine(ledger)
        a_transaction(ledger)

        with pytest.raises(Exception):
            services.delete_custom_category(
                ledger, 1, owner_id=OWNER, refile_to="custom:shule"
            )

    def test_another_account_s_category_is_not_found(self, ledger):
        mine(ledger, owner=OWNER)

        assert services.delete_custom_category(ledger, 1, owner_id=OTHER) is None
        assert len(services.own_categories(ledger, owner_id=OWNER)) == 1

    def test_a_refile_touches_nobody_else_s_rows(self, ledger):
        """Two accounts, the same category name, one deletion."""
        mine(ledger, owner=OWNER)
        mine(ledger, owner=OTHER)
        a_transaction(ledger, owner=OWNER)
        a_transaction(ledger, owner=OTHER)

        services.delete_custom_category(
            ledger, 1, owner_id=OWNER, refile_to="education"
        )

        theirs = db.list_transactions(ledger, owner_id=OTHER)
        assert [row.category for row in theirs] == ["custom:shule"]


# --- the storage guard ----------------------------------------------------


class TestTheIndex:
    """The uniqueness rule, driven past the service that also enforces it.

    Phase B's lesson, applied: `services.create_custom_category` refuses a
    duplicate before the database ever sees one, so a test that goes
    through the service **cannot tell** whether the unique index exists.
    Removing it would change nothing that any other test in this file can
    see — and the index is what protects a ledger written by a second
    writer, a future CLI command, or a bug in the service.
    """

    def test_the_same_slug_twice_is_refused_by_the_database(self, ledger):
        db.add_custom_category(
            ledger, owner_id=OWNER, kind="expense", slug="shule", label="Shule"
        )

        with pytest.raises(Exception) as refused:
            db.add_custom_category(
                ledger,
                owner_id=OWNER,
                kind="expense",
                slug="shule",
                label="Shule Tofauti",
            )

        assert "unique" in str(refused.value).lower()

    def test_but_the_other_side_of_the_ledger_is_a_different_category(self, ledger):
        db.add_custom_category(
            ledger, owner_id=OWNER, kind="expense", slug="mradi", label="Mradi"
        )
        db.add_custom_category(
            ledger, owner_id=OWNER, kind="income", slug="mradi", label="Mradi"
        )

        assert len(db.list_custom_categories(ledger, owner_id=OWNER)) == 2

    def test_and_so_is_another_account_s(self, ledger):
        db.add_custom_category(
            ledger, owner_id=OWNER, kind="expense", slug="shule", label="Shule"
        )
        db.add_custom_category(
            ledger, owner_id=OTHER, kind="expense", slug="shule", label="Shule"
        )

        assert len(db.list_custom_categories(ledger, owner_id=OWNER)) == 1
        assert len(db.list_custom_categories(ledger, owner_id=OTHER)) == 1


# --- the registry ---------------------------------------------------------


class TestTheRegistry:
    def test_every_table_holding_a_category_is_classified(self):
        """A seventh table must not inherit silence.

        `uploads.TICKETED`'s shape, and for the same reason: the registry
        decides what a deletion counts and re-files, so a table that
        starts carrying a category and is in neither list would quietly
        keep rows pointing at something that no longer exists.

        It reads `db.py`'s **own CREATE TABLE statements** rather than a
        migrated database, the way `test_dialect.py` does — so a table
        declared with a category column fails this the moment it is
        written, which is before anybody has a database with it in.
        """
        counted = {table for table, _ in db.CATEGORY_HOLDERS}
        classified = (
            counted
            | set(db.CATEGORY_HOLDERS_DEAD)
            # Release 2 Phase I. A third reason a table can hold a column
            # called `category` and not be one of these: the word means
            # something else there. See the registry's own note.
            | set(db.CATEGORY_HOLDERS_UNRELATED)
        )

        holding = set()
        for statement in re.finditer(
            r"CREATE TABLE (?:IF NOT EXISTS )?(\w+) \(([^;]*?)\)\s*\"\"\"",
            DB_SOURCE,
            re.S,
        ):
            table, body = statement.group(1), statement.group(2)
            if table == "custom_categories":
                continue
            for line in body.splitlines():
                word = line.strip().split(" ")[0] if line.strip() else ""
                if "categor" in word:
                    holding.add(table)

        assert holding, "could not read the schema out of db.py"
        assert holding <= classified, sorted(holding - classified)

    def test_nothing_deletable_can_collide_with_an_asset_category(self):
        """The reason `CATEGORY_HOLDERS_UNRELATED` is safe, checked.

        The note there first claimed the two vocabularies were disjoint.
        They are not — `other` is a spending category, an asset category
        **and** a liability category, and this test said so on its first
        run.

        What actually protects those rows is narrower: only an account's
        own categories can be deleted, and every one of their ids begins
        `custom:`. So the property to hold is that no asset or liability
        category ever could, which is what `refile_category` relies on
        without saying.
        """
        from lifepilot import categories, positions

        deletable_prefix = categories.CUSTOM_PREFIX
        for category in (
            *positions.ASSET_CATEGORIES,
            *positions.LIABILITY_CATEGORIES,
        ):
            assert not category.startswith(deletable_prefix), category

    def test_and_the_registry_names_real_columns(self, ledger):
        for table, column in db.CATEGORY_HOLDERS:
            held = ledger.dialect.table_columns(ledger, table)
            assert column in held, (table, column)


# --- over HTTP ------------------------------------------------------------


class TestOverHttp:
    def test_create_list_delete(self, api):
        created = api.post(CUSTOM, {"type": "expense", "label": "Shule"}, format="json")
        assert created.status_code == 201
        body = created.json()
        assert body["category"] == "custom:shule"
        assert body["label"] == "Shule"
        assert body["type"] == "expense"

        listed = api.get(CUSTOM).json()["results"]
        assert [row["category"] for row in listed] == ["custom:shule"]

        removed = api.delete(f"{CUSTOM}{body['id']}/")
        assert removed.status_code == 200
        assert removed.json()["moved_total"] == 0
        assert api.get(CUSTOM).json()["results"] == []

    def test_the_catalogue_carries_it(self, api):
        api.post(CUSTOM, {"type": "expense", "label": "Shule"}, format="json")

        results = api.get(CATEGORIES).json()["results"]
        ours = [row for row in results if row["custom"]]

        assert [row["id"] for row in ours] == ["custom:shule"]
        assert ours[0]["group"] == "mine"
        assert all(row["custom"] is False for row in results if row["id"] == "food")

    def test_a_refusal_is_keyed_on_the_field(self, api):
        api.post(CUSTOM, {"type": "expense", "label": "Shule"}, format="json")

        again = api.post(CUSTOM, {"type": "expense", "label": "shule"}, format="json")

        assert again.status_code == 400
        assert "label" in again.json()

    def test_and_is_written_in_the_language_that_asked(self, api):
        api.post(CUSTOM, {"type": "expense", "label": "Shule"}, format="json")

        again = api.post(
            CUSTOM,
            {"type": "expense", "label": "shule"},
            format="json",
            HTTP_ACCEPT_LANGUAGE="sw",
        )

        assert "Una kundi" in again.json()["label"][0]

    def test_deleting_one_in_use_takes_two_requests(self, api):
        created = api.post(
            CUSTOM, {"type": "expense", "label": "Shule"}, format="json"
        ).json()
        api.post(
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

        refused = api.delete(f"{CUSTOM}{created['id']}/")
        assert refused.status_code == 400
        assert "1" in refused.json()["category"][0]

        done = api.delete(
            f"{CUSTOM}{created['id']}/", {"refile_to": "education"}, format="json"
        )
        assert done.status_code == 200
        assert done.json()["moved"] == {"transactions": 1}

    def test_the_destination_may_come_in_the_query_string(self, api):
        created = api.post(
            CUSTOM, {"type": "expense", "label": "Shule"}, format="json"
        ).json()
        api.post(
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

        done = api.delete(f"{CUSTOM}{created['id']}/?refile_to=education")

        assert done.status_code == 200
        assert done.json()["moved_total"] == 1

    def test_a_category_that_is_not_this_account_s_is_404(self, api):
        assert api.delete(f"{CUSTOM}99/").status_code == 404

    def test_a_refile_is_on_the_trail_and_a_bare_delete_is_not(self, api):
        from audit.models import AuditEntry

        first = api.post(
            CUSTOM, {"type": "expense", "label": "Shule"}, format="json"
        ).json()
        api.delete(f"{CUSTOM}{first['id']}/")

        assert not AuditEntry.objects.filter(
            event="category_refiled"
        ).exists(), "nothing moved, so nothing happened to anybody's records"

        second = api.post(
            CUSTOM, {"type": "expense", "label": "Kundi"}, format="json"
        ).json()
        api.post(
            "/api/v1/transactions/",
            {
                "type": "expense",
                "amount_minor": 1_000,
                "description": "x",
                "category": "custom:kundi",
                "date": "2026-12-01",
            },
            format="json",
        )
        api.delete(
            f"{CUSTOM}{second['id']}/", {"refile_to": "education"}, format="json"
        )

        assert AuditEntry.objects.filter(event="category_refiled").exists()
