"""Reading spoken sentences about a budget or a goal, over HTTP.

Release 2 Phase F. The transaction reader has `tests/test_api_voice.py`;
this holds the two that were added beside it, and the properties here
are the ones that are *different* rather than the ones that are shared.

Three of them are worth naming before the tests, because each is a
decision somebody could reasonably have made the other way.

**A span leaves the sentence before the amount is read.** A duration is
made of numbers and the amount reader adds up the number groups it
finds, so "two million for a car within 12 months" read as 2,000,012
shillings until the ordering was fixed. `TestASpanIsNotAnAmount` is that
regression, and it is the shape every bug in this area takes: an amount
that is wrong by a factor, quietly, with nothing marked.

**A goal's name is placed, never certain.** D402. Pulling a noun phrase
out of free speech is not rule-reader work, so a name that was found
comes back at `medium` and a sentence that named nothing comes back
empty and asked about. It is never invented.

**A value the save endpoint would refuse must never reach the review
screen.** The user confirms what they were shown, so a name past
`savings.MAX_NAME` or a date past `savings.MAX_YEARS_AHEAD` has to be cut
or cleared *here* — otherwise the save fails for a reason nothing on
screen ever named.
"""

from datetime import date

import pytest

from lifepilot import budgets, categories as catalogue, savings, voice

BUDGET_EXTRACT = "/api/v1/voice/budgets/extract/"
GOAL_EXTRACT = "/api/v1/voice/goals/extract/"
BUDGETS = "/api/v1/budgets/"
GOALS = "/api/v1/savings-goals/"

#: A Monday in the middle of a month, so nothing here depends on a
#: month-end or a year-end that a reader could get right by accident.
TODAY = "2026-12-14"
TODAY_DATE = date(2026, 12, 14)


def _post(api, url, text, **extra):
    body = {"transcription": text, "today": TODAY}
    body.update(extra)
    return api.post(url, body, format="json")


def heard_budget(api, text, **extra) -> dict:
    response = _post(api, BUDGET_EXTRACT, text, **extra)
    assert response.status_code == 200, response.json()
    return response.json()


def heard_goal(api, text, **extra) -> dict:
    response = _post(api, GOAL_EXTRACT, text, **extra)
    assert response.status_code == 200, response.json()
    return response.json()


def budget(api, text, **extra) -> dict:
    return heard_budget(api, text, **extra)["budget"]


def goal(api, text, **extra) -> dict:
    return heard_goal(api, text, **extra)["goal"]


# --- the sentences this feature exists for --------------------------------


BUDGET_SENTENCES = [
    # (sentence, kind, amount, category, month)
    ("My monthly food budget is 300,000", "category", 300_000, "food", None),
    (
        "Set a budget of 150,000 for transport each month",
        "category",
        150_000,
        "transport",
        None,
    ),
    ("Budget 50,000 for airtime this month", "category", 50_000, "internet", "2026-12"),
    ("My total monthly budget is 2 million", "overall", 2_000_000, None, None),
    (
        "Set an overall budget of 1,500,000 next month",
        "overall",
        1_500_000,
        None,
        "2027-01",
    ),
    ("Budget 80,000 a month for water", "category", 80_000, "utilities", None),
    ("Set a rent budget of 400,000", "category", 400_000, "housing", None),
    ("Bajeti ya chakula laki tatu kwa mwezi", "category", 300_000, "food", None),
    (
        "Weka bajeti ya elfu hamsini kwa usafiri",
        "category",
        50_000,
        "transport",
        None,
    ),
    ("Bajeti ya jumla ya milioni mbili kwa mwezi", "overall", 2_000_000, None, None),
    ("Bajeti ya kodi laki nne mwezi huu", "category", 400_000, "housing", "2026-12"),
    (
        "Weka bajeti ya elfu mia mbili kwa chakula mwezi ujao",
        "category",
        200_000,
        "food",
        "2027-01",
    ),
    ("Bajeti ya umeme elfu arobaini kwa mwezi", "category", 40_000, "utilities", None),
]


