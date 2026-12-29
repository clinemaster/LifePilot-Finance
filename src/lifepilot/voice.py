"""Reading a spoken sentence and saying what it seems to describe.

## What this is, and what it is not

This reads English and Kiswahili sentences about money and reports what
it understood — the side of the ledger, the amount, the category, the
day — marking anything it could not place rather than guessing at it.

It is a rule reader, not a model: a few hundred words, the number
systems of two languages, and the things people in the launch market
actually spend on. No network, no vendor, no per-request cost, and the
transcription never leaves this server.

## Nothing here saves anything

Every field this produces is a suggestion. The user sees it, corrects
it, and confirms it, and only then does `services.create_transaction`
make a record. A voice feature that files money on its own is one people
stop trusting the first time it mishears — and this will mishear.

## Why the engine is here rather than in the app

Architecture Rule 1: turning "elfu arobaini na tano" into 45,000 is
arithmetic on an amount, and arithmetic on amounts happens in Python.
The app sends text and renders what comes back.

## Numbers in two word orders

English puts the multiplier before the scale — *ten thousand* — and
Kiswahili puts it after — *elfu kumi*. Both are handled by the same pass:
a scale seen with nothing in front of it is held as *pending* until its
multiplier arrives, and a scale seen with a number in front of it is
applied immediately.

The hard case is `na`, which joins both the parts of one number
(*elfu kumi na tano*, fifteen thousand) and two separate groups
(*laki mbili na elfu kumi*, two hundred and ten thousand). One token of
lookahead tells them apart: a scale word after `na` starts a new group,
anything else continues the number being spoken.
"""

from __future__ import annotations

import calendar
import re
from dataclasses import dataclass
from datetime import date as Date
from datetime import timedelta

from . import budgets
from . import categories as catalogue
from . import currencies
from . import recurrence
from . import refusals
from . import savings

ENGLISH = "en"
SWAHILI = "sw"
LANGUAGES = (ENGLISH, SWAHILI)

#: Fields a client may be told to ask about.
TYPE = "type"
AMOUNT = "amount"
CATEGORY = "category"
DATE = "date"
CURRENCY = "currency"
DESCRIPTION = "description"

#: A savings goal's own three. A budget reuses [AMOUNT] and [CATEGORY]
#: because those are the fields its form posts; a goal's target gets a
#: name of its own because `target_minor` is what the goals endpoint
#: takes, and a review screen marks the field it is about to send.
NAME = "name"
TARGET = "target"
DEADLINE = "deadline"

#: Who money went to or came from, and how it moved. Release 2 Phase G.
#:
#: Neither is ever *uncertain*. A payment method is a closed vocabulary --
#: recognised or not said -- and a merchant nobody mentioned is a
#: transaction with no merchant rather than a question. [MERCHANT] is
#: reported as **placed** when one was found, for decision D402's reason:
#: a noun phrase lifted out of free speech is put somewhere, and only
#: because nothing else fitted.
MERCHANT = "merchant"
METHOD = "payment_method"

#: What was said, kept verbatim. Not a reading at all -- which is exactly
#: why it answers the directive's *additional notes*: a rule reader cannot
#: honestly summarise, and the one thing it can put in a note that is
#: certainly not invented is the sentence itself.
NOTES = "notes"

#: A budget's month. Never uncertain from the rule reader, which can only
#: produce a key it built itself — it exists because a *provider* can
#: invent one, and `extraction.validate_budget` must have somewhere to
#: say so rather than dropping it in silence.
MONTH = "month"

HIGH = "high"
MEDIUM = "medium"
LOW = "low"

#: Long enough for any sentence about one transaction, one budget or one
#: goal, and short enough that a runaway client cannot post a book.
#: Enforced at the edge as well.
MAX_TRANSCRIPTION = 500


class InvalidTranscription(refusals.Refused):
    """Text that cannot be read at all, with the field that caused it."""


@dataclass(frozen=True, slots=True)
class Extraction:
    """What was understood from a sentence, and what was not."""

    transcription: str
    language: str

    kind: str | None = None

    #: Integer minor units, always a positive magnitude. [kind] carries
    #: the direction, exactly as a draft does on the form.
    amount: int | None = None

    currency: str = currencies.DEFAULT_CURRENCY
    category: str | None = None
    date: str | None = None
    description: str = ""

    #: Who it was paid to or came from. Empty when nobody said, which is
    #: the ordinary case -- most sentences about money name no shop.
    merchant: str = ""

    #: One of `payments.IDS`, or empty. Never guessed: the vocabulary is
    #: closed, so this is recognised or absent.
    payment_method: str = ""

    #: What was said, verbatim.
    #:
    #: The directive asks for *additional notes*, and this is the only
    #: honest answer a rule reader has: it cannot summarise, and the one
    #: thing it can write that is certainly not invented is the sentence
    #: itself. Kept because the transcript exists only until the review
    #: screen closes -- after a save, this column is the only place the
    #: user's own words survive. Editable and clearable like every other
    #: field on the review.
    notes: str = ""

    #: The fields this is not sure about. A client marks these and must
    #: not treat the extraction as ready while any of them matter.
    uncertain: frozenset[str] = frozenset()

    #: Sentences for the user, never codes.
    warnings: tuple[str, ...] = ()

    @property
    def category_label(self) -> str | None:
        if self.category is None or self.kind is None:
            return None
        return catalogue.label_for(self.category, self.kind)

    @property
    def is_ready(self) -> bool:
        """Whether this could go straight to the save button.

        A note is never required and a date always has a default, so only
        the three fields that decide what the record actually says can
        block it.
        """
        return (
            self.kind is not None
            and self.amount is not None
            and self.category is not None
            and not {TYPE, AMOUNT, CATEGORY} & self.uncertain
        )

    def confidence_for(self, name: str) -> str:
        return _confidence_of(name, self.uncertain, self._placed)

    @property
    def _placed(self) -> frozenset[str]:
        """Fields that have a value only because nothing else fitted."""
        put: set[str] = set()
        if self.category == "other":
            put.add(CATEGORY)
        if self.merchant:
            # Decision D402's level, for D402's reason: a name lifted out
            # of free speech is placed rather than certain. Absence is
            # **not** placed -- "nobody said" is a thing this reader is
            # entirely sure of.
            put.add(MERCHANT)
        return frozenset(put)

    @property
    def overall_confidence(self) -> str:
        if {TYPE, AMOUNT} & self.uncertain:
            return LOW
        if self.uncertain or self._placed:
            return MEDIUM
        return HIGH



@dataclass(frozen=True, slots=True)
class BudgetExtraction:
    """What was understood from a sentence about a limit.

    A budget has no side of the ledger — `budgets.validate` covers
    expenses only — so there is no direction to ask the user about. What
    there is instead is `kind` in the *budget's* sense: a limit on one
    category, or a limit on everything. It is never None, because the
    honest reading of a sentence that named no category is a category
    budget whose category has still to be chosen, and that is exactly
    what the form shows.
    """

    transcription: str
    language: str

    #: `budgets.OVERALL` or `budgets.CATEGORY`.
    kind: str = budgets.CATEGORY

    #: Integer minor units. The limit, per month.
    amount: int | None = None

    currency: str = currencies.DEFAULT_CURRENCY

    #: None for an overall budget, and None for one whose category the
    #: user still has to choose. [uncertain] is what tells those apart.
    category: str | None = None

    #: "YYYY-MM", or None for a budget that stands every month. Silence
    #: means standing, which is both the commonest thing meant and what
    #: `BudgetPlan.is_recurring` already treats as the default.
    month: str | None = None

    uncertain: frozenset[str] = frozenset()
    warnings: tuple[str, ...] = ()

    @property
    def is_overall(self) -> bool:
        return self.kind == budgets.OVERALL

    @property
    def category_label(self) -> str | None:
        if self.category is None:
            return None
        return catalogue.label_for(self.category, catalogue.EXPENSE)

    @property
    def is_ready(self) -> bool:
        """Whether this could go straight to the save button."""
        if self.amount is None or AMOUNT in self.uncertain:
            return False
        if self.is_overall:
            return True
        return self.category is not None and CATEGORY not in self.uncertain

    def confidence_for(self, name: str) -> str:
        return _confidence_of(name, self.uncertain, self._placed)

    @property
    def _placed(self) -> frozenset[str]:
        return frozenset({CATEGORY}) if self.category == "other" else frozenset()

    @property
    def overall_confidence(self) -> str:
        blocking = {AMOUNT} if self.is_overall else {AMOUNT, CATEGORY}
        if blocking & self.uncertain:
            return LOW
        if self.uncertain or self._placed:
            return MEDIUM
        return HIGH


@dataclass(frozen=True, slots=True)
class GoalExtraction:
    """What was understood from a sentence about something being saved for.

    Three fields, and one of them is weak on purpose. The target and the
    deadline are arithmetic, which is what this module is good at. The
    **name** is a noun phrase pulled out of free speech, which a rule
    reader cannot do the way it can turn *elfu arobaini na tano* into
    45,000 — so a name that was found is reported as **placed** rather
    than as certain, and a sentence that named nothing leaves it empty
    and asks.

    That is decision **D402**, and it is measured rather than asserted:
    forty sentences in both languages, named exactly right in
    thirty-seven and approximately in three, wrong in none. The
    measurement is in `docs/RELEASE_2_PHASE_F1.md`.
    """

    transcription: str
    language: str

    #: What the money is for, in the user's own words. Never invented —
    #: empty when the sentence did not say.
    name: str = ""

    #: Integer minor units. What they are saving towards.
    target: int | None = None

    currency: str = currencies.DEFAULT_CURRENCY

    #: "YYYY-MM-DD", or None. A goal with no date is a goal all the same
    #: — `savings.SavingsGoal.target_date` says why — so silence about a
    #: deadline is **not** uncertainty here. Only a deadline that was
    #: spoken and could not be placed is.
    target_date: str | None = None

    uncertain: frozenset[str] = frozenset()
    warnings: tuple[str, ...] = ()

    @property
    def is_ready(self) -> bool:
        """Whether this could go straight to the save button.

        A deadline is optional and the currency has a default, so the two
        fields `savings.validate_goal` requires are the two that can
        block it.
        """
        return (
            bool(self.name)
            and self.target is not None
            and not {NAME, TARGET} & self.uncertain
        )

    def confidence_for(self, name: str) -> str:
        return _confidence_of(name, self.uncertain, self._placed)

    @property
    def _placed(self) -> frozenset[str]:
        return frozenset({NAME}) if self.name else frozenset()

    @property
    def overall_confidence(self) -> str:
        """Never HIGH while a name is involved, which is the honest answer.

        A goal's name is read out of free speech every time, so there is
        no sentence good enough for this to claim it is sure of one.
        """
        if {NAME, TARGET} & self.uncertain:
            return LOW
        if self.uncertain or self._placed:
            return MEDIUM
        return HIGH


