"""The assistant: reading a question, and wording a verified answer.

## Two jobs, deliberately separate

Reading a question for what it is about is one job. Working out the
figures is another, and it does not happen here — it happens in
`services`, through the same functions the dashboard, the reports, the
budgets and the goals screens read. This module decides *which* figures
answer a question, and writes a sentence around whatever comes back.

That separation is the whole accuracy property. An assistant that
computed its own totals would be a second opinion about someone's money,
and the first time it disagreed with the Reports screen the user would
be right to stop trusting both.

## Nothing here invents a figure

Every number in an answer arrives from a tool result. If a tool has
nothing to report — no transactions that month, no food budget — the
answer says so. "You have probably spent around 200,000" is not a
sentence this produces, because there is no code path that could
produce it.

## Questions in two languages

The same reader handles English and Kiswahili, because the words that
say what a question is about are few and the people this is for use
both in one sentence. *Nimetumia kiasi gani* and *how much did I spend*
are the same intent.
"""

from __future__ import annotations

import re

from datetime import date as Date, timedelta

from . import currencies, periods, phrases, refusals
from dataclasses import dataclass, field

#: What a question is asking about.
SPENDING_TOTAL = "spending_total"
TOP_CATEGORY = "top_category"
REDUCE_SPENDING = "reduce_spending"
INCOME_TOTAL = "income_total"
INCOME_COMPARISON = "income_comparison"
BUDGET_STATUS = "budget_status"
BUDGET_PRESSURE = "budget_pressure"
SAVINGS_TOTAL = "savings_total"
SAVINGS_ADVICE = "savings_advice"
SUMMARY = "summary"
PERIOD_COMPARISON = "period_comparison"
TOP_EXPENSES = "top_expenses"
HELP = "help"

INTENTS = (
    SPENDING_TOTAL,
    TOP_CATEGORY,
    REDUCE_SPENDING,
    INCOME_TOTAL,
    INCOME_COMPARISON,
    BUDGET_STATUS,
    BUDGET_PRESSURE,
    SAVINGS_TOTAL,
    SAVINGS_ADVICE,
    SUMMARY,
    PERIOD_COMPARISON,
    TOP_EXPENSES,
    HELP,
)

ENGLISH = "en"
SWAHILI = "sw"

#: How an insight card should read. The app maps these onto its palette.
NEUTRAL = "neutral"
GOOD = "good"
WATCH = "watch"
WARNING = "warning"

#: A question longer than this is not a question. Enforced at the edge
#: too, so a client cannot post an essay to be read.
MAX_QUESTION = 500


class InvalidQuestion(refusals.Refused):
    """Input that cannot be asked, with the field that caused it."""


@dataclass(frozen=True, slots=True)
class InsightRow:
    """One line inside a card."""

    label: str
    value: str

    #: 0..1, when the row is worth a bar. Computed where the figures
    #: are, never by a widget.
    share: float | None = None


@dataclass(frozen=True, slots=True)
class Insight:
    """A small card attached to an answer.

    The structure exists so the words never carry a figure the card does
    not also carry: "Food was 32% of your spending" is a sentence, and a
    bar beside the figure is the same fact read in a glance.
    """

    title: str
    amount: int | None = None
    currency: str = ""
    caption: str | None = None
    ratio: float | None = None
    rows: tuple[InsightRow, ...] = ()
    tone: str = NEUTRAL


@dataclass(frozen=True, slots=True)
class Answer:
    """What the assistant says back."""

    text: str
    insights: tuple[Insight, ...] = ()
    follow_ups: tuple[str, ...] = ()

    #: Which intent was read, and which tools answered it. Returned so a
    #: client — and a test — can see that an answer came from the
    #: ledger rather than from a model's memory.
    intent: str = HELP
    tools: tuple[str, ...] = ()

    #: False when the answer is about the assistant rather than about
    #: money: the help text, or "nothing is recorded yet".
    used_financial_data: bool = True

    #: Every figure the tools produced, as formatted strings. A model
    #: provider's prose is checked against this before it is shown, so
    #: a model cannot state an amount the tools did not calculate.
    figures: frozenset[str] = field(default_factory=frozenset)


# --- reading the question -------------------------------------------------