GOAL_SENTENCES = [
    # (sentence, name, target, target_date)
    (
        "Save two million shillings for buying a car within 12 months",
        "buying a car",
        2_000_000,
        "2027-12-14",
    ),
    (
        "I want to save 500,000 for an emergency fund",
        "emergency fund",
        500_000,
        None,
    ),
    (
        "Save three hundred thousand for a laptop in six months",
        # The leading article goes; one inside the phrase stays ("buying
        # a car"). Edges only, which is the measurement's whole finding.
        "laptop",
        300_000,
        "2027-06-14",
    ),
    (
        "Save one million for my sister's wedding in 18 months",
        "sister's wedding",
        1_000_000,
        "2028-06-14",
    ),
    (
        "Save 5 million for a plot of land within two years",
        "plot of land",
        5_000_000,
        "2028-12-14",
    ),
    ("Save 400,000 for the pikipiki", "the pikipiki", 400_000, None),
    ("Save 300,000 for Christmas", "Christmas", 300_000, None),
    (
        "Nataka kuweka akiba ya milioni mbili kwa ajili ya kununua gari "
        "ndani ya miezi kumi na mbili",
        "kununua gari",
        2_000_000,
        "2027-12-14",
    ),
    ("Lengo la elfu mia tano kwa ajili ya dharura", "dharura", 500_000, None),
    ("Kuweka akiba laki tano kwa ada ya shule", "ada ya shule", 500_000, None),
    (
        "Nataka kuweka akiba milioni moja kwa ajili ya harusi ndani ya mwaka mmoja",
        "harusi",
        1_000_000,
        "2027-12-14",
    ),
    (
        "Nataka kujiwekea milioni tano kwa ajili ya kiwanja kwa miaka miwili",
        "kiwanja",
        5_000_000,
        "2028-12-14",
    ),
    (
        "Lengo la laki sita kwa ajili ya ada ya shule ya watoto kwa miezi minane",
        "ada ya shule ya watoto",
        600_000,
        "2027-08-14",
    ),
]


class TestBudgetSentences:
    @pytest.mark.parametrize(
        "sentence,kind,amount,category,month", BUDGET_SENTENCES
    )
    def test_it_reads_the_sentence(
        self, api, sentence, kind, amount, category, month
    ):
        got = budget(api, sentence)

        assert got["budget_type"] == kind
        assert got["amount_minor"] == amount
        assert got["category"] == category
        assert got["month"] == month

    def test_it_recognises_both_languages(self, api):
        assert heard_budget(api, "My monthly food budget is 300,000")[
            "language"
        ] == "en"
        assert heard_budget(api, "Bajeti ya chakula laki tatu kwa mwezi")[
            "language"
        ] == "sw"


class TestGoalSentences:
    @pytest.mark.parametrize("sentence,name,target,when", GOAL_SENTENCES)
    def test_it_reads_the_sentence(self, api, sentence, name, target, when):
        got = goal(api, sentence)

        assert got["name"].lower() == name.lower()
        assert got["target_minor"] == target
        assert got["target_date"] == when

    def test_it_recognises_both_languages(self, api):
        assert heard_goal(api, "Save 400,000 for the pikipiki")["language"] == "en"
        assert heard_goal(api, "Lengo la laki tano kwa ajili ya gari")[
            "language"
        ] == "sw"


# --- the regression the measurement found ---------------------------------


