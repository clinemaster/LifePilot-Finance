"""Which face of a document a scan is.

Release 2 Phase R. A national ID has a front and a back, and a wallet that
cannot tell them apart is a wallet that shows somebody the wrong one — or,
worse, lets them believe a document is complete when only one face of it
was ever photographed.

Framework-free, decision D67, like `kinds.py` beside it: the rule about
what a side *is* is testable without a database, and the app keeps its own
copy so a build with no server still has a picker in the reader's
language.

## Three values, and the third is the important one

`front` and `back` are obvious. **`UNSTATED` is the empty string**, and it
means *nobody said* — which is the truth about every scan uploaded before
this phase and about every scan of something that has no sides.

That is the same device `payments.UNSTATED` uses on a transaction, for the
same reason: it makes the column additive in **meaning** as well as in
schema. A migration that defaulted old scans to `front` would be asserting
something nobody recorded, and the first person to notice would be
somebody looking at the back of their ID labelled as the front.

## Not every document has two sides

A birth certificate is one page; a contract is forty. Asking *"front or
back?"* about either is a question with no right answer, so `TWO_SIDED`
names the kinds where a client should ask and the rest are left alone.

**It is advice to a client, not a constraint on the data.** Nothing here
refuses a `back` on a certificate: the list is this product's guess about
which documents people photograph twice, and a guess that hardened into a
refusal would be a guess somebody has to work around. What it drives is
whether a capture screen offers the choice, and whether a detail screen
says *the back has not been added yet*.

## Why a scan and not the document

A document holds many scans — four photographs of a certificate in one
gesture is a case the upload queue already handles — so the side belongs
to the scan that *is* that face. A pair of columns on the document
(`front_file_id`, `back_file_id`) was the alternative and is worse: it
cannot express a third photograph, and it puts two foreign keys where a
label does.
"""

from __future__ import annotations

#: The face of a card that carries the photograph and the number.
FRONT = "front"

#: The other one.
BACK = "back"

#: Nobody said, and that is a real answer rather than a missing one.
#:
#: The empty string, so a column of them reads as absent rather than as a
#: value somebody chose — `payments.UNSTATED`'s device, for its reason.
UNSTATED = ""

#: Every side a scan may claim, in the order a picker should show them.
ALL: tuple[str, ...] = (FRONT, BACK)

#: Every value the column accepts, which is one more than a picker offers.
VALUES: tuple[str, ...] = (UNSTATED, FRONT, BACK)

#: What a scan is when a client says nothing.
DEFAULT = UNSTATED

#: The kinds of document worth asking about, by `kinds` id.
#:
#: Advice to a client and never a constraint — see the module docstring.
#: Cards and licences: the things that are one piece of plastic with
#: information on both faces. A certificate is not here, and neither is a
#: **passport** — it is a booklet, and the page anybody photographs is the
#: data page, so *front or back* is a question with no right answer about
#: it.
#:
#: The first draft of this list named eight kinds and **five of them do
#: not exist** — `national_id`, `voter_id`, `student_id` and two more,
#: guessed from what a wallet usually holds rather than read from
#: `kinds.ALL`. `tests/test_wallet.py` now fails on an id this names that
#: is not a real kind, because a list of guesses that nobody checks is a
#: list that silently does nothing: a kind that does not exist can never
#: match, so the capture screen would simply never offer the choice and
#: nothing would say why.
TWO_SIDED: frozenset[str] = frozenset(
    {
        # One piece of plastic with information on both faces.
        "nida",
        "nssf",
        "driving_licence",
        "staff_id",
        "insurance",
    }
)


def is_valid(value: object) -> bool:
    """Whether [value] is a side this product knows.

    The empty string is valid, which is the whole point of `UNSTATED`: a
    client that omits the field and a client that sends `""` are saying
    the same thing, and refusing one of them would be refusing a sentence
    this module has a word for.
    """
    return isinstance(value, str) and value.strip().lower() in VALUES


def normalised(value: object) -> str:
    """[value] as a side, or `UNSTATED` where it is not one.

    Forgiving rather than refusing, and that is a deliberate difference
    from `kinds.normalised`'s neighbourhood: a wrong *kind* mis-files a
    document and a wrong *side* mislabels a photograph, so the cost of
    guessing wrong here is lower than the cost of refusing an upload that
    is otherwise fine. The edge still refuses an unknown side explicitly —
    see `api/documents.py` — so a client learns; this is what the rest of
    the code reads.
    """
    if not isinstance(value, str):
        return UNSTATED
    settled = value.strip().lower()
    return settled if settled in VALUES else UNSTATED


def asks_for_sides(kind: object) -> bool:
    """Whether a client should ask which side this kind's scan is."""
    return isinstance(kind, str) and kind.strip().lower() in TWO_SIDED


def missing_from(sides) -> tuple[str, ...]:
    """Which of `ALL` is not present in [sides].

    What a detail screen uses to say *the back has not been added yet* —
    the sentence this whole module exists to make possible, and the reason
    a side is worth storing rather than inferring from upload order.

    Order follows `ALL`, so a document with neither face reads *front,
    back* rather than in whatever order a set iterated.
    """
    held = {normalised(one) for one in sides}
    return tuple(one for one in ALL if one not in held)
