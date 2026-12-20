"""A financial position: what is owned, what is owed, and the books.

Release 2 Phase I. Three layers, tested where each lives:

- `positions.py` is rules with no database in them, so most of this file
  is a table of cases — the shape `test_recurrence.py` uses;
- `db.py` is the SQL, tested through the ledger fixture;
- `services.py` is the orchestration, tested by driving the flows a
  person actually performs.

The property the whole phase exists to establish has a section of its
own at the bottom: **assets = liabilities + net worth**, after every
operation, in every currency.
"""

from __future__ import annotations

from datetime import date

import pytest

from lifepilot import db, positions, services

OWNER = 1
OTHER = 7

TODAY = date(2026, 12, 20)


# --- the rules, with no database in them ---------------------------------


class TestTheVocabulary:
    def test_every_id_is_lowercase_and_has_no_spaces(self):
        """They become JSON keys, route fragments and ARB lookups.

        An id with a capital or a space in it works until the first
        screen tries to resolve a label from it.
        """
        for group in (
            positions.ACCOUNT_TYPES,
            positions.ASSET_CATEGORIES,
            positions.LIABILITY_CATEGORIES,
            positions.CLASSIFICATIONS,
            positions.SOURCES,
            positions.SYSTEM_EQUITY,
        ):
            for value in group:
                assert value == value.lower(), value
                assert " " not in value, value

    def test_the_directive_asks_for_six_kinds_of_account(self):
        """§4 lists them, so the list is asserted rather than counted."""
        assert set(positions.ACCOUNT_TYPES) == {
            "cash",
            "bank",
            "mobile_money",
            "savings",
            "investment",
            "other",
        }

    def test_every_asset_and_liability_the_directive_names_has_an_id(self):
        for named in ("land", "building", "vehicle", "equipment"):
            assert named in positions.ASSET_CATEGORIES, named
        for named in (
            "bank_loan",
            "personal_loan",
            "mortgage",
            "vehicle_finance",
            "credit_card",
        ):
            assert named in positions.LIABILITY_CATEGORIES, named

    def test_income_and_expense_arrived_in_phase_2(self):
        """This test asserted the opposite for one phase, deliberately.

        Phase 1 shipped three classifications under a note saying *"a
        classification nothing can post to would be a declared thing
        nothing reads"*, and this test held that. Phase 2 posts to them,
        so what it holds now is that they are here **and classified
        correctly** -- which is the part that would actually go wrong: an
        expense that grew on the credit side would balance every entry it
        appeared in and be wrong in every report.
        """
        assert positions.INCOME in positions.CLASSIFICATIONS
        assert positions.EXPENSE in positions.CLASSIFICATIONS

        # Spending money is `Dr Expense / Cr Cash`, so the expense side is
        # the debit side -- the pairing people misremember.
        assert positions.EXPENSE in positions.INCREASES_ON_DEBIT
        assert positions.INCOME not in positions.INCREASES_ON_DEBIT

    def test_the_two_new_ones_are_results_and_not_positions(self):
        """A statement of financial position is made of three of the five.

        Income and expense measure a *period*; the other three measure a
        *moment*. Nothing in this product closes a period, so the two sit
        in their own accounts for ever -- which is why the equation has to
        carry them as separate terms rather than assuming equity absorbed
        them.
        """
        assert set(positions.POSITION_CLASSIFICATIONS) == {
            positions.ASSET,
            positions.LIABILITY,
            positions.EQUITY,
        }
        assert set(positions.RESULT_CLASSIFICATIONS) == {
            positions.INCOME,
            positions.EXPENSE,
        }
        assert set(positions.POSITION_CLASSIFICATIONS) | set(
            positions.RESULT_CLASSIFICATIONS
        ) == set(positions.CLASSIFICATIONS)


class TestWhichWayRoundAnEntryGoes:
    """The one table every sign in the module comes from."""

    @pytest.mark.parametrize(
        "classification, debit, credit, expected",
        [
            # An asset grows on the debit side.
            (positions.ASSET, 1000, 0, 1000),
            (positions.ASSET, 0, 1000, -1000),
            # A liability and equity grow on the credit side.
            (positions.LIABILITY, 0, 1000, 1000),
            (positions.LIABILITY, 1000, 0, -1000),
            (positions.EQUITY, 0, 1000, 1000),
            (positions.EQUITY, 1000, 0, -1000),
        ],
    )
    def test_a_line_moves_a_balance(self, classification, debit, credit, expected):
        assert (
            positions.signed(
                classification, debit_minor=debit, credit_minor=credit
            )
            == expected
        )


