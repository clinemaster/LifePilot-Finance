"""What somebody owns, what they owe, and the bookkeeping underneath.

Release 2 Phase I. The vocabulary and the arithmetic of a financial
position, with no database, no clock and no framework in it — so every
rule here is tested as a table of cases, the way `recurrence.py` and
`wallet/expiry.py` are.

## Why this is an engine module and not a Django app

A financial account, an asset and a liability are **financial records that
hold figures**, which is the test CLAUDE.md states for this boundary: the
ORM holds identity, custody and operational state, and never a financial
record. `recurring_schedules` settled the same question in Release 2 Phase
A and is the precedent — it lives behind `db.py`'s own migration runner,
has no ORM model, and must not get one.

Three things fall out for nothing, as they did there: the CLI reaches
these tables without a line of extra work, `tests/test_isolation.py`
covers the new functions by walking the engine with `inspect`, and
Architecture Rule 3 is not strained.

The one thing an asset has that an engine table cannot hold is a
**supporting document**, which is bytes and therefore the wallet's
(decision D67). An asset points at one by id across the two runners, the
way every `user_id` already does, and the edge is what checks the document
belongs to the same owner — see `lifepilot_api/positions.py`.

## A balance is a history, added up

Nothing stores "what this account is worth now". Every balance — an
account's, an asset's, a liability's, the net worth — is derived from the
journal lines behind it.

That is `savings.py`'s decision, quoted because it is the same one for the
same reason: *"A stored balance would be a second source of truth and the
first thing to go stale."* It costs a sum per read and buys the property
this phase exists to establish: the figure on a card and the entries
behind it cannot disagree, and a correction to an entry needs no
bookkeeping anywhere else.

It is also what makes Phase 2 possible. "Automatic balance updates through
subsequent financial transactions" is, in this design, nothing more than
*more journal entries* — no column to keep in step, no recomputation, no
migration.

## An opening balance is not income

The mandatory decision in §2 of the directive, and the thing the whole
module is shaped around. Somebody who has banked for fifteen years before
installing LifePilot has a balance, not fifteen years of income.

So an opening balance posts against **equity** ([OPENING_BALANCES]) and
never against a category, never into `transactions`, and never through
`reports.py`. It cannot move a summary, fill a budget bar or change a
savings rate, because nothing that computes those can see a journal line.
`transactions` and `journal_entries` are separate tables on purpose.

## Debits, credits, and which way round they go

The convention is the ordinary one and is worth stating once, because
every sign error in double-entry comes from leaving it implicit:

- an **asset** increases on the **debit** side;
- a **liability** and **equity** increase on the **credit** side.

So an opening cash balance of 400,000 is `Dr Cash 400,000 / Cr Opening
balances 400,000`, and a loan of 1,000,000 outstanding is `Dr Opening
balances 1,000,000 / Cr Loan 1,000,000`. Both entries balance, and after
both the equation holds:

    assets - liabilities = equity

[balanced] is what refuses an entry that does not, and
[equation_holds] is what the tests assert over a whole ledger.

## One currency per entry

Multi-currency is supported by **keeping currencies apart**, not by
converting inside the books. A journal entry carries one currency and
every line in it carries that one. An account in dollars and an account
in shillings are two ledgers that never meet, and a position is reported
as a list — one figure per currency — which is exactly how `reports.py`
already refuses to sum across currencies.

Phase 2 added exchange rates, and that sentence survives it unchanged,
because of **where** the rates are. A rate converts a figure at the
moment somebody reads a report in a chosen currency; it never reaches a
journal line. So the books stay in the currency the money was actually
in, a conversion is always reproducible from the rate and date recorded
beside it, and the one arithmetic this product refuses — adding a dollar
to a shilling and storing the answer as a fact — is still refused. See
`exchange.py`.

## Income and expense arrive in Phase 2

This module shipped with three classifications and a note saying the
other two were a later phase's: *"a classification nothing can post to
would be a declared thing nothing reads"*. Phase 2 is the phase that
earns them, so [INCOME] and [EXPENSE] are here now, and with them the
seven events a transaction can be.

Two consequences worth knowing before reading the rest:

- **The equation grows two terms.** `assets = liabilities + equity`
  becomes `assets = liabilities + equity + income - expense`, which is
  the same statement with the year's result not yet closed into equity.
  [equation_holds] takes both and defaults them to zero, so a Phase 1
  caller asking the Phase 1 question still gets the Phase 1 answer.
- **An event is derived, never stored.** `kind_of` already says *"the
  sign is the type. Storing a separate type column would create a second
  source of truth that could contradict the amount"*, and [event_for] is
  that rule carried forward: the sign plus what the transaction points at
  gives exactly one of the seven, with no column to contradict.

## Interest is basis points, because it is not a float

`interest_rate_bp` is hundredths of a percent as an integer: 12.5% is
1250. Rule 2's discipline applied past money — the directive asks for
decimal-safe values and no floating point, and a rate stored as `0.125`
is the one field on a loan that would have reintroduced one.
"""

from __future__ import annotations

from dataclasses import dataclass

from . import currencies
from . import refusals
from .wording import ENGLISH, SWAHILI, LANGUAGES


class InvalidPosition(refusals.Refused):
    """A financial account, asset, liability or entry that cannot be saved.

    One class for the four, because they refuse for the same kinds of
    reason — a name that is blank, a type nothing recognises, a date that
    is not a date, an amount that is not an amount — and the code carries
    which. `backend/api/errors.py` names it in `FIELD_ERRORS`, without
    which it would answer 500 rather than a field-keyed 400 (the defect
    Phase C found with `InvalidSchedule`).
    """