class TestASpanIsNotAnAmount:
    """A duration is numbers, and the amount reader adds numbers up.

    Each of these was measured wrong before the span was taken out of the
    words first, and each was wrong by a factor rather than by a little.
    """

    def test_a_deadline_does_not_join_the_target(self, api):
        got = goal(api, "Save two million for a car within 12 months")

        assert got["target_minor"] == 2_000_000, "the 12 joined the two million"
        assert got["target_date"] == "2027-12-14"

    def test_a_month_reference_does_not_eat_the_multiplier(self, api):
        """"laki nne mwezi huu" — the *nne* belongs to the laki.

        Taken as the month's count it left the laki standing alone, which
        read a four hundred thousand shilling budget as one hundred
        thousand.
        """
        got = budget(api, "Bajeti ya kodi laki nne mwezi huu")

        assert got["amount_minor"] == 400_000
        assert got["month"] == "2026-12"

    def test_a_rhythm_does_not_become_an_amount(self, api):
        got = budget(api, "Budget 80,000 a month for water")

        assert got["amount_minor"] == 80_000

    def test_a_budget_span_with_a_count_in_it_leaves_first(self, api):
        """The budget reader's half of the same ordering.

        Added because breaking it changed nothing: the two budget cases
        above have no *number* inside their span — "mwezi huu" is guarded
        out and "a month" counts nothing — so neither could see the
        amount being read too early. Here the six is in the sentence.
        """
        got = budget(api, "Weka bajeti ya laki tatu kwa miezi sita")

        assert got["amount_minor"] == 300_000, "the six joined the three laki"

    def test_a_month_reference_in_bare_digits_is_not_a_count_of_months(self, api):
        """The `_qualified_month` guard on its own.

        "laki nne mwezi huu" is protected twice over — by this guard and
        by the one in `_run_before` — so breaking either alone left it
        passing. Here the amount is bare digits with no scale word in
        front of them, which is the shape only this guard catches: taken
        as the month's count it is three hundred thousand *months*, and
        the budget loses its amount altogether.
        """
        got = heard_budget(api, "Bajeti 300000 mwezi huu")

        assert got["budget"]["amount_minor"] == 300_000
        assert got["budget"]["month"] == "2026-12"
        assert voice.AMOUNT not in got["uncertain"]

    def test_a_count_already_on_a_scale_is_not_taken_by_a_real_span(self, api):
        """And the `_run_before` guard on its own.

        A genuine duration, so the month guard does not apply, with its
        unit sitting straight after a scale-bound number and no `kwa`
        between them. The *nne* multiplies the laki; read as the span's
        count it leaves the laki standing alone at a hundred thousand.
        """
        got = goal(
            api, "Nataka kuweka akiba laki nne miezi sita kwa ajili ya gari"
        )

        assert got["target_minor"] == 400_000
        assert got["target_date"] == "2027-06-14"
        assert got["name"] == "gari"


class TestDigitsAndScales:
    """Found by measuring the goal reader, wrong for a transaction too.

    A phone's speech recogniser transcribes a spoken numeral as a
    **digit**, so "five million" arrives as "5 million" — which committed
    the 5 straight to the total and left the scale standing alone, for
    **1,000,005**. The suite had only ever asked for spelled-out words or
    bare digits, never the mixture the feature actually receives.
    """

    @pytest.mark.parametrize(
        "spoken,expected",
        [
            ("5 million", 5_000_000),
            ("2 million", 2_000_000),
            ("3 thousand", 3_000),
            ("250 thousand", 250_000),
            ("five million", 5_000_000),
            ("elfu 20", 20_000),
            ("laki 4", 400_000),
        ],
    )
    def test_a_digit_multiplies_the_scale_after_it(self, api, spoken, expected):
        assert goal(api, f"Save {spoken} for a car")["target_minor"] == expected

    @pytest.mark.parametrize(
        "spoken,expected",
        [
            # Scales stack in Kiswahili: a thousand hundred-fives.
            ("elfu mia tano", 500_000),
            ("elfu mia mbili", 200_000),
            ("milioni mia mbili", 200_000_000),
            # And two groups joined by `na` still do not.
            ("laki mbili na elfu kumi", 210_000),
        ],
    )
    def test_a_smaller_scale_nests_into_the_one_in_hand(self, api, spoken, expected):
        got = goal(api, f"Lengo la {spoken} kwa ajili ya gari")
        assert got["target_minor"] == expected


# --- durations ------------------------------------------------------------


