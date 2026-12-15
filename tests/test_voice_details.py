"""A named day, how it was paid, and who it was paid to.

Release 2 Phase G. The directive asks voice extraction to identify the
transaction date *"including explicitly mentioned dates"*, the payment
method *"where applicable"*, and the merchant or recipient *"where
mentioned"* — three readings that did not exist, two of which turned out
to be covering live defects rather than merely missing features.

The three defects are each held by a test that names them, because they
are the kind that come back:

- **a date's day was added to the amount.** "I spent 20,000 on lunch on
  5 December" was read as 20,005 shillings. `_amount_in` sums every
  number group in the sentence, which is the same thing that once made
  "two million for a car within 12 months" 2,000,012;
- **"by bank transfer" destroyed the record.** `transfer` is in `_MOVED`
  and `bank` is in `_HOLDINGS`, so paying an electricity bill the
  commonest way there is came back with no type and no category at all;
- **a named month was swallowed by the span reader.** "By December next
  year" resolved to *this* December, because `year` is a span unit worth
  twelve months and `_span_in` claimed it before anything could read the
  month it qualified.

Everything here reads the engine directly. `tests/test_api_voice.py`
covers the same readings over HTTP, where what matters is the payload.
"""

from datetime import date

import pytest

from lifepilot import payments, voice

#: A Tuesday in the middle of December, which makes "5 December" a day
#: that has already happened this month and "December next year" a date
#: thirteen months out. Both are the interesting cases.
TODAY = date(2026, 12, 15)


def read(text, *, today=TODAY):
    return voice.extract(text, today=today)


# --- the directive's own examples ----------------------------------------
#
# Section 2 of the requirement lists eight sentences with the category
# each should land in. They are a table here rather than prose because
# they are the acceptance criteria: a change to the keyword maps that
# breaks one of these has broken the feature as it was asked for.

DIRECTIVE = [
    ("I spent 15,000 shillings on fuel.", "expense", 15_000, "transport"),
    ("I bought groceries for 45,000 shillings.", "expense", 45_000, "food"),
    ("I paid 80,000 shillings for electricity.", "expense", 80_000, "utilities"),
    ("I spent 20,000 shillings on lunch.", "expense", 20_000, "food"),
    (
        "I received my monthly salary of 1,500,000 shillings.",
        "income",
        1_500_000,
        "salary",
    ),
    (
        "I earned 100,000 shillings from freelance work.",
        "income",
        100_000,
        "freelance",
    ),
    (
        "I received 250,000 shillings from my business.",
        "income",
        250_000,
        "business",
    ),
    ("I received 50,000 shillings as a gift.", "income", 50_000, "gift"),
]


@pytest.mark.parametrize("sentence,kind,amount,category", DIRECTIVE)
def test_the_directives_examples_are_read_as_specified(
    sentence, kind, amount, category
):
    extraction = read(sentence)

    assert extraction.kind == kind
    assert extraction.amount == amount
    assert extraction.category == category
    # Nothing to ask about: these are the sentences the feature is for.
    assert extraction.uncertain == frozenset()
    assert extraction.is_ready


# --- a named day ----------------------------------------------------------