def language_of(question: str) -> str:
    """Which language to answer in.

    Decided by the words actually used. Someone who asks in Kiswahili
    gets Kiswahili back; anything else gets English, which is the
    language the rest of the app is in.

    Two signals, because one was not enough. A word list can only ever
    hold the words somebody thought of — "nitaweza kununua pikipiki
    lini?" contains no listed word and was answered in English, which
    is the half-translated failure this project treats as worse than
    not translating at all.

    So a shape is read as well as a list. Kiswahili marks person and
    tense on the front of the verb — ni-me-tumia, ni-ta-weza, tu-li-ona
    — which is distinctive enough to recognise verbs no list will ever
    have all of.

    The shape needs two matches and the list needs one, because the
    shape can still collide. English has whole families that fit it:
    un-a-ble, un-a-ware, un-a-vailable; a-me-nd, A-me-rica; a-na-lyse,
    a-na-tomy. "I was unable to analyse this" is two matches and a
    perfectly ordinary English sentence.

    So the `u-` and `a-` subject prefixes are left out, which is what
    those families all start with. The cost is third-person verbs —
    "ametumia", "anatumia" — and that is a fair trade for a question
    somebody asks about their own money, which is almost always in the
    first person. The list still carries any that matter.

    The `ku-` of an infinitive was in here too and has been taken out.
    It matched "kubernetes" and "kumquat", and a check against the
    Kiswahili corpus found it was the deciding signal for none of it:
    every sentence it would have caught was already settled by the list
    or by prefix-and-tense. A rule that earns nothing is not worth the
    false positives it costs.
    """
    words = set(re.findall(r"[a-z]+", question.lower()))
    if words & _SWAHILI_WORDS:
        return SWAHILI

    conjugated = sum(1 for word in words if _SWAHILI_SHAPE.match(word))
    return SWAHILI if conjugated >= 2 else ENGLISH


#: A Kiswahili verb, by its shape rather than by being listed.
#:
#: A subject prefix and a tense — ni/tu/wa followed by me/li/ta/na —
#: with enough letters after them to be a stem rather than a
#: coincidence.
#:
#: `u-`, `a-` and `ku-` are deliberately absent: see `language_of`.
_SWAHILI_SHAPE = re.compile(r"^(?:ni|tu|wa)(?:me|li|ta|na)[a-z]{3,}$")


_SWAHILI_WORDS = frozenset(
    {
        "nimetumia",
        "nimepata",
        "nimeweka",
        "nimelipa",
        "matumizi",
        "mapato",
        "bajeti",
        "akiba",
        "kiasi",
        "gani",
        "mwezi",
        "huu",
        "mwaka",
        "nini",
        "ngapi",
        "muhtasari",
        "nimeokoa",
        "lengo",
        "malengo",
        "punguza",
        "naweza",
        "pesa",
        "fedha",
        "usafiri",
        "chakula",
        "jinsi",
        "zaidi",
        "wapi",
        # Possessives. No English word is "yangu", and almost every
        # question somebody asks about their own money carries one.
        "yangu",
        "langu",
        "zangu",
        "changu",
        "wangu",
        # The question words a word list has no excuse for missing.
        "lini",
        "vipi",
        "kwanini",
        "kiasi",
        "habari",
        # Paying, buying, owing, planning — the verbs this app is about.
        "nimelipa",
        "nililipa",
        "nitalipa",
        "malipo",
        "kulipa",
        "kununua",
        "nimenunua",
        "kupanga",
        "nisaidie",
        "nitaweza",
        "deni",
        "madeni",
        # What is left, which people ask more often than what was spent.
        "baki",
        "imebaki",
        "kimebaki",
        "zimebaki",
        "bakiza",
        "nimebakiza",
        "kilichobaki",
        "salio",
        # When.
        "leo",
        "jana",
        "wiki",
        "siku",
    }
)


def _asks_what_is_left(has) -> bool:
    """Whether the question is about what remains rather than what went.

    People ask this more often than they ask what they spent, and it
    had no reading in either language: "how much is left?" and
    "nimebakiza kiasi gani?" both fell through to the help text. A
    budget is the only thing in this app that has a remainder, so that
    is what the question is taken to mean.
    """
    return has("remaining", "left", "how much is left", "baki", "imebaki",
               "kimebaki", "zimebaki", "bakiza", "kilichobaki", "salio")


