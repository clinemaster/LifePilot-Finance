"""Reading spoken sentences, over HTTP.

Two things are being protected here. The first is that the reader gets
real Kiswahili and English sentences right — the number systems run in
opposite directions, and almost every bug in this area is an amount off
by a factor of a thousand. The second, and the more important, is that
this endpoint cannot create anything: it returns a suggestion, and a
transaction only exists after the user posts one themselves.
"""

from datetime import date

import pytest

from lifepilot import voice

EXTRACT = "/api/v1/voice/transactions/extract/"
TRANSACTIONS = "/api/v1/transactions/"

TODAY = "2026-11-29"


def read(api, text, **extra):
    body = {"transcription": text, "today": TODAY}
    body.update(extra)
    return api.post(EXTRACT, body, format="json")


def heard(api, text, **extra) -> dict:
    response = read(api, text, **extra)
    assert response.status_code == 200, response.json()
    return response.json()


def money(api, text, **extra):
    return heard(api, text, **extra)["transaction"]


# --- the sentences this feature exists for --------------------------------


ENGLISH = [
    ("I spent five thousand shillings on lunch today.", "expense", 5_000, "food"),
    ("I paid ten thousand for transport.", "expense", 10_000, "transport"),
    (
        "I received two hundred thousand from my salary.",
        "income",
        200_000,
        "salary",
    ),
    (
        "I bought fuel for forty thousand shillings.",
        "expense",
        40_000,
        "transport",
    ),
    (
        "Yesterday I spent fifteen thousand on groceries.",
        "expense",
        15_000,
        "food",
    ),
    # `utilities`, not `bills`. Phase E retired `bills` from the picker
    # and re-pointed the seeded rules that fed it; `voice._CATEGORY_WORDS`
    # is a second keyword map and was missed, so these two cases went on
    # pinning a category no picker offers. Found in Phase F.
    (
        "I paid the electricity bill, thirty thousand.",
        "expense",
        30_000,
        "utilities",
    ),
    (
        "I earned fifty thousand from freelance work.",
        "income",
        50_000,
        "freelance",
    ),
    (
        "I bought medicine for twelve thousand five hundred.",
        "expense",
        12_500,
        "health",
    ),
]

SWAHILI = [
    (
        "Nimetumia shilingi elfu tano kwa chakula leo.",
        "expense",
        5_000,
        "food",
    ),
    ("Nimelipa elfu kumi kwa usafiri.", "expense", 10_000, "transport"),
    ("Nimepokea laki mbili za mshahara.", "income", 200_000, "salary"),
    (
        "Nimenunua mafuta ya gari kwa shilingi elfu arobaini.",
        "expense",
        40_000,
        "transport",
    ),
    (
        "Jana nilitumia elfu kumi na tano kununua bidhaa za nyumbani.",
        "expense",
        15_000,
        "shopping",
    ),
    (
        "Nimelipa bili ya umeme shilingi elfu thelathini.",
        "expense",
        30_000,
        "utilities",
    ),
    ("Nimepata elfu hamsini kwa kazi ya ziada.", "income", 50_000, "freelance"),
    (
        "Nimenunua dawa kwa shilingi elfu kumi na mbili na mia tano.",
        "expense",
        12_500,
        "health",
    ),
]


class TestEnglish:
    @pytest.mark.parametrize("sentence,kind,amount,category", ENGLISH)
    def test_it_reads_the_sentence(self, api, sentence, kind, amount, category):
        got = money(api, sentence)

        assert got["type"] == kind
        assert got["amount_minor"] == amount
        assert got["category"] == category

    def test_it_recognises_the_language(self, api):
        assert heard(api, ENGLISH[0][0])["language"] == "en"


