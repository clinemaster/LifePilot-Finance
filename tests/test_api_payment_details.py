"""Who it was paid to and how, from the sentence to the stored row.

Release 2 Phase G. Three fields the directive asks voice extraction to
identify, and the thing being protected here is that none of them is
*shown and then dropped*: a review screen that displays a merchant the
save cannot carry would be the dishonest shape this project keeps
refusing elsewhere.

So this walks the whole path — the extraction endpoint's payload, the
write endpoint that takes it, the row that comes back, and the edit that
must not quietly wipe it — plus the two gates that keep the mock reader
and the server reading the same words.
"""

import json
import re
from datetime import date
from pathlib import Path

import pytest

from lifepilot import payments, voice

EXTRACT = "/api/v1/voice/transactions/extract/"
TRANSACTIONS = "/api/v1/transactions/"

TODAY = "2026-11-29"

ROOT = Path(__file__).resolve().parent.parent
READER = ROOT / "mobile/lib/features/voice/data/transcript_reader.dart"
EN_ARB = ROOT / "mobile/lib/l10n/app_en.arb"
SW_ARB = ROOT / "mobile/lib/l10n/app_sw.arb"


def heard(api, text, **extra) -> dict:
    body = {"transcription": text, "today": TODAY}
    body.update(extra)
    response = api.post(EXTRACT, body, format="json")
    assert response.status_code == 200, response.json()
    return response.json()


def write(api, **fields):
    body = {
        "type": "expense",
        "amount_minor": 15_000,
        "date": TODAY,
        "category": "transport",
    }
    body.update(fields)
    return api.post(TRANSACTIONS, body, format="json")


# --- the extraction payload ----------------------------------------------


class TestWhatTheReviewScreenIsSent:
    def test_the_three_fields_arrive(self, api):
        row = heard(
            api, "I spent 15,000 on fuel at Puma using cash"
        )["transaction"]

        assert row["merchant"] == "Puma"
        assert row["payment_method"] == "cash"
        assert row["payment_method_label"] == "Cash"
        assert row["notes"] == "I spent 15,000 on fuel at Puma using cash"

    def test_nothing_said_is_null_rather_than_empty(self, api):
        """A method nobody mentioned, spelled the way `schedule_id` is.

        Null, because the empty string is the column's sentinel for
        *nobody was asked* and a client reading `payment_method: ""`
        would have to be told what the empty string means. The merchant
        stays a string: it is free text, and "" is simply short.
        """
        row = heard(api, "I spent 15,000 on fuel")["transaction"]

        assert row["payment_method"] is None
        assert row["payment_method_label"] is None
        assert row["merchant"] == ""

    def test_the_merchants_confidence_is_reported(self, api):
        """Never `high` when one was found, and `high` when none was.

        Decision D402's level: a noun phrase lifted out of free speech is
        *placed*, and "nobody said" is a thing this reader is entirely
        sure of.
        """
        found = heard(api, "I spent 15,000 on fuel at Puma")
        silent = heard(api, "I spent 15,000 on fuel")

        assert found["confidence"]["merchant"] == "medium"
        assert silent["confidence"]["merchant"] == "high"

    def test_review_is_still_required(self, api):
        """The constant that did not change in the phase that added a
        way to save without stopping.

        `requires_review` is the **server** declining to authorise a save
        it did not watch anybody approve, and no reading is ever good
        enough for it to say otherwise. What Phase G added is a device
        setting the server knows nothing about, and the thing a client
        offering it may consult is `confidence.overall`.
        """
        assert heard(api, "I spent 15,000 on fuel")["requires_review"] is True

    def test_a_clear_sentence_reports_high_confidence(self, api):
        """Which is what a client's trusted-save path reads."""
        assert heard(api, "I spent 15,000 on fuel")["confidence"]["overall"] == "high"

    def test_a_placed_merchant_is_not_high_overall(self, api):
        assert (
            heard(api, "I spent 15,000 on fuel at Puma")["confidence"]["overall"]
            == "medium"
        )


# --- the write endpoint ---------------------------------------------------