# --- what kind of thing it is --------------------------------------------

#: The kinds of financial account somebody can hold.
#:
#: Ids, never labels. The words are `refusals`'/`phrases`' job on the
#: Python side and the ARB's in the app, which is what lets the same six
#: ids be read in Kiswahili without this module knowing there is such a
#: language.
#:
#: `other` is last and is the default for the same reason
#: `wallet/kinds.py`'s is: somebody opening an account they cannot classify
#: should not have to classify it before the balance is safe.
CASH = "cash"
BANK = "bank"
MOBILE_MONEY = "mobile_money"
SAVINGS = "savings"
INVESTMENT = "investment"
OTHER_ACCOUNT = "other"

ACCOUNT_TYPES = (CASH, BANK, MOBILE_MONEY, SAVINGS, INVESTMENT, OTHER_ACCOUNT)

#: Which account types name an institution.
#:
#: Cash in a tin has no provider, and a form that asked for one would be
#: asking a question with no answer. The field is optional everywhere; this
#: is only what a form should bother showing.
HAS_INSTITUTION = (BANK, MOBILE_MONEY, SAVINGS, INVESTMENT)

#: What an asset can be.
#:
#: `cash_equivalent` is here and is the one to be careful with — see
#: [duplicates_an_account]. The directive asks for "cash and cash
#: equivalents **where represented as non-duplicated financial assets**",
#: which is a warning rather than a category: money already recorded as a
#: financial account must not be recorded again as an asset, or the
#: position counts it twice.
CASH_EQUIVALENT = "cash_equivalent"
SAVINGS_INVESTMENT = "savings_investment"
LAND = "land"
BUILDING = "building"
VEHICLE = "vehicle"
EQUIPMENT = "equipment"
OTHER_ASSET = "other"

ASSET_CATEGORIES = (
    CASH_EQUIVALENT,
    SAVINGS_INVESTMENT,
    LAND,
    BUILDING,
    VEHICLE,
    EQUIPMENT,
    OTHER_ASSET,
)

#: The asset categories a financial account already represents.
#:
#: Recording a bank balance as a financial account *and* as a cash asset
#: is the commonest way a statement of position comes out wrong, and it is
#: an honest mistake: both are true statements about the same money. The
#: engine cannot forbid it — somebody may hold cash that is genuinely not
#: in any account they have recorded — so it is **reported** rather than
#: refused, and the review step says so in words.
OVERLAPS_ACCOUNTS = (CASH_EQUIVALENT, SAVINGS_INVESTMENT)

#: What somebody can owe.
BANK_LOAN = "bank_loan"
PERSONAL_LOAN = "personal_loan"
MORTGAGE = "mortgage"
VEHICLE_FINANCE = "vehicle_finance"
CREDIT_CARD = "credit_card"
OTHER_LIABILITY = "other"

LIABILITY_CATEGORIES = (
    BANK_LOAN,
    PERSONAL_LOAN,
    MORTGAGE,
    VEHICLE_FINANCE,
    CREDIT_CARD,
    OTHER_LIABILITY,
)

#: Which liabilities carry a repayment schedule worth asking about.
HAS_REPAYMENT = (BANK_LOAN, PERSONAL_LOAN, MORTGAGE, VEHICLE_FINANCE)


# --- the chart of accounts -----------------------------------------------

#: The five classifications a ledger account can have.
#:
#: Three of them shipped in Phase 1 under a note saying income and expense
#: were a later phase's, because *"a classification nothing can post to
#: would be a declared thing nothing reads"*. Phase 2 posts to them, so
#: they are here — and the addition is additive in the way Rule 4 means:
#: no existing account changes classification, and a ledger that has never
#: posted a transaction holds none of the new kind.
ASSET = "asset"
LIABILITY = "liability"
EQUITY = "equity"
INCOME = "income"
EXPENSE = "expense"

CLASSIFICATIONS = (ASSET, LIABILITY, EQUITY, INCOME, EXPENSE)

#: Which of the five are *positions* — the things a statement of financial
#: position is made of, and the only ones Phase 1 knew about.
#:
#: The other two are *results*: they measure a period rather than a moment,
#: and in a system that closed its books each year they would be emptied
#: into equity. Nothing here closes anything, which is a deliberate
#: limitation and the reason [equation_holds] takes them as separate terms.
POSITION_CLASSIFICATIONS = (ASSET, LIABILITY, EQUITY)
RESULT_CLASSIFICATIONS = (INCOME, EXPENSE)

#: Which side of an entry increases a balance of each classification.
#:
#: The one table every sign in this module comes from. An asset and an
#: expense grow on the **debit** side; a liability, equity and income grow
#: on the **credit** side.
#:
#: Expense sits with asset for a reason worth stating, because it is the
#: pairing people misremember: spending money is `Dr Expense / Cr Cash`,
#: so the expense side has to be the debit side for the entry to balance
#: against an asset that fell.
INCREASES_ON_DEBIT = frozenset({ASSET, EXPENSE})

#: The two equity accounts the engine keeps for every owner.
#:
#: They exist so that entries balance. Somebody's net worth is **not**
#: read from them — it is `assets - liabilities`, derived, so that a
#: missing or double-posted equity line could never make the position look
#: right while being wrong.
#:
#: `opening_balances` is the contra for what was true on the day somebody
#: started; `revaluations` is the contra for every restatement afterwards,
#: which is what keeps a revalued plot of land from looking like income.
OPENING_BALANCES = "opening_balances"
REVALUATIONS = "revaluations"

