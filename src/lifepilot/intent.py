"""Which part of LifePilot a spoken sentence is about.

Phase 3 of the shared speech engine, §2's Stage B — *identify the user
intention and the relevant module*. One pure function over a tokenised
sentence; no database, no clock, no framework, so every rule here is tested
as a **table of cases** the way `wallet/expiry.py` and `recurrence.py` are.

## What this does not do

It does not read an amount, a date, a category or a name. Those are
`voice.py`'s, and they are good at it: this says *which reader to call* and
then gets out of the way. The division matters because the alternative —
one reader that decides what a sentence is about **and** takes it apart — is
a function nobody can test a sentence against without asserting on fourteen
fields at once.

It also does not decide between an expense and an income. `voice._kind_of`
has done that since Release 2 Phase F and does it from the same words this
module would have to use; two readers of one distinction is how they come to
disagree about *"nimelipa"*.

## Precedence is the whole of this module

Several cues can be true of one sentence, and the order they are resolved
in is what makes the difference between a useful answer and a wrong one:

    question > reminder > note > goal > budget > transaction

Each step of that order exists because of a sentence that is wrong without
it, and the four that matter are:

- **"How much did I spend this month?"** carries `spend`, which is the
  strongest expense cue there is. Read as a transaction it becomes a form
  asking somebody to confirm an expense they were asking a question about.
  So a question wins.
- **"Remind me to pay the rent on Monday"** carries `pay`. Read as a
  transaction it files money nobody has spent yet — which is the one thing
  §3 forbids outright. So a reminder wins.
- **"Create a note about my budget"** carries `budget`. Read as a budget it
  changes what the app calls overspending, from a sentence that asked for a
  note. So a note wins.
- **"Add a goal to save money for a new car"** carries `save`, and
  *"nataka kuweka akiba"* carries `akiba`, both of which also open a budget
  sentence in Kiswahili. A goal is an intention with a target; a budget is a
  limit per month. The goal cue is the more specific, so it wins.

This is Phase Q's D462 in a new place — *a cue for a heading loses to a cue
for a decision* — and the same reasoning: when two cues fire, the one whose
mistake is worse loses.

## A question is recognised by how a sentence opens

Speech has no punctuation, so nothing can be read off a `?`. What
distinguishes *"how much did I spend"* from *"I spent"* is that the first
**opens** with an interrogative, and that is what this reads: the marker has
to be in the first few words. A `how much` anywhere in the sentence would
make *"I spent twenty thousand, which is not much"* a question.

## Nothing is guessed

`read` returns `None` where no cue fires, and that is the honest answer
rather than a fallback to the commonest intent. A sentence read as the wrong
thing costs somebody a form they have to cancel; a sentence read as nothing
costs them a choice they can make in one tap — and the screen offers that
choice. `meetings.questions.intent_of` made the same decision for the same
reason.
"""

from __future__ import annotations

#: A sentence about money moving: an expense or an income. Which of the two
#: is `voice._kind_of`'s answer, not this module's.
TRANSACTION = "transaction"

#: A spending limit per month.
BUDGET = "budget"

#: Something being saved towards, with a target and maybe a deadline.
GOAL = "goal"

#: Something to write down.
NOTE = "note"

#: Something to be reminded of, which in this product is a note with a time
#: on it — the owner's decision in Phase 3, because there is no Tasks module
#: and §1 forbids duplicating one that does not exist.
REMINDER = "reminder"

#: A question about records this product already holds. Answered by the
#: assistant, which reads the ledger rather than creating anything.
QUESTION = "question"

#: Every intent, in the order they are resolved. The order is the module —
#: see the docstring above — and it is a tuple so a test can assert it
#: rather than inferring it from the code.
ORDER = (QUESTION, REMINDER, NOTE, GOAL, BUDGET, TRANSACTION)


#: How many words from the start a question marker has to appear in.
#:
#: Four. *"So how much did I spend"* and *"Kwa hiyo nimetumia kiasi gani"*
#: both open with filler, and a marker further in than this is somebody
#: using the words in passing rather than asking.
QUESTION_WINDOW = 4


#: Words that open a question.
#:
#: Both languages, and the Kiswahili ones are not translations of the
#: English: *"kiasi gani"* is two words and is the only way to ask *how
#: much*, so the pair is matched rather than either word alone — `gani`
#: alone means *which* and appears in ordinary sentences.
_ASKS = frozenset(
    {
        # English
        "how",
        "what",
        "which",
        "when",
        "why",
        "who",
        "where",
        "show",
        "list",
        "summarise",
        "summarize",
        "tell",
        "am",
        "do",
        "did",
        "is",
        "are",
        "can",
        # Kiswahili
        "nionyeshe",
        "onyesha",
        "orodhesha",
        "nielezee",
        "niambie",
        "lini",
        "nini",
        "kwanini",
        "mangapi",
        "ngapi",
        "yapi",
        "zipi",
        "nimetumia",  # only with a question word after it; see `_asks`
    }
)

#: The ones that are a question only in company.
#:
#: *"Nimetumia"* opens the commonest expense sentence there is
#: (*"nimetumia elfu kumi kwa chakula"*) and also the commonest question
#: (*"nimetumia kiasi gani mwezi huu"*). The word cannot decide; what
#: decides is whether an asking word follows it.
_NEEDS_A_PARTNER = frozenset({"nimetumia", "am", "do", "did", "is", "are", "can"})

#: The words that turn one of the above into a question.
_PARTNERS = frozenset(
    {"kiasi", "gani", "ngapi", "mangapi", "much", "many", "i", "my", "me"}
)