def _confidence_of(
    name: str, uncertain: frozenset[str], placed: frozenset[str]
) -> str:
    """How sure an extraction is about one field, in three words.

    One function for all three shapes, because the judgement is the same
    judgement: three levels rather than a score, since a percentage
    invites a user to reason about a number the reader cannot justify,
    and what they actually need to know is whether to look at this field.

    [placed] is the middle ground that already existed for a transaction
    whose category came out as `other` — *put somewhere, but only because
    nothing else fitted*. A goal's name is the same kind of answer, which
    is why it reuses that level rather than inventing a fourth.
    """
    if name in uncertain:
        return LOW
    if name in placed:
        return MEDIUM
    return HIGH

# --- reading --------------------------------------------------------------


def extract(
    transcription: str,
    *,
    today: Date,
    language: str | None = None,
    currency: str | None = None,
) -> Extraction:
    """Read one sentence. Never raises for a sentence it cannot understand.

    An unreadable sentence comes back with everything marked uncertain,
    which is the honest answer and the one the review screen can act on.
    [InvalidTranscription] is only for input that is not a sentence at
    all — empty, or longer than this reads.
    """
    opening = _opening(transcription, language, currency)
    text = opening.text
    words = opening.words
    spoken_language = opening.language
    code = opening.currency
    uncertain = opening.uncertain
    warnings = opening.warnings

    # Two runs of words come out before anything is read from them, for
    # the reason the span comment above `_SPAN_DAYS` gives: `_amount_in`
    # sums every number group in the sentence, so a day left in place is
    # added to the amount. "I spent 20,000 on lunch on 5 December" was
    # read as **20,005 shillings** -- the same defect as the 2,000,012
    # that made the span removal necessary, arriving through the date.
    #
    # The method comes out first, and it is load-bearing rather than
    # tidy: `_is_transfer` is asked of what is left. See
    # [_METHOD_NEEDS_LEAD] for what that fixes.
    # Both views of the sentence lose the same slices, which is what keeps
    # a capital letter pointing at the word the speaker capitalised. See
    # `_Opening.cased`.
    def without(run: list[str], start: int, end: int) -> list[str]:
        return run[:start] + run[end:]

    paid = _method_in(words)
    kept = list(words)
    kept_cased = list(opening.cased)
    if paid is not None:
        kept = without(kept, paid.start, paid.end)
        kept_cased = without(kept_cased, paid.start, paid.end)

    mention = _mention_in(kept)
    if mention is not None:
        kept = without(kept, mention.start, mention.end)
        kept_cased = without(kept_cased, mention.start, mention.end)

    kind = _kind_of(kept)

    moved = _is_transfer(kept)
    if moved:
        # A transfer is neither side of the ledger, and this app has
        # nowhere to put one: no account columns to move between, and no
        # `transfers` category that `services._valid_category` would
        # accept. Guessing is the one thing that must not happen, so the
        # direction is handed back to the person who said it — told why,
        # in the language they said it in.
        kind = None
        uncertain.add(TYPE)
        warnings.append(
            refusals.written("voice.transfer.direction", spoken_language)
        )

    amount = _amount_in(kept, code)
    if amount is None or amount <= 0:
        amount = None
        uncertain.add(AMOUNT)

    if moved:
        # Nothing to infer: a category would have to sit on one side of
        # the ledger, and which side is exactly what is not known.
        match = None
    elif kind is None:
        # No verb said which way the money went — "Bajaji elfu tatu",
        # which is how somebody actually records a fare. The category
        # can still settle it: thirteen of the fourteen sit on exactly
        # one side of the ledger, so a bajaji is money out and a
        # mshahara is money in, and neither needs asking about.
        match, kind = _category_either_side(kept)
    else:
        match = _category_in(kept, kind)

    if kind is None:
        uncertain.add(TYPE)
    if match is None:
        uncertain.add(CATEGORY)

    # A named date, or the relative words, and never both: a sentence
    # that named a month has named the more specific of the two, so the
    # relative reader is not even asked.
    #
    # **A named date that cannot be placed is a question**, which covers
    # three different ways of being unplaceable with one clause: a month
    # with no day ("in December"), a day that does not exist ("31
    # February"), and a year that makes no sense. All three are the same
    # thing to a reader — the sentence said something about a day and
    # this cannot say which — and all three get `last week`'s answer.
    if mention is not None:
        when = _past_date_from(mention, today)
        if when is None:
            uncertain.add(DATE)
    else:
        when = _date_in(kept, today)
        if when is None:
            uncertain.add(DATE)

    return Extraction(
        transcription=text,
        language=spoken_language,
        kind=kind,
        amount=amount,
        currency=code,
        category=match[0] if match else None,
        # Defaulted to today, and marked: the user is told to check it
        # rather than left to discover it later in the list.
        date=(when or today).isoformat(),
        description=match[1] if match else _fallback_description(text),
        merchant=_merchant_in(text, kept, kept_cased),
        payment_method=paid.method if paid else "",
        # Verbatim, and only ever the user's own words. See [Extraction.notes].
        notes=text,
        uncertain=frozenset(uncertain),
        warnings=tuple(dict.fromkeys(warnings)),
    )


@dataclass(slots=True)
class _Opening:
    """What every spoken sentence about money carries, whatever it is about.

    A transaction, a budget and a goal differ in what they *are*, and not
    at all in how the text is checked, tokenised, which language it turns
    out to be in, or which currency it names. Three copies of that was
    the alternative, and the currency warning — worded in the language
    the sentence was spoken in — is the part that would have drifted
    first.

    Mutable on purpose: each reader adds to [uncertain] and [warnings] as
    it goes and freezes them into its own extraction at the end.
    """

    text: str
    words: list[str]

    #: The same tokens with the speaker's capitals kept, index for index.
    #:
    #: Carried here rather than re-derived where it is used, because the
    #: readers **remove runs of words** — a payment method, a date — and a
    #: list re-tokenised from the original text would be indexed against a
    #: sentence those removals had already changed. That was a live defect
    #: for the length of one commit: every sentence carrying both a
    #: merchant and a payment method read no merchant at all, because the
    #: two lists came out different lengths and `_merchant_in` refused to
    #: guess which word a capital belonged to. See [_merchant_in].
    cased: list[str]

    language: str
    currency: str
    uncertain: set[str]
    warnings: list[str]


def _opening(
    transcription: str, language: str | None, currency: str | None
) -> _Opening:
    """Check the text and read the two things every sentence carries.

    Raises [InvalidTranscription] for input that is not a sentence at
    all — empty, or longer than this reads. A sentence it cannot
    *understand* is never refused here; that is each reader's job, and
    the answer is a marked field rather than an error.
    """
    text = (transcription or "").strip()
    if not text:
        raise InvalidTranscription("transcription", "transcription.blank")
    if len(text) > MAX_TRANSCRIPTION:
        raise InvalidTranscription(
            "transcription", "transcription.too_long", limit=MAX_TRANSCRIPTION
        )

    words = _tokenise(text)
    cased = _tokenise_cased(text)
    if len(cased) != len(words):
        # The two tokenisers disagreed, which a held test says cannot
        # happen. The honest fallback is the lowercased words: a reader
        # that needs a capital letter then finds none and reads no name,
        # which is this module's safe failure rather than a wrong one.
        cased = list(words)
    spoken_language = language if language in LANGUAGES else _language_of(words)

    uncertain: set[str] = set()
    warnings: list[str] = []

    code, currency_sure = _currency_in(words, currency)
    if not currency_sure:
        uncertain.add(CURRENCY)
        # Worded in the language the sentence was spoken in, which is
        # already known here and is a better guess than the app's
        # setting: someone who said it in Kiswahili should be asked
        # about it in Kiswahili.
        warnings.append(
            refusals.written("voice.currency.ambiguous", spoken_language)
        )

    return _Opening(
        text=text,
        words=words,
        cased=cased,
        language=spoken_language,
        currency=code,
        uncertain=uncertain,
        warnings=warnings,
    )


def _tokenise(text: str) -> list[str]:
    """Words, with the punctuation that ends a sentence taken off.

    Commas and full stops survive *inside* a word, because "12,500" and
    "12.50" are numbers — but a word that merely ends a clause must not
    keep its tail. Leaving it on is how "elfu arobaini." silently became
    one thousand instead of forty: `arobaini.` matches nothing, so the
    pending scale flushed with no multiplier.

    Hyphens split "forty-five" into its two words but must not split
    "2026-11-02", which is one date. Splitting it produced three numbers
    the amount reader then added to the amount.
    """
    return _split(re.sub(r"[^0-9a-z,.\- ]+", " ", text.lower()))


def _tokenise_cased(text: str) -> list[str]:
    """The same tokens, with the speaker's own capital letters kept.

    Index-for-index with [_tokenise]: the cleanup and the splitting are
    the same, and only the lowercasing is left out. That alignment is the
    whole point, so `tests/test_voice_details.py` asserts it over the
    whole merchant corpus rather than trusting it.

    It exists for one reader. Matching wants one case and **a name wants
    the other** -- see [_merchant_in].
    """
    return _split(re.sub(r"[^0-9A-Za-z,.\- ]+", " ", text))


def _split(cleaned: str) -> list[str]:

    words: list[str] = []
    for raw in cleaned.split():
        stripped = raw.strip(".,")
        if not stripped:
            continue
        if _ISO_DATE.match(stripped):
            words.append(stripped)
            continue
        words.extend(part for part in stripped.split("-") if part)
    return words


# --- which way the money went --------------------------------------------
#
# Kiswahili carries this in the verb — nimetumia (I spent), nimepokea (I
# received) — which is why these are lists of verbs rather than of nouns.