#: Where the two halves of a currency exchange meet.
#:
#: Release 2 Phase L, §10, and the account that makes the whole event
#: possible without breaking anything.
#:
#: ## Why an exchange is two entries and not one
#:
#: Phase I's rule is that **one entry is single-currency**, and
#: `services._post` enforces it against the chart: an entry debiting a
#: shilling account and crediting a dollar one would *balance* — the
#: integers would match — and mean nothing, because the two figures are
#: not in the same unit.
#:
#: An exchange is the one event that genuinely spans two currencies. So it
#: is **two entries**, one per currency, each balanced in its own:
#:
#:     TZS entry:  credit the shilling account   2,700,000
#:                 debit  fx_clearing (TZS)      2,700,000
#:     USD entry:  debit  the dollar account         1,000
#:                 credit fx_clearing (USD)          1,000
#:
#: Both balance, neither mixes a unit, and `journal_entries.exchange_of`
#: ties them into one financial event. That is how double entry has always
#: handled a cross-currency transfer, and it needed no exception to a rule
#: this product already had.
#:
#: ## What the account holds afterwards
#:
#: Offsetting balances in two currencies whose *values* differ by whatever
#: the rate was. That difference is the realised exchange difference, and
#: leaving it visible in a named account is what §7 asks for — *exchange
#: differences must be handled consistently and transparently* — rather
#: than being absorbed into an asset's carrying value where nobody would
#: find it.
#:
#: It is classified as **equity** rather than income or expense,
#: deliberately: moving your own money between your own currencies is not
#: earning or spending, which is §10's own instruction in as many words.
FX_CLEARING = "fx_clearing"

SYSTEM_EQUITY = (OPENING_BALANCES, REVALUATIONS, FX_CLEARING)

#: What selling something for more or less than its carrying value makes.
#:
#: Phase 2, and the one pair of accounts in this module that exists because
#: of a sentence in the directive rather than because of double entry:
#: *"record any gain or loss appropriately where the required cost-basis
#: information exists"*. A disposal is the only event where the two sides
#: of an entry are genuinely different figures — what the asset was carried
#: at, and what somebody was paid for it — so the difference has to land
#: somewhere, and these are where.
#:
#: They are a **gain** and a **loss** rather than one signed account,
#: because a reader asking "did I sell anything at a loss this year" should
#: not have to read the sign of a figure to find out.
GAIN_ON_DISPOSAL = "gain_on_disposal"
LOSS_ON_DISPOSAL = "loss_on_disposal"

SYSTEM_INCOME = (GAIN_ON_DISPOSAL,)
SYSTEM_EXPENSE = (LOSS_ON_DISPOSAL,)

#: Every system account, with the classification each must be created as.
#:
#: A map rather than three tuples, because `services._system_account`
#: takes the classification from here instead of being told it at each
#: call site — a gain created as an expense would balance every entry it
#: appeared in and be wrong in every report.

SYSTEM_ACCOUNTS = {
    OPENING_BALANCES: EQUITY,
    REVALUATIONS: EQUITY,
    FX_CLEARING: EQUITY,
    GAIN_ON_DISPOSAL: INCOME,
    LOSS_ON_DISPOSAL: EXPENSE,
}


# --- the ledger account a category posts to ------------------------------

#: What separates a category's ledger account key from a system one.
#:
#: `income:salary`, `expense:food`. The prefix is what makes the two
#: namespaces unable to collide, and it is a **key**, never a label: the
#: words are `categories.label_for`'s job, as they are everywhere else.
#:
#: One account per category per currency, created on first use the way the
#: equity accounts are. The alternative — one income account with the
#: category in a line memo — would make a per-category ledger impossible to
#: read without parsing prose, and a chart of accounts that cannot be read
#: by category is not a chart of accounts.
INCOME_PREFIX = "income:"
EXPENSE_PREFIX = "expense:"


def category_account_key(classification: str, category: str) -> str:
    """The ledger account key a category's postings go to."""
    if classification == INCOME:
        return f"{INCOME_PREFIX}{category}"
    if classification == EXPENSE:
        return f"{EXPENSE_PREFIX}{category}"
    raise InvalidPosition("classification", "position.unknown", code=str(classification))


def category_of_key(key: str) -> str:
    """The category a ledger account key names, or the empty string.

    The other direction, for a reader that has a chart row and wants to
    label it. Empty for a system account, which is a different kind of
    thing and is labelled by [label_for].
    """
    for prefix in (INCOME_PREFIX, EXPENSE_PREFIX):
        if key.startswith(prefix):
            return key[len(prefix) :]
    return ""


# --- what an entry is for ------------------------------------------------

#: Why a journal entry exists. Stored, and never guessed from its shape.
#:
#: A reader looking at a 400,000 debit to Cash cannot tell from the
#: numbers whether somebody is opening their books, correcting a typo or
#: restating a valuation — and those are three different facts about the
#: same money. `reversal` is the fourth and is a reversal of one of the
#: others.
OPENING = "opening"
VALUATION = "valuation"
ADJUSTMENT = "adjustment"
REVERSAL = "reversal"

#: The seven a transaction produces (Phase 2).
#:
#: The source of a transaction's entry is the **event**, not the word
#: "transaction". A reader of the history is asking what happened, and
#: *Loan repayment* answers that where *Transaction* would make them open
#: the entry and work it out from the accounts it touched.
INCOME_RECEIVED = "income"
EXPENSE_PAID = "expense"
TRANSFER = "transfer"
LOAN_DISBURSEMENT = "loan_disbursement"
LOAN_REPAYMENT = "loan_repayment"
ASSET_PURCHASE = "asset_purchase"
ASSET_SALE = "asset_sale"

