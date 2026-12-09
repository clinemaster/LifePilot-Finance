"""What a tag is, and what two tags being the same means.

Framework-free, decision D67. The whole of tagging is one question nobody
agrees about — *is `Work` the same tag as `work`?* — and this module answers
it in one place so the answer cannot differ between the create path, the
filter path and the list.

## The answer: yes, and the first spelling wins

Matching is on the **folded** form, so `Work`, `work` and ` WORK ` are one
tag. What is *shown* is the spelling it was first created with, because
somebody who typed `NSSF` meant `NSSF` and a feature that redisplayed it as
`nssf` would look broken.

That is why a tag row holds both: `name` as typed, `folded` for matching and
for the uniqueness constraint.

## Kiswahili and case folding

`str.casefold()` rather than `str.lower()`, because casefolding is the
operation defined for comparison and lowering is the one defined for
display. For English and Kiswahili the two agree — neither has a ß or a
dotted İ — so this costs nothing and is right if a third language arrives.
"""

from __future__ import annotations

from collections.abc import Iterable

from . import limits

#: What a tag may not be, whatever somebody types.
#:
#: A comma because clients split lists on it, and a `#` because a tag shown
#: as `#work` would then be stored as `##work` the second time somebody
#: typed it. Both are stripped rather than refused: a refusal here would be
#: pedantry about punctuation.
STRIPPED = ",#"


def normalise(name: object) -> str:
    """One tag, as it should be stored and shown.

    Whitespace collapsed, the punctuation above removed, trimmed to the
    length ceiling. Returns `""` for anything that was only punctuation,
    which the caller drops.
    """
    text = str(name or "")
    for character in STRIPPED:
        text = text.replace(character, " ")
    return " ".join(text.split())[: limits.MAX_TAG_LENGTH]


def fold(name: object) -> str:
    """The form two tags are the same in. See the module docstring."""
    return normalise(name).casefold()


def clean(names: Iterable[object]) -> list[str]:
    """A list of tags as submitted, cleaned into what should be stored.

    Normalised, blanks dropped, duplicates removed **by their folded form**
    so `Work` and `work` in the same list become one tag, and the first
    spelling kept. Truncated to [limits.MAX_TAGS_PER_NOTE] — truncated
    rather than refused, because a client that sends eleven has a UI
    problem and the person typing has a note to save.
    """
    kept: list[str] = []
    seen: set[str] = set()

    for name in names:
        tag = normalise(name)
        if not tag:
            continue
        key = tag.casefold()
        if key in seen:
            continue
        seen.add(key)
        kept.append(tag)
        if len(kept) >= limits.MAX_TAGS_PER_NOTE:
            break

    return kept


def is_too_many(names: Iterable[object]) -> bool:
    """Whether a submitted list held more real tags than are allowed.

    [clean] truncates silently, which is right for the save; this is how a
    caller can say so if it would rather refuse. Nothing uses it to refuse
    yet — it exists so that the choice is visible rather than hidden inside
    the truncation.
    """
    distinct = {fold(name) for name in names if normalise(name)}
    return len(distinct) > limits.MAX_TAGS_PER_NOTE