def intent_of(question: str) -> str:
    """What this question is about.

    Order matters: "how much have I saved toward my goal" is about
    savings even though it contains "how much", so the specific readings
    are tried before the general ones.
    """
    text = question.lower()

    def has(*words: str) -> bool:
        return any(word in text for word in words)

    about_savings = has("saved", "saving", "savings", "goal", "goals", "akiba",
                        "lengo", "malengo", "nimeokoa", "nimeweka akiba")
    # "Save more" is about saving; "save money on food" is about
    # spending less, and is read below. Bare "save" has to be admitted
    # for the first and withheld from the second, because "How should I
    # save more?" reached no branch at all and was answered with the
    # help text.
    if has("save") and not has("save money", "save on"):
        about_savings = True
    about_budget = has("budget", "budgets", "limit", "bajeti", "kikomo")
    # "Ingiza" is to bring in, and "nimeingiza kiasi gani?" is how
    # somebody asks what they earned. It had no reading in either the
    # list or the shape, so the question came back as the help text —
    # an answer about the app instead of an answer about their money.
    about_income = has("earn", "earned", "income", "salary", "mapato", "kipato",
                       "nilipata", "nimepata", "mshahara", "nimeingiza",
                       "niliingiza", "nitaingiza", "kuingiza", "ingizo",
                       "pato")
    # Kiswahili marks person and tense on the verb, so "spend" arrives as
    # nimetumia (I have spent), nilitumia (I spent) or plain tumia. All
    # three are the same question.
    # Paying is spending. "Nimelipa kiasi gani kwa chakula?" is the
    # same question as "nimetumia kiasi gani kwa chakula?", and went
    # unanswered because only one of the two verbs was listed.
    about_spending = has("spend", "spent", "spending", "expense", "expenses",
                         "cost", "costs", "paid", "pay", "matumizi",
                         "nimetumia", "nilitumia", "nitatumia", "kutumia",
                         "nimelipa", "nililipa", "nitalipa", "kulipa",
                         "malipo", "nimenunua", "kununua", "gharama",
                         "gharimu")

    if has("summary", "overview", "how am i doing", "muhtasari",
           "summarise", "summarize", "my finances", "habari za fedha",
           "habari za pesa", "hali ya fedha"):
        return SUMMARY

    if has("compare", "comparison", "versus", " vs ", "changed",
           "linganisha") and not about_savings:
        if about_income:
            return INCOME_COMPARISON
        return PERIOD_COMPARISON

    if about_savings:
        # Found while checking the Kiswahili side, and wrong in both:
        # "How should I save more?" and "nisaidie kuweka akiba zaidi"
        # are requests for advice, and both were read as a request for
        # the balance — or, in English, not read at all.
        if has("faster", "how can i", "how should i", "how do i", "reach",
               "sooner", "advice", "plan", "monthly", "help me", "more",
               "jinsi", "haraka", "vipi", "nitafikia", "nisaidie",
               "ninawezaje", "zaidi"):
            return SAVINGS_ADVICE
        return SAVINGS_TOTAL

    if about_budget or _asks_what_is_left(has):
        # "ipi" and "lipi" are "which" — the word that turns "how are my
        # budgets" into "which budget needs me".
        if has("close", "near", "over", "exceed", "exceeded", "which",
               "warning", "ipi", "lipi", "inakaribia",
               "karibu") or _asks_what_is_left(has):
            return BUDGET_PRESSURE
        return BUDGET_STATUS

    if about_income:
        return INCOME_TOTAL

    if about_spending:
        if has("reduce", "cut", "save money", "less", "lower", "punguza"):
            return REDUCE_SPENDING
        if has("biggest", "largest", "top", "highest", "most expensive"):
            return TOP_EXPENSES
        # "kundi" is a category. Checked before the bare "kubwa"
        # (biggest) below, because "kundi kubwa" asks which category is
        # largest, not which single purchase was.
        # "Kitu gani" is "what thing", which is how the category
        # question is actually asked — "nimetumia zaidi kwenye kitu
        # gani?" was answered with the month's total instead.
        if has("most", "category", "categories", "where", "going", "wapi",
               "kundi", "makundi", "kitu gani", "zaidi kwenye",
               "kinagharimu"):
            return TOP_CATEGORY
        if has("kubwa"):
            return TOP_EXPENSES
        return SPENDING_TOTAL

    if has("biggest", "largest", "top", "highest"):
        return TOP_EXPENSES
    if has("where", "going", "wapi"):
        return TOP_CATEGORY

    return HELP


