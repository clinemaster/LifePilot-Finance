"""How a sentence announces that it is a decision, an action or a risk.

Phase 2 Stage 10. No Django — decision D67's division — so every phrase
below is testable as a table, which matters more here than anywhere else
in this stage: these are **words in two languages**, and a list of them
that nobody checks is a list that quietly works in one.

## Why a server with no AI can still draft minutes

The default minutes provider is **extractive**: it does not write prose,
it picks sentences out of the transcript and labels them. That is a
weaker feature than a language model summarising a meeting, and it is a
real one — which is the same bargain every other default in this project
makes (`api.extraction`'s rule-based parser, `wallet.ocr`'s text layer,
`api.assistant`'s figures-only answers). **Every default runs in-process
and needs no credential.**

It is also the only kind of draft whose citations cannot be wrong. An
extractive item *is* a segment, so the thing `minutes.resolve` checks is
true by construction rather than by trust — and that makes this provider
the one the citation gate can be tested against honestly.

## Why cue phrases and not a model

Because meetings announce themselves. *"So we agreed"*, *"tumeamua"*,
*"action for Juma"*, *"nitafuatilia"* — people say what they are doing
when they do it, and in a meeting more than anywhere, because they are
speaking for a record.

This will miss things. A decision reached by everybody nodding is a
decision this cannot see, and that is stated in `docs/MEETINGS.md` rather
than hidden: the honest claim for the local provider is *"the minutes it
drafts are a start"*, not *"these are your minutes"*.

## Kiswahili is not a translation of the English list

The phrases people actually use differ, and translating the English cues
word for word would produce a list that is grammatical and that nobody
says. *"Tumeamua"* (we have decided) and *"tumekubaliana"* (we have
agreed) carry what *"we agreed"* carries; *"hatua"* (step, measure) is
how an action item gets named; *"tatizo"* and *"changamoto"* are how a
problem gets raised.

They are also **matched on a casefolded, stripped segment**, which is why
there are no capitalised variants here: `casefold` rather than `lower`,
because it is the comparison that handles more than ASCII and this
product has no business assuming its input is ASCII.
"""

from __future__ import annotations

from . import minutes

#: Phrases that mark a sentence as a decision, by language of origin.
#:
#: Split by language only for the reader's benefit — matching tries both
#: lists against every segment, because a `mixed` meeting switches mid
#: sentence and a transcript does not say where.
DECISION_CUES = {
    "en": (
        "we agreed",
        "we have agreed",
        "we decided",
        "we have decided",
        "it was agreed",
        "it was decided",
        "the decision is",
        "we will go with",
        "we are going with",
        "agreed that",
        "resolved that",
        "approved the",
        "we approve",
    ),
    "sw": (
        "tumeamua",
        "tumekubaliana",
        "tumekubali",
        "iliamuliwa",
        "ilikubaliwa",
        "uamuzi ni",
        "tutaenda na",
        "tumepitisha",
        "imepitishwa",
    ),
}

#: Phrases that mark a sentence as something somebody is to do.
#:
#: `"is to"` was here and was removed: it is grammar rather than a
#: commitment, so *"The decision is to proceed in January"* came out as an
#: action — and because an action outranks a decision (see `PRECEDENCE`),
#: a loose cue here does not merely add a wrong item, it **relabels a
#: right one**. A cue that fires on ordinary sentence construction is not
#: a cue. Caught by `tests/test_minutes.py`.
ACTION_CUES = {
    "en": (
        "action for",
        "action item",
        "will send",
        "will follow up",
        "will prepare",
        "will check",
        "will confirm",
        "will call",
        "will draft",
        "to send",
        "to follow up",
        "needs to",
        "has to",
        "i will",
        "please send",
        "take this up",
        "by friday",
        "by monday",
        "by next week",
        "before the end of",
    ),
    "sw": (
        "atafuatilia",
        "nitafuatilia",
        "tutafuatilia",
        "atatuma",
        "nitatuma",
        "tutatuma",
        "atahakikisha",
        "nitahakikisha",
        "anapaswa",
        "inapaswa",
        "tafadhali tuma",
        "hatua ya",
        "jukumu la",
        "kazi ya",
        "ifikapo",
        "kabla ya",
    ),
}

#: Phrases that mark a sentence as a concern nobody settled.
RISK_CUES = {
    "en": (
        "the risk is",
        "a risk",
        "the problem is",
        "the concern is",
        "i am worried",
        "we are worried",
        "the challenge is",
        "we may not",
        "there is a chance",
        "if that happens",
        "we are behind",
        "running out of",
        "not clear who",
        "still unclear",
        "unresolved",
    ),
    "sw": (
        "tatizo ni",
        "changamoto ni",
        "hatari ni",
        "nina wasiwasi",
        "tuna wasiwasi",
        "tunachelewa",
        "haijulikani",
        "bado haijulikani",
        "inaweza kushindikana",
        "tunakosa",
    ),
}