_SPENT = frozenset(
    {
        "nimetumia",
        "nimelipa",
        "nimelipia",
        "nimenunua",
        "nilinunua",
        "nililipa",
        "nilitumia",
        "nimetoa",
        # Added 2026-12-29 after a 47-sentence Kiswahili corpus put
        # fifteen ordinary sentences past the reader. Each of these was a
        # sentence somebody would say and the reader answered `None` to —
        # not a wrong category, no record at all.
        #
        # `nimefanya` and `nimeweka` are **deliberately absent**, and that
        # is the same trade `_HOLDINGS` makes above: *nimefanya kazi* is
        # working and *nimeweka akiba* is saving, so admitting either verb
        # would file income and savings as spending. The object decides
        # those, and the object is not what this set reads.
        "nimechangia",
        "nilichangia",
        "nimetuma",
        "nilituma",
        "nimekata",
        "nimekula",
        "nilikula",
        "gharama",
        "spent",
        "spend",
        "paid",
        "pay",
        "bought",
        "buy",
        "purchased",
    }
)

_RECEIVED = frozenset(
    {
        "nimepokea",
        "nimepata",
        "nimelipwa",
        "nimeuza",
        "nilipokea",
        "nilipata",
        # *Nimeingiza faida* — "I brought in a profit" — is how a trader
        # says it, and read nothing before.
        "nimeingiza",
        "niliingiza",
        "mapato",
        "received",
        "receive",
        "earned",
        "earn",
        "got",
        "sold",
        "was",
    }
)


#: Moving money between your own holdings, which is neither income nor
#: an expense. The ledger has no third kind — direction is the sign of
#: `amount_cents` and `transfers` is a category the catalogue does not
#: contain — so voice cannot file one of these on its own. What it can
#: do is stop pretending to know.
#:
#: "Nimetoa benki elfu hamsini" was recorded as an expense, confidently
#: and with nothing marked uncertain, because "nimetoa" is in `_SPENT`.
#: A withdrawal booked as spending is counted twice: once when the cash
#: leaves the bank and again when it is actually spent, which is the
#: whole reason `reports.py` excludes transfers from every total.
_MOVED = frozenset(
    {
        "nimehamisha",
        "nilihamisha",
        "uhamisho",
        "hamisha",
        "transfer",
        "transferred",
        "withdrew",
        "withdraw",
        "withdrawal",
        "deposit",
        "deposited",
        "atm",
    }
)

#: The verbs that mean a transfer only when they name somewhere money is
#: kept. "Nimetoa elfu tano kwa chakula" is spending; "nimetoa benki
#: elfu hamsini" is a withdrawal. The object is what tells them apart.
_MOVED_VERBS = frozenset({"nimetoa", "nilitoa", "nimeweka", "niliweka"})
_HOLDINGS = frozenset(
    {
        "benki",
        "bank",
        "akiba",
        "akaunti",
        "account",
        "mkopo",
        "mfuko",
        "savings",
        "atm",
        "nmb",
        "crdb",
        "nbc",
    }
)


def _is_transfer(words: list[str]) -> bool:
    """Whether the sentence moves money rather than earning or spending it."""
    bag = set(words)
    if bag & _MOVED:
        return True
    return bool(bag & _MOVED_VERBS and bag & _HOLDINGS)


def _kind_of(words: list[str]) -> str | None:
    for word in words:
        if word in _SPENT:
            return catalogue.EXPENSE
        if word in _RECEIVED:
            return catalogue.INCOME
    return None


# --- the amount -----------------------------------------------------------

_UNITS = {
    # Kiswahili
    "moja": 1,
    "mbili": 2,
    "tatu": 3,
    "nne": 4,
    "tano": 5,
    "sita": 6,
    "saba": 7,
    "nane": 8,
    "tisa": 9,
    "kumi": 10,
    "ishirini": 20,
    "thelathini": 30,
    "arobaini": 40,
    "hamsini": 50,
    "sitini": 60,
    "sabini": 70,
    "themanini": 80,
    "tisini": 90,
    # English
    "one": 1,
    "two": 2,
    "three": 3,
    "four": 4,
    "five": 5,
    "six": 6,
    "seven": 7,
    "eight": 8,
    "nine": 9,
    "ten": 10,
    "eleven": 11,
    "twelve": 12,
    "thirteen": 13,
    "fourteen": 14,
    "fifteen": 15,
    "sixteen": 16,
    "seventeen": 17,
    "eighteen": 18,
    "nineteen": 19,
    "twenty": 20,
    "thirty": 30,
    "forty": 40,
    "fifty": 50,
    "sixty": 60,
    "seventy": 70,
    "eighty": 80,
    "ninety": 90,
}

#: "laki" is a hundred thousand and has no English equivalent — it is the
#: unit people actually use for salaries here, so leaving it out would
#: fail on the most common income sentence there is.
_SCALES = {
    "mia": 100,
    "elfu": 1_000,
    "laki": 100_000,
    "milioni": 1_000_000,
    # Spoken Kiswahili in Dar, where nobody says "elfu tano" in a shop.
    # Both mean a thousand.
    #
    # **`buku` carries a real risk and is admitted anyway**: it is also an
    # informal word for a book, so *"nimenunua buku"* could be a purchase
    # of one rather than an amount. What makes it safe enough is that a
    # scale without a number in front of it contributes nothing — the
    # reader needs *buku tano* to produce 5,000 — and "I bought book five"
    # is not a sentence. `ngiri` has no such second meaning.
    "buku": 1_000,
    "ngiri": 1_000,
    "hundred": 100,
    "thousand": 1_000,
    "million": 1_000_000,
}

_JOINERS = frozenset({"na", "and"})

#: Half, which Tanzanians say constantly about money and which this read
#: as nothing at all: "milioni mbili na nusu" came back as two million,
#: "laki tatu na nusu" as three hundred thousand, and "nusu milioni" as
#: a whole one — each of them silently, with nothing marked uncertain,
#: so the review screen showed a confident wrong figure. The worst shape
#: a bug can take in this app.
#:
#: It halves a scale, never a bare number: "nusu" on its own is half a
#: shilling, which nobody means, so it is ignored rather than guessed at.
_HALVES = frozenset({"nusu", "half"})

#: Words that sit between a number and its scale without being either.
#: English needs one — "half **a** million", "two and **a** half
#: million" — and Kiswahili never does. Without this they ended the
#: number early, which is why the English halves were wrong in a
#: different way from the Kiswahili ones.
_ARTICLES = frozenset({"a", "an"})

#: A written date, kept whole by the tokeniser so it does not become
#: three numbers the amount reader would add up.
_ISO_DATE = re.compile(r"^\d{4}[-.]\d{1,2}[-.]\d{1,2}$")

_DECIMAL = re.compile(r"^\d+[.,]\d{1,2}$")
_WHOLE = re.compile(r"^\d[\d,.]*$")


def _next_meaning(words: list[str], index: int) -> str | None:
    """The next word that carries meaning, skipping articles."""
    while index < len(words) and words[index] in _ARTICLES:
        index += 1
    return words[index] if index < len(words) else None


def _amount_in(words: list[str], currency_code: str) -> int | None:
    """The amount in minor units, or None when nothing was said.

    Counted in major units — "elfu tano" is five thousand shillings, not
    fifty — with a written decimal contributing its subunits separately,
    so the two never get added together at different scales.
    """
    digits = currencies.get(currency_code).decimal_digits
    to_minor = 10**digits

    major = 0
    subunits = 0
    acc = 0
    pending: int | None = None
    saw_number = False
    # The scale a following "nusu" would halve — set when one is applied,
    # so "laki tatu na nusu" knows a half means fifty thousand and not
    # half a shilling.
    last_scale: int | None = None
    half_of_next = False

    def close_pending() -> None:
        nonlocal major, acc, pending
        if pending is not None:
            major += (acc if acc else 1) * pending
            pending = None
            acc = 0

    index = 0
    while index < len(words):
        word = words[index]
        index += 1

        written = _digits_in(word, digits)
        if written is not None:
            saw_number = True
            subunits += written[1]
            if written[1]:
                # A decimal is already at the smallest scale there is, so
                # nothing following can multiply it.
                close_pending()
                major += acc + written[0]
                acc = 0
            else:
                # Into the accumulator, exactly where a spelled-out
                # number goes, so that a scale word after it multiplies
                # it. Committing it straight to `major` is what made
                # **"5 million" read as 1,000,005**: the scale then found
                # an empty accumulator and stood alone.
                #
                # It matters because it is not an edge case. A phone's
                # speech recogniser transcribes a spoken numeral as a
                # **digit** — "five million" comes back as "5 million" —
                # so this was the shape the feature actually receives,
                # and the suite had only ever asked it for spelled-out
                # words ("five million") or bare digits ("12,500"), never
                # the mixture. Found by measuring the goal reader, and
                # wrong for a transaction in exactly the same way.
                acc += written[0]
            continue

        unit = _UNITS.get(word)
        if unit is not None:
            acc += unit
            saw_number = True
            continue

        if word in _HALVES:
            saw_number = True
            following = _next_meaning(words, index)
            if following in _SCALES:
                # "nusu milioni", "half a million" — the scale has not
                # been said yet, so the half waits for it.
                half_of_next = True
            elif pending is not None:
                # "milioni na nusu", with the multiplier still unsaid.
                major += pending + pending // 2
                pending = None
                acc = 0
            elif last_scale is not None:
                major += last_scale // 2
            # A bare "nusu" with no scale anywhere is half a shilling.
            # Nobody means that, so nothing is added.
            continue

        scale = _SCALES.get(word)
        if scale is not None:
            saw_number = True
            if half_of_next:
                # Anything already in hand is multiplied by this scale
                # too: "two and a half million" is two millions and half
                # of one, not two shillings and half a million.
                major += acc * scale + scale // 2
                acc = 0
                half_of_next = False
                last_scale = scale
                continue
            if acc > 0:
                # English order: "ten thousand", and "two hundred
                # thousand", where a hundred multiplies what is in hand
                # rather than closing the group.
                if scale == 100:
                    acc *= 100
                else:
                    major += acc * scale
                    acc = 0
                    last_scale = scale
            else:
                # Kiswahili order: the multiplier has not been said yet.
                if pending is not None:
                    if scale < pending:
                        # Scales stack: "elfu mia tano" is a thousand
                        # hundred-fives — five hundred thousand — and
                        # "milioni mia mbili" is two hundred million.
                        # Closing the first scale instead read the
                        # commonest of those as **1,500**.
                        #
                        # Only ever *smaller* into larger. Two groups in
                        # the other order are separated by `na`, which
                        # the joiner below settles with its lookahead.
                        pending *= scale
                        last_scale = pending
                        continue
                    # A second bare scale of the same size or larger
                    # means the first stood alone.
                    major += pending
                pending = scale
                last_scale = scale
            continue

        if word in _JOINERS:
            # One token of lookahead tells "elfu kumi na tano" (one
            # number) from "laki mbili na elfu kumi" (two groups).
            following = _next_meaning(words, index)
            if pending is not None and acc > 0 and (
                following in _SCALES or following in _HALVES
            ):
                # Two groups, not one number: "laki mbili na elfu kumi",
                # and "laki tatu na nusu" — where settling the three
                # hundred thousand now is what makes the half that
                # follows a half of a laki.
                close_pending()
            continue

        if word in _ARTICLES and _next_meaning(words, index) in (
            _SCALES.keys() | _HALVES
        ):
            # "two and a half million": the article is inside the
            # number, so it must not end it.
            continue

        # Any other word ends the number being spoken.
        if pending is not None or acc > 0:
            close_pending()
            major += acc
            acc = 0

    close_pending()
    major += acc

    total = major * to_minor + subunits
    if not saw_number or total <= 0:
        return None
    return total