class TestAnEntryHasToBalance:
    def test_a_matched_pair_is_accepted(self):
        positions.balanced(
            [
                positions.Line(ledger_account_id=1, debit_minor=500),
                positions.Line(ledger_account_id=2, credit_minor=500),
            ]
        )

    def test_many_lines_balance_in_total(self):
        """Double entry is not two lines; it is two **sides**."""
        positions.balanced(
            [
                positions.Line(ledger_account_id=1, debit_minor=300),
                positions.Line(ledger_account_id=2, debit_minor=200),
                positions.Line(ledger_account_id=3, credit_minor=500),
            ]
        )

    def test_nothing_to_post_is_refused(self):
        with pytest.raises(positions.InvalidPosition) as raised:
            positions.balanced([])
        assert raised.value.code == "ledger.entry.empty"

    def test_a_line_with_no_figure_is_refused(self):
        with pytest.raises(positions.InvalidPosition) as raised:
            positions.balanced([positions.Line(ledger_account_id=1)])
        assert raised.value.code == "ledger.line.one_sided"

    def test_a_line_with_both_figures_is_refused(self):
        """A line that says two things is a line nothing can be proved
        about."""
        with pytest.raises(positions.InvalidPosition) as raised:
            positions.balanced(
                [positions.Line(ledger_account_id=1, debit_minor=5, credit_minor=5)]
            )
        assert raised.value.code == "ledger.line.one_sided"

    def test_a_negative_figure_is_refused(self):
        """A debit of minus 500 is a credit of 500.

        Allowing both spellings would mean every reader of this table has
        to know that.
        """
        with pytest.raises(positions.InvalidPosition) as raised:
            positions.balanced(
                [
                    positions.Line(ledger_account_id=1, debit_minor=-500),
                    positions.Line(ledger_account_id=2, credit_minor=-500),
                ]
            )
        assert raised.value.code == "ledger.line.negative"

    def test_sides_that_disagree_are_refused_with_both_figures(self):
        with pytest.raises(positions.InvalidPosition) as raised:
            positions.balanced(
                [
                    positions.Line(ledger_account_id=1, debit_minor=500),
                    positions.Line(ledger_account_id=2, credit_minor=400),
                ]
            )
        assert raised.value.code == "ledger.entry.unbalanced"
        assert raised.value.params["debits"] == "500"
        assert raised.value.params["credits"] == "400"


class TestOpeningAnAccount:
    def test_a_positive_asset_is_debited(self):
        lines = positions.opening_lines(
            ledger_account_id=10,
            equity_account_id=99,
            classification=positions.ASSET,
            minor=400_000,
        )
        positions.balanced(lines)
        assert lines[0].ledger_account_id == 10
        assert lines[0].debit_minor == 400_000
        assert lines[1].credit_minor == 400_000

    def test_a_liability_is_credited(self):
        lines = positions.opening_lines(
            ledger_account_id=10,
            equity_account_id=99,
            classification=positions.LIABILITY,
            minor=1_000_000,
        )
        positions.balanced(lines)
        assert lines[1].ledger_account_id == 10
        assert lines[1].credit_minor == 1_000_000

    def test_an_overdrawn_account_swaps_the_sides(self):
        """A real opening position, not an error.

        Refusing it would make somebody record a liability for money they
        have simply spent.
        """
        lines = positions.opening_lines(
            ledger_account_id=10,
            equity_account_id=99,
            classification=positions.ASSET,
            minor=-25_000,
        )
        positions.balanced(lines)
        assert lines[1].ledger_account_id == 10
        assert lines[1].credit_minor == 25_000

    def test_zero_records_nothing(self):
        with pytest.raises(positions.InvalidPosition) as raised:
            positions.opening_lines(
                ledger_account_id=10,
                equity_account_id=99,
                classification=positions.ASSET,
                minor=0,
            )
        assert raised.value.code == "ledger.opening.zero"


class TestRestating:
    def test_only_the_difference_is_posted(self):
        """The defect this prevents is the expensive one.

        Posting the whole new figure would double the asset, and the
        history would show a plot of land bought twice.
        """
        lines = positions.restatement_lines(
            ledger_account_id=10,
            equity_account_id=99,
            classification=positions.ASSET,
            was_minor=25_000_000,
            now_minor=31_000_000,
        )
        assert lines[0].debit_minor == 6_000_000

    def test_a_fall_in_value_goes_the_other_way(self):
        lines = positions.restatement_lines(
            ledger_account_id=10,
            equity_account_id=99,
            classification=positions.ASSET,
            was_minor=8_000_000,
            now_minor=5_000_000,
        )
        assert lines[1].credit_minor == 3_000_000

    def test_no_change_posts_nothing(self):
        """A journal full of dated records that nothing happened is a
        history nobody can read."""
        assert (
            positions.restatement_lines(
                ledger_account_id=10,
                equity_account_id=99,
                classification=positions.ASSET,
                was_minor=5_000,
                now_minor=5_000,
            )
            == []
        )

    def test_reversing_turns_every_line_over(self):
        original = [
            positions.Line(ledger_account_id=1, debit_minor=500, memo="why"),
            positions.Line(ledger_account_id=2, credit_minor=500),
        ]
        undone = positions.reversing(original)

        positions.balanced(undone)
        assert undone[0].credit_minor == 500
        assert undone[0].debit_minor == 0
        assert undone[0].memo == "why"


