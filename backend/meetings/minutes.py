"""What minutes are, and the one rule that makes them checkable.

Phase 2 Stage 10. No Django — decision D67's division — so everything
below is a function of its arguments and testable as a table.

## The rule the whole stage turns on

The assistant seam has had one since Phase 1: *a provider may word figures
it was given and may not introduce one.* Minutes are the same sentence
about a different kind of claim:

> **A provider may summarise segments it was given, and every extracted
> item points at one.**

So an item is not a sentence a model produced. It is a sentence **plus the
segment it came from**, and `resolve` drops anything that cannot produce
the second half. Not flags it, not stores it with a warning — drops it,
before it reaches a table.

That is the difference between an AI-drafted action item and an
unverifiable claim. A reviewer taps *"Juma to send the quotation by
Friday"* and hears the sentence that produced it; if the model invented
the deadline, the reviewer finds that out in one tap. An item with no
citation offers nowhere to go and nothing to check, which makes it worse
than no item at all — it looks like a finding.

## Which is why nothing may add an item by hand

`PATCH /minutes/{id}/` edits items: their text, who is responsible,
when it is due, whether it is done. It cannot **create** one.

A hand-added item would be the one row in the minutes with nothing behind
it, and a reader cannot tell by looking which rows are evidenced. Somebody
who wants to add something writes it in the body, which is markdown and
freely editable and obviously a person's own words. The items are the
evidenced part, and that is a property rather than a convention.

## Three kinds, and why `risk` is one of them

A **decision** is what the meeting settled. An **action** is what somebody
is to do. A **risk** is what was raised and not settled — and it is here
because a meeting whose minutes record four decisions and no unresolved
concerns is a meeting nobody will revisit. The thing left hanging is
usually the thing worth finding later.

## What is not decided here

Whether a particular sentence *is* a decision is the provider's judgement
(`draft.py`), and how it reads is its wording. This module holds the
structure: the kinds, the states, the ceilings, the citation requirement
and what approval means.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import date as Date

#: What the meeting settled.
DECISION = "decision"

#: What somebody is to do.
ACTION = "action"

#: What was raised and left unresolved.
RISK = "risk"

KINDS = (DECISION, ACTION, RISK)

#: The order the kinds are read in, and exported in.
#:
#: Decisions first because they are what the meeting *was*; actions next
#: because they are what happens as a result; risks last because they are
#: what nobody has dealt with yet — and a list that opened with them would
#: read as a list of problems rather than a record of a meeting.
READING_ORDER = (DECISION, ACTION, RISK)

#: Nobody has dealt with it.
OPEN = "open"

#: Done.
DONE = "done"

#: Deliberately not going to happen.
#:
#: Distinct from deleting the item, and that is the point: an action
#: somebody decided not to do is part of the record of the meeting, and an
#: item that vanished would leave the minutes saying the thing was never
#: raised.
DROPPED = "dropped"

STATES = (OPEN, DONE, DROPPED)

#: A draft nobody has signed off.
DRAFT = "draft"

#: Reviewed and signed off, and copied into the Notepad.
APPROVED = "approved"

MINUTES_STATES = (DRAFT, APPROVED)

#: How long the body of one set of minutes may be.
#:
#: The same 50,000 as a note's body (`notes.limits.MAX_BODY_CHARACTERS`),
#: deliberately: approval copies this text into a note, and a ceiling here
#: that was higher than the one there would produce minutes that cannot be
#: approved — a refusal at the last step of a flow, which is the worst
#: place to put one.
MAX_BODY_CHARACTERS = 50_000

#: Items in one set of minutes.
#:
#: Forty is more than any real meeting produces and few enough that a
#: reviewer can actually read them. A model that emits two hundred has
#: summarised nothing: it has relabelled the transcript, and a review
#: screen with two hundred checkboxes is a review nobody does.
MAX_ITEMS = 40

#: One item's text.
#:
#: An item is one sentence. Three hundred characters is a long one; past
#: that a model is pasting a paragraph in, and the citation it carries
#: stops being evidence *for* anything in particular.
MAX_ITEM_CHARACTERS = 300

#: A name as spoken in the meeting.
#:
#: **Not an account**, and nothing in this product tries to resolve one.
#: *"Juma"* in a meeting is a name somebody said; turning it into a user id
#: would be the server deciding which Juma, and being wrong about that in
#: a document people act on is worse than leaving it as written.
MAX_RESPONSIBLE_NAME = 80


class MinutesRefused(Exception):
    """An edit or an approval that cannot happen, with a code the edge words."""

    def __init__(self, code: str, field_name: str = "text", /, **params: object) -> None:
        self.code = code
        self.field = field_name
        self.params = params
        super().__init__(code)


@dataclass(frozen=True, slots=True)
class Item:
    """One decision, action or risk, with the segment it came from.

    [source_index] is a **segment index** and never a database id, because
    a provider is handed segments and knows them by their position. The
    view turns it into a row.

    It is not optional. An item without one does not reach this class —
    `resolve` drops it.
    """

    kind: str
    text: str
    source_index: int
    responsible_name: str = ""
    due_on: Date | None = None
    state: str = OPEN


@dataclass(frozen=True, slots=True)
class Drafted:
    """What one provider made of one transcript."""

    body: str = ""
    items: tuple[Item, ...] = ()
    #: Reported on the row so a reviewer can tell which engine drafted it.
    #: Never a key or a URL.
    provider: str = ""
    #: Which model, where a provider has more than one. Shown for the same
    #: reason, and blank for one that does not.
    model: str = ""
    language: str = ""

    #: How many items were thrown away for failing to cite a real segment.
    #:
    #: Kept rather than silently discarded, because *how often a model
    #: invents a citation* is the number that decides whether a provider
    #: is fit to use — and a count that nobody records is a question
    #: nobody can answer. Logged, and nothing else: it is not shown to the
    #: user, who has no action to take about it.
    uncited: int = 0

    @property
    def is_empty(self) -> bool:
        return not self.items and not self.body.strip()


def resolve(raw, *, segment_count: int) -> tuple[tuple[Item, ...], int]:
    """A provider's items, keeping only the ones that cite a real segment.

    Returns the items that survived and **how many did not**.

    [raw] is an iterable of dict-shaped things, because a provider's output
    is whatever it is. [segment_count] is how many segments the provider
    was handed, so a citation is checkable without this module having to
    hold the segments themselves.

    ## Why dropping rather than flagging

    A flagged item still appears in the minutes. A reader scanning a list
    does not read flags; they read items. The only version of *"every
    extracted item cites a segment"* that a reader can rely on is the one
    where an item that does not, is not there.

    Four reasons an item is dropped, and each one is a model misbehaving
    rather than a client sending something wrong:

    1. **No citation at all.**
    2. **A citation outside the transcript** — index 400 of a 12-segment
       meeting, which is a model counting rather than reading.
    3. **An unknown kind.** A provider inventing a fourth category is a
       provider whose output nothing in the product knows how to draw.
    4. **No text.** An empty item is a citation with no claim attached.
    """
    kept: list[Item] = []
    uncited = 0

    for one in raw:
        settled = _one(one, segment_count=segment_count)
        if settled is None:
            uncited += 1
            continue
        if len(kept) >= MAX_ITEMS:
            # Past the ceiling the rest are dropped, and counted as
            # uncited would be a lie — so they are counted as nothing and
            # the ceiling is what the reader is told about.
            break
        kept.append(settled)

    return tuple(kept), uncited


def _one(one, *, segment_count: int) -> Item | None:
    """One item, or None for one that cannot be trusted."""
    if isinstance(one, Item):
        kind, text, index = one.kind, one.text, one.source_index
        responsible, due, state = one.responsible_name, one.due_on, one.state
    elif isinstance(one, dict):
        kind = one.get("kind")
        text = one.get("text")
        index = one.get("source_index")
        responsible = one.get("responsible_name") or ""
        due = one.get("due_on")
        state = one.get("state") or OPEN
    else:
        return None

    if kind not in KINDS:
        return None

    settled = _one_line(text)[:MAX_ITEM_CHARACTERS]
    if not settled:
        return None

    cited = _index(index)
    if cited is None or not 0 <= cited < segment_count:
        return None

    return Item(
        kind=kind,
        text=settled,
        source_index=cited,
        responsible_name=_one_line(responsible)[:MAX_RESPONSIBLE_NAME],
        due_on=due if isinstance(due, Date) else None,
        state=state if state in STATES else OPEN,
    )


def ordered(items) -> tuple:
    """Items in reading order: decisions, then actions, then risks.

    Stable within a kind, so the order a provider found them in survives —
    which for a transcript is the order they were said in, and a set of
    minutes that reordered what was said would be harder to follow than
    the recording.
    """
    return tuple(
        sorted(items, key=lambda one: (READING_ORDER.index(one.kind),))
    )


def body_of(text: object) -> str:
    """The body, as a person has written or corrected it.

    Markdown, kept exactly — including its whitespace, for the reason
    `notes` keeps a body exactly: the layout is part of what somebody
    wrote, and a server that normalised it would be editing the document.

    Only two things are refused, and both would break approval rather than
    merely look wrong.
    """
    settled = "" if text is None else str(text)
    if len(settled) > MAX_BODY_CHARACTERS:
        raise MinutesRefused(
            "meetings.minutes.too_long", "body", count=MAX_BODY_CHARACTERS
        )
    return settled


def edited_item_text(text: object) -> str:
    """One item's text, as a person has corrected it."""
    settled = _one_line(text)
    if not settled:
        raise MinutesRefused("meetings.minutes.item.empty")
    if len(settled) > MAX_ITEM_CHARACTERS:
        raise MinutesRefused(
            "meetings.minutes.item.too_long", count=MAX_ITEM_CHARACTERS
        )
    return settled


