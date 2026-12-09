"""The words the CLI, the web dashboard and an exported file are made of.

`refusals.py` holds what the engine says *no* with. This holds
everything else these interfaces print: table headings, summary
labels, counts, the argparse help, the dashboard's chart titles and its
empty states.

Three interfaces now, not two. Phase 2 Stage 10 added the headings of an
exported set of minutes (`meetings/export.py`), and it belongs here for
exactly the reason the other two do: **a downloaded file has no
translation files of its own**, so the words have to come from the Python
side. That is the mechanism working as intended rather than a stretch —
*one module serves a DRF view, a `print()`, an HTML template* and now a
file somebody keeps.

The mechanism is `wording.py`, shared with refusals: a code, its parts,
two strings, `str.format`. No gettext, no `.po`, no build step.

## What is deliberately not in here

**Command and option names.** `lifepilot add`, `--month`, `--from`
stay English in both languages, because a command name is an interface
contract in the same way a JSON field name is — a script that worked
yesterday has to work today, and a flag that changed with a locale
would make every example in every README wrong for half its readers.
The *help text* beside them is translated; the words you type are not.

**Column keys, category ids, currency codes.** Same reason. A column
*heading* is prose and is translated; `--category food` is not.

**argparse's own grammar.** "usage:", the section titles and the
messages it writes when an argument is missing come from Python's
standard library, through gettext, and translating those would mean
shipping a compiled `.mo` — the one thing this design is built to
avoid. `cli.py` relabels the two section titles it can reach and words
its own error prefix; what argparse says after that is English. It is
the smallest honest line, and `docs/LOCALIZATION.md` §9 says so out
loud rather than leaving someone to discover it.
"""

from __future__ import annotations

from .wording import ENGLISH, LANGUAGES, SWAHILI, render

#: Full month names, by language, January first.
#:
#: Here rather than in `render.py` because the CLI prints them too, and
#: because `intl` does the same job in the app from the same list — see
#: `docs/LOCALIZATION.md` §4 on why the app takes only month *names*
#: from a locale and never the day/month order.
MONTH_NAMES = {
    ENGLISH: (
        "January",
        "February",
        "March",
        "April",
        "May",
        "June",
        "July",
        "August",
        "September",
        "October",
        "November",
        "December",
    ),
    SWAHILI: (
        "Januari",
        "Februari",
        "Machi",
        "Aprili",
        "Mei",
        "Juni",
        "Julai",
        "Agosti",
        "Septemba",
        "Oktoba",
        "Novemba",
        "Desemba",
    ),
}

#: The same, short enough for a chart axis or a table cell.
MONTH_ABBR = {
    ENGLISH: (
        "Jan",
        "Feb",
        "Mar",
        "Apr",
        "May",
        "Jun",
        "Jul",
        "Aug",
        "Sep",
        "Oct",
        "Nov",
        "Dec",
    ),
    SWAHILI: (
        "Jan",
        "Feb",
        "Mac",
        "Apr",
        "Mei",
        "Jun",
        "Jul",
        "Ago",
        "Sep",
        "Okt",
        "Nov",
        "Des",
    ),
}