class TestTheEquation:
    @pytest.mark.parametrize(
        "assets, liabilities, equity, holds",
        [
            (0, 0, 0, True),
            (25_400_000, 12_000_000, 13_400_000, True),
            (100, 0, 100, True),
            # An asset posted with no equity line behind it.
            (100, 0, 0, False),
            (25_400_000, 12_000_000, 13_400_001, False),
        ],
    )
    def test_it_holds_or_it_does_not(self, assets, liabilities, equity, holds):
        assert (
            positions.equation_holds(
                assets_minor=assets,
                liabilities_minor=liabilities,
                equity_minor=equity,
            )
            is holds
        )

    def test_net_worth_comes_from_the_two_sides(self):
        """Derived rather than read from equity, deliberately.

        Read from equity, an entry that posted to an asset and forgot its
        equity line would leave the position looking coherent while being
        wrong.
        """
        assert (
            positions.net_worth(assets_minor=25_400_000, liabilities_minor=12_000_000)
            == 13_400_000
        )

    def test_somebody_can_be_worth_less_than_nothing(self):
        assert positions.net_worth(assets_minor=1_000, liabilities_minor=9_000) == -8_000


class TestValidation:
    def test_a_blank_name_is_refused(self):
        with pytest.raises(positions.InvalidPosition) as raised:
            positions.valid_name("   ")
        assert raised.value.code == "position.name.required"

    def test_a_long_name_names_its_ceiling(self):
        with pytest.raises(positions.InvalidPosition) as raised:
            positions.valid_name("x" * (positions.MAX_NAME + 1))
        assert raised.value.params["limit"] == str(positions.MAX_NAME)

    def test_an_unknown_account_type_is_refused(self):
        with pytest.raises(positions.InvalidPosition) as raised:
            positions.valid_account_type("crypto")
        assert raised.value.code == "position.account.type_unknown"

    def test_a_missing_kind_falls_back_to_other(self):
        """`wallet/kinds.py`'s rule: somebody should not have to classify
        a thing before it is safe."""
        assert positions.valid_account_type(None) == positions.OTHER_ACCOUNT
        assert positions.valid_asset_category(None) == positions.OTHER_ASSET
        assert positions.valid_liability_category(None) == positions.OTHER_LIABILITY

    def test_a_rate_is_basis_points_and_never_a_float(self):
        assert positions.valid_rate_bp(1550) == 1550
        assert positions.valid_rate_bp(None) == 0

    def test_a_negative_rate_is_refused(self):
        with pytest.raises(positions.InvalidPosition) as raised:
            positions.valid_rate_bp(-1)
        assert raised.value.code == "position.rate.negative"

    def test_an_absurd_rate_is_refused(self):
        with pytest.raises(positions.InvalidPosition) as raised:
            positions.valid_rate_bp(positions.MAX_RATE_BP + 1)
        assert raised.value.code == "position.rate.too_high"

    def test_a_cash_asset_beside_an_account_is_reported_not_refused(self):
        """Somebody may hold cash in a tin that is in no account.

        An engine that refused that would be wrong about their actual
        money in order to be right about a heuristic.
        """
        assert positions.duplicates_an_account(
            positions.CASH_EQUIVALENT, holds_accounts=True
        )
        assert not positions.duplicates_an_account(
            positions.CASH_EQUIVALENT, holds_accounts=False
        )
        assert not positions.duplicates_an_account(
            positions.LAND, holds_accounts=True
        )


# --- the flows somebody actually performs --------------------------------