#: The seven events, in the order §3 of the directive lists them.
EVENTS = (
    INCOME_RECEIVED,
    EXPENSE_PAID,
    TRANSFER,
    LOAN_DISBURSEMENT,
    LOAN_REPAYMENT,
    ASSET_PURCHASE,
    ASSET_SALE,
)

SOURCES = (OPENING, VALUATION, ADJUSTMENT, REVERSAL) + EVENTS


# --- what a transaction points at ----------------------------------------

#: What the other side of a transaction is, when it has one.
#:
#: The empty string is the ordinary case and means *nothing* — plain
#: income or a plain expense, where the other side is a category rather
#: than a record somebody keeps.
NO_COUNTERPART = ""
COUNTERPART_ACCOUNT = "account"
COUNTERPART_LIABILITY = "liability"
COUNTERPART_ASSET = "asset"

COUNTERPARTS = (
    NO_COUNTERPART,
    COUNTERPART_ACCOUNT,
    COUNTERPART_LIABILITY,
    COUNTERPART_ASSET,
)

#: The sign and the counterpart, to the event they mean.
#:
#: Keyed on `(is_expense, counterpart_kind)`, and **complete**: every one
#: of the eight combinations is either an event or deliberately absent.
#: Both absences are the same absence — an asset bought with money coming
#: *in*, or a loan repaid with money coming in, is not a thing that
#: happens, and [event_for] refuses it rather than guessing.
_EVENT_BY_SHAPE = {
    (False, NO_COUNTERPART): INCOME_RECEIVED,
    (True, NO_COUNTERPART): EXPENSE_PAID,
    (False, COUNTERPART_ACCOUNT): TRANSFER,
    (True, COUNTERPART_ACCOUNT): TRANSFER,
    (False, COUNTERPART_LIABILITY): LOAN_DISBURSEMENT,
    (True, COUNTERPART_LIABILITY): LOAN_REPAYMENT,
    (False, COUNTERPART_ASSET): ASSET_SALE,
    (True, COUNTERPART_ASSET): ASSET_PURCHASE,
}


def event_for(*, is_expense: bool, counterpart_kind: str) -> str:
    """Which of the seven events a transaction is.

    **Derived, never stored**, which is `services.kind_of`'s rule carried
    one step further: *"the sign is the type. Storing a separate type
    column would create a second source of truth that could contradict the
    amount, and the contradiction would be invisible until a total came
    out wrong."* An `event` column could say *loan repayment* on a row
    whose counterpart is an asset, and nothing would notice.

    The sign says which way the money went and the counterpart says what
    was on the other side of it; between them there is exactly one
    answer.
    """
    kind = counterpart_kind or NO_COUNTERPART
    if kind not in COUNTERPARTS:
        raise InvalidPosition("counterpart_kind", "position.counterpart.unknown")

    found = _EVENT_BY_SHAPE.get((bool(is_expense), kind))
    if found is None:  # pragma: no cover - the table above has no holes
        raise InvalidPosition("counterpart_kind", "position.counterpart.unknown")
    return found


#: Which events need a financial account named on the transaction.
#:
#: All seven, and that is not a tautology worth skipping: it is why §3's
#: first requirement is a column on `transactions` rather than a rule. An
#: expense that does not say which account it came out of cannot be posted
#: at all, because there is no second line to write.
NEEDS_ACCOUNT = EVENTS

#: Which events need the counterpart to be a record of a particular kind.
COUNTERPART_FOR = {
    TRANSFER: COUNTERPART_ACCOUNT,
    LOAN_DISBURSEMENT: COUNTERPART_LIABILITY,
    LOAN_REPAYMENT: COUNTERPART_LIABILITY,
    ASSET_PURCHASE: COUNTERPART_ASSET,
    ASSET_SALE: COUNTERPART_ASSET,
}


# --- limits --------------------------------------------------------------

#: How long a name may be. The same ceiling a goal and a schedule have.
MAX_NAME = 80

#: How long an institution, lender or description may be.
MAX_INSTITUTION = 120
MAX_DESCRIPTION = 500

#: The highest interest rate that is a rate rather than a typo, in basis
#: points. 1,000% — absurd, and still an order of magnitude above any real
#: lender, which is what a sanity ceiling should be: it catches `12500`
#: typed for 12.5% without ever refusing something true.
MAX_RATE_BP = 100_000

#: How far back an effective date may sit.
#:
#: Sixty years, which is `document_form_screen`'s own floor for a birth
#: certificate and for the same reason: somebody establishing a position
#: may be valuing land their family has held since before they were born.
MAX_YEARS_BACK = 60


@dataclass(frozen=True, slots=True)
class Balance:
    """One currency's worth of something, as the ledger has it.

    Never summed with another `Balance` of a different currency — see the
    module docstring. `reports.py` already refuses that for `totals`, and
    this is the same refusal in a different place.
    """

    currency: str
    minor: int

    def __post_init__(self) -> None:
        if not currencies.is_supported(self.currency):
            raise InvalidPosition(
                "currency", "currency.unsupported", code=str(self.currency)
            )


@dataclass(frozen=True, slots=True)
class Line:
    """One side of one entry.

    Exactly one of [debit_minor] and [credit_minor] is non-zero. Both zero
    is a line that says nothing and both set is a line that says two
    things; [balanced] refuses either, because a ledger whose lines can
    mean anything is a ledger nothing can be proved about.
    """

    ledger_account_id: int
    debit_minor: int = 0
    credit_minor: int = 0
    memo: str = ""

    @property
    def is_empty(self) -> bool:
        return self.debit_minor == 0 and self.credit_minor == 0

    @property
    def is_both(self) -> bool:
        return self.debit_minor != 0 and self.credit_minor != 0


