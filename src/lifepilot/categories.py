"""The categories a transaction can be filed under.

## System-defined, not user-defined

The simplest design that fits the product (and the one the phase brief asks
for): a fixed list, shipped with the application, the same on the server and
in the app. No table, no migration, no per-user rows, no way for the two
sides to disagree about what "food" means.

User-defined categories are a real feature and deliberately not this one.
They bring a table, a uniqueness rule, a merge story for when someone deletes
a category that transactions point at, and a sync problem — all for a product
whose nine expense categories have not yet been used in anger. When the need
is demonstrated rather than assumed, the additive path is a `categories`
table that this list seeds.

## Extending it

Add a tuple here and the same entry to `TransactionCategories` in
`mobile/lib/features/transactions/domain/transaction_category.dart`. The API
test asserting the two lists match will tell you if you only did one.

## Why "other" appears twice

Once per side of the ledger. The id alone does not identify a category —
an expense filed under "other" and income filed under "other" are different
things — so every lookup is scoped by the transaction's type, which is
carried by the sign of the amount.
"""

from __future__ import annotations

from dataclasses import dataclass

from .models import UNCATEGORIZED  # noqa: F401  (re-exported; one definition)

INCOME = "income"
EXPENSE = "expense"


@dataclass(frozen=True, slots=True)
class Category:
    id: str
    label: str
    kind: str


EXPENSE_CATEGORIES: tuple[Category, ...] = (
    Category("food", "Food", EXPENSE),
    Category("transport", "Transport", EXPENSE),
    Category("shopping", "Shopping", EXPENSE),
    Category("housing", "Housing", EXPENSE),
    Category("bills", "Bills", EXPENSE),
    Category("health", "Health", EXPENSE),
    Category("education", "Education", EXPENSE),
    Category("entertainment", "Entertainment", EXPENSE),
    Category("other", "Other", EXPENSE),
)

INCOME_CATEGORIES: tuple[Category, ...] = (
    Category("salary", "Salary", INCOME),
    Category("business", "Business", INCOME),
    Category("freelance", "Freelance", INCOME),
    Category("investment", "Investment", INCOME),
    Category("gift", "Gift", INCOME),
    Category("other", "Other", INCOME),
)

ALL: tuple[Category, ...] = EXPENSE_CATEGORIES + INCOME_CATEGORIES


def for_kind(kind: str) -> tuple[Category, ...]:
    return INCOME_CATEGORIES if kind == INCOME else EXPENSE_CATEGORIES


def find(category_id: str | None, kind: str) -> Category | None:
    """The category with this id on [kind]'s side of the ledger."""
    if not category_id:
        return None
    wanted = category_id.strip().lower()
    for category in for_kind(kind):
        if category.id == wanted:
            return category
    return None


def is_valid(category_id: str | None, kind: str) -> bool:
    return find(category_id, kind) is not None


def label_for(category_id: str | None, kind: str) -> str:
    """A human label, falling back to the stored id.

    Falls back rather than failing because this is the read path, and a row
    categorised by the CSV rules engine can legitimately carry a category
    this list has never heard of — "uncategorized", or whatever a user's own
    import rule assigned. Showing that string is more use than showing
    nothing, and far more use than a crash.
    """
    found = find(category_id, kind)
    if found is not None:
        return found.label
    if not category_id:
        return "Uncategorized"
    return category_id.replace("-", " ").replace("_", " ").title()