class TestFinancialAccounts:
    def test_an_account_opens_with_its_balance(self, ledger):
        account = services.create_financial_account(
            ledger,
            name="CRDB current",
            account_type="bank",
            institution="CRDB",
            currency="TZS",
            opened_on="2026-01-15",
            opening_balance_minor=400_000,
            owner_id=OWNER,
            today=TODAY,
        )

        assert account["current_balance_minor"] == 400_000
        assert account["account_type"] == "bank"
        assert account["institution"] == "CRDB"

    def test_several_accounts_of_one_type_are_allowed(self, ledger):
        """§4: "Allow users to create multiple accounts of the same type."

        Two savings accounts at the same bank are two accounts, which is
        why no uniqueness constraint went on the name.
        """
        for name in ("NMB savings", "CRDB savings"):
            services.create_financial_account(
                ledger,
                name=name,
                account_type="savings",
                currency="TZS",
                opened_on="2026-01-15",
                opening_balance_minor=100_000,
                owner_id=OWNER,
                today=TODAY,
            )

        held = services.list_financial_accounts(ledger, owner_id=OWNER)
        assert len(held) == 2
        assert {row["name"] for row in held} == {"NMB savings", "CRDB savings"}

    def test_an_account_can_open_empty_and_be_filled_in_later(self, ledger):
        """§7: somebody may skip a category and complete setup later."""
        account = services.create_financial_account(
            ledger,
            name="M-Pesa",
            account_type="mobile_money",
            currency="TZS",
            opened_on="2026-03-01",
            owner_id=OWNER,
            today=TODAY,
        )
        assert account["current_balance_minor"] == 0

        filled = services.record_opening_balance(
            ledger,
            kind="account",
            record_id=account["id"],
            amount_minor=250_000,
            effective_on="2026-03-01",
            owner_id=OWNER,
            today=TODAY,
        )
        assert filled["current_balance_minor"] == 250_000

    def test_a_second_opening_balance_is_refused_with_what_to_do(self, ledger):
        """§7's "auditable process".

        Overwriting an opening balance would destroy the only evidence it
        was ever different.
        """
        account = services.create_financial_account(
            ledger,
            name="M-Pesa",
            currency="TZS",
            opened_on="2026-03-01",
            opening_balance_minor=250_000,
            owner_id=OWNER,
            today=TODAY,
        )

        with pytest.raises(positions.InvalidPosition) as raised:
            services.record_opening_balance(
                ledger,
                kind="account",
                record_id=account["id"],
                amount_minor=999,
                effective_on="2026-03-01",
                owner_id=OWNER,
                today=TODAY,
            )
        assert raised.value.code == "position.opening.already_set"

    def test_an_overdrawn_account_is_a_position_somebody_can_be_in(self, ledger):
        account = services.create_financial_account(
            ledger,
            name="Overdraft",
            account_type="bank",
            currency="TZS",
            opened_on="2026-01-15",
            opening_balance_minor=-120_000,
            owner_id=OWNER,
            today=TODAY,
        )
        assert account["current_balance_minor"] == -120_000

    def test_a_correction_cannot_change_the_currency(self, ledger):
        """Entries are already posted in it.

        Relabelling a ledger whose history is in shillings would relabel
        every figure behind it without converting one of them.
        """
        account = services.create_financial_account(
            ledger,
            name="CRDB",
            currency="TZS",
            opened_on="2026-01-15",
            opening_balance_minor=400_000,
            owner_id=OWNER,
            today=TODAY,
        )

        changed = services.update_financial_account(
            ledger, account["id"], name="CRDB current", owner_id=OWNER, today=TODAY
        )
        assert changed["name"] == "CRDB current"
        assert changed["currency"] == "TZS"
        assert changed["current_balance_minor"] == 400_000


