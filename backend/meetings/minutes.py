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

#: Something the meeting turned its attention to.
#:
#: Release 2 Phase Q, §2 and §3 of the Phase 3 directive — *main
#: discussion topics* and *agenda items, where identifiable*. A **kind of
#: item** rather than a field on the minutes, which is the decision worth
#: knowing: §11 asks that AI-generated content be linked to supporting
#: transcript evidence, and the only way to make that true of a topic is
#: to make a topic the same shape as everything else here — a sentence
#: with a citation. A list of topic strings on the minutes row could not
#: be checked against anything.
TOPIC = "topic"

#: Something said that the reader should not miss.
#:
#: §2's *important points*. The weakest of the five for an extractive
#: provider, because people announce a decision far more reliably than
#: they announce importance — which is why its cue list is the shortest
#: and why `PRECEDENCE` puts it last.
POINT = "point"

KINDS = (DECISION, ACTION, RISK, TOPIC, POINT)

#: The order the kinds are read in, and exported in.
#:
#: Topics first because they are what the meeting was *about*; points next
#: because they are what was said under them; then decisions, because they
#: are what the meeting *was*; actions after, because they are what
#: happens as a result; risks last because they are what nobody has dealt
#: with yet — and a list that opened with them would read as a list of
#: problems rather than a record of a meeting.
#:
#: The last three kept their Phase 2 order deliberately: an existing set
#: of minutes reads exactly as it did, with the two new sections above it.
READING_ORDER = (TOPIC, POINT, DECISION, ACTION, RISK)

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

#: Nobody has looked at this item yet.
#:
#: Release 2 Phase Q. §4 and §5 ask for a **review status** on every
#: extracted item, and it is a different question from `state`: `state`
#: is *what happened to the thing the item describes* — the action was
#: done, the risk was dropped — and this is *whether a person has checked
#: that the item is right at all*.
#:
#: Conflating them was tried and is wrong in a way that matters: an
#: action nobody has verified and an action nobody has started are both
#: `open`, and the whole point of §11 is that a reader can tell AI output
#: that has been checked from AI output that has not.
PENDING = "pending"

#: A person has read it and says it is right.
CONFIRMED = "confirmed"

#: A person has read it and says it is not.
#:
#: Kept rather than deleted, for `DROPPED`'s reason one level up: an item
#: a model invented and a person struck out is evidence about the model,
#: and the count of them is the number that decides whether a provider is
#: fit to use. It is hidden from the minutes, not removed from the row.
REJECTED = "rejected"

REVIEWS = (PENDING, CONFIRMED, REJECTED)

#: What a reviewer has not said anything about.
DEFAULT_REVIEW = PENDING

#: How much an action matters, where anybody has said.
#:
#: §5 asks for a priority *"where supported"*. Three values and a default
#: of `NORMAL`, because the thing being avoided is a model deciding that
#: somebody's task is urgent: **no provider may set this**, and
#: `resolve` drops a priority a draft arrives with. It is the reviewer's
#: field, set when they confirm an action, which is §5's *if an owner or
#: due date is unclear, request user input instead of inventing one*
#: applied to the third column it offers.
LOW = "low"
NORMAL = "normal"
HIGH = "high"

PRIORITIES = (LOW, NORMAL, HIGH)

DEFAULT_PRIORITY = NORMAL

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

#: One item's description.
#:
#: §4 asks a decision for a title *and* a description, so `text` is the
#: title — one line, the sentence the meeting said — and this is the
#: paragraph under it. Longer than `MAX_ITEM_CHARACTERS` because a
#: description is allowed to be a paragraph, and far shorter than a body
#: because it describes **one** item.
#:
#: Empty is the ordinary case: the extractive provider writes none, and a
#: reviewer adds one where the sentence does not speak for itself.
MAX_DETAIL_CHARACTERS = 2_000

#: What an item is filed under.
#:
#: §4's *related topic*. A **label, not a key**: it holds the text of the
#: topic item it belongs under, because a foreign key between two rows of
#: the same table is a cycle waiting to be drawn and because a topic a
#: reviewer renames should not strand every item filed beneath it. Short,
#: because a topic that needs a paragraph is a topic that is two topics.
MAX_TOPIC_CHARACTERS = 120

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

    #: Release 2 Phase Q. §4's description, §4's related topic, §5's
    #: priority and §4/§5's review status.
    #:
    #: All four default to *nobody has said*, and two of them are **the
    #: reviewer's alone**: `resolve` ignores a priority and a review a
    #: provider sends, so a model cannot mark its own homework or decide
    #: that somebody's task is urgent.
    detail: str = ""
    topic: str = ""
    priority: str = DEFAULT_PRIORITY
    review: str = DEFAULT_REVIEW


@dataclass(frozen=True, slots=True)
class Drafted:
    """What one provider made of one transcript."""

    #: §2's *short summary*: a few sentences, for somebody who was not
    #: there and has thirty seconds.
    #:
    #: Separate from `body` rather than derived from it, because a
    #: shortened long summary is not a short summary — it is a long
    #: summary with the end cut off. Both are editable and both are
    #: preserved across a regeneration once a person has touched them.
    summary: str = ""

    #: §2's *detailed summary*, and what Phase 2 called the body.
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
        detail, topic = one.detail, one.topic
    elif isinstance(one, dict):
        kind = one.get("kind")
        text = one.get("text")
        index = one.get("source_index")
        responsible = one.get("responsible_name") or ""
        due = one.get("due_on")
        state = one.get("state") or OPEN
        detail = one.get("detail") or ""
        topic = one.get("topic") or ""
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
        # A description may be a paragraph, so its newlines survive where
        # a title's do not — `_one_line` is for the sentence above it.
        detail=str(detail).strip()[:MAX_DETAIL_CHARACTERS],
        topic=_one_line(topic)[:MAX_TOPIC_CHARACTERS],
        # **Not taken from the draft**, either of them. A provider that
        # sent `priority: high` would be deciding what matters to
        # somebody else, and one that sent `review: confirmed` would be
        # confirming itself. Both are the reviewer's, and arriving at
        # their defaults here is what makes that structural rather than
        # a convention somebody could forget at a call site.
        priority=DEFAULT_PRIORITY,
        review=DEFAULT_REVIEW,
    )


