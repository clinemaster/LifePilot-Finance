"""Turning verified figures into sentences.

Every function here receives tool results that have already been
calculated and returns words. None of them does arithmetic on money:
the totals, the shares, the differences and the projections all arrive
from `tools`, which gets them from `services`.

That is what makes this safe to ship with no model configured. The
sentences are plainer than a model would write, and every figure in them
is one the ledger produced.

## When there is nothing to say

An account with no records for the month gets told so. A question about
budgets from someone who has set none gets told that, and is not given
an invented budget to compare against. "You have probably spent around
200,000" is not a sentence any path here can produce.
"""

from __future__ import annotations

from lifepilot import assistant as brain
from lifepilot.assistant import GOOD, NEUTRAL, WARNING, WATCH, Insight, InsightRow

from datetime import date as Date

from lifepilot import phrases, wording

EN = brain.ENGLISH
SW = brain.SWAHILI

#: A category's English label back to its id.
#:
#: `tools` is given no language — the engine must not have one — so the
#: labels it returns are the catalogue's English ones. Translating them
#: belongs here, in the layer that knows what language the answer is
#: being written in.
#:
#: Built from `CATEGORY_NAMES`, whose English side is what
#: `categories.label_for` returns, so the lookup is exact rather than a
#: guess. Every category has a Kiswahili name and always did; the
#: assistant simply never asked for one, and told a Kiswahili reader
#: their biggest expense was "Food".
_CATEGORY_IDS = {
    names[EN]: category_id
    for category_id, names in wording.CATEGORY_NAMES.items()
}


#: Each period, named, with the sentence that says it is not over.
#:
#: Written out per period per language rather than generated, because
#: Kiswahili agrees the verb with the noun's class: a mwezi and a mwaka
#: are "unaendelea", a wiki is "inaendelea". A template would produce
#: confident nonsense for half of these, and the whole point of reading
#: the period is to stop saying things that are not so.
#:
#: `running` is None where the window cannot still be running: a day
#: that has ended, or a period before this one.
_PERIODS = {
    brain.THIS_MONTH: {
        EN: ("this month", "This month is still running, so the figure will grow."),
        SW: ("mwezi huu", "Mwezi bado unaendelea."),
    },
    brain.LAST_MONTH: {
        EN: ("last month", None),
        SW: ("mwezi uliopita", None),
    },
    brain.THIS_YEAR: {
        EN: ("this year", "This year is still running, so the figure will grow."),
        SW: ("mwaka huu", "Mwaka bado unaendelea."),
    },
    brain.LAST_YEAR: {
        EN: ("last year", None),
        SW: ("mwaka jana", None),
    },
    brain.THIS_WEEK: {
        EN: ("this week", "This week is still running, so the figure will grow."),
        SW: ("wiki hii", "Wiki bado inaendelea."),
    },
    brain.LAST_WEEK: {
        EN: ("last week", None),
        SW: ("wiki iliyopita", None),
    },
    brain.TODAY: {
        EN: ("today", "The day is not over, so the figure will grow."),
        SW: ("leo", "Siku bado inaendelea."),
    },
    brain.YESTERDAY: {
        EN: ("yesterday", None),
        SW: ("jana", None),
    },
    brain.DAY_BEFORE: {
        EN: ("the day before yesterday", None),
        SW: ("juzi", None),
    },
    brain.EARLIER: {
        EN: ("the period before", None),
        SW: ("kipindi kilichotangulia", None),
    },
}


def _comparable(previous: dict | None) -> dict | None:
    """The earlier window, when there is one worth naming.

    A zero is not worth a sentence — "last month you spent TSh 0" is a
    claim about a month with no records — and neither is a window this
    cannot name.
    """
    if not previous or not previous["expense"]["amount_minor"]:
        return None
    return previous.get("period")


def _period_label(window: dict, language: str) -> str:
    """What to call the window these figures came from.

    A month named by name gets its name — "Oktoba", or "Desemba 2025"
    when it is not this year, because "December" alone would be read as
    the one coming.
    """
    table = _PERIODS.get(window["name"])
    if table is not None:
        return table[language][0]

    start = Date.fromisoformat(window["from"])
    if start.year == Date.fromisoformat(window["today"]).year:
        return phrases.month_name(start.month - 1, language)
    # A month in another year needs the year said, or "December" reads
    # as the one coming rather than the one gone.
    return phrases.month_label(f"{start.year}-{start.month:02d}", language)