class TestDurations:
    @pytest.mark.parametrize(
        "spoken,expected",
        [
            ("within 12 months", "2027-12-14"),
            ("in six months", "2027-06-14"),
            ("within two years", "2028-12-14"),
            ("in 30 days", "2027-01-13"),
            ("in three weeks", "2027-01-04"),
        ],
    )
    def test_english_puts_the_count_first(self, api, spoken, expected):
        assert goal(api, f"Save 400,000 for a car {spoken}")["target_date"] == expected

    @pytest.mark.parametrize(
        "spoken,expected",
        [
            ("ndani ya miezi kumi na mbili", "2027-12-14"),
            ("kwa miezi sita", "2027-06-14"),
            ("kwa miaka miwili", "2028-12-14"),
            ("kwa mwaka mmoja", "2027-12-14"),
            ("kwa miezi minane", "2027-08-14"),
            ("kwa miaka mitano", "2031-12-14"),
            ("kwa wiki tatu", "2027-01-04"),
        ],
    )
    def test_kiswahili_puts_it_last_and_agrees_it(self, api, spoken, expected):
        """The agreeing forms are the half [_UNITS] does not have.

        *miaka miwili*, *miezi minane*, *mwaka mmoja* — a shilling takes
        *mbili* and a year takes *miwili*, so the citation forms alone
        left the count unread and the word sitting in the goal's name.
        """
        got = goal(api, f"Lengo la laki nne kwa ajili ya gari {spoken}")
        assert got["target_date"] == expected

    def test_a_month_end_anchor_is_clamped_not_spilled(self, api):
        """One month from 31 January is 28 February, never 3 March.

        The rule is `recurrence.plus_months`, imported rather than
        repeated — this is the test that it is the same rule.
        """
        response = api.post(
            GOAL_EXTRACT,
            {
                "transcription": "Save 400,000 for a car in one month",
                "today": "2027-01-31",
            },
            format="json",
        )

        assert response.status_code == 200
        assert response.json()["goal"]["target_date"] == "2027-02-28"

    def test_a_rhythm_is_not_a_deadline(self, api):
        """"every month" says how often, and nothing about when by."""
        for sentence in (
            "Save 50,000 every month for a car",
            "Nataka kuweka akiba elfu hamsini kila mwezi kwa ajili ya bima",
        ):
            got = heard_goal(api, sentence)
            assert got["goal"]["target_date"] is None
            assert voice.DEADLINE not in got["uncertain"], sentence

    def test_silence_about_a_deadline_is_not_uncertainty(self, api):
        """A goal with no date is a goal all the same."""
        got = heard_goal(api, "Save 400,000 for the pikipiki")

        assert got["goal"]["target_date"] is None
        assert voice.DEADLINE not in got["uncertain"]
        assert got["confidence"]["deadline"] == "high"

    @pytest.mark.parametrize(
        "sentence",
        [
            "Save 2 million for a car, eventually",
            "Nataka kuweka akiba milioni mbili kwa ajili ya gari, baadaye",
        ],
    )
    def test_but_a_deadline_that_was_said_and_not_placed_is(self, api, sentence):
        got = heard_goal(api, sentence)

        assert got["goal"]["target_date"] is None
        assert voice.DEADLINE in got["uncertain"]
        assert got["questions"][voice.DEADLINE]
        # And it is not mistaken for the thing being saved for.
        assert "eventual" not in got["goal"]["name"].lower()
        assert "baadaye" not in got["goal"]["name"].lower()


# --- the name, which is the weak field and says so ------------------------


class TestTheName:
    def test_a_name_that_was_found_is_placed_rather_than_certain(self, api):
        got = heard_goal(api, "Save 400,000 for the pikipiki")

        assert got["goal"]["name"] == "the pikipiki"
        assert voice.NAME not in got["uncertain"]
        assert got["confidence"]["name"] == "medium"

    def test_and_a_goal_is_therefore_never_high_confidence(self, api):
        """Honest rather than modest: a name is read out of free speech
        every time, so there is no sentence good enough to be sure of one.
        """
        for sentence, _name, _target, _when in GOAL_SENTENCES:
            assert heard_goal(api, sentence)["confidence"]["overall"] != "high"

    def test_a_sentence_that_named_nothing_leaves_it_empty_and_asks(self, api):
        got = heard_goal(api, "Save two hundred thousand")

        assert got["goal"]["name"] == ""
        assert got["goal"]["target_minor"] == 200_000
        assert voice.NAME in got["uncertain"]
        assert got["confidence"]["name"] == "low"
        assert got["confidence"]["overall"] == "low"

    def test_it_is_never_invented(self, api):
        """Every word of a name came out of the sentence."""
        for sentence, _name, _target, _when in GOAL_SENTENCES:
            got = goal(api, sentence)
            spoken = sentence.lower()
            for word in got["name"].lower().split():
                assert word.strip(",.") in spoken, (word, sentence)

    def test_the_users_own_capitals_and_apostrophes_survive(self, api):
        """The tokeniser lowercases and strips; a name is for reading.

        "my sister's wedding" came back as "sister s wedding" while the
        slice was looked up on whitespace alone.
        """
        got = goal(api, "Save one million for my sister's wedding in 18 months")

        assert got["name"] == "sister's wedding"

    def test_a_name_longer_than_the_column_is_cut_and_marked(self, api):
        """Never handed over whole.

        `savings.validate_goal` refuses a name past `MAX_NAME`, and the
        user confirms what they were shown — so a name that would fail on
        save has to be cut here, with the cut marked.
        """
        long_thing = " ".join(["gari"] * 20)
        got = heard_goal(api, f"Save 400,000 for {long_thing}")

        assert len(got["goal"]["name"]) <= savings.MAX_NAME
        assert voice.NAME in got["uncertain"]