def _digits_in(word: str, decimal_digits: int) -> tuple[int, int] | None:
    """A written number, as (major units, subunits).

    "12,500" is twelve and a half thousand. "12.50" is twelve and a half
    only where the currency has subunits — in shillings it is another way
    of writing 1250, which is how people here group digits, and that
    reading has to win.
    """
    if decimal_digits > 0 and _DECIMAL.match(word) and "," not in word:
        whole, _, fraction = word.partition(".")
        return int(whole), int(fraction.ljust(decimal_digits, "0")[:decimal_digits])

    if not _WHOLE.match(word):
        return None

    cleaned = word.replace(",", "").replace(".", "")
    if not cleaned.isdigit():
        return None
    return int(cleaned), 0


# --- the currency ---------------------------------------------------------

_CURRENCY_WORDS = {
    "shilingi": "TZS",
    "shillings": "TZS",
    "shilling": "TZS",
    "tsh": "TZS",
    "tzs": "TZS",
    "bob": "TZS",
    "dola": "USD",
    "dollar": "USD",
    "dollars": "USD",
    "usd": "USD",
    "euro": "EUR",
    "euros": "EUR",
    "eur": "EUR",
    "pound": "GBP",
    "pounds": "GBP",
    "gbp": "GBP",
    "ksh": "KES",
    "kes": "KES",
}


def _currency_in(words: list[str], configured: str | None) -> tuple[str, bool]:
    """The currency, and whether it is settled.

    Named in the sentence wins; otherwise the account's own. Two
    different currencies in one sentence is not something to pick a
    winner for — it goes to the user.
    """
    default = (
        currencies.normalize(configured)
        if configured and currencies.is_supported(configured)
        else currencies.DEFAULT_CURRENCY
    )

    named = {
        _CURRENCY_WORDS[word] for word in words if word in _CURRENCY_WORDS
    }

    if not named:
        return default, True
    if len(named) == 1:
        return named.pop(), True
    return default, False


# --- the category ---------------------------------------------------------
#
# The value is a category id; the word the user actually said becomes the
# description, so "nimenunua groceries" files under Food and still says
# "Groceries" in the list.

_CATEGORY_WORDS = {
    # Food
    "chakula": "food",
    "food": "food",
    "groceries": "food",
    "lunch": "food",
    "breakfast": "food",
    "dinner": "food",
    "chai": "food",
    "mlo": "food",
    "nyama": "food",
    "mboga": "food",
    "mchele": "food",
    "ugali": "food",
    "restaurant": "food",
    # Where the food was eaten, which is how the sentence is usually
    # built: *"nimekula elfu tano mgahawani"*.
    "mgahawani": "food",
    "mgahawa": "food",
    # Transport
    "nauli": "transport",
    "usafiri": "transport",
    "transport": "transport",
    "bajaji": "transport",
    "daladala": "transport",
    "taxi": "transport",
    "bodaboda": "transport",
    "boda": "transport",
    "mafuta": "transport",
    "fuel": "transport",
    "petrol": "transport",
    "diesel": "transport",
    "bus": "transport",
    "basi": "transport",
    # Power and water, then phone and data. These twelve words pointed at
    # `bills` until Release 2 Phase F, and that was a **Phase E
    # regression** rather than a choice: that phase retired `bills` from
    # the picker and re-pointed the seeded keyword rules in
    # `categorize.py` that fed it — and this is a *second* keyword map,
    # which nobody remembered. So somebody who said "nimelipia umeme elfu
    # kumi" was shown a category no picker offers, on the one screen whose
    # whole purpose is to be corrected before saving.
    #
    # The destinations are `categorize.py`'s, word for word, because two
    # keyword maps disagreeing about the same word is the defect rather
    # than a near miss.
    "umeme": "utilities",
    "electricity": "utilities",
    "maji": "utilities",
    "water": "utilities",
    "luku": "utilities",
    "bill": "utilities",
    "bills": "utilities",
    "bili": "utilities",
    "internet": "internet",
    "vocha": "internet",
    "airtime": "internet",
    "bundle": "internet",
    "mawasiliano": "internet",
    "bando": "internet",
    # Insurance. A real category in the catalogue, and `bima` is the
    # only word anybody uses for it.
    "bima": "insurance",
    "insurance": "insurance",
    # Housing
    "kodi": "housing",
    "rent": "housing",
    "nyumba": "housing",
    "pango": "housing",
    # Health
    "dawa": "health",
    "medicine": "health",
    "hospitali": "health",
    "hospital": "health",
    "health": "health",
    "matibabu": "health",
    "clinic": "health",
    # Education
    "ada": "education",
    # What a parent in Dar actually calls school fees. "Ada ya shule" was
    # read and "karo" was not, which is the more common of the two.
    "karo": "education",
    "shule": "education",
    "school": "education",
    "education": "education",
    "books": "education",
    "vitabu": "education",
    "fees": "education",
    # Shopping
    "nguo": "shopping",
    "manunuzi": "shopping",
    "bidhaa": "shopping",
    "shopping": "shopping",
    "clothes": "shopping",
    "viatu": "shopping",
    "shoes": "shopping",
    # Family. **`mama` and `baba` are deliberately not here.** They are
    # how a person is addressed as well as who they are -- "Mama Ntilie"
    # is a food vendor -- and the merchant reader already treats a
    # capitalised name as a shop. The words below name the relationship
    # rather than a person, so they cannot take a meal at a stall and file
    # it as money sent home.
    "familia": "family",
    "ndugu": "family",
    "wazazi": "family",
    "matanga": "family",
    "harusi": "family",
    # Entertainment
    "burudani": "entertainment",
    "entertainment": "entertainment",
    "cinema": "entertainment",
    "sinema": "entertainment",
    "music": "entertainment",
    # Income
    "mshahara": "salary",
    "salary": "salary",
    "wages": "salary",
    "biashara": "business",
    # "Mauzo" is sales, which is business income and nothing else.
    # "Bidhaa" is goods, and was tried here first — wrongly: "kununua
    # bidhaa za nyumbani" is household shopping, and mapping it to
    # business took an expense somebody had recorded correctly and left
    # it with no category at all.
    "mauzo": "business",
    # *Faida* is profit, which is business income and nothing else.
    "faida": "business",
    "business": "business",
    "kamisheni": "commission",
    "commission": "commission",
    # Farm income, an `income` category the catalogue has and the reader
    # could not reach: *"nimeuza mahindi"* is how it is said.
    "mahindi": "agriculture",
    "kilimo": "agriculture",
    "mazao": "agriculture",
    "shamba": "agriculture",
    "freelance": "freelance",
    "kazi": "freelance",
    "ziada": "freelance",
    "zawadi": "gift",
    "gift": "gift",
    "uwekezaji": "investment",
    "investment": "investment",
    "dividend": "investment",
}


def _category_in(words: list[str], kind: str) -> tuple[str, str] | None:
    """The category id and a description, or None when nothing fitted."""
    for word in words:
        category_id = _CATEGORY_WORDS.get(word)
        if category_id is None:
            continue

        found = catalogue.find(category_id, kind)
        # A word from the other side of the ledger says nothing about the
        # category: "salary" in a sentence about spending is not a match.
        if found is None:
            continue

        spoken = word.capitalize()
        # Only worth repeating when the user's word adds something the
        # category label does not already say.
        description = "" if spoken.lower() == found.label.lower() else spoken
        return found.id, description

    return None


def _category_either_side(words: list[str]) -> tuple[tuple[str, str] | None, str | None]:
    """The category and the side it implies, when a verb said neither.

    Returns the side only when it is not in doubt. `other` is the one
    category on both sides, so a sentence whose only category word is
    "other" still has to be asked about — which is right, because
    nothing in it says which way the money went.
    """
    for side in (catalogue.EXPENSE, catalogue.INCOME):
        match = _category_in(words, side)
        if match is None:
            continue
        if catalogue.find(match[0], _other_side(side)) is not None:
            # On both sides: the category names the thing but not the
            # direction.
            return match, None
        return match, side

    return None, None


def _other_side(side: str) -> str:
    return catalogue.INCOME if side == catalogue.EXPENSE else catalogue.EXPENSE


def _fallback_description(text: str) -> str:
    """Something readable when no category word was recognised.

    The sentence itself, trimmed. Not invented, not summarised — the user
    is about to edit it, and the thing most likely to help them is what
    they actually said.
    """
    collapsed = " ".join(text.split())
    return collapsed if len(collapsed) <= 60 else collapsed[:57].rstrip() + "…"


# --- the day --------------------------------------------------------------

_DAYS_AGO = {
    "leo": 0,
    "today": 0,
    "jana": 1,
    "yesterday": 1,
    "juzi": 2,
}

#: Words that name a day without naming which one. "Last week" is a real
#: thing to say and an impossible thing to file, so the date is sent for
#: review rather than quietly set to today.
_VAGUE_DATES = frozenset(
    {
        "wiki",
        "mwezi",
        "week",
        "month",
        "ago",
        "iliyopita",
        "jumatatu",
        "jumanne",
        "jumatano",
        "alhamisi",
        "ijumaa",
        "jumamosi",
        "jumapili",
        "monday",
        "tuesday",
        "wednesday",
        "thursday",
        "friday",
        "saturday",
        "sunday",
        "last",
    }
)