def _in_progress(window: dict, language: str) -> str:
    """The sentence that says the window has not finished, or "".

    Guarded by the window's own flag as well as the table, so a period
    that could be running but is not says nothing.
    """
    if not window.get("is_in_progress"):
        return ""
    table = _PERIODS.get(window["name"])
    running = table[language][1] if table else None
    return f" {running}" if running else ""


def _leading(label: str) -> str:
    """A label at the start of a sentence."""
    return label[0].upper() + label[1:]


def _opening(window: dict, language: str) -> str:
    """The period as the opening words of a sentence.

    A relative label stands on its own — "Last month you spent" — but a
    month's name needs a preposition: "October you spent" is not
    English, and "Oktoba ulitumia" is not Kiswahili either.
    """
    label = _period_label(window, language)
    if window["name"] in _PERIODS:
        return _leading(label)
    return f"In {label}" if language == EN else f"Mnamo {label}"


def _one_or_many(count: int, one: str, many: str) -> str:
    """The form that agrees with [count].

    Kiswahili changes the noun with the count — mwezi/miezi,
    muamala/miamala, lengo/malengo — and the verb with the noun's class.
    The English branches already picked between "needs" and "need"; the
    Kiswahili ones did not, so an account with one month to go was told
    "takriban miezi 1" and one budget under pressure became "Bajeti 1
    zinahitaji uangalizi". Correct arithmetic, and visibly not the
    language anybody speaks.
    """
    return one if count == 1 else many


def _named(label: str, language: str) -> str:
    """A category label in [language], or the label untouched.

    Anything that is not a category name — a goal somebody named, a
    transaction description they typed — passes through unchanged. User
    text is never translated.
    """
    category_id = _CATEGORY_IDS.get(label)
    if category_id is None:
        return label
    return wording.CATEGORY_NAMES[category_id].get(language, label)


def compose(intent: str, results: dict, *, language: str) -> brain.Answer:
    """One answer, from what the tools returned."""
    writer = _WRITERS.get(intent, _help)
    answer = writer(results, language)

    return brain.Answer(
        text=answer.text,
        insights=answer.insights,
        follow_ups=brain.follow_ups_for(intent, language),
        intent=intent,
        tools=tuple(sorted(results)),
        used_financial_data=answer.used_financial_data,
    )


def _say(
    text: str,
    *insights: Insight,
    used_financial_data: bool = True,
) -> brain.Answer:
    return brain.Answer(
        text=text, insights=tuple(insights), used_financial_data=used_financial_data
    )


def _nothing_yet(language: str, window: dict | None = None) -> brain.Answer:
    """What to say when the period holds no records.

    Not zero — nothing. A month with no transactions recorded is not a
    month in which someone spent nothing, and saying "you spent TSh 0"
    would be a claim about their life rather than about their ledger.

    The period is named, because "I have no records for last month" and
    "I have no records yet" are different statements and only one of
    them is true.
    """
    label = _period_label(window, language) if window else None

    if language == EN:
        where = f"for {label}" if label else "for this month yet"
        text = (
            f"I don't have any records {where}. Add a few transactions "
            "and I can tell you where your money is going."
        )
    else:
        # "Bado" is "yet", which only makes sense about a period that
        # is still running. For one that has ended, nothing more is
        # coming. The connector travels with its noun: miamala takes
        # "ya" and kumbukumbu takes "za", and one spelling for both
        # would be wrong half the time.
        opening = (
            "Bado sijaona miamala yoyote ya"
            if window is None or window.get("is_in_progress")
            else "Sina kumbukumbu zozote za"
        )
        text = (
            f"{opening} {label or 'mwezi huu'}. Ongeza michache "
            "nikuonyeshe fedha zako zinakwenda wapi."
        )

    return _say(text, used_financial_data=False)


# --- spending -------------------------------------------------------------