class TestSwahili:
    @pytest.mark.parametrize("sentence,kind,amount,category", SWAHILI)
    def test_it_reads_the_sentence(self, api, sentence, kind, amount, category):
        got = money(api, sentence)

        assert got["type"] == kind
        assert got["amount_minor"] == amount
        assert got["category"] == category

    def test_it_recognises_the_language(self, api):
        assert heard(api, SWAHILI[0][0])["language"] == "sw"

    def test_the_verb_carries_the_direction(self, api):
        """Kiswahili says which way money went in the verb.

        *Nimetumia* is "I spent" and *nimepokea* is "I received"; there is
        no separate word to key on, which is why the reader keys on verbs.
        """
        assert money(api, "Nimetumia elfu tano")["type"] == "expense"
        assert money(api, "Nimepokea elfu tano")["type"] == "income"


# --- numbers, which is where this breaks ----------------------------------


class TestSpokenAmounts:
    @pytest.mark.parametrize(
        "spoken,expected",
        [
            ("elfu tano", 5_000),
            ("elfu kumi", 10_000),
            ("elfu hamsini", 50_000),
            ("laki moja", 100_000),
            ("laki mbili", 200_000),
            ("laki tano", 500_000),
            ("milioni moja", 1_000_000),
            ("laki mbili na elfu kumi", 210_000),
        ],
    )
    def test_kiswahili_puts_the_scale_first(self, api, spoken, expected):
        assert money(api, f"nimetumia {spoken} kwa chakula")["amount_minor"] == expected

    @pytest.mark.parametrize(
        "spoken,expected",
        [
            ("five thousand", 5_000),
            ("ten thousand", 10_000),
            ("fifteen thousand", 15_000),
            ("forty five thousand", 45_000),
            ("one hundred thousand", 100_000),
            ("two hundred thousand", 200_000),
            ("one million", 1_000_000),
            ("twelve thousand five hundred", 12_500),
        ],
    )
    def test_english_puts_it_last(self, api, spoken, expected):
        assert money(api, f"I spent {spoken} on food")["amount_minor"] == expected

    def test_a_joiner_inside_a_number_does_not_split_it(self, api):
        """*elfu kumi na tano* is fifteen thousand, not ten thousand and five.

        The same `na` separates groups in *laki mbili na elfu kumi*. One
        token of lookahead is what tells them apart, and getting it wrong
        is a factor-of-a-thousand error on a real sentence.
        """
        assert money(api, "nimetumia elfu kumi na tano kwa chakula")[
            "amount_minor"
        ] == 15_000
        assert money(api, "nimetumia laki mbili na elfu kumi kwa chakula")[
            "amount_minor"
        ] == 210_000

    def test_written_digits_are_read(self, api):
        assert money(api, "I spent 45000 on food")["amount_minor"] == 45_000

    def test_grouped_digits_are_read(self, api):
        assert money(api, "I spent 12,500 on food")["amount_minor"] == 12_500

    def test_a_decimal_is_subunits_where_the_currency_has_them(self, api):
        got = money(api, "I spent 12.50 dollars on food")

        assert got["currency"] == "USD"
        assert got["amount_minor"] == 1_250

    def test_the_same_digits_in_shillings_are_not_split(self, api):
        """TZS has no subunit, so a dot there is digit grouping.

        Reading "12.50" as twelve shillings fifty cents in a currency with
        no cents would quietly divide the amount by a hundred.
        """
        assert money(api, "nimetumia shilingi 12.50 kwa chakula")[
            "amount_minor"
        ] == 1_250

    def test_an_amount_with_no_number_is_not_invented(self, api):
        body = heard(api, "nimelipia umeme leo")

        assert body["transaction"]["amount_minor"] is None
        assert "amount" in body["uncertain"]


class TestCurrency:
    def test_a_named_currency_wins(self, api):
        assert money(api, "I spent fifty dollars on food")["currency"] == "USD"

    def test_an_unnamed_one_falls_back_to_the_account(self, api):
        assert money(api, "I spent five thousand on food")["currency"] == "TZS"

    def test_a_client_may_say_which_currency_the_account_uses(self, api):
        assert money(api, "I spent fifty on food", currency="KES")["currency"] == "KES"

    def test_two_currencies_in_one_sentence_go_to_the_user(self, api):
        body = heard(api, "I spent fifty dollars and ten pounds on food")

        assert "currency" in body["uncertain"]
        assert body["warnings"]

    def test_an_unsupported_currency_is_refused(self, api):
        assert read(api, "I spent fifty on food", currency="XYZ").status_code == 400

    def test_nothing_is_ever_converted(self, api):
        """There are no exchange rates in LifePilot, here least of all."""
        got = money(api, "I spent fifty dollars on food", currency="TZS")

        assert got["currency"] == "USD"
        assert got["amount_minor"] == 5_000


