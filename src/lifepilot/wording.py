"""How this project says anything in two languages.

One mechanism, used by three catalogues:

| Catalogue | What it holds |
|---|---|
| `refusals.CATALOGUE` | every sentence the engine says no with |
| `phrases.CATALOGUE` | the words the CLI and the web dashboard are made of |
| `assistant.FOLLOW_UPS` and friends | the assistant's own prose |

## Why this is not a translation framework

There is no gettext, no `.po` file, no compilation step and no locale
machinery. A catalogue is a dict of two strings per key and `render` is
`str.format` with one substitution pass, which is the whole of it.

That matters because of where this lives. The domain layer is
framework-free by Architecture Rule 3, and it is imported by a CLI, a
web dashboard and a Django service that has no ORM and no migrations.
A dependency that needed a build step to produce its messages would be
a build step in all three.

## Why the words live beside the rule

A rule is enforced once and worded twice. `savings.py` knows a target
date in the past cannot become a goal, and nothing above it should have
to know that in order to say so — the moment an interface words a rule
itself, there are two copies of the rule and one of them is eventually
wrong. That is Architecture Rule 1 in the shape it actually bites.

The one deliberate exception is a *notification*, which is written once
and read later, possibly after the reader has changed language. There
the server stores the shape and the app writes the words; see
`docs/NOTIFICATIONS.md` §5.
"""

from __future__ import annotations

ENGLISH = "en"
SWAHILI = "sw"

#: Every language this project writes in.
LANGUAGES = (ENGLISH, SWAHILI)

#: Kept as a set so `spoken` is a membership test, not a tuple scan.
_KNOWN = frozenset(LANGUAGES)

#: The side of the ledger, as a word rather than as a wire value.
#:
#: A Kiswahili sentence with `expense` left in it reads like a stack
#: trace. English maps each to itself, so English output is unchanged.
SIDES = {
    "income": {ENGLISH: "income", SWAHILI: "mapato"},
    "expense": {ENGLISH: "expense", SWAHILI: "matumizi"},
}

#: When a recurring budget applies, as a phrase.
#:
#: The alternative value is a month key — "2026-11" — which is the same
#: in both languages and passes through untouched.
WHENS = {
    "every month": {ENGLISH: "every month", SWAHILI: "kila mwezi"},
}

#: Category names, for the sentences that say a category in prose.
#:
#: The English is exactly `categories.label_for`, so those sentences are
#: unchanged. This is not a second copy of the catalogue — the ids, the
#: sides and which are valid all still live in `categories.py`, and this
#: knows only how to say one in Kiswahili.
#:
#: Where a *refusal* mentions a category it echoes the id the client
#: sent, untranslated, because there the id is the thing they have to
#: correct and naming it in prose would hide it.
#:
#: The app has its own copy, in `app_sw.arb`, because a phone offline
#: cannot ask the server what a category is called. Two copies of a
#: label is two copies that drift — "Kazi za ujira" here against "Kazi
#: za kujitegemea" there, which is wage work against self-employment —
#: so `tests/test_phrases.py` reads the ARB files and fails when they
#: disagree, the same way `test_budgets.py` reads the Dart thresholds.
CATEGORY_NAMES = {
    "food": {ENGLISH: "Food", SWAHILI: "Chakula"},
    "transport": {ENGLISH: "Transport", SWAHILI: "Usafiri"},
    "shopping": {ENGLISH: "Shopping", SWAHILI: "Manunuzi"},
    "housing": {ENGLISH: "Housing", SWAHILI: "Nyumba"},
    "bills": {ENGLISH: "Bills", SWAHILI: "Bili"},
    "health": {ENGLISH: "Health", SWAHILI: "Afya"},
    "education": {ENGLISH: "Education", SWAHILI: "Elimu"},
    "entertainment": {ENGLISH: "Entertainment", SWAHILI: "Burudani"},
    "salary": {ENGLISH: "Salary", SWAHILI: "Mshahara"},
    "business": {ENGLISH: "Business", SWAHILI: "Biashara"},
    "freelance": {ENGLISH: "Freelance", SWAHILI: "Kazi za kujitegemea"},
    "investment": {ENGLISH: "Investment", SWAHILI: "Uwekezaji"},
    "gift": {ENGLISH: "Gift", SWAHILI: "Zawadi"},
    "other": {ENGLISH: "Other", SWAHILI: "Nyingine"},
    "clothing": {ENGLISH: "Clothing", SWAHILI: "Mavazi"},
    "subscriptions": {ENGLISH: "Subscriptions", SWAHILI: "Usajili"},
    "travel": {ENGLISH: "Travel", SWAHILI: "Safari"},
    "utilities": {ENGLISH: "Power and water", SWAHILI: "Umeme na maji"},
    "internet": {ENGLISH: "Internet", SWAHILI: "Intaneti"},
    "household": {ENGLISH: "Repairs", SWAHILI: "Matengenezo"},
    "family": {ENGLISH: "Family", SWAHILI: "Familia"},
    "religious": {ENGLISH: "Giving", SWAHILI: "Michango"},
    "loans": {ENGLISH: "Loans", SWAHILI: "Mikopo"},
    "insurance": {ENGLISH: "Insurance", SWAHILI: "Bima"},
    "taxes": {ENGLISH: "Taxes", SWAHILI: "Kodi ya serikali"},
    "trade": {ENGLISH: "Business costs", SWAHILI: "Gharama za biashara"},
    "savings": {ENGLISH: "Savings", SWAHILI: "Akiba"},
    "commission": {ENGLISH: "Commission", SWAHILI: "Kamisheni"},
    "rental": {ENGLISH: "Rent received", SWAHILI: "Kodi ya pango"},
    "agriculture": {ENGLISH: "Farming", SWAHILI: "Kilimo"},
    "dividends": {ENGLISH: "Dividends", SWAHILI: "Gawio"},
    "pension": {ENGLISH: "Pension", SWAHILI: "Pensheni"},
    "allowance": {ENGLISH: "Allowance", SWAHILI: "Posho"},
    "refund": {ENGLISH: "Refund", SWAHILI: "Marejesho"},
    #: Not in `categories.ALL`: the importer assigns it to a row no
    #: rule matched, and it reaches a report like any other id.
    "uncategorized": {ENGLISH: "Uncategorized", SWAHILI: "Bila kundi"},
}

