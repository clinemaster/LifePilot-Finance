"""The kinds of document a wallet holds.

## A closed enum in code, not a lookup table

The same shape as `lifepilot.categories`, for the same two reasons, and
`RELEASE_1_PHASE_1_REVIEW.md` §7.3 asks for it explicitly: the set ships with
the application and is the same on the server and in the app, and **it has to
be localizable**, which a database string is not. A `document_kind` table
would mean a migration to add a kind, per-account rows that can diverge, and
a label that exists in one language.

So: a tuple here, served by `GET /api/v1/document-kinds/` with the label
already in the reader's language, exactly as `/categories/` serves the
transaction categories.

## Framework-free, deliberately

No Django import, so the rules about what a kind *is* can be unit-tested
without a database — decision D67's division: the Django app holds custody of
the bytes, and modules like this one hold the rules.

## Extending it

Add a tuple below, in **both** languages, and nothing else *on this side*:
the API serves whatever is here. The app keeps its own copy so that a
build with no server still has a picker in the reader's language, and
`tests/test_api_documents.py` fails the build when the two sets, their
order, or any label in either language differ — so "and nothing else"
means one file here and four in `mobile/` — both ARBs,
`document_kind_labels.dart` and the icon map — held together by that
test and by an icon map that falls back rather than fails.
`ALL` and `document_kind_labels.dart`'s `ids` must stay in the same
order, because both are picker order. `tests/test_wallet.py` fails on a kind whose Kiswahili is
missing, blank, or a copy of the English — the same property
`tests/test_phrases.py` holds for the CLI's words and
`test/l10n/translations_test.dart` holds for the app's.

A kind is never removed. A document already filed under one would be left
pointing at a label nothing can produce, and `label_for` falls back to the
stored id rather than failing — which is a kindness to the reader and not an
excuse to delete.
"""

from __future__ import annotations

from dataclasses import dataclass

from lifepilot.wording import ENGLISH, SWAHILI


@dataclass(frozen=True, slots=True)
class Kind:
    """One kind of document, and what to call it in each language."""

    id: str
    labels: dict[str, str]

    def label(self, language: str | None) -> str:
        """The name of this kind, for a reader of [language]."""
        tongue = language if language in (ENGLISH, SWAHILI) else ENGLISH
        return self.labels.get(tongue, self.labels[ENGLISH])


def _kind(identifier: str, english: str, swahili: str) -> Kind:
    return Kind(identifier, {ENGLISH: english, SWAHILI: swahili})


#: Every kind, in the order a picker should show them.
#:
#: Ordered by how often a Tanzanian wallet is likely to hold one rather than
#: alphabetically: a national ID and an NSSF card come first because almost
#: everybody has both, and `other` is last because a list that ends in
#: "Other" reads as a list somebody finished.
ALL: tuple[Kind, ...] = (
    _kind("nida", "National ID (NIDA)", "Kitambulisho cha Taifa (NIDA)"),
    _kind("nssf", "NSSF card", "Kadi ya NSSF"),
    _kind("passport", "Passport", "Paspoti"),
    _kind("driving_licence", "Driving licence", "Leseni ya udereva"),
    _kind("staff_id", "Staff ID", "Kitambulisho cha kazi"),
    _kind("academic_certificate", "Academic certificate", "Cheti cha masomo"),
    # One kind per level of education, because a wallet holds more than one
    # certificate and "Academic certificate" three times over tells the
    # owner nothing about which is which. `academic_certificate` stays and
    # is now the general one — for a certificate that fits no level, and
    # for every document already filed under it, since a kind is never
    # removed.
    _kind(
        "certificate_primary",
        "Primary school certificate (PSLE)",
        "Cheti cha elimu ya msingi (PSLE)",
    ),
    _kind(
        "certificate_secondary",
        "Secondary certificate (CSEE, Form IV)",
        "Cheti cha sekondari (CSEE, Kidato cha Nne)",
    ),
    _kind(
        "certificate_advanced",
        "Advanced certificate (ACSEE, Form VI)",
        "Cheti cha sekondari ya juu (ACSEE, Kidato cha Sita)",
    ),
    _kind(
        "certificate_diploma",
        "Diploma certificate",
        "Cheti cha stashahada",
    ),
    _kind(
        "certificate_degree",
        "Degree certificate",
        "Cheti cha shahada",
    ),
    _kind(
        "certificate_masters",
        "Masters degree certificate",
        "Cheti cha shahada ya uzamili",
    ),
    _kind(
        "certificate_doctorate",
        "Doctorate certificate (PhD)",
        "Cheti cha shahada ya uzamivu (PhD)",
    ),
    _kind(
        "professional_certificate",
        "Professional certificate",
        "Cheti cha taaluma",
    ),
    _kind("insurance", "Insurance document", "Hati ya bima"),
    _kind("other", "Other document", "Hati nyingine"),
)

#: The id a document falls back to when a client does not say.
#:
#: `other` rather than a refusal: somebody photographing a letter from their
#: employer should not have to classify it before the scan is safe, and a
#: kind is one tap to correct afterwards.
DEFAULT = "other"

IDS: tuple[str, ...] = tuple(kind.id for kind in ALL)

_BY_ID = {kind.id: kind for kind in ALL}


def find(identifier: str | None) -> Kind | None:
    """The kind with this id, or None."""
    if not identifier:
        return None
    return _BY_ID.get(str(identifier).strip().lower())


def is_valid(identifier: str | None) -> bool:
    return find(identifier) is not None


def label_for(identifier: str | None, language: str | None = ENGLISH) -> str:
    """A label for [identifier], falling back to the id made readable.

    Falls back rather than failing because this is the read path: a row
    filed under a kind this build has never heard of — an older server's, or
    one removed against the advice above — is better shown as
    "Staff id" than as nothing at all. The same choice
    `lifepilot.categories.label_for` makes, for the same reason.
    """
    found = find(identifier)
    if found is not None:
        return found.label(language)
    if not identifier:
        return label_for(DEFAULT, language)
    return str(identifier).replace("-", " ").replace("_", " ").capitalize()


def served(language: str | None) -> list[dict[str, str]]:
    """The whole set, as `GET /document-kinds/` sends it.

    Both the stable machine value and the localized label travel, because a
    client needs one to switch on and the other to display — the same
    arrangement as `kind` and `kind_label` on a document.
    """
    return [{"id": kind.id, "label": kind.label(language)} for kind in ALL]