# --- a budget has no side of the ledger -----------------------------------


class TestABudgetIsExpensesOnly:
    def test_a_sentence_with_no_category_asks_for_one(self, api):
        got = heard_budget(api, "Budget 200,000")

        assert got["budget"]["budget_type"] == "category"
        assert got["budget"]["category"] is None
        assert voice.CATEGORY in got["uncertain"]
        assert got["questions"][voice.CATEGORY]

    def test_an_overall_budget_has_no_category_and_is_not_asked_about(self, api):
        got = heard_budget(api, "My total monthly budget is 2 million")

        assert got["budget"]["budget_type"] == "overall"
        assert got["budget"]["category"] is None
        assert voice.CATEGORY not in got["uncertain"]

    def test_an_income_category_is_never_produced(self, api):
        """"salary" says nothing about a limit on spending."""
        got = heard_budget(api, "Budget 300,000 for my salary")

        assert got["budget"]["category"] != "salary"

    def test_every_category_it_can_produce_is_a_real_expense_one(self, api):
        for sentence, _kind, _amount, category, _month in BUDGET_SENTENCES:
            produced = budget(api, sentence)["category"]
            if produced is None:
                continue
            assert catalogue.find(produced, catalogue.EXPENSE) is not None, produced

    def test_a_standing_budget_is_the_default_and_not_a_gap(self, api):
        got = heard_budget(api, "My monthly food budget is 300,000")

        assert got["budget"]["month"] is None
        assert voice.MONTH not in got["uncertain"]
        assert got["confidence"]["month"] == "high"


# --- the gate the `bills` regression needed -------------------------------


def test_every_spoken_category_is_one_a_picker_offers():
    """A second keyword map is a second place a retired id can survive.

    Phase E retired `bills` from the picker and re-pointed the seeded
    rules in `categorize.py` that fed it. `voice._CATEGORY_WORDS` is a
    *different* keyword map over the same taxonomy, and it was missed —
    so for two phases somebody who said "nimelipia umeme" was shown
    `bills`, a category **no picker offers**, on the one screen whose
    whole purpose is to be corrected before saving.

    This is the class rather than the case: it reads the map against
    `categories.offered` and fails on any destination a user could not
    pick, whichever id is retired next.
    """
    offered = {
        found.id
        for kind in (catalogue.EXPENSE, catalogue.INCOME)
        for found in catalogue.offered(kind)
    }

    stranded = sorted(
        {
            destination
            for destination in voice._CATEGORY_WORDS.values()
            if destination not in offered
        }
    )

    assert stranded == [], (
        "a spoken word maps to a category no picker offers, so the review "
        f"screen cannot show it back to the user — {stranded}"
    )


def test_every_field_a_reader_can_mark_has_a_question():
    """The dead-key rule, applied to the ask catalogue.

    A field marked uncertain with nothing to say about it is a review
    screen that highlights a control and cannot tell the user why.
    """
    markable = {
        voice.TYPE,
        voice.AMOUNT,
        voice.CATEGORY,
        voice.DATE,
        voice.CURRENCY,
        voice.NAME,
        voice.TARGET,
        voice.DEADLINE,
        voice.MONTH,
    }

    assert markable - set(voice._ASKED) == set()
    # And nothing in the catalogue that no reader can mark: a question
    # nobody asks reads as covered and is not.
    assert set(voice._ASKED) - markable == set()


