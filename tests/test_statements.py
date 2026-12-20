"""The statement rules, as tables of cases.

Release 2 Phase K. `src/lifepilot/statements.py` imports no database, no
framework and no clock — like `recurrence.py` and `wallet/expiry.py` — so
every rule in it can be tested as a table rather than through a request.

`tests/test_api_statements.py` drives the endpoints and is where a
statement is checked end to end. This file is for the arithmetic and the
classifications underneath, and it exists because those are the parts
where a wrong answer is **plausible**: a percentage that reads 0% instead
of nothing, a section that quietly swallows a kind nobody classified, a
`balances` check that cannot fail.
"""

from __future__ import annotations

import pytest

from lifepilot import categories, positions, statements
from lifepilot.wording import ENGLISH, SWAHILI


class TestWhichSectionAKindBelongsOn:
    """`section_for`, over every kind the product has.

    §4 lists eight kinds of asset and five of liability. The property
    worth holding is not that each lands somewhere particular — that is a
    presentation choice — but that **none of them lands nowhere**: a
    figure missing from a section is a figure missing from the total, and
    that is a wrong statement rather than an untidy one.
    """

    @pytest.mark.parametrize(
        ("kind", "section"),
        [
            (positions.CASH, "cash"),
            (positions.BANK, "bank"),
            (positions.MOBILE_MONEY, "bank"),
            (positions.SAVINGS, "savings"),
            (positions.INVESTMENT, "savings"),
            (positions.LAND, "property"),
            (positions.BUILDING, "property"),
            (positions.VEHICLE, "vehicles"),
            (positions.EQUIPMENT, "vehicles"),
            (positions.CASH_EQUIVALENT, "other_assets"),
            (positions.SAVINGS_INVESTMENT, "other_assets"),
            (positions.OTHER_ASSET, "other_assets"),
        ],
    )
    def test_every_asset_kind_has_a_section(self, kind, section):
        assert statements.section_for(kind) == section

    @pytest.mark.parametrize(
        ("kind", "section"),
        [
            (positions.BANK_LOAN, "loans"),
            (positions.PERSONAL_LOAN, "loans"),
            (positions.MORTGAGE, "mortgages"),
            (positions.VEHICLE_FINANCE, "mortgages"),
            (positions.CREDIT_CARD, "cards"),
            (positions.OTHER_LIABILITY, "other_debts"),
        ],
    )
    def test_every_liability_kind_has_a_section(self, kind, section):
        assert statements.section_for(kind, liability=True) == section

    def test_a_kind_this_build_has_never_heard_of_still_lands_somewhere(self):
        """The catch-all, and why it is a fallback rather than a refusal.

        A newer server could know a kind this one does not. Leaving such a
        record **off** the statement would change the total, which is the
        one outcome §10 forbids; putting it in the wrong section is a
        presentation defect somebody can see and report.
        """
        assert statements.section_for("quantum_tulips") == "other_assets"
        assert (
            statements.section_for("quantum_tulips", liability=True)
            == "other_debts"
        )

    def test_the_two_tables_share_exactly_one_kind_and_it_is_other(self):
        """`other` is an asset kind *and* a liability kind.

        `positions.OTHER_ASSET` and `positions.OTHER_LIABILITY` are both
        the string `other`, which is why `section_for` takes a keyword
        rather than reading the kind alone: the same id has to answer
        *other assets* on one side of the statement and *other debts* on
        the other. Held as a test because it is the one input where
        forgetting the keyword produces a plausible answer instead of an
        obviously wrong one.
        """
        assets = {kind for _, kinds in statements.ASSET_SECTIONS for kind in kinds}
        debts = {
            kind for _, kinds in statements.LIABILITY_SECTIONS for kind in kinds
        }
        assert assets & debts == {"other"}

        assert statements.section_for("other") == "other_assets"
        assert statements.section_for("other", liability=True) == "other_debts"


