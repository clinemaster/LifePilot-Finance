"""Transactions reaching the books: the seven events, and what happens after.

Release 2 Phase J, §3 to §7. Driven through `services` against a real
database rather than through `positions` alone, because what this phase
added is the **relationship** between two tables — a transaction and the
entries it implies — and that is not a thing a pure function can be wrong
about.

`tests/test_positions.py` holds the accounting itself as tables of cases;
this holds that the right table is reached with the right accounts, that
it is reached once, and that it is unreached again when the transaction
changes.
"""

from __future__ import annotations

from datetime import date

import pytest

from lifepilot import db, exchange, positions, reports, services
from lifepilot.models import Transaction

OWNER = 1
OTHER = 7

TODAY = date(2026, 12, 20)


@pytest.fixture
def conn(tmp_path):
    made = db.connect(tmp_path / "books.db")
    db.assign_owner(made, OWNER)
    yield made
    made.close()


def an_account(conn, *, name="CRDB current", currency="TZS", opening=1_000_000,
                kind="bank", owner=OWNER, opened="2026-01-01") -> dict:
    return services.create_financial_account(
        conn,
        name=name,
        account_type=kind,
        institution="",
        currency=currency,
        opened_on=opened,
        opening_balance_minor=opening,
        owner_id=owner,
    )


def a_loan(conn, *, outstanding=10_000_000, owner=OWNER) -> dict:
    return services.create_liability(
        conn,
        name="NMB home loan",
        category="bank_loan",
        lender="NMB",
        currency="TZS",
        original_minor=20_000_000,
        outstanding_minor=outstanding,
        opened_on="2026-01-01",
        interest_rate_bp=1_550,
        owner_id=owner,
    )


def an_asset(conn, *, value=20_000_000, owner=OWNER) -> dict:
    return services.create_asset(
        conn,
        name="Toyota Noah",
        category="vehicle",
        currency="TZS",
        value_minor=value,
        valued_on="2026-01-01",
        owner_id=owner,
    )


def a_transaction(conn, *, owner=OWNER, **overrides) -> Transaction:
    body = {
        "kind": "expense",
        "amount_minor": 120_000,
        "date": "2026-03-10",
        "currency": "TZS",
        "category": "food",
        "description": "Groceries",
    }
    body.update(overrides)
    stored, _ = services.create_transaction(conn, owner_id=owner, **body)
    return stored


def balance_of(conn, account: dict, *, owner=OWNER) -> int:
    return services.financial_account(conn, account["id"], owner_id=owner)[
        "current_balance_minor"
    ]


def sources(conn, *, owner=OWNER) -> list[str]:
    found = services.position_history(conn, owner_id=owner)
    return [entry["source"] for entry in found["entries"]]


# --- §3: the seven events -------------------------------------------------


class TestIncome:
    def test_the_account_grows_and_the_category_records_it(self, conn):
        account = an_account(conn)

        a_transaction(
            conn,
            kind="income",
            amount_minor=500_000,
            category="salary",
            description="March salary",
            financial_account_id=account["id"],
        )

        assert balance_of(conn, account) == 1_500_000
        assert sources(conn)[0] == positions.INCOME_RECEIVED

    def test_it_posts_against_the_category_and_not_against_equity(self, conn):
        """An opening balance credits equity; income credits income.

        The difference is the whole of §2 of Phase 1 read forward: money
        that arrived *is* earnings, and money that was already there is
        not.
        """
        account = an_account(conn)
        a_transaction(
            conn,
            kind="income",
            amount_minor=500_000,
            category="salary",
            financial_account_id=account["id"],
        )

        entry = services.position_history(conn, owner_id=OWNER)["entries"][0]
        names = {line["ledger_account_name"] for line in entry["lines"]}

        assert positions.category_account_key(positions.INCOME, "salary") in names
        assert positions.OPENING_BALANCES not in names


class TestExpenses:
    def test_the_account_falls_and_the_category_records_it(self, conn):
        account = an_account(conn)

        a_transaction(conn, financial_account_id=account["id"])

        assert balance_of(conn, account) == 880_000
        assert sources(conn)[0] == positions.EXPENSE_PAID

    def test_the_expense_side_is_the_debit_side(self, conn):
        """The pairing people misremember, held where it would be wrong.

        `Dr Expense / Cr Cash`. An expense posted on the credit side would
        balance the entry and leave every report of spending negative.
        """
        account = an_account(conn)
        a_transaction(conn, financial_account_id=account["id"])

        entry = services.position_history(conn, owner_id=OWNER)["entries"][0]
        expense = next(
            line
            for line in entry["lines"]
            if line["classification"] == positions.EXPENSE
        )

        assert expense["debit_minor"] == 120_000
        assert expense["credit_minor"] == 0


