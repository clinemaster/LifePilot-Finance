"""The categories a transaction can be filed under.

## System-defined, and since Release 2 Phase E2 user-defined as well

The system list is a fixed tuple, shipped with the application, the same on
the server and in the app: no per-user rows, and no way for the two sides
to disagree about what "food" means. Thirty-five of them.

**An account may also invent its own**, which is what §2 of the directive
asks for when it says categories should be *"configurable without
application code changes for every new category"* — a compiled app cannot
be handed a new icon or a new translation by a configuration file, so the
honest reading is that the extensible half lives in a table. They sit in
`custom_categories` (schema v15) and reach this module as [Category]
objects through [with_custom], so everything below works on both kinds.

Three things make that cheap rather than invasive:

- **A custom id is `custom:` + a slug of its label.** So `custom:shule`
  reads as *Shule* through [label_for]'s existing fallback even where the
  account's list is not at hand — and `label_for` has ten call sites that
  cannot reach a database. The account's list makes the label *exact*; it
  is not what makes it *readable*.
- **The prefix cannot collide with a system id**, which are all `[a-z]+`.
  So a user may name one "Food" — it becomes `custom:food`, a different
  category from `food` — and [is_custom] is a pure function, which is how
  the ARB-key gate and the icon gate skip these without knowing an
  account's rows.
- **A custom label is deliberately not translated.** A user's own word has
  no translation, and inventing one would be fiction. Both languages show
  what they typed.

What a custom category does **not** get: a keyword rule (so a CSV import
will not file into one by itself), an icon of its own (the `?? other` arm
already there answers that), and a place in voice extraction — the reader
infers a side of the ledger from the words it knows, and a word it has
never heard cannot carry one.

## Extending the system list

Add a tuple here and the same entry to `TransactionCategories` in
`mobile/lib/features/transactions/domain/transaction_category.dart`, both
ARB files, the Dart label switch, the icon map and `wording.CATEGORY_NAMES`
— seven places, and `tests/test_api_categories.py` fails on any one of them
you miss. An id is never renamed and never split (D386); a category that
has no home any more is **retired**, not removed.

## Why "other" appears twice

Once per side of the ledger. The id alone does not identify a category —
an expense filed under "other" and income filed under "other" are different
things — so every lookup is scoped by the transaction's type, which is
carried by the sign of the amount.
"""

from __future__ import annotations

import re
from collections.abc import Sequence
from dataclasses import dataclass

from . import refusals
from .models import UNCATEGORIZED  # noqa: F401  (re-exported; one definition)

INCOME = "income"
EXPENSE = "expense"


class InvalidCategory(refusals.Refused):
    """A category an account may not have, and which field is wrong.

    Only one of an account's **own** can be refused: the system list is
    code, so nothing can ask for a bad one.
    """

#: What makes a custom id a custom id.
#:
#: Every system id is `[a-z]+`, so nothing in the fixed list can ever
#: collide with one of these — which is what lets somebody name their own
#: category "Food" without that meaning the system's `food`.
CUSTOM_PREFIX = "custom:"

#: The group a custom category reports.
#:
#: Last in [GROUPS], deliberately. The form shows only the **first** group
#: plus a *More* sheet (D391), because twenty-one tiles did not fit; if
#: `mine` came first, an account's own categories would displace the
#: everyday ones from every form and the height problem would come back
#: one category at a time. So they live in the sheet, two taps away, and
#: the one being edited is always on the form because the picker shows the
#: current selection whatever group it is in (D392).
CUSTOM_GROUP = "mine"

#: The longest label a custom category may carry.
#:
#: A guess with a reason, like `recurrence.MAX_NAME`: the picker's tiles
#: are 92 logical pixels wide and wrap to two lines, so about this much
#: fits before a label is ellipsised into uselessness. Refused at the
#: edge rather than truncated, because silently storing something other
#: than what somebody typed is worse than saying no.
MAX_LABEL = 24

#: How many of its own categories one account may have, per side.
#:
#: A guess with a reason, like `queue.STALE_AFTER`. What it protects is not
#: the table — rows are free — but the two things that get worse with every
#: one: the *More* sheet somebody has to read, and the merge story, since
#: every category is one more thing that can be deleted while rows point at
#: it. Thirty is more than the system list offers on either side, so an
#: account that hits it has reorganised its whole ledger around its own
#: words, which is a conversation rather than a limit to raise quietly.
MAX_CUSTOM = 30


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
    (CUSTOM_GROUP, "My categories"),
)

ALL: tuple[Category, ...] = EXPENSE_CATEGORIES + INCOME_CATEGORIES