def checked_state(state: object) -> str:
    """One of the three, or refuse."""
    settled = _one_line(state).lower()
    if settled not in STATES:
        raise MinutesRefused(
            "meetings.minutes.item.state.unknown",
            "state",
            state=settled or "that",
            options=", ".join(STATES),
        )
    return settled


def checked_kind(kind: object) -> str:
    """One of the three, or refuse."""
    settled = _one_line(kind).lower()
    if settled not in KINDS:
        raise MinutesRefused(
            "meetings.minutes.item.kind.unknown",
            "kind",
            kind=settled or "that",
            options=", ".join(KINDS),
        )
    return settled


def may_be_approved(state: object) -> None:
    """Refuse an approval of something already approved.

    Approving twice is not a second approval — it is the same approval,
    and the note it produced already exists. A client retrying a request
    whose answer it never received must get the note it made rather than a
    second copy of it, which is why this is a **refusal the view turns
    into the existing answer** rather than an error the user sees.
    """
    if state == APPROVED:
        raise MinutesRefused("meetings.minutes.already_approved", "state")


def _one_line(text: object) -> str:
    """[text] stripped, with every run of whitespace collapsed to one space."""
    if text is None:
        return ""
    return " ".join(str(text).split())


def _index(value: object) -> int | None:
    """A segment index, or None for anything that is not one.

    `bool` is excluded explicitly: `True` is an integer in Python and
    would read as a citation of segment 1, which is the kind of accident
    that puts a confident wrong citation in front of a reader.
    """
    if isinstance(value, bool):
        return None
    try:
        return int(value)
    except (TypeError, ValueError):
        return None