class TestTransfers:
    def test_the_source_falls_and_the_destination_grows(self, conn):
        source = an_account(conn, name="Cash", kind="cash", opening=2_000_000)
        destination = an_account(conn, name="Bank", opening=5_000_000)

        a_transaction(
            conn,
            amount_minor=300_000,
            description="To the bank",
            financial_account_id=source["id"],
            counterpart_kind="account",
            counterpart_id=destination["id"],
        )

        assert balance_of(conn, source) == 1_700_000
        assert balance_of(conn, destination) == 5_300_000
        assert sources(conn)[0] == positions.TRANSFER

    def test_either_spelling_is_the_same_transfer(self, conn):
        """Recorded as money leaving, or as money arriving.

        A person moving money thinks of it from one end or the other, and
        both are true. The sign says which end this row is, and the two
        lines come out the same way round either way.
        """
        cash = an_account(conn, name="Cash", kind="cash", opening=2_000_000)
        bank = an_account(conn, name="Bank", opening=0)

        a_transaction(
            conn,
            kind="income",
            amount_minor=300_000,
            category="other",
            financial_account_id=bank["id"],
            counterpart_kind="account",
            counterpart_id=cash["id"],
        )

        assert balance_of(conn, cash) == 1_700_000
        assert balance_of(conn, bank) == 300_000

    def test_it_is_neither_income_nor_an_expense_in_any_report(self, conn):
        """§3's own emphasis, and the hole it closed.

        Before this phase the only thing excluding a transfer was the
        `transfers` category -- which `categories.for_kind` has never
        offered, so no transfer recorded in the app was ever filed under
        it. Both sides of somebody's month counted money that never left
        their own hands.
        """
        source = an_account(conn, name="Cash", kind="cash", opening=2_000_000)
        destination = an_account(conn, name="Bank", opening=0)

        a_transaction(
            conn,
            amount_minor=300_000,
            financial_account_id=source["id"],
            counterpart_kind="account",
            counterpart_id=destination["id"],
        )

        found = reports.summary(conn, owner_id=OWNER)
        assert found.income_cents == 0
        assert found.expense_cents == 0

    def test_a_transfer_to_the_same_account_is_refused(self, conn):
        account = an_account(conn)

        with pytest.raises(positions.InvalidPosition) as raised:
            a_transaction(
                conn,
                amount_minor=100,
                financial_account_id=account["id"],
                counterpart_kind="account",
                counterpart_id=account["id"],
            )

        assert raised.value.code == "position.account.same"