class TestTheGroupsAreTheTaxonomyTheProductAlreadyHas:
    """§3's sections are `categories.py`'s groups, and that is a gate.

    The brief asks for income and expenses *by category*, grouped. This
    module invents no taxonomy: the groups are the ones every picker,
    every seeded rule and every budget already uses. A group added to
    `categories` and missing here would put its categories in `other` —
    silently, and correctly as far as the totals go, which is exactly the
    kind of drift nobody notices.
    """

    def test_every_income_group_is_a_category_group(self):
        assert set(statements.INCOME_GROUPS) <= _category_groups()

    def test_every_expense_group_is_a_category_group(self):
        assert set(statements.EXPENSE_GROUPS) <= _category_groups()

    def test_every_shipped_category_has_a_section_to_go_in(self):
        """No category falls between the two lists.

        Read from `categories` rather than listed here, so a category
        added later is covered without anybody remembering to cover it.
        """
        sections = set(statements.INCOME_GROUPS) | set(statements.EXPENSE_GROUPS)
        unplaced = [
            one.id
            for one in categories.ALL
            if one.group not in sections and not categories.is_custom(one.id)
        ]
        assert unplaced == []

    def test_an_account_s_own_category_lands_in_other(self):
        """`custom:` ids have a group of their own, and no section.

        Deliberate: a section per account's invented group would be a
        statement whose shape depends on somebody's naming. They are
        grouped under *Other*, which is a true statement about where they
        sit in this taxonomy.
        """
        assert categories.CUSTOM_GROUP not in statements.INCOME_GROUPS
        assert categories.CUSTOM_GROUP not in statements.EXPENSE_GROUPS


class TestGrouping:
    """`grouped`: lines in, sections out."""

    def test_sections_come_back_in_the_order_given(self):
        """Reading order is the caller's tuple, never the lines' order.

        A statement whose sections appeared in whatever order the SQL
        returned would read differently from one month to the next, and
        §11 asks for professional formatting.
        """
        lines = [
            statements.Line(key="housing", minor=90),
            statements.Line(key="food", minor=50),
            statements.Line(key="health", minor=20),
        ]
        found = statements.grouped(
            lines, statements.EXPENSE_GROUPS, of_kind="expense"
        )
        assert [one.key for one in found] == ["everyday", "home", "people"]

    def test_a_section_with_no_lines_is_absent_rather_than_zero(self):
        """An empty section is left out, not printed at nil.

        §10 forbids fabricating figures, and a statement listing every
        section at zero invents the shape of a year somebody did not
        have. The totals are unaffected either way, which is why this
        needs stating: it is a presentation rule with a reason.
        """
        found = statements.grouped(
            [statements.Line(key="food", minor=50)],
            statements.EXPENSE_GROUPS,
            of_kind="expense",
        )
        assert [one.key for one in found] == ["everyday"]

    def test_a_section_s_total_is_the_sum_of_its_lines(self):
        """`minor` is derived, never stored — Phase I's rule, one layer up.

        There is no `minor=` on a `Section`, which is what makes a
        subtotal that disagrees with its own lines impossible to
        construct rather than merely unlikely.
        """
        found = statements.grouped(
            [
                statements.Line(key="food", minor=50),
                statements.Line(key="transport", minor=30),
            ],
            statements.EXPENSE_GROUPS,
            of_kind="expense",
        )
        everyday = next(one for one in found if one.key == "everyday")
        assert everyday.minor == 80
        assert len(everyday.lines) == 2

    def test_an_unknown_category_is_grouped_rather_than_dropped(self):
        found = statements.grouped(
            [statements.Line(key="nothing_like_this", minor=99)],
            statements.EXPENSE_GROUPS,
            of_kind="expense",
        )
        assert sum(one.minor for one in found) == 99