def _spending_total(results: dict, language: str) -> brain.Answer:
    summary = results["financial_summary"]
    window = summary["period"]
    if not summary["has_records"]:
        return _nothing_yet(language, window)

    code = summary["currency"]
    spent = summary["expense"]["formatted"]
    count = summary["transaction_count"]
    previous = summary.get("previous")
    label = _period_label(window, language)
    running = summary["is_in_progress"]

    if language == SW:
        muamala = _one_or_many(count, "muamala", "miamala")
        # Kiswahili marks the tense: a period still running is
        # "umetumia", one that has ended is "ulitumia". Saying "mwezi
        # uliopita umetumia" would be the right figure in the wrong
        # time.
        verb = "umetumia" if running else "ulitumia"
        text = f"{_opening(window, language)} {verb} {spent} katika {muamala} {count}."
        before = _comparable(previous)
        if before:
            text += (
                f" {_leading(_period_label(before, language))} ulitumia "
                f"{previous['expense']['formatted']}."
            )
    else:
        plural = "transaction." if count == 1 else "transactions."
        text = (
            f"You have spent {spent} {label}, across {count} {plural}"
            if running
            else f"{_opening(window, language)} you spent {spent}, across "
            f"{count} {plural}"
        )
        before = _comparable(previous)
        if before:
            text += (
                f" {_leading(_period_label(before, language))} you spent "
                f"{previous['expense']['formatted']}."
            )

    text += _in_progress(window, language)

    return _say(
        text,
        Insight(
            title=(
                f"Spent {label}"
                if language == EN
                else f"Matumizi {label}"
            ),
            amount=summary["expense"]["amount_minor"],
            currency=code,
            caption=(
                f"Income {summary['income']['formatted']} · "
                f"Net {summary['net']['formatted']}"
                if language == EN
                else f"Mapato {summary['income']['formatted']} · "
                f"Salio {summary['net']['formatted']}"
            ),
            tone=NEUTRAL,
        ),
    )


def _top_category(results: dict, language: str) -> brain.Answer:
    breakdown = results["expense_breakdown"]
    window = breakdown["period"]
    if not breakdown["has_records"] or not breakdown["categories"]:
        return _nothing_yet(language, window)

    top = breakdown["categories"][0]
    rest = breakdown["categories"][1:3]
    label = _period_label(window, language)

    if language == SW:
        text = (
            f"Matumizi yako makubwa {label} ni {_named(top['label'], language)}: "
            f"{top['formatted']}, sawa na {top['share_percent']}% ya "
            "matumizi yote."
        )
        if rest:
            others = ", ".join(
                f"{_named(c['label'], language)} ({c['formatted']})"
                for c in rest
            )
            text += f" Inafuatiwa na {others}."
    else:
        text = (
            f"Most of your money {label} went on {_named(top['label'], language)}: "
            f"{top['formatted']}, which is {top['share_percent']}% of "
            "everything you spent."
        )
        if rest:
            others = ", ".join(
                f"{_named(c['label'], language)} ({c['formatted']})"
                for c in rest
            )
            text += f" After that comes {others}."

    return _say(
        text,
        Insight(
            title="Where it went" if language == EN else "Fedha zilikwenda wapi",
            amount=breakdown["total"]["amount_minor"],
            currency=breakdown["currency"],
            caption=_leading(label),
            rows=tuple(
                InsightRow(
                    label=_named(row["label"], language),
                    value=row["formatted"],
                    share=row["share"],
                )
                for row in breakdown["categories"]
            ),
        ),
    )


def _top_expenses(results: dict, language: str) -> brain.Answer:
    found = results["top_expenses"]
    window = found["period"]
    if not found["has_records"]:
        return _nothing_yet(language, window)

    biggest = found["expenses"][0]
    label = _period_label(window, language)

    if language == SW:
        text = (
            f"Matumizi makubwa zaidi {label} ni “{biggest['description']}” "
            f"({_named(biggest['label'], language)}) ya {biggest['formatted']}."
        )
    else:
        text = (
            f"Your largest expense {label} was “{biggest['description']}” "
            f"({_named(biggest['label'], language)}) at {biggest['formatted']}."
        )

    return _say(
        text,
        Insight(
            title="Biggest expenses" if language == EN else "Matumizi makubwa",
            caption=_leading(label),
            rows=tuple(
                InsightRow(label=row["description"], value=row["formatted"])
                for row in found["expenses"]
            ),
        ),
    )