class TestLoans:
    def test_a_disbursement_increases_the_account_and_the_debt(self, conn):
        account = an_account(conn, opening=0)
        loan = a_loan(conn, outstanding=0)

        a_transaction(
            conn,
            kind="income",
            amount_minor=1_000_000,
            category="other",
            description="Loan advanced",
            financial_account_id=account["id"],
            counterpart_kind="liability",
            counterpart_id=loan["id"],
        )

        assert balance_of(conn, account) == 1_000_000
        assert services.liability(conn, loan["id"], owner_id=OWNER)[
            "outstanding_minor"
        ] == 1_000_000
        assert sources(conn)[0] == positions.LOAN_DISBURSEMENT

    def test_borrowed_money_does_not_move_net_worth(self, conn):
        """The reason §3 says *do not classify the loan proceeds as income*.

        A million more in the bank and a million more owed leaves somebody
        exactly where they were. Recorded as income it would inflate a
        month's earnings and a savings rate and leave the debt invisible.
        """
        account = an_account(conn, opening=0)
        loan = a_loan(conn, outstanding=0)
        before = services.financial_position(conn, owner_id=OWNER)["totals"]

        a_transaction(
            conn,
            kind="income",
            amount_minor=1_000_000,
            category="other",
            financial_account_id=account["id"],
            counterpart_kind="liability",
            counterpart_id=loan["id"],
        )

        after = services.financial_position(conn, owner_id=OWNER)["totals"][0]
        assert before[0]["net_worth_minor"] == after["net_worth_minor"] == 0
        assert reports.summary(conn, owner_id=OWNER).income_cents == 0

    def test_a_repayment_splits_principal_from_interest(self, conn):
        """§3, both halves of one requirement.

        240,000 paid of which 40,000 is interest leaves somebody 240,000
        poorer in cash, 200,000 less in debt and 40,000 worse off. Post it
        all as an expense and the debt never falls; post it all against the
        debt and the interest disappears.
        """
        account = an_account(conn, opening=1_000_000)
        loan = a_loan(conn, outstanding=10_000_000)

        a_transaction(
            conn,
            amount_minor=240_000,
            category="loans",
            description="Instalment",
            financial_account_id=account["id"],
            counterpart_kind="liability",
            counterpart_id=loan["id"],
            interest_minor=40_000,
        )

        assert balance_of(conn, account) == 760_000
        assert services.liability(conn, loan["id"], owner_id=OWNER)[
            "outstanding_minor"
        ] == 9_800_000

        entry = services.position_history(conn, owner_id=OWNER)["entries"][0]
        assert entry["source"] == positions.LOAN_REPAYMENT
        assert len(entry["lines"]) == 3

    def test_the_interest_is_an_expense_and_the_principal_is_not(self, conn):
        account = an_account(conn, opening=1_000_000)
        loan = a_loan(conn)

        a_transaction(
            conn,
            amount_minor=240_000,
            category="loans",
            financial_account_id=account["id"],
            counterpart_kind="liability",
            counterpart_id=loan["id"],
            interest_minor=40_000,
        )

        entry = services.position_history(conn, owner_id=OWNER)["entries"][0]
        by_class = {
            line["classification"]: line["debit_minor"] for line in entry["lines"]
        }

        assert by_class[positions.EXPENSE] == 40_000
        assert by_class[positions.LIABILITY] == 200_000

    def test_a_repayment_with_no_interest_posts_two_lines(self, conn):
        """An interest-free family loan, or a split nobody made.

        The honest answer is two lines rather than a third valued at zero
        -- which `positions.balanced` would refuse anyway.
        """
        account = an_account(conn, opening=1_000_000)
        loan = a_loan(conn)

        a_transaction(
            conn,
            amount_minor=200_000,
            category="loans",
            financial_account_id=account["id"],
            counterpart_kind="liability",
            counterpart_id=loan["id"],
        )

        entry = services.position_history(conn, owner_id=OWNER)["entries"][0]
        assert len(entry["lines"]) == 2

    def test_interest_larger_than_the_payment_is_refused(self, conn):
        account = an_account(conn, opening=1_000_000)
        loan = a_loan(conn)

        with pytest.raises(positions.InvalidPosition) as raised:
            a_transaction(
                conn,
                amount_minor=200_000,
                category="loans",
                financial_account_id=account["id"],
                counterpart_kind="liability",
                counterpart_id=loan["id"],
                interest_minor=300_000,
            )

        assert raised.value.code == "position.interest.over_payment"


class TestAssets:
    def test_buying_converts_money_into_the_thing(self, conn):
        account = an_account(conn, opening=5_000_000)
        asset = an_asset(conn, value=0)
        before = services.financial_position(conn, owner_id=OWNER)["totals"][0]

        a_transaction(
            conn,
            amount_minor=500_000,
            category="other",
            description="Generator",
            financial_account_id=account["id"],
            counterpart_kind="asset",
            counterpart_id=asset["id"],
        )

        after = services.financial_position(conn, owner_id=OWNER)["totals"][0]
        assert balance_of(conn, account) == 4_500_000
        assert services.asset(conn, asset["id"], owner_id=OWNER)[
            "current_balance_minor"
        ] == 500_000
        # Net worth is where it was: one asset became another.
        assert before["net_worth_minor"] == after["net_worth_minor"]
        assert sources(conn)[0] == positions.ASSET_PURCHASE

    def test_a_purchase_is_not_spending(self, conn):
        account = an_account(conn, opening=5_000_000)
        asset = an_asset(conn, value=0)

        a_transaction(
            conn,
            amount_minor=500_000,
            category="other",
            financial_account_id=account["id"],
            counterpart_kind="asset",
            counterpart_id=asset["id"],
        )

        assert reports.summary(conn, owner_id=OWNER).expense_cents == 0

    def test_selling_at_a_loss_records_the_difference(self, conn):
        """§3's *"where the required cost-basis information exists"*.

        It exists whenever the asset was recorded here: the carrying
        amount is the ledger's own figure for it, so this never has to
        guess. 20,000,000 carried and 17,000,000 received is a 3,000,000
        loss.
        """
        account = an_account(conn, opening=0)
        asset = an_asset(conn, value=20_000_000)

        a_transaction(
            conn,
            kind="income",
            amount_minor=17_000_000,
            category="other",
            description="Sold the Noah",
            financial_account_id=account["id"],
            counterpart_kind="asset",
            counterpart_id=asset["id"],
        )

        assert balance_of(conn, account) == 17_000_000
        assert services.asset(conn, asset["id"], owner_id=OWNER)[
            "current_balance_minor"
        ] == 0

        entry = services.position_history(conn, owner_id=OWNER)["entries"][0]
        assert entry["source"] == positions.ASSET_SALE
        loss = next(
            line
            for line in entry["lines"]
            if line["ledger_account_name"] == positions.LOSS_ON_DISPOSAL
        )
        assert loss["debit_minor"] == 3_000_000

    def test_selling_above_the_carrying_value_records_a_gain(self, conn):
        account = an_account(conn, opening=0)
        asset = an_asset(conn, value=20_000_000)

        a_transaction(
            conn,
            kind="income",
            amount_minor=22_000_000,
            category="other",
            financial_account_id=account["id"],
            counterpart_kind="asset",
            counterpart_id=asset["id"],
        )

        entry = services.position_history(conn, owner_id=OWNER)["entries"][0]
        gain = next(
            line
            for line in entry["lines"]
            if line["ledger_account_name"] == positions.GAIN_ON_DISPOSAL
        )
        assert gain["credit_minor"] == 2_000_000

    def test_selling_at_the_carrying_value_posts_no_third_line(self, conn):
        account = an_account(conn, opening=0)
        asset = an_asset(conn, value=20_000_000)

        a_transaction(
            conn,
            kind="income",
            amount_minor=20_000_000,
            category="other",
            financial_account_id=account["id"],
            counterpart_kind="asset",
            counterpart_id=asset["id"],
        )

        entry = services.position_history(conn, owner_id=OWNER)["entries"][0]
        assert len(entry["lines"]) == 2

    def test_a_valuation_before_the_sale_is_the_cost_basis_used(self, conn):
        """§6's example, driven.

        A vehicle recorded at 20,000,000 and revalued to 17,000,000 is
        carried at 17,000,000 -- so selling it for 17,000,000 is neither a
        gain nor a loss, and the earlier figure is not what it is measured
        against.
        """
        account = an_account(conn, opening=0)
        asset = an_asset(conn, value=20_000_000)
        services.revalue_asset(
            conn,
            asset["id"],
            value_minor=17_000_000,
            valued_on="2026-02-01",
            owner_id=OWNER,
            today=TODAY,
        )

        a_transaction(
            conn,
            kind="income",
            amount_minor=17_000_000,
            category="other",
            financial_account_id=account["id"],
            counterpart_kind="asset",
            counterpart_id=asset["id"],
        )

        entry = services.position_history(conn, owner_id=OWNER)["entries"][0]
        assert len(entry["lines"]) == 2
        assert services.asset(conn, asset["id"], owner_id=OWNER)[
            "current_balance_minor"
        ] == 0


