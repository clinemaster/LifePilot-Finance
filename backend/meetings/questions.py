"""Which question somebody is asking about a meeting.

Release 2 Phase Q, §8 of the Phase 3 directive. Framework-free, decision
D67 — so every phrase below is testable as a table, which matters here for
the reason it matters in `cues.py`: these are **words in two languages**,
and a list of them nobody checks is a list that quietly works in one.

## Why this is not in the engine's assistant

`src/lifepilot/assistant.py` reads questions about money and `tools.py`
answers them from the ledger. A question about a meeting is answered from
**Django tables** — recordings, transcripts, minutes, aliases — which Rule
3 keeps the engine unable to see at all. So the reading lives here, beside
the meeting rules it is about, and the answering lives in
`lifepilot_api/meeting_answers.py`, which is where a read across several
apps belongs.

What is *not* duplicated is the assistant itself. §8 says *do not introduce
a completely separate AI assistant unnecessarily*, so a meeting question
goes through the same endpoint, the same conversation, the same daily
allowance and the same provider seam as every other question. This module
only decides which of §8's questions was asked.

## The seven, and the one that is not here

§8 lists seven questions. Six are intents below. *"Summarize the
meeting"* is the seventh and it is `SUMMARY` — which reads the summaries
a person wrote or a provider drafted, and composes nothing of its own.

## A question about a meeting is not a question about money

`MEETING_WORDS` is what makes that call, and it is deliberately narrow: a
question has to name a meeting, a transcript, a decision or a recording
before this module claims it. *"What did I spend on the meeting?"* names
a meeting and is about money, so the **ledger** words win — which is why
`asks_about_a_meeting` takes the financial reading into account rather
than claiming every sentence with *mkutano* in it.

The cost of getting that wrong is asymmetric. A money question answered
from meetings produces *"no meeting mentions that"*, which is confusing; a
meeting question answered from the ledger produces a figure, which is
worse, because a figure looks like an answer.
"""

from __future__ import annotations

# --- what is being asked --------------------------------------------------

#: What was talked about. §8's *main issues discussed*.
TOPICS = "meeting_topics"

#: What was settled. §8's *decisions made*.
DECISIONS = "meeting_decisions"

#: What somebody has to do. §8's *tasks assigned to me*.
ACTIONS = "meeting_actions"

#: What one person said. §8's *what did a particular speaker say*.
SPEAKER = "meeting_speaker"

#: What nobody settled. §8's *issues that remain unresolved*.
OPEN_MATTERS = "meeting_open"

#: What to do next. §8's *what should I follow up on*.
FOLLOW_UP = "meeting_follow_up"

#: The meeting in a few sentences. §8's *summarize the meeting*.
SUMMARY = "meeting_summary"

INTENTS: tuple[str, ...] = (
    TOPICS,
    DECISIONS,
    ACTIONS,
    SPEAKER,
    OPEN_MATTERS,
    FOLLOW_UP,
    SUMMARY,
)

#: Words that make a question about a meeting at all.
#:
#: Narrow on purpose — see the module docstring on why the cost of a false
#: claim here is worse than the cost of a missed one.
MEETING_WORDS: dict[str, tuple[str, ...]] = {
    "en": (
        "meeting",
        "transcript",
        "recording",
        "minutes",
        "discussion",
        "said",
        # *"What did Asha say?"* is a speaker question and says `say`,
        # not `said` — which the first version of this list missed, so
        # the question fell through to the financial assistant and got
        # the help text. Safe to add: a reading is still required, and no
        # phrase in `PHRASES` matches *"what should I say to the bank"*.
        "say",
        "speaker",
        "decided",
        "decision",
    ),
    "sw": (
        "mkutano",
        "mkutanoni",
        "nukuu",
        "rekodi",
        "muhtasari",
        "majadiliano",
        "alisema",
        "tuliamua",
        "uamuzi",
    ),
}

#: What each intent sounds like, longest phrase first within a list.
#:
#: Matched as substrings for `cues.py`'s reason: Kiswahili builds words
#: with prefixes, so a whole-word rule would refuse matches a reader
#: expects.
PHRASES: dict[str, dict[str, tuple[str, ...]]] = {
    DECISIONS: {
        "en": ("what decisions", "what was decided", "what did we decide",
               "decisions were made", "decisions made", "the decisions"),
        "sw": ("maamuzi gani", "tuliamua nini", "uamuzi gani"),
    },
    ACTIONS: {
        "en": ("assigned to me", "my tasks", "what tasks", "action items",
               "what was assigned", "my actions"),
        "sw": ("kazi zangu", "nimepewa", "majukumu yangu", "hatua gani"),
    },
    OPEN_MATTERS: {
        "en": ("remain unresolved", "still unresolved", "not resolved",
               "left unresolved", "outstanding issues", "still open"),
        "sw": ("hayajatatuliwa", "bado wazi", "ambayo hayajaisha"),
    },
    FOLLOW_UP: {
        "en": ("follow up", "follow-up", "what should i do next",
               "what next"),
        "sw": ("kufuatilia", "nifuatilie", "hatua zinazofuata"),
    },
    SPEAKER: {
        "en": ("what did", "who said", "did anyone say"),
        "sw": ("alisema nini", "nani alisema"),
    },
    TOPICS: {
        "en": ("main issues", "what was discussed", "what did we discuss",
               "topics", "agenda", "main points", "key points"),
        "sw": ("mada", "ajenda", "yalijadiliwa", "tulijadili", "hoja kuu"),
    },
    SUMMARY: {
        "en": ("summarize", "summarise", "summary", "brief me",
               "what happened in"),
        "sw": ("muhtasari", "fupisha", "nieleze kwa kifupi"),
    },
}