# --- what these endpoints are not allowed to do ---------------------------


class TestTheyNeverSave:
    def test_a_clean_budget_extraction_creates_no_budget(self, api):
        heard_budget(api, "My monthly food budget is 300,000")

        assert api.get(BUDGETS, {"today": TODAY}).json()["results"] == []

    def test_a_clean_goal_extraction_creates_no_goal(self, api):
        heard_goal(api, "Save 400,000 for the pikipiki")

        assert api.get(GOALS, {"today": TODAY}).json()["results"] == []

    def test_not_even_a_dozen_of_them(self, api):
        for sentence, *_ in BUDGET_SENTENCES:
            heard_budget(api, sentence)
        for sentence, *_ in GOAL_SENTENCES:
            heard_goal(api, sentence)

        assert api.get(BUDGETS, {"today": TODAY}).json()["results"] == []
        assert api.get(GOALS, {"today": TODAY}).json()["results"] == []

    def test_they_always_say_review_is_required(self, api):
        for sentence in ("My monthly food budget is 300,000", "hello there"):
            assert heard_budget(api, sentence)["requires_review"] is True
        for sentence in ("Save 400,000 for a car", "hello there"):
            assert heard_goal(api, sentence)["requires_review"] is True

    def test_they_do_not_answer_a_get(self, api):
        assert api.get(BUDGET_EXTRACT).status_code == 405
        assert api.get(GOAL_EXTRACT).status_code == 405


class TestSavingIsASeparateRequest:
    """The whole flow, as the app performs it.

    This is also what holds the payload's field names to the write
    endpoints': a review screen posts what it was given, so a key that
    does not match is a form that cannot save.
    """

    def test_a_budget(self, api):
        suggestion = budget(api, "Budget 150,000 for transport this month")
        assert api.get(BUDGETS, {"today": TODAY}).json()["results"] == []

        created = api.post(
            BUDGETS,
            {
                "budget_type": suggestion["budget_type"],
                "amount_minor": suggestion["amount_minor"],
                "currency": suggestion["currency"],
                "category": suggestion["category"],
                "month": suggestion["month"],
            },
            format="json",
        )

        assert created.status_code == 201, created.json()
        assert created.json()["amount_minor"] == 150_000
        assert created.json()["category"] == "transport"

    def test_a_goal(self, api):
        suggestion = goal(
            api, "Save two million for buying a car within 12 months"
        )
        assert api.get(GOALS, {"today": TODAY}).json()["results"] == []

        created = api.post(
            GOALS,
            {
                "name": suggestion["name"],
                "target_minor": suggestion["target_minor"],
                "currency": suggestion["currency"],
                "target_date": suggestion["target_date"],
            },
            format="json",
        )

        assert created.status_code == 201, created.json()
        assert created.json()["name"] == "buying a car"
        assert created.json()["target_date"] == "2027-12-14"


# --- refusals, in the language that asked ---------------------------------


class TestRefusals:
    @pytest.mark.parametrize("url", [BUDGET_EXTRACT, GOAL_EXTRACT])
    def test_a_missing_transcription(self, api, url):
        answer = api.post(url, {"today": TODAY}, format="json")

        assert answer.status_code == 400
        assert "transcription" in answer.json()

    @pytest.mark.parametrize("url", [BUDGET_EXTRACT, GOAL_EXTRACT])
    def test_a_blank_one(self, api, url):
        answer = _post(api, url, "   ")

        assert answer.status_code == 400
        assert "transcription" in answer.json()

    @pytest.mark.parametrize("url", [BUDGET_EXTRACT, GOAL_EXTRACT])
    def test_one_longer_than_a_sentence(self, api, url):
        answer = _post(api, url, "a" * (voice.MAX_TRANSCRIPTION + 1))

        assert answer.status_code == 400
        assert "transcription" in answer.json()

    @pytest.mark.parametrize("url", [BUDGET_EXTRACT, GOAL_EXTRACT])
    def test_an_unreadable_language(self, api, url):
        answer = _post(api, url, "Save 400,000", language="fr")

        assert answer.status_code == 400
        assert "language" in answer.json()

    @pytest.mark.parametrize("url", [BUDGET_EXTRACT, GOAL_EXTRACT])
    def test_an_unsupported_currency(self, api, url):
        answer = _post(api, url, "Save 400,000", currency="XYZ")

        assert answer.status_code == 400
        assert "currency" in answer.json()

    @pytest.mark.parametrize("url", [BUDGET_EXTRACT, GOAL_EXTRACT])
    def test_the_questions_are_sentences_in_the_language_spoken(self, api, url):
        """Asked in the language of the *sentence*, not of the app.

        The language is sent rather than inferred, because a sentence with
        nothing readable in it has no markers to infer from — which is
        exactly the sentence that produces the most questions.
        """
        english = _post(
            api, url, "something with no money in it", language="en"
        ).json()
        swahili = _post(
            api, url, "kitu bila kitu chochote humo", language="sw"
        ).json()

        assert english["questions"]
        assert swahili["questions"]
        shared = set(english["questions"]) & set(swahili["questions"])
        assert shared
        for field in shared:
            assert english["questions"][field] != swahili["questions"][field]