# --- which period the question is about -----------------------------------
#
# Every answer used to be about this month, whatever was asked. "How much
# did I spend last month?" returned this month's total — correctly
# calculated, correctly labelled "this month", and not the answer to the
# question. The figure was never invented, which is why nothing caught
# it: the ledger really did say that, about a month nobody asked about.
#
# Read here rather than in the tools so that there is one reading of a
# question shared by both languages, next to the intent reader that is
# already here.

THIS_MONTH = "this_month"
LAST_MONTH = "last_month"
THIS_YEAR = "this_year"
LAST_YEAR = "last_year"
THIS_WEEK = "this_week"
LAST_WEEK = "last_week"
TODAY = "today"
YESTERDAY = "yesterday"
DAY_BEFORE = "day_before_yesterday"
NAMED_MONTH = "named_month"
#: The window before one that has no name anybody says — the week
#: before last week. Only ever used where a comparison needs to name
#: both sides, and deliberately vague rather than wrong.
EARLIER = "earlier"

#: What a question names, longest phrase first.
#:
#: Order is behaviour, and the Kiswahili is why: "mwaka jana" is last
#: year and contains "jana", which on its own is yesterday. A shorter
#: phrase matched first would turn a question about last year into a
#: question about one day. The same trap sits in "wiki iliyopita"
#: against "iliyopita", and in "mwezi jana" against "jana".
_PERIOD_PHRASES: tuple[tuple[str, str], ...] = (
    # Year
    ("mwaka uliopita", LAST_YEAR),
    ("mwaka jana", LAST_YEAR),
    ("last year", LAST_YEAR),
    ("mwaka huu", THIS_YEAR),
    ("this year", THIS_YEAR),
    # Month
    ("mwezi uliopita", LAST_MONTH),
    ("mwezi jana", LAST_MONTH),
    ("last month", LAST_MONTH),
    ("mwezi huu", THIS_MONTH),
    ("this month", THIS_MONTH),
    # Week
    ("wiki iliyopita", LAST_WEEK),
    ("wiki jana", LAST_WEEK),
    ("last week", LAST_WEEK),
    ("wiki hii", THIS_WEEK),
    ("this week", THIS_WEEK),
    # Day. "Juzi" is the day before yesterday, not yesterday — the same
    # distinction `voice` already makes when it reads a date.
    ("day before yesterday", DAY_BEFORE),
    ("juzi", DAY_BEFORE),
    ("yesterday", YESTERDAY),
    ("jana", YESTERDAY),
    ("today", TODAY),
    ("leo", TODAY),
)

#: Matched on whole words, because the short ones are inside longer
#: ones: "leo" sits in Galileo and Napoleon, and "jana" in Ljubljana.
_PERIOD_PATTERNS: tuple[tuple[object, str], ...] = tuple(
    (re.compile(rf"\b{re.escape(phrase)}\b"), name)
    for phrase, name in _PERIOD_PHRASES
)


def period_of(question: str, today: Date) -> tuple[str, periods.Period] | None:
    """The window the question asks about, or None when it names none.

    None is not an error and not a default — it means the question said
    nothing about when, and it is the caller's business what to do with
    that. `respond` treats it as this month, which is what someone who
    asks "how much have I spent?" means.
    """
    text = question.lower()
    found: list[str] = []

    # Longest first, blanking what matched so a shorter phrase inside it
    # cannot match the same words again: "mwaka jana" is last year and
    # must not also register the "jana" in it as yesterday.
    for pattern, name in _PERIOD_PATTERNS:
        blanked, hits = pattern.subn(" ", text)
        if hits:
            text = blanked
            if name not in found:
                found.append(name)

    if len(found) == 1:
        return found[0], _window_for(found[0], today)

    if found:
        # More than one period named — "compare this year with last
        # year", which is a comparison and not a question about either
        # one. Reading the first would answer about half of it.
        return None

    month = _month_named_in(text)
    if month is not None:
        return NAMED_MONTH, _named_month_window(month, today)

    return None