class TestAssets:
    def test_an_asset_is_recorded_at_what_it_is_worth(self, ledger):
        plot = services.create_asset(
            ledger,
            name="Plot, Mbezi",
            category="land",
            currency="TZS",
            value_minor=25_000_000,
            valued_on="2026-02-01",
            acquired_on="2019-06-01",
            owner_id=OWNER,
            today=TODAY,
        )

        assert plot["current_balance_minor"] == 25_000_000
        assert plot["acquired_on"] == "2019-06-01"

    def test_a_valuation_before_acquisition_is_a_typo(self, ledger):
        """The two fields sit next to each other on the form and a year
        is easy to transpose."""
        with pytest.raises(positions.InvalidPosition) as raised:
            services.create_asset(
                ledger,
                name="Plot",
                category="land",
                currency="TZS",
                value_minor=1,
                valued_on="2019-01-01",
                acquired_on="2020-01-01",
                owner_id=OWNER,
                today=TODAY,
            )
        assert raised.value.code == "position.acquired.after_valued"

    def test_revaluing_keeps_every_figure_before_it(self, ledger):
        """§5: dated valuation records, history preserved."""
        plot = services.create_asset(
            ledger,
            name="Plot",
            category="land",
            currency="TZS",
            value_minor=25_000_000,
            valued_on="2026-02-01",
            owner_id=OWNER,
            today=TODAY,
        )
        services.revalue_asset(
            ledger,
            plot["id"],
            value_minor=31_000_000,
            valued_on="2026-11-01",
            memo="Agent's estimate",
            owner_id=OWNER,
            today=TODAY,
        )

        after = services.asset(ledger, plot["id"], owner_id=OWNER)
        assert after["current_balance_minor"] == 31_000_000
        assert after["valued_on"] == "2026-11-01"

        # The history is the journal, and both figures are still in it.
        history = services.position_history(ledger, owner_id=OWNER)
        sources = [entry["source"] for entry in history["entries"]]
        assert sources == [positions.VALUATION, positions.OPENING]
        assert history["entries"][0]["memo"] == "Agent's estimate"

    def test_a_revaluation_posts_the_difference_not_the_figure(self, ledger):
        plot = services.create_asset(
            ledger,
            name="Plot",
            currency="TZS",
            value_minor=25_000_000,
            valued_on="2026-02-01",
            owner_id=OWNER,
            today=TODAY,
        )
        services.revalue_asset(
            ledger,
            plot["id"],
            value_minor=31_000_000,
            valued_on="2026-11-01",
            owner_id=OWNER,
            today=TODAY,
        )

        history = services.position_history(ledger, owner_id=OWNER)
        lines = history["entries"][0]["lines"]
        assert sum(line["debit_minor"] for line in lines) == 6_000_000

    def test_a_revaluation_is_not_income(self, ledger):
        """The mandatory decision in §2, where it bites hardest.

        A plot of land that doubled is not a year's salary. Nothing the
        position writes can be seen by the reports.
        """
        plot = services.create_asset(
            ledger,
            name="Plot",
            currency="TZS",
            value_minor=25_000_000,
            valued_on="2026-02-01",
            owner_id=OWNER,
            today=TODAY,
        )
        services.revalue_asset(
            ledger,
            plot["id"],
            value_minor=50_000_000,
            valued_on="2026-11-01",
            owner_id=OWNER,
            today=TODAY,
        )

        assert db.list_transactions(ledger, owner_id=OWNER) == []

    def test_looking_again_and_finding_the_same_figure_moves_the_date(self, ledger):
        """"I checked in March and it is still worth the same" is a fact
        worth keeping, and it posts no entry."""
        plot = services.create_asset(
            ledger,
            name="Plot",
            currency="TZS",
            value_minor=25_000_000,
            valued_on="2026-02-01",
            owner_id=OWNER,
            today=TODAY,
        )
        services.revalue_asset(
            ledger,
            plot["id"],
            value_minor=25_000_000,
            valued_on="2026-03-01",
            owner_id=OWNER,
            today=TODAY,
        )

        after = services.asset(ledger, plot["id"], owner_id=OWNER)
        assert after["valued_on"] == "2026-03-01"
        assert services.position_history(ledger, owner_id=OWNER)["total"] == 1

    def test_an_asset_can_point_at_a_wallet_document(self, ledger):
        """The one cross-runner reference in the schema.

        Whether the document is this owner's is the edge's to check —
        nothing in the engine can see Django's tables (Rule 3).
        """
        plot = services.create_asset(
            ledger,
            name="Plot",
            currency="TZS",
            value_minor=1_000,
            valued_on="2026-02-01",
            owner_id=OWNER,
            today=TODAY,
        )

        assert db.link_asset_document(ledger, plot["id"], 42, owner_id=OWNER)
        assert services.asset(ledger, plot["id"], owner_id=OWNER)["document_ids"] == [42]

        # Twice is once: a form submitted again must not grow the list.
        db.link_asset_document(ledger, plot["id"], 42, owner_id=OWNER)
        assert services.asset(ledger, plot["id"], owner_id=OWNER)["document_ids"] == [42]

        assert db.unlink_asset_document(ledger, plot["id"], 42, owner_id=OWNER)
        assert services.asset(ledger, plot["id"], owner_id=OWNER)["document_ids"] == []


class TestLiabilities:
    def test_a_loan_keeps_both_figures(self, ledger):
        """What was borrowed and what is left are different facts, and
        only the second belongs in the position."""
        loan = services.create_liability(
            ledger,
            name="NMB home loan",
            category="mortgage",
            lender="NMB",
            currency="TZS",
            original_minor=40_000_000,
            outstanding_minor=12_000_000,
            interest_rate_bp=1550,
            repayment="240,000 monthly",
            opened_on="2021-03-01",
            owner_id=OWNER,
            today=TODAY,
        )

        assert loan["original_minor"] == 40_000_000
        assert loan["outstanding_minor"] == 12_000_000
        assert loan["interest_rate_bp"] == 1550

    def test_paying_some_of_it_off_keeps_the_old_figure(self, ledger):
        loan = services.create_liability(
            ledger,
            name="Loan",
            currency="TZS",
            outstanding_minor=5_000_000,
            opened_on="2024-01-01",
            owner_id=OWNER,
            today=TODAY,
        )
        services.adjust_liability(
            ledger,
            loan["id"],
            outstanding_minor=3_500_000,
            effective_on="2026-12-01",
            owner_id=OWNER,
            today=TODAY,
        )

        after = services.liability(ledger, loan["id"], owner_id=OWNER)
        assert after["outstanding_minor"] == 3_500_000

        history = services.position_history(ledger, owner_id=OWNER)
        assert [entry["source"] for entry in history["entries"]] == [
            positions.ADJUSTMENT,
            positions.OPENING,
        ]

    def test_an_adjustment_is_not_an_expense(self, ledger):
        loan = services.create_liability(
            ledger,
            name="Loan",
            currency="TZS",
            outstanding_minor=5_000_000,
            opened_on="2024-01-01",
            owner_id=OWNER,
            today=TODAY,
        )
        services.adjust_liability(
            ledger,
            loan["id"],
            outstanding_minor=0,
            effective_on="2026-12-01",
            owner_id=OWNER,
            today=TODAY,
        )

        assert db.list_transactions(ledger, owner_id=OWNER) == []