class TestANamedDate:
    """A month and a day, in either order and either language."""

    @pytest.mark.parametrize(
        "sentence",
        [
            "I spent 20,000 on lunch on 5 December",
            "I spent 20,000 on lunch on December 5",
            "I spent 20,000 on lunch on the 5th of December",
            "Nimetumia elfu ishirini kwa chakula tarehe 5 Desemba",
            "Nimetumia elfu ishirini kwa chakula tarehe 5 Disemba",
        ],
    )
    def test_both_word_orders_and_both_languages(self, sentence):
        extraction = read(sentence)

        assert extraction.date == "2026-12-05"
        assert "date" not in extraction.uncertain

    def test_the_day_is_not_added_to_the_amount(self):
        """The defect this reading was written on top of.

        Twenty thousand shillings and the fifth of December came back as
        **20,005 shillings** — the amount reader sums every number group
        it finds, and a day is a number like any other. The only defence
        is taking the date's words out before the amount is read, which
        is the same ordering the span has needed since Phase F.
        """
        assert read("I spent 20,000 on lunch on 5 December").amount == 20_000
        assert read("I paid 80,000 for electricity on December 5").amount == 80_000
        assert (
            read("Nililipa elfu themanini kwa umeme tarehe 5 Desemba").amount
            == 80_000
        )

    def test_an_ordinal_is_a_day(self):
        """What a recogniser actually sends.

        A phone writes a spoken numeral as a digit and keeps the suffix,
        so "the fifth of December" arrives as "5th". `_WHOLE` never
        matched it, which is why it did no harm to the amount and also
        why it was never read as a day.
        """
        assert read("I spent 20,000 on lunch on December 5th").date == "2026-12-05"
        assert read("I spent 20,000 on lunch on December 1st").date == "2026-12-01"

    def test_a_year_is_read_when_it_is_said(self):
        assert (
            read("I spent 20,000 on lunch on 5 December 2025").date == "2025-12-05"
        )

    def test_a_day_that_has_not_come_yet_is_last_year(self):
        """A transaction is something that already happened.

        The same judgement a written date has always had: "20 December"
        said on the 15th is last December, not five days from now.
        """
        assert read("I spent 20,000 on lunch on 20 December").date == "2025-12-20"

    def test_a_month_with_no_day_is_asked_about(self):
        """"In December" names a month and not a day.

        Marked rather than guessed at, exactly as *last week* is: this
        reader does not get to choose the 1st.
        """
        extraction = read("I spent 20,000 on lunch in December")

        assert "date" in extraction.uncertain
        # Still defaulted to something sane, and still marked.
        assert extraction.date == TODAY.isoformat()

    def test_a_day_that_does_not_exist_is_refused(self):
        """The 31st of February is a misheard day.

        Not clamped. `recurrence` clamps a *schedule* into its month
        because a schedule has to land somewhere; a date somebody said
        has no such obligation, and the honest answer is a question.
        """
        extraction = read("I spent 20,000 on lunch on 31 February")

        assert "date" in extraction.uncertain

    def test_a_month_word_alone_names_no_date(self):
        """"May" is also an English modal.

        A month needs a day beside it before this reads it as one, which
        is what keeps "I may have spent" out of the date reader.
        """
        extraction = read("I may have spent 20,000 on lunch")

        assert extraction.amount == 20_000
        assert extraction.date == TODAY.isoformat()


# --- how it was paid ------------------------------------------------------


class TestThePaymentMethod:
    @pytest.mark.parametrize(
        "sentence,method",
        [
            ("I spent 15,000 on fuel using cash", "cash"),
            ("Nimetumia elfu kumi na tano kwa mafuta kwa taslimu", "cash"),
            ("Nimelipa elfu kumi kwa chakula kwa pesa taslimu", "cash"),
            ("I paid 80,000 for electricity by mpesa", "mobile"),
            ("Nimelipa elfu themanini kwa umeme kwa M-Pesa", "mobile"),
            ("I paid 50,000 for groceries with mobile money", "mobile"),
            ("I paid 20,000 for transport by airtel money", "mobile"),
            ("I spent 45,000 on groceries using my card", "card"),
            ("Nimetumia elfu arobaini kwa nguo kwa kadi", "card"),
            ("I paid 80,000 for electricity by bank transfer", "bank"),
            ("Nimelipa elfu themanini kwa umeme kwa benki", "bank"),
        ],
    )
    def test_the_words_people_use(self, sentence, method):
        extraction = read(sentence)

        assert extraction.payment_method == method
        # A closed vocabulary: recognised or absent, never a question.
        assert "payment_method" not in extraction.uncertain

    def test_every_method_it_can_produce_is_one_the_ledger_accepts(self):
        """The reader may only name a method `services` would store.

        The same rule `_CATEGORY_WORDS` obeys: a value the save endpoint
        would refuse must never reach the review screen.
        """
        for destination in set(voice._METHOD_WORDS.values()) | set(
            voice._METHOD_PHRASES.values()
        ):
            assert payments.is_valid(destination), destination
            assert destination in payments.IDS, destination

    def test_nothing_said_is_not_cash(self):
        extraction = read("I spent 15,000 on fuel")

        assert extraction.payment_method == ""
        assert extraction.payment_method == payments.UNSTATED

    def test_paying_a_bill_by_bank_transfer_is_still_an_expense(self):
        """Risk R112, and a live defect until this phase.

        `transfer` is in `_MOVED` and `bank` is in `_HOLDINGS`, which
        together are how "nimetoa benki elfu hamsini" is recognised as a
        withdrawal. So the commonest way there is to pay an electricity
        bill came back with **no type and no category** — `_is_transfer`
        fired, which blanks the kind and then refuses to infer a category
        from the words.
        """
        extraction = read("I paid 80,000 for electricity by bank transfer")

        assert extraction.kind == "expense"
        assert extraction.category == "utilities"
        assert extraction.amount == 80_000
        assert extraction.payment_method == "bank"
        assert extraction.uncertain == frozenset()

    def test_a_withdrawal_is_still_a_transfer(self):
        """The property the fix above had to leave standing.

        The difference is a marker: in "by bank transfer" the words say
        *how*, and in "nimetoa benki" they say *from where*. Only the
        first is consumed as a method.
        """
        extraction = read("Nimetoa benki elfu hamsini")

        assert extraction.kind is None
        assert "type" in extraction.uncertain
        assert extraction.payment_method == ""

    def test_a_withdrawal_in_english_is_still_a_transfer(self):
        extraction = read("I withdrew 50,000 from the bank")

        assert extraction.kind is None
        assert "type" in extraction.uncertain