def balanced(lines: list[Line]) -> None:
    """Refuse anything that is not a balanced double entry.

    Four separate refusals, because they are four different mistakes and
    telling somebody "that entry is wrong" helps nobody:

    - **nothing to post** — an entry with no lines;
    - **a line that says nothing, or two things** — zero on both sides, or
      a figure on both;
    - **a negative figure** — a debit of minus 500 is a credit of 500, and
      allowing both spellings would mean every reader of this table has to
      know that;
    - **debits and credits that disagree** — the one the whole method is
      for.

    Raises rather than returning a bool. A caller that posted an unbalanced
    entry and carried on would have corrupted the one invariant this phase
    exists to establish, and that must not be possible to do by ignoring a
    return value.
    """
    if not lines:
        raise InvalidPosition("lines", "ledger.entry.empty")

    for line in lines:
        if line.is_empty or line.is_both:
            raise InvalidPosition("lines", "ledger.line.one_sided")
        if line.debit_minor < 0 or line.credit_minor < 0:
            raise InvalidPosition("lines", "ledger.line.negative")

    debits = sum(line.debit_minor for line in lines)
    credits = sum(line.credit_minor for line in lines)
    if debits != credits:
        raise InvalidPosition(
            "lines",
            "ledger.entry.unbalanced",
            debits=str(debits),
            credits=str(credits),
        )


def signed(classification: str, *, debit_minor: int, credit_minor: int) -> int:
    """What one line does to the balance of an account of that kind.

    The only place in the engine that turns a debit and a credit into a
    figure with a direction, so there is one line to get wrong rather than
    one per reader.
    """
    if classification in INCREASES_ON_DEBIT:
        return debit_minor - credit_minor
    return credit_minor - debit_minor


def opening_lines(
    *, ledger_account_id: int, equity_account_id: int, classification: str, minor: int
) -> list[Line]:
    """The two lines that state an opening balance.

    An **asset** is debited and equity credited; a **liability** is the
    other way round. A negative opening balance is a real thing — an
    overdrawn current account — and it simply swaps the sides, which is
    why this works off the sign rather than refusing one.
    """
    if minor == 0:
        raise InvalidPosition("amount", "ledger.opening.zero")

    grows_on_debit = classification in INCREASES_ON_DEBIT
    magnitude = abs(minor)
    # An overdrawn asset or an over-repaid liability is the same two lines
    # the other way up.
    debit_side = grows_on_debit if minor > 0 else not grows_on_debit

    if debit_side:
        return [
            Line(ledger_account_id=ledger_account_id, debit_minor=magnitude),
            Line(ledger_account_id=equity_account_id, credit_minor=magnitude),
        ]
    return [
        Line(ledger_account_id=equity_account_id, debit_minor=magnitude),
        Line(ledger_account_id=ledger_account_id, credit_minor=magnitude),
    ]


def restatement_lines(
    *,
    ledger_account_id: int,
    equity_account_id: int,
    classification: str,
    was_minor: int,
    now_minor: int,
) -> list[Line]:
    """The two lines that move a balance from one figure to another.

    **The difference, not the new figure.** A valuation that posted the
    whole new value would double the asset, and an adjustment that did it
    would be worse — the history would show a plot of land bought twice.

    Returns an empty list when nothing moved, which the caller reads as
    *there is no entry to post*: writing a journal entry with two zero
    lines would be a dated record that nothing happened, and a position
    with a hundred of those is a history nobody can read.
    """
    difference = now_minor - was_minor
    if difference == 0:
        return []

    return opening_lines(
        ledger_account_id=ledger_account_id,
        equity_account_id=equity_account_id,
        classification=classification,
        minor=difference,
    )


def movement_lines(
    *,
    debit_account_id: int,
    credit_account_id: int,
    minor: int,
    memo: str = "",
) -> list[Line]:
    """One figure, debited to one account and credited to another.

    The primitive every Phase 2 event is built from, and the reason there
    is one: [opening_lines] works off a *classification* and a signed
    amount, which is right for an opening balance (where one side is always
    equity) and wrong for a transfer (where both sides are assets and
    neither is "the account"). This takes the two sides as given and lets
    the caller decide which is which from the event.

    A negative figure swaps the sides rather than being refused, for
    [opening_lines]' reason: an expense corrected to a smaller figure is a
    movement the other way up, and allowing both spellings of that would
    mean every reader had to know which.
    """
    if minor == 0:
        raise InvalidPosition("amount", "ledger.opening.zero")

    debit_side, credit_side = (
        (debit_account_id, credit_account_id)
        if minor > 0
        else (credit_account_id, debit_account_id)
    )
    magnitude = abs(minor)

    return [
        Line(ledger_account_id=debit_side, debit_minor=magnitude, memo=memo),
        Line(ledger_account_id=credit_side, credit_minor=magnitude, memo=memo),
    ]


def income_lines(*, account_id: int, category_id: int, minor: int) -> list[Line]:
    """Money in: the account grows, the income category records it.

    `Dr Cash / Cr Income`. §3's first event, and the one whose shape every
    reader already knows — which is why the three that follow are written
    as deviations from it rather than from first principles.
    """
    return movement_lines(
        debit_account_id=account_id, credit_account_id=category_id, minor=minor
    )


def expense_lines(*, account_id: int, category_id: int, minor: int) -> list[Line]:
    """Money out: the account falls, the expense category records it.

    `Dr Expense / Cr Cash` — the sides of [income_lines] swapped, with the
    debit on the expense because that is the side an expense grows on.
    """
    return movement_lines(
        debit_account_id=category_id, credit_account_id=account_id, minor=minor
    )