CATALOGUE: dict[str, dict[str, str]] = {
    # ===================================================================
    # Shared vocabulary
    # ===================================================================
    # ===================================================================
    # Exported minutes (Phase 2 Stage 10)
    #
    # The headings of a file somebody downloads and forwards. Prose, so
    # translated; the kind ids (`decision`, `action`, `risk`) are not,
    # which is the same line this module draws for column keys.
    # ===================================================================
    "meetings.export.held": {ENGLISH: "Held", SWAHILI: "Ilifanyika"},
    "meetings.export.length": {ENGLISH: "Length", SWAHILI: "Urefu"},
    "meetings.export.language": {ENGLISH: "Language", SWAHILI: "Lugha"},
    "meetings.export.language.unknown": {
        ENGLISH: "not recorded",
        SWAHILI: "haijarekodiwa",
    },
    "meetings.export.status": {ENGLISH: "Status", SWAHILI: "Hali"},
    "meetings.export.draft": {ENGLISH: "Draft", SWAHILI: "Rasimu"},
    "meetings.export.approved": {
        ENGLISH: "Approved {at}",
        SWAHILI: "Imeidhinishwa {at}",
    },
    "meetings.export.minutes": {
        # Not a plural form: Kiswahili puts the number after the noun and
        # does not inflect it here, so one shape serves both languages and
        # `{count} minutes` / `dakika {count}` is what each reads as.
        ENGLISH: "{count} minutes",
        SWAHILI: "dakika {count}",
    },
    "meetings.export.summary": {ENGLISH: "Summary", SWAHILI: "Muhtasari"},
    "meetings.export.decisions": {ENGLISH: "Decisions", SWAHILI: "Maamuzi"},
    "meetings.export.actions": {
        ENGLISH: "Action items",
        SWAHILI: "Hatua za kuchukua",
    },
    "meetings.export.risks": {
        ENGLISH: "Open concerns",
        SWAHILI: "Masuala yaliyosalia",
    },
    "meetings.export.transcript": {ENGLISH: "Transcript", SWAHILI: "Nakala"},
    "meetings.export.responsible": {ENGLISH: "who", SWAHILI: "nani"},
    "meetings.export.due": {ENGLISH: "by", SWAHILI: "ifikapo"},
    "meetings.export.done": {ENGLISH: "done", SWAHILI: "imefanyika"},
    "meetings.export.dropped": {ENGLISH: "dropped", SWAHILI: "imeachwa"},
    "meetings.export.nothing": {
        ENGLISH: "Nothing was drafted from this recording yet.",
        SWAHILI: "Hakuna kilichoandikwa kutoka rekodi hii bado.",
    },
    "income": {ENGLISH: "Income", SWAHILI: "Mapato"},
    "expenses": {ENGLISH: "Expenses", SWAHILI: "Matumizi"},
    "spending": {ENGLISH: "Spending", SWAHILI: "Matumizi"},
    "spent": {ENGLISH: "Spent", SWAHILI: "Kilichotumika"},
    "net": {ENGLISH: "Net", SWAHILI: "Salio"},
    #: "Akiba" and not "Kilichowekwa akiba": the app calls savings
    #: Akiba, and one concept wants one word across all four
    #: interfaces. See `test_api_categories.py` for the same rule
    #: applied to category names.
    "saved": {ENGLISH: "Saved", SWAHILI: "Akiba"},
    "total": {ENGLISH: "Total", SWAHILI: "Jumla"},
    "share": {ENGLISH: "Share", SWAHILI: "Sehemu"},
    "category": {ENGLISH: "Category", SWAHILI: "Kundi"},
    "month": {ENGLISH: "Month", SWAHILI: "Mwezi"},
    "year": {ENGLISH: "Year", SWAHILI: "Mwaka"},
    "budget": {ENGLISH: "Budget", SWAHILI: "Bajeti"},
    "left": {ENGLISH: "Left", SWAHILI: "Kilichosalia"},
    "used": {ENGLISH: "Used", SWAHILI: "Kilichotumika"},
    "change": {ENGLISH: "Change", SWAHILI: "Mabadiliko"},
    "transactions": {ENGLISH: "Transactions", SWAHILI: "Miamala"},
    "dashboard": {ENGLISH: "Dashboard", SWAHILI: "Dashibodi"},
    "not_available": {ENGLISH: "n/a", SWAHILI: "haipo"},
    "no_data": {ENGLISH: "no data", SWAHILI: "hakuna taarifa"},
    #: The long tail of a category chart, folded into one row.
    #:
    #: Not the `other` category id, which is a real category someone
    #: can file a transaction under: this is "the twelve smaller ones
    #: below", and the chart would be lying if the two shared a row.
    "other_categories": {ENGLISH: "Other", SWAHILI: "Mengine"},
    # ===================================================================
    # Ranges, as a label on a report
    # ===================================================================
    "range.between": {
        ENGLISH: "{start} to {end}",
        SWAHILI: "{start} hadi {end}",
    },
    "range.since": {ENGLISH: "since {start}", SWAHILI: "kuanzia {start}"},
    "range.until": {ENGLISH: "up to {end}", SWAHILI: "hadi {end}"},
    "range.all": {ENGLISH: "all time", SWAHILI: "muda wote"},
    # ===================================================================
    # The CLI: what each command says when it has done something
    # ===================================================================
    "cli.nothing_to_show": {
        ENGLISH: "(nothing to show)",
        SWAHILI: "(hakuna kitu cha kuonyesha)",
    },
    "cli.error": {ENGLISH: "error: {message}", SWAHILI: "hitilafu: {message}"},
    "cli.warning": {ENGLISH: "warning: {message}", SWAHILI: "angalizo: {message}"},
    "cli.init.ready": {
        ENGLISH: "Database ready at {path}",
        SWAHILI: "Hifadhidata iko tayari katika {path}",
    },
    "cli.init.seeded": {
        ENGLISH: (
            "Seeded {count} starter categorization rules "
            "(edit with `lifepilot rules`)."
        ),
        SWAHILI: (
            "Zimewekwa kanuni {count} za awali za kupanga makundi "
            "(hariri kwa `lifepilot rules`)."
        ),
    },
    "cli.add.duplicate": {
        ENGLISH: "Already recorded an identical transaction; nothing added.",
        SWAHILI: "Muamala unaofanana umeshahifadhiwa; hakuna kilichoongezwa.",
    },
    "cli.add.added": {
        ENGLISH: "Added #{id}: {date} {description} {amount} [{category}]",
        SWAHILI: "Umeongezwa #{id}: {date} {description} {amount} [{category}]",
    },
    "cli.import.failed": {
        ENGLISH: "Import failed: {message}",
        SWAHILI: "Kuingiza kumeshindikana: {message}",
    },
    "cli.import.dry_run": {
        ENGLISH: "Dry run: {count} transaction(s) parsed, nothing written.",
        SWAHILI: "Jaribio: miamala {count} imesomwa, hakuna kilichohifadhiwa.",
    },
    "cli.import.imported": {
        ENGLISH: "Imported {count} transaction(s) into account '{account}'.",
        SWAHILI: "Miamala {count} imeingizwa katika akaunti '{account}'.",
    },
    "cli.import.skipped": {
        ENGLISH: "Skipped {count} duplicate(s) already in the database.",
        SWAHILI: "Miamala {count} inayofanana imerukwa; ilikuwamo tayari.",
    },
    "cli.import.uncategorized": {
        ENGLISH: (
            "{count} transaction(s) are uncategorized - add rules, then run "
            "`lifepilot recategorize`."
        ),
        SWAHILI: (
            "Miamala {count} haina makundi - ongeza kanuni, kisha endesha "
            "`lifepilot recategorize`."
        ),
    },
    "cli.list.footer": {
        ENGLISH: "{count} transaction(s), net {net}",
        SWAHILI: "Miamala {count}, salio {net}",
    },
    "cli.recategorize.done": {
        ENGLISH: "Recategorized {count} transaction(s) across {scope}.",
        SWAHILI: "Miamala {count} imepangwa upya katika {scope}.",
    },
    "cli.recategorize.scope.all": {
        ENGLISH: "all transactions",
        SWAHILI: "miamala yote",
    },
    "cli.recategorize.scope.uncategorized": {
        ENGLISH: "uncategorized transactions",
        SWAHILI: "miamala isiyo na makundi",
    },
    "cli.transaction.missing": {
        ENGLISH: "No transaction #{id}.",
        SWAHILI: "Hakuna muamala #{id}.",
    },
    "cli.transaction.recategorized": {
        ENGLISH: "#{id} is now '{category}'.",
        SWAHILI: "#{id} sasa ni '{category}'.",
    },
    "cli.transaction.deleted": {
        ENGLISH: "Deleted #{id}.",
        SWAHILI: "#{id} imefutwa.",
    },
    "cli.rule.duplicate": {
        ENGLISH: "That pattern/category pair already exists.",
        SWAHILI: "Muundo na kundi hilo lipo tayari.",
    },
    "cli.rule.added": {
        ENGLISH: "Added rule #{id}: '{pattern}' -> {category}",
        SWAHILI: "Kanuni #{id} imeongezwa: '{pattern}' -> {category}",
    },
    "cli.rule.missing": {
        ENGLISH: "No rule #{id}.",
        SWAHILI: "Hakuna kanuni #{id}.",
    },
    "cli.rule.deleted": {
        ENGLISH: "Deleted rule #{id}.",
        SWAHILI: "Kanuni #{id} imefutwa.",
    },
    "cli.rule.seeded": {
        ENGLISH: "Added {count} starter rule(s).",
        SWAHILI: "Kanuni {count} za awali zimeongezwa.",
    },
    "cli.budget.set": {
        ENGLISH: "Budget for '{category}' set to {amount}/month.",
        SWAHILI: "Bajeti ya '{category}' imewekwa {amount}/mwezi.",
    },
    "cli.budget.missing": {
        ENGLISH: "No budget for '{category}'.",
        SWAHILI: "Hakuna bajeti ya '{category}'.",
    },
    "cli.budget.removed": {
        ENGLISH: "Removed budget for '{category}'.",
        SWAHILI: "Bajeti ya '{category}' imeondolewa.",
    },
    "cli.budget.none_set": {
        ENGLISH: "No budgets set yet. Try `lifepilot budget set food 400`.",
        SWAHILI: (
            "Hakuna bajeti iliyowekwa bado. Jaribu "
            "`lifepilot budget set food 400`."
        ),
    },
    # --- report headings ------------------------------------------------
    "cli.report.summary": {
        ENGLISH: "Summary - {range}",
        SWAHILI: "Muhtasari - {range}",
    },
    "cli.report.by_category": {
        ENGLISH: "{kind_label} by category - {range}",
        SWAHILI: "{kind_label} kwa kundi - {range}",
    },
    "cli.report.transfers_excluded": {
        ENGLISH: "({count} transaction(s); transfers excluded)",
        SWAHILI: "(miamala {count}; uhamisho haujahesabiwa)",
    },
    "cli.report.year": {ENGLISH: "Year {year}", SWAHILI: "Mwaka {year}"},
    "cli.report.by_month": {
        ENGLISH: "Spending by month (avg {average}/month)",
        SWAHILI: "Matumizi kwa mwezi (wastani {average}/mwezi)",
    },
    "cli.report.all_years": {ENGLISH: "All years", SWAHILI: "Miaka yote"},
    "cli.report.vs_year": {ENGLISH: "VS {year}", SWAHILI: "DHIDI YA {year}"},
    "cli.report.budget_vs_actual": {
        ENGLISH: "Budget vs actual - {month}",
        SWAHILI: "Bajeti dhidi ya matumizi - {month}",
    },
    "cli.report.over": {ENGLISH: " OVER", SWAHILI: " ZAIDI"},
    # --- table headings, which the CLI prints in capitals --------------
    "cli.column.id": {ENGLISH: "ID", SWAHILI: "KITAMBULISHO"},
    "cli.column.date": {ENGLISH: "DATE", SWAHILI: "TAREHE"},
    "cli.column.description": {ENGLISH: "DESCRIPTION", SWAHILI: "MAELEZO"},
    "cli.column.amount": {ENGLISH: "AMOUNT", SWAHILI: "KIASI"},
    "cli.column.category": {ENGLISH: "CATEGORY", SWAHILI: "KUNDI"},
    "cli.column.account": {ENGLISH: "ACCOUNT", SWAHILI: "AKAUNTI"},
    "cli.column.pattern": {ENGLISH: "PATTERN", SWAHILI: "MUUNDO"},
    "cli.column.priority": {ENGLISH: "PRIORITY", SWAHILI: "KIPAUMBELE"},
    "cli.column.kind": {ENGLISH: "KIND", SWAHILI: "AINA"},
    "cli.column.monthly": {ENGLISH: "MONTHLY", SWAHILI: "KWA MWEZI"},
    "cli.column.total": {ENGLISH: "TOTAL", SWAHILI: "JUMLA"},
    "cli.column.share": {ENGLISH: "SHARE", SWAHILI: "SEHEMU"},
    "cli.column.month": {ENGLISH: "MONTH", SWAHILI: "MWEZI"},
    "cli.column.income": {ENGLISH: "INCOME", SWAHILI: "MAPATO"},
    "cli.column.expenses": {ENGLISH: "EXPENSES", SWAHILI: "MATUMIZI"},
    "cli.column.net": {ENGLISH: "NET", SWAHILI: "SALIO"},
    "cli.column.spent": {ENGLISH: "SPENT", SWAHILI: "KILICHOTUMIKA"},
    "cli.column.saved": {ENGLISH: "SAVED", SWAHILI: "AKIBA"},
    "cli.column.year": {ENGLISH: "YEAR", SWAHILI: "MWAKA"},
    "cli.column.budget": {ENGLISH: "BUDGET", SWAHILI: "BAJETI"},
    "cli.column.left": {ENGLISH: "LEFT", SWAHILI: "KILICHOSALIA"},
    "cli.column.used": {ENGLISH: "USED", SWAHILI: "KIMETUMIKA"},
    "cli.rule.kind.regex": {ENGLISH: "regex", SWAHILI: "regex"},
    "cli.rule.kind.text": {ENGLISH: "text", SWAHILI: "maandishi"},
    # ===================================================================
    # The CLI: the help text beside each command
    # ===================================================================
    "cli.help.description": {
        ENGLISH: "Track personal finances from the command line.",
        SWAHILI: "Fuatilia fedha zako binafsi kwa kutumia mstari wa amri.",
    },
    "cli.help.positionals": {
        ENGLISH: "positional arguments",
        SWAHILI: "hoja za mpangilio",
    },
    "cli.help.options": {ENGLISH: "options", SWAHILI: "machaguo"},
    "cli.help.help": {
        ENGLISH: "show this help message and exit",
        SWAHILI: "onyesha msaada huu na utoke",
    },
    "cli.help.db": {
        ENGLISH: "database file (default: $LIFEPILOT_DB or data/finance.db)",
        SWAHILI: "faili la hifadhidata (chaguo-msingi: $LIFEPILOT_DB au data/finance.db)",
    },
    "cli.help.language": {
        ENGLISH: (
            "language for messages: en or sw "
            "(default: $LIFEPILOT_LANGUAGE, else the system locale)"
        ),
        SWAHILI: (
            "lugha ya maneno: en au sw "
            "(chaguo-msingi: $LIFEPILOT_LANGUAGE, au lugha ya mfumo)"
        ),
    },
    "cli.help.month": {
        ENGLISH: "restrict to one month, as YYYY-MM",
        SWAHILI: "chagua mwezi mmoja, kwa muundo YYYY-MM",
    },
    "cli.help.from": {
        ENGLISH: "start date (inclusive)",
        SWAHILI: "tarehe ya kuanzia (ikihesabiwa)",
    },
    "cli.help.to": {
        ENGLISH: "end date (inclusive)",
        SWAHILI: "tarehe ya kumalizia (ikihesabiwa)",
    },
    "cli.help.init": {
        ENGLISH: "create the database",
        SWAHILI: "tengeneza hifadhidata",
    },
    "cli.help.no_seed": {
        ENGLISH: "skip the starter categorization rules",
        SWAHILI: "acha kanuni za awali za kupanga makundi",
    },
    "cli.help.add": {
        ENGLISH: "record one transaction",
        SWAHILI: "hifadhi muamala mmoja",
    },
    "cli.help.add_amount": {
        ENGLISH: "negative for spending, e.g. -42.50",
        SWAHILI: "hasi kwa matumizi, kwa mfano -42.50",
    },
    "cli.help.default_today": {
        ENGLISH: "default: today",
        SWAHILI: "chaguo-msingi: leo",
    },
    "cli.help.default_rules": {
        ENGLISH: "default: whatever the rules match",
        SWAHILI: "chaguo-msingi: lile ambalo kanuni zinalingana nalo",
    },
    "cli.help.import": {
        ENGLISH: "import a CSV bank export",
        SWAHILI: "ingiza faili la CSV kutoka benki",
    },
    "cli.help.flip_signs": {
        ENGLISH: "export lists expenses as positive",
        SWAHILI: "faili linaorodhesha matumizi kama chanya",
    },
    "cli.help.dry_run": {
        ENGLISH: "parse and print, write nothing",
        SWAHILI: "soma na onyesha, usihifadhi kitu",
    },
    "cli.help.dry_run_limit": {
        ENGLISH: "rows to show in a dry run",
        SWAHILI: "safu za kuonyesha katika jaribio",
    },
    "cli.help.list": {
        ENGLISH: "list transactions",
        SWAHILI: "orodhesha miamala",
    },
    "cli.help.search": {
        ENGLISH: "match text in the description",
        SWAHILI: "tafuta maandishi katika maelezo",
    },
    "cli.help.recategorize": {
        ENGLISH: "re-run rules over stored transactions",
        SWAHILI: "endesha kanuni tena kwa miamala iliyohifadhiwa",
    },
    "cli.help.recategorize_all": {
        ENGLISH: "also revisit already-categorized rows",
        SWAHILI: "pitia pia safu zilizokwisha pangwa",
    },
    "cli.help.set_category": {
        ENGLISH: "set one transaction's category by hand",
        SWAHILI: "weka kundi la muamala mmoja mwenyewe",
    },
    "cli.help.delete": {
        ENGLISH: "delete a transaction",
        SWAHILI: "futa muamala",
    },
    "cli.help.rules": {
        ENGLISH: "manage categorization rules",
        SWAHILI: "simamia kanuni za kupanga makundi",
    },
    "cli.help.rules_list": {
        ENGLISH: "show all rules",
        SWAHILI: "onyesha kanuni zote",
    },
    "cli.help.rules_add": {ENGLISH: "add a rule", SWAHILI: "ongeza kanuni"},
    "cli.help.rules_priority": {
        ENGLISH: "lower wins (default 100)",
        SWAHILI: "ndogo inashinda (chaguo-msingi 100)",
    },
    "cli.help.rules_regex": {
        ENGLISH: "treat the pattern as a regex",
        SWAHILI: "chukulia muundo kama regex",
    },
    "cli.help.rules_rm": {ENGLISH: "delete a rule", SWAHILI: "futa kanuni"},
    "cli.help.rules_seed": {
        ENGLISH: "add the starter ruleset",
        SWAHILI: "ongeza kanuni za awali",
    },
    "cli.help.budget": {
        ENGLISH: "manage monthly budgets",
        SWAHILI: "simamia bajeti za mwezi",
    },
    "cli.help.budget_list": {
        ENGLISH: "show all budgets",
        SWAHILI: "onyesha bajeti zote",
    },
    "cli.help.budget_set": {
        ENGLISH: "set a category's monthly budget",
        SWAHILI: "weka bajeti ya mwezi ya kundi",
    },
    "cli.help.budget_rm": {
        ENGLISH: "remove a budget",
        SWAHILI: "ondoa bajeti",
    },
    "cli.help.report": {
        ENGLISH: "summaries and breakdowns",
        SWAHILI: "muhtasari na mchanganuo",
    },
    "cli.help.report_summary": {
        ENGLISH: "income, expenses, net",
        SWAHILI: "mapato, matumizi, salio",
    },
    "cli.help.report_categories": {
        ENGLISH: "breakdown by category",
        SWAHILI: "mchanganuo kwa kundi",
    },
    "cli.help.report_income": {
        ENGLISH: "break down income instead of spending",
        SWAHILI: "changanua mapato badala ya matumizi",
    },
    "cli.help.report_trend": {
        ENGLISH: "month-by-month totals",
        SWAHILI: "jumla mwezi kwa mwezi",
    },
    "cli.help.report_year": {
        ENGLISH: "yearly spending trends, month by month",
        SWAHILI: "mwelekeo wa matumizi ya mwaka, mwezi kwa mwezi",
    },
    "cli.help.default_this_year": {
        ENGLISH: "default: this year",
        SWAHILI: "chaguo-msingi: mwaka huu",
    },
    "cli.help.report_budget": {
        ENGLISH: "budget vs actual for a month",
        SWAHILI: "bajeti dhidi ya matumizi ya mwezi",
    },
    "cli.help.default_this_month": {
        ENGLISH: "default: this month",
        SWAHILI: "chaguo-msingi: mwezi huu",
    },
    "cli.help.serve": {
        ENGLISH: "browse the reports in a local web UI",
        SWAHILI: "pitia ripoti kwenye kiolesura cha wavuti cha hapa",
    },
    "cli.help.host": {
        ENGLISH: "default: 127.0.0.1 (loopback only)",
        SWAHILI: "chaguo-msingi: 127.0.0.1 (mashine hii tu)",
    },
    "cli.help.open": {
        ENGLISH: "open a browser window",
        SWAHILI: "fungua dirisha la kivinjari",
    },
    # ===================================================================
    # The server behind `lifepilot serve`
    # ===================================================================
    "serve.no_database": {
        ENGLISH: "No database at {path}. Run `lifepilot init` first.",
        SWAHILI: "Hakuna hifadhidata katika {path}. Endesha `lifepilot init` kwanza.",
    },
    "serve.cannot_bind": {
        ENGLISH: "Could not bind {host}:{port} ({reason}).",
        SWAHILI: "Haikuweza kutumia {host}:{port} ({reason}).",
    },
    "serve.serving": {
        ENGLISH: "Serving {path} at {url}",
        SWAHILI: "Inatoa {path} katika {url}",
    },
    "serve.exposed": {
        ENGLISH: (
            "warning: bound to {host}, so anyone who can reach this machine "
            "can read your finances - there is no authentication here."
        ),
        SWAHILI: (
            "angalizo: imefungwa kwa {host}, kwa hiyo yeyote anayeweza "
            "kufikia mashine hii anaweza kuona fedha zako - hakuna "
            "uthibitisho hapa."
        ),
    },
    "serve.stop": {
        ENGLISH: "Press Ctrl+C to stop.",
        SWAHILI: "Bonyeza Ctrl+C kusimamisha.",
    },
    "serve.stopped": {ENGLISH: "Stopped.", SWAHILI: "Imesimama."},
    "serve.no_page": {
        ENGLISH: "No page at {path}",
        SWAHILI: "Hakuna ukurasa katika {path}",
    },
    "serve.render_failed": {
        ENGLISH: "Could not render this page: {message}",
        SWAHILI: "Haikuweza kuonyesha ukurasa huu: {message}",
    },
    "serve.missing_asset": {
        ENGLISH: "Missing static asset",
        SWAHILI: "Faili la ziada halipo",
    },
    # --- the chrome: filters, buttons, links ---------------------------
    "web.filter.month": {ENGLISH: "Month", SWAHILI: "Mwezi"},
    "web.filter.year": {ENGLISH: "Year", SWAHILI: "Mwaka"},
    "web.filter.category": {ENGLISH: "Category", SWAHILI: "Kundi"},
    "web.filter.all": {ENGLISH: "All", SWAHILI: "Zote"},
    "web.filter.search": {ENGLISH: "Search", SWAHILI: "Tafuta"},
    "web.filter.apply": {ENGLISH: "Apply", SWAHILI: "Tumia"},
    "web.button.theme": {ENGLISH: "Theme", SWAHILI: "Muonekano"},
    "web.button.table": {ENGLISH: "Table", SWAHILI: "Jedwali"},
    #: The three labels `app.js` swaps in after a click. They travel as
    #: attributes on the buttons that use them, because a script cannot
    #: import a Python catalogue and a second copy of these strings in
    #: JavaScript is a second copy that drifts.
    "web.button.hide_table": {ENGLISH: "Hide table", SWAHILI: "Ficha jedwali"},
    "web.theme.light": {ENGLISH: "Light", SWAHILI: "Nyepesi"},
    "web.theme.dark": {ENGLISH: "Dark", SWAHILI: "Nyeusi"},
    "web.link.back": {
        ENGLISH: "Back to the dashboard",
        SWAHILI: "Rudi kwenye dashibodi",
    },
    "web.link.see_all": {
        ENGLISH: "See all transactions for this month &rarr;",
        SWAHILI: "Ona miamala yote ya mwezi huu &rarr;",
    },
    # --- the hero figure and its comparison ----------------------------
    "web.hero.net": {
        ENGLISH: "Net &middot; {month}",
        SWAHILI: "Salio &middot; {month}",
    },
    "web.hero.spent_in": {
        ENGLISH: "Spent in {year}",
        SWAHILI: "Kilichotumika mwaka {year}",
    },
    "web.note.transfers": {
        ENGLISH: "Transfers between your own accounts are excluded.",
        SWAHILI: "Uhamisho kati ya akaunti zako mwenyewe haujahesabiwa.",
    },
    "web.delta.no_prior_month": {
        ENGLISH: "no prior month to compare",
        SWAHILI: "hakuna mwezi wa nyuma wa kulinganisha",
    },
    "web.delta.no_prior_year": {
        ENGLISH: "no prior year to compare",
        SWAHILI: "hakuna mwaka wa nyuma wa kulinganisha",
    },
    "web.delta.unchanged_month": {
        ENGLISH: "&#8212; unchanged vs last month",
        SWAHILI: "&#8212; hakuna mabadiliko dhidi ya mwezi uliopita",
    },
    "web.delta.unchanged_year": {
        ENGLISH: "&#8212; unchanged vs last year",
        SWAHILI: "&#8212; hakuna mabadiliko dhidi ya mwaka uliopita",
    },
    "web.delta.month": {
        ENGLISH: "{arrow} {direction} {amount} vs last month",
        SWAHILI: "{arrow} {direction} {amount} dhidi ya mwezi uliopita",
    },
    "web.delta.year": {
        ENGLISH: "{arrow} {direction} {amount} vs {other}",
        SWAHILI: "{arrow} {direction} {amount} dhidi ya {other}",
    },
    "web.delta.up": {ENGLISH: "up", SWAHILI: "juu"},
    "web.delta.down": {ENGLISH: "down", SWAHILI: "chini"},
    # --- table headings, which are sentence case in the dashboard -------
    "web.column.id": {ENGLISH: "ID", SWAHILI: "Kitambulisho"},
    "web.column.date": {ENGLISH: "Date", SWAHILI: "Tarehe"},
    "web.column.description": {ENGLISH: "Description", SWAHILI: "Maelezo"},
    "web.column.amount": {ENGLISH: "Amount", SWAHILI: "Kiasi"},
    "web.column.account": {ENGLISH: "Account", SWAHILI: "Akaunti"},
    "web.count.transactions": {
        ENGLISH: "{count} transaction(s)",
        SWAHILI: "miamala {count}",
    },
    # --- budget meters ---------------------------------------------------
    "web.budget.none_set": {
        ENGLISH: (
            "No budgets set. Add one with "
            "<code>lifepilot budget set food 180</code>."
        ),
        SWAHILI: (
            "Hakuna bajeti iliyowekwa. Ongeza moja kwa "
            "<code>lifepilot budget set food 180</code>."
        ),
    },
    "web.budget.of": {
        ENGLISH: "{spent} of {budget}",
        SWAHILI: "{spent} kati ya {budget}",
    },
    "web.budget.left": {ENGLISH: "left", SWAHILI: "kimesalia"},
    "web.budget.over": {ENGLISH: "over", SWAHILI: "zaidi"},
    "web.budget.remaining": {
        ENGLISH: "{amount} {direction} · {share} used",
        SWAHILI: "{amount} {direction} · {share} kimetumika",
    },
    # ===================================================================
    # The web dashboard
    # ===================================================================
    "web.nav.dashboard": {ENGLISH: "Dashboard", SWAHILI: "Dashibodi"},
    "web.nav.year": {ENGLISH: "Year", SWAHILI: "Mwaka"},
    "web.nav.transactions": {ENGLISH: "Transactions", SWAHILI: "Miamala"},
    "web.title.dashboard": {
        ENGLISH: "Dashboard · {month}",
        SWAHILI: "Dashibodi · {month}",
    },
    "web.title.transactions": {
        ENGLISH: "Transactions · {range}",
        SWAHILI: "Miamala · {range}",
    },
    "web.title.year": {
        ENGLISH: "{year} · yearly trends",
        SWAHILI: "{year} · mwelekeo wa mwaka",
    },
    "web.chart.by_category": {
        ENGLISH: "Spending by category",
        SWAHILI: "Matumizi kwa kundi",
    },
    "web.chart.income_vs_expenses": {
        ENGLISH: "Income vs expenses",
        SWAHILI: "Mapato dhidi ya matumizi",
    },
    "web.chart.income_vs_expenses_months": {
        ENGLISH: "last {count} month(s) with activity",
        SWAHILI: "miezi {count} ya mwisho yenye shughuli",
    },
    "web.chart.budget_vs_actual": {
        ENGLISH: "Budget vs actual",
        SWAHILI: "Bajeti dhidi ya matumizi",
    },
    "web.chart.by_month": {
        ENGLISH: "Spending by month",
        SWAHILI: "Matumizi kwa mwezi",
    },
    "web.chart.year_over_year": {
        ENGLISH: "Year over year",
        SWAHILI: "Mwaka kwa mwaka",
    },
    "web.chart.against": {
        ENGLISH: "{year} against {other}",
        SWAHILI: "{year} dhidi ya {other}",
    },
    "web.chart.all_years": {ENGLISH: "All years", SWAHILI: "Miaka yote"},
    "web.chart.all_years_count": {
        ENGLISH: "{count} year(s) with activity",
        SWAHILI: "miaka {count} yenye shughuli",
    },
    "web.chart.recent": {
        ENGLISH: "Recent transactions",
        SWAHILI: "Miamala ya karibuni",
    },
    "web.empty.month": {
        ENGLISH: "No spending recorded for this month.",
        SWAHILI: "Hakuna matumizi yaliyohifadhiwa mwezi huu.",
    },
    "web.empty.any": {
        ENGLISH: "No transactions recorded yet.",
        SWAHILI: "Hakuna miamala iliyohifadhiwa bado.",
    },
    "web.empty.view": {
        ENGLISH: "No transactions match this view.",
        SWAHILI: "Hakuna miamala inayolingana na mwonekano huu.",
    },
    "web.empty.year": {
        ENGLISH: "No transactions recorded in {year}.",
        SWAHILI: "Hakuna miamala iliyohifadhiwa mwaka {year}.",
    },
    "web.empty.none_recorded": {
        ENGLISH: "no transactions recorded",
        SWAHILI: "hakuna miamala iliyohifadhiwa",
    },
    "web.summary.of_spending": {
        ENGLISH: "{amount} of spending · {count} transaction(s)",
        SWAHILI: "{amount} ya matumizi · miamala {count}",
    },
    "web.summary.year_line": {
        ENGLISH: "Income {income} · net {net} · {count} transaction(s)",
        SWAHILI: "Mapato {income} · salio {net} · miamala {count}",
    },
    "web.summary.income_expenses": {
        ENGLISH: "Income {income} · Expenses {expenses}",
        SWAHILI: "Mapato {income} · Matumizi {expenses}",
    },
    "web.summary.in_year": {
        ENGLISH: "{amount} in {year}",
        SWAHILI: "{amount} mwaka {year}",
    },
    "web.summary.year_on_year": {
        ENGLISH: "{change} year on year",
        SWAHILI: "{change} mwaka kwa mwaka",
    },
    "web.summary.average": {ENGLISH: "avg {amount}", SWAHILI: "wastani {amount}"},
    "web.status.over_budget": {
        ENGLISH: "over budget",
        SWAHILI: "zaidi ya bajeti",
    },
    "web.status.close_to_limit": {
        ENGLISH: "close to limit",
        SWAHILI: "karibu na kikomo",
    },
    "web.status.on_track": {ENGLISH: "on track", SWAHILI: "sawasawa"},
    "web.search.placeholder": {
        ENGLISH: "description",
        SWAHILI: "maelezo",
    },
    "web.language.switch": {
        ENGLISH: "Kiswahili",
        SWAHILI: "English",
    },
    "web.language.switch_title": {
        ENGLISH: "Read this page in Kiswahili",
        SWAHILI: "Soma ukurasa huu kwa Kiingereza",
    },
    # --- chart descriptions, for a screen reader ------------------------
    "web.alt.income_vs_expenses": {
        ENGLISH: (
            "Monthly income and expenses. The table view below lists every "
            "value."
        ),
        SWAHILI: (
            "Mapato na matumizi ya kila mwezi. Jedwali lililo chini "
            "linaorodhesha kila thamani."
        ),
    },
    "web.alt.by_month": {
        ENGLISH: "Spending for each month of {year}.",
        SWAHILI: "Matumizi ya kila mwezi wa {year}.",
    },
    "web.alt.year_over_year": {
        ENGLISH: "Monthly spending in {year} compared with {other}.",
        SWAHILI: "Matumizi ya kila mwezi mwaka {year} yakilinganishwa na {other}.",
    },
}


