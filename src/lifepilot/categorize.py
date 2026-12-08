"""Rule-based categorization of transaction descriptions.

A rule is a pattern plus the category to assign. Substring rules (the default)
match case-insensitively anywhere in the description; regex rules are matched
with `re.search`. Lower `priority` wins, and ties fall back to rule id, so
behaviour stays deterministic.
"""

from __future__ import annotations

import re
from collections.abc import Iterable

from . import db
from .dialect import Connection
from .models import UNCATEGORIZED, Rule

#: Seed rules for a fresh database.
#:
#: ## Two things these have to get right
#:
#: **The category has to exist.** Every category below is one of
#: `categories.ALL`, which is what the app, the API and the budget
#: screen all key on. The first version of this list assigned
#: `groceries`, `dining`, `utilities`, `subscriptions`, `insurance`,
#: `income` and `cash` — none of which the catalogue has ever
#: contained — so an imported statement filled up with categories
#: nothing could name, nothing could budget against, and the reports
#: screen showed as the raw id. `transfers` is the one exception, and
#: not a category: `reports.py` excludes it from every total, because
#: money moved between your own holdings was never spent.
#:
#: **The merchant has to be one somebody here actually pays.** This
#: list used to match Tesco, Aldi, Lidl, council tax and DoorDash, in
#: an app whose market is Tanzania. LUKU, daladala, bajaji, M-Pesa and
#: mama lishe are what a statement from Dar es Salaam is full of.
#:
#: ## Order is behaviour
#:
#: Seeded rules all take the default priority, so `match_rule` breaks
#: the tie on id — which is insertion order. A general pattern placed
#: above a specific one swallows it: "duka" would eat "duka la dawa",
#: and "azam" would eat "azam marine". Specific comes first, and the
#: groupings below are ordered, not alphabetical.
#:
#: Still deliberately short. It is a starting point somebody edits with
#: `lifepilot rules add`, not an attempt at a complete taxonomy.
DEFAULT_RULES: tuple[tuple[str, str], ...] = (
    # --- money coming in ------------------------------------------------
    ("mshahara", "salary"),
    ("salary", "salary"),
    ("payroll", "salary"),
    ("gawio", "investment"),
    ("dividend", "investment"),
    ("riba", "investment"),
    ("interest", "investment"),
    ("mauzo", "business"),
    ("biashara", "business"),
    ("zawadi", "gift"),
    ("marejesho", "other"),
    ("refund", "other"),

    # --- a roof ----------------------------------------------------------
    # "kodi ya nyumba" before any bare "kodi": on its own the word is
    # tax as often as it is rent.
    ("kodi ya nyumba", "housing"),
    ("pango", "housing"),
    ("rent", "housing"),
    ("mortgage", "housing"),

    # --- bills: power, water, airtime, television ------------------------
    # LUKU is the prepaid electricity token, and is what the payment is
    # called rather than the utility.
    ("luku", "bills"),
    ("tanesco", "bills"),
    ("umeme", "bills"),
    ("dawasa", "bills"),
    ("maji", "bills"),
    # Health cover before cover in general, so NHIF does not land in
    # bills along with the car insurance.
    ("bima ya afya", "health"),
    ("nhif", "health"),
    ("bima", "bills"),
    ("insurance", "bills"),
    # "azam tv" before "azam", which is also a bus line and a flour.
    ("azam tv", "bills"),
    ("startimes", "bills"),
    ("dstv", "bills"),
    ("zuku", "bills"),
    ("vodacom", "bills"),
    ("tigo", "bills"),
    ("airtel", "bills"),
    ("halotel", "bills"),
    ("ttcl", "bills"),
    ("vocha", "bills"),
    ("airtime", "bills"),
    ("bando", "bills"),
    ("bundle", "bills"),
    ("internet", "bills"),

    # --- eating ----------------------------------------------------------
    # "duka la vyakula" before the bare "duka" further down.
    ("duka la vyakula", "food"),
    ("mama lishe", "food"),
    ("mgahawa", "food"),
    # In Tanzania a "hoteli" is usually somewhere you eat rather than
    # somewhere you sleep.
    ("hoteli", "food"),
    ("restaurant", "food"),
    ("chakula", "food"),
    ("kahawa", "food"),
    ("coffee", "food"),
    ("cafe", "food"),
    ("shoprite", "food"),
    ("imalaseko", "food"),
    ("uchumi", "food"),
    ("village supermarket", "food"),
    ("shoppers plaza", "food"),
    ("supermarket", "food"),
    ("grocer", "food"),
    ("soko", "food"),

    # --- getting about ---------------------------------------------------
    # "azam marine" before "azam": the ferry to Zanzibar.
    ("azam marine", "transport"),
    ("daladala", "transport"),
    ("dala dala", "transport"),
    ("bodaboda", "transport"),
    ("boda boda", "transport"),
    ("bajaji", "transport"),
    ("pikipiki", "transport"),
    ("mwendokasi", "transport"),
    ("udart", "transport"),
    ("nauli", "transport"),
    ("taxi", "transport"),
    ("uber", "transport"),
    ("bolt", "transport"),
    ("sgr", "transport"),
    ("ferry", "transport"),
    # "mafuta" is fuel far more often than it is cooking oil on a
    # statement, and a wrong guess here is one tap to correct.
    ("mafuta", "transport"),
    ("petrol", "transport"),
    ("fuel", "transport"),
    ("oryx", "transport"),
    ("engen", "transport"),
    ("gapco", "transport"),
    ("puma energy", "transport"),

    # --- staying well -----------------------------------------------------
    # "duka la dawa" before "dawa" and well before "duka".
    ("duka la dawa", "health"),
    ("pharmacy", "health"),
    ("dawa", "health"),
    ("muhimbili", "health"),
    ("aga khan", "health"),
    ("hospitali", "health"),
    ("hospital", "health"),
    ("zahanati", "health"),
    ("kliniki", "health"),
    ("clinic", "health"),
    ("daktari", "health"),
    ("doctor", "health"),
    ("dental", "health"),
    ("gym", "health"),

    # --- school ------------------------------------------------------------
    ("ada ya shule", "education"),
    ("school fees", "education"),
    ("karo", "education"),
    ("chuo", "education"),
    ("shule", "education"),
    ("udsm", "education"),
    ("university", "education"),

    # --- buying things ------------------------------------------------------
    ("mlimani city", "shopping"),
    ("kariakoo", "shopping"),
    ("boutique", "shopping"),
    ("nguo", "shopping"),
    # Last of the "duka" family, so the two specific ones above win.
    ("duka", "shopping"),

    # --- time off -----------------------------------------------------------
    ("netflix", "entertainment"),
    ("showmax", "entertainment"),
    ("spotify", "entertainment"),
    ("sinema", "entertainment"),
    ("cinema", "entertainment"),
    ("burudani", "entertainment"),

    # --- not spending at all -------------------------------------------------
    # Excluded from every total by `reports.py`. Cash out of a machine
    # has not been spent yet, and counting it as well as whatever it
    # later buys would count it twice.
    ("uhamisho", "transfers"),
    ("transfer", "transfers"),
    ("atm", "transfers"),
    ("withdraw", "transfers"),
)