def transfer_lines(*, from_account_id: int, to_account_id: int, minor: int) -> list[Line]:
    """Money between two of somebody's own accounts.

    `Dr Destination / Cr Source`. **Neither side is income or an expense**,
    which is the directive's own emphasis and the reason a transfer cannot
    be recorded as a pair of ordinary transactions: two rows would be an
    expense and an income to every report that reads them, and the person's
    month would show money earned and spent that never existed.

    `reports.py` already refuses to count the `transfers` category for
    exactly that reason, and this is the ledger half of the same decision.
    """
    return movement_lines(
        debit_account_id=to_account_id, credit_account_id=from_account_id, minor=minor
    )


def loan_disbursement_lines(
    *, account_id: int, liability_account_id: int, minor: int
) -> list[Line]:
    """A loan arriving: the account grows and so does what is owed.

    `Dr Cash / Cr Loan`. **Not income**, which is the directive's emphasis
    and the commonest way a position comes out wrong: borrowed money
    increases what somebody holds and what they owe by the same figure, so
    their net worth does not move at all. Recorded as income it would
    inflate a month's earnings and a savings rate, and leave the loan
    invisible.
    """
    return movement_lines(
        debit_account_id=account_id, credit_account_id=liability_account_id, minor=minor
    )


def loan_repayment_lines(
    *,
    account_id: int,
    liability_account_id: int,
    principal_minor: int,
    interest_account_id: int = 0,
    interest_minor: int = 0,
) -> list[Line]:
    """A repayment: principal reduces the debt, interest is an expense.

    `Dr Loan (principal) / Dr Interest (interest) / Cr Cash (the total)` —
    the one event in this phase that posts **three** lines, and the reason
    it has to.

    §3: *"record interest and charges separately as expenses"* and *"loan
    principal repayments must not be classified as expenses"*. Those are
    one requirement read from both ends. Paying 240,000 of which 40,000 is
    interest leaves somebody 240,000 poorer in cash, 200,000 less in debt,
    and 40,000 worse off — and only the last of those is an expense. Post
    the whole payment as an expense and the debt never falls; post the
    whole payment against the debt and the interest disappears.

    Interest is optional because a repayment with none is ordinary — an
    interest-free family loan, or a schedule whose interest the user has
    not split out — and the honest answer there is two lines rather than a
    zero-valued third. [balanced] would refuse that third line anyway.
    """
    if principal_minor < 0 or interest_minor < 0:
        raise InvalidPosition("amount", "position.amount.negative")
    if interest_minor and not interest_account_id:
        raise InvalidPosition("interest_minor", "position.interest.unaccounted")

    total = principal_minor + interest_minor
    if total == 0:
        raise InvalidPosition("amount", "ledger.opening.zero")

    lines = []
    if principal_minor:
        lines.append(
            Line(ledger_account_id=liability_account_id, debit_minor=principal_minor)
        )
    if interest_minor:
        lines.append(
            Line(ledger_account_id=interest_account_id, debit_minor=interest_minor)
        )
    lines.append(Line(ledger_account_id=account_id, credit_minor=total))
    return lines


def asset_purchase_lines(
    *, account_id: int, asset_account_id: int, minor: int
) -> list[Line]:
    """Buying something: the money becomes the thing.

    `Dr Asset / Cr Cash`. **Not an expense**, for [loan_disbursement_lines]'
    reason read the other way: buying a vehicle converts one asset into
    another and leaves net worth where it was. A month in which somebody
    bought a car is not a month in which they spent its price.
    """
    return movement_lines(
        debit_account_id=asset_account_id, credit_account_id=account_id, minor=minor
    )


def asset_sale_lines(
    *,
    account_id: int,
    asset_account_id: int,
    proceeds_minor: int,
    carrying_minor: int,
    gain_account_id: int = 0,
    loss_account_id: int = 0,
) -> list[Line]:
    """Selling something: the thing becomes money, and the difference shows.

    The only event where the two sides are genuinely different figures.
    What the account receives is the **proceeds**; what leaves the books is
    what the asset was **carried at**; the difference is a gain or a loss:

        Dr Cash 17,000,000 / Cr Vehicle 20,000,000 / Dr Loss 3,000,000

    §3 asks for this *"where the required cost-basis information exists"*,
    and the caller is what knows whether it does — `carrying_minor` is the
    ledger's own figure for the asset, which exists whenever the asset was
    recorded here. Where the two figures are equal there is no third line,
    which is the ordinary case for something sold at its last valuation.

    Both account ids are optional because only one of them can be needed,
    and asking a caller for the one it will not use invites it to pass the
    wrong one. The refusal names which is missing.
    """
    if proceeds_minor < 0 or carrying_minor < 0:
        raise InvalidPosition("amount", "position.amount.negative")
    if proceeds_minor == 0 and carrying_minor == 0:
        raise InvalidPosition("amount", "ledger.opening.zero")

    difference = proceeds_minor - carrying_minor
    if difference > 0 and not gain_account_id:
        raise InvalidPosition("proceeds_minor", "position.disposal.unaccounted")
    if difference < 0 and not loss_account_id:
        raise InvalidPosition("proceeds_minor", "position.disposal.unaccounted")

    lines = []
    if proceeds_minor:
        lines.append(Line(ledger_account_id=account_id, debit_minor=proceeds_minor))
    if carrying_minor:
        lines.append(
            Line(ledger_account_id=asset_account_id, credit_minor=carrying_minor)
        )
    if difference > 0:
        lines.append(Line(ledger_account_id=gain_account_id, credit_minor=difference))
    elif difference < 0:
        lines.append(Line(ledger_account_id=loss_account_id, debit_minor=-difference))
    return lines