def _date_in(words: list[str], today: Date) -> Date | None:
    for word in words:
        if _ISO_DATE.match(word):
            try:
                written = Date.fromisoformat(word.replace(".", "-"))
            except ValueError:
                continue
            # A date in the future is a misheard date, not a plan.
            if written <= today:
                return written

    for word in words:
        ago = _DAYS_AGO.get(word)
        if ago is not None:
            return today - timedelta(days=ago)

    for word in words:
        if word in _VAGUE_DATES:
            return None

    # Nothing about time was said at all, which almost always means now.
    return today


def _language_of(words: list[str]) -> str:
    """Which language this reads as, when the client did not say.

    Counted over the words that are actually distinctive. A sentence
    mixing the two — which is the normal way to speak here — lands on
    whichever contributed more of the meaning.
    """
    swahili = sum(1 for word in words if word in _SWAHILI_MARKERS)
    english = sum(1 for word in words if word in _ENGLISH_MARKERS)
    return SWAHILI if swahili > english else ENGLISH


_SWAHILI_MARKERS = frozenset(
    set(_SPENT)
    | set(_RECEIVED)
    | {"elfu", "laki", "milioni", "mia", "shilingi", "na", "kwa", "ya", "wa"}
    | {"nusu"}
    | {word for word in _UNITS if word in {
        "moja", "mbili", "tatu", "nne", "tano", "sita", "saba", "nane",
        "tisa", "kumi", "ishirini", "thelathini", "arobaini", "hamsini",
    }}
    | {"leo", "jana", "juzi"}
) - {"spent", "spend", "paid", "pay", "bought", "buy", "purchased",
     "received", "receive", "earned", "earn", "got", "sold", "was"}

_ENGLISH_MARKERS = frozenset(
    {
        "spent", "spend", "paid", "pay", "bought", "buy", "purchased",
        "received", "receive", "earned", "earn", "got", "sold",
        "thousand", "hundred", "million", "shillings", "on", "for",
        "the", "i", "today", "yesterday", "and", "from",
    }
)



# --- plans: a budget or a goal, rather than a transaction -----------------
#
# The same sentence-reading machinery pointed at two other things people
# say about money. A transaction is something that happened; a budget is
# a limit and a goal is an intention. The fields differ — but the amount,
# the currency and the language are read by exactly the code above, and
# that is the whole reason these live here rather than in a second
# module.
#
# **A span comes out of the words before anything else is read.** A
# duration is made of numbers and the amount reader sums the number
# groups it finds, so left in place "two million for a car within 12
# months" came back as 2,000,012 shillings — measured, not feared. The
# same ordering is what makes the name readable, because *kwa* marks
# both a purpose and a span, and the span has to be gone before the
# purpose can be found.


#: How many days or months one duration word is worth. A year is carried
#: in months rather than in days so "within two years" lands on the same
#: day of the month, which is what a person means by it — and so the
#: clamping rule in `recurrence` is the thing that decides the day.
_SPAN_DAYS = {
    "siku": 1,
    "day": 1,
    "days": 1,
    "wiki": 7,
    "week": 7,
    "weeks": 7,
}

_SPAN_MONTHS = {
    "mwezi": 1,
    "miezi": 1,
    "month": 1,
    "months": 1,
    "mwaka": 12,
    "miaka": 12,
    "year": 12,
    "years": 12,
}

_KISWAHILI_SPANS = frozenset(
    {"siku", "wiki", "mwezi", "miezi", "mwaka", "miaka"}
)

#: Kiswahili agrees a number with the class of the noun it counts, and a
#: duration is the one place this reader meets the agreeing forms:
#: *mwaka mmoja*, *miaka miwili*, *miezi minane*. [_UNITS] holds the
#: citation forms only, which is right for money — a shilling takes
#: *mbili*, never *miwili* — so these are additional rather than a
#: correction to it.
#:
#: Measured rather than assumed: before these were here, "ndani ya miaka
#: mitano" left *mitano* sitting on the end of the goal's name, because
#: nothing in the reader recognised it as a number at all.
_AGREEING_UNITS = {
    "mmoja": 1,
    "miwili": 2,
    "mitatu": 3,
    "minne": 4,
    "mitano": 5,
    "minane": 8,
}

#: Words that introduce a span without being part of it. Taken out with
#: it, so none of them can reach a goal's name.
_SPAN_LEAD = frozenset(
    {"within", "in", "for", "over", "after", "next", "by", "ndani", "ya",
     "kwa", "baada"}
)

#: A span introduced by one of these says *how often*, not *by when*.
#: "50,000 every month" is a rhythm and "within six months" is a
#: deadline; both have to leave the words before the amount is read, and
#: only the second is a date.
_REPETITION = frozenset({"kila", "every", "each", "per", "a", "an"})

#: A deadline spoken without saying which one. The same decision as
#: [_VAGUE_DATES]: asked about rather than quietly turned into a date,
#: because a goal's date is a promise somebody made to themselves.
_VAGUE_SPANS = frozenset(
    {"soon", "eventually", "someday", "mwakani", "karibuni", "baadaye"}
)

#: What marks the thing a goal is for. Longest first, because "kwa ajili
#: ya" has to be tried before the "kwa" sitting inside it.
_PURPOSE = ("kwa ajili ya", "kwa ajili", "towards", "for", "kwa")

#: Words that are never part of a goal's name, trimmed from its **edges**
#: and never from the middle.
#:
#: That distinction is the measurement's finding rather than a guess. Its
#: first run named twenty-two of twenty-six sentences correctly and all
#: four failures were one defect: *ya* is structural in front of an
#: amount (*akiba ya milioni mbili*) and part of the phrase inside a name
#: (*ada ya shule*), and a word list applied anywhere in the sentence
#: cannot tell those two apart. Trimming the edges only took it to
#: twenty-six of twenty-six.
_NOT_A_NAME = frozenset(
    {
        "save", "saving", "savings", "goal", "target", "of", "i", "want",
        "to", "put", "aside", "im", "need", "my", "money", "shillings",
        "shilling", "cents", "dollars",
        "nataka", "kuweka", "kujiwekea", "akiba", "lengo", "la", "langu",
        "ya", "ni", "na", "nusu", "pesa", "shilingi", "senti",
        "milioni", "elfu", "laki", "mia", "thousand", "hundred", "million",
        "within", "in", "by", "ndani", "kwa", "half", "a", "an",
    }
)

#: Qualifiers that turn a budget's month word into a particular month.
_THIS_MONTH = frozenset({"this", "huu", "sasa", "current"})
_NEXT_MONTH = frozenset({"next", "ujao", "unaofuata", "kesho"})


@dataclass(slots=True)
class _Span:
    """A duration found in a sentence, and where it sat in the words."""

    #: The slice of `words` it occupies, the words that introduced it
    #: included, so removing it removes all of it.
    start: int
    end: int

    days: int = 0
    months: int = 0

    #: Whether it says how often rather than by when.
    is_rhythm: bool = False


def _is_number_word(word: str) -> bool:
    return (
        word in _UNITS or word in _AGREEING_UNITS or bool(_WHOLE.match(word))
    )


def _plain_number(run: list[str]) -> int | None:
    """A small counting number: no scales, no subunits, no currency.

    Deliberately not [_amount_in], which knows about *elfu*, decimal
    subunits and the currency's digits — none of which mean anything in
    "twelve months". Sharing it would read "elfu kumi na mbili" as twelve
    thousand months.
    """
    total = 0
    seen = False
    for word in run:
        if word in _JOINERS:
            continue
        if _WHOLE.match(word):
            try:
                total += int(word.replace(",", "").replace(".", ""))
            except ValueError:
                return None
            seen = True
            continue
        value = _AGREEING_UNITS.get(word)
        if value is None:
            value = _UNITS.get(word)
        if value is None:
            return None
        total += value
        seen = True
    return total if seen else None


def _run_before(words: list[str], index: int) -> tuple[int, list[str]]:
    start = index
    while start > 0 and (
        _is_number_word(words[start - 1]) or words[start - 1] in _JOINERS
    ):
        start -= 1
    run = words[start:index]
    while run and run[0] in _JOINERS:
        start += 1
        run = run[1:]

    # A number sitting on a scale word belongs to the **amount**, not to
    # the span: in "laki nne mwezi huu" the *nne* multiplies the laki and
    # the month is a month, not four of them. Taking it read a four
    # hundred thousand shilling budget as one hundred thousand — quietly,
    # which is the worst shape this reader's bugs come in.
    if run and start > 0 and words[start - 1] in _SCALES:
        return index, []

    return start, run


def _run_after(words: list[str], index: int) -> tuple[int, list[str]]:
    end = index + 1
    while end < len(words) and (
        _is_number_word(words[end]) or words[end] in _JOINERS
    ):
        end += 1
    # A trailing joiner starts the next clause; it is not part of the
    # number. "miezi sita na gari" is six months, and then a car.
    while end - 1 > index and words[end - 1] in _JOINERS:
        end -= 1
    return end, words[index + 1 : end]


def _span_in(words: list[str]) -> _Span | None:
    """The first duration in the sentence, or None.

    English puts the count in front of the unit — *twelve months* — and
    Kiswahili puts it behind — *miezi kumi na mbili*. Which side to read
    is decided by the **unit word's** own language rather than by the
    sentence's, because a sentence mixing the two is the normal way to
    speak here and the unit is the half that never mixes.
    """
    for index, word in enumerate(words):
        per_day = _SPAN_DAYS.get(word)
        per_month = _SPAN_MONTHS.get(word)
        if per_day is None and per_month is None:
            continue
        if _qualified_month(words, index):
            # "mwezi huu" names a month; it is not a length of time.
            continue

        before_at, before = _run_before(words, index)
        after_at, after = _run_after(words, index)

        first, second = (
            (after, before) if word in _KISWAHILI_SPANS else (before, after)
        )
        count = _plain_number(first)
        if count is None:
            count = _plain_number(second)
        if count is None:
            # A unit with no number at all — "kwa mwezi", "a month".
            count = 1

        start = before_at if before else index
        end = after_at if after else index + 1

        is_rhythm = False
        while start > 0 and words[start - 1] in (_SPAN_LEAD | _REPETITION):
            start -= 1
            if words[start] in _REPETITION:
                is_rhythm = True

        return _Span(
            start=start,
            end=end,
            days=per_day * count if per_day else 0,
            months=per_month * count if per_month else 0,
            is_rhythm=is_rhythm,
        )

    return None


