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

    #: Which part of the list it belongs to.
    #:
    #: Release 2 Phase E. Twenty expense categories in one flat grid is the
    #: thing `transaction_category.dart` warned about — *"twenty categories
    #: look thorough and get used as five, because a person standing at a
    #: till will not scroll"* — so the directive's own answer applies:
    #: *categories should be organized logically*. The group is the server's,
    #: so both sides order them the same way.
    group: str = "other"

    #: Still resolved, no longer offered.
    #:
    #: `shopping` and `bills` have no home in the expanded list, and an id
    #: is **data**: `transactions.category` and `budget_plans.category`
    #: store it. Splitting `bills` into electricity, internet and
    #: subscriptions cannot know which of the three a historical row was,
    #: and renaming it would orphan every row that has it. So they are
    #: retired instead — out of the pickers, resolved everywhere a stored
    #: row is read, and still valid on a row that already carries one.
    #: That is risk **R95** answered by not taking it.
    retired: bool = False


EXPENSE_CATEGORIES: tuple[Category, ...] = (
    Category("food", "Food", EXPENSE, "everyday"),
    Category("transport", "Transport", EXPENSE, "everyday"),
    Category("clothing", "Clothing", EXPENSE, "everyday"),
    Category("entertainment", "Entertainment", EXPENSE, "everyday"),
    Category("subscriptions", "Subscriptions", EXPENSE, "everyday"),
    Category("travel", "Travel", EXPENSE, "everyday"),
    Category("housing", "Housing", EXPENSE, "home"),
    Category("utilities", "Power and water", EXPENSE, "home"),
    Category("internet", "Internet", EXPENSE, "home"),
    Category("household", "Repairs", EXPENSE, "home"),
    Category("education", "Education", EXPENSE, "people"),
    Category("health", "Health", EXPENSE, "people"),
    Category("family", "Family", EXPENSE, "people"),
    Category("religious", "Giving", EXPENSE, "people"),
    Category("loans", "Loans", EXPENSE, "obligations"),
    Category("insurance", "Insurance", EXPENSE, "obligations"),
    Category("taxes", "Taxes", EXPENSE, "obligations"),
    Category("trade", "Business costs", EXPENSE, "obligations"),
    Category("savings", "Savings", EXPENSE, "obligations"),
    Category("shopping", "Shopping", EXPENSE, "everyday"),
    Category("bills", "Bills", EXPENSE, "other", retired=True),
    Category("other", "Other", EXPENSE, "other"),
)

INCOME_CATEGORIES: tuple[Category, ...] = (
    Category("salary", "Salary", INCOME, "earned"),
    Category("business", "Business", INCOME, "earned"),
    Category("freelance", "Freelance", INCOME, "earned"),
    Category("commission", "Commission", INCOME, "earned"),
    Category("rental", "Rent received", INCOME, "assets"),
    Category("agriculture", "Farming", INCOME, "assets"),
    Category("investment", "Investment", INCOME, "assets"),
    Category("dividends", "Dividends", INCOME, "assets"),
    Category("pension", "Pension", INCOME, "support"),
    Category("allowance", "Allowance", INCOME, "support"),
    Category("gift", "Gift", INCOME, "support"),
    Category("refund", "Refund", INCOME, "support"),
    Category("other", "Other", INCOME, "other"),
)

#: What each group is called, in order. The label is English; the app
#: writes its own words, as it does for a category.
GROUPS: tuple[tuple[str, str], ...] = (
    ("everyday", "Everyday"),
    ("home", "The home"),
    ("people", "People and wellbeing"),
    ("obligations", "What has to be paid"),
    ("earned", "Earned"),
    ("assets", "From what you own"),
    ("support", "From somewhere else"),
    ("other", "Other"),
)

ALL: tuple[Category, ...] = EXPENSE_CATEGORIES + INCOME_CATEGORIES


def for_kind(kind: str) -> tuple[Category, ...]:
    """Every category on [kind]'s side, retired ones included.

    Validation reads this, which is why it does **not** filter: a row
    already filed under `bills` has to stay editable, and `is_valid` is
    what decides. Use [offered] for anything a person chooses from.
    """
    return INCOME_CATEGORIES if kind == INCOME else EXPENSE_CATEGORIES


def offered(kind: str) -> tuple[Category, ...]:
    """The categories a person may pick from, in group order.

    The difference from [for_kind] is the whole of retirement: a category
    stops being offered long before it stops being readable.
    """
    order = {key: index for index, (key, _) in enumerate(GROUPS)}
    return tuple(
        sorted(
            (one for one in for_kind(kind) if not one.retired),
            key=lambda one: order.get(one.group, len(order)),
        )
    )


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