def match_rule(description: str, rules: Iterable[Rule]) -> Rule | None:
    """Return the first rule matching the description, or None."""
    text = description.lower()
    ordered = sorted(rules, key=lambda r: (r.priority, r.id if r.id is not None else 0))
    for rule in ordered:
        if rule.is_regex:
            try:
                if re.search(rule.pattern, description, re.IGNORECASE):
                    return rule
            except re.error:
                # A malformed stored pattern should never break a whole import.
                continue
        elif rule.pattern.lower() in text:
            return rule
    return None


def categorize(description: str, rules: Iterable[Rule]) -> str:
    """Category for a description, or UNCATEGORIZED when nothing matches."""
    rule = match_rule(description, rules)
    return rule.category if rule else UNCATEGORIZED


def seed_default_rules(conn: Connection, *, owner_id: int) -> int:
    """Insert the starter ruleset. Existing rules are left alone."""
    added = 0
    for pattern, category in DEFAULT_RULES:
        if (
            db.add_rule(
                conn, Rule(pattern=pattern, category=category), owner_id=owner_id
            )
            is not None
        ):
            added += 1
    return added


def apply_rules(
    conn: Connection, *, owner_id: int, only_uncategorized: bool = True
) -> int:
    """Re-run the ruleset over stored transactions. Returns rows changed.

    One account's rules over that account's transactions. Both halves are
    scoped: somebody else's rule must not recategorize this ledger, and
    this ledger's rules must not reach anybody else's rows.
    """
    owner = db.validated_owner(owner_id)
    rules = db.list_rules(conn, owner_id=owner)
    if not rules:
        return 0

    sql = "SELECT id, description, category FROM transactions WHERE user_id = ?"
    params: list[object] = [owner]
    if only_uncategorized:
        sql += " AND category = ?"
        params.append(UNCATEGORIZED)
    rows = conn.execute(sql, params).fetchall()

    updates = []
    for row in rows:
        new_category = categorize(row["description"], rules)
        if new_category != UNCATEGORIZED and new_category != row["category"]:
            updates.append((new_category, row["id"]))

    if updates:
        with conn:
            # The ids came from the scoped SELECT above, so they are already
            # this owner's; the clause is repeated anyway because a bulk
            # UPDATE with no owner in it is the shape of a cross-account
            # write, and the next person to edit this should not have to
            # reconstruct why it was safe.
            conn.executemany(
                "UPDATE transactions SET category = ? WHERE id = ? AND user_id = ?",
                [(category, tx_id, owner) for category, tx_id in updates],
            )
    return len(updates)