def _reduce_spending(results: dict, language: str) -> brain.Answer:
    breakdown = results["expense_breakdown"]
    budgets = results.get("budget_status", {})
    window = breakdown["period"]

    if not breakdown["has_records"] or not breakdown["categories"]:
        return _nothing_yet(language, window)

    top = breakdown["categories"][0]
    over = [
        row
        for row in budgets.get("categories", [])
        if row["status"] in ("over", "near_limit")
    ]

    if language == SW:
        text = (
            f"Eneo kubwa zaidi ni {_named(top['label'], language)} — "
            f"{top['formatted']}, "
            f"{top['share_percent']}% ya matumizi yako. Hapo ndipo "
            "punguzo dogo linaleta mabadiliko makubwa."
        )
        if over:
            names = ", ".join(_named(row["label"], language) for row in over)
            text += f" Pia angalia {names}: umekaribia au umevuka kikomo."
    else:
        text = (
            f"The biggest single area is {_named(top['label'], language)} at "
            f"{top['formatted']}, "
            f"{top['share_percent']}% of what you spent. A small cut there "
            "moves more than a large cut anywhere else."
        )
        if over:
            names = ", ".join(_named(row["label"], language) for row in over)
            text += f" It is also worth looking at {names}, where you are at or past your limit."

    if not over and budgets.get("has_budgets") is False:
        text += (
            " You have not set any budgets yet — setting one for that "
            "category would give you something to measure against."
            if language == EN
            else " Bado hujaweka bajeti. Ukiweka moja ya eneo hilo "
            "utakuwa na kipimo cha kufuatilia."
        )

    return _say(
        text,
        Insight(
            title="Worth a look" if language == EN else "Inafaa kuangalia",
            rows=tuple(
                InsightRow(
                    label=_named(row["label"], language),
                    value=row["formatted"],
                    share=row["share"],
                )
                for row in breakdown["categories"][:3]
            ),
            tone=WATCH,
        ),
    )


# --- income ---------------------------------------------------------------


def _income_total(results: dict, language: str) -> brain.Answer:
    income = results["income_summary"]
    window = income["period"]
    if not income["has_records"]:
        return _nothing_yet(language, window)

    label = _period_label(window, language)
    running = window.get("is_in_progress")
    in_period = income["in_period"]["formatted"]
    before = _comparable_income(income)

    if not income["period_has_records"]:
        # Nothing recorded in the window asked about. The year total is
        # still worth saying, but "you received TSh 0" is not: an empty
        # ledger is not an income of nothing.
        return _no_income_in(income, window, language)

    # When the question was about a year, the year total *is* the
    # period total, and saying it twice reads as a mistake.
    year_line = None
    if not income["year_is_the_period"]:
        year_label = _period_label(income["year"], language)
        year_line = (year_label, income["in_year"]["formatted"])

    if language == SW:
        verb = "umepata" if running else "ulipata"
        text = f"{_opening(window, language)} {verb} {in_period}."
        if year_line:
            text += f" {_leading(year_line[0])} jumla ni {year_line[1]}."
        if before:
            text += (
                f" {_leading(_period_label(before, language))} ulipata "
                f"{income['before_period']['formatted']}."
            )
    else:
        text = (
            f"You have received {in_period} {label}"
            if running
            else f"{_opening(window, language)} you received {in_period}"
        )
        text += f", and {year_line[1]} {year_line[0]}." if year_line else "."
        # Only when there is something there: "last month it was TSh 0"
        # states a fact about an empty ledger as if it were a fact about
        # the user's income.
        if before:
            text += (
                f" {_leading(_period_label(before, language))} it was "
                f"{income['before_period']['formatted']}."
            )

    return _say(
        text,
        Insight(
            title="Income" if language == EN else "Mapato",
            amount=income["in_period"]["amount_minor"],
            currency=income["currency"],
            caption=_leading(label),
            tone=GOOD,
        ),
    )


def _no_income_in(income: dict, window: dict, language: str) -> brain.Answer:
    """No income recorded in the window, said as the nothing it is."""
    label = _period_label(window, language)

    if language == EN:
        text = f"I have no income recorded for {label}."
        if not income["year_is_the_period"] and income["in_year"]["amount_minor"]:
            year_label = _period_label(income["year"], language)
            text += f" {_leading(year_label)} the total is {income['in_year']['formatted']}."
    else:
        text = f"Sina kumbukumbu za mapato ya {label}."
        if not income["year_is_the_period"] and income["in_year"]["amount_minor"]:
            year_label = _period_label(income["year"], language)
            text += f" {_leading(year_label)} jumla ni {income['in_year']['formatted']}."

    return _say(text)


def _comparable_income(income: dict) -> dict | None:
    """The earlier window, when it holds income worth naming.

    Both halves have to be there: an amount worth a sentence, and a
    window this can put a name to.
    """
    before = income.get("before_period")
    if not before or not before["amount_minor"]:
        return None
    return income.get("before_period_window")