# --- who it was paid to ---------------------------------------------------


class TestTheMerchant:
    @pytest.mark.parametrize(
        "sentence,merchant",
        [
            ("I paid 50,000 for groceries at Shoppers Supermarket", "Shoppers Supermarket"),
            ("I spent 15,000 on fuel at Puma", "Puma"),
            ("I paid 20,000 to Dr Mushi for medicine", "Dr Mushi"),
            ("I received 300,000 from Juma", "Juma"),
            ("Nimetumia elfu kumi kwa chakula kutoka Mama Ntilie", "Mama Ntilie"),
        ],
    )
    def test_a_name_after_a_marker(self, sentence, merchant):
        assert read(sentence).merchant == merchant

    def test_every_word_came_out_of_the_sentence(self):
        """Never invented, which is the whole discipline of this module.

        The goal name's rule (decision D402) applied to the one other
        field that is a noun phrase lifted out of free speech.
        """
        for sentence, _ in [
            (s, m)
            for s, m in [
                ("I paid 50,000 for groceries at Shoppers Supermarket", ""),
                ("I spent 15,000 on fuel at Puma", ""),
                ("I received 300,000 from Juma", ""),
            ]
        ]:
            merchant = read(sentence).merchant
            assert merchant
            for word in merchant.split():
                assert word.lower() in sentence.lower()

    def test_nothing_mentioned_is_an_empty_string(self):
        """And not a question.

        Most sentences about money name no shop, so asking would invent a
        question the sentence did not raise. The difference from a goal's
        name is that a goal has to have one and a transaction does not.
        """
        extraction = read("I spent 20,000 on lunch")

        assert extraction.merchant == ""
        assert "merchant" not in extraction.uncertain

    def test_a_category_word_is_not_a_merchant(self):
        """"From my business" names a category, not a payer.

        A merchant is what is **left** once every other reading has taken
        its words, which is the only safe way to find a proper noun in a
        transcript with no capital letters in it.
        """
        for sentence in [
            "I received 250,000 shillings from my business",
            "I earned 100,000 shillings from freelance work",
        ]:
            assert read(sentence).merchant == ""

    def test_a_name_stops_at_a_purpose_marker(self):
        """"To Dr Mushi for medicine" is a name and then a reason."""
        assert read("I paid 20,000 to Dr Mushi for medicine").merchant == "Dr Mushi"

    def test_a_name_is_at_most_three_words(self):
        extraction = read(
            "I paid 50,000 for groceries at Shoppers Supermarket Mikocheni Branch"
        )

        assert len(extraction.merchant.split()) <= voice.MAX_MERCHANT_WORDS

    def test_a_found_name_is_placed_rather_than_certain(self):
        """Decision D402's middle level, for D402's reason."""
        assert read("I spent 15,000 on fuel at Puma").confidence_for(
            voice.MERCHANT
        ) == voice.MEDIUM

    def test_silence_about_a_name_is_something_it_is_sure_of(self):
        assert read("I spent 15,000 on fuel").confidence_for(
            voice.MERCHANT
        ) == voice.HIGH