def checked_review(value: object) -> str:
    """One of `REVIEWS`, or a refusal the edge words.

    Release 2 Phase Q, §4 and §5. The reviewer's own field: nothing a
    provider sends reaches it (`resolve` discards it), so this is only
    ever validating a person's tap.
    """
    settled = _one_line(value).lower()
    if settled not in REVIEWS:
        raise MinutesRefused(
            "meetings.minutes.review.unknown",
            "review",
            review=settled or "that",
            options=", ".join(REVIEWS),
        )
    return settled


def checked_priority(value: object) -> str:
    """One of `PRIORITIES`, or a refusal the edge words."""
    settled = _one_line(value).lower()
    if settled not in PRIORITIES:
        raise MinutesRefused(
            "meetings.minutes.priority.unknown",
            "priority",
            priority=settled or "that",
            options=", ".join(PRIORITIES),
        )
    return settled


def detail_of(text: object) -> str:
    """The description under an item's title, as a person wrote it.

    Newlines survive, unlike the title's: a description is allowed to be a
    paragraph, which is the whole reason it is not the title. Only the
    ceiling is enforced, and it is enforced rather than silently cut
    because a person who typed 2,100 characters should be told, where a
    *provider* that sent them is simply trimmed by `resolve`.
    """
    settled = "" if text is None else str(text).strip()
    if len(settled) > MAX_DETAIL_CHARACTERS:
        raise MinutesRefused(
            "meetings.minutes.detail.too_long",
            "detail",
            count=MAX_DETAIL_CHARACTERS,
        )
    return settled


def topic_of(text: object) -> str:
    """What an item is filed under, as a person wrote it.

    One line and short. Cut rather than refused, because a topic is a
    label somebody is retyping rather than a document they are composing —
    and the realistic way to exceed 120 characters here is to paste a
    sentence in, which the cut turns into a usable heading.
    """
    return _one_line(text)[:MAX_TOPIC_CHARACTERS]


#: What a meeting can be filed into the Notepad as.
#:
#: Release 2 Phase Q, §7 of the Phase 3 directive — *allow users to save
#: meeting summaries, meeting minutes, important discussion notes,
#: decisions and relevant transcript excerpts.*
#:
#: Five things in the directive and **three** here, and both reductions are
#: deliberate.
#:
#: *Decisions* and *important discussion notes* are the same operation on
#: this product's data — both are extracted items, and which kinds go in
#: is the caller's choice rather than two endpoints. `ITEMS_NOTE` is that
#: one.
#:
#: *Minutes* is **not** here, because it already exists: approving a set
#: of minutes writes a note and has since Stage 10, which is where
#: `Minutes.note` points. A second path to the same note would be two
#: answers to *where did these minutes go*, and the first one is the one
#: the owner signed.
SUMMARY_NOTE = "summary"
ITEMS_NOTE = "items"
EXCERPT_NOTE = "excerpt"

KEEPS: tuple[str, ...] = (SUMMARY_NOTE, ITEMS_NOTE, EXCERPT_NOTE)


def checked_keep(value: object) -> str:
    """One of `KEEPS`, or a refusal the edge words."""
    settled = _one_line(value).lower()
    if settled not in KEEPS:
        raise MinutesRefused(
            "meetings.note.kind.unknown",
            "keep",
            keep=settled or "that",
            options=", ".join(KEEPS),
        )
    return settled


def survives_a_redraft(item) -> bool:
    """Whether a person has invested something in this item.

    Release 2 Phase Q, and the answer to a direct tension between two
    sections of the Phase 3 directive. §2 asks that a user be able to
    **regenerate** a summary; §11 asks that user edits be **preserved**. A
    regeneration that threw away a reviewer's afternoon would satisfy the
    first and break the second.

    So a redraft keeps every item a person has touched and replaces the
    rest. Three things count as touching one, and all three are facts
    already on the row rather than a new column:

    - **it was edited** (`is_edited`), which the edit endpoint sets;
    - **it was confirmed** — somebody read it and said it was right, which
      is a judgement no redraft should ask for twice;
    - **it was rejected** — somebody read it and said it was wrong, and a
      redraft that brought it back would be the product arguing with them.

    An untouched item is a model's unverified output, and replacing it
    with a newer model's unverified output costs nobody anything.

    [item] is duck-typed deliberately: the rule is about three attributes,
    and this module cannot import the model that has them (decision D67).
    """
    return bool(
        getattr(item, "is_edited", False)
        or getattr(item, "review", PENDING) != PENDING
    )


def ordered(items) -> tuple:
    """Items in reading order: topics, points, decisions, actions, risks.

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


def one_line(text: object) -> str:
    """One line of text, which is what a title and a heading are.

    Public since Release 2 Phase Q, because `draft.ExtractiveDrafter` has
    to produce a heading in the same shape `resolve` will accept — and a
    second copy of *what one line means* is how two of them come to differ
    by a stripped character.
    """
    return _one_line(text)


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