def _income_comparison(results: dict, language: str) -> brain.Answer:
    income = results["income_summary"]
    if not income["has_records"]:
        return _nothing_yet(language, income["period"])

    this_year = income["in_year"]["formatted"]
    last_year = income.get("before_year")

    has_last_year = bool(last_year and last_year["amount_minor"])

    if language == SW:
        text = f"Mwaka huu umepata {this_year}."
        if has_last_year:
            text += f" Mwaka uliopita ulipata {last_year['formatted']}."
        else:
            text += " Sina kumbukumbu za mwaka uliopita za kulinganisha."
    else:
        text = f"You have received {this_year} this year."
        if has_last_year:
            text += f" Last year the total was {last_year['formatted']}."
        else:
            text += " I have nothing recorded for last year to compare it with."

    return _say(
        text,
        Insight(
            title="Income" if language == EN else "Mapato",
            amount=income["in_year"]["amount_minor"],
            currency=income["currency"],
            caption=_leading(_period_label(income["year"], language)),
            tone=GOOD,
        ),
    )


# --- budgets --------------------------------------------------------------


def _no_budgets(language: str) -> brain.Answer:
    """No budget set is not a budget of zero, and not one to invent."""
    return _say(
        "You have not set any budgets yet. Once you set one, I can tell "
        "you how much of it is left and warn you before you pass it."
        if language == EN
        else "Bado hujaweka bajeti yoyote. Ukiweka, nitakuambia kiasi "
        "kilichobaki na kukuonya kabla hujavuka.",
    )


def _budget_status(results: dict, language: str) -> brain.Answer:
    budgets = results["budget_status"]
    if not budgets["has_budgets"]:
        return _no_budgets(language)

    overall = budgets["overall"]
    counts = budgets["counts"]
    window = budgets["period"]
    label = _period_label(window, language)
    running = window.get("is_in_progress")

    if overall:
        left = overall["remaining"]["formatted"]
        used = overall["utilization_percent"]
        if language == SW:
            verb = "umetumia" if running else "ulitumia"
            text = (
                f"{_opening(window, language)} {verb} "
                f"{overall['spent']['formatted']} kati ya "
                f"{overall['limit']['formatted']} ({used}%). "
            )
            if overall["remaining"]["amount_minor"] >= 0:
                text += (
                    f"Umebakiza {left}." if running else f"Ulibakiza {left}."
                )
            else:
                text += f"Umevuka kwa {left.lstrip('-')}."
        else:
            text = (
                f"You have used {overall['spent']['formatted']} of your "
                f"{overall['limit']['formatted']} budget for {label}, "
                f"which is {used}%. "
            )
            if overall["remaining"]["amount_minor"] >= 0:
                # "For the rest of the month" is only true while there
                # is a rest of the month.
                text += (
                    f"That leaves {left} for the rest of the month."
                    if running
                    else f"That left {left} unspent."
                )
            else:
                text += f"You are {left.lstrip('-')} over."
    else:
        total = len(budgets["categories"])
        text = (
            f"You have {total} category "
            + ("budget" if total == 1 else "budgets")
            + f" set for {label}, and no overall one."
            if language == EN
            else f"Una bajeti {total} za makundi {label}, bila bajeti ya jumla."
        )

    pressured = counts.get("over", 0) + counts.get("near_limit", 0)
    if pressured:
        # "Of them" had nothing to refer to: the sentence before this
        # one is about the overall budget, not about a list.
        text += (
            f" {pressured} of your "
            + _one_or_many(pressured, "budgets needs", "budgets need")
            + " attention."
            if language == EN
            else f" Bajeti {pressured} "
            + _one_or_many(pressured, "inahitaji", "zinahitaji")
            + " uangalizi."
        )

    return _say(text, *_budget_insights(budgets, language))


