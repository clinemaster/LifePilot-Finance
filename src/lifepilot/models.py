"""Core record types."""

from __future__ import annotations

import hashlib
from dataclasses import dataclass
from datetime import date as Date, datetime
from .refusals import Refused

UNCATEGORIZED = "uncategorized"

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

    @property
    def is_expense(self) -> bool:
        return self.amount_cents < 0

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