# --- the note -------------------------------------------------------------


class TestTheNote:
    def test_it_is_what_was_said(self):
        """The directive's *additional notes*, answered honestly.

        A rule reader cannot summarise, and the one thing it can write
        that is certainly not invented is the sentence itself. It is kept
        because the transcript exists only while the review screen is
        open: after a save this column is the only place the user's own
        words survive.
        """
        sentence = "I spent 15,000 shillings on fuel at Puma using cash"

        assert read(sentence).notes == sentence

    def test_it_is_never_longer_than_the_transcript(self):
        assert len(read("I spent 20,000 on lunch").notes) <= voice.MAX_TRANSCRIPTION


# --- a goal's deadline, by name ------------------------------------------


class TestAGoalsNamedDeadline:
    """The directive's third goal example, which named a month."""

    def test_the_directives_three_goals(self):
        wanted = [
            (
                "I want to save 3 million shillings to buy a motorcycle "
                "by December next year.",
                3_000_000,
                "2027-12-31",
            ),
            (
                "My target is to save 500,000 shillings for an emergency fund.",
                500_000,
                None,
            ),
            (
                "I want to save 2 million shillings for my holiday next June.",
                2_000_000,
                "2027-06-30",
            ),
        ]

        for sentence, target, deadline in wanted:
            goal = voice.extract_goal(sentence, today=TODAY)

            assert goal.target == target, sentence
            assert goal.target_date == deadline, sentence

    def test_a_month_with_no_day_is_the_end_of_it(self):
        """"By December" is a promise about a month.

        The last day of it is the latest moment that promise is still
        kept; proposing the 1st would hand somebody a deadline thirty
        days earlier than the one they said.
        """
        goal = voice.extract_goal(
            "I want to save 2 million for a car by June", today=TODAY
        )

        assert goal.target_date == "2027-06-30"

    def test_next_year_is_the_calendar_year_after_this_one(self):
        """And not a year added to whatever was resolved.

        Said in December, "December next year" has to mean next December
        and not the one after it; said in December, "Juni mwakani" has to
        mean the coming June and not the one after that. Only an absolute
        reading gets both right, which is why this is two assertions.
        """
        december = voice.extract_goal(
            "save 3 million for a motorcycle by December next year", today=TODAY
        )
        june = voice.extract_goal(
            "nataka kuweka akiba milioni mbili kwa ajili ya likizo Juni mwakani",
            today=TODAY,
        )

        assert december.target_date == "2027-12-31"
        assert june.target_date == "2027-06-30"

    def test_the_month_is_not_part_of_the_name(self):
        """The reason the mention is removed before the name is read.

        "2 million for my holiday next June" was named *holiday next
        June*, which is a goal called the wrong thing rather than a goal
        with no deadline.
        """
        goal = voice.extract_goal(
            "I want to save 2 million shillings for my holiday next June.",
            today=TODAY,
        )

        assert goal.name == "holiday"

    def test_a_day_in_a_deadline_is_not_added_to_the_target(self):
        goal = voice.extract_goal(
            "I want to save 2 million for a car by 5 June", today=TODAY
        )

        assert goal.target == 2_000_000
        assert goal.target_date == "2027-06-05"

    def test_a_span_still_works_where_no_month_is_named(self):
        """The reading this did not replace."""
        goal = voice.extract_goal(
            "I want to save 2 million for a car within 12 months", today=TODAY
        )

        assert goal.target == 2_000_000
        assert goal.target_date == "2027-12-15"

    def test_a_month_that_cannot_be_placed_is_marked(self):
        """Never silently dropped, like every other spoken deadline."""
        goal = voice.extract_goal(
            "I want to save 2 million for a car by 31 February", today=TODAY
        )

        assert voice.DEADLINE in goal.uncertain
        assert goal.target_date is None
