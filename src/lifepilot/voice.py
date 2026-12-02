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

import re
from dataclasses import dataclass
from datetime import date as Date
from datetime import timedelta

from . import categories as catalogue
from . import currencies
from . import refusals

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

HIGH = "high"
MEDIUM = "medium"
LOW = "low"

#: Long enough for any sentence about one transaction, short enough that
#: a runaway client cannot post a book. Enforced at the edge as well.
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
        """How sure this is about one field, in three words.

        Three levels rather than a score: a percentage invites a user to
        reason about a number the reader cannot really justify, and what
        they actually need to know is whether to look at this field.
        """
        if name in self.uncertain:
            return LOW
        if name == CATEGORY and self.category == "other":
            # Placed, but only because nothing else fitted.
            return MEDIUM
        return HIGH

    @property
    def overall_confidence(self) -> str:
        if {TYPE, AMOUNT} & self.uncertain:
            return LOW
        if self.uncertain:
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
    text = (transcription or "").strip()
    if not text:
        raise InvalidTranscription("transcription", "transcription.blank")
    if len(text) > MAX_TRANSCRIPTION:
        raise InvalidTranscription(
            "transcription", "transcription.too_long", limit=MAX_TRANSCRIPTION
        )

    words = _tokenise(text)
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

    kind = _kind_of(words)

    moved = _is_transfer(words)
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

    amount = _amount_in(words, code)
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
        match, kind = _category_either_side(words)
    else:
        match = _category_in(words, kind)

    if kind is None:
        uncertain.add(TYPE)
    if match is None:
        uncertain.add(CATEGORY)

    when = _date_in(words, today)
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
        uncertain=frozenset(uncertain),
        warnings=tuple(warnings),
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
    cleaned = re.sub(r"[^0-9a-z,.\- ]+", " ", text.lower())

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
            close_pending()
            major += acc + written[0]
            subunits += written[1]
            acc = 0
            saw_number = True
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
                # A second bare scale means the first stood alone.
                if pending is not None:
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
    # Bills
    "umeme": "bills",
    "electricity": "bills",
    "maji": "bills",
    "water": "bills",
    "luku": "bills",
    "bill": "bills",
    "bills": "bills",
    "bili": "bills",
    "internet": "bills",
    "vocha": "bills",
    "airtime": "bills",
    "bundle": "bills",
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
    "business": "business",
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


# --- turning an extraction into fields a client can show ------------------


def questions_for(extraction: Extraction) -> dict[str, str]:
    """What to ask the user about, in their terms.

    Never "low confidence" or "parse failure": the user did nothing
    wrong, and the app is the one that did not understand.

    Asked in the language the sentence was *spoken* in, which the
    extraction already knows. Someone who said it in Kiswahili should
    be asked about it in Kiswahili, whatever the app's setting says.
    """
    asked = {
        TYPE: "voice.ask.type",
        AMOUNT: "voice.ask.amount",
        CATEGORY: "voice.ask.category",
        DATE: "voice.ask.date",
        CURRENCY: "voice.ask.currency",
    }
    return {
        name: refusals.written(asked[name], extraction.language)
        for name in sorted(extraction.uncertain)
        if name in asked
    }
