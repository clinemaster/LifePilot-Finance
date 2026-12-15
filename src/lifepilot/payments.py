"""How money moved: cash, mobile money, a bank, or a card.

A closed vocabulary, shaped like `categories` and for the same reasons —
an id that is stored, a label the app rewrites in its own words, and one
place that decides whether a value is allowed.

## Why this is a column and not free text

Release 2 Phase G. The directive asks voice extraction to identify the
*payment method*, and a field that is only ever read back as the words
somebody said is a field nothing can filter, total or reconcile against
a statement. Four ids cover how money actually moves in the launch
market; the *provider* — M-Pesa rather than mobile money, NMB rather
than a bank — is a **merchant**, not a method, and lives in its own
column where it is free to be anything.

## Why there is no `transfer`

Moving money between your own holdings is not a payment method, it is
the thing this ledger has no room for at all: direction is the sign of
`amount_cents` and the catalogue has no `transfers` category, which is
why `voice._is_transfer` hands the question back to the person who
asked it. A method called *transfer* would quietly give that refusal
somewhere to hide.

## Why silence is a value

[UNSTATED] is the empty string rather than a fifth id. Every row written
before this column existed says nothing about how it was paid, and so
does every row somebody records without caring — those are the same
fact, and they must read the same way.
"""

from __future__ import annotations

from dataclasses import dataclass

#: Nothing was said about how this was paid. The column's default, and
#: what every row written before Release 2 Phase G carries.
UNSTATED = ""


@dataclass(frozen=True, slots=True)
class Method:
    id: str
    label: str


#: In the order a picker offers them, commonest first. Cash leads because
#: it is what most of this market's transactions still are.
METHODS: tuple[Method, ...] = (
    Method("cash", "Cash"),
    Method("mobile", "Mobile money"),
    Method("bank", "Bank"),
    Method("card", "Card"),
)

IDS: frozenset[str] = frozenset(method.id for method in METHODS)


def find(method_id: str | None) -> Method | None:
    """The method with this id, or None — including for [UNSTATED]."""
    if not method_id:
        return None
    for method in METHODS:
        if method.id == method_id:
            return method
    return None


def is_valid(method_id: str | None) -> bool:
    """Whether this is a method id or the honest absence of one."""
    return not method_id or method_id in IDS


def label_for(method_id: str | None) -> str | None:
    """The English label, or None when nothing was said.

    English, like a category's label and an audit entry's: the app writes
    its own words for an id it knows, and this is the fallback for a
    client reading a server newer than itself.
    """
    found = find(method_id)
    return found.label if found else None