def _budget_pressure(results: dict, language: str) -> brain.Answer:
    budgets = results["budget_status"]
    if not budgets["has_budgets"]:
        return _no_budgets(language)

    label = _period_label(budgets["period"], language)

    pressing = [
        row
        for row in budgets["categories"]
        if row["status"] in ("over", "near_limit", "approaching")
    ]

    if not pressing:
        text = (
            "Nothing is close to its limit. Every budget you have set is "
            f"comfortably on track {label}."
            if language == EN
            else f"Hakuna bajeti iliyokaribia kikomo. Zote zipo sawa {label}."
        )
        return _say(text, *_budget_insights(budgets, language))

    worst = pressing[0]
    over = [row for row in pressing if row["status"] == "over"]

    if language == SW:
        if over:
            names = ", ".join(_named(row["label"], language) for row in over)
            text = f"Umevuka bajeti ya {names}. "
        else:
            text = ""
        text += (
            f"{_named(worst['label'], language)} ipo kwenye "
            f"{worst['utilization_percent']}% — "
            f"{worst['spent']['formatted']} kati ya {worst['limit']['formatted']}"
        )
        # The English branch ends with what is left, and this one did
        # not: same engine, same figure available, and the Kiswahili
        # reader simply told less. A half-translated answer is the
        # failure this project treats as worse than none.
        remaining = worst["remaining"]["amount_minor"]
        text += (
            f", imebaki {worst['remaining']['formatted']}."
            if remaining >= 0
            else f", ambayo ni {worst['remaining']['formatted'].lstrip('-')} "
            "zaidi ya kikomo."
        )
    else:
        if over:
            names = ", ".join(_named(row["label"], language) for row in over)
            text = f"You have passed your {names} budget. "
        else:
            text = ""
        text += (
            f"{_named(worst['label'], language)} is at "
            f"{worst['utilization_percent']}% — "
            f"{worst['spent']['formatted']} of {worst['limit']['formatted']}"
        )
        remaining = worst["remaining"]["amount_minor"]
        text += (
            f", leaving {worst['remaining']['formatted']}."
            if remaining >= 0
            else f", which is {worst['remaining']['formatted'].lstrip('-')} over."
        )

    return _say(text, *_budget_insights(budgets, language))


def _budget_insights(budgets: dict, language: str) -> tuple[Insight, ...]:
    rows = budgets["categories"]
    if not rows:
        return ()

    return (
        Insight(
            title="Budgets" if language == EN else "Bajeti",
            caption=_leading(_period_label(budgets["period"], language)),
            rows=tuple(
                InsightRow(
                    label=_named(row["label"], language),
                    value=f"{row['spent']['formatted']} / {row['limit']['formatted']}",
                    # Uncapped on purpose: a bar that stops at full hides
                    # the overspend the feature exists to surface.
                    share=row["utilization"],
                )
                for row in rows[:5]
            ),
            tone=_tone_for(rows),
        ),
    )


def _tone_for(rows: list) -> str:
    if any(row["status"] == "over" for row in rows):
        return WARNING
    if any(row["status"] == "near_limit" for row in rows):
        return WATCH
    return GOOD


# --- savings --------------------------------------------------------------


def _no_goals(language: str) -> brain.Answer:
    return _say(
        "You have not set any savings goals yet. Once you set one, I can "
        "show you how far along it is and what it would take to finish."
        if language == EN
        else "Bado hujaweka lengo lolote la akiba. Ukiweka, nitakuonyesha "
        "umefika wapi na kinachohitajika kulikamilisha.",
    )


def _savings_total(results: dict, language: str) -> brain.Answer:
    savings = results["savings_summary"]
    if not savings["has_goals"]:
        return _no_goals(language)

    active = savings["active"]
    done = len(savings["completed"])

    if language == SW:
        text = (
            f"Umeweka {savings['total_saved']['formatted']} kati ya "
            f"{savings['total_target']['formatted']} "
            f"({savings['progress_percent']}%) kwenye malengo yanayoendelea."
        )
        if active:
            nearest = active[0]
            text += (
                f" {nearest['name']} ndilo lililo karibu zaidi, "
                f"{nearest['progress_percent']}%."
            )
        if done:
            lengo = _one_or_many(done, "lengo", "malengo")
            text += f" Umekamilisha {lengo} {done}."
    else:
        text = (
            f"You have set aside {savings['total_saved']['formatted']} of "
            f"{savings['total_target']['formatted']} across the goals you are "
            f"still working on — {savings['progress_percent']}%."
        )
        if active:
            nearest = active[0]
            text += (
                f" {nearest['name']} is closest, at "
                f"{nearest['progress_percent']}%."
            )
        if done:
            text += (
                f" You have finished {done} goal."
                if done == 1
                else f" You have finished {done} goals."
            )

    return _say(
        text,
        Insight(
            title="Set aside" if language == EN else "Umeweka akiba",
            amount=savings["total_saved"]["amount_minor"],
            currency=savings["currency"],
            caption=(
                f"of {savings['total_target']['formatted']}"
                if language == EN
                else f"kati ya {savings['total_target']['formatted']}"
            ),
            ratio=savings["progress"],
            rows=tuple(
                InsightRow(
                    label=goal["name"],
                    value=f"{goal['saved']['formatted']} / {goal['target']['formatted']}",
                    share=goal["progress"],
                )
                for goal in active[:4]
            ),
            tone=GOOD,
        ),
    )


