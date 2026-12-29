"""How good a transcript is, and whether it mattered.

Risk **R16** has been open since Phase 1 of the shared speech engine, and
its wording is precise: *a vendor's language table is a claim about
coverage, not a measurement*. Soniox lists Kiswahili. Nobody here has ever
measured what it does with Kiswahili as it is actually spoken in Dar.

This module is the arithmetic half of closing that. No Django and no
network — decision D67's division, and the same reason `segments.py` has
none: every case below is then a table rather than a paid API call.

## The two numbers, and why one of them is not enough

**Word error rate** is the standard measure: substitutions, deletions and
insertions against a reference, over the reference's length. It is the
right number for comparing engines and the wrong number for deciding
whether this product works, because it treats every word as equally
important and this product does not.

*"Nimetumia elfu ishirini kwa chakula"* heard as *"nimetumia elfu
ishirini kwa chakula leo"* is one insertion — 17% WER — and the expense
that reaches the ledger is **identical**. The same sentence heard as
*"nimetumia elfu sitini kwa chakula"* is one substitution, a better 17%,
and files sixty thousand shillings instead of twenty.

So `agreement` asks the question the product cares about: given the
transcript the engine produced, does the reader reach the same record it
would have reached from a perfect one? A high WER with full agreement is
a transcription worth shipping. A low WER with disagreement on the amount
is the one that loses somebody money.

## What it does not do

It does not decide what counts as good enough. That is a product
judgement about a currency and a ledger, and inventing a threshold here
would hide it in a module nobody reads.
"""

from __future__ import annotations

import re
import unicodedata
from dataclasses import dataclass

#: Everything that is not a letter, a digit or a space.
#:
#: Punctuation is a transcription *style* rather than an error: an engine
#: that writes "elfu ishirini." and one that writes "elfu ishirini" heard
#: the same thing, and counting the full stop as a substitution would
#: rank the politer engine worse. `voice.py` strips the same tail for the
#: same reason, which is why "elfu arobaini." once read as no amount.
_NOISE = re.compile(r"[^\w\s]", flags=re.UNICODE)


def normalised(text: str) -> list[str]:
    """The words of [text], comparably.

    Case folded, punctuation dropped, whitespace collapsed, and Unicode
    normalised — because a provider may return a composed character where
    a reference file holds the decomposed one, and two strings that look
    identical on screen would otherwise count as a substitution.
    """
    folded = unicodedata.normalize("NFKC", text).casefold()
    return _NOISE.sub(" ", folded).split()


@dataclass(frozen=True, slots=True)
class Errors:
    """What it took to turn the reference into the hypothesis."""

    substitutions: int
    deletions: int
    insertions: int
    reference_words: int

    @property
    def total(self) -> int:
        return self.substitutions + self.deletions + self.insertions

    @property
    def rate(self) -> float:
        """Errors per reference word. **Not capped at 1.0.**

        An engine that hallucinates a paragraph over a three-word clip
        scores above 100%, and that is the honest number: capping it would
        make the worst possible output indistinguishable from merely
        getting everything wrong.
        """
        if self.reference_words == 0:
            # Nothing was said. Anything heard is an insertion, and a rate
            # per zero words has no meaning, so this reports the count
            # through `total` and leaves the rate at zero rather than
            # dividing.
            return 0.0
        return self.total / self.reference_words


def word_errors(reference: str, hypothesis: str) -> Errors:
    """Levenshtein over words, with the three edits counted separately.

    Separately because they mean different things to a reader: a deletion
    is a word the engine missed, an insertion is one it invented, and a
    substitution is one it misheard. Only the third can change an amount
    into another amount, which is why `agreement` exists beside this.

    Two rows rather than a full matrix — the whole table is never needed,
    and a ninety-minute meeting is tens of thousands of words.
    """
    want = normalised(reference)
    got = normalised(hypothesis)

    # Each cell carries the counts that produced it, so the three kinds
    # can be reported rather than just their sum.
    row: list[tuple[int, int, int]] = [(0, 0, i) for i in range(len(got) + 1)]

    for r, want_word in enumerate(want, start=1):
        # Deleting every word of the reference seen so far.
        nxt: list[tuple[int, int, int]] = [(0, r, 0)]
        for c, got_word in enumerate(got, start=1):
            if want_word == got_word:
                nxt.append(row[c - 1])
                continue
            sub = row[c - 1]
            dele = row[c]
            ins = nxt[c - 1]
            best = min(
                (sub[0] + 1, sub[1], sub[2]),
                (dele[0], dele[1] + 1, dele[2]),
                (ins[0], ins[1], ins[2] + 1),
                key=lambda counts: counts[0] + counts[1] + counts[2],
            )
            nxt.append(best)
        row = nxt

    substitutions, deletions, insertions = row[-1]
    return Errors(substitutions, deletions, insertions, len(want))


#: The fields a spoken record is made of, in the order they matter.
#:
#: Amount first and deliberately: a wrong category is a tap to fix on the
#: review screen the user is already looking at, and a wrong amount is a
#: figure in somebody's ledger.
COMPARED = ("kind", "amount", "category", "date")


@dataclass(frozen=True, slots=True)
class Agreement:
    """Whether the reading survived the transcription."""

    #: Field name -> (from the reference, from the hypothesis).
    differences: dict[str, tuple[object, object]]

    @property
    def agrees(self) -> bool:
        return not self.differences

    @property
    def amount_agrees(self) -> bool:
        """The one that costs money when it is wrong."""
        return "amount" not in self.differences


def agreement(reference_reading, hypothesis_reading) -> Agreement:
    """Compare two readings field by field.

    Takes the readings rather than the sentences, so the caller decides
    which reader to measure — the transaction one, a budget, a goal — and
    this stays ignorant of all three.
    """
    differences: dict[str, tuple[object, object]] = {}
    for field in COMPARED:
        want = getattr(reference_reading, field, None)
        got = getattr(hypothesis_reading, field, None)
        if want != got:
            differences[field] = (want, got)
    return Agreement(differences)


@dataclass(frozen=True, slots=True)
class Clip:
    """One measured clip."""

    name: str
    reference: str
    hypothesis: str
    errors: Errors
    agreement: Agreement | None


def summarise(clips: list[Clip]) -> dict:
    """The figures for a run, with no threshold applied.

    **Aggregate WER is computed over the pooled counts**, not as a mean of
    per-clip rates. Averaging rates weights a three-word clip the same as
    a ninety-second one, which flatters an engine that is good at short
    sentences — and short sentences are exactly what voice input is made
    of, so the flattery would be invisible.
    """
    errors = sum(c.errors.total for c in clips)
    words = sum(c.errors.reference_words for c in clips)
    judged = [c for c in clips if c.agreement is not None]

    return {
        "clips": len(clips),
        "reference_words": words,
        "errors": errors,
        "word_error_rate": (errors / words) if words else 0.0,
        "substitutions": sum(c.errors.substitutions for c in clips),
        "deletions": sum(c.errors.deletions for c in clips),
        "insertions": sum(c.errors.insertions for c in clips),
        "perfect": sum(1 for c in clips if c.errors.total == 0),
        "readings_compared": len(judged),
        "readings_agreeing": sum(1 for c in judged if c.agreement.agrees),
        "amounts_agreeing": sum(1 for c in judged if c.agreement.amount_agrees),
    }