class TestDates:
    def test_today(self, api):
        assert money(api, "I spent five thousand on food today")["date"] == TODAY

    def test_yesterday(self, api):
        assert money(api, "I spent five thousand on food yesterday")[
            "date"
        ] == "2026-11-28"

    def test_kiswahili_relative_days(self, api):
        assert money(api, "jana nimetumia elfu tano kwa chakula")["date"] == "2026-11-28"
        assert money(api, "juzi nimetumia elfu tano kwa chakula")["date"] == "2026-11-27"

    def test_an_explicit_date(self, api):
        assert money(api, "I spent five thousand on food on 2026-11-02")[
            "date"
        ] == "2026-11-02"

    def test_a_vague_day_is_asked_about_rather_than_guessed(self, api):
        """"Last week" is a real thing to say and an impossible thing to file."""
        body = heard(api, "last week I spent five thousand on food")

        assert "date" in body["uncertain"]
        # Still defaulted to something sane, and still flagged.
        assert body["transaction"]["date"] == TODAY
        assert "date" in body["questions"]

    def test_nothing_said_about_time_means_now(self, api):
        assert money(api, "I spent five thousand on food")["date"] == TODAY

    def test_a_future_date_is_not_accepted(self, api):
        body = heard(api, "I spent five thousand on food on 2027-01-01")

        assert body["transaction"]["date"] == TODAY


class TestCategories:
    def test_an_unknown_subject_is_asked_about(self, api):
        body = heard(api, "I spent five thousand on a thing")

        assert body["transaction"]["category"] is None
        assert "category" in body["uncertain"]
        assert "category" in body["questions"]

    def test_a_category_from_the_other_side_is_not_used(self, api):
        """"Salary" in a sentence about spending says nothing about what on."""
        body = heard(api, "I spent five thousand of my salary")

        assert body["transaction"]["category"] is None

    def test_the_spoken_word_becomes_the_description(self, api):
        got = money(api, "I spent five thousand on groceries")

        assert got["category"] == "food"
        assert got["description"] == "Groceries"

    def test_only_categories_that_exist_are_returned(self, api):
        """Every category in a response is one the catalogue really has."""
        from lifepilot import categories as catalogue

        for sentence, kind, _, _ in ENGLISH + SWAHILI:
            got = money(api, sentence)
            assert catalogue.find(got["category"], got["type"]) is not None


class TestAmbiguity:
    def test_an_unreadable_sentence_marks_everything(self, api):
        body = heard(api, "hello there")

        assert set(body["uncertain"]) >= {"type", "amount", "category"}
        assert body["confidence"]["overall"] == "low"

    def test_a_missing_direction_is_asked_about(self, api):
        """Only when it is genuinely missing.

        This used to say "five thousand shillings for food", which is
        not ambiguous at all: food is a spending category, so the
        direction was there to be read. A bare amount is the real case.
        """
        body = heard(api, "five thousand shillings")

        assert body["transaction"]["type"] is None
        assert "type" in body["uncertain"]
        assert "money in or money out" in body["questions"]["type"]

    def test_but_a_category_settles_it_without_asking(self, api):
        """A bajaji is money out and a mshahara is money in.

        Thirteen of the fourteen categories sit on exactly one side of
        the ledger, and "Bajaji elfu tatu" is how somebody actually
        records a fare — no verb, no ambiguity, and no reason to make
        them answer a question the sentence already answered.
        """
        for said, expected in (
            ("five thousand shillings for food", "expense"),
            ("Bajaji elfu tatu", "expense"),
            ("Luku elfu ishirini", "expense"),
            ("Mshahara laki tano", "income"),
        ):
            body = heard(api, said)

            assert body["transaction"]["type"] == expected, said
            assert "type" not in body["uncertain"], said

    def test_and_the_one_category_on_both_sides_still_asks(self, api):
        """`other` names the thing and not the direction."""
        body = heard(api, "other five thousand")

        assert body["transaction"]["type"] is None
        assert "type" in body["uncertain"]

    def test_the_questions_are_sentences_not_scores(self, api):
        body = heard(api, "hello there")

        for question in body["questions"].values():
            assert question[0].isupper()
            assert "confidence" not in question.lower()
            assert "%" not in question


