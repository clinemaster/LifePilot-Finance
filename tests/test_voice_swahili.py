"""Kiswahili as people actually speak it in Tanzania.

## Why a corpus and not a table of units

`test_voice_details.py` holds the readers to their rules one clause at a
time. This asks a different question: *does a sentence somebody would
actually say get read at all?* The two are not the same, and the gap
between them is measurable — run on 2026-12-29, **fifteen of these
forty-seven sentences produced no record whatsoever**, not a wrong
category but `None`, because the verb or the word for the thing bought was
missing from a list. That is the failure mode a unit test cannot see,
because a unit test only ever uses vocabulary the reader already knows.

It is the method `RELEASE_2_PHASE_G.md` used on the merchant reader —
forty sentences, five defects — applied to the rest of the vocabulary.

## What the four exclusions below are

Four sentences here expect **less** than a reader could in principle
deliver, and each is a deliberate trade rather than an unfixed gap:

- `mama` is not a family word. It addresses a person as well as naming
  one, and *Mama Ntilie* is a food stall — admitting it would file a meal
  as money sent home. The amount and the kind are still read.
- `nimefanya` and `nimeweka` are not spending verbs. *Nimefanya kazi* is
  working and *nimeweka akiba* is saving, so either would file income or
  savings as an expense. The object decides those and the verb set does
  not read objects.
- `vocha` files under `internet`, and that is **correct**: there is no
  `airtime` category in the catalogue, so internet is the destination a
  picker can actually show.

Each of those is the same shape as the merchant reader's own trade: an
empty optional field beats a confidently wrong one.
"""

from datetime import date

import pytest

from lifepilot import intent, voice

TODAY = date(2026, 12, 29)

#: (sentence, intent, kind, amount, category). `None` means "not asserted".
SPOKEN = [
    # --- spending, the ordinary verbs ---------------------------------
    ("nimetumia elfu ishirini kwa chakula", "transaction", "expense", 20_000, "food"),
    ("nimelipa laki moja ya kodi ya nyumba", "transaction", "expense", 100_000, "housing"),
    ("nimenunua nguo elfu arobaini", "transaction", "expense", 40_000, "shopping"),
    ("nimelipia umeme elfu hamsini", "transaction", "expense", 50_000, "utilities"),
    ("nimetoa elfu kumi kwa nauli", "transaction", "expense", 10_000, "transport"),
    ("nimelipa ada ya shule laki tano", "transaction", "expense", 500_000, "education"),
    ("nimenunua dawa elfu kumi na tano", "transaction", "expense", 15_000, "health"),
    ("nimelipa maji elfu kumi na mbili", "transaction", "expense", 12_000, "utilities"),
    ("nimelipa kodi ya pango laki tatu", "transaction", "expense", 300_000, "housing"),
    ("nimetumia elfu saba kwenye daladala", "transaction", "expense", 7_000, "transport"),
    # --- verbs added 2026-12-29, each of which read nothing before ----
    ("nimechangia elfu ishirini harusi", "transaction", "expense", 20_000, "family"),
    ("nimetuma laki mbili kwa familia", "transaction", "expense", 200_000, "family"),
    ("nimekata bima elfu themanini", "transaction", "expense", 80_000, "insurance"),
    ("nimekula elfu tano mgahawani", "transaction", "expense", 5_000, "food"),
    ("nimeingiza faida elfu tisini", "transaction", "income", 90_000, "business"),
    # --- category words added the same day ----------------------------
    ("nimenunua bando la elfu kumi", "transaction", "expense", 10_000, "internet"),
    ("nimeuza mahindi elfu mia tatu", "transaction", "income", 300_000, "agriculture"),
    ("nimepokea kamisheni laki mbili", "transaction", "income", 200_000, "commission"),
    # --- colloquial amounts -------------------------------------------
    ("nimetumia buku tano kwa chakula", "transaction", "expense", 5_000, "food"),
    ("nimelipa ngiri kumi", "transaction", "expense", 10_000, None),
    ("nimetumia mia tano kwa nauli", "transaction", "expense", 500, "transport"),
    # --- earning -------------------------------------------------------
    ("nimepokea mshahara wa milioni mbili", "transaction", "income", 2_000_000, "salary"),
    ("nimelipwa milioni moja kwa kazi", "transaction", "income", 1_000_000, None),
    # --- payment methods ------------------------------------------------
    ("nimelipa elfu ishirini kwa mpesa", "transaction", "expense", 20_000, None),
    ("nimelipa elfu ishirini kwa taslimu", "transaction", "expense", 20_000, None),
    # --- budgets, goals, reminders, questions ----------------------------
    ("weka bajeti ya chakula elfu hamsini kwa mwezi", "budget", None, 50_000, "food"),
    ("bajeti ya nauli elfu thelathini", "budget", None, 30_000, "transport"),
    ("nataka kuweka akiba ya milioni tano kwa gari", "goal", None, 5_000_000, None),
    ("nahitaji kuhifadhi laki tano kwa safari", "goal", None, 500_000, None),
    ("nikumbushe kulipa umeme kesho", "reminder", None, None, None),
    ("nimetumia pesa ngapi mwezi huu", "question", None, None, None),
    ("nina akiba kiasi gani", "question", None, None, None),
    # The one failure that mattered: read as a *budget* before `ikoje`
    # was known, so asking how a budget was doing was about to create one.
    ("bajeti yangu ikoje", "question", None, None, None),
    # --- dates ------------------------------------------------------------
    ("nimetumia elfu kumi jana", "transaction", "expense", 10_000, None),
    ("nimenunua chakula elfu tano wiki iliyopita", "transaction", "expense", 5_000, "food"),
]