class TestTheIncomeStatement:
    """`IncomeStatement`'s three derived figures."""

    @pytest.mark.parametrize(
        ("income", "expenses", "net", "surplus"),
        [
            (1_000, 400, 600, True),
            (400, 1_000, -600, False),
            (0, 0, 0, True),
            (500, 500, 0, True),
            (0, 250, -250, False),
            (250, 0, 250, True),
        ],
    )
    def test_net_and_which_word_goes_on_it(self, income, expenses, net, surplus):
        """*Surplus* and *deficit* are two names for one signed figure.

        The pair is tested together because a client shows one word and
        one number, and getting the sign right while getting the word
        wrong is a statement that reads as its own opposite. Nil against
        nil is a surplus of nothing, not a deficit.
        """
        statement = _income(income, expenses)
        assert statement.net_minor == net
        assert statement.is_surplus is surplus

    def test_the_totals_are_the_sums_of_the_sections(self):
        statement = statements.IncomeStatement(
            currency="TZS",
            income=[_section("earned", 700), _section("support", 300)],
            expenses=[_section("home", 250)],
        )
        assert statement.total_income == 1_000
        assert statement.total_expenses == 250
        assert statement.net_minor == 750


class TestTheStatementOfFinancialPosition:
    """`PositionStatement`, and the check that can fail."""

    @pytest.mark.parametrize(
        ("assets", "debts", "worth"),
        [
            (10_000, 4_000, 6_000),
            (4_000, 10_000, -6_000),
            (0, 0, 0),
            (0, 7_500, -7_500),
        ],
    )
    def test_net_worth(self, assets, debts, worth):
        assert _position(assets, debts).net_worth_minor == worth

    def test_balances_compares_the_two_sides_and_can_say_no(self):
        """The property Phase I got wrong twice, held here as a table.

        The first version read `assets - liabilities == assets -
        liabilities`, which is true for every input there is — *a check
        that cannot fail is worse than no check*, because the screen says
        balanced over a ledger that is not. So the table below includes
        rows that must come out **false**, and a check that cannot fail
        cannot pass them.
        """
        statement = _position(10_000, 4_000)

        # assets = liabilities + equity + income - expense
        assert statement.balances(equity_minor=6_000, income_minor=0, expense_minor=0)
        assert statement.balances(
            equity_minor=4_000, income_minor=3_000, expense_minor=1_000
        )

        assert not statement.balances(
            equity_minor=5_999, income_minor=0, expense_minor=0
        )
        assert not statement.balances(
            equity_minor=6_000, income_minor=1, expense_minor=0
        )

    def test_a_ledger_holding_a_debt_still_balances(self):
        """Phase I's second defect, in one line.

        Its fix summed the equity side **unsigned**, and every ledger
        holding a debt came out of balance: an asset's opening credits
        equity and a debt's opening debits it. A borrower is the ordinary
        user of this product, so this row is the common case rather than
        an edge one.
        """
        statement = _position(7_400_000, 7_400_000)
        assert statement.balances(equity_minor=0, income_minor=0, expense_minor=0)


class TestAComparison:
    """`Change`, and §6's rule about a baseline of zero."""

    @pytest.mark.parametrize(
        ("was", "now", "difference", "percent"),
        [
            (1_000, 1_500, 500, 50.0),
            (1_000, 500, -500, -50.0),
            (1_000, 1_000, 0, 0.0),
            # A baseline of zero has **no** percentage, which is the whole
            # of §6's requirement. All three available answers are worse
            # than silence: 0% says nothing changed, 100% and infinity
            # both say something a reader takes as measured.
            (0, 1_500, 1_500, None),
            (0, 0, 0, None),
            (0, -400, -400, None),
            # A negative baseline divides by its **magnitude**, so a
            # deficit that halves reads as an improvement rather than as
            # a decline. The sign of the difference carries the
            # direction; the percentage carries the size.
            (-1_000, -500, 500, 50.0),
            (-1_000, -2_000, -1_000, -100.0),
        ],
    )
    def test_the_three_figures_a_comparison_has(
        self, was, now, difference, percent
    ):
        found = statements.change(was, now)
        assert found.difference_minor == difference
        assert found.percent == percent

    @pytest.mark.parametrize(
        ("was", "now", "grew", "unchanged"),
        [
            (100, 200, True, False),
            (200, 100, False, False),
            (100, 100, False, True),
            (0, 0, False, True),
        ],
    )
    def test_grew_and_is_unchanged(self, was, now, grew, unchanged):
        found = statements.change(was, now)
        assert found.grew is grew
        assert found.is_unchanged is unchanged

    def test_a_percentage_is_a_float_and_nothing_stores_it(self):
        """Rule 2 is about amounts, and this is a ratio.

        Worth stating once: `percent` is the only float this product
        produces, deliberately, because it is a number for a human to
        read rather than money. The two amounts beside it are integers,
        which is what a client sums and stores.
        """
        found = statements.change(300, 450)
        assert isinstance(found.percent, float)
        assert isinstance(found.difference_minor, int)