def _window_for(name: str, today: Date) -> periods.Period:
    if name == THIS_MONTH:
        return periods.resolve(periods.MONTH, anchor=today)
    if name == LAST_MONTH:
        return periods.previous(periods.resolve(periods.MONTH, anchor=today))
    if name == THIS_YEAR:
        return periods.resolve(periods.YEAR, anchor=today)
    if name == LAST_YEAR:
        return periods.previous(periods.resolve(periods.YEAR, anchor=today))
    if name == THIS_WEEK:
        return periods.resolve(periods.WEEK, anchor=today)
    if name == LAST_WEEK:
        return periods.previous(periods.resolve(periods.WEEK, anchor=today))
    if name == YESTERDAY:
        return periods.resolve(periods.DAY, anchor=today - timedelta(days=1))
    if name == DAY_BEFORE:
        return periods.resolve(periods.DAY, anchor=today - timedelta(days=2))
    return periods.resolve(periods.DAY, anchor=today)


def _month_named_in(text: str) -> int | None:
    """The month a question names by name, if exactly one does.

    Both languages and both lengths, so "Oktoba", "October", "Okt" and
    "Oct" all land on the tenth month. Two different months named means
    the question is a comparison this does not read, and returning
    neither is better than picking one.
    """
    found: set[int] = set()

    for table in (phrases.MONTH_NAMES, phrases.MONTH_ABBR):
        for language in (ENGLISH, SWAHILI):
            for index, name in enumerate(table[language], start=1):
                if re.search(rf"\b{re.escape(name.lower())}\b", text):
                    found.add(index)

    if len(found) != 1:
        return None
    return found.pop()


def _named_month_window(month: int, today: Date) -> periods.Period:
    """That month, most recently — never a month that has not happened.

    Somebody asking in March about October means last October. Reading
    it as this year's would answer about a month with nothing in it and
    call the emptiness an answer.
    """
    year = today.year if month <= today.month else today.year - 1
    return periods.resolve(periods.MONTH, anchor=Date(year, month, 1))


def validate_question(question: str | None) -> str:
    """Check a question and return it trimmed."""
    text = (question or "").strip()
    if not text:
        raise InvalidQuestion("message", "question.blank")
    if len(text) > MAX_QUESTION:
        raise InvalidQuestion("message", "question.too_long", limit=MAX_QUESTION)
    return text


def title_from(question: str) -> str:
    """A conversation title, from the first question asked.

    So the history list reads as a list of things someone wanted to know
    rather than "Conversation 3".
    """
    text = re.sub(r"\s+", " ", question.strip())
    return text if len(text) <= 48 else text[:45].rstrip() + "…"


# --- wording an answer ----------------------------------------------------
#
# Every function below takes figures that have already been calculated
# and returns sentences. None of them does arithmetic beyond choosing
# which of two phrasings fits — the shares, differences and projections
# all arrive from `services`.


def money(amount: int, currency: str, digits: int = 0) -> str:
    """An amount, as a person would read it."""
    if digits:
        whole, sub = divmod(abs(amount), 10**digits)
        body = f"{whole:,}.{sub:0{digits}d}"
    else:
        body = f"{abs(amount):,}"
    sign = "-" if amount < 0 else ""
    return f"{sign}{_symbol(currency)}{body}"


def _symbol(code: str) -> str:
    """The symbol to put in front of an amount, with its spacing.

    Reads `currencies.SUPPORTED` rather than a table of its own. This was
    five hardcoded entries until Release 2 Phase L — which was fine while
    the product knew five currencies and would have left the other 150
    rendering as a bare code with a space, in the one place the product
    speaks in sentences.

    The spacing rule is this module's own: a lettered symbol wants a gap
    (*TSh 12,500*) and a glyph does not (*$12.50*). It is not on
    `Currency` because it is a property of **this sentence**, and a
    screen's `MoneyText` makes the same decision with different
    constraints.
    """
    found = currencies.SUPPORTED.get(code)
    if found is None:
        return code + " "

    symbol = found.symbol
    return symbol if len(symbol) <= 2 and not symbol.isalpha() else symbol + " "


def percent(ratio: float) -> str:
    return f"{round(ratio * 100)}%"


