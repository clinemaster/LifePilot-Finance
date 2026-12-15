"""Core record types."""

from __future__ import annotations

import hashlib
from dataclasses import dataclass
from datetime import date as Date, datetime
from .refusals import Refused

UNCATEGORIZED = "uncategorized"

#: Whether a transaction is a record of money that moved.
#:
#: Release 2 Phase B, the owner's decision **Q6**, answer C. The directive
#: asks for two things that pull against each other: an automatically
#: generated entry is *"not proof that money has actually been received or
#: paid"* (section 4), and generated entries *"should contribute to the
#: relevant income summaries and reports"* (section 5). Both at once would
#: put money nobody spent into every figure in the product.
#:
#: So a transaction says which it is, and the engine answers the two
#: questions separately:
#:
#: - **what happened** -- `reports.py`, which counts `confirmed` only;
#: - **what is in my ledger** -- `db.py`'s readers, which count everything,
#:   because a scheduled row the owner cannot see is one they can never
#:   confirm or correct.
#:
#: There is a precedent for a transaction that exists and does not count:
#: transfers have been excluded from every summary since Phase 1. This is
#: the same mechanism with a different reason.
CONFIRMED = "confirmed"
SCHEDULED = "scheduled"

TRANSACTION_STATUSES = (CONFIRMED, SCHEDULED)

#: `schedule_id` on a transaction nobody scheduled.
#:
#: Zero rather than NULL, so the column is NOT NULL with a default and the
#: migration stays additive -- the same shape, and the same reasoning, as
#: `db.UNASSIGNED_OWNER`. No schedule has id 0, so a hand-entered row
#: matches no schedule.
MANUAL = 0

# Tried in order; the first that parses wins. ISO first so unambiguous input
# never gets read as day/month.
DATE_FORMATS = (
    "%Y-%m-%d",
    "%Y/%m/%d",
    "%d/%m/%Y",
    "%m/%d/%Y",
    "%d-%m-%Y",
    "%d.%m.%Y",
    "%d %b %Y",
    "%d %B %Y",
)


def parse_date(value: str) -> Date:
    """Parse a date from the formats banks commonly export."""
    if isinstance(value, datetime):
        return value.date()
    if isinstance(value, Date):
        return value
    text = str(value).strip()
    for fmt in DATE_FORMATS:
        try:
            return datetime.strptime(text, fmt).date()
        except ValueError:
            continue
    raise Refused("date", "parse.date.invalid", value=repr(value))