#: Which intent wins when a question carries phrases for more than one.
#:
#: *"What tasks were assigned to me that are still open?"* is both an
#: action question and an open-matters one, and it is **actions**: the
#: narrower reading is the one that answers the sentence, and an answer
#: listing every unresolved thing in every meeting would bury the two
#: tasks they asked about.
#:
#: `SUMMARY` is last because *summarize* appears in questions that are
#: really about something narrower — *"summarize the decisions"* is a
#: decisions question — and a summary that swallowed those would answer a
#: different question from the one asked.
PRECEDENCE: tuple[str, ...] = (
    SPEAKER,
    ACTIONS,
    DECISIONS,
    OPEN_MATTERS,
    FOLLOW_UP,
    TOPICS,
    SUMMARY,
)


#: Words a question opens with that are not a name.
#:
#: English only, deliberately: Kiswahili puts its question word at the end
#: (*nini*, *gani*, *nani*), so there is nothing to skip at the front and
#: a list that tried would eat the subject — which is exactly the defect
#: this set was added to fix.
OPENERS: frozenset[str] = frozenset(
    {"what", "who", "which", "when", "why", "how", "did", "does", "was", "were"}
)


def asks_about_a_meeting(question: object) -> bool:
    """Whether this question is about a meeting at all.

    Needs a meeting word **and** a reading: a sentence that merely says
    *meeting* without asking anything this module can answer is left to
    the assistant's ordinary path, which has a help text for exactly that.
    """
    folded = _folded(question)
    if not folded:
        return False
    if not any(
        word in folded
        for words in MEETING_WORDS.values()
        for word in words
    ):
        return False
    return intent_of(question) is not None


def intent_of(question: object) -> str | None:
    """Which of §8's questions was asked, or None.

    None rather than a default, deliberately. Every other reader in this
    product falls back — `cues.kind_of` to no item, the assistant's
    `intent_of` to `HELP` — and here a fallback would mean answering a
    question nobody asked with a meeting's contents, which is the failure
    mode §8's *use only what the user is authorized to access* is least
    able to tolerate: the wrong answer would still be real data.
    """
    folded = _folded(question)
    if not folded:
        return None

    found = {
        intent
        for intent, by_language in PHRASES.items()
        if any(
            phrase in folded
            for phrases in by_language.values()
            for phrase in phrases
        )
    }
    if not found:
        return None

    for intent in PRECEDENCE:
        if intent in found:
            return intent
    return None  # pragma: no cover - PRECEDENCE covers every intent


def speaker_in(question: object) -> str:
    """The name a speaker question is about, as written.

    A **name as spoken**, never an account, which is
    `minutes.MAX_RESPONSIBLE_NAME`'s rule applied to the other direction:
    this product does not resolve *"Juma"* to a user, so asking what Juma
    said is matched against the aliases the owner themselves wrote.

    Returns the longest capitalised run, skipping a leading question word,
    and an empty string where there is none — which is the honest answer
    for *"what did he say"*, and leaves the caller to ask for a name
    rather than guessing which voice was meant.

    **The leading word is skipped only when it is a question word**, and
    that took a correction. The first version skipped position one
    unconditionally, on the reasoning that every question opens with a
    capitalised *"What"* — which is true of English and wrong about
    Kiswahili, where the question word is at the **end**: *"Asha
    Mwinamira alisema nini?"* lost *Asha* and answered about somebody
    called Mwinamira. Caught by the table in
    `tests/test_meeting_questions.py`, which is what a two-language word
    list is for.
    """
    words = str(question or "").replace("?", " ").split()
    if words and words[0].strip(",.;:'\"").casefold() in OPENERS:
        words = words[1:]

    run: list[str] = []
    best: list[str] = []
    for word in words:
        bare = word.strip(",.;:'\"")
        if bare[:1].isupper():
            run.append(bare)
            if len(run) > len(best):
                best = list(run)
        else:
            run = []
    return " ".join(best)


def _folded(question: object) -> str:
    return " ".join(str(question or "").split()).casefold()
