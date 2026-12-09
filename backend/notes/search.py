"""Turning what somebody typed into terms, and nothing more than that.

Framework-free, decision D67 — which here is less about testing and more
about where the rule is allowed to live. This module decides **what the
words are**; the ORM decides how to match them. Keeping the two apart is
what makes the matching rule statable in one sentence:

> every term must appear, in the title or in the body.

## Why AND and not OR

*"A second search word narrows"* is the acceptance gate for this stage, and
it is the only behaviour a person expects: typing a second word is what
somebody does when the first gave too much back. OR-ing would hand them
*more* results for typing more, which reads as the feature being broken.

## Why no stemming, no ranking, no full-text index

Three reasons, in order of weight.

1. **Two engines.** PostgreSQL has `tsvector`, SQLite has FTS5, and neither
   is the other. Rule 4's "same engine, same SQL" would be broken by a
   search that only narrows properly on the server. `LIKE` over two columns
   is the same answer on both, which is the gate's "on **both** engines".
2. **Two languages.** English stemming applied to Kiswahili is worse than
   none: *mkutano* and *mikutano* are one word to a reader and two to an
   English stemmer, which would hide the second while claiming to help.
3. **Scale.** A person's notes are hundreds of rows, not millions. A
   sequential `LIKE` over a few hundred short texts is nothing, and the
   index this does not need is the index nobody has to migrate.

If this ever stops being true, the replacement is a `tsvector` column on
PostgreSQL with `LIKE` kept for SQLite — which is a `dialect.py`-shaped
problem, and the reason the matching is not written into this module.

## Case

`icontains` on PostgreSQL is `ILIKE` and is locale-aware; on SQLite it is
`LIKE`, which folds ASCII only. English and Kiswahili are both ASCII, so
the two engines agree about every word this product will be asked to find.
A language with diacritics would find them disagreeing, and that is a note
in `docs/NOTES.md` rather than a silent difference.
"""

from __future__ import annotations

from . import limits


def terms(query: object) -> list[str]:
    """The words to require, from whatever was typed.

    Split on whitespace, blanks dropped, duplicates removed by case, and
    capped at [limits.MAX_SEARCH_TERMS]. Order is kept, because the first
    words are the ones somebody meant most.

    Nothing is stripped out of a term: a search for `%` finds a literal
    percent, because Django escapes `LIKE` wildcards itself. A search that
    quietly dropped punctuation would be unable to find
    `invoice #40/2026`.
    """
    kept: list[str] = []
    seen: set[str] = set()

    for word in str(query or "").split():
        folded = word.casefold()
        if folded in seen:
            continue
        seen.add(folded)
        kept.append(word)
        if len(kept) >= limits.MAX_SEARCH_TERMS:
            break

    return kept


def matches(term: str, *fields: object) -> bool:
    """Whether one term appears in any of [fields].

    The predicate the ORM's `Q` objects stand for, written once so a test
    can check the *rule* without a database — and so that anybody reading
    the query can see what it is meant to mean.
    """
    needle = str(term).casefold()
    return any(needle in str(field or "").casefold() for field in fields)


def all_match(query: object, *fields: object) -> bool:
    """Whether **every** term appears somewhere in [fields].

    An empty query matches everything, which is what a list with no search
    is.
    """
    return all(matches(term, *fields) for term in terms(query))