# --- what this endpoint is not allowed to do ------------------------------


class TestItNeverSaves:
    def test_a_clean_extraction_creates_no_transaction(self, api):
        heard(api, "I spent five thousand shillings on lunch today.")

        assert api.get(TRANSACTIONS).json()["count"] == 0

    def test_not_even_a_dozen_of_them(self, api):
        for sentence, _, _, _ in ENGLISH:
            heard(api, sentence)

        assert api.get(TRANSACTIONS).json()["count"] == 0

    def test_it_always_says_review_is_required(self, api):
        """A constant, not a computed flag.

        There is no extraction good enough to skip the user, so a client
        reading this field must never find it false.
        """
        for sentence in (ENGLISH[0][0], "hello there", SWAHILI[0][0]):
            assert heard(api, sentence)["requires_review"] is True

    def test_the_endpoint_does_not_answer_a_get(self, api):
        assert api.get(EXTRACT).status_code == 405

    def test_saving_is_a_separate_request_the_user_makes(self, api):
        """The whole flow, as the app performs it."""
        suggestion = money(api, "I spent five thousand shillings on lunch today.")
        assert api.get(TRANSACTIONS).json()["count"] == 0

        created = api.post(
            TRANSACTIONS,
            {
                "type": suggestion["type"],
                "amount_minor": suggestion["amount_minor"],
                "currency": suggestion["currency"],
                "category": suggestion["category"],
                "date": suggestion["date"],
                "description": suggestion["description"] or "Lunch",
            },
            format="json",
        )

        assert created.status_code == 201
        assert api.get(TRANSACTIONS).json()["count"] == 1


class TestProviderOutputIsUntrusted:
    """`validate` re-checks the reader, including the one we wrote.

    A model asked for JSON will eventually invent a category id, and the
    one place that must not happen is the form a user is about to
    confirm.
    """

    def _checked(self, **overrides):
        from datetime import date as Date

        from api.extraction import validate

        fields = {
            "transcription": "whatever",
            "language": "en",
            "kind": "expense",
            "amount": 5_000,
            "currency": "TZS",
            "category": "food",
            "date": "2026-11-29",
            "description": "Lunch",
        }
        fields.update(overrides)
        return validate(voice.Extraction(**fields), today=Date(2026, 11, 29))

    def test_an_invented_category_is_dropped_and_asked_about(self):
        checked = self._checked(category="artisanal-coffee")

        assert checked.category is None
        assert voice.CATEGORY in checked.uncertain

    def test_a_category_from_the_wrong_side_is_dropped(self):
        checked = self._checked(kind="expense", category="salary")

        assert checked.category is None

    def test_an_invented_transaction_type_is_dropped(self):
        checked = self._checked(kind="refund")

        assert checked.kind is None
        assert voice.TYPE in checked.uncertain

    def test_a_negative_amount_is_dropped(self):
        checked = self._checked(amount=-5_000)

        assert checked.amount is None
        assert voice.AMOUNT in checked.uncertain

    def test_an_absurd_amount_is_dropped(self):
        checked = self._checked(amount=9_000_000_000_000_000)

        assert checked.amount is None

    def test_a_boolean_is_not_an_amount(self):
        assert self._checked(amount=True).amount is None

    def test_an_unsupported_currency_falls_back_and_is_flagged(self):
        checked = self._checked(currency="XYZ")

        assert checked.currency == "TZS"
        assert voice.CURRENCY in checked.uncertain

    def test_a_malformed_date_is_replaced_and_flagged(self):
        checked = self._checked(date="not-a-day")

        assert checked.date == "2026-11-29"
        assert voice.DATE in checked.uncertain

    def test_a_runaway_description_is_cut(self):
        assert len(self._checked(description="x" * 5_000).description) == 120

    def test_nothing_is_dropped_silently(self):
        """Every field that fails is cleared *and* marked.

        Clearing without marking would show the user a form with a blank
        they had no reason to look at.
        """
        checked = self._checked(category="invented", kind="nonsense", amount=0)

        assert {voice.CATEGORY, voice.TYPE, voice.AMOUNT} <= checked.uncertain