# --- §4: the lifecycle ----------------------------------------------------


class TestWhatIsPostedAndWhatIsNot:
    def test_a_transaction_naming_no_account_is_not_in_the_books(self, conn):
        """Every row written before this phase, and every CSV import.

        Not an error and not a silent guess: the transaction is recorded,
        nothing is posted, and `posting_state` says which so a reader is
        not left to infer it from a missing entry.
        """
        an_account(conn)
        stored = a_transaction(conn)

        assert services.posting_state(conn, stored, owner_id=OWNER) == (
            services.NOT_POSTABLE
        )
        assert sources(conn) == [positions.OPENING]

    def test_a_forecast_is_not_in_the_books_until_it_is_confirmed(self, conn):
        """One rule rather than two: the books hold money that moved.

        `reports.py` has never counted a scheduled row, and this is the
        same decision reaching the ledger.
        """
        account = an_account(conn)
        stored = a_transaction(
            conn, financial_account_id=account["id"], status="scheduled"
        )

        assert services.posting_state(conn, stored, owner_id=OWNER) == (
            services.POSTABLE
        )
        assert balance_of(conn, account) == 1_000_000

        services.set_transaction_status(
            conn, stored.id, status="confirmed", owner_id=OWNER
        )
        assert balance_of(conn, account) == 880_000

    def test_putting_it_back_to_scheduled_takes_it_out_again(self, conn):
        account = an_account(conn)
        stored = a_transaction(conn, financial_account_id=account["id"])
        assert balance_of(conn, account) == 880_000

        services.set_transaction_status(
            conn, stored.id, status="scheduled", owner_id=OWNER
        )

        assert balance_of(conn, account) == 1_000_000
        # Reversed, not deleted: both entries stand.
        assert sources(conn).count(positions.REVERSAL) == 1