def written(code: str, language: str | None = ENGLISH, /, **params: object) -> str:
    """One phrase, in words.

    A thin wrapper over `wording.render` so that a caller names the
    catalogue once, here, rather than passing it around.
    """
    return render(CATALOGUE, code, language, **params)


def month_name(index: int, language: str | None = ENGLISH) -> str:
    """One month, spelled out. `index` is 0 for January."""
    from .wording import spoken

    return MONTH_NAMES[spoken(language)][index]


def month_abbr(index: int, language: str | None = ENGLISH) -> str:
    """One month, short enough for an axis. `index` is 0 for January."""
    from .wording import spoken

    return MONTH_ABBR[spoken(language)][index]


def month_label(key: str, language: str | None = ENGLISH) -> str:
    """A "2026-11" key as "November 2026", in the reader's language.

    Falls back to the key itself for anything that is not a month, which
    is the same choice `categories.label_for` makes: showing the stored
    string is more use than showing nothing, and far more use than a
    crash on a reporting page.
    """
    year, _, month = key.partition("-")
    if not month.isdigit() or not 1 <= int(month) <= 12:
        return key
    return f"{month_name(int(month) - 1, language)} {year}"


__all__ = [
    "CATALOGUE",
    "LANGUAGES",
    "MONTH_ABBR",
    "MONTH_NAMES",
    "month_abbr",
    "month_label",
    "month_name",
    "written",
]