def line(*parts: str) -> str:
    """Joins sentences into a short paragraph, skipping the empty ones."""
    return " ".join(part for part in parts if part)


#: What to offer next, by intent. Suggestions are the product: nobody
#: knows what a financial assistant can answer until they see a question
#: it handles.
FOLLOW_UPS: dict[str, dict[str, tuple[str, ...]]] = {
    ENGLISH: {
        SPENDING_TOTAL: (
            "What is my biggest spending category?",
            "Compare this month with last month.",
            "Where can I reduce my expenses?",
        ),
        TOP_CATEGORY: (
            "Where can I reduce my expenses?",
            "Am I within my budget?",
            "How much did I spend this month?",
        ),
        TOP_EXPENSES: (
            "What is my biggest spending category?",
            "How much did I spend this month?",
        ),
        REDUCE_SPENDING: (
            "Which budget is close to its limit?",
            "Compare this month with last month.",
        ),
        INCOME_TOTAL: (
            "How much did I spend this month?",
            "Give me a summary of my finances this month.",
        ),
        INCOME_COMPARISON: (
            "How much did I spend this month?",
            "What changed compared with last month?",
        ),
        BUDGET_STATUS: (
            "Which budget is close to its limit?",
            "Where can I reduce my expenses?",
        ),
        BUDGET_PRESSURE: (
            "Where can I reduce my expenses?",
            "How much did I spend this month?",
        ),
        SAVINGS_TOTAL: (
            "How can I reach my savings goal faster?",
            "How much did I spend this month?",
        ),
        SAVINGS_ADVICE: (
            "How much have I saved this year?",
            "Where can I reduce my expenses?",
        ),
        SUMMARY: (
            "What is my biggest spending category?",
            "Am I within my budget?",
            "How much have I saved this year?",
        ),
        PERIOD_COMPARISON: (
            "What is my biggest spending category?",
            "Where can I reduce my expenses?",
        ),
        HELP: (
            "How much did I spend this month?",
            "Am I within my budget?",
            "Give me a summary of my finances this month.",
        ),
    },
    SWAHILI: {
        SPENDING_TOTAL: (
            "Matumizi yangu makubwa ni ya nini?",
            "Linganisha mwezi huu na mwezi uliopita.",
        ),
        TOP_CATEGORY: (
            "Naweza kupunguza matumizi wapi?",
            "Je, nipo ndani ya bajeti yangu?",
        ),
        TOP_EXPENSES: ("Nimetumia kiasi gani mwezi huu?",),
        REDUCE_SPENDING: ("Je, nipo ndani ya bajeti yangu?",),
        INCOME_TOTAL: ("Nimetumia kiasi gani mwezi huu?",),
        INCOME_COMPARISON: ("Nimetumia kiasi gani mwezi huu?",),
        BUDGET_STATUS: ("Naweza kupunguza matumizi wapi?",),
        BUDGET_PRESSURE: ("Naweza kupunguza matumizi wapi?",),
        SAVINGS_TOTAL: ("Nimeokoa kiasi gani mwaka huu?",),
        SAVINGS_ADVICE: ("Nimeokoa kiasi gani mwaka huu?",),
        SUMMARY: (
            "Matumizi yangu makubwa ni ya nini?",
            "Je, nipo ndani ya bajeti yangu?",
        ),
        PERIOD_COMPARISON: ("Matumizi yangu makubwa ni ya nini?",),
        HELP: (
            "Nimetumia kiasi gani mwezi huu?",
            "Je, nipo ndani ya bajeti yangu?",
        ),
    },
}


def follow_ups_for(intent: str, language: str) -> tuple[str, ...]:
    table = FOLLOW_UPS.get(language, FOLLOW_UPS[ENGLISH])
    return table.get(intent, table[HELP])


#: The opening suggestions, shown before anything has been asked.
OPENING_QUESTIONS = {
    ENGLISH: (
        "How much did I spend this month?",
        "Am I within my budget?",
        "How much have I saved this year?",
        "Give me a summary of my finances this month.",
    ),
    SWAHILI: (
        "Nimetumia kiasi gani mwezi huu?",
        "Je, nipo ndani ya bajeti yangu?",
        "Nimeokoa kiasi gani mwaka huu?",
        "Nipe muhtasari wa fedha zangu mwezi huu.",
    ),
}