class TestIdempotency:
    def test_posting_twice_writes_once(self, conn):
        """A retried request, a replayed offline queue, a lost response.

        All three arrive as *post this transaction*, and the question is
        answered by looking for a standing entry rather than by a flag --
        the entries are the authority on whether they exist.
        """
        account = an_account(conn)
        stored = a_transaction(conn, financial_account_id=account["id"])

        again = services.post_transaction(conn, stored, owner_id=OWNER)

        assert again is None
        assert balance_of(conn, account) == 880_000
        assert len(services.position_history(conn, owner_id=OWNER)["entries"]) == 2

    def test_a_retried_save_posts_once(self, conn):
        """The client key and the entry's reference, together.

        `create_transaction` already made the *row* idempotent; this is
        the half that makes the *entry* so. A retry returns the first
        record and adds nothing to the books.
        """
        account = an_account(conn)
        body = {
            "kind": "expense",
            "amount_minor": 120_000,
            "date": "2026-03-10",
            "currency": "TZS",
            "category": "food",
            "financial_account_id": account["id"],
            "idempotency_key": "one-save",
        }

        first, made = services.create_transaction(conn, owner_id=OWNER, **body)
        second, again = services.create_transaction(conn, owner_id=OWNER, **body)

        assert made is True
        assert again is False
        assert first.id == second.id
        assert balance_of(conn, account) == 880_000

    def test_unposting_twice_reverses_once(self, conn):
        account = an_account(conn)
        stored = a_transaction(conn, financial_account_id=account["id"])

        services.unpost_transaction(conn, stored.id, owner_id=OWNER)
        again = services.unpost_transaction(conn, stored.id, owner_id=OWNER)

        assert again == []
        assert balance_of(conn, account) == 1_000_000


class TestEditing:
    def test_an_edit_reverses_and_reposts_rather_than_duplicating(self, conn):
        """§4, both clauses at once.

        *Editing a previously posted transaction must not create duplicate
        ledger entries*, and *corrections must preserve an audit trail*.
        Three entries behind one transaction -- what was posted, its
        reversal, and what is posted now -- is exactly what happened.
        """
        account = an_account(conn)
        stored = a_transaction(conn, financial_account_id=account["id"])

        services.replace_transaction(
            conn, stored.id, amount_minor=200_000, owner_id=OWNER
        )

        assert balance_of(conn, account) == 800_000
        behind = db.entries_referencing(
            conn, f"transaction:{stored.id}", owner_id=OWNER
        )
        assert len(behind) == 3

    def test_moving_it_to_another_account_moves_the_money(self, conn):
        one = an_account(conn, name="Cash", kind="cash", opening=1_000_000)
        two = an_account(conn, name="Bank", opening=1_000_000)
        stored = a_transaction(conn, financial_account_id=one["id"])

        services.replace_transaction(
            conn, stored.id, financial_account_id=two["id"], owner_id=OWNER
        )

        assert balance_of(conn, one) == 1_000_000
        assert balance_of(conn, two) == 880_000

    def test_an_edit_that_does_not_touch_the_money_keeps_the_balance(self, conn):
        account = an_account(conn)
        stored = a_transaction(conn, financial_account_id=account["id"])

        services.replace_transaction(
            conn, stored.id, description="Groceries and fuel", owner_id=OWNER
        )

        assert balance_of(conn, account) == 880_000

    def test_editing_an_unposted_transaction_posts_nothing(self, conn):
        an_account(conn)
        stored = a_transaction(conn)

        services.replace_transaction(
            conn, stored.id, amount_minor=200_000, owner_id=OWNER
        )

        assert sources(conn) == [positions.OPENING]


class TestDeleting:
    def test_the_entries_are_reversed_and_kept(self, conn):
        """A deleted transaction did happen, and the books say so.

        A ledger that silently lost both entries would be one in which it
        never happened, and somebody reconciling against a bank statement
        would have nothing to find.
        """
        account = an_account(conn)
        stored = a_transaction(conn, financial_account_id=account["id"])

        assert services.delete_transaction(conn, stored.id, owner_id=OWNER) is True

        assert balance_of(conn, account) == 1_000_000
        assert db.get_transaction(conn, stored.id, owner_id=OWNER) is None
        assert sources(conn).count(positions.REVERSAL) == 1


