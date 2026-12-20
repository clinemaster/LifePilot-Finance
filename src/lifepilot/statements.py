"""Income statements, statements of financial position, and comparisons.

Release 2 Phase K. The arithmetic and the vocabulary of a financial
statement, with no database, no clock and no framework in it — so every
rule here is tested as a table of cases, the way `positions.py` and
`exchange.py` are.

## It computes no balance, and that is the point

§14 of the directive asks for no competing balance calculation engine,
and the way to honour that is not to write one carefully: it is to have
nothing here that could be one. Every figure this module touches arrives
**already summed** by `db.ledger_balances`, which is the function Phase I
established and Phase 2 extended. What this adds is *shape* — which
account belongs on which line, what the subtotals are, what two periods
have to say about each other, and what a reader has to be told before
they trust the total.

So there is no SQL here, no `services` import, and no way to reach a
journal line. A defect in this file can make a statement badly organised;
it cannot make a figure wrong.

## An income statement reads the ledger, not `transactions`

§3 asks for transfers, loan proceeds and loan principal repayments to be
excluded from income and expense totals — and in this design that is not
a filter, it is a consequence. None of those three ever posts to an
income or an expense account: a transfer moves between two assets, a loan
moves between an asset and a liability, and a principal repayment reduces
a liability. Only the **interest** part of a repayment reaches an expense
account, which is exactly what §3 asks for in its own sentence about
loan interest.

That also fixes, by construction, the limitation Phase 2 had to disclose:
`reports.py` counts transaction rows and therefore misses the interest
inside one. A statement built from the ledger counts lines, and the
interest is a line.

## Which window each half asks for

- An **income statement** is a *period*: what moved between two dates.
- A **statement of financial position** is a *moment*: what was held on
  one date, counting everything that ever happened up to it.

§4 says so directly — *"do not calculate asset and liability balances by
simply summing transactions inside the selected reporting period"* — and
it is the commonest way a statement of position comes out wrong. The two
windows are both `db.ledger_balances`; what differs is whether `since` is
passed.

## A percentage with nothing underneath it is not a percentage

§6 asks to *"avoid misleading percentages when the comparison baseline is
zero or unavailable"*. [change] returns `None` for the percentage in that
case rather than zero or infinity, because all three readings of "spending
went from nothing to 400,000" are wrong: 0% says nothing changed, and an
infinite or 100% figure says something a reader will take as a measured
fact. The absolute difference is always available and always true, so the
honest answer is the one and not the other.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from . import categories
from . import positions
from . import refusals
from .wording import ENGLISH, SWAHILI


class InvalidStatement(refusals.Refused):
    """A statement that cannot be produced as asked."""


# --- what goes on which line ---------------------------------------------

#: The sections of an income statement, in the order they are read.
#:
#: These are `categories.py`'s own groups, reused rather than re-grouped —
#: so a category added there appears on a statement without anybody
#: touching this file, and the words on the two screens cannot disagree.
#: §3 lists its examples by category (*salary and wages, business income,
#: freelance income…*), and every one of them is in one of these.
INCOME_GROUPS = ("earned", "assets", "support", "other")
EXPENSE_GROUPS = ("everyday", "home", "people", "obligations", "other")

#: The sections of a statement of financial position.
#:
#: §4 lists eight kinds of asset and five of liability, and they map onto
#: what Phase I already stores: an **account**'s type for the first four,
#: an **asset**'s category for the rest, and a **liability**'s category
#: for the second list. Nothing here invents a taxonomy.
ASSET_SECTIONS = (
    ("cash", (positions.CASH,)),
    ("bank", (positions.BANK, positions.MOBILE_MONEY)),
    ("savings", (positions.SAVINGS, positions.INVESTMENT)),
    ("property", (positions.LAND, positions.BUILDING)),
    ("vehicles", (positions.VEHICLE, positions.EQUIPMENT)),
    (
        "other_assets",
        (
            positions.CASH_EQUIVALENT,
            positions.SAVINGS_INVESTMENT,
            positions.OTHER_ASSET,
        ),
    ),
)

LIABILITY_SECTIONS = (
    ("loans", (positions.BANK_LOAN, positions.PERSONAL_LOAN)),
    ("mortgages", (positions.MORTGAGE, positions.VEHICLE_FINANCE)),
    ("cards", (positions.CREDIT_CARD,)),
    ("other_debts", (positions.OTHER_LIABILITY,)),
)


def section_for(kind: str, *, liability: bool = False) -> str:
    """Which section of the statement a record's kind belongs on.

    Falls back to the catch-all rather than raising: a kind a newer server
    knows and this build does not must still appear **somewhere** on a
    statement, because leaving it off would change the total. A figure in
    the wrong section is a presentation defect; a figure missing from the
    total is a wrong statement.
    """
    sections = LIABILITY_SECTIONS if liability else ASSET_SECTIONS
    for name, kinds in sections:
        if kind in kinds:
            return name
    return "other_debts" if liability else "other_assets"


# --- the lines themselves -------------------------------------------------


@dataclass(frozen=True, slots=True)
class Line:
    """One row of a statement: what it is called, and how much."""

    key: str
    minor: int

    #: How many postings are behind it, so a reader can tell a line made
    #: of one entry from a line made of forty — and so a client knows
    #: whether expanding it is worth a tap.
    count: int = 0

    #: The ledger account this line sums, where there is exactly one.
    #: Zero for a subtotal or a line that merges several. It is what a
    #: drill-through asks for, and it is an id rather than a name because
    #: a name is a label and labels are the edge's business.
    ledger_account_id: int = 0


@dataclass(frozen=True, slots=True)
class Section:
    """A group of lines with a subtotal."""

    key: str
    lines: list[Line] = field(default_factory=list)

    @property
    def minor(self) -> int:
        return sum(line.minor for line in self.lines)

    @property
    def is_empty(self) -> bool:
        return not self.lines


def grouped(lines: list[Line], order: tuple[str, ...], *, of_kind: str) -> list[Section]:
    """Lines arranged into the sections they belong to, in reading order.

    An empty section is **dropped**, not shown as zero: a statement with
    *Support income — nil* on it for somebody who has never had any is a
    statement padded with absences, and §11 asks for professional
    formatting. A section somebody *did* have and no longer does is
    different, and shows as zero, because the figure is a fact about the
    period rather than about the person.
    """
    by_group: dict[str, list[Line]] = {name: [] for name in order}

    for line in lines:
        found = categories.find(line.key, of_kind)
        group = found.group if found is not None else "other"
        by_group.setdefault(group if group in by_group else "other", []).append(line)

    return [
        Section(key=name, lines=by_group[name])
        for name in order
        if by_group.get(name)
    ]


# --- the two statements ---------------------------------------------------


@dataclass(frozen=True, slots=True)
class IncomeStatement:
    """What was earned and spent over a period, and what that left."""

    currency: str
    income: list[Section]
    expenses: list[Section]

    @property
    def total_income(self) -> int:
        return sum(section.minor for section in self.income)

    @property
    def total_expenses(self) -> int:
        return sum(section.minor for section in self.expenses)

    @property
    def net_minor(self) -> int:
        """§3's formula, spelled once.

        Positive is a surplus and negative is a deficit; the word is the
        edge's business, because *surplus* and *ziada* are the same fact.
        """
        return self.total_income - self.total_expenses

    @property
    def is_surplus(self) -> bool:
        return self.net_minor >= 0

    @property
    def is_empty(self) -> bool:
        return not (self.income or self.expenses)


@dataclass(frozen=True, slots=True)
class PositionStatement:
    """What was held and owed on one date, and what that left."""

    currency: str
    assets: list[Section]
    liabilities: list[Section]

    @property
    def total_assets(self) -> int:
        return sum(section.minor for section in self.assets)

    @property
    def total_liabilities(self) -> int:
        return sum(section.minor for section in self.liabilities)

    @property
    def net_worth_minor(self) -> int:
        return positions.net_worth(
            assets_minor=self.total_assets, liabilities_minor=self.total_liabilities
        )

    def balances(self, *, equity_minor: int, income_minor: int, expense_minor: int) -> bool:
        """§4's *total assets = total liabilities + net worth*, proved.

        Checked against the **ledger's own** equity and result accounts
        rather than against `net_worth_minor`, which would be the
        tautology Phase I's mock shipped for one commit: `assets -
        liabilities == assets - liabilities` is true for every input there
        is. This can come out false, which is the only reason to print it.
        """
        return positions.equation_holds(
            assets_minor=self.total_assets,
            liabilities_minor=self.total_liabilities,
            equity_minor=equity_minor,
            income_minor=income_minor,
            expense_minor=expense_minor,
        )


# --- comparing two of them ------------------------------------------------


@dataclass(frozen=True, slots=True)
class Change:
    """What one figure did between two periods."""

    was_minor: int
    now_minor: int

    @property
    def difference_minor(self) -> int:
        return self.now_minor - self.was_minor

    @property
    def percent(self) -> float | None:
        """The change as a percentage, or **None** when there is no base.

        §6: *avoid misleading percentages when the comparison baseline is
        zero or unavailable.* All three of the available lies are worse
        than silence — 0% says nothing changed, 100% and infinity both
        say something a reader takes as measured — and the absolute
        difference beside it is always true.

        A float here and nowhere else in this product, deliberately: this
        is a **ratio for a human to read**, not money, and rounding it to
        one decimal place for display is the edge's business. Rule 2 is
        about amounts, and nothing downstream stores or sums this.
        """
        if self.was_minor == 0:
            return None
        return (self.difference_minor / abs(self.was_minor)) * 100.0

    @property
    def grew(self) -> bool:
        return self.difference_minor > 0

    @property
    def is_unchanged(self) -> bool:
        return self.difference_minor == 0


def change(was: int, now: int) -> Change:
    return Change(was_minor=was, now_minor=now)


def compared(
    was: list[Section], now: list[Section]
) -> list[tuple[str, Change]]:
    """Each section's subtotal, before and after, in the later ordering.

    A section present in only one of the two periods still appears, with
    zero on the side it is missing from — because *you had no rental
    income last year and 2,400,000 this year* is the most interesting row
    a comparison can hold, and dropping it would hide exactly that.
    """
    before = {section.key: section.minor for section in was}
    after = {section.key: section.minor for section in now}

    return [
        (key, change(before.get(key, 0), after.get(key, 0)))
        for key in list(after) + [k for k in before if k not in after]
    ]


# --- what a reader has to be told (§10) -----------------------------------

#: Why a statement might not be the whole truth.
#:
#: §10 asks for incomplete records to be identified, estimated valuations
#: disclosed and missing information named — and for nothing to be
#: fabricated or silently assumed to be zero. These are the four things
#: this product can actually know about itself, and each one is a sentence
#: the edge words in the reader's language.
#:
#: They are **notes on the statement**, not refusals. A person with one
#: unposted transaction still wants their statement; what they must not
#: get is a statement that looks complete.
UNPOSTED_TRANSACTIONS = "unposted_transactions"
STALE_VALUATION = "stale_valuation"
UNCONVERTED_CURRENCY = "unconverted_currency"
OUT_OF_BALANCE = "out_of_balance"

DISCLOSURES = (
    UNPOSTED_TRANSACTIONS,
    STALE_VALUATION,
    UNCONVERTED_CURRENCY,
    OUT_OF_BALANCE,
)

#: How old a valuation may be before a statement says so, in days.
#:
#: Eighteen months. Long enough that somebody who valued their land last
#: year is not nagged, short enough that a figure from three years ago is
#: not presented as a current worth. §10 asks for estimated valuations to
#: be disclosed, and the honest reading is that every valuation in this
#: product is an estimate — what the note is really about is *how old* an
#: estimate, which is a fact the ledger holds exactly.
STALE_AFTER_DAYS = 548


@dataclass(frozen=True, slots=True)
class Disclosure:
    """One thing a reader has to know before trusting the total."""

    kind: str

    #: How many records it concerns, where that is the useful part — two
    #: unposted transactions is a different statement from two hundred.
    count: int = 0

    #: The currency or code it concerns, where it is about one.
    code: str = ""

    def __post_init__(self) -> None:
        if self.kind not in DISCLOSURES:
            raise InvalidStatement("disclosure", "statement.disclosure.unknown")


def is_reliable(disclosures: list[Disclosure]) -> bool:
    """Whether the statement can be read as complete.

    **Out of balance is the only one that makes it unreliable.** The other
    three are things a reader should know and can act on — a transaction
    to file, a valuation to refresh, a rate to record — and a statement
    carrying them is still a true statement of what is recorded. A ledger
    that does not balance is not.
    """
    return not any(one.kind == OUT_OF_BALANCE for one in disclosures)


# --- the words ------------------------------------------------------------

#: English and Kiswahili for everything this module names.
#:
#: Section keys rather than category ids: a category's own label is
#: `categories.label_for`'s job and is already translated, so repeating it
#: here would be the second copy of a catalogue this project refuses
#: everywhere else.
LABELS: dict[str, dict[str, str]] = {
    # Income sections.
    "earned": {ENGLISH: "Earned income", SWAHILI: "Mapato ya kazi"},
    "assets": {ENGLISH: "Income from what you own", SWAHILI: "Mapato ya mali"},
    "support": {ENGLISH: "Support and other receipts", SWAHILI: "Msaada na mapokezi mengine"},
    # Expense sections.
    "everyday": {ENGLISH: "Everyday spending", SWAHILI: "Matumizi ya kila siku"},
    "home": {ENGLISH: "Home", SWAHILI: "Nyumbani"},
    "people": {ENGLISH: "Family and health", SWAHILI: "Familia na afya"},
    "obligations": {ENGLISH: "Obligations", SWAHILI: "Wajibu"},
    "other": {ENGLISH: "Other", SWAHILI: "Nyingine"},
    # Statement of financial position.
    "cash": {ENGLISH: "Cash", SWAHILI: "Fedha taslimu"},
    "bank": {ENGLISH: "Bank and mobile money", SWAHILI: "Benki na pesa ya simu"},
    "savings": {ENGLISH: "Savings and investments", SWAHILI: "Akiba na uwekezaji"},
    "property": {ENGLISH: "Land and property", SWAHILI: "Ardhi na majengo"},
    "vehicles": {ENGLISH: "Vehicles and equipment", SWAHILI: "Magari na vifaa"},
    "other_assets": {ENGLISH: "Other assets", SWAHILI: "Mali nyingine"},
    "loans": {ENGLISH: "Loans", SWAHILI: "Mikopo"},
    "mortgages": {ENGLISH: "Mortgages and vehicle finance", SWAHILI: "Rehani na mikopo ya magari"},
    "cards": {ENGLISH: "Credit cards", SWAHILI: "Kadi za mkopo"},
    "other_debts": {ENGLISH: "Other debts", SWAHILI: "Madeni mengine"},
    # The words a rendered document needs. They are here rather than in
    # the renderer because the renderer makes bytes and has no reader: it
    # takes a `Document` whose strings are already in the right language,
    # which is what keeps English out of `backend/lifepilot_api/`.
    "income_statement": {ENGLISH: "Income Statement", SWAHILI: "Taarifa ya Mapato"},
    "position_statement": {
        ENGLISH: "Statement of Financial Position",
        SWAHILI: "Taarifa ya Hali ya Kifedha",
    },
    "as_at": {ENGLISH: "As at {date}", SWAHILI: "Kufikia {date}"},
    "income_heading": {ENGLISH: "Income", SWAHILI: "Mapato"},
    "expenses_heading": {ENGLISH: "Expenses", SWAHILI: "Matumizi"},
    "assets_heading": {ENGLISH: "Assets", SWAHILI: "Mali"},
    "liabilities_heading": {ENGLISH: "Liabilities", SWAHILI: "Madeni"},
    "total_income": {ENGLISH: "Total income", SWAHILI: "Jumla ya mapato"},
    "total_expenses": {ENGLISH: "Total expenses", SWAHILI: "Jumla ya matumizi"},
    "total_assets": {ENGLISH: "Total assets", SWAHILI: "Jumla ya mali"},
    "total_liabilities": {ENGLISH: "Total liabilities", SWAHILI: "Jumla ya madeni"},
    "net_worth": {ENGLISH: "Net worth", SWAHILI: "Thamani halisi"},
    "surplus": {ENGLISH: "Net surplus", SWAHILI: "Ziada halisi"},
    "deficit": {ENGLISH: "Net deficit", SWAHILI: "Upungufu halisi"},
    "converted_note": {
        ENGLISH: "Figures converted to {code} at the rates recorded for this date.",
        SWAHILI: "Takwimu zimebadilishwa kuwa {code} kwa viwango vilivyorekodiwa kwa tarehe hii.",
    },
    "nothing_recorded": {
        ENGLISH: "Nothing was recorded for this period.",
        SWAHILI: "Hakuna kilichorekodiwa kwa kipindi hiki.",
    },
    "overtaken": {
        ENGLISH: (
            "This copy was issued earlier. Later corrections mean the same "
            "period now reads differently."
        ),
        SWAHILI: (
            "Nakala hii ilitolewa awali. Marekebisho ya baadaye yanafanya "
            "kipindi hicho kisomeke tofauti sasa."
        ),
    },
    # Disclosures.
    UNPOSTED_TRANSACTIONS: {
        ENGLISH: (
            "{count} recorded transactions name no account, so they are not "
            "in these figures."
        ),
        SWAHILI: (
            "Miamala {count} iliyorekodiwa haitaji akaunti, kwa hiyo haimo "
            "kwenye takwimu hizi."
        ),
    },
    STALE_VALUATION: {
        ENGLISH: (
            "{count} assets were last valued more than eighteen months ago. "
            "Their worth today may differ."
        ),
        SWAHILI: (
            "Mali {count} zilithaminiwa mara ya mwisho zaidi ya miezi kumi na "
            "minane iliyopita. Thamani yake leo inaweza kuwa tofauti."
        ),
    },
    UNCONVERTED_CURRENCY: {
        ENGLISH: (
            "{code} has no exchange rate on record, so it is shown on its "
            "own and is not in any combined total."
        ),
        SWAHILI: (
            "{code} haina kiwango cha ubadilishaji kilichorekodiwa, kwa hiyo "
            "inaonyeshwa peke yake na haimo kwenye jumla yoyote ya pamoja."
        ),
    },
    OUT_OF_BALANCE: {
        ENGLISH: (
            "The books do not balance for {code}. This statement should not "
            "be relied on until that is understood."
        ),
        SWAHILI: (
            "Vitabu havilingani kwa {code}. Taarifa hii isitegemewe mpaka "
            "hilo lieleweke."
        ),
    },
}


def label_for(value: str, language: str = ENGLISH, **parts: object) -> str:
    """The reader's word for a section or a disclosure.

    Falls back to a de-slugged form rather than raising, which is
    `categories.label_for`'s arrangement and for its reason: a key a newer
    server knows and this build does not should read as *Other assets*
    rather than as nothing at all.
    """
    found = LABELS.get(value)
    if found is None:
        return value.replace("_", " ").capitalize()

    return found.get(language, found[ENGLISH]).format(**parts)