def exchange_lines(
    *, account_id: int, clearing_account_id: int, minor: int, out: bool
) -> list[Line]:
    """One side of a currency exchange, in one currency.

    Release 2 Phase L, §10. Called **twice** for one exchange — once for
    the currency leaving and once for the currency arriving — because
    Phase I's rule that one entry is single-currency is not negotiable and
    an exchange is the one event that genuinely spans two.

    `out=True` is the money leaving: `Cr Account / Dr fx_clearing`, so the
    account falls and the clearing account carries what left.
    `out=False` is the money arriving: `Dr Account / Cr fx_clearing`.

    ## Neither side is income or an expense

    §10 says it plainly — *do not classify the exchanged principal as
    income or expense* — and [FX_CLEARING] is **equity**, so neither half
    can reach an income statement however it is read. That is the same
    structural guarantee a transfer has, and for the same reason: moving
    your own money between your own currencies earns nothing and spends
    nothing.

    A **fee** is different and is not in here. §10 asks for fees to be
    recorded separately as expenses, and they are: an ordinary expense
    posting in the fee's own currency, which is why this builder takes no
    fee parameter at all. A fee folded in here would be an expense hiding
    inside equity.
    """
    if minor <= 0:
        raise InvalidPosition("amount", "position.amount.not_positive")

    if out:
        return movement_lines(
            debit_account_id=clearing_account_id,
            credit_account_id=account_id,
            minor=minor,
        )
    return movement_lines(
        debit_account_id=account_id,
        credit_account_id=clearing_account_id,
        minor=minor,
    )


def reversing(lines: list[Line]) -> list[Line]:
    """The same lines, the other way up.

    What a reversal posts. A reversal is a **new entry** rather than a
    deletion, which is the whole of its value: the original stays, the
    correction stands beside it, and the audit history shows that somebody
    changed their mind rather than showing nothing at all.
    """
    return [
        Line(
            ledger_account_id=line.ledger_account_id,
            debit_minor=line.credit_minor,
            credit_minor=line.debit_minor,
            memo=line.memo,
        )
        for line in lines
    ]


def equation_holds(
    *,
    assets_minor: int,
    liabilities_minor: int,
    equity_minor: int,
    income_minor: int = 0,
    expense_minor: int = 0,
) -> bool:
    """Whether the books balance, for one currency.

        assets = liabilities + equity + income - expense

    The invariant §8 of Phase 1 named, with the two terms Phase 2 added.
    Nothing here closes a period, so a year's income and expense sit in
    their own accounts rather than having been folded into equity — and
    the equation has to carry them explicitly or every ledger that has
    ever posted a transaction would read as out of balance.

    Both default to zero, so a Phase 1 caller asking the Phase 1 question
    still gets the Phase 1 answer. That is not only for compatibility: a
    position read *before* any transaction was posted genuinely has no
    result terms, and a default of zero is the true figure rather than a
    convenience.

    Checked per currency and never across them, because adding a dollar to
    a shilling is the one arithmetic this product does not do.
    """
    return assets_minor == liabilities_minor + equity_minor + income_minor - expense_minor


def net_worth(*, assets_minor: int, liabilities_minor: int) -> int:
    """What somebody is worth, in one currency.

    Derived from the two sides rather than read from the equity accounts,
    deliberately. If it were read from equity, an entry that posted to an
    asset and forgot its equity line would leave the position looking
    coherent while being wrong; derived, the same mistake shows up
    immediately as [equation_holds] returning false.
    """
    return assets_minor - liabilities_minor


# --- validation ----------------------------------------------------------


def valid_name(value: str, *, field: str = "name") -> str:
    name = (value or "").strip()
    if not name:
        raise InvalidPosition(field, "position.name.required")
    if len(name) > MAX_NAME:
        raise InvalidPosition(field, "position.name.too_long", limit=str(MAX_NAME))
    return name


def valid_account_type(value: str | None) -> str:
    kind = (value or OTHER_ACCOUNT).strip().lower()
    if kind not in ACCOUNT_TYPES:
        raise InvalidPosition("account_type", "position.account.type_unknown")
    return kind


def valid_asset_category(value: str | None) -> str:
    kind = (value or OTHER_ASSET).strip().lower()
    if kind not in ASSET_CATEGORIES:
        raise InvalidPosition("category", "position.asset.category_unknown")
    return kind


def valid_liability_category(value: str | None) -> str:
    kind = (value or OTHER_LIABILITY).strip().lower()
    if kind not in LIABILITY_CATEGORIES:
        raise InvalidPosition("category", "position.liability.category_unknown")
    return kind


def valid_rate_bp(value: int | None) -> int:
    """An interest rate in basis points, or zero for *not stated*.

    Zero means nobody said, which is why it is not refused: an
    interest-free loan from a relative is a real liability and the field is
    optional on every category. A rate that is genuinely zero and a rate
    nobody entered are the same to every reader of this figure, which is
    the one case where collapsing two meanings costs nothing.
    """
    if value is None:
        return 0
    rate = int(value)
    if rate < 0:
        raise InvalidPosition("interest_rate_bp", "position.rate.negative")
    if rate > MAX_RATE_BP:
        raise InvalidPosition(
            "interest_rate_bp", "position.rate.too_high", limit=str(MAX_RATE_BP)
        )
    return rate


def valid_text(value: str | None, *, field: str, limit: int) -> str:
    text = (value or "").strip()
    if len(text) > limit:
        raise InvalidPosition(field, "position.text.too_long", limit=str(limit))
    return text