class TestWhatCannotBePosted:
    def test_an_account_in_another_currency_is_refused(self, conn):
        """The refusal that keeps a rate out of the books.

        An expense of 50 dollars from a shilling account would have to be
        converted inside the entry, and a rate in a journal line is the one
        thing `exchange.py` exists to prevent.
        """
        account = an_account(conn, currency="TZS")

        with pytest.raises(positions.InvalidPosition) as raised:
            a_transaction(
                conn, currency="USD", financial_account_id=account["id"]
            )

        assert raised.value.code == "position.account.currency"

    def test_somebody_elses_account_is_refused(self, conn):
        mine = an_account(conn)
        theirs = an_account(conn, name="Theirs", owner=OTHER)

        with pytest.raises(positions.InvalidPosition) as raised:
            a_transaction(conn, financial_account_id=theirs["id"])

        assert raised.value.code == "position.unknown"
        assert balance_of(conn, mine) == 1_000_000

    def test_somebody_elses_liability_is_refused(self, conn):
        account = an_account(conn)
        theirs = a_loan(conn, owner=OTHER)

        with pytest.raises(positions.InvalidPosition) as raised:
            a_transaction(
                conn,
                financial_account_id=account["id"],
                counterpart_kind="liability",
                counterpart_id=theirs["id"],
            )

        assert raised.value.code == "position.unknown"

    def test_a_counterpart_kind_nobody_knows_is_refused(self, conn):
        account = an_account(conn)

        with pytest.raises(services.InvalidTransaction) as raised:
            a_transaction(
                conn,
                financial_account_id=account["id"],
                counterpart_kind="goat",
                counterpart_id=1,
            )

        assert raised.value.code == "position.counterpart.unknown"

    def test_a_refused_posting_leaves_no_transaction_behind(self, conn):
        """§4: the row and its entries are written together or not at all.

        *"Do not permit a transaction to update an account balance without
        its corresponding accounting entries"* read the other way round: a
        transaction whose entries could not be written must not be left in
        the ledger either.
        """
        account = an_account(conn, currency="TZS")
        before = len(db.list_transactions(conn, owner_id=OWNER))

        with pytest.raises(positions.InvalidPosition):
            a_transaction(conn, currency="USD", financial_account_id=account["id"])

        assert len(db.list_transactions(conn, owner_id=OWNER)) == before


# --- §5: the position as it was -------------------------------------------


class TestHistoricalPosition:
    def test_a_reading_counts_only_what_had_happened_by_then(self, conn):
        account = an_account(conn, opening=1_000_000)
        a_transaction(
            conn,
            kind="income",
            amount_minor=500_000,
            category="salary",
            date="2026-03-10",
            financial_account_id=account["id"],
        )
        a_transaction(
            conn, amount_minor=120_000, date="2026-03-12",
            financial_account_id=account["id"],
        )

        def assets(on):
            return services.financial_position(
                conn, owner_id=OWNER, as_of=on, today=TODAY
            )["totals"][0]["assets_minor"]

        assert assets("2026-02-01") == 1_000_000
        assert assets("2026-03-11") == 1_500_000
        assert assets("2026-03-31") == 1_380_000

    def test_a_transaction_recorded_later_does_not_move_an_earlier_date(self, conn):
        """§5's own sentence, driven.

        The entry is dated when the money moved, not when it was typed, so
        recording a May expense in June moves May and leaves April alone.
        """
        account = an_account(conn, opening=1_000_000)
        before = services.financial_position(
            conn, owner_id=OWNER, as_of="2026-04-30", today=TODAY
        )["totals"][0]["assets_minor"]

        a_transaction(
            conn, amount_minor=100_000, date="2026-05-10",
            financial_account_id=account["id"],
        )

        after = services.financial_position(
            conn, owner_id=OWNER, as_of="2026-04-30", today=TODAY
        )["totals"][0]["assets_minor"]

        assert before == after == 1_000_000

    def test_a_record_that_did_not_exist_yet_is_named_rather_than_hidden(self, conn):
        """§6: disclose the limitation instead of inventing a figure.

        A reader who sees an account at zero with a note saying it did not
        exist yet knows more than one who sees a shorter list.
        """
        an_account(conn, opened="2026-01-01")
        later = an_account(conn, name="Opened in June", opened="2026-06-01")

        found = services.financial_position(
            conn, owner_id=OWNER, as_of="2026-03-01", today=TODAY
        )

        assert found["opened_after"] == [later["id"]]
        assert len(found["accounts"]) == 2

    def test_a_date_in_the_future_is_refused(self, conn):
        an_account(conn)

        with pytest.raises(positions.InvalidPosition) as raised:
            services.financial_position(
                conn, owner_id=OWNER, as_of="2027-01-01", today=TODAY
            )

        assert raised.value.code == "position.as_of.in_future"

    def test_the_books_balance_at_every_date_they_are_read_for(self, conn):
        """The invariant that has to survive the new terms.

        `assets = liabilities + equity + income - expense` has to hold for
        a slice of the history as well as for all of it, which it does
        because every entry balances on its own.
        """
        account = an_account(conn, opening=1_000_000)
        loan = a_loan(conn)
        a_transaction(
            conn, kind="income", amount_minor=500_000, category="salary",
            date="2026-03-10", financial_account_id=account["id"],
        )
        a_transaction(
            conn, amount_minor=240_000, category="loans", date="2026-04-01",
            financial_account_id=account["id"],
            counterpart_kind="liability", counterpart_id=loan["id"],
            interest_minor=40_000,
        )

        for on in ("2026-01-01", "2026-03-11", "2026-04-02", None):
            found = services.financial_position(
                conn, owner_id=OWNER, as_of=on, today=TODAY
            )
            assert all(row["balances"] for row in found["totals"]), on


# --- §7: reconciliation ---------------------------------------------------