class TestComparingSections:
    """`compared`: two lists of sections, one list of changes.

    It takes **sections** rather than whole statements, which is what
    keeps it reusable: `services.comparative_statement` calls it twice per
    currency, once for income and once for expenses, and would have
    needed a second function if this had known about either.
    """

    def test_a_section_in_both_periods_is_compared(self):
        found = dict(
            statements.compared(
                [_section("earned", 1_000)], [_section("earned", 1_500)]
            )
        )
        assert found["earned"].difference_minor == 500
        assert found["earned"].percent == 50.0

    def test_a_section_that_appeared_this_period_has_no_baseline(self):
        """*No rental income last year and 2,400,000 this year.*

        The most interesting row a comparison can hold, and the one a
        naive implementation drops — the key is absent from the earlier
        list, not present with a zero. §6's answer to a zero baseline is
        a difference with no percentage, which is this row exactly.
        """
        found = dict(statements.compared([], [_section("assets", 2_400_000)]))

        assert found["assets"].was_minor == 0
        assert found["assets"].now_minor == 2_400_000
        assert found["assets"].difference_minor == 2_400_000
        assert found["assets"].percent is None

    def test_a_section_that_stopped_still_appears(self):
        """Dropping it would report a statement that looks tidier and
        says less: somebody whose rental income ended wants to see the
        row that ended."""
        found = dict(statements.compared([_section("assets", 600)], []))

        assert found["assets"].was_minor == 600
        assert found["assets"].now_minor == 0
        assert found["assets"].percent == -100.0

    def test_the_later_periods_ordering_wins(self):
        """The reader is looking at **this** period's statement.

        Sections only the earlier period had are appended rather than
        interleaved, because their place in the later ordering does not
        exist.
        """
        found = statements.compared(
            [_section("home", 10), _section("people", 20)],
            [_section("everyday", 30), _section("home", 40)],
        )
        assert [key for key, _ in found] == ["everyday", "home", "people"]


class TestWhatAReaderIsTold:
    """The disclosures (§10)."""

    def test_every_disclosure_kind_is_declared(self):
        """The dead-code rule, applied to this catalogue.

        A kind nothing can produce reads as covered. All four are raised
        by `services.statement_disclosures` or by `position_statement`,
        and `tests/test_api_statements.py` reaches each one through an
        endpoint.
        """
        assert set(statements.DISCLOSURES) == {
            statements.UNPOSTED_TRANSACTIONS,
            statements.STALE_VALUATION,
            statements.UNCONVERTED_CURRENCY,
            statements.OUT_OF_BALANCE,
        }

    @pytest.mark.parametrize(
        ("kinds", "reliable"),
        [
            ([], True),
            ([statements.UNPOSTED_TRANSACTIONS], True),
            ([statements.STALE_VALUATION], True),
            ([statements.UNCONVERTED_CURRENCY], True),
            ([statements.UNPOSTED_TRANSACTIONS, statements.STALE_VALUATION], True),
            ([statements.OUT_OF_BALANCE], False),
            ([statements.UNPOSTED_TRANSACTIONS, statements.OUT_OF_BALANCE], False),
        ],
    )
    def test_only_an_unbalanced_ledger_makes_a_statement_unreliable(
        self, kinds, reliable
    ):
        """Three of the four are incomplete, one is wrong.

        An unfiled transaction, a stale valuation and a currency with no
        rate are all things a reader should know and can act on, and a
        statement carrying them is still a true statement of what is
        recorded. A ledger that does not balance is the only one where
        the figures themselves cannot be relied on — §7 asks for an
        imbalance to be *investigated*, which is a different instruction
        from the other three.
        """
        found = [statements.Disclosure(kind=kind) for kind in kinds]
        assert statements.is_reliable(found) is reliable

    def test_eighteen_months_is_the_line_for_a_stale_valuation(self):
        """548 days, and why it is a number rather than a judgement.

        Every valuation in this product is an estimate; what the note is
        about is how **old** one is. Eighteen months is long enough that
        a plot of land or a vehicle has plausibly moved and short enough
        that somebody who valued everything at setup gets told within two
        years. Held here so changing it is a decision rather than a typo.
        """
        assert statements.STALE_AFTER_DAYS == 548