class TestCorrections:
    def test_a_reversal_keeps_both_entries(self, ledger):
        """§7's auditable process and §8's reversals, in one property.

        A DELETE would change the figure and record nothing — precisely
        the state somebody checking their own books needs to rule out.
        """
        account = services.create_financial_account(
            ledger,
            name="CRDB",
            currency="TZS",
            opened_on="2026-01-15",
            opening_balance_minor=400_000,
            owner_id=OWNER,
            today=TODAY,
        )
        opening = services.position_history(ledger, owner_id=OWNER)["entries"][0]

        undone = services.reverse_entry(ledger, opening["id"], owner_id=OWNER)

        assert undone["source"] == positions.REVERSAL
        assert undone["reverses_id"] == opening["id"]
        assert services.position_history(ledger, owner_id=OWNER)["total"] == 2
        assert (
            services.financial_account(ledger, account["id"], owner_id=OWNER)[
                "current_balance_minor"
            ]
            == 0
        )

    def test_a_reversal_cannot_itself_be_reversed(self, ledger):
        services.create_financial_account(
            ledger,
            name="CRDB",
            currency="TZS",
            opened_on="2026-01-15",
            opening_balance_minor=400_000,
            owner_id=OWNER,
            today=TODAY,
        )
        opening = services.position_history(ledger, owner_id=OWNER)["entries"][0]
        undone = services.reverse_entry(ledger, opening["id"], owner_id=OWNER)

        with pytest.raises(positions.InvalidPosition) as raised:
            services.reverse_entry(ledger, undone["id"], owner_id=OWNER)
        assert raised.value.code == "position.entry.not_reversible"

    def test_reversing_twice_is_refused(self, ledger):
        services.create_financial_account(
            ledger,
            name="CRDB",
            currency="TZS",
            opened_on="2026-01-15",
            opening_balance_minor=400_000,
            owner_id=OWNER,
            today=TODAY,
        )
        opening = services.position_history(ledger, owner_id=OWNER)["entries"][0]
        services.reverse_entry(ledger, opening["id"], owner_id=OWNER)

        with pytest.raises(positions.InvalidPosition) as raised:
            services.reverse_entry(ledger, opening["id"], owner_id=OWNER)
        assert raised.value.code == "position.entry.already_reversed"


class TestDates:
    def test_an_effective_date_cannot_be_in_the_future(self, ledger):
        """An opening balance is what was **true** on a day, and a day
        that has not happened has no truth about it yet."""
        with pytest.raises(positions.InvalidPosition) as raised:
            services.create_financial_account(
                ledger,
                name="CRDB",
                currency="TZS",
                opened_on="2027-01-01",
                opening_balance_minor=1,
                owner_id=OWNER,
                today=TODAY,
            )
        assert raised.value.code == "position.date.in_future"

    def test_sixty_years_back_is_allowed_and_sixty_one_is_not(self, ledger):
        """Somebody may be valuing land their family has held since
        before they were born."""
        services.create_asset(
            ledger,
            name="Family land",
            category="land",
            currency="TZS",
            value_minor=1,
            valued_on=date(TODAY.year - 60, 12, 20),
            owner_id=OWNER,
            today=TODAY,
        )

        with pytest.raises(positions.InvalidPosition) as raised:
            services.create_asset(
                ledger,
                name="Older",
                currency="TZS",
                value_minor=1,
                valued_on=date(TODAY.year - 61, 1, 1),
                owner_id=OWNER,
                today=TODAY,
            )
        assert raised.value.code == "position.date.too_old"

    def test_a_missing_date_is_refused_rather_than_guessed(self, ledger):
        with pytest.raises(positions.InvalidPosition) as raised:
            services.create_financial_account(
                ledger, name="CRDB", currency="TZS", owner_id=OWNER, today=TODAY
            )
        assert raised.value.code == "position.date.required"


class TestAmounts:
    def test_a_float_is_refused_rather_than_rounded(self, ledger):
        """§8: decimal-safe, no floating point.

        A float arriving here is a caller that has already lost precision
        upstream, so the type is refused rather than coerced.
        """
        with pytest.raises(positions.InvalidPosition) as raised:
            services.create_financial_account(
                ledger,
                name="CRDB",
                currency="TZS",
                opened_on="2026-01-15",
                opening_balance_minor=400_000.50,
                owner_id=OWNER,
                today=TODAY,
            )
        assert raised.value.code == "position.amount.not_a_number"

    def test_a_string_is_refused(self, ledger):
        with pytest.raises(positions.InvalidPosition):
            services.create_asset(
                ledger,
                name="Plot",
                currency="TZS",
                value_minor="25000000",
                valued_on="2026-02-01",
                owner_id=OWNER,
                today=TODAY,
            )

    def test_a_negative_asset_value_is_refused(self, ledger):
        with pytest.raises(positions.InvalidPosition) as raised:
            services.create_asset(
                ledger,
                name="Plot",
                currency="TZS",
                value_minor=-1,
                valued_on="2026-02-01",
                owner_id=OWNER,
                today=TODAY,
            )
        assert raised.value.code == "position.amount.negative"