class TestReconciliation:
    def test_a_healthy_ledger_reconciles(self, conn):
        account = an_account(conn)
        a_transaction(conn, financial_account_id=account["id"])

        found = services.reconcile_position(conn, owner_id=OWNER, today=TODAY)

        assert found["is_reconciled"] is True
        assert found["unbalanced_entries"] == []
        assert found["unposted_transactions"] == []
        assert found["doubled_transactions"] == []

    def test_it_finds_a_transaction_that_never_reached_the_books(self, conn):
        """What a crashed worker or a restored backup looks like.

        The one check here that is about a *relationship* nothing
        enforces, which is why it is the one worth having.
        """
        account = an_account(conn)
        stored = a_transaction(conn, financial_account_id=account["id"])
        conn.execute(
            "DELETE FROM journal_entries WHERE reference = ?",
            (f"transaction:{stored.id}",),
        )
        conn.commit()

        found = services.reconcile_position(conn, owner_id=OWNER, today=TODAY)

        assert found["is_reconciled"] is False
        assert [row["transaction_id"] for row in found["unposted_transactions"]] == [
            stored.id
        ]

    def test_it_finds_an_entry_that_does_not_balance(self, conn):
        account = an_account(conn)
        a_transaction(conn, financial_account_id=account["id"])
        conn.execute("UPDATE journal_lines SET debit_minor = debit_minor + 1 "
                     "WHERE debit_minor > 0")
        conn.commit()

        found = services.reconcile_position(conn, owner_id=OWNER, today=TODAY)

        assert found["is_reconciled"] is False
        assert found["unbalanced_entries"]

    def test_it_writes_nothing(self, conn):
        """§7: *investigate an imbalance instead of silently adjusting it*.

        The most dangerous function this phase could have had is the one
        beside this that fixes what it finds. There is none, and this is
        what says so.
        """
        account = an_account(conn)
        a_transaction(conn, financial_account_id=account["id"])
        conn.execute("UPDATE journal_lines SET debit_minor = debit_minor + 1 "
                     "WHERE debit_minor > 0")
        conn.commit()
        before = conn.execute("SELECT COUNT(*) FROM journal_lines").fetchone()[0]

        services.reconcile_position(conn, owner_id=OWNER, today=TODAY)
        services.reconcile_position(conn, owner_id=OWNER, today=TODAY)

        assert conn.execute("SELECT COUNT(*) FROM journal_lines").fetchone()[0] == before

    def test_it_sees_only_the_callers_ledger(self, conn):
        an_account(conn)
        theirs = an_account(conn, name="Theirs", owner=OTHER)
        services.create_transaction(
            conn,
            kind="expense",
            amount_minor=1_000,
            date="2026-03-01",
            currency="TZS",
            category="food",
            financial_account_id=theirs["id"],
            owner_id=OTHER,
        )

        found = services.reconcile_position(conn, owner_id=OWNER, today=TODAY)

        assert found["checked"]["ledger_accounts"] == 2  # the account and its equity
        assert found["is_reconciled"] is True


# --- §8: multi-currency ---------------------------------------------------