# --- refusals -------------------------------------------------------------


class TestRefusals:
    def test_empty_text_is_refused(self, api):
        response = read(api, "   ")

        assert response.status_code == 400
        assert "transcription" in response.json()

    def test_a_missing_field_is_refused(self, api):
        assert api.post(EXTRACT, {"today": TODAY}, format="json").status_code == 400

    def test_a_non_string_transcription_is_refused(self, api):
        response = api.post(
            EXTRACT, {"transcription": 42, "today": TODAY}, format="json"
        )

        assert response.status_code == 400

    def test_an_overlong_transcription_is_refused(self, api):
        response = read(api, "nimetumia elfu tano " * 60)

        assert response.status_code == 400
        assert "transcription" in response.json()

    def test_a_language_this_does_not_read_is_refused(self, api):
        response = read(api, "j'ai dépensé cinq mille", language="fr")

        assert response.status_code == 400
        assert "language" in response.json()

    def test_a_locale_is_accepted_as_a_language(self, api):
        """A recogniser reports "sw-TZ"; the reader wants "sw"."""
        assert read(api, "nimetumia elfu tano", language="sw-TZ").status_code == 200
        assert read(api, "I spent five thousand", language="en-US").status_code == 200

    def test_a_malformed_today_is_refused(self, api):
        response = api.post(
            EXTRACT,
            {"transcription": "I spent five thousand", "today": "Tuesday"},
            format="json",
        )

        assert response.status_code == 400
        assert "today" in response.json()

    def test_an_unconfigured_provider_says_so_without_pretending(
        self, api, settings_override
    ):
        with settings_override(LIFEPILOT_EXTRACTION_PROVIDER="some-model"):
            response = read(api, "I spent five thousand on food")

        assert response.status_code == 503
        # Not a fabricated extraction, and not a stack trace.
        assert "yourself" in response.json()["detail"]

    def test_a_provider_that_throws_does_not_leak_a_trace(self, api, monkeypatch):
        import api.voice as endpoint

        class Broken:
            name = "broken"
            sends_text_offsite = False

            def extract(self, *args, **kwargs):
                raise RuntimeError("api key sk-secret-123 rejected upstream")

        monkeypatch.setattr(endpoint, "provider", Broken)

        response = read(api, "I spent five thousand on food")

        assert response.status_code == 503
        assert "sk-secret" not in str(response.json())
        assert "RuntimeError" not in str(response.json())


# --- the door -------------------------------------------------------------


class TestAuthentication:
    def test_reading_needs_the_owner(self, anon):
        response = anon.post(
            EXTRACT, {"transcription": "I spent five thousand"}, format="json"
        )

        assert response.status_code in (401, 403)

    def test_a_stranger_is_turned_away(self, api):
        api.credentials(HTTP_AUTHORIZATION="Bearer stranger-token")

        assert read(api, "I spent five thousand").status_code in (401, 403)

    def test_no_credential_is_ever_in_a_response(self, api):
        body = heard(api, "I spent five thousand on food")

        text = str(body)
        for leak in ("key", "secret", "token", "password"):
            assert leak not in text.lower()

    def test_the_engine_is_named_but_not_described(self, api):
        body = heard(api, "I spent five thousand on food")

        assert body["engine"] == "rules"
        # And the client is told whether the sentence left the server.
        assert body["text_left_server"] is False