# --- provider output is untrusted, including the default's -----------------


class TestProviderOutputIsUntrusted:
    """`validate_budget` and `validate_goal`, directly.

    The rule reader cannot produce most of these; a model asked for JSON
    eventually will, and the one place an invented value must not reach
    is the form somebody is about to confirm.
    """

    def check_budget(self, **fields) -> voice.BudgetExtraction:
        from api.extraction import validate_budget

        base = {
            "transcription": "x",
            "language": "en",
            "amount": 150_000,
            "currency": "TZS",
            "category": "food",
        }
        base.update(fields)
        return validate_budget(
            voice.BudgetExtraction(**base), today=TODAY_DATE
        )

    def check_goal(self, **fields) -> voice.GoalExtraction:
        from api.extraction import validate_goal

        base = {
            "transcription": "x",
            "language": "en",
            "name": "A car",
            "target": 2_000_000,
            "currency": "TZS",
        }
        base.update(fields)
        return validate_goal(voice.GoalExtraction(**base), today=TODAY_DATE)

    def test_an_invented_budget_category_is_dropped_and_asked_about(self):
        checked = self.check_budget(category="helicopters")

        assert checked.category is None
        assert voice.CATEGORY in checked.uncertain

    def test_a_budget_category_from_the_income_side_is_dropped(self):
        checked = self.check_budget(category="salary")

        assert checked.category is None
        assert voice.CATEGORY in checked.uncertain

    def test_an_invented_budget_kind_falls_back_to_a_category_budget(self):
        checked = self.check_budget(kind="sideways")

        assert checked.kind == budgets.CATEGORY
        assert voice.CATEGORY in checked.uncertain

    def test_a_malformed_month_is_cleared_and_asked_about(self):
        checked = self.check_budget(month="next-ish")

        assert checked.month is None
        assert voice.MONTH in checked.uncertain

    def test_an_absurd_budget_amount_is_dropped(self):
        checked = self.check_budget(amount=10**15)

        assert checked.amount is None
        assert voice.AMOUNT in checked.uncertain

    def test_a_boolean_is_not_an_amount(self):
        checked = self.check_budget(amount=True)

        assert checked.amount is None

    def test_an_overall_budget_loses_a_category_without_being_asked(self):
        checked = self.check_budget(kind=budgets.OVERALL, category="food")

        assert checked.category is None
        assert voice.CATEGORY not in checked.uncertain

    def test_a_goal_name_past_the_column_is_cut_and_marked(self):
        checked = self.check_goal(name="x" * (savings.MAX_NAME + 40))

        assert len(checked.name) <= savings.MAX_NAME
        assert voice.NAME in checked.uncertain

    def test_an_empty_goal_name_is_asked_about(self):
        checked = self.check_goal(name="   ")

        assert checked.name == ""
        assert voice.NAME in checked.uncertain

    def test_a_goal_date_in_the_past_is_cleared(self):
        """The opposite way round from a transaction's.

        A transaction's date in the future is the misheard one; a goal's
        date in the past is, because a goal is a thing somebody intends.
        """
        checked = self.check_goal(target_date="2020-01-01")

        assert checked.target_date is None
        assert voice.DEADLINE in checked.uncertain

    def test_a_goal_date_beyond_what_the_engine_accepts_is_cleared(self):
        far = TODAY_DATE.replace(year=TODAY_DATE.year + savings.MAX_YEARS_AHEAD + 2)
        checked = self.check_goal(target_date=far.isoformat())

        assert checked.target_date is None
        assert voice.DEADLINE in checked.uncertain

    def test_a_malformed_goal_date_is_cleared(self):
        checked = self.check_goal(target_date="whenever")

        assert checked.target_date is None
        assert voice.DEADLINE in checked.uncertain

    def test_an_absurd_target_is_dropped(self):
        checked = self.check_goal(target=10**15)

        assert checked.target is None
        assert voice.TARGET in checked.uncertain

    def test_an_unsupported_currency_falls_back_and_is_flagged(self):
        checked = self.check_goal(currency="XYZ")

        assert checked.currency == "TZS"
        assert voice.CURRENCY in checked.uncertain