def is_custom(category_id: str | None) -> bool:
    """Whether this id belongs to a category an account invented.

    Pure, which is the point: the ARB-key gate, the icon gate and the
    seeded-rule gate all need to skip these, and none of them can know
    what rows an account has.
    """
    return bool(category_id) and str(category_id).startswith(CUSTOM_PREFIX)


def slug_for(label: str) -> str:
    """The id-safe part of a label, or an empty string if there is none.

    Empty is a real answer and the caller must refuse on it: a label of
    "!!!" has no readable id to be built from, and inventing one — a row
    number, a hash — would throw away the property the whole design rests
    on, which is that `custom:shule` reads as *Shule* with nothing else
    at hand.

    The honest limit, stated rather than papered over: this keeps
    `[a-z0-9-]`, so a label written in a non-Latin script slugs to
    nothing and is refused. Both of this product's languages are
    Latin-script, which is why that is acceptable here and would not be
    somewhere else.
    """
    return re.sub(r"[^a-z0-9]+", "-", label.strip().lower()).strip("-")


def custom_id(label: str) -> str:
    """The id a category with this label would have. Empty if it has none."""
    slug = slug_for(label)
    return f"{CUSTOM_PREFIX}{slug}" if slug else ""


def custom_category(label: str, kind: str) -> Category:
    """One of an account's own, as the rest of this module sees it."""
    return Category(
        id=custom_id(label),
        label=label.strip(),
        kind=kind,
        group=CUSTOM_GROUP,
    )


def for_kind(
    kind: str, *, custom: Sequence[Category] = ()
) -> tuple[Category, ...]:
    """Every category on [kind]'s side, retired ones included.

    Validation reads this, which is why it does **not** filter: a row
    already filed under `bills` has to stay editable, and `is_valid` is
    what decides. Use [offered] for anything a person chooses from.

    [custom] is the account's own, and defaults to none so that every
    existing caller keeps working unchanged. A caller that leaves it out
    is answering *"is this one of the categories this product ships?"*,
    which is a different question from *"may this account use it?"* — and
    the second question is the one a **write** has to ask, which is why
    `services._valid_category` passes the list and the read paths need
    not.
    """
    system = INCOME_CATEGORIES if kind == INCOME else EXPENSE_CATEGORIES
    if not custom:
        return system
    return system + tuple(one for one in custom if one.kind == kind)


def offered(
    kind: str, *, custom: Sequence[Category] = ()
) -> tuple[Category, ...]:
    """The categories a person may pick from, in group order.

    The difference from [for_kind] is the whole of retirement: a category
    stops being offered long before it stops being readable. An account's
    own are never retired — deleting one is a different operation, with a
    count and a re-file — so they all appear, in `mine`, last.
    """
    order = {key: index for index, (key, _) in enumerate(GROUPS)}
    return tuple(
        sorted(
            (one for one in for_kind(kind, custom=custom) if not one.retired),
            key=lambda one: order.get(one.group, len(order)),
        )
    )


def find(
    category_id: str | None, kind: str, *, custom: Sequence[Category] = ()
) -> Category | None:
    """The category with this id on [kind]'s side of the ledger."""
    if not category_id:
        return None
    wanted = category_id.strip().lower()
    for category in for_kind(kind, custom=custom):
        if category.id == wanted:
            return category
    return None


def is_valid(
    category_id: str | None, kind: str, *, custom: Sequence[Category] = ()
) -> bool:
    return find(category_id, kind, custom=custom) is not None


def label_for(
    category_id: str | None, kind: str, *, custom: Sequence[Category] = ()
) -> str:
    """A human label, falling back to the stored id.

    Falls back rather than failing because this is the read path, and a row
    categorised by the CSV rules engine can legitimately carry a category
    this list has never heard of — "uncategorized", or whatever a user's own
    import rule assigned. Showing that string is more use than showing
    nothing, and far more use than a crash.

    **That fallback is what makes an account's own categories affordable.**
    This function has ten call sites and none of them can read a database,
    so `custom:shule` goes through the de-slug below and comes out as
    *Shule* — the user's own word, capitalised differently at worst. Pass
    [custom] where the list is already at hand and the label is exact; a
    site that cannot is degraded, not broken, which is a property worth
    keeping when the next call site is added by somebody who has not read
    this docstring.
    """
    found = find(category_id, kind, custom=custom)
    if found is not None:
        return found.label
    if not category_id:
        return "Uncategorized"
    readable = category_id
    if is_custom(readable):
        readable = readable[len(CUSTOM_PREFIX) :]
    return readable.replace("-", " ").replace("_", " ").title()