#: Which parts get worded, and from which table.
#:
#: Keyed by the *part's name* rather than by its value, so that a
#: category whose id happened to be "expense" could not be silently
#: reworded, and so that `{category}` — an id, echoed — and
#: `{category_label}` — a name, in prose — stay distinguishable.
WORDED_PARTS = {
    "kind": SIDES,
    "where": WHENS,
    "category_label": CATEGORY_NAMES,
    "category_name": CATEGORY_NAMES,
}


#: The environment variable that sets the language for the CLI.
#:
#: A command-line tool needs somewhere to remember a preference, and a
#: shell already has one. The alternative — a row in the database —
#: would mean `lifepilot init` could not print its own output in the
#: right language, because the language would live in the thing it was
#: about to create.
ENVIRONMENT = "LIFEPILOT_LANGUAGE"


def chosen(override: str | None = None, environ: dict | None = None) -> str:
    """The language to write in, from whatever has an opinion.

    In order: what was asked for explicitly, then `$LIFEPILOT_LANGUAGE`,
    then the operating system's own locale, then English. The locale is
    read last because a Tanzanian machine set to `sw_TZ` should not have
    to be told twice, and read at all because being asked your language
    by software that could have looked is a small insult.
    """
    import os as _os

    environ = _os.environ if environ is None else environ

    for candidate in (override, environ.get(ENVIRONMENT)):
        if candidate:
            tag = str(candidate).strip().lower().replace("_", "-")
            if tag.split("-")[0] in _KNOWN:
                return tag.split("-")[0]

    return _system_language(environ)


#: The variables a POSIX shell uses to say what language it is in, most
#: specific first. The same list and the same order `gettext` reads.
LOCALE_VARIABLES = ("LC_ALL", "LC_MESSAGES", "LANG", "LANGUAGE")


def _system_language(environ: dict) -> str:
    """What the machine itself says, English if it says nothing known.

    Read from the environment rather than through `locale`, which wants
    `setlocale` called first, returns something different on Windows,
    and whose `getdefaultlocale` is on its way out of the standard
    library. These four variables are what a shell actually sets.
    """
    for name in LOCALE_VARIABLES:
        # LANGUAGE is a colon-separated preference list.
        for tag in str(environ.get(name) or "").split(":"):
            # "sw_TZ.UTF-8" -> "sw"
            code = tag.strip().lower().replace("_", "-").split(".")[0].split("-")[0]
            if code in _KNOWN:
                return code

    return _windows_language()


def _windows_language() -> str:
    """Windows has no `LANG`, so ask it directly. English if it will not say."""
    import ctypes

    try:
        get_language = ctypes.windll.kernel32.GetUserDefaultUILanguage  # type: ignore[attr-defined]
    except (AttributeError, OSError):
        return ENGLISH

    try:
        import locale as _locale

        tag = _locale.windows_locale.get(get_language() & 0xFFFF, "")
    except (AttributeError, OSError, ValueError):
        return ENGLISH

    code = tag.strip().lower().replace("_", "-").split("-")[0]
    return code if code in _KNOWN else ENGLISH


def spoken(language: str | None) -> str:
    """The language to write in, defaulting rather than refusing.

    A language this project does not recognise is not a reason to say
    nothing — least of all on a path that is already telling somebody
    something went wrong.
    """
    return language if language in _KNOWN else ENGLISH


def render(
    catalogue: dict[str, dict[str, str]],
    code: str,
    language: str | None = ENGLISH,
    /,
    **params: object,
) -> str:
    """One entry, in words.

    Everything before `params` is positional-only so that a part may be
    called `code` or `language` without colliding with the arguments —
    `currency.unsupported` takes a part called `code`, and a message
    should not have to rename its own parts to suit its renderer.

    An unknown code returns itself rather than raising, and a missing
    part returns the unformatted sentence. Both are deliberate: these
    are often the words on a failure path, and a `KeyError` inside an
    error handler turns a 400 somebody could act on into a 500 nobody
    can. The guarantee that every code exists is a test that reads the
    source, not an exception at runtime.
    """
    entry = catalogue.get(code)
    if entry is None:
        return code

    tongue = spoken(language)
    worded = {}
    for key, value in params.items():
        table = WORDED_PARTS.get(key)
        if table is not None and isinstance(value, str) and value in table:
            value = table[value][tongue]
        worded[key] = value

    try:
        return entry[tongue].format(**worded)
    except (KeyError, IndexError):
        return entry[tongue]