#: Pairs that are a question wherever they appear.
#:
#: *"Kiasi gani"* is the only way to ask *how much* in Kiswahili and is
#: interrogative in every position — *"nimelipa kiasi gani kwa usafiri"*
#: puts it at the end. The **pair** is matched and not `kiasi` alone, which
#: means *amount* in ordinary speech: *"kiasi cha elfu kumi"* is "about ten
#: thousand" and asks nothing.
_ASKING_PAIRS = (("kiasi", "gani"),)

#: Single words that are interrogative wherever they appear.
#: `ikoje` and `vipi` are "how is it" and "how", and both land at the end
#: of a Kiswahili question rather than the start — *"bajeti yangu ikoje"*.
#: The opening-words rule cannot see them, and without them that sentence
#: read as a **budget**: the one failure in the corpus where a question
#: was about to be answered by creating a record.
_ASKING_ANYWHERE = frozenset({"ngapi", "mangapi", "ikoje", "ikoje?", "vipi"})


def _asks(words: list[str]) -> bool:
    """Whether this sentence opens with a question.

    Read in two passes, and the second is the reason this is not a set
    lookup: a word that is a question marker *only in company* is checked
    against what follows it, because deciding from the word alone would
    make every *"nimetumia elfu kumi"* a question.
    """
    if set(words) & _ASKING_ANYWHERE:
        return True

    for first, second in _ASKING_PAIRS:
        for index, word in enumerate(words[:-1]):
            if word == first and words[index + 1] == second:
                return True

    opening = words[:QUESTION_WINDOW]

    for index, word in enumerate(opening):
        if word not in _ASKS:
            continue
        if word not in _NEEDS_A_PARTNER:
            return True
        # The partner may be anywhere after it: *"nimetumia kiasi gani"*
        # puts it next, *"did I spend much"* three words along.
        if any(later in _PARTNERS for later in words[index + 1 :]):
            return True

    return False


#: Being reminded of something, which is a note with a time on it.
_REMINDS = frozenset(
    {
        "nikumbushe",
        "kumbusha",
        "nikumbushie",
        "ukumbushe",
        "kikumbusho",
        "remind",
        "reminder",
        "reminders",
        # People say *task* whatever the product calls it, and §5's own
        # example is "Create a task to renew my insurance". There is no
        # Tasks module, so the sentence becomes a note with a time on it —
        # the owner's decision for this phase — and the word still has to
        # be heard or the example in the directive reads as nothing.
        "task",
        "tasks",
        "todo",
    }
)

#: Writing something down.
#:
#: *"Kumbuka"* is *remember* and `nikumbushe` is *remind me* — one letter
#: apart in the stem and a different intent, which is why both lists are
#: spelled out rather than matched on a prefix.
_NOTES = frozenset(
    {
        "andika",
        "niandikie",
        "kumbuka",
        "nikumbuke",
        "dokezo",
        "noti",
        "note",
        "notes",
        "jot",
        "remember",
        "memo",
    }
)

#: Something being saved towards.
_GOALS = frozenset(
    {
        "lengo",
        "malengo",
        "akiba",
        "kuweka",
        "goal",
        "goals",
        "save",
        "saving",
        "savings",
        "target",
        "towards",
        # §6's own example is "complete my master's research proposal by
        # March", which carries no saving word at all: what makes it a goal
        # is finishing something by a date. `want` is deliberately **not**
        # here — "I want to know what I spent" is a question wearing an
        # intention.
        "complete",
        "finish",
        "achieve",
        "kukamilisha",
        "kumaliza",
        # *"Nahitaji kuhifadhi laki tano kwa safari"* -- I need to set
        # aside five hundred thousand for a trip. `kuhifadhi` is the verb;
        # `nahitaji` stays out for the same reason `want` does, because "I
        # need to know what I spent" is a question wearing an intention.
        "kuhifadhi",
        "kujiwekea",
        "kufikia",
    }
)

#: A limit per month.
_BUDGETS = frozenset(
    {
        "bajeti",
        "kikomo",
        "budget",
        "budgets",
        "limit",
        "cap",
        "allowance",
    }
)

#: Money that has already moved.
#:
#: Deliberately **not** a copy of `voice._SPENT` and `voice._RECEIVED`: this
#: is the union of what they match, read from them at import so the two can
#: never drift. A second list of spending words is a second answer to *is
#: this an expense*.
def _moved() -> frozenset[str]:
    from . import voice

    return frozenset(voice._SPENT | voice._RECEIVED)


def read(words: list[str]) -> str | None:
    """Which intent [words] carries, or None.

    [words] is a tokenised, lowercased sentence — `voice._tokenise`'s
    output, passed in rather than produced here so one sentence is split
    once and the two readers cannot disagree about where its words are.
    """
    if not words:
        return None

    present = set(words)

    if _asks(words):
        return QUESTION
    if present & _REMINDS:
        return REMINDER
    if present & _NOTES:
        return NOTE
    if present & _GOALS:
        return GOAL
    if present & _BUDGETS:
        return BUDGET
    if present & _moved():
        return TRANSACTION

    return None


def cues() -> dict[str, frozenset[str]]:
    """Every cue list, by the intent it points at.

    For the gate that checks no word points at two intents at once — which
    would make the answer depend on `ORDER` rather than on the sentence, and
    is the shape of defect `ORDER` exists to resolve deliberately rather
    than accidentally.
    """
    return {
        REMINDER: _REMINDS,
        NOTE: _NOTES,
        GOAL: _GOALS,
        BUDGET: _BUDGETS,
    }