def _without(words: list[str], span: _Span | None) -> list[str]:
    if span is None:
        return list(words)
    return words[: span.start] + words[span.end :]


def _deadline_from(span: _Span | None, today: Date) -> Date | None:
    """The day a span points at, or None when it points at no day."""
    if span is None or span.is_rhythm:
        return None
    if span.months:
        # Whole months, clamped into the month they land in. The rule
        # lives in `recurrence` and is imported rather than repeated:
        # twelve months from 31 March is 31 March, and one month from
        # 31 January is 28 February and never 3 March.
        return recurrence.plus_months(today, span.months)
    if span.days:
        return today + timedelta(days=span.days)
    return None


def _qualified_month(words: list[str], index: int) -> bool:
    """Whether the word at `index` names a particular month.

    Shared by [_span_in] and [_month_in] rather than written twice: one
    of them deciding "mwezi huu" is a month while the other reads it as
    one month of duration is how the amount came apart.
    """
    if words[index] not in {"mwezi", "month", "miezi", "months"}:
        return False
    neighbours = {
        words[position]
        for position in (index - 1, index + 1)
        if 0 <= position < len(words)
    }
    return bool(neighbours & (_THIS_MONTH | _NEXT_MONTH))


def _month_in(words: list[str], today: Date) -> str | None:
    """A particular month, or None for a budget that stands every month.

    Only *this* month and *next* month are read. A named month would be
    a second date vocabulary for one extra sentence shape, and the form
    the user is about to confirm has a month picker on it.
    """
    for index in range(len(words)):
        if not _qualified_month(words, index):
            continue
        neighbours = {
            words[position]
            for position in (index - 1, index + 1)
            if 0 <= position < len(words)
        }
        if neighbours & _NEXT_MONTH:
            year, month = (
                (today.year + 1, 1)
                if today.month == 12
                else (today.year, today.month + 1)
            )
            return budgets.month_key(year, month)
        if neighbours & _THIS_MONTH:
            return budgets.month_key(today.year, today.month)
    return None


def _trimmed(words: list[str]) -> list[str]:
    """A name with the money and filler words taken off both ends.

    Both ends, and nothing in between. See [_NOT_A_NAME] for why that is
    the whole trick.
    """
    def filler(word: str) -> bool:
        return (
            word in _NOT_A_NAME
            or word in _UNITS
            or word in _AGREEING_UNITS
            or word in _HALVES
            # A deadline nobody could place is still a deadline rather
            # than part of the name: "save 2 million for a car,
            # eventually" is a goal called *car*. The word is asked about
            # through [DEADLINE] and must not also be read as the thing
            # being saved for.
            or word in _VAGUE_SPANS
            or bool(_WHOLE.match(word))
            or bool(_DECIMAL.match(word))
        )

    kept = list(words)
    while kept and filler(kept[0]):
        kept.pop(0)
    while kept and filler(kept[-1]):
        kept.pop()
    return kept


def _name_in(text: str, words: list[str]) -> str:
    """What the saving is for, in the user's own words.

    Taken from the sentence, never composed: the phrase after whichever
    purpose marker appears, or — when none does — whatever is left of the
    sentence once the money words are off its ends. "Save two hundred
    thousand" names nothing, and the honest answer to that is an empty
    string and a question, not a guess.

    The original text is used for the slicing rather than the tokens, so
    the capital letters and the apostrophe in "my sister's wedding"
    survive into a name the user is about to read.
    """
    spoken = " ".join(words)

    for marker in _PURPOSE:
        found = re.search(rf"(?:^|\s){re.escape(marker)}\s", spoken)
        if found is None:
            continue
        tail = _trimmed(spoken[found.end() :].split())
        if tail:
            return _as_spoken(text, tail)

    whole = _trimmed(words)
    return _as_spoken(text, whole) if whole else ""


def _as_spoken(text: str, tokens: list[str]) -> str:
    """The user's own capitals and punctuation back, where they can be found.

    The tokeniser lowercases and strips, which is right for matching and
    wrong for a field somebody is about to read. This looks the token run
    up in the original sentence and returns that slice; when it cannot be
    found — a hyphen the tokeniser split, say — the tokens are the honest
    fallback.
    """
    # Joined on any run of non-word characters rather than on whitespace:
    # the tokeniser turns "my sister's wedding" into three words, and a
    # whitespace-only join cannot match the apostrophe still sitting in
    # the sentence — so the name came back as "sister s wedding".
    pattern = r"\W+".join(re.escape(token) for token in tokens)
    found = re.search(pattern, text, flags=re.IGNORECASE)
    return found.group(0) if found else " ".join(tokens)


# --- a named day, how it was paid, and who it was paid to ----------------
#
# Release 2 Phase G. Three readings the directive asks for, and all three
# obey the ordering rule the span taught: **a run of words that is not the
# amount comes out of the words before the amount is read.**
#
# That is not tidiness. `_amount_in` sums every number group it finds, so
# "I spent 20,000 on lunch on 5 December" came back as **20,005
# shillings** -- measured, exactly as "two million for a car within 12
# months" once came back as 2,000,012. A date's day is a number like any
# other, and the only defence is to take it out first.


#: Month names in both languages, plus the abbreviations a recogniser
#: actually produces.
#:
#: "May" is also an English modal and "mei" is not, which is why a month
#: on its own is never enough: a transaction needs a **day** beside it and
#: a goal needs a deadline word or a year, so "I may have spent" names no
#: month at all.
_MONTHS = {
    "january": 1, "jan": 1, "januari": 1,
    "february": 2, "feb": 2, "februari": 2,
    "march": 3, "machi": 3,
    "april": 4, "apr": 4, "aprili": 4,
    "may": 5, "mei": 5,
    "june": 6, "jun": 6, "juni": 6,
    "july": 7, "jul": 7, "julai": 7,
    "august": 8, "aug": 8, "agosti": 8,
    "september": 9, "sep": 9, "sept": 9, "septemba": 9,
    "october": 10, "oct": 10, "oktoba": 10,
    "november": 11, "nov": 11, "novemba": 11,
    "december": 12, "dec": 12, "desemba": 12, "disemba": 12,
}

#: Words that may introduce a date without being part of it.
#:
#: "Tarehe" is the Kiswahili for *date* and is how a day is said here --
#: "tarehe 5 Desemba". The English ones are prepositions, which is why
#: they are only swallowed when a month actually follows.
_DATE_LEAD = frozenset({"on", "in", "mnamo", "tarehe", "siku", "the"})

#: One word that may sit between a day and its month without being part
#: of either. "The fifth **of** December" is how the date is actually
#: said in English, and without this the day was invisible -- the word
#: before the month was *of*, which is not a number.
_DATE_GLUE = frozenset({"of"})

#: Deadline markers, which is what lets a goal read a bare month.
_BY_WORDS = frozenset(
    {"by", "before", "until", "ifikapo", "hadi", "mpaka", "kufikia"}
)

#: "Next year", in the two shapes either language says it.
_NEXT_YEAR = (("next", "year"), ("mwaka", "ujao"))
_NEXT_YEAR_WORDS = frozenset({"mwakani"})

_ORDINAL = re.compile(r"^(\d{1,2})(st|nd|rd|th)$")


def _day_number(word: str) -> int | None:
    """A day of the month, written as digits or as an ordinal.

    Ordinals matter because a phone's recogniser writes a spoken numeral
    as a digit and adds the suffix -- "the fifth of December" comes back
    as "5th". They are invisible to `_WHOLE`, which is why they never
    polluted the amount and also why they were never read as a day.
    """
    ordinal = _ORDINAL.match(word)
    if ordinal is not None:
        value = int(ordinal.group(1))
        return value if 1 <= value <= 31 else None
    if not word.isdigit():
        return None
    value = int(word)
    return value if 1 <= value <= 31 else None


def _year_number(word: str) -> int | None:
    if not word.isdigit() or len(word) != 4:
        return None
    value = int(word)
    return value if 1900 <= value <= 2999 else None


@dataclass(slots=True)
class _Mention:
    """A named date in a sentence, and where it sat in the words."""

    start: int
    end: int
    month: int
    day: int | None = None
    year: int | None = None

    #: Whether the sentence said *next year* beside it.
    next_year: bool = False

    #: Whether a deadline word introduced it -- "by December".
    is_deadline: bool = False


def _mention_in(words: list[str]) -> _Mention | None:
    """The first named month in the sentence, with its day and year.

    Returns the mention whether or not it is usable, because *where* it
    sat is needed either way: a month nobody can place still has to come
    out of the words before the amount is read.
    """
    for index, word in enumerate(words):
        month = _MONTHS.get(word)
        if month is None:
            continue

        start = end = index
        day: int | None = None
        year: int | None = None

        # A day on either side: "5 December" and "December 5" are both
        # said, and which one depends on the speaker rather than on the
        # language.
        at = index - 1
        if at > 0 and words[at] in _DATE_GLUE:
            at -= 1
        before = words[at] if at >= 0 else ""
        after = words[index + 1] if index + 1 < len(words) else ""
        if at >= 0 and _day_number(before) is not None and _year_number(before) is None:
            day = _day_number(before)
            start = at
        elif _day_number(after) is not None and _year_number(after) is None:
            day = _day_number(after)
            end = index + 1

        # A year after whatever we have so far.
        if end + 1 < len(words) and _year_number(words[end + 1]) is not None:
            year = _year_number(words[end + 1])
            end += 1

        next_year = False
        following = words[end + 1 : end + 3]
        if following and following[0] in _NEXT_YEAR_WORDS:
            next_year = True
            end += 1
        elif tuple(following[:2]) in _NEXT_YEAR:
            next_year = True
            end += 2

        # The words that introduced it, so that removing the mention
        # removes all of it and leaves no dangling "on" or "by" to be
        # read as part of a name.
        is_deadline = False
        while start > 0 and (
            words[start - 1] in _DATE_LEAD
            or words[start - 1] in _BY_WORDS
            or words[start - 1] in _THIS_MONTH
            or words[start - 1] in _NEXT_MONTH
        ):
            start -= 1
            if words[start] in _BY_WORDS:
                is_deadline = True

        return _Mention(
            start=start,
            end=end + 1,
            month=month,
            day=day,
            year=year,
            next_year=next_year,
            is_deadline=is_deadline,
        )

    return None


