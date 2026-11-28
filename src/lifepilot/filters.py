"""How a caller narrows a set of transactions.

One value object, and one place that turns it into SQL. The storage layer
uses it to page through rows and the reporting layer uses it to total the
same rows; if each built its own WHERE clause, a summary strip would
eventually disagree with the list above it, which is the single most
expensive kind of bug a ledger can have.

Stdlib only, like everything else below the interface layer.
"""

from __future__ import annotations

from dataclasses import dataclass


@dataclass(frozen=True, slots=True)
class TransactionQuery:
    """A filter over the transactions table.

    Every field narrows; an unset field does not. `None` and empty mean the
    same thing — "do not narrow on this" — so a caller can build one of
    these straight from absent query parameters without special cases.
    """

    #: Inclusive ISO date bounds.
    start: str | None = None
    end: str | None = None

    #: "income", "expense", or None for both sides of the ledger.
    kind: str | None = None

    #: Category ids. Empty means every category.
    categories: tuple[str, ...] = ()

    #: ISO 4217 code. None means every currency.
    currency: str | None = None

    #: Free text. Every word must appear in the description or the category,
    #: so a second word narrows the result rather than widening it — which
    #: is what someone typing a second word is trying to do.
    text: str | None = None

    #: Account name, kept because the storage layer has always had it.
    account: str | None = None

    def words(self) -> list[str]:
        return (self.text or "").split()

    def where(self) -> tuple[str, list[object]]:
        """The SQL fragment and its parameters, for a `WHERE 1=1` prefix."""
        sql: list[str] = []
        params: list[object] = []

        if self.start:
            sql.append("AND date >= ?")
            params.append(self.start)
        if self.end:
            sql.append("AND date <= ?")
            params.append(self.end)

        # The sign is the type. A zero amount counts as neither, which is
        # correct: it is money that did not move.
        if self.kind == "income":
            sql.append("AND amount_cents > 0")
        elif self.kind == "expense":
            sql.append("AND amount_cents < 0")

        if self.categories:
            placeholders = ",".join("?" for _ in self.categories)
            sql.append(f"AND category IN ({placeholders})")
            params.extend(self.categories)

        if self.currency:
            sql.append("AND currency = ?")
            params.append(self.currency)

        if self.account:
            sql.append("AND account = ?")
            params.append(self.account)

        for word in self.words():
            sql.append("AND (description LIKE ? OR category LIKE ?)")
            like = f"%{_escape_like(word)}%"
            params.extend((like, like))

        clause = " ".join(sql)
        if any(self.words()):
            # ESCAPE applies to the whole statement, not per-pattern, so it
            # is appended once. Without it a description containing "100%"
            # would match everything.
            clause = clause.replace("LIKE ?", "LIKE ? ESCAPE '\\'")

        return (" " + clause if clause else ""), params


def _escape_like(word: str) -> str:
    return word.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")


@dataclass(frozen=True, slots=True)
class CurrencyTotals:
    """What one currency's worth of the filtered set adds up to.

    Per currency, and never summed across currencies: adding shillings to
    dollars needs an exchange rate, and inventing one in a totals query is
    how a ledger starts lying. Expenses are a positive magnitude and `net`
    keeps its sign, matching the convention `reports.Summary` already uses.
    """

    currency: str
    income: int = 0
    expense: int = 0
    count: int = 0

    @property
    def net(self) -> int:
        return self.income - self.expense