class TestReportingCurrency:
    def test_the_originals_are_untouched_and_the_conversion_sits_beside_them(
        self, conn
    ):
        an_account(conn, currency="TZS", opening=5_000_000)
        an_account(conn, name="Dollars", currency="USD", opening=120_000, kind="savings")
        services.record_exchange_rate(
            conn,
            source="USD",
            target="TZS",
            from_minor=100,
            to_minor=2_550,
            effective_on="2026-01-01",
            today=TODAY,
            owner_id=OWNER,
        )

        found = services.converted_position(
            conn, owner_id=OWNER, currency="TZS", today=TODAY
        )

        assert [(row["currency"], row["assets_minor"]) for row in found["totals"]] == [
            ("TZS", 5_000_000),
            ("USD", 120_000),
        ]
        assert found["combined"]["assets_minor"] == 5_000_000 + 3_060_000

    def test_every_converted_figure_carries_the_rate_that_made_it(self, conn):
        an_account(conn, name="Dollars", currency="USD", opening=120_000, kind="savings")
        services.record_exchange_rate(
            conn, source="USD", target="TZS", from_minor=100, to_minor=2_550,
            effective_on="2026-01-01", today=TODAY, owner_id=OWNER,
        )

        found = services.converted_position(
            conn, owner_id=OWNER, currency="TZS", today=TODAY
        )
        row = next(r for r in found["converted"] if r["from_currency"] == "USD")

        assert row["rate"] == {
            "from_minor": 100,
            "to_minor": 2_550,
            "effective_on": "2026-01-01",
        }

    def test_a_currency_already_in_the_reporting_one_carries_no_rate(self, conn):
        an_account(conn, currency="TZS")

        found = services.converted_position(
            conn, owner_id=OWNER, currency="TZS", today=TODAY
        )

        assert found["converted"][0]["rate"] is None

    def test_a_missing_rate_withholds_the_total_rather_than_guessing(self, conn):
        """§8: *avoid combining different currencies without conversion*.

        Reported, never raised -- one currency without a rate must not
        make a whole position unreadable.
        """
        an_account(conn, currency="TZS", opening=5_000_000)
        an_account(conn, name="Dollars", currency="USD", opening=120_000, kind="savings")

        found = services.converted_position(
            conn, owner_id=OWNER, currency="TZS", today=TODAY
        )

        assert found["combined"] is None
        assert found["unconvertible"] == [
            {"from_currency": "USD", "to_currency": "TZS"}
        ]

    def test_a_historical_reading_uses_the_rate_in_force_then(self, conn):
        """Not the rate in force now, which is §5 applied to §8.

        Somebody who recorded a rate in January and another in June has, in
        March, the January one -- and a March report that moved because of
        a June rate would be a report of a past that changed.
        """
        an_account(conn, name="Dollars", currency="USD", opening=100_000, kind="savings")
        services.record_exchange_rate(
            conn, source="USD", target="TZS", from_minor=100, to_minor=2_400,
            effective_on="2026-01-01", today=TODAY, owner_id=OWNER,
        )
        services.record_exchange_rate(
            conn, source="USD", target="TZS", from_minor=100, to_minor=2_700,
            effective_on="2026-06-01", today=TODAY, owner_id=OWNER,
        )

        march = services.converted_position(
            conn, owner_id=OWNER, currency="TZS", as_of="2026-03-01", today=TODAY
        )
        july = services.converted_position(
            conn, owner_id=OWNER, currency="TZS", as_of="2026-07-01", today=TODAY
        )

        assert march["combined"]["assets_minor"] == 2_400_000
        assert july["combined"]["assets_minor"] == 2_700_000

    def test_a_rate_answers_in_both_directions(self, conn):
        an_account(conn, currency="TZS", opening=5_100_000)
        services.record_exchange_rate(
            conn, source="USD", target="TZS", from_minor=100, to_minor=2_550,
            effective_on="2026-01-01", today=TODAY, owner_id=OWNER,
        )

        found = services.converted_position(
            conn, owner_id=OWNER, currency="USD", today=TODAY
        )

        assert found["combined"]["assets_minor"] == 200_000
        assert found["combined"]["currency"] == "USD"

    def test_a_rate_is_one_persons_own(self, conn):
        """Two people converting on the same day may hold different rates.

        A rate is what *they* were given, which is why it is an owned
        table rather than a shared one.
        """
        services.record_exchange_rate(
            conn, source="USD", target="TZS", from_minor=100, to_minor=2_550,
            effective_on="2026-01-01", today=TODAY, owner_id=OWNER,
        )

        assert services.list_exchange_rates(conn, owner_id=OTHER) == []
        assert len(services.list_exchange_rates(conn, owner_id=OWNER)) == 1

    def test_a_rate_in_the_future_is_refused(self, conn):
        with pytest.raises(positions.InvalidPosition) as raised:
            services.record_exchange_rate(
                conn, source="USD", target="TZS", from_minor=100, to_minor=2_550,
                effective_on="2027-01-01", today=TODAY, owner_id=OWNER,
            )

        assert raised.value.code == "position.date.in_future"

    def test_a_rate_against_itself_is_refused(self, conn):
        with pytest.raises(exchange.InvalidRate) as raised:
            services.record_exchange_rate(
                conn, source="TZS", target="TZS", from_minor=1, to_minor=1,
                effective_on="2026-01-01", today=TODAY, owner_id=OWNER,
            )

        assert raised.value.code == "rate.same_currency"


# --- isolation ------------------------------------------------------------


class TestOneAccountsBooksAreNotAnothers:
    def test_a_posting_never_reaches_another_ledger(self, conn):
        mine = an_account(conn)
        theirs = an_account(conn, name="Theirs", owner=OTHER, opening=9_000_000)

        a_transaction(conn, financial_account_id=mine["id"])

        assert balance_of(conn, theirs, owner=OTHER) == 9_000_000
        assert len(services.position_history(conn, owner_id=OTHER)["entries"]) == 1

    def test_a_position_is_one_persons(self, conn):
        an_account(conn, opening=1_000_000)
        an_account(conn, name="Theirs", owner=OTHER, opening=9_000_000)

        assert services.financial_position(conn, owner_id=OWNER)["totals"][0][
            "net_worth_minor"
        ] == 1_000_000
        assert services.financial_position(conn, owner_id=OTHER)["totals"][0][
            "net_worth_minor"
        ] == 9_000_000