def _past_date_from(mention: _Mention, today: Date) -> Date | None:
    """The day a transaction's named date points at, or None.

    A **day is required**: "in December" names a month and not a day, and
    this reader does not get to choose the 1st. It is marked for review
    instead, exactly as *last week* is.

    The year is the one that makes the date the most recent such day on
    or before today, because a transaction is something that already
    happened -- which is the same judgement `_date_in` has always made
    about a written date in the future.
    """
    if mention.day is None:
        return None
    year = mention.year or today.year
    try:
        when = Date(year, mention.month, mention.day)
    except ValueError:
        # The 31st of February. Refused rather than clamped: `recurrence`
        # clamps a *schedule* into its month because a schedule has to
        # land somewhere, and a misheard day has no such obligation.
        return None
    if mention.year is None and when > today:
        try:
            when = Date(year - 1, mention.month, mention.day)
        except ValueError:
            return None
    return when if when <= today else None


def _deadline_date_from(mention: _Mention, today: Date) -> Date | None:
    """The day a goal's named month points at.

    **The end of the month**, when no day was said. "By December" is a
    promise about a month, and the last day of it is the latest moment
    that promise is still kept -- proposing the 1st would hand somebody a
    deadline thirty days earlier than the one they said.

    *Next year* is read as the **calendar** year after this one rather
    than as a year added to whatever was resolved. Said in December,
    "December next year" has to mean next December and not the one after
    it; said in December, "Juni mwakani" has to mean the coming June and
    not the one after that. Only an absolute reading gets both right.
    """
    if mention.next_year:
        year = today.year + 1
    elif mention.year is not None:
        year = mention.year
    else:
        year = today.year

    def on(in_year: int) -> Date | None:
        day = mention.day or _last_day_of(in_year, mention.month)
        try:
            return Date(in_year, mention.month, day)
        except ValueError:
            return None

    when = on(year)
    if when is None:
        return None

    # A deadline that has already passed is a misheard year, not a plan --
    # the mirror of the rule a transaction's date obeys. Rolled forward
    # only when the sentence did not name a year itself.
    if when <= today and mention.year is None and not mention.next_year:
        when = on(year + 1)
        if when is None:
            return None
    return when if when > today else None


def _last_day_of(year: int, month: int) -> int:
    return calendar.monthrange(year, month)[1]


# --- how it was paid ------------------------------------------------------

#: What each word says about how money moved.
#:
#: The values are `payments.IDS`, and the provider is deliberately not one
#: of them: M-Pesa is mobile money and NMB is a bank, and which company it
#: was is a **merchant**. A method people can filter by needs to be a
#: closed list; the name of the thing they paid through does not.
_METHOD_WORDS = {
    "cash": "cash",
    "taslimu": "cash",
    "mpesa": "mobile",
    "tigopesa": "mobile",
    "halopesa": "mobile",
    "airtel": "mobile",
    "mixx": "mobile",
    "card": "card",
    "kadi": "card",
    "visa": "card",
    "mastercard": "card",
    "benki": "bank",
    "bank": "bank",
    "transfer": "bank",
    "uhamisho": "bank",
}

#: Two-word spellings, matched before the single words.
#:
#: "M-Pesa" tokenises to `m` + `pesa`, which neither half can be read on
#: its own -- `pesa` is simply *money*.
_METHOD_PHRASES = {
    ("m", "pesa"): "mobile",
    ("tigo", "pesa"): "mobile",
    ("halo", "pesa"): "mobile",
    ("airtel", "money"): "mobile",
    ("mobile", "money"): "mobile",
    ("pesa", "taslimu"): "cash",
    ("fedha", "taslimu"): "cash",
    ("bank", "transfer"): "bank",
    ("benki", "uhamisho"): "bank",
}

#: Words that may introduce a payment method.
_METHOD_LEAD = frozenset(
    {"by", "via", "through", "using", "with", "kwa", "kupitia", "na"}
)

#: Skipped between the marker and the method -- "using **my** card".
_METHOD_FILLER = frozenset({"my", "the", "a", "an", "yangu", "wangu", "ya"})

#: The methods that are only a method when something introduced them.
#:
#: This is the whole of risk **R112**, and it was a live defect. `bank`,
#: `benki`, `transfer` and `uhamisho` already mean something in this
#: reader: `transfer` is in `_MOVED` and `bank` is in `_HOLDINGS`, which
#: together are how "nimetoa benki elfu hamsini" is recognised as a
#: withdrawal rather than filed as spending. So **"I paid 80,000 for
#: electricity by bank transfer" lost both its type and its category** --
#: `_is_transfer` fired on the word *transfer*, which blanks the kind and
#: then refuses to infer a category, and the user was handed an empty
#: record for the commonest way there is to pay a utility bill.
#:
#: Requiring a marker separates the two readings by the only thing that
#: actually distinguishes them: in "by bank transfer" the words say *how*,
#: and in "nimetoa benki" they say *from where*.
_METHOD_NEEDS_LEAD = frozenset({"bank", "benki", "transfer", "uhamisho"})


@dataclass(slots=True)
class _Paid:
    """How money moved, and the words that said so."""

    start: int
    end: int
    method: str


def _method_in(words: list[str]) -> _Paid | None:
    """How this was paid, or None when the sentence did not say.

    A closed vocabulary, so unlike a merchant this is either recognised
    or absent -- there is nothing here to be unsure about.
    """
    index = 0
    while index < len(words):
        phrase = tuple(words[index : index + 2])
        found = _METHOD_PHRASES.get(phrase)
        width = 2
        if found is None:
            found = _METHOD_WORDS.get(words[index])
            width = 1
        if found is None:
            index += 1
            continue

        start = index
        lead = False
        while start > 0 and words[start - 1] in _METHOD_FILLER:
            start -= 1
        if start > 0 and words[start - 1] in _METHOD_LEAD:
            start -= 1
            lead = True
        else:
            # No marker: the filler we walked back over belongs to
            # whatever came before, not to this.
            start = index

        if not lead and any(
            word in _METHOD_NEEDS_LEAD for word in words[index : index + width]
        ):
            index += width
            continue

        return _Paid(start=start, end=index + width, method=found)

    return None


# --- who it was paid to ---------------------------------------------------

#: Words that may introduce a merchant or a recipient.
#:
#: **"Kwa" is here because the capital letter is**, which is the second
#: thing R113's measurement settled. It was excluded while this read a
#: bare word list, and for a good reason: it marks a purpose, a method and
#: a rate as well as a place -- "kwa chakula", "kwa M-Pesa", "kwa mwezi".
#: A capital letter separates those four without a list, because none of
#: *chakula*, *mwezi* or *taslimu* is ever capitalised in the middle of a
#: sentence and *Tanesco* is. Measured: adding it gained two Kiswahili
#: sentences and invented nothing.
_MERCHANT_LEAD = frozenset(
    {"at", "from", "to", "kwa", "kwenye", "kutoka", "dukani"}
)

#: How far past the marker a name may start.
#:
#: The words it steps over are the common noun that introduces a name
#: rather than being it -- "my **sister** Neema", "**dada yangu** Neema".
#: Measured on the corpus rather than chosen: one scores 37 of 40, two
#: scores **38**, and three scores 38 as well, so two is where it stops
#: paying.
#:
#: It may only step over words that belong to nothing else. A claimed word
#: ends the search, which is what stops the scan reaching past a category
#: or a date to find a capital letter somewhere else in the sentence.
MERCHANT_LOOKAHEAD = 2

#: Words that end a merchant's name without being part of it.
#:
#: `_PURPOSE`'s markers, mostly, and they matter because a merchant and
#: a purpose sit next to each other in the sentence shape people use:
#: "I paid 20,000 **to** Dr Mushi **for** medicine" named the merchant
#: *Dr Mushi for* until these were here. Separate from `_NOT_A_NAME`,
#: which is a goal's list and is trimmed from a phrase's edges rather
#: than used to stop one.
_MERCHANT_STOP = frozenset({"for", "towards", "ajili", "then", "so"})

#: How many words of a name are taken. Three is a shop's name -- "Shoppers
#: Supermarket Mikocheni" -- and four is a clause.
MAX_MERCHANT_WORDS = 3


def _claimed(word: str) -> bool:
    """Whether some other reading already owns this word.

    A merchant is what is **left**, which is the only safe way to pull a
    proper noun out of a lowercased transcript: the recogniser throws the
    capital letters away, so nothing about the word itself says it is a
    name. Everything this reader can recognise is therefore excluded
    first, and a name is a word that survived.
    """
    return (
        word in _SPENT
        or word in _RECEIVED
        or word in _MOVED
        or word in _MOVED_VERBS
        or word in _HOLDINGS
        or word in _CATEGORY_WORDS
        or word in _CURRENCY_WORDS
        or word in _METHOD_WORDS
        or word in _METHOD_LEAD
        or word in _MERCHANT_LEAD
        or word in _MONTHS
        or word in _DATE_LEAD
        or word in _BY_WORDS
        or word in _DAYS_AGO
        or word in _VAGUE_DATES
        or word in _SCALES
        or word in _UNITS
        or word in _AGREEING_UNITS
        or word in _JOINERS
        or word in _HALVES
        or word in _ARTICLES
        or word in _SPAN_DAYS
        or word in _SPAN_MONTHS
        or word in _REPETITION
        or word in _NOT_A_NAME
        or word in _MERCHANT_STOP
        or _day_number(word) is not None
        or bool(_WHOLE.match(word))
        or bool(_DECIMAL.match(word))
        or bool(_ISO_DATE.match(word))
    )


#: Kiswahili's associative particles — "duka **la** Kariakoo", "shule
#: **ya** Mlimani", "mama **wa** Neema".
#:
#: They carry no meaning of their own: they join a common noun to a name,
#: which is the construction risk **R114** named. Deliberately Kiswahili
#: only — English's *of* is left out, and it is what still stops "at the
#: end **of** the month" from reaching a capital letter further along.
_GENITIVE = frozenset({"la", "ya", "wa", "za", "cha", "vya"})


def _steppable(words: list[str], position: int) -> bool:
    """Whether the scan for a name may step over the word here.

    The rule is **not** "step over anything": reaching past a word that
    means something is how a scan finds a capital letter belonging to a
    different clause, which is the defect the capital rule exists to
    prevent.

    So a word may be stepped over when it belongs to nothing else, or
    when it is part of the associative construction — an associative
    particle, or the noun immediately in front of one. That shape is
    `<noun> ya <Name>` and nothing else, which is why this asks about the
    **next** word rather than loosening [_claimed].

    R114 was the two sentences this fixes: *duka la Kariakoo* was blocked
    by `la`, which the name trimmer claims, and *shule ya Mlimani* by
    `shule`, which the education category claims. Measured: 38 of 40 to
    **40 of 40**, with nothing invented either way.
    """
    if not _claimed(words[position]):
        return True
    if words[position] in _GENITIVE:
        return True
    following = words[position + 1] if position + 1 < len(words) else ""
    return following in _GENITIVE