@dataclass(slots=True)
class Transaction:
    """One recorded movement of money.

    `amount_cents` is signed — negative is money out — and is expressed in
    `currency`'s minor units. For the two-decimal currencies this record was
    first written for, a minor unit is a cent and nothing has changed; for
    TZS it is one whole shilling. See `currencies` for why the column cannot
    simply be renamed.
    """

    date: Date
    description: str
    amount_cents: int
    account: str = "default"
    category: str = UNCATEGORIZED
    notes: str = ""
    id: int | None = None

    #: ISO 4217 code. Empty means "not stated", which is what every row
    #: written before currencies existed says; the reader resolves it.
    currency: str = ""

    #: ISO-8601 UTC timestamps, set by the storage layer on write. Absent on
    #: a record that has not been stored yet, and on rows written before the
    #: columns existed.
    created_at: str | None = None
    updated_at: str | None = None

    #: Whether this is a record of money that moved. See [CONFIRMED].
    #:
    #: Defaulted to `confirmed` rather than left to a caller, because every
    #: row written before Phase B is a record of money that moved and the
    #: default is what keeps that true.
    status: str = CONFIRMED

    #: The schedule that generated this, or [MANUAL].
    #:
    #: A column rather than something read out of the fingerprint: the
    #: directive asks that recurring transactions be identifiable
    #: separately from hand-entered ones, and that should be an indexed
    #: predicate rather than a LIKE over a hash.
    schedule_id: int = MANUAL

    #: Who the money went to or came from, in whatever words were used.
    #:
    #: Free text on purpose, where [payment_method] is a closed list: a
    #: merchant is a name, and a product that only accepts names it has
    #: heard of is one that cannot record the shop on the corner. Empty
    #: when nobody said.
    merchant: str = ""

    #: How it moved — one of `payments.IDS`, or empty.
    #:
    #: Validated in `services`, never here: a dataclass that refused a
    #: value could not load a row written by a newer version of this
    #: engine, and `from_row` has to be able to read anything the column
    #: holds.
    payment_method: str = ""

    @property
    def is_expense(self) -> bool:
        return self.amount_cents < 0

    @property
    def is_confirmed(self) -> bool:
        """Whether this counts towards a figure."""
        return self.status == CONFIRMED

    @property
    def is_scheduled(self) -> bool:
        """Recorded by a schedule and not yet confirmed by anybody.

        Not the same question as [is_recurring]: a schedule that confirms
        its own entries writes rows that are recurring and confirmed from
        the moment they exist.
        """
        return self.status == SCHEDULED

    @property
    def is_recurring(self) -> bool:
        """Whether a schedule wrote this, whatever its status."""
        return self.schedule_id != MANUAL

    @property
    def month(self) -> str:
        """Month key, e.g. '2026-11'."""
        return self.date.strftime("%Y-%m")

    def fingerprint(self, owner_id: int | None = None) -> str:
        """Stable hash used to skip re-importing the same row twice.

        Two things join the hash **only when they are there**, for the same
        reason: a fingerprint that changed shape would make a re-import of an
        already-imported file insert everything a second time.

        The **currency** joins it when the record states one. Rows written
        before currencies existed still hash identically, and two amounts
        that differ only by currency are different money.

        The **owner** joins it when one is given (decision D40, option 2).
        Without it, `transactions.fingerprint UNIQUE` meant two accounts
        could not both record the same transaction — same date, description,
        amount, account — and `INSERT OR IGNORE` dropped the second one
        silently. Not a leak; data loss, which is why no isolation test
        caught it. Folding the owner in means the two hashes differ, so the
        constraint stops being about one installation's single user without
        the table being rebuilt.

        A row stored before the owner joined the hash keeps the hash it has.
        `db.add_transaction` therefore looks for both shapes before
        inserting, so a re-import of a file imported before the upgrade is
        still recognised as a duplicate.
        """
        raw = (
            f"{self.date.isoformat()}|{self.description.strip().lower()}"
            f"|{self.amount_cents}|{self.account.lower()}"
        )
        if self.currency:
            raw += f"|{self.currency.upper()}"
        if owner_id:
            raw += f"|owner:{int(owner_id)}"
        return hashlib.sha256(raw.encode("utf-8")).hexdigest()[:32]

    @classmethod
    def from_row(cls, row) -> "Transaction":
        # The three newest columns are read defensively: a connection opened
        # against a database the migration has not touched yet still has to
        # produce a usable record rather than raise.
        columns = set(row.keys())
        return cls(
            id=row["id"],
            date=Date.fromisoformat(row["date"]),
            description=row["description"],
            amount_cents=row["amount_cents"],
            account=row["account"],
            category=row["category"] or UNCATEGORIZED,
            notes=row["notes"] or "",
            currency=(row["currency"] or "") if "currency" in columns else "",
            created_at=row["created_at"] if "created_at" in columns else None,
            updated_at=row["updated_at"] if "updated_at" in columns else None,
            # Phase B's two, read the same defensive way and for the same
            # reason. A row from before v13 is a record of money that
            # moved and belongs to no schedule, which is exactly what
            # these defaults say.
            status=(row["status"] or CONFIRMED) if "status" in columns else CONFIRMED,
            schedule_id=(
                (row["schedule_id"] or MANUAL) if "schedule_id" in columns else MANUAL
            ),
            # Phase G's two, defensive for the same reason: a row from
            # before v16 was recorded without anybody being asked who it
            # was paid to or how, and the empty string is what says so.
            merchant=(row["merchant"] or "") if "merchant" in columns else "",
            payment_method=(
                (row["payment_method"] or "") if "payment_method" in columns else ""
            ),
        )


@dataclass(slots=True)
class Rule:
    """Maps a description pattern onto a category."""

    pattern: str
    category: str
    priority: int = 100
    is_regex: bool = False
    id: int | None = None


@dataclass(slots=True)
class Budget:
    category: str
    monthly_cents: int