#: Phrases that mark a sentence as the meeting turning to something.
#:
#: Release 2 Phase Q, for §3's *agenda items, where identifiable* and
#: §2's *main discussion topics*. These are the cues this module is most
#: confident about after the decision ones, because an agenda is the one
#: thing a chair says out loud on purpose: *"next item"*, *"ajenda ya
#: pili"*, *"let's discuss the budget"*.
#:
#: **`"kuhusu"` is deliberately not here**, and it is the clearest
#: example of this module's own rule. It means *about* or *regarding* and
#: appears in ordinary sentences all day — *"tulizungumza kuhusu bei"*
#: (we talked about the price) is not a chair opening an item. A cue that
#: fires on ordinary sentence construction is not a cue, which is the
#: lesson `"is to"` taught `ACTION_CUES`.
TOPIC_CUES = {
    "en": (
        "next item",
        "first item",
        "agenda item",
        "on the agenda",
        "moving on to",
        "turning to",
        "let's discuss",
        "let us discuss",
        "let's talk about",
        "the next topic",
    ),
    "sw": (
        "ajenda",
        "jambo linalofuata",
        "tuzungumzie",
        "tujadili",
        "tuanze na",
        "mada inayofuata",
    ),
}

#: Phrases that mark a sentence as one the reader should not miss.
#:
#: **The shortest list here, and the least confident**, which is stated
#: rather than hidden: people announce a decision reliably and announce
#: importance rarely. What this catches is the explicit marker — *"the key
#: point is"*, *"jambo muhimu"* — and it misses everything a room simply
#: understood to matter.
#:
#: That is why `PRECEDENCE` puts it last of five. A sentence that settles
#: something, commits somebody or raises a worry is that thing first; the
#: fact that it also sounded important is not a second item.
POINT_CUES = {
    "en": (
        "the key point",
        "the main point",
        "the important thing",
        "worth noting",
        "note that",
        "bear in mind",
    ),
    "sw": (
        "jambo muhimu",
        "la muhimu ni",
        "kumbuka kwamba",
        "ikumbukwe",
    ),
}

#: Every cue, by the kind it marks.
BY_KIND = {
    minutes.DECISION: DECISION_CUES,
    minutes.ACTION: ACTION_CUES,
    minutes.RISK: RISK_CUES,
    minutes.TOPIC: TOPIC_CUES,
    minutes.POINT: POINT_CUES,
}

#: Which kind wins when a sentence carries cues for more than one.
#:
#: *"We agreed Juma will send the quotation by Friday"* is both a decision
#: and an action, and it is **an action**: the decision is recorded in the
#: body either way, and an action with nobody assigned to it is the thing
#: that gets forgotten. A risk loses to both, because a sentence that
#: settles something is not an open concern however worried it sounds.
#:
#: Release 2 Phase Q put the two new kinds at the **end**, and that order
#: is load-bearing rather than arbitrary. *"Let's discuss the budget — we
#: agreed to cut it"* announces a topic and settles something, and it is
#: a decision: a topic is a heading, and a heading that swallowed the
#: decision under it would lose the thing people act on. The same
#: argument one step further down makes a point lose to all four.
#:
#: This is the direction that matters. A loose cue in either new list can
#: only add a weak item; it cannot relabel a decision as a heading.
PRECEDENCE = (
    minutes.ACTION,
    minutes.DECISION,
    minutes.RISK,
    minutes.TOPIC,
    minutes.POINT,
)

#: Words that introduce the person responsible, in order of specificity.
#:
#: Used only to find *where a name is likely to be*, never to decide who
#: somebody is — see `minutes.MAX_RESPONSIBLE_NAME` on why a name here is
#: a name as spoken and never an account.
RESPONSIBLE_MARKERS = {
    "en": ("action for", "assigned to", "over to"),
    "sw": ("hatua ya", "jukumu la", "kazi ya"),
}


def kind_of(text: str) -> str | None:
    """Which kind [text] announces itself as, or None.

    Matched on a casefolded segment against both languages at once,
    because a `mixed` meeting switches mid sentence and the transcript
    does not say where.
    """
    folded = (text or "").casefold()
    if not folded.strip():
        return None

    found = {
        kind
        for kind, phrases in BY_KIND.items()
        if any(
            cue in folded for language in phrases.values() for cue in language
        )
    }
    if not found:
        return None

    for kind in PRECEDENCE:
        if kind in found:
            return kind
    return None  # pragma: no cover - PRECEDENCE covers every kind


def responsible_in(text: str) -> str:
    """A name the sentence hands something to, or "".

    Deliberately crude, and bounded by how crude it is allowed to be: it
    takes the one or two capitalised words after a marker phrase and
    nothing else. It does not look up accounts, does not guess from a
    first name, and does not fall back to *"the speaker"* — because a
    wrong name on an action item in a document people act on is worse than
    no name, and a reviewer who sees a blank can fill it in from the
    citation in one tap.
    """
    folded = (text or "").casefold()

    for markers in RESPONSIBLE_MARKERS.values():
        for marker in markers:
            at = folded.find(marker)
            if at < 0:
                continue
            after = text[at + len(marker) :].strip()
            words = [word.strip(",.;:!?") for word in after.split()]
            named = [word for word in words[:2] if word[:1].isupper()]
            if named:
                return " ".join(named)[: minutes.MAX_RESPONSIBLE_NAME]

    return ""