# --- privacy --------------------------------------------------------------


def test_the_transcription_is_not_logged(api, caplog):
    """A log file should not say what someone spent money on."""
    import logging

    secret = "I spent four hundred thousand on a private hospital bill"

    with caplog.at_level(logging.DEBUG):
        heard(api, secret)

    assert "private hospital" not in caplog.text
    assert "four hundred thousand" not in caplog.text
    # What it does say is enough to debug with.
    assert "provider=rules" in caplog.text


def test_the_amount_is_not_logged(api, caplog):
    import logging

    with caplog.at_level(logging.DEBUG):
        heard(api, "nimetumia laki tano kwa dawa")

    assert "500000" not in caplog.text


def test_the_rate_limit_stops_a_runaway_client(api, monkeypatch):
    """A loop in a client cannot run up a bill against a paid provider.

    The ceiling is lowered for the length of this test, because the point
    is that one exists — not that it sits at any particular number. It is
    patched on the throttle's own rate table rather than through
    settings, since DRF reads that table once per instance and a client
    mid-session is already holding the old answer.
    """
    from api.voice import VoiceExtractionThrottle

    monkeypatch.setattr(VoiceExtractionThrottle, "THROTTLE_RATES", {"voice": "3/min"})

    codes = [read(api, "I spent five thousand on food").status_code for _ in range(5)]

    assert codes[:3] == [200, 200, 200]
    assert codes[3] == 429
    assert codes[4] == 429


def test_the_rate_limit_is_configurable():
    """A deployment can lower it without editing code."""
    from django.conf import settings

    assert settings.REST_FRAMEWORK["DEFAULT_THROTTLE_RATES"]["voice"] == (
        settings.LIFEPILOT_VOICE_RATE
    )


def test_the_throttle_is_keyed_by_account_not_by_a_primary_key(api):
    """The throttle keys on the account's email, not its primary key.

    DRF's own `UserRateThrottle` reaches for `user.pk`. There is a pk since
    step 3, but the email is the key this throttle is defined on, and a
    stub user carrying only an email still has to work — which is what
    this asserts.
    """
    from api.voice import VoiceExtractionThrottle

    class Request:
        user = type("Owner", (), {"email": "amina.hassan@gmail.com"})()

    key = VoiceExtractionThrottle().get_cache_key(Request(), None)

    assert key.startswith("throttle_voice_")
    # Hashed: a cache backend is not a place to leave an address lying
    # around.
    assert "amina" not in key


# --- a half is half -------------------------------------------------------


class TestHalves:
    """"Nusu" is said constantly about money here and read as nothing.

    "Milioni mbili na nusu" came back as two million, "laki tatu na
    nusu" as three hundred thousand, "nusu milioni" as a whole one —
    each of them silently, with nothing marked uncertain, so the review
    screen showed a confident wrong figure. That is the worst shape a
    bug can take in this app: a wrong number that looks checked.
    """

    @pytest.mark.parametrize(
        "spoken,expected",
        [
            # Kiswahili puts the half after the scale.
            ("laki tatu na nusu", 350_000),
            ("milioni mbili na nusu", 2_500_000),
            ("elfu tano na nusu", 5_500),
            ("elfu sitini na nusu", 60_500),
            ("milioni na nusu", 1_500_000),
            # And before it, when the multiplier is one.
            ("nusu milioni", 500_000),
            ("nusu laki", 50_000),
            # English puts it before, with an article in between — which
            # used to end the number early.
            ("two and a half million", 2_500_000),
            ("one and a half million", 1_500_000),
            ("half a million", 500_000),
        ],
    )
    def test_a_half_is_half_of_the_scale(self, api, spoken, expected):
        assert money(api, f"nimetumia {spoken} kwa chakula")[
            "amount_minor"
        ] == expected

    @pytest.mark.parametrize(
        "spoken,expected",
        [
            ("elfu kumi na tano", 15_000),
            ("laki nne na elfu hamsini", 450_000),
            ("two hundred thousand", 200_000),
            ("a thousand", 1_000),
        ],
    )
    def test_the_numbers_that_already_worked_still_do(self, api, spoken, expected):
        assert money(api, f"nimetumia {spoken} kwa chakula")[
            "amount_minor"
        ] == expected

    def test_a_half_with_no_scale_is_not_guessed_at(self, api):
        """Half a shilling is not what anybody means, so it is not added."""
        assert money(api, "nimetumia nusu kwa chakula")["amount_minor"] is None


