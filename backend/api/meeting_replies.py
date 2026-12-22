"""Turning cited meeting evidence into sentences.

Release 2 Phase Q, §8 of the Phase 3 directive. `replies.py`'s sibling,
and deliberately the same shape: every function here receives evidence
that has already been gathered and returns words. **None of them reads a
database and none of them composes a claim.**

What `replies.py` is to figures, this is to citations. That module's
safety property is *every figure in a sentence is one the ledger
produced*; this one's is **every sentence names the meeting and the
moment it came from**. `meeting_answers.Cited` carries both, and nothing
here can write a line without one.

## Why there is no model path waiting here

With no drafting or assistant provider configured — this server's shipped
state, and R5/R13/R49's open question — the answer is assembled from the
citations. A model, if one is ever configured, is handed the **same
citations** and its prose is checked against them, exactly as
`assistant.verify` checks a model's figures today.

What is *not* here is a function that writes a plausible paragraph from a
rule. §11 forbids generating unsupported facts, and a composer that
invented connective prose about what a meeting meant would be doing
precisely that, in the one place nobody would check it.

## The sentences are plain, and that is the bargain

*"Three decisions were recorded in Board meeting."* is plainer than a
model would write and is true. Every default in this product makes the
same trade — `api.replies`' figures-only answers, `wallet.ocr`'s text
layer, `meetings.draft`'s extractive drafter — and it is the trade that
lets the feature ship without deciding which engine may read a room's
words.
"""

from __future__ import annotations

from lifepilot import assistant as brain
from lifepilot.assistant import NEUTRAL, WATCH, Insight, InsightRow
from lifepilot_api.meeting_answers import Gathered
from meetings import questions

EN = brain.ENGLISH
SW = brain.SWAHILI

#: What each answer opens with, by intent and language.
#:
#: `{count}` and `{where}` are the only substitutions, and both are
#: counts of things that were gathered rather than claims about them. A
#: sentence here can be wrong about *how many* only if the gathering was,
#: and cannot be wrong about *what* at all.
OPENINGS: dict[str, dict[str, str]] = {
    questions.DECISIONS: {
        EN: "{count} decision(s) were recorded across {where} meeting(s).",
        SW: "Maamuzi {count} yamerekodiwa katika mikutano {where}.",
    },
    questions.ACTIONS: {
        EN: "{count} action(s) were recorded across {where} meeting(s).",
        SW: "Hatua {count} zimerekodiwa katika mikutano {where}.",
    },
    questions.OPEN_MATTERS: {
        EN: "{count} matter(s) are still open across {where} meeting(s).",
        SW: "Mambo {count} bado hayajatatuliwa katika mikutano {where}.",
    },
    questions.FOLLOW_UP: {
        EN: "{count} action(s) are still waiting on somebody.",
        SW: "Hatua {count} bado zinamsubiri mtu.",
    },
    questions.TOPICS: {
        EN: "{count} topic(s) and point(s) were recorded.",
        SW: "Mada na hoja {count} zimerekodiwa.",
    },
    questions.SPEAKER: {
        EN: "{count} line(s) were said by that speaker.",
        SW: "Mistari {count} ilisemwa na msemaji huyo.",
    },
    questions.SUMMARY: {
        EN: "Here is what was written about {where} meeting(s).",
        SW: "Haya ndiyo yaliyoandikwa kuhusu mikutano {where}.",
    },
}