# --- the engine's own half, where the seam would otherwise mask it ---------


class TestTheReaderItself:
    """Two properties the endpoint cannot gate, and why.

    `extraction.validate_goal` cuts a long name and clears a too-far date
    as well, which is deliberate — a provider could be a model, and the
    seam does not trust one. But it means breaking the **reader's** half
    changed nothing an HTTP test could see. Both were measured as missed
    by breaking them, so both are now checked where they live.
    """

    def test_the_reader_cuts_a_long_name_itself(self):
        got = voice.extract_goal(
            f"Save 400,000 for {' '.join(['gari'] * 20)}", today=TODAY_DATE
        )

        assert len(got.name) <= savings.MAX_NAME
        assert voice.NAME in got.uncertain

    def test_the_reader_clears_a_deadline_past_the_ceiling_itself(self):
        years = savings.MAX_YEARS_AHEAD + 5
        got = voice.extract_goal(
            f"Save 400,000 for a car in {years} years", today=TODAY_DATE
        )

        assert got.target_date is None
        assert voice.DEADLINE in got.uncertain
        assert got.warnings

    def test_and_a_deadline_inside_the_ceiling_still_comes_through(self):
        """So the check above is a ceiling and not a blanket refusal."""
        years = savings.MAX_YEARS_AHEAD - 2
        got = voice.extract_goal(
            f"Save 400,000 for a car in {years} years", today=TODAY_DATE
        )

        assert got.target_date is not None
        assert voice.DEADLINE not in got.uncertain


# --- the reader never proposes what the save would refuse ------------------


def test_the_reader_never_proposes_a_deadline_the_engine_would_refuse(api):
    """Measured against `savings.MAX_YEARS_AHEAD` rather than a number.

    A span long enough to pass the ceiling is read, and must come back as
    a question rather than as a date `validate_goal` would then refuse.
    """
    years = savings.MAX_YEARS_AHEAD + 5
    got = heard_goal(api, f"Save 400,000 for a car in {years} years")

    assert got["goal"]["target_date"] is None
    assert voice.DEADLINE in got["uncertain"]
    assert got["warnings"], "the user is told why, not just asked again"


def test_every_deadline_the_reader_produces_survives_the_engine(api):
    """The whole goal corpus, through `savings.validate_goal`.

    The property is the one stated at the top of this file: what a review
    screen was shown is what the save endpoint accepts.
    """
    for sentence, _name, _target, _when in GOAL_SENTENCES:
        suggestion = goal(api, sentence)

        savings.validate_goal(
            name=suggestion["name"],
            target=suggestion["target_minor"],
            currency=suggestion["currency"],
            icon=None,
            description="",
            target_date=suggestion["target_date"],
            today=TODAY_DATE,
        )


def test_every_budget_the_reader_produces_survives_the_engine(api):
    for sentence, _kind, _amount, _category, _month in BUDGET_SENTENCES:
        suggestion = budget(api, sentence)
        if suggestion["budget_type"] == budgets.CATEGORY and not suggestion["category"]:
            # Asked about, so the user picks one before saving.
            continue

        budgets.validate(
            kind=suggestion["budget_type"],
            amount=suggestion["amount_minor"],
            currency=suggestion["currency"],
            category=suggestion["category"],
            month=suggestion["month"],
        )
