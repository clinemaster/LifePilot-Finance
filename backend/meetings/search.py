"""Finding a meeting by what was said in it.

Release 2 Phase Q, §10 of the Phase 3 directive: search across meeting
titles, transcript content, speaker names, topics, decisions and action
items.

Framework-free, decision D67, and here that division is doing real work:
this module decides **what the words are and what counts as a match**, and
`api/recordings.py` decides which rows to read. Those are separable
because of the thing that makes this search unusual, which is the next
section.

## Why none of this can be a `WHERE` clause

Everything §10 asks to search except the title is **encrypted at rest**:
transcript segments since Stage 15, extracted items since the same stage,
speaker aliases since Phase M, and the two summaries and the topic labels
since Phase Q. A database cannot match what it cannot read.

That is the exact inverse of `notes/search.py`'s situation. A note's body
is in the clear precisely so search can work (decision D128), and its
matching is therefore left to the ORM — which is why that module's
docstring talks about `tsvector` and this one does not. Here the words
have to be decrypted first, which means:

- **the matching happens in Python**, over text this server has just
  decrypted, and
- **the cost is one decrypt per candidate field**, which is why the caller
  bounds how much it reads rather than this module hiding it.

`notes/search.py`'s three reasons against stemming and ranking all still
apply, and a fourth is added: there is no index to build over ciphertext,
so the question of whether to build one does not arise.

## Every term must appear, somewhere

The same rule as the notepad, for the same reason: *a second search word
narrows*. A person typing a second word is telling you the first gave too
much back, and OR-ing would hand them more.

**Somewhere, not everywhere.** A term may match in the title, another in a
decision, a third in what a speaker said — and the meeting matches. Each
term is asked of the whole meeting rather than of one field, because a
person searching *"Asha budget"* means *the meeting where Asha talked
about the budget* and does not know or care which field each word is in.

## What a match tells the caller

`Where` names which parts matched, so a result can say *"found in the
transcript and in a decision"* rather than making somebody open the
meeting to find out why it came back. That is the same instinct as the
transcript search keeping a hit's `index`: a search result that cannot be
checked is a search result somebody has to take on trust.
"""

from __future__ import annotations

from dataclasses import dataclass, field

#: Where a term was found. The names a client shows.
TITLE = "title"
TRANSCRIPT = "transcript"
SPEAKERS = "speakers"
SUMMARY = "summary"
TOPICS = "topics"
DECISIONS = "decisions"
ACTIONS = "actions"

#: Every part of a meeting this searches, in the order a result lists them.
#:
#: Title first because it is what somebody named the meeting; the
#: transcript next because it is the meeting itself; then the things
#: derived from it. A client showing *"found in: title, decisions"* reads
#: top-down the same way the meeting does.
PARTS: tuple[str, ...] = (
    TITLE,
    TRANSCRIPT,
    SPEAKERS,
    SUMMARY,
    TOPICS,
    DECISIONS,
    ACTIONS,
)

#: How many terms one query may carry.
#:
#: Each term is matched against every decrypted field of every candidate
#: meeting, so the work is terms × fields. Eight is more than anybody
#: types and few enough that a pasted paragraph cannot turn a search box
#: into a denial of service against the account's own server.
MAX_TERMS = 8

#: The shortest term worth matching.
#:
#: One character matches almost everything and tells somebody nothing. Two
#: rather than three because Kiswahili has short words that carry meaning
#: — *ni*, *ya* — and because a person searching for an initial is doing
#: something reasonable.
MIN_TERM = 2


def terms(query: object) -> list[str]:
    """What somebody typed, as terms to match.

    Folded to lower case here rather than at each comparison: the fields
    being searched are decrypted once and compared many times, so folding
    the needle once and the haystack once is the shape that does not
    repeat work per field.
    """
    words = str(query or "").split()
    settled: list[str] = []
    for word in words:
        folded = word.strip().casefold()
        if len(folded) < MIN_TERM:
            continue
        if folded in settled:
            continue
        settled.append(folded)
        if len(settled) >= MAX_TERMS:
            break
    return settled


@dataclass
class Found:
    """Which parts of one meeting matched, and the first thing that did.

    [excerpt] is the first matching line, so a result can show *why* it
    came back. One line and not all of them: a search result that quoted
    every match would be the transcript again, and the meeting is one tap
    away.
    """

    parts: set[str] = field(default_factory=set)
    excerpt: str = ""

    #: Which term matched, per part, so `is_match` can ask whether every
    #: term matched *something* rather than whether every part did.
    matched: set[str] = field(default_factory=set)

    def note(self, part: str, term: str, text: str) -> None:
        """Record that [term] was found in [part], within [text]."""
        self.parts.add(part)
        self.matched.add(term)
        if not self.excerpt:
            self.excerpt = _line_around(text, term)

    def is_match(self, wanted: list[str]) -> bool:
        """Whether every term was found somewhere in this meeting."""
        return bool(wanted) and all(term in self.matched for term in wanted)

    def where(self) -> list[str]:
        """The parts that matched, in `PARTS` order."""
        return [one for one in PARTS if one in self.parts]


def look(text: object, wanted: list[str]) -> list[str]:
    """Which of [wanted] appear in [text]. Case-folded, substring.

    Substring rather than whole-word, deliberately and for the notepad's
    reason: Kiswahili builds words with prefixes, so *mkutano* inside
    *mikutano* is a match a reader expects and a word-boundary rule would
    refuse.
    """
    if not text:
        return []
    folded = str(text).casefold()
    return [term for term in wanted if term in folded]


def _line_around(text: object, term: str) -> str:
    """The one line of [text] holding [term].

    A line rather than a character window, because the texts being
    searched here are sentences — a segment, an item, a title — and
    half a sentence read out of context is how a search result comes to
    say something the meeting did not.
    """
    settled = str(text or "")
    for line in settled.splitlines():
        if term in line.casefold():
            return line.strip()
    return " ".join(settled.split())