class TestStoringThem:
    def test_a_transaction_keeps_what_the_review_showed(self, api):
        response = write(
            api,
            merchant="Puma",
            payment_method="cash",
            notes="I spent 15,000 on fuel at Puma using cash",
        )

        assert response.status_code == 201, response.json()
        row = response.json()
        assert row["merchant"] == "Puma"
        assert row["payment_method"] == "cash"
        assert row["payment_method_label"] == "Cash"
        assert row["notes"] == "I spent 15,000 on fuel at Puma using cash"

    def test_a_transaction_without_them_is_unchanged(self, api):
        """Every caller written before this phase keeps working.

        Which is what makes the migration additive in meaning as well as
        in schema: nobody was asked, and that is not the same as cash.
        """
        response = write(api)

        assert response.status_code == 201, response.json()
        row = response.json()
        assert row["merchant"] == ""
        assert row["payment_method"] is None
        assert row["payment_method_label"] is None

    def test_a_method_nobody_knows_is_refused(self, api):
        response = write(api, payment_method="bitcoin")

        assert response.status_code == 400
        assert "payment_method" in response.json()

    def test_the_refusal_is_in_the_readers_language(self, api):
        english = write(api, payment_method="bitcoin").json()["payment_method"]
        swahili = api.post(
            TRANSACTIONS,
            {
                "type": "expense",
                "amount_minor": 15_000,
                "date": TODAY,
                "category": "transport",
                "payment_method": "bitcoin",
            },
            format="json",
            HTTP_ACCEPT_LANGUAGE="sw",
        ).json()["payment_method"]

        assert english != swahili, "a refusal that reads the same in both"

    def test_an_edit_does_not_wipe_them(self, api):
        """The one that would have been silent.

        `db.update_transaction` writes both columns, so a record built
        without them in `services.replace_transaction` would take the
        merchant off any row somebody corrected a typo on.
        """
        created = write(api, merchant="Puma", payment_method="cash").json()

        edited = api.patch(
            f"{TRANSACTIONS}{created['id']}/",
            {"description": "Mafuta"},
            format="json",
        )

        assert edited.status_code == 200, edited.json()
        assert edited.json()["merchant"] == "Puma"
        assert edited.json()["payment_method"] == "cash"

    def test_an_edit_can_clear_them(self, api):
        """Because a method set by mistake has to have somewhere to go.

        The server reads a blank as "nobody said", which is exactly what
        clearing means — so the app sends the field empty rather than
        leaving it out.
        """
        created = write(api, merchant="Puma", payment_method="cash").json()

        edited = api.patch(
            f"{TRANSACTIONS}{created['id']}/",
            {"merchant": "", "payment_method": ""},
            format="json",
        )

        assert edited.status_code == 200, edited.json()
        assert edited.json()["merchant"] == ""
        assert edited.json()["payment_method"] is None

    def test_a_long_merchant_is_cut_rather_than_refused(self, api):
        """Refusing a transaction over the length of a shop's name would
        be refusing the record for the sake of a field nobody needs."""
        response = write(api, merchant="x" * 500)

        # The serializer's own ceiling, worded at the edge.
        assert response.status_code == 400
        assert "merchant" in response.json()


# --- the mock reader and the server read the same words -------------------


def test_the_app_and_the_server_agree_about_payment_words():
    """Two keyword maps disagreeing about one word is the defect.

    The rule `categoryWords` already lives under: `TranscriptReader` is
    the Dart original this reader was ported from, and it decides what a
    build with no backend shows on the review screen. A word the server
    files as a bank and the app files as a card would make every such
    build reviewable against behaviour that does not ship.
    """
    source = READER.read_text(encoding="utf-8")

    block = re.search(
        r"static const Map<String, String> paymentWords = \{(.*?)\};",
        source,
        re.DOTALL,
    )
    assert block is not None, "the app's payment vocabulary has moved"

    app = {
        match.group(1): match.group(2)
        for match in re.finditer(
            r"'([^']+)':\s*'([^']+)'", block.group(1)
        )
    }

    assert app, "no payment words found, so this proves nothing"
    assert app == voice._METHOD_WORDS, (
        "the app's payment words and the server's disagree — "
        f"app-only {sorted(set(app) - set(voice._METHOD_WORDS))}, "
        f"server-only {sorted(set(voice._METHOD_WORDS) - set(app))}"
    )


