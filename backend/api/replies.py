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

from lifepilot import wording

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


def _nothing_yet(language: str) -> brain.Answer:
    """What to say when the month holds no records.

    Not zero — nothing. A month with no transactions recorded is not a
    month in which someone spent nothing, and saying "you spent TSh 0"
    would be a claim about their life rather than about their ledger.
    """
    return _say(
        "I don't have any records for this month yet. Add a few "
        "transactions and I can tell you where your money is going."
        if language == EN
        else "Bado sijaona miamala yoyote ya mwezi huu. Ongeza michache "
        "nikuonyeshe fedha zako zinakwenda wapi.",
        used_financial_data=False,
    )


# --- spending -------------------------------------------------------------


def _spending_total(results: dict, language: str) -> brain.Answer:
    summary = results["financial_summary"]
    if not summary["has_records"]:
        return _nothing_yet(language)

    code = summary["currency"]
    spent = summary["expense"]["formatted"]
    count = summary["transaction_count"]
    previous = summary.get("previous")

    if language == SW:
        muamala = _one_or_many(count, "muamala", "miamala")
        text = f"Mwezi huu umetumia {spent} katika {muamala} {count}."
        if previous and previous["expense"]["amount_minor"]:
            text += (
                f" Mwezi uliopita ulitumia "
                f"{previous['expense']['formatted']}."
            )
        if summary["is_in_progress"]:
            text += " Mwezi bado unaendelea."
    else:
        text = f"You have spent {spent} this month, across {count} "
        text += "transaction." if count == 1 else "transactions."
        if previous and previous["expense"]["amount_minor"]:
            text += f" Last month you spent {previous['expense']['formatted']}."
        if summary["is_in_progress"]:
            text += " This month is still running, so the figure will grow."

    return _say(
        text,
        Insight(
            title="Spent this month" if language == EN else "Matumizi mwezi huu",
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
    if not breakdown["has_records"] or not breakdown["categories"]:
        return _nothing_yet(language)

    top = breakdown["categories"][0]
    rest = breakdown["categories"][1:3]

    if language == SW:
        text = (
            f"Matumizi yako makubwa mwezi huu ni {_named(top['label'], language)}: "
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
            f"Most of your money this month went on {_named(top['label'], language)}: "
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
            caption="This month" if language == EN else "Mwezi huu",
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
    if not found["has_records"]:
        return _nothing_yet(language)

    biggest = found["expenses"][0]

    if language == SW:
        text = (
            f"Matumizi makubwa zaidi mwezi huu ni “{biggest['description']}” "
            f"({_named(biggest['label'], language)}) ya {biggest['formatted']}."
        )
    else:
        text = (
            f"Your largest expense this month was “{biggest['description']}” "
            f"({_named(biggest['label'], language)}) at {biggest['formatted']}."
        )

    return _say(
        text,
        Insight(
            title="Biggest expenses" if language == EN else "Matumizi makubwa",
            caption="This month" if language == EN else "Mwezi huu",
            rows=tuple(
                InsightRow(label=row["description"], value=row["formatted"])
                for row in found["expenses"]
            ),
        ),
    )


def _reduce_spending(results: dict, language: str) -> brain.Answer:
    breakdown = results["expense_breakdown"]
    budgets = results.get("budget_status", {})

    if not breakdown["has_records"] or not breakdown["categories"]:
        return _nothing_yet(language)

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
    if not income["has_records"]:
        return _nothing_yet(language)

    if language == SW:
        text = (
            f"Mwezi huu umepata {income['this_month']['formatted']}. "
            f"Mwaka huu jumla ni {income['this_year']['formatted']}."
        )
        if income.get("last_month", {}).get("amount_minor"):
            text += f" Mwezi uliopita ulipata {income['last_month']['formatted']}."
    else:
        text = (
            f"You have received {income['this_month']['formatted']} this month, "
            f"and {income['this_year']['formatted']} so far this year."
        )
        # Only when there is something there: "last month it was TSh 0"
        # states a fact about an empty ledger as if it were a fact about
        # the user's income.
        if income.get("last_month", {}).get("amount_minor"):
            text += f" Last month it was {income['last_month']['formatted']}."

    return _say(
        text,
        Insight(
            title="Income" if language == EN else "Mapato",
            amount=income["this_month"]["amount_minor"],
            currency=income["currency"],
            caption="This month" if language == EN else "Mwezi huu",
            tone=GOOD,
        ),
    )


def _income_comparison(results: dict, language: str) -> brain.Answer:
    income = results["income_summary"]
    if not income["has_records"]:
        return _nothing_yet(language)

    this_year = income["this_year"]["formatted"]
    last_year = income.get("last_year")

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
            amount=income["this_year"]["amount_minor"],
            currency=income["currency"],
            caption="This year" if language == EN else "Mwaka huu",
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

    if overall:
        left = overall["remaining"]["formatted"]
        used = overall["utilization_percent"]
        if language == SW:
            text = (
                f"Umetumia {overall['spent']['formatted']} kati ya "
                f"{overall['limit']['formatted']} ({used}%). "
            )
            text += (
                f"Umebakiza {left}."
                if overall["remaining"]["amount_minor"] >= 0
                else f"Umevuka kwa {left.lstrip('-')}."
            )
        else:
            text = (
                f"You have used {overall['spent']['formatted']} of your "
                f"{overall['limit']['formatted']} monthly budget, which is "
                f"{used}%. "
            )
            text += (
                f"That leaves {left} for the rest of the month."
                if overall["remaining"]["amount_minor"] >= 0
                else f"You are {left.lstrip('-')} over."
            )
    else:
        total = len(budgets["categories"])
        text = (
            f"You have {total} category "
            + ("budget" if total == 1 else "budgets")
            + " set for this month, and no overall one."
            if language == EN
            else f"Una bajeti {total} za makundi mwezi huu, bila bajeti ya jumla."
        )

    pressured = counts.get("over", 0) + counts.get("near_limit", 0)
    if pressured:
        text += (
            f" {pressured} of them "
            + ("needs" if pressured == 1 else "need")
            + " attention."
            if language == EN
            else f" {pressured} kati yake "
            + _one_or_many(pressured, "inahitaji", "zinahitaji")
            + " uangalizi."
        )

    return _say(text, *_budget_insights(budgets, language))


def _budget_pressure(results: dict, language: str) -> brain.Answer:
    budgets = results["budget_status"]
    if not budgets["has_budgets"]:
        return _no_budgets(language)

    pressing = [
        row
        for row in budgets["categories"]
        if row["status"] in ("over", "near_limit", "approaching")
    ]

    if not pressing:
        text = (
            "Nothing is close to its limit. Every budget you have set is "
            "comfortably on track this month."
            if language == EN
            else "Hakuna bajeti iliyokaribia kikomo. Zote zipo sawa mwezi huu."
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
            caption="This month" if language == EN else "Mwezi huu",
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
    if not financial["has_records"]:
        return _nothing_yet(language)

    breakdown = results["expense_breakdown"]
    budgets = results["budget_status"]

    income = financial["income"]["formatted"]
    expense = financial["expense"]["formatted"]
    net = financial["net"]["formatted"]

    if language == SW:
        text = (
            f"Mwezi huu: umepata {income}, umetumia {expense}, salio "
            f"{net}."
        )
    else:
        text = (
            f"This month you have received {income} and spent {expense}, "
            f"leaving {net}. That is income minus expenses in LifePilot, "
            "not an account balance."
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
            title="This month" if language == EN else "Mwezi huu",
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
    if not compared["has_records"]:
        return _nothing_yet(language)

    lines = {row["key"]: row for row in compared["lines"]}
    expense = lines.get("expense")
    moved = compared["categories"][0] if compared["categories"] else None

    if expense is None:
        return _nothing_yet(language)

    direction_en = "more" if expense["amount_minor"] > 0 else "less"
    direction_sw = "zaidi" if expense["amount_minor"] > 0 else "pungufu"
    size = expense["formatted"].lstrip("-")

    if language == SW:
        text = (
            f"Mwezi huu umetumia {size} {direction_sw} kuliko mwezi "
            f"uliopita ({compared['later']['expense']['formatted']} dhidi ya "
            f"{compared['earlier']['expense']['formatted']})."
        )
        if moved and moved["amount_minor"]:
            text += (
                f" Mabadiliko makubwa ni {_named(moved['label'], language)}, "
                f"{moved['formatted'].lstrip('-')}."
            )
    else:
        text = (
            f"You have spent {size} {direction_en} this month than last — "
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
            " This month is not finished, so it is not a like-for-like "
            "comparison yet."
            if language == EN
            else " Mwezi huu haujaisha, hivyo ulinganisho bado si kamili."
        )

    return _say(
        text,
        Insight(
            title="This month vs last" if language == EN else "Mwezi huu dhidi ya uliopita",
            rows=(
                InsightRow(
                    label="This month" if language == EN else "Mwezi huu",
                    value=compared["later"]["expense"]["formatted"],
                ),
                InsightRow(
                    label="Last month" if language == EN else "Mwezi uliopita",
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