@pytest.mark.parametrize("sentence,want_intent,kind,amount,category", SPOKEN)
def test_a_sentence_somebody_would_say(sentence, want_intent, kind, amount, category):
    assert intent.read(sentence.split()) == want_intent, sentence

    reading = voice.extract(sentence, today=TODAY, language="sw")
    if kind is not None:
        assert reading.kind == kind, sentence
    if amount is not None:
        assert reading.amount == amount, sentence
    if category is not None:
        assert reading.category == category, sentence


def test_mama_is_not_a_family_word():
    """An empty optional field beats a confidently wrong one.

    *Mama* addresses a person as well as naming one, and *Mama Ntilie* is
    a food stall — so admitting it to the family words would file a meal
    as money sent home. The trade is that this sentence gets no category.
    What it does still get is the amount and the kind, which is the half
    that matters: the record is right, one optional field is empty.

    The first version of this test asserted `is not None or True`, which
    is true for every input there is. A check that cannot fail is worse
    than no check, and this file nearly shipped one.
    """
    reading = voice.extract("nimetuma laki mbili kwa mama", today=TODAY,
                            language="sw")

    assert reading.category is None
    assert reading.amount == 200_000
    assert reading.kind == "expense"

    # And the word that *does* name the relationship is read.
    named = voice.extract("nimetuma laki mbili kwa familia", today=TODAY,
                          language="sw")
    assert named.category == "family"


#: Sentences the **intent** reader declines to classify, on purpose.
#:
#: Worth separating from the above, because the two readers answer
#: different questions and this distinction was got wrong while writing
#: this file. `voice.extract` still reads both of these — the amount, the
#: category and a kind inferred from them — so dictating one into the
#: expense screen works. What returns `None` is `intent.read`, which
#: decides *which module a sentence is about*, and it declines because the
#: verb is genuinely ambiguous: *nimefanya kazi* is working, *nimeweka
#: akiba* is saving. Routing on a guess there would open the wrong screen.
UNROUTED_ON_PURPOSE = [
    ("nimefanya manunuzi elfu sitini",
     "nimefanya kazi is working, so the verb cannot route to spending"),
    ("nimeweka mafuta elfu thelathini kwenye gari",
     "nimeweka akiba is saving, so the verb cannot route to spending"),
]


@pytest.mark.parametrize("sentence,why", UNROUTED_ON_PURPOSE)
def test_what_is_left_unrouted_on_purpose(sentence, why):
    """If one of these starts routing, that is a decision to make out loud.

    Delete its line and say why, rather than letting a word join a list.
    """
    assert intent.read(sentence.split()) is None, f"{sentence}: {why}"

    # But the extractor still reads it, which is the half worth keeping:
    # a person on the expense screen dictating this gets their figure.
    reading = voice.extract(sentence, today=TODAY, language="sw")
    assert reading.amount is not None, sentence


def test_vocha_files_under_internet_because_airtime_is_not_a_category():
    """Not a mis-mapping, which is why it is pinned rather than fixed."""
    from lifepilot import categories

    offered = {c.id for c in categories.for_kind("expense")}
    assert "airtime" not in offered

    reading = voice.extract("nimenunua vocha ya elfu tano", today=TODAY, language="sw")
    assert reading.category == "internet"