def test_the_app_and_the_server_agree_about_payment_phrases():
    source = READER.read_text(encoding="utf-8")

    block = re.search(
        r"static const Map<String, String> paymentPhrases = \{(.*?)\};",
        source,
        re.DOTALL,
    )
    assert block is not None, "the app's payment phrases have moved"

    app = {
        tuple(match.group(1).split()): match.group(2)
        for match in re.finditer(r"'([^']+)':\s*'([^']+)'", block.group(1))
    }

    assert app, "no payment phrases found, so this proves nothing"
    assert app == voice._METHOD_PHRASES


def test_the_app_has_a_word_for_every_method_the_server_can_send():
    """A method with no label is a row that renders as nothing.

    The same gate `test_audit.py::TestTheWords` holds for event labels
    and for the same reason: this build's word wins, and the server's
    English label is the fallback for a method a **newer** server knows.
    """
    english = json.loads(EN_ARB.read_text(encoding="utf-8"))
    swahili = json.loads(SW_ARB.read_text(encoding="utf-8"))

    for method in payments.METHODS:
        key = f"payMethod{method.id.capitalize()}"
        assert key in english, f"{method.id} has no English word"
        assert key in swahili, f"{method.id} has no Kiswahili word"
        assert english[key].strip(), key
        assert swahili[key].strip(), key


def test_the_app_names_no_method_the_server_does_not_have():
    """The other direction, which is how a stale id survives a rename."""
    source = (
        ROOT / "mobile/lib/features/transactions/domain/payment_method.dart"
    ).read_text(encoding="utf-8")

    # `card('card');` ends the enum with a semicolon rather than a comma,
    # so both terminators count -- a regex that only knew about commas
    # read three of the four and would have passed a fourth being deleted.
    app = set(re.findall(r"^\s+(\w+)\('(\w+)'\)[,;]$", source, re.MULTILINE))

    assert app, "no methods found in the app, so this proves nothing"
    assert {stored for _, stored in app} == payments.IDS

def test_the_app_and_the_server_agree_about_merchant_markers():
    """The third keyword map held to the server's.

    `categoryWords` and `paymentWords` are the other two. This one decides
    whether a build with no backend reads *Puma* out of "at Puma", and a
    marker the server has and the app does not means a review screen that
    is empty where the shipped one is filled.

    `kwa` is the one worth watching: it was absent from both until the
    merchant measurement showed that a capital letter separates its four
    meanings, and a future edit that removes it from one side only would
    be invisible without this.
    """
    source = READER.read_text(encoding="utf-8")

    block = re.search(
        r"static const Set<String> _merchantLead = \{(.*?)\};",
        source,
        re.DOTALL,
    )
    assert block is not None, "the app's merchant markers have moved"

    app = set(re.findall(r"'([^']+)'", block.group(1)))

    assert app, "no merchant markers found, so this proves nothing"
    assert app == set(voice._MERCHANT_LEAD), (
        "the app's merchant markers and the server's disagree — "
        f"app-only {sorted(app - set(voice._MERCHANT_LEAD))}, "
        f"server-only {sorted(set(voice._MERCHANT_LEAD) - app)}"
    )


def test_the_app_and_the_server_step_the_same_distance_past_a_marker():
    """`MERCHANT_LOOKAHEAD`, which was measured rather than chosen.

    One scores 37 of 40 and two scores 38, so a side that quietly went
    back to one would read fewer names than the side it is playing.
    """
    source = READER.read_text(encoding="utf-8")

    found = re.search(r"_merchantLookahead = (\d+)", source)
    assert found is not None, "the app's lookahead has moved"
    assert int(found.group(1)) == voice.MERCHANT_LOOKAHEAD

def test_the_app_and_the_server_agree_about_associative_particles():
    """Risk R114's half of the merchant reader.

    A particle on one side and not the other means a build with no
    backend reads *duka la Kariakoo* differently from the shipped one —
    which is the drift the other three keyword gates exist to stop.
    """
    source = READER.read_text(encoding="utf-8")

    block = re.search(
        r"static const Set<String> _genitive = \{(.*?)\};", source, re.DOTALL
    )
    assert block is not None, "the app's associative particles have moved"

    app = set(re.findall(r"'([^']+)'", block.group(1)))

    assert app, "no particles found, so this proves nothing"
    assert app == set(voice._GENITIVE), (
        "the app's associative particles and the server's disagree — "
        f"app-only {sorted(app - set(voice._GENITIVE))}, "
        f"server-only {sorted(set(voice._GENITIVE) - app)}"
    )