# --- money moved is not money spent ---------------------------------------


class TestTransfers:
    """A withdrawal booked as an expense is counted twice.

    Once when the cash leaves the bank and again when it is actually
    spent — which is the whole reason `reports.py` excludes transfers
    from every total. This ledger has no third kind and no `transfers`
    category that `services` would accept, so voice cannot file one. It
    can refuse to pretend, which is what the person who said it would
    want.
    """

    MOVED = [
        "Nimehamisha laki mbili kwenda akiba",
        "Uhamisho wa elfu hamsini kwenda NMB",
        "Nimehamisha milioni moja kutoka benki kwenda akiba",
        "Nimeweka benki laki moja",
        "Nimetoa benki elfu hamsini",
        "ATM withdrawal elfu hamsini",
    ]

    @pytest.mark.parametrize("spoken", MOVED)
    def test_a_transfer_is_never_filed_as_income_or_an_expense(self, api, spoken):
        heard_it = heard(api, spoken)

        assert heard_it["transaction"]["type"] is None
        assert "type" in heard_it["uncertain"]

    @pytest.mark.parametrize("spoken", MOVED)
    def test_the_amount_is_still_read(self, api, spoken):
        """Asking about the direction is not an excuse to lose the figure."""
        assert heard(api, spoken)["transaction"]["amount_minor"] is not None

    @pytest.mark.parametrize("spoken", MOVED)
    def test_it_says_why_it_is_asking(self, api, spoken):
        warnings = " ".join(heard(api, spoken)["warnings"])

        assert "uhamisho" in warnings.lower() or "transfer" in warnings.lower()

    def test_the_reason_is_given_in_kiswahili_for_a_kiswahili_sentence(self, api):
        warnings = " ".join(heard(api, "Nimehamisha laki mbili kwenda akiba")["warnings"])

        assert "uhamisho" in warnings.lower()
        assert "transfer between" not in warnings.lower()

    @pytest.mark.parametrize(
        "spoken",
        [
            # "Nimetoa" is also plain spending — it is the bank that
            # makes it a transfer, not the verb.
            "Nimetoa elfu tano kwa chakula",
            "Nimetoa elfu mbili kwa daladala",
        ],
    )
    def test_giving_money_for_something_is_still_spending(self, api, spoken):
        assert money(api, spoken)["type"] == "expense"


# --- the words a Tanzanian actually uses ----------------------------------


class TestWordsThatWereMissing:
    @pytest.mark.parametrize(
        "spoken,kind,category",
        [
            # "Karo" is what a parent calls school fees; only "ada ya
            # shule" was read, and it is the less common of the two.
            ("Nimelipa karo elfu themanini", "expense", "education"),
            ("Nimelipa ada ya shule laki tatu", "expense", "education"),
            # Sales are business income and nothing else. "Bidhaa"
            # (goods) is deliberately not here: "kununua bidhaa za
            # nyumbani" is household shopping.
            ("Mauzo ya leo elfu hamsini", "income", "business"),
        ],
    )
    def test_it_is_read_without_asking(self, api, spoken, kind, category):
        heard_it = heard(api, spoken)

        assert heard_it["transaction"]["type"] == kind
        assert heard_it["transaction"]["category"] == category
        assert "category" not in heard_it["uncertain"]
        assert "type" not in heard_it["uncertain"]
