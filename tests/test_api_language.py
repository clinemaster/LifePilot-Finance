"""What `Accept-Language` decides, and what it deliberately does not.

The app sends the header on every request. These pin down the three
things that matter: that it is read, that the question can still
override it, and that it never touches money.
"""

from datetime import date

import pytest

from lifepilot import assistant as brain
from lifepilot import db
from lifepilot.models import Transaction

#: The account every record in these tests belongs to.
#:
#: Ownership is a required argument since Phase 1B step 5 (Rule 5), so a test
#: names an owner like any other caller. The cross-account tests in
#: `test_isolation.py` pass their own ids instead.
OWNER = 1



def spend(ledger, amount_minor, category="food"):
    """One transaction, so the figures below are real ones."""
    db.add_transaction(
        ledger,
        Transaction(
            date=date(2026, 11, 20),
            description="Lunch",
            amount_cents=amount_minor,
            category=category,
            currency="TZS",
        ),
     owner_id=OWNER)


class FakeRequest:
    """Just enough of a request for `language.requested`."""

    def __init__(self, header=None):
        self.META = {} if header is None else {"HTTP_ACCEPT_LANGUAGE": header}


class TestReadingTheHeader:
    @pytest.mark.parametrize(
        "header, expected",
        [
            ("sw", brain.SWAHILI),
            ("en", brain.ENGLISH),
            # A phone reports a region. `sw_KE` and `sw-TZ` are the same
            # interface; a country difference that mattered would be a
            # currency, which the profile asks about separately.
            ("sw-TZ", brain.SWAHILI),
            ("sw_KE", brain.SWAHILI),
            ("en-GB", brain.ENGLISH),
            # A browser sends a weighted list.
            ("sw-TZ,sw;q=0.9,en;q=0.8", brain.SWAHILI),
            ("en-US,en;q=0.9,sw;q=0.5", brain.ENGLISH),
            # Unsupported falls back rather than refusing: a header the
            # server does not know is not a reason to give no answer.
            ("fr-FR,fr;q=0.9", brain.ENGLISH),
            ("", brain.ENGLISH),
            (None, brain.ENGLISH),
            ("   ", brain.ENGLISH),
            # A list whose only known entry is second still counts.
            ("fr,sw;q=0.7", brain.SWAHILI),
        ],
    )
    def test_reads_a_language_tag(self, header, expected):
        from api import language

        assert language.requested(FakeRequest(header)) == expected


def ask(api, question, header):
    return api.post(
        "/api/v1/assistant/chat/",
        {"message": question},
        format="json",
        HTTP_ACCEPT_LANGUAGE=header,
    )


class TestTheAssistantAnswersInIt:
    def test_an_ambiguous_question_follows_the_header(self, api, ledger):
        # A question with no word the reader recognises as Kiswahili.
        # Before the header, every one of these was answered in English
        # however the user had set the app.
        spend(ledger, -12_500)

        swahili = ask(api, "Hmm?", "sw")
        english = ask(api, "Hmm?", "en")

        assert swahili.status_code == 200
        assert english.status_code == 200
        assert swahili.json()["response"] != english.json()["response"]

    def test_but_the_question_still_wins(self, api, ledger):
        # Someone reading the app in English who types a Kiswahili
        # question is asking in Kiswahili. Answering in English would be
        # answering a different person.
        spend(ledger, -12_500)

        body = ask(api, "Nilitumia kiasi gani mwezi huu?", "en").json()

        # Matched loosely: the figure comes from the ledger and only the
        # words are being checked.
        assert "mwezi huu" in body["response"].lower()
        assert "you have spent" not in body["response"].lower()

    def test_the_suggestions_follow_it_too(self, api):
        swahili = api.get(
            "/api/v1/assistant/usage/", HTTP_ACCEPT_LANGUAGE="sw"
        ).json()["suggested_questions"]
        english = api.get(
            "/api/v1/assistant/usage/", HTTP_ACCEPT_LANGUAGE="en"
        ).json()["suggested_questions"]

        assert swahili != english
        assert swahili == list(brain.OPENING_QUESTIONS[brain.SWAHILI])

    def test_an_explicit_query_parameter_still_wins(self, api):
        # It is how the web dashboard asks, and it is more specific than
        # a header the browser sent on its own.
        body = api.get(
            "/api/v1/assistant/usage/?language=sw", HTTP_ACCEPT_LANGUAGE="en"
        ).json()

        assert body["suggested_questions"] == list(
            brain.OPENING_QUESTIONS[brain.SWAHILI]
        )


class TestItNeverTouchesMoney:
    def test_the_currency_is_the_same_in_both(self, api, ledger):
        spend(ledger, -12_500)

        swahili = api.get(
            "/api/v1/dashboard/summary/", HTTP_ACCEPT_LANGUAGE="sw"
        ).json()
        english = api.get(
            "/api/v1/dashboard/summary/", HTTP_ACCEPT_LANGUAGE="en"
        ).json()

        # The rule the whole money design turns on: an amount is an
        # integer in a currency's minor units, and a header cannot
        # change either number.
        assert swahili["currency"] == english["currency"]
        assert swahili["currency_digits"] == english["currency_digits"]
        assert (
            swahili["totals"]["expense_minor"]
            == english["totals"]["expense_minor"]
        )

    def test_and_nothing_is_converted(self, api, ledger):
        spend(ledger, -12_500)

        # The month the transaction is actually in, not "this month".
        # It asked for the default period and the fixture dates its
        # spending to November 2026, so this passed every day until the
        # first of December and then failed with nothing changed.
        body = api.get(
            "/api/v1/dashboard/summary/?anchor=2026-11-20", HTTP_ACCEPT_LANGUAGE="sw"
        ).json()

        assert body["totals"]["expense_minor"] == 12500
        assert body["currency"] == "TZS"