def _savings_advice(results: dict, language: str) -> brain.Answer:
    plan = results["savings_plan"]
    if not plan["has_goals"] or plan["goal"] is None:
        return _no_goals(language)

    goal = plan["goal"]
    months = plan["months_to_reach"]
    monthly = plan["assumed_monthly"]["formatted"]

    if language == SW:
        text = (
            f"{goal['name']} ipo {goal['progress_percent']}%, imebakiza "
            f"{goal['remaining']['formatted']}."
        )
        if months:
            text += (
                f" Ukiweka {monthly} kila mwezi, ungefika baada ya "
                f"takriban {_one_or_many(months, 'mwezi', 'miezi')} "
                f"{months} — hii ni kadirio, ikizingatiwa "
                "mchango wa kila mwezi bila kutoa."
            )
        else:
            text += (
                " Mwezi huu haujabakiza ziada ya kuchangia, hivyo siwezi "
                "kukadiria muda bila kujua utachangia kiasi gani."
            )
    else:
        text = (
            f"{goal['name']} is {goal['progress_percent']}% complete, with "
            f"{goal['remaining']['formatted']} to go."
        )
        if months:
            text += (
                f" If you put aside {monthly} a month — what you had left "
                f"over this month — you would reach it in about {months} "
                + ("month" if months == 1 else "months")
                + ". That is an estimate, assuming "
                + plan["assumptions"]
                + "."
            )
        else:
            text += (
                " This month did not leave a surplus to contribute from, so "
                "I cannot estimate a date without knowing what you plan to "
                "put aside."
            )

    return _say(
        text,
        Insight(
            title=goal["name"],
            amount=goal["saved"]["amount_minor"],
            currency=plan["currency"],
            caption=(
                f"of {goal['target']['formatted']}"
                if language == EN
                else f"kati ya {goal['target']['formatted']}"
            ),
            ratio=goal["progress"],
            tone=GOOD,
        ),
    )


# --- overview -------------------------------------------------------------


def _summary(results: dict, language: str) -> brain.Answer:
    financial = results["financial_summary"]
    window = financial["period"]
    if not financial["has_records"]:
        return _nothing_yet(language, window)

    breakdown = results["expense_breakdown"]
    budgets = results["budget_status"]

    income = financial["income"]["formatted"]
    expense = financial["expense"]["formatted"]
    net = financial["net"]["formatted"]
    label = _period_label(window, language)
    running = window.get("is_in_progress")

    if language == SW:
        got, spent_verb = (
            ("umepata", "umetumia") if running else ("ulipata", "ulitumia")
        )
        text = (
            f"{_opening(window, language)}: {got} {income}, "
            f"{spent_verb} {expense}, salio {net}."
        )
    else:
        received, spent_verb = (
            ("you have received", "spent")
            if running
            else ("you received", "spent")
        )
        text = (
            f"{_opening(window, language)} {received} {income} and "
            f"{spent_verb} {expense}, leaving {net}. That is income minus "
            "expenses in LifePilot, not an account balance."
        )

    if breakdown["categories"]:
        top = breakdown["categories"][0]
        text += (
            f" Most of it went on {_named(top['label'], language)} "
            f"({top['formatted']})."
            if language == EN
            else f" Sehemu kubwa ilikwenda {_named(top['label'], language)} "
            f"({top['formatted']})."
        )

    if budgets["has_budgets"]:
        counts = budgets["counts"]
        pressured = counts.get("over", 0) + counts.get("near_limit", 0)
        text += (
            (
                f" {pressured} of your budgets "
                + ("needs" if pressured == 1 else "need")
                + " attention."
                if pressured
                else " Every budget you set is on track."
            )
            if language == EN
            else (
                f" Bajeti {pressured} "
                + _one_or_many(pressured, "inahitaji", "zinahitaji")
                + " uangalizi."
                if pressured
                else " Bajeti zako zote zipo sawa."
            )
        )

    insights = [
        Insight(
            title=_leading(label),
            amount=financial["net"]["amount_minor"],
            currency=financial["currency"],
            caption=(
                f"In {income} · Out {expense}"
                if language == EN
                else f"Ndani {income} · Nje {expense}"
            ),
            tone=GOOD if financial["net"]["amount_minor"] >= 0 else WATCH,
        )
    ]
    if breakdown["categories"]:
        insights.append(
            Insight(
                title="Where it went" if language == EN else "Fedha zilikwenda wapi",
                rows=tuple(
                    InsightRow(
                        label=_named(row["label"], language),
                        value=row["formatted"],
                        share=row["share"],
                    )
                    for row in breakdown["categories"][:4]
                ),
            )
        )

    return _say(text, *insights)