class TestCurrencies:
    def test_two_currencies_are_two_positions_side_by_side(self, ledger):
        """There are no exchange rates in this product.

        `reports.py` already refuses to add a dollar to a shilling; this
        is the same refusal in a different place.
        """
        services.create_financial_account(
            ledger,
            name="CRDB",
            currency="TZS",
            opened_on="2026-01-15",
            opening_balance_minor=400_000,
            owner_id=OWNER,
            today=TODAY,
        )
        services.create_financial_account(
            ledger,
            name="USD savings",
            currency="USD",
            opened_on="2025-05-05",
            opening_balance_minor=120_050,
            owner_id=OWNER,
            today=TODAY,
        )

        totals = services.financial_position(ledger, owner_id=OWNER)["totals"]

        assert [row["currency"] for row in totals] == ["TZS", "USD"]
        assert [row["net_worth_minor"] for row in totals] == [400_000, 120_050]

    def test_an_entry_cannot_mix_two_currencies(self, ledger):
        """`positions.balanced` cannot catch this — it sees integers and
        has no idea which ledger account each belongs to."""
        dollars = db.add_ledger_account(
            ledger,
            name="x",
            classification=positions.ASSET,
            currency="USD",
            owner_id=OWNER,
        )
        shillings = db.add_ledger_account(
            ledger,
            name="y",
            classification=positions.EQUITY,
            currency="TZS",
            owner_id=OWNER,
        )

        with pytest.raises(positions.InvalidPosition) as raised:
            services._post(
                ledger,
                lines=[
                    positions.Line(ledger_account_id=dollars, debit_minor=10),
                    positions.Line(ledger_account_id=shillings, credit_minor=10),
                ],
                entry_date=TODAY,
                currency="USD",
                source=positions.OPENING,
                owner_id=OWNER,
            )
        assert raised.value.code == "position.currency.mixed"

    def test_an_unsupported_currency_is_refused(self, ledger):
        with pytest.raises(Exception):
            services.create_financial_account(
                ledger,
                name="Crypto",
                currency="XBT",
                opened_on="2026-01-15",
                opening_balance_minor=1,
                owner_id=OWNER,
                today=TODAY,
            )


# --- the invariant, after everything -------------------------------------


def a_whole_position(conn, owner: int) -> None:
    """One of everything, including a correction and a restatement."""
    account = services.create_financial_account(
        conn,
        name="CRDB current",
        account_type="bank",
        institution="CRDB",
        currency="TZS",
        opened_on="2026-01-15",
        opening_balance_minor=400_000,
        owner_id=owner,
        today=TODAY,
    )
    services.create_financial_account(
        conn,
        name="USD savings",
        account_type="savings",
        currency="USD",
        opened_on="2025-05-05",
        opening_balance_minor=120_050,
        owner_id=owner,
        today=TODAY,
    )
    plot = services.create_asset(
        conn,
        name="Plot, Mbezi",
        category="land",
        currency="TZS",
        value_minor=25_000_000,
        valued_on="2026-02-01",
        acquired_on="2019-06-01",
        owner_id=owner,
        today=TODAY,
    )
    loan = services.create_liability(
        conn,
        name="NMB home loan",
        category="mortgage",
        lender="NMB",
        currency="TZS",
        original_minor=40_000_000,
        outstanding_minor=12_000_000,
        interest_rate_bp=1550,
        opened_on="2021-03-01",
        owner_id=owner,
        today=TODAY,
    )
    services.revalue_asset(
        conn,
        plot["id"],
        value_minor=31_000_000,
        valued_on="2026-11-01",
        owner_id=owner,
        today=TODAY,
    )
    services.adjust_liability(
        conn,
        loan["id"],
        outstanding_minor=11_000_000,
        effective_on="2026-12-01",
        owner_id=owner,
        today=TODAY,
    )
    opening = [
        entry
        for entry in services.position_history(conn, owner_id=owner)["entries"]
        if entry["reference"] == f"financial_account:{account['id']}"
    ][0]
    services.reverse_entry(conn, opening["id"], owner_id=owner)