def duplicates_an_account(category: str, *, holds_accounts: bool) -> bool:
    """Whether recording this asset probably double-counts a balance.

    Reported, never refused — see [OVERLAPS_ACCOUNTS]. Somebody may hold
    cash in a tin that is in no account they have recorded, and an engine
    that refused that would be wrong about their actual money in order to
    be right about a heuristic.
    """
    return holds_accounts and category in OVERLAPS_ACCOUNTS

# --- the words --------------------------------------------------------

#: What each id is called, in both languages.
#:
#: Here rather than in `refusals.py` because these are not refusals: they
#: are the labels a picker shows, which is the job `wallet/kinds.py` does
#: for document kinds and in the same shape. The mechanism underneath is
#: `wording.py`'s, shared with the CLI and the dashboard, so adding a
#: seventh asset category is one entry rather than a translation file.
#:
#: The app carries its own copy in its ARB and prefers it, with the
#: server's label as the fallback for an id a newer server knows and the
#: build does not — `DocumentKindLabels`' arrangement, which risk R78
#: showed is the one that keeps a Kiswahili screen Kiswahili.
LABELS: dict[str, dict[str, str]] = {
    # Accounts.
    CASH: {ENGLISH: "Cash", SWAHILI: "Fedha taslimu"},
    BANK: {ENGLISH: "Bank account", SWAHILI: "Akaunti ya benki"},
    MOBILE_MONEY: {ENGLISH: "Mobile money", SWAHILI: "Pesa ya simu"},
    SAVINGS: {ENGLISH: "Savings account", SWAHILI: "Akaunti ya akiba"},
    INVESTMENT: {ENGLISH: "Investment account", SWAHILI: "Akaunti ya uwekezaji"},
    # Assets. `OTHER_ASSET` and `OTHER_LIABILITY` are the same string as
    # `OTHER_ACCOUNT`, so one entry serves all three -- and it has to say
    # something true of all three, which "Other" does.
    CASH_EQUIVALENT: {ENGLISH: "Cash and equivalents", SWAHILI: "Fedha na mfano wake"},
    SAVINGS_INVESTMENT: {
        ENGLISH: "Savings and investments",
        SWAHILI: "Akiba na uwekezaji",
    },
    LAND: {ENGLISH: "Land", SWAHILI: "Ardhi"},
    BUILDING: {ENGLISH: "Building or property", SWAHILI: "Jengo au mali isiyohamishika"},
    VEHICLE: {ENGLISH: "Vehicle", SWAHILI: "Gari"},
    EQUIPMENT: {ENGLISH: "Equipment or valuables", SWAHILI: "Vifaa au vitu vya thamani"},
    # Liabilities.
    BANK_LOAN: {ENGLISH: "Bank loan", SWAHILI: "Mkopo wa benki"},
    PERSONAL_LOAN: {ENGLISH: "Personal loan", SWAHILI: "Mkopo binafsi"},
    MORTGAGE: {ENGLISH: "Mortgage", SWAHILI: "Rehani"},
    VEHICLE_FINANCE: {ENGLISH: "Vehicle financing", SWAHILI: "Mkopo wa gari"},
    CREDIT_CARD: {ENGLISH: "Credit card", SWAHILI: "Kadi ya mkopo"},
    OTHER_ACCOUNT: {ENGLISH: "Other", SWAHILI: "Nyingine"},
    # What an entry was for, for the audit history.
    OPENING: {ENGLISH: "Opening balance", SWAHILI: "Salio la kuanzia"},
    VALUATION: {ENGLISH: "Valuation", SWAHILI: "Tathmini ya thamani"},
    ADJUSTMENT: {ENGLISH: "Adjustment", SWAHILI: "Marekebisho"},
    REVERSAL: {ENGLISH: "Reversal", SWAHILI: "Utenguzi"},
    # The two equity accounts, which appear by name in the history.
    OPENING_BALANCES: {ENGLISH: "Opening balances", SWAHILI: "Salio za kuanzia"},
    REVALUATIONS: {ENGLISH: "Revaluations", SWAHILI: "Tathmini upya"},
    # Phase 2: the seven events a transaction posts. `INCOME_RECEIVED` and
    # `EXPENSE_PAID` are the words a history row reads, which is why they
    # are the plain nouns rather than "Income posting".
    INCOME_RECEIVED: {ENGLISH: "Income", SWAHILI: "Mapato"},
    EXPENSE_PAID: {ENGLISH: "Expense", SWAHILI: "Matumizi"},
    TRANSFER: {ENGLISH: "Transfer", SWAHILI: "Uhamisho"},
    LOAN_DISBURSEMENT: {ENGLISH: "Loan received", SWAHILI: "Mkopo umepokelewa"},
    LOAN_REPAYMENT: {ENGLISH: "Loan repayment", SWAHILI: "Marejesho ya mkopo"},
    ASSET_PURCHASE: {ENGLISH: "Asset purchase", SWAHILI: "Ununuzi wa mali"},
    ASSET_SALE: {ENGLISH: "Asset sale", SWAHILI: "Mauzo ya mali"},
    # And the two disposal accounts, which appear by name in the history
    # the way the equity pair does.
    GAIN_ON_DISPOSAL: {ENGLISH: "Gain on disposal", SWAHILI: "Faida ya mauzo"},
    LOSS_ON_DISPOSAL: {ENGLISH: "Loss on disposal", SWAHILI: "Hasara ya mauzo"},
}


def label_for(value: str, language: str = ENGLISH) -> str:
    """A human label, falling back to the stored id.

    Falls back rather than failing for `categories.label_for`'s reason:
    this is the read path, and a row carrying an id this build has never
    heard of is better shown as that id than as nothing.
    """
    words = LABELS.get(value)
    if not words:
        return value
    return words.get(language) or words.get(ENGLISH) or value