def _period_comparison(results: dict, language: str) -> brain.Answer:
    compared = results["compare_periods"]
    window = compared["period"]
    if not compared["has_records"]:
        return _nothing_yet(language, window)

    lines = {row["key"]: row for row in compared["lines"]}
    expense = lines.get("expense")
    moved = compared["categories"][0] if compared["categories"] else None

    if expense is None:
        return _nothing_yet(language, window)

    label = _period_label(window, language)
    earlier = compared["earlier_period"]
    earlier_label = _period_label(earlier, language)
    running = window.get("is_in_progress")

    direction_en = "more" if expense["amount_minor"] > 0 else "less"
    direction_sw = "zaidi" if expense["amount_minor"] > 0 else "pungufu"
    size = expense["formatted"].lstrip("-")

    if language == SW:
        verb = "umetumia" if running else "ulitumia"
        text = (
            f"{_opening(window, language)} {verb} {size} {direction_sw} "
            f"kuliko {earlier_label} "
            f"({compared['later']['expense']['formatted']} dhidi ya "
            f"{compared['earlier']['expense']['formatted']})."
        )
        if moved and moved["amount_minor"]:
            text += (
                f" Mabadiliko makubwa ni {_named(moved['label'], language)}, "
                f"{moved['formatted'].lstrip('-')}."
            )
    else:
        opening = (
            f"You have spent {size} {direction_en} {label}"
            if running
            else f"{_opening(window, language)} you spent {size} "
            f"{direction_en}"
        )
        text = (
            f"{opening} than {earlier_label} — "
            f"{compared['later']['expense']['formatted']} against "
            f"{compared['earlier']['expense']['formatted']}."
        )
        if moved and moved["amount_minor"]:
            way = "up" if moved["amount_minor"] > 0 else "down"
            text += (
                f" The biggest change was {_named(moved['label'], language)}, {way} "
                f"{moved['formatted'].lstrip('-')}."
            )

    if not compared["later_is_complete"]:
        text += (
            f" {_leading(label)} is not finished, so it is not a "
            "like-for-like comparison yet."
            if language == EN
            else f" {_leading(label)} haujaisha, hivyo ulinganisho bado "
            "si kamili."
        )

    return _say(
        text,
        Insight(
            title=(
                f"{_leading(label)} vs {earlier_label}"
                if language == EN
                else f"{_leading(label)} dhidi ya {earlier_label}"
            ),
            rows=(
                InsightRow(
                    label=_leading(label),
                    value=compared["later"]["expense"]["formatted"],
                ),
                InsightRow(
                    label=_leading(earlier_label),
                    value=compared["earlier"]["expense"]["formatted"],
                ),
            ),
            tone=WATCH if expense["amount_minor"] > 0 else GOOD,
        ),
    )


def _help(results: dict, language: str) -> brain.Answer:
    """What this can answer, when the question was not one of them.

    Listing real questions rather than apologising: the useful thing to
    tell someone whose question was not understood is what *is*
    understood.
    """
    text = (
        "I can look at what you have recorded in LifePilot and answer "
        "questions about your spending, income, budgets and savings "
        "goals. Try one of the questions below — or ask in your own "
        "words."
        if language == EN
        else "Naweza kuangalia ulichorekodi LifePilot na kujibu maswali "
        "kuhusu matumizi, mapato, bajeti na malengo ya akiba. Jaribu "
        "mojawapo ya maswali hapa chini."
    )
    return _say(text, used_financial_data=False)


_WRITERS = {
    brain.SPENDING_TOTAL: _spending_total,
    brain.TOP_CATEGORY: _top_category,
    brain.TOP_EXPENSES: _top_expenses,
    brain.REDUCE_SPENDING: _reduce_spending,
    brain.INCOME_TOTAL: _income_total,
    brain.INCOME_COMPARISON: _income_comparison,
    brain.BUDGET_STATUS: _budget_status,
    brain.BUDGET_PRESSURE: _budget_pressure,
    brain.SAVINGS_TOTAL: _savings_total,
    brain.SAVINGS_ADVICE: _savings_advice,
    brain.SUMMARY: _summary,
    brain.PERIOD_COMPARISON: _period_comparison,
    brain.HELP: _help,
}