class TestTheBooksBalance:
    def test_after_every_operation_in_both_currencies(self, ledger):
        """§8's invariant, asserted over a ledger that has had everything
        done to it: openings, a valuation, an adjustment and a reversal."""
        a_whole_position(ledger, OWNER)

        totals = services.financial_position(ledger, owner_id=OWNER)["totals"]

        assert totals, "a position with records in it reported no totals"
        for row in totals:
            assert row["balances"] is True, row

    def test_the_figures_are_the_ones_arithmetic_gives(self, ledger):
        a_whole_position(ledger, OWNER)

        totals = {
            row["currency"]: row
            for row in services.financial_position(ledger, owner_id=OWNER)["totals"]
        }

        # The account's opening was reversed, so only the plot is left in
        # shillings: 31,000,000 revalued, less 11,000,000 still owed.
        assert totals["TZS"]["assets_minor"] == 31_000_000
        assert totals["TZS"]["liabilities_minor"] == 11_000_000
        assert totals["TZS"]["net_worth_minor"] == 20_000_000
        assert totals["USD"]["net_worth_minor"] == 120_050

    def test_an_empty_position_balances_and_says_it_is_empty(self, ledger):
        position = services.financial_position(ledger, owner_id=OWNER)

        assert position["is_empty"] is True
        assert position["totals"] == []

    def test_cash_recorded_twice_is_reported(self, ledger):
        """§5: do not duplicate what a financial account already holds."""
        services.create_financial_account(
            ledger,
            name="CRDB",
            currency="TZS",
            opened_on="2026-01-15",
            opening_balance_minor=400_000,
            owner_id=OWNER,
            today=TODAY,
        )
        twice = services.create_asset(
            ledger,
            name="Money in the bank",
            category="cash_equivalent",
            currency="TZS",
            value_minor=400_000,
            valued_on="2026-01-15",
            owner_id=OWNER,
            today=TODAY,
        )

        position = services.financial_position(ledger, owner_id=OWNER)
        assert position["possible_duplicates"] == [twice["id"]]
        # Reported, not refused: the figure is still counted, because the
        # engine cannot know whether it is genuinely separate money.
        assert position["totals"][0]["assets_minor"] == 800_000


# --- two accounts in one database ----------------------------------------


class TestOneAccountAtATime:
    def test_a_position_sees_only_its_owner(self, ledger):
        a_whole_position(ledger, OWNER)
        a_whole_position(ledger, OTHER)

        mine = services.financial_position(ledger, owner_id=OWNER)
        theirs = services.financial_position(ledger, owner_id=OTHER)

        assert len(mine["accounts"]) == 2
        assert len(theirs["accounts"]) == 2
        assert {row["id"] for row in mine["accounts"]}.isdisjoint(
            {row["id"] for row in theirs["accounts"]}
        )

    def test_a_record_belonging_to_somebody_else_is_not_found(self, ledger):
        account = services.create_financial_account(
            ledger,
            name="CRDB",
            currency="TZS",
            opened_on="2026-01-15",
            opening_balance_minor=400_000,
            owner_id=OWNER,
            today=TODAY,
        )

        assert services.financial_account(ledger, account["id"], owner_id=OTHER) is None
        assert (
            services.update_financial_account(
                ledger, account["id"], name="Theirs", owner_id=OTHER, today=TODAY
            )
            is None
        )

    def test_another_accounts_entry_cannot_be_reversed(self, ledger):
        a_whole_position(ledger, OWNER)
        theirs = services.position_history(ledger, owner_id=OWNER)["entries"][0]

        assert services.reverse_entry(ledger, theirs["id"], owner_id=OTHER) is None

    def test_another_accounts_lines_are_not_readable(self, ledger):
        """`journal_lines` carries no `user_id`, so a query by `entry_id`
        alone would hand them over to anybody who guessed an id."""
        a_whole_position(ledger, OWNER)
        entry = services.position_history(ledger, owner_id=OWNER)["entries"][0]

        assert db.journal_lines_of(ledger, entry["id"], owner_id=OTHER) == []

    def test_another_accounts_asset_cannot_be_given_a_document(self, ledger):
        plot = services.create_asset(
            ledger,
            name="Plot",
            currency="TZS",
            value_minor=1_000,
            valued_on="2026-02-01",
            owner_id=OWNER,
            today=TODAY,
        )

        assert not db.link_asset_document(ledger, plot["id"], 42, owner_id=OTHER)

    def test_a_balance_read_never_crosses_accounts(self, ledger):
        """`ledger_balances` is one query for the whole chart, which is
        the read most likely to forget its scope."""
        a_whole_position(ledger, OWNER)
        a_whole_position(ledger, OTHER)

        mine = db.ledger_balances(ledger, owner_id=OWNER)
        theirs = db.ledger_balances(ledger, owner_id=OTHER)

        assert set(mine).isdisjoint(set(theirs))

    def test_the_unassigned_sentinel_is_refused(self, ledger):
        """Rule 5's other half, on the new readers."""
        for call in (
            lambda: services.financial_position(ledger, owner_id=db.UNASSIGNED_OWNER),
            lambda: services.list_assets(ledger, owner_id=db.UNASSIGNED_OWNER),
            lambda: db.ledger_balances(ledger, owner_id=db.UNASSIGNED_OWNER),
        ):
            with pytest.raises(ValueError, match="owner"):
                call()