class TestTheWords:
    """`label_for`, in both languages."""

    def test_every_section_key_has_both_languages(self):
        keys = (
            set(statements.INCOME_GROUPS)
            | set(statements.EXPENSE_GROUPS)
            | {key for key, _ in statements.ASSET_SECTIONS}
            | {key for key, _ in statements.LIABILITY_SECTIONS}
        )
        for key in keys:
            assert key in statements.LABELS, key
            for tongue in (ENGLISH, SWAHILI):
                assert statements.LABELS[key][tongue].strip(), (key, tongue)

    def test_kiswahili_is_never_a_copy_of_the_english(self):
        """The rule `tests/test_phrases.py` holds for the CLI catalogue.

        A Kiswahili string identical to its English is an untranslated
        string wearing a translation's clothes, which reads as done.
        """
        same = [
            key
            for key, words in statements.LABELS.items()
            if words[ENGLISH] == words[SWAHILI]
        ]
        assert same == []

    def test_every_placeholder_appears_in_both_languages(self):
        """A `{count}` in one language and not the other.

        `str.format` would silently produce a sentence missing its
        number, which is the worst outcome available: a disclosure saying
        *recorded transactions name no account* without saying how many.
        """
        import re

        for key, words in statements.LABELS.items():
            english = set(re.findall(r"\{(\w+)\}", words[ENGLISH]))
            swahili = set(re.findall(r"\{(\w+)\}", words[SWAHILI]))
            assert english == swahili, key

    @pytest.mark.parametrize("tongue", [ENGLISH, SWAHILI])
    def test_a_disclosure_is_worded_with_its_count(self, tongue):
        sentence = statements.label_for(
            statements.UNPOSTED_TRANSACTIONS, tongue, count=3
        )
        assert "3" in sentence
        assert "{" not in sentence

    def test_an_unknown_key_comes_back_de_slugged(self):
        """Never a raise, and never blank.

        `categories.label_for`'s arrangement: a key a newer server knows
        and this build does not reads as *Other assets* rather than as
        nothing at all. An exception here would turn a missing label into
        a failed statement, which is the trade §10 settles the other way
        — identify what is missing, do not withhold the figures.
        """
        assert statements.label_for("other_holdings") == "Other holdings"
        assert statements.label_for("other_holdings", SWAHILI) == "Other holdings"


def _category_groups() -> set[str]:
    """The ids, not the labels. `categories.GROUPS` is pairs."""
    return {group for group, _ in categories.GROUPS}


def _section(key: str, minor: int) -> statements.Section:
    """A section holding one line of that amount.

    `Section.minor` is a **property** over its lines — there is no field
    to set — which is Phase I's *a balance is derived, never stored* one
    layer up. So a fixture builds the line and lets the subtotal follow.
    """
    return statements.Section(
        key=key, lines=[statements.Line(key=f"{key}_line", minor=minor)]
    )


def _income(income: int, expenses: int) -> statements.IncomeStatement:
    """An income statement with one section a side, for the arithmetic."""
    return statements.IncomeStatement(
        currency="TZS",
        income=[_section("earned", income)],
        expenses=[_section("everyday", expenses)],
    )


def _position(assets: int, debts: int) -> statements.PositionStatement:
    return statements.PositionStatement(
        currency="TZS",
        assets=[_section("cash", assets)],
        liabilities=[_section("loans", debts)],
    )