#: What to say when the gathering found nothing.
#:
#: Each one names **why** there is nothing rather than saying *no
#: results*, because the three reasons need three different things from
#: the reader: draft the minutes, name the voices, or accept that the
#: meeting settled nothing.
NOTHING: dict[str, dict[str, str]] = {
    questions.DECISIONS: {
        EN: (
            "No decisions have been recorded. Minutes have to be drafted "
            "and reviewed before a meeting has any."
        ),
        SW: (
            "Hakuna maamuzi yaliyorekodiwa. Muhtasari lazima uandaliwe na "
            "ukaguliwe kabla mkutano kuwa na yoyote."
        ),
    },
    questions.ACTIONS: {
        EN: (
            "No actions have been recorded. Minutes have to be drafted and "
            "reviewed before a meeting has any."
        ),
        SW: (
            "Hakuna hatua zilizorekodiwa. Muhtasari lazima uandaliwe na "
            "ukaguliwe kabla mkutano kuwa na yoyote."
        ),
    },
    questions.OPEN_MATTERS: {
        EN: "Nothing is recorded as still open.",
        SW: "Hakuna kilichorekodiwa kuwa bado wazi.",
    },
    questions.FOLLOW_UP: {
        EN: "Nothing is waiting on anybody.",
        SW: "Hakuna kinachomsubiri mtu yeyote.",
    },
    questions.TOPICS: {
        EN: (
            "No topics have been recorded. Minutes have to be drafted "
            "before a meeting has any."
        ),
        SW: (
            "Hakuna mada zilizorekodiwa. Muhtasari lazima uandaliwe kabla "
            "mkutano kuwa na yoyote."
        ),
    },
    questions.SPEAKER: {
        EN: (
            "Nothing is recorded for that speaker. Voices have to be given "
            "names on the transcript before this can answer."
        ),
        SW: (
            "Hakuna kilichorekodiwa kwa msemaji huyo. Sauti lazima zipewe "
            "majina kwenye nukuu kabla hii kujibu."
        ),
    },
    questions.SUMMARY: {
        EN: (
            "No summary has been written for these meetings yet. Nothing "
            "here writes one for you."
        ),
        SW: (
            "Hakuna muhtasari ulioandikwa kwa mikutano hii bado. Hakuna "
            "kinachokuandikia hapa."
        ),
    },
}

#: What is said when a ceiling was reached.
INCOMPLETE: dict[str, str] = {
    EN: " Only the most recent meetings were read.",
    SW: " Ni mikutano ya hivi karibuni pekee iliyosomwa.",
}

#: What is said when more was found than is listed.
TRUNCATED: dict[str, str] = {
    EN: " {more} more are not listed.",
    SW: " Mengine {more} hayajaorodheshwa.",
}


def compose(found: Gathered, *, language: str) -> brain.Answer:
    """One answer, from what was gathered and nothing else."""
    tongue = SW if language == SW else EN

    if not found.intent:
        # The assistant's own path handles a question this cannot read.
        # Reached only if a caller asks anyway.
        return brain.Answer(text="", intent="", used_financial_data=False)

    if not found.found_anything:
        return brain.Answer(
            text=NOTHING[found.intent][tongue],
            intent=found.intent,
            tools=("meetings",),
            # Not about money, which is what this flag means — see
            # `brain.Answer`. A meeting answer is never a financial one.
            used_financial_data=False,
        )

    meetings_cited = len({one.recording_id for one in found.citations})
    text = OPENINGS[found.intent][tongue].format(
        count=len(found.citations), where=meetings_cited
    )
    if found.more:
        text += TRUNCATED[tongue].format(more=found.more)
    if not found.complete:
        text += INCOMPLETE[tongue]

    return brain.Answer(
        text=text,
        insights=(_card(found, tongue),),
        intent=found.intent,
        tools=("meetings",),
        used_financial_data=False,
    )


def _card(found: Gathered, tongue: str) -> Insight:
    """The citations, as rows a reader can check.

    The card is where the **evidence** is, which is why the sentence above
    it carries only counts: a reader who wants to know what was decided
    reads the rows, and every row is something somebody said.

    `WATCH` for the two questions that are about things nobody has dealt
    with, `NEUTRAL` otherwise. A card's tone is the app's palette and not
    a judgement about the meeting.
    """
    tone = (
        WATCH
        if found.intent in (questions.OPEN_MATTERS, questions.FOLLOW_UP)
        else NEUTRAL
    )

    return Insight(
        title=found.citations[0].recording_title,
        caption=None,
        tone=tone,
        rows=tuple(
            InsightRow(label=_at(one.at_ms), value=one.text)
            for one in found.citations
        ),
    )


def _at(at_ms: int) -> str:
    """`m:ss`, which is what a transcript line shows.

    The same format the app already uses for a timestamp, so a row in a
    card and a line in the transcript read as the same thing — and the
    figure is what a client offers to play from, which is what makes a
    citation checkable rather than decorative.
    """
    seconds = max(0, at_ms) // 1000
    return f"{seconds // 60}:{seconds % 60:02d}"