def _merchant_in(text: str, words: list[str], cased: list[str]) -> str:
    """Who the money went to or came from, in the user's own words.

    Never invented, and never guessed from the sentence as a whole: a
    merchant is read **only** after a marker that says a name is coming,
    from a word the speaker **capitalised**, and only from words no other
    reading claimed.

    This is the goal name's problem again (decision D402) and it gets the
    goal name's answer: what is found is reported as *placed* rather than
    as certain, and silence produces an empty string rather than a guess.
    The difference is that a goal has to have a name and a transaction
    does not, so there is nothing to ask about here -- a merchant nobody
    mentioned is simply a transaction with no merchant.

    ## Why a capital letter, which is risk R113 answered

    A word list cannot separate a name from a noun, and the first
    measurement of this reader said so: forty sentences, and **five** of
    them produced a merchant where the speaker had named none -- *end*
    from "at the end of the month", *time* from "from time to time",
    *work*, *town*, *nyumbani*. All five are a marker followed by a
    common noun, which is the one shape a stop-list can never finish
    enumerating.

    Capitalisation is the only thing in the text that actually marks a
    proper noun, and it is **the speaker's**, not this reader's: a
    recogniser capitalises what it heard as a name. The trade is
    deliberate and asymmetric -- where the capital is absent this reads
    **no merchant**, which is what most sentences produce anyway, rather
    than a shop called *end*. A wrong name is a record somebody saves
    without noticing; an empty optional field is not.

    The measurement went 30 exact to **38 of 40, with none invented, none
    wrong and none approximate**. `docs/RELEASE_2_PHASE_G.md` §11 has the
    table and the two it still misses.
    """
    # [cased] is [words] with the capitals kept, and the **caller** is
    # responsible for having removed the same slices from both — see
    # `_Opening.cased` for the defect that taught this. Defended rather
    # than asserted, because the cost of being wrong is reading a capital
    # off the wrong word and the safe answer is no name at all.
    if len(cased) != len(words):
        return ""

    def is_name(position: int) -> bool:
        return cased[position][:1].isupper() and not _claimed(words[position])

    for index, word in enumerate(words):
        if word not in _MERCHANT_LEAD:
            continue

        start = index + 1
        while start < len(words) and words[start] in _METHOD_FILLER:
            start += 1

        # A name may start a word or two past the marker -- "my **sister**
        # Neema", "**duka la** Kariakoo" -- but the word it starts at is
        # capitalised, and the words stepped over have to earn it.
        begin = next(
            (
                position
                for position in range(
                    start, min(start + MERCHANT_LOOKAHEAD + 1, len(words))
                )
                if is_name(position)
                and all(
                    _steppable(words, earlier)
                    for earlier in range(start, position)
                )
            ),
            None,
        )
        if begin is None:
            continue

        taken: list[str] = []
        position = begin
        while (
            position < len(words)
            and len(taken) < MAX_MERCHANT_WORDS
            and is_name(position)
        ):
            taken.append(words[position])
            position += 1
        if taken:
            return _as_spoken(text, taken)
    return ""


def extract_budget(
    transcription: str,
    *,
    today: Date,
    language: str | None = None,
    currency: str | None = None,
) -> BudgetExtraction:
    """Read one sentence about a limit. Saves nothing.

    A budget covers expenses only, so there is no side of the ledger to
    work out — which makes this the simplest of the three readers: an
    amount, an expense category, and whether a particular month was
    named.

    An account's **own** categories are not reachable from here and that
    is deliberate (risk R106): a custom category has no keywords, so this
    can only ever produce a system id. The picker on the review screen is
    where somebody's own category is chosen, by name.
    """
    opening = _opening(transcription, language, currency)
    words = opening.words

    # Before the amount: a span is numbers, and the amount reader adds
    # the number groups it finds.
    span = _span_in(words)
    money_words = _without(words, span)

    amount = _amount_in(money_words, opening.currency)
    if amount is None or amount <= 0:
        amount = None
        opening.uncertain.add(AMOUNT)

    match = _category_in(money_words, catalogue.EXPENSE)
    kind = budgets.CATEGORY
    if _is_overall(words):
        # Said in so many words. An overall budget has no category and
        # nothing to ask about.
        kind = budgets.OVERALL
        match = None
    elif match is None:
        opening.uncertain.add(CATEGORY)

    return BudgetExtraction(
        transcription=opening.text,
        language=opening.language,
        kind=kind,
        amount=amount,
        currency=opening.currency,
        category=match[0] if match else None,
        month=_month_in(words, today),
        uncertain=frozenset(opening.uncertain),
        warnings=tuple(dict.fromkeys(opening.warnings)),
    )


#: Said of a budget that covers everything rather than one category.
_OVERALL_WORDS = frozenset({"overall", "total", "jumla", "yote", "kuu"})


def _is_overall(words: list[str]) -> bool:
    return any(word in _OVERALL_WORDS for word in words)


def extract_goal(
    transcription: str,
    *,
    today: Date,
    language: str | None = None,
    currency: str | None = None,
) -> GoalExtraction:
    """Read one sentence about something being saved for. Saves nothing.

    See [GoalExtraction] for what the three fields are and why the name
    is the weak one.
    """
    opening = _opening(transcription, language, currency)
    words = opening.words

    # A named month comes out for the same two reasons the span does: a
    # day beside it is a number the amount reader would add in, and the
    # words have to be gone before the **name** is read. "2 million for
    # my holiday next June" was named *holiday next June* until this was
    # here, which is a goal called the wrong thing rather than a goal
    # with no deadline.
    #
    # **Before the span, and that order is load-bearing.** `year` is a
    # span unit worth twelve months, so `_span_in` claimed the *next
    # year* in "by December next year" as a twelve-month duration and
    # left the month behind with nothing to qualify it -- which read as
    # the December of **this** year. Measured: 2026-12-31 for a sentence
    # that means 2027.
    mention = _mention_in(words)
    unnamed = (
        words[: mention.start] + words[mention.end :]
        if mention is not None
        else list(words)
    )

    span = _span_in(unnamed)
    money_words = _without(unnamed, span)

    target = _amount_in(money_words, opening.currency)
    if target is None or target <= 0:
        target = None
        opening.uncertain.add(TARGET)

    name = _name_in(opening.text, money_words)
    if not name:
        opening.uncertain.add(NAME)
    elif len(name) > savings.MAX_NAME:
        # Cut rather than refused, and marked because of the cut. Handing
        # back a name the goals endpoint would reject is the one thing a
        # review screen cannot recover from: the user confirms what they
        # were shown, and the save then fails for a reason nothing on
        # screen ever named.
        name = name[: savings.MAX_NAME].rstrip()
        opening.uncertain.add(NAME)
    # A name that was found is **not** marked uncertain. It is reported
    # as *placed* — `confidence_for`'s middle level, and the accurate
    # description of a phrase lifted out of free speech. Marking it would
    # make `is_ready` false for every goal there could ever be, which is
    # a property no client could use for anything.

    # A span and a named month are two ways of saying the same thing --
    # *within six months*, *by June* -- and a sentence carries one or the
    # other. The named month wins where both appear, because it is the
    # more specific of the two.
    deadline = (
        _deadline_date_from(mention, today)
        if mention is not None
        else _deadline_from(span, today)
    )
    if deadline is not None and deadline.year > today.year + savings.MAX_YEARS_AHEAD:
        # Same rule as the name: `savings._valid_target_date` refuses
        # this, so the reader must not be the thing that proposes it.
        deadline = None
        opening.uncertain.add(DEADLINE)
        opening.warnings.append(
            refusals.written("voice.deadline.too_far", opening.language)
        )
    elif deadline is None and (
        mention is not None or _says_a_vague_deadline(words, span)
    ):
        # A month that was named and could not be placed is a spoken
        # deadline like any other: marked, never silently dropped.
        opening.uncertain.add(DEADLINE)

    return GoalExtraction(
        transcription=opening.text,
        language=opening.language,
        name=name,
        target=target,
        currency=opening.currency,
        target_date=deadline.isoformat() if deadline else None,
        uncertain=frozenset(opening.uncertain),
        warnings=tuple(dict.fromkeys(opening.warnings)),
    )


def _says_a_vague_deadline(words: list[str], span: _Span | None) -> bool:
    """Whether a deadline was spoken that could not be placed.

    Silence is not uncertainty here — a goal with no date is a goal all
    the same. A *rhythm* is not uncertainty either: "50,000 every month"
    says how much and how often, and nothing at all about when it ends.
    """
    if span is not None and span.is_rhythm:
        return False
    return any(word in _VAGUE_SPANS for word in words)

# --- turning an extraction into fields a client can show ------------------


#: One field, one question, whatever the sentence was about. A budget's
#: amount is a limit and a transaction's is a payment, and the question
#: is the same question — *we could not identify the amount* — so the
#: catalogue is not split three ways to say it three times.
_ASKED = {
    TYPE: "voice.ask.type",
    AMOUNT: "voice.ask.amount",
    CATEGORY: "voice.ask.category",
    DATE: "voice.ask.date",
    CURRENCY: "voice.ask.currency",
    NAME: "voice.ask.name",
    TARGET: "voice.ask.target",
    DEADLINE: "voice.ask.deadline",
    MONTH: "voice.ask.month",
}


def questions_for(
    extraction: Extraction | BudgetExtraction | GoalExtraction,
) -> dict[str, str]:
    """What to ask the user about, in their terms.

    Never "low confidence" or "parse failure": the user did nothing
    wrong, and the app is the one that did not understand.

    Asked in the language the sentence was *spoken* in, which the
    extraction already knows. Someone who said it in Kiswahili should
    be asked about it in Kiswahili, whatever the app's setting says.

    One function for all three shapes. It reads nothing but `uncertain`
    and `language`, which all three carry — a second copy of it per shape
    would be three places for a question to go missing from.
    """
    return {
        name: refusals.written(_ASKED[name], extraction.language)
        for name in sorted(extraction.uncertain)
        if name in _ASKED
    }
