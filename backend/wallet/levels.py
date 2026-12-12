"""The level of education a certificate was awarded at.

Phase 2 close-out. A wallet holds more than one certificate — a Form IV
result slip, a diploma, a degree — and until this they were all
`academic_certificate` and read identically in the list. The owner could
tell them apart only by whatever they had typed as a title.

## Why a field and not seven kinds

Seven more kinds was the first attempt and is in the history. It works,
needs no migration, and makes each document self-describing — and it put
**sixteen entries** in a picker that somebody scrolls on a phone to file
a passport.

A level is not a kind of document; it is a property of one. The wallet
already has the shape for that: `issuing_authority`, `issued_on` and
`expires_on` are optional attributes that mean something for some kinds
and nothing for others, and none of them is enforced against the kind.
This is the fourth, and it follows the same rule — **optional, and not
policed against `kind`** — because a level is as plausible on a
professional certificate as on an academic one, and a server that
refused one would be guessing at the owner's filing.

## A closed enum in code, not a lookup table

The same reasons as `kinds.py`: the set ships with the application, it is
the same on the server and in the app, and it has to be **localizable**,
which a database string is not.

Unlike `kinds.py` there is no `GET` endpoint for these. The app ships its
own copy for the picker, and the document payload carries
`education_level_label` so a level added by a **newer** server still
reads as words rather than as an id. `tests/test_api_documents.py` holds
the two lists equal — ids, order, and both languages — exactly as it does
for kinds.

## Extending it

Add a tuple below in both languages, add the matching key to both ARBs
and to `education_levels.dart`, and that test will tell you if you missed
one. A level is never removed, for `kinds.py`'s reason: a document filed
under one would be left pointing at a label nothing can produce, and
`label_for` falls back to the stored id rather than failing.
"""

from __future__ import annotations

from dataclasses import dataclass

from lifepilot.wording import ENGLISH, SWAHILI


@dataclass(frozen=True, slots=True)
class Level:
    """One level of education, and what to call it in each language."""

    id: str
    labels: dict[str, str]

    def label(self, language: str) -> str:
        """The name of this level, for a reader of [language]."""
        return self.labels.get(language, self.labels[ENGLISH])


def _level(identifier: str, english: str, swahili: str) -> Level:
    return Level(identifier, {ENGLISH: english, SWAHILI: swahili})


#: Every level, in the order somebody climbs them.
#:
#: Ordered by progression rather than by frequency, which is the opposite
#: of `kinds.ALL` and right for the same reason that one is not: a list of
#: education levels out of order reads as a mistake, where a list of
#: document kinds in alphabetical order reads as a filing cabinet.
#:
#: Tanzanian names in both languages — PSLE, CSEE and ACSEE are what the
#: certificates themselves say, so they are in the English label rather
#: than explained beside it.
ALL: tuple[Level, ...] = (
    _level("primary", "Primary school (PSLE)", "Elimu ya msingi (PSLE)"),
    _level(
        "secondary",
        "Secondary, Form IV (CSEE)",
        "Sekondari, Kidato cha Nne (CSEE)",
    ),
    _level(
        "advanced",
        "Advanced, Form VI (ACSEE)",
        "Sekondari ya juu, Kidato cha Sita (ACSEE)",
    ),
    _level("diploma", "Diploma", "Stashahada"),
    _level("bachelor", "Bachelor degree", "Shahada ya kwanza"),
    _level("masters", "Masters degree", "Shahada ya uzamili"),
    _level("doctorate", "Doctorate (PhD)", "Shahada ya uzamivu (PhD)"),
)

#: What an unset level is. Not a member of `ALL`: *no level* is the
#: ordinary state of almost every document in a wallet, and a list that
#: offered "None" as a level would be offering it on a passport.
UNSET = ""

IDS: tuple[str, ...] = tuple(level.id for level in ALL)

_BY_ID = {level.id: level for level in ALL}


def find(identifier: str | None) -> Level | None:
    """The level with this id, or None."""
    if not identifier:
        return None
    return _BY_ID.get(identifier.strip().lower())


def is_valid(identifier: str | None) -> bool:
    """Whether [identifier] names a level. The empty string does not.

    Callers that accept *no level* check for blank themselves, because
    the two answers mean different things: one is "they did not say" and
    the other is "they said something this server does not know".
    """
    return find(identifier) is not None


def label_for(identifier: str | None, language: str) -> str:
    """A label for [identifier], or empty when there is no level.

    A level this server does not know falls back to the id made readable,
    for `kinds.label_for`'s reason: *"Ordinary degree" read as "Ordinary
    degree" is better than nothing at all*, and a document filed before a
    level was renamed still says something.
    """
    if not identifier:
        return ""

    level = find(identifier)
    if level is not None:
        return level.label(language)

    readable = identifier.strip().replace("_", " ").replace("-", " ")
    return readable[:1].upper() + readable[1:]
