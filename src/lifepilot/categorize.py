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
    ("luku", "utilities"),
    ("tanesco", "utilities"),
    ("umeme", "utilities"),
    ("dawasa", "utilities"),
    ("maji", "utilities"),
    # Health cover before cover in general, so NHIF does not land in
    # bills along with the car insurance.
    ("bima ya afya", "health"),
    ("nhif", "health"),
    ("bima", "insurance"),
    ("insurance", "insurance"),
    # "azam tv" before "azam", which is also a bus line and a flour.
    ("azam tv", "internet"),
    ("startimes", "internet"),
    ("dstv", "internet"),
    ("zuku", "internet"),
    ("vodacom", "internet"),
    ("tigo", "internet"),
    ("airtel", "internet"),
    ("halotel", "internet"),
    ("ttcl", "internet"),
    ("vocha", "internet"),
    ("airtime", "internet"),
    ("bando", "internet"),
    ("bundle", "internet"),
    ("internet", "internet"),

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
    # --- Release 2 Phase E: words for the categories added with the
    # --- expanded taxonomy (risk R99).
    #
    # The twenty patterns that used to say `bills` are not repeated
    # here: they were **re-pointed in place** above, to utilities,
    # internet and insurance. Appending them would have changed
    # nothing, because insertion order breaks ties and the originals
    # come first — which is how probing found that `LUKU token` was
    # still being filed under a category nothing offers.
    # Power and water. "luku" and "tanesco" were already routed to the old
    # `bills`; they move here because this is what they are.
    ("dawasco", "utilities"),
    ("water", "utilities"),
    ("electricity", "utilities"),
    # Airtime, bundles and television.
    ("muda wa maongezi", "internet"),
    # Things people subscribe to rather than buy once.
    ("subscription", "subscriptions"),
    ("usajili", "subscriptions"),
    # Clothes and personal care.
    ("viatu", "clothing"),
    ("saluni", "clothing"),
    ("kinyozi", "clothing"),
    ("barber", "clothing"),
    ("salon", "clothing"),
    # Keeping a home standing.
    ("fundi", "household"),
    ("ukarabati", "household"),
    ("repair", "household"),
    ("matengenezo", "household"),
    # Borrowing, and paying it back.
    ("mkopo", "loans"),
    ("marejesho ya mkopo", "loans"),
    ("loan", "loans"),
    ("deni", "loans"),
    # Cover.
    # The state. "kodi" alone is already routed to housing above, where
    # the comment explains that on its own the word is tax as often as it
    # is rent -- so these are the unambiguous spellings only.
    ("tra", "taxes"),
    ("ushuru", "taxes"),
    ("leseni", "taxes"),
    ("tax", "taxes"),
    # Giving.
    ("sadaka", "religious"),
    ("zaka", "religious"),
    ("michango", "religious"),
    ("tithe", "religious"),
    ("offering", "religious"),
    # People who depend on somebody.
    ("matunzo", "family"),
    ("mahari", "family"),
    # Being somewhere else.
    ("hotel", "travel"),
    ("safari", "travel"),
    ("ndege", "travel"),
    ("flight", "travel"),
    # Money set aside. A contribution to a savings goal is not a
    # transaction (see `CLAUDE.md`), so this is for the statement line that
    # says money left the account for an account the product does not know.
    ("akiba", "savings"),
    ("fixed deposit", "savings"),
    # --- money coming in, the new ones ----------------------------------
    ("pango la nyumba", "rental"),
    ("rental income", "rental"),
    ("mavuno", "agriculture"),
    ("mazao", "agriculture"),
    ("kilimo", "agriculture"),
    ("harvest", "agriculture"),
    ("kamisheni", "commission"),
    ("commission", "commission"),
    ("bonasi", "commission"),
    ("bonus", "commission"),
    ("pensheni", "pension"),
    ("pension", "pension"),
    ("nssf", "pension"),
    ("psssf", "pension"),
    ("posho", "allowance"),
    ("allowance", "allowance"),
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
