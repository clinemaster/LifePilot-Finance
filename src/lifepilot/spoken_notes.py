"""A note, or a reminder, read out of what somebody said.

Phase 3, §4 and §5. Separate from `voice.py` because a note is not money:
that module is 2,500 lines of amounts, currencies, categories and the
arithmetic of *"elfu arobaini na tano"*, and none of it applies to
*"remember that I discussed the project with my manager"*.

## The body is the whole sentence, and the title is a shortening of it

§4 asks for *note title and content extraction*, and the safe reading of
that is the one that **loses nothing**: the body is what was said, word for
word, and the title is the same sentence with the lead-in removed. The
alternative — splitting a sentence into a title and a different body —
throws away whichever half the reader guessed wrong.

So *"Create a note about the new business idea"* becomes:

    title  The new business idea
    body   Create a note about the new business idea

which looks redundant on the page and is the honest shape: the user edits
either on the confirmation screen, and nothing they said has been deleted
to make room for a guess.

## There is no Tasks module, so a reminder is a note with a time

The owner's decision for this phase. §5 asks for a task title, a
description, a due date, a reminder time and a priority; what this product
has is `Note.remind_at`, which carries the first four and not the fifth. A
priority field is therefore **absent rather than invented** — a number
stored nowhere is worse than a number nobody was asked for — and the
delivery report says so.

## What is unclear is carried, never resolved

`when.read` reports an ambiguous hour and an assumed week, and this passes
both through untouched. §5's *if a date or time is ambiguous, ask the user
to clarify* is the confirmation screen's job; a reader that resolved it
would have removed the thing the screen needs to ask about.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from datetime import date as Date
from datetime import time as Time

from . import intent, voice, when

#: How long a title may be before it is cut.
#:
#: Eighty characters. `notes.limits.MAX_TITLE` is the server's own ceiling
#: and this is deliberately shorter: a title is a line in a list, and one
#: that fills the whole row is a sentence pretending to be a label. What is
#: cut is never lost — the body still holds every word.
MAX_TITLE = 80


@dataclass(frozen=True, slots=True)
class SpokenNote:
    """What a sentence seems to ask to be written down.

    [intent] is `NOTE` or `REMINDER` and the difference is the only thing a
    caller must act on: both become a note, and only the second has a time
    on it.
    """

    intent: str
    title: str
    body: str

    #: When to be reminded, where a reminder was asked for at all.
    remind_on: Date | None = None
    remind_at: Time | None = None

    #: What `when.read` could not settle, for the screen to ask about.
    unclear: tuple[str, ...] = ()

    #: Which language it was read as.
    language: str = ""

    #: Fields the reader is unsure of, in `voice.VoiceField`'s vocabulary,
    #: so one review screen can mark them the same way for every record.
    uncertain: frozenset[str] = field(default_factory=frozenset)

    @property
    def has_reminder(self) -> bool:
        return self.remind_on is not None or self.remind_at is not None


#: What a sentence opens with when it is asking for a note or a reminder.
#:
#: Removed from the **title** and kept in the body. Phrases rather than
#: words, longest first, because *"remind me to"* and *"remind me"* are both
#: real and taking the shorter one first would leave a stray *"to"*.
_LEAD_INS = (
    # English — reminders
    "please remind me to",
    "remind me to",
    "remind me",
    "can you remind me to",
    "create a task to",
    "create a task",
    "add a task to",
    "set a reminder to",
    "set a reminder",
    # English — notes
    "create a note about",
    "create a note",
    "make a note about",
    "make a note",
    "add a note about",
    "add a note",
    "take a note about",
    "note that",
    "remember that",
    "remember to",
    "remember",
    "write down that",
    "write down",
    "jot down",
    # Kiswahili — reminders
    "tafadhali nikumbushe",
    "nikumbushe kuhusu",
    "nikumbushe",
    "nikumbushie",
    "ukumbushe",
    "weka kikumbusho cha",
    "weka kikumbusho",
    # Kiswahili — notes
    "niandikie dokezo kuhusu",
    "niandikie dokezo",
    "niandikie",
    "andika dokezo kuhusu",
    "andika dokezo",
    "andika kwamba",
    "andika",
    "kumbuka kwamba",
    "kumbuka",
)

#: Words that introduce the moment, and everything from one of them to the
#: end of the sentence comes off the title.
#:
#: *"Submit the report **on Monday**"* titles better as *"Submit the
#: report"*. The phrase stays in the body, so the date is still readable in
#: the user's own words beside the field the reader filled in.
_WHEN_OPENS = (
    "on monday",
    "on tuesday",
    "on wednesday",
    "on thursday",
    "on friday",
    "on saturday",
    "on sunday",
    "tomorrow at",
    "tomorrow",
    "today at",
    "today",
    "next week",
    "next month",
    "this evening",
    "tonight",
    "at ",
    "by ",
    "kesho saa",
    "kesho",
    "leo saa",
    "leo",
    "siku ya",
    "wiki ijayo",
    "mwezi ujao",
    "saa ",
    "ifikapo ",
)


def read(
    transcription: str,
    *,
    language: str | None = None,
    today: Date,
) -> SpokenNote:
    """Read one sentence as a note or a reminder.

    Never raises for a sentence it cannot shorten: a title it could not
    improve on is the sentence itself, which is a usable title and an
    honest one.

    [today] is an argument, like every date in this engine, so the answer
    does not depend on the day the caller happens to run.
    """
    text = (transcription or "").strip()
    words = voice._tokenise(text)
    spoken = voice._language_of(words) if hasattr(voice, "_language_of") else ""

    kind = intent.read(words)
    if kind not in (intent.NOTE, intent.REMINDER):
        # Read as a note anyway, because the caller asked for one: the
        # intent reader is what routes a sentence here, and a screen that
        # arrived with an explicit choice has already overruled it.
        kind = intent.NOTE

    moment = when.read(words, today=today) if kind == intent.REMINDER else when.When()

    title = _title_of(text)
    uncertain: set[str] = set()
    if not title:
        uncertain.add("title")
    if kind == intent.REMINDER and moment.is_empty:
        uncertain.add("date")

    return SpokenNote(
        intent=kind,
        title=title or text[:MAX_TITLE],
        # Word for word. Nothing a user said is dropped to make a title.
        body=text,
        remind_on=moment.date,
        remind_at=moment.time,
        unclear=moment.unclear,
        language=language or spoken,
        uncertain=frozenset(uncertain),
    )


def _title_of(text: str) -> str:
    """The sentence with its lead-in and its date phrase removed."""
    kept = text.strip().rstrip(".!?").strip()
    lowered = kept.lower()

    for phrase in sorted(_LEAD_INS, key=len, reverse=True):
        if lowered.startswith(phrase):
            kept = kept[len(phrase) :].strip()
            lowered = kept.lower()
            break

    # Everything from the first word that introduces a moment. Searched
    # rather than matched at the end, because *"on Monday morning"* and
    # *"kesho saa nne asubuhi"* both carry words after the marker.
    cut = len(kept)
    for marker in _WHEN_OPENS:
        at = lowered.find(marker)
        # Never at the very start: *"Tomorrow is the deadline"* is a note
        # whose whole subject is the day, and cutting there leaves nothing.
        if at > 0:
            cut = min(cut, at)
    kept = kept[:cut].strip().rstrip(",").strip()

    if not kept:
        return ""

    # A capital, because a title is a label rather than a continuation of
    # the sentence it came out of. Only the first letter: the rest is the
    # user's own words, and *"Call John"* must not become *"Call john"* or
    # *"CALL JOHN"*.
    kept = kept[0].upper() + kept[1:]

    return kept[:MAX_TITLE].strip()
