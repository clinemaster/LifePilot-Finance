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
converting between them: there are no exchange rates anywhere in this
product, and inventing one inside a bookkeeping entry would be the worst
place in the system to put a guess.

A journal entry therefore carries one currency and every line in it
carries that one. An account in dollars and an account in shillings are
two ledgers that never meet, and a position is reported as a list — one
figure per currency — which is exactly how `reports.py` already refuses to
sum across currencies (`totals` is a list, one entry per currency).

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

#: The three classifications this phase posts to.
#:
#: Income and expense are deliberately **absent**. §13 of the directive
#: puts automatic posting of ordinary income and expenses in a later
#: phase, and a classification nothing can post to would be a declared
#: thing nothing reads — the shape this project refuses everywhere else.
#: Adding the other two is additive, in the phase that earns them.
ASSET = "asset"
LIABILITY = "liability"
EQUITY = "equity"

CLASSIFICATIONS = (ASSET, LIABILITY, EQUITY)

#: Which side of an entry increases a balance of each classification.
#:
#: The one table every sign in this module comes from. An asset grows on
#: the debit side; a liability and equity grow on the credit side.
INCREASES_ON_DEBIT = frozenset({ASSET})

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

SYSTEM_EQUITY = (OPENING_BALANCES, REVALUATIONS)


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

SOURCES = (OPENING, VALUATION, ADJUSTMENT, REVERSAL)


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
    *, assets_minor: int, liabilities_minor: int, equity_minor: int
) -> bool:
    """Whether `assets = liabilities + net worth` for one currency.

    The invariant §8 names. It is checked per currency and never across
    them, because adding a dollar to a shilling is the one arithmetic this
    product does not do.
    """
    return assets_minor == liabilities_minor + equity_minor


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
