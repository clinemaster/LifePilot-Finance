"""A refusal that reaches someone reads in their language.

Phase 19 translated the app. These are the sentences the *server*
writes: a rejected form, a query parameter the server will not guess
at, a closed door, a provider that is down. They used to be English
however the app was set, which was the one gap that phase left open.

The shape of the check is deliberately end-to-end — a real request with
a real header, asserting on the body a phone would receive — because
the thing that was broken was never the catalogue. It was that nothing
consulted it.
"""

from datetime import date

import pytest

from lifepilot import refusals
from lifepilot.models import Transaction
from lifepilot import db

#: The account every record in these tests belongs to.
#:
#: Ownership is a required argument since Phase 1B step 5 (Rule 5), so a test
#: names an owner like any other caller. The cross-account tests in
#: `test_isolation.py` pass their own ids instead.
OWNER = 1



def spend(ledger, amount_minor=-12_500, category="food"):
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


def in_swahili(api, method, url, body=None):
    """One request, asking to be refused in Kiswahili."""
    if method == "get":
        return api.get(url, HTTP_ACCEPT_LANGUAGE="sw")
    return getattr(api, method)(
        url, body or {}, format="json", HTTP_ACCEPT_LANGUAGE="sw"
    )


def only_message(response):
    """The one sentence a field-keyed 400 carries."""
    body = response.json()
    assert len(body) >= 1, body
    field, messages = next(iter(body.items()))
    assert isinstance(messages, list), (field, messages)
    return messages[0]


# --- the catalogue itself ---------------------------------------------------


class TestTheCatalogue:
    def test_every_entry_has_both_languages(self):
        missing = [
            code
            for code, entry in refusals.CATALOGUE.items()
            if set(entry) != set(refusals.LANGUAGES)
        ]
        assert missing == []

    def test_no_entry_is_blank(self):
        blank = [
            (code, tongue)
            for code, entry in refusals.CATALOGUE.items()
            for tongue, text in entry.items()
            if not text.strip()
        ]
        assert blank == []

    def test_the_two_languages_take_the_same_parts(self):
        """A part named in one and not the other is a sentence that breaks.

        `written` swallows a `KeyError` so a bad format cannot turn a
        400 into a 500, which means a mismatch here would otherwise show
        up as a message with the parts silently missing.
        """
        import re

        parts = lambda text: set(re.findall(r"\{(\w+)\}", text))
        mismatched = {
            code: {t: sorted(parts(text)) for t, text in entry.items()}
            for code, entry in refusals.CATALOGUE.items()
            if parts(entry[refusals.ENGLISH]) != parts(entry[refusals.SWAHILI])
        }
        assert mismatched == {}

    def test_nothing_was_left_untranslated(self):
        """An entry identical in both languages is one nobody translated.

        A handful genuinely are the same — none, as it turns out, but
        the assertion is written to allow it rather than to forbid a
        word like "null" from appearing twice.
        """
        identical = [
            code
            for code, entry in refusals.CATALOGUE.items()
            if entry[refusals.ENGLISH] == entry[refusals.SWAHILI]
        ]
        assert len(identical) <= 2, identical

    def test_an_unknown_code_returns_itself_rather_than_raising(self):
        # The error path must not have an error path.
        assert refusals.written("no.such.code", "sw") == "no.such.code"

    def test_an_unrecognised_language_falls_back_to_english(self):
        assert refusals.written("not_found", "fr") == "Not found."
        assert refusals.written("not_found", None) == "Not found."

    def test_a_missing_part_does_not_raise(self):
        # Worse than a sentence with a hole in it would be a 500 where a
        # 400 belonged.
        assert refusals.written("currency.unsupported", "sw")

    def test_a_part_called_code_does_not_collide_with_the_code(self):
        written = refusals.written("currency.unsupported", "en", code="XYZ")
        assert written == "Unsupported currency: XYZ."


class TestEveryRaisedCodeExists:
    """Nothing raises a code the catalogue has never heard of.

    `written` returns an unknown code verbatim, which keeps a typo from
    becoming a 500 — and would also let one ship as the user-facing
    sentence "budget.amont.required". This is what stops that: the
    source is read, every code passed to a refusal is collected, and
    each one has to be in the catalogue.
    """

    #: Every refusal that takes a code.
    NAMES = {
        "InvalidTransaction",
        "InvalidBudget",
        "InvalidGoal",
        "InvalidTranscription",
        "InvalidQuestion",
        "InvalidPreference",
        "InvalidPeriod",
        # Release 2 Phase A. `recurrence.validate` raises this and nothing
        # else does; without it here, twenty-one codes would be checked by
        # the dead-entry scan (which reads the source for the literal) and
        # by nothing that asks whether the catalogue has them.
        "InvalidSchedule",
        "BadRequest",
        "JobRefused",
        "ProviderUnavailable",
        # Phase 2. Each of these takes its code first — see `FIRST_ARG`.
        "StorageRefused",
        "JobFailed",
        "OcrUnavailable",
        "FieldCryptUnavailable",
    }

    #: The refusals whose code is the **first** argument rather than the
    #: second.
    #:
    #: A `Refused` names the field it is about and then the code; the ones
    #: here are about the request as a whole and so carry only a code. The
    #: scan has to know which is which, because reading the wrong argument
    #: means reading a field name and reporting it as a code that does not
    #: exist.
    FIRST_ARG = {
        "ProviderUnavailable",
        "StorageRefused",
        "JobFailed",
        "OcrUnavailable",
        "FieldCryptUnavailable",
    }

    @classmethod
    def raised_codes(cls):
        """Every literal code passed to a refusal, by reading the source.

        Both call shapes count. `InvalidGoal(...)` is an `ast.Name` and
        `savings.InvalidGoal(...)` is an `ast.Attribute`, and the first
        version of this scan looked only at the first — which is how ten
        sites in `db.py` and `services.py` kept their English sentences
        through a test suite that claimed to check for exactly that.
        """
        import ast
        import pathlib

        root = pathlib.Path(__file__).resolve().parent.parent
        found = []
        # `backend/lifepilot_api` joined the list in step 6: the storage
        # seam lives there, beside `database.py`, because `wallet` and
        # `notes` will both import it and neither should have to import the
        # finance app to do so. A code read only from there is read.
        for folder in (
            "src/lifepilot",
            "backend/api",
            "backend/lifepilot_api",
            # Phase 2 Stage 1, for the reason `lifepilot_api` joined in
            # step 6: background work raises its own codes and no feature
            # should have to import the finance app to reach them.
            "backend/jobs",
            # Phase 2 Stage 3: `wallet.ocr` raises its own codes, and the
            # dead-entry scan below flagged `wallet.ocr.unavailable` as
            # unused for the dull reason that nothing was reading this
            # folder.
            "backend/wallet",
            # Phase 2 Stage 6. The notepad's rule modules name their own
            # codes as constants — `folders.CYCLE`, `reminders.TOO_FAR` —
            # so that a view asks one question and gets back the code to
            # refuse with. Those constants are the only place some of them
            # are spelled.
            "backend/notes",
            "backend/meetings",
        ):
            for path in sorted((root / folder).glob("*.py")):
                tree = ast.parse(path.read_text(encoding="utf-8"))
                for node in ast.walk(tree):
                    if not isinstance(node, ast.Call) or not node.args:
                        continue
                    func = node.func
                    name = getattr(func, "id", None) or getattr(func, "attr", None)
                    if name not in cls.NAMES:
                        continue
                    # `Refused(field, code)`; `JobFailed(code)`.
                    index = 0 if name in cls.FIRST_ARG else 1
                    if len(node.args) <= index:
                        continue
                    wanted = node.args[index]
                    if isinstance(wanted, ast.Constant) and isinstance(wanted.value, str):
                        found.append((path.name, node.lineno, wanted.value))
        return found

    def test_the_scan_sees_both_call_shapes(self):
        """Guards the blind spot that let ten sites through.

        `db.py` raises `goals.InvalidGoal`, never a bare `InvalidGoal`,
        so a scan that cannot see an attribute call reports nothing
        wrong with that whole file.
        """
        files = {where for where, _, _ in self.raised_codes()}

        assert "db.py" in files
        assert "savings.py" in files

    def test_no_refusal_still_carries_a_sentence(self):
        """A code is lowercase and dotted; an English sentence is not."""
        sentences = [
            (where, line, code)
            for where, line, code in self.raised_codes()
            if " " in code or code != code.lower()
        ]
        assert sentences == []

    def test_there_are_refusals_to_check(self):
        # Guards against the scan silently finding nothing and passing.
        assert len(self.raised_codes()) > 50

    def test_each_one_is_in_the_catalogue(self):
        unknown = [
            (where, line, code)
            for where, line, code in self.raised_codes()
            if code not in refusals.CATALOGUE
        ]
        assert unknown == []

    def test_and_the_catalogue_has_nothing_nobody_uses(self):
        """Dead entries are worse than missing ones: they look translated.

        A plain search for the quoted code rather than a scan of call
        shapes: a code is reached half a dozen ways — raised, passed to
        `written`, named in `DRF_CODES`, handed to `refusal` — and a test
        that has to know each of them is a test that goes stale without
        ever failing.
        """
        import pathlib

        from tests.conftest import our_apps

        root = pathlib.Path(__file__).resolve().parent.parent
        # Derived rather than listed, for `tests.conftest.our_apps`'s reason:
        # this tuple named six folders and a code raised from a seventh app
        # read as **dead**, so the gate's own failure was to report a live
        # code as an orphan. An app added later is scanned the day it exists.
        sources = []
        for folder in ("src/lifepilot", "backend/lifepilot_api", *(
            f"backend/{app}" for app in our_apps()
        )):
            for path in (root / folder).glob("*.py"):
                if path.name == "refusals.py":
                    continue
                sources.append(path.read_text(encoding="utf-8"))
        joined = "\n".join(sources)

        orphans = [
            code for code in sorted(refusals.CATALOGUE) if f'"{code}"' not in joined
        ]
        assert orphans == [], orphans


# --- what a phone actually receives ----------------------------------------


class TestADomainRefusal:
    """Decided deep in the engine, read at the edge."""

    def test_a_budget_of_zero_is_refused_in_kiswahili(self, api):
        response = in_swahili(
            api,
            "post",
            "/api/v1/budgets/",
            {"budget_type": "overall", "amount_minor": 0, "month": "2026-11"},
        )

        assert response.status_code == 400
        assert only_message(response) == (
            "Bajeti inapaswa kuzidi sifuri ili iwe na maana."
        )

    def test_and_in_english_when_that_is_what_was_asked(self, api):
        response = api.post(
            "/api/v1/budgets/",
            {"budget_type": "overall", "amount_minor": 0, "month": "2026-11"},
            format="json",
            HTTP_ACCEPT_LANGUAGE="en",
        )

        assert only_message(response) == (
            "A budget has to be more than zero to mean anything."
        )

    def test_a_goal_with_no_name_is_refused_in_kiswahili(self, api):
        response = in_swahili(
            api,
            "post",
            "/api/v1/savings-goals/",
            {"name": "", "target_minor": 500_000, "currency": "TZS"},
        )

        assert response.status_code == 400
        assert only_message(response) == "Lipe lengo hili jina."

    def test_the_field_is_the_same_in_both_languages(self, api):
        """A client puts the message beside an input, by field name.

        Translating the key as well as the value would be a different
        and much worse bug than the one being fixed.
        """
        payload = {"name": "", "target_minor": 500_000, "currency": "TZS"}
        swahili = in_swahili(api, "post", "/api/v1/savings-goals/", payload)
        english = api.post(
            "/api/v1/savings-goals/",
            payload,
            format="json",
            HTTP_ACCEPT_LANGUAGE="en",
        )

        assert list(swahili.json()) == list(english.json()) == ["name"]

    def test_a_part_of_the_sentence_survives_translation(self, api):
        response = in_swahili(
            api,
            "post",
            "/api/v1/savings-goals/",
            {"name": "Pikipiki", "target_minor": 500_000, "currency": "XYZ"},
        )

        # The code the client sent is echoed back in both languages: it
        # is the thing they have to correct.
        assert only_message(response) == "Sarafu hii haitumiki: XYZ."


class TestAQueryRefusal:
    """Decided at the edge, where there is no engine to ask."""

    def test_an_unparseable_date_is_refused_in_kiswahili(self, api):
        response = in_swahili(api, "get", "/api/v1/transactions/?from=yesterday")

        assert response.status_code == 400
        assert only_message(response) == (
            "from ni lazima iwe tarehe ya ISO, kwa mfano 2026-11-20."
        )

    def test_an_unknown_ordering_lists_what_it_will_take(self, api):
        response = in_swahili(api, "get", "/api/v1/transactions/?ordering=sideways")

        assert response.status_code == 400
        message = only_message(response)
        assert message.startswith("Haiwezi kupanga kwa sideways.")
        # The options are field names, not prose, and stay as they are.
        assert "-date" in message

    def test_a_backwards_range_is_refused_in_kiswahili(self, api):
        response = in_swahili(
            api, "get", "/api/v1/transactions/?from=2026-11-30&to=2026-11-01"
        )

        assert only_message(response) == "Mwisho wa kipindi uko kabla ya mwanzo wake."

    def test_an_unknown_period_is_refused_in_kiswahili(self, api):
        response = in_swahili(api, "get", "/api/v1/reports/summary/?period=fortnight")

        assert response.status_code == 400
        assert only_message(response).startswith("Kipindi hiki hakijulikani: fortnight.")


class TestADomainTokenIsWorded:
    """`income` and `expense` are wire words; a sentence needs real ones."""

    def test_a_category_on_the_wrong_side_says_which_side(self, api):
        response = in_swahili(
            api,
            "post",
            "/api/v1/transactions/",
            {
                "type": "expense",
                "amount_minor": 12_500,
                "date": "2026-11-20",
                "category": "salary",
            },
        )

        assert response.status_code == 400
        assert only_message(response) == "salary si kundi la matumizi."

    def test_and_the_english_is_unchanged(self, api):
        response = api.post(
            "/api/v1/transactions/",
            {
                "type": "expense",
                "amount_minor": 12_500,
                "date": "2026-11-20",
                "category": "salary",
            },
            format="json",
            HTTP_ACCEPT_LANGUAGE="en",
        )

        assert only_message(response) == "salary is not an expense category."


class TestACategoryNamedInProse:
    """The one message that says a category rather than echoing an id.

    Everywhere else a refusal names the id the client sent, because the
    id is what they have to correct. Here the category is part of a
    sentence about a budget that already exists, and an id in the middle
    of Kiswahili prose reads like a column name.
    """

    def test_a_duplicate_budget_names_the_category_in_kiswahili(self, api):
        plan = {
            "budget_type": "category",
            "category": "food",
            "amount_minor": 200_000,
            "currency": "TZS",
            "month": "2026-11",
        }
        assert api.post("/api/v1/budgets/", plan, format="json").status_code == 201

        response = in_swahili(api, "post", "/api/v1/budgets/", plan)

        assert response.status_code == 400
        assert only_message(response) == (
            "Tayari kuna bajeti ya Chakula kwa 2026-11. "
            "Hariri ile badala ya kuweka nyingine."
        )

    def test_and_the_english_label_is_unchanged(self, api):
        plan = {
            "budget_type": "category",
            "category": "food",
            "amount_minor": 200_000,
            "currency": "TZS",
            "month": "2026-11",
        }
        assert api.post("/api/v1/budgets/", plan, format="json").status_code == 201

        response = api.post(
            "/api/v1/budgets/", plan, format="json", HTTP_ACCEPT_LANGUAGE="en"
        )

        assert only_message(response) == (
            "There is already a Food budget for 2026-11. Edit that one instead."
        )

    def test_a_recurring_budget_says_when_in_kiswahili(self, api):
        plan = {
            "budget_type": "overall",
            "amount_minor": 900_000,
            "currency": "TZS",
        }
        assert api.post("/api/v1/budgets/", plan, format="json").status_code == 201

        response = in_swahili(api, "post", "/api/v1/budgets/", plan)

        assert "kila mwezi" in only_message(response)

    # Whether the names cover every category, agree with
    # `categories.label_for`, and agree with the app's own copy in
    # `app_sw.arb` is checked in `test_api_categories.py`, beside the
    # other cross-checks against the Dart source. One place for "the two
    # sides agree" is easier to keep honest than three.


class TestTheVoiceReviewScreen:
    """Asked in the language the sentence was spoken in, not the app's."""

    def test_a_kiswahili_utterance_is_queried_in_kiswahili(self, api):
        response = api.post(
            "/api/v1/voice/transactions/extract/",
            {"transcription": "nimetumia hela", "today": "2026-11-20"},
            format="json",
            HTTP_ACCEPT_LANGUAGE="en",
        )

        assert response.status_code == 200
        questions = response.json()["questions"]
        assert questions, response.json()["uncertain"]
        # Spoken in Kiswahili, so asked in Kiswahili, whatever the app
        # was set to when it sent the request.
        assert all("Hatukuweza" in text or "Tafadhali" in text for text in questions.values())

    def test_an_english_utterance_is_queried_in_english(self, api):
        response = api.post(
            "/api/v1/voice/transactions/extract/",
            {"transcription": "spent some money", "today": "2026-11-20"},
            format="json",
            HTTP_ACCEPT_LANGUAGE="sw",
        )

        assert response.status_code == 200
        questions = response.json()["questions"]
        assert questions, response.json()["uncertain"]
        assert all(
            "We couldn't" in text or "Please check" in text
            for text in questions.values()
        )


class TestWhatTheFrameworkRefuses:
    """DRF's own wording, by the code it attaches rather than by its text."""

    def test_a_missing_field_is_refused_in_kiswahili(self, api):
        response = in_swahili(api, "post", "/api/v1/transactions/", {})

        assert response.status_code == 400
        assert "Sehemu hii inahitajika." in response.json()["type"]

    def test_a_string_past_its_limit_keeps_the_number(self, api):
        """The limit comes from the field, which only the form knows."""
        response = in_swahili(
            api,
            "post",
            "/api/v1/transactions/",
            {
                "type": "expense",
                "amount_minor": 12_500,
                "date": "2026-11-20",
                "category": "food",
                "description": "x" * 600,
            },
        )

        assert response.status_code == 400
        assert response.json()["description"] == [
            "Hakikisha sehemu hii haizidi herufi 500."
        ]

    def test_an_unparseable_date_is_refused_in_kiswahili(self, api):
        response = in_swahili(
            api,
            "post",
            "/api/v1/transactions/",
            {
                "type": "expense",
                "amount_minor": 12_500,
                "date": "the 20th",
                "category": "food",
            },
        )

        assert response.json()["date"] == ["Tarehe inaonekana kama 2026-11-20."]

    def test_a_bad_choice_quotes_what_was_sent(self, api):
        response = in_swahili(
            api,
            "post",
            "/api/v1/transactions/",
            {
                "type": "expence",
                "amount_minor": 12_500,
                "date": "2026-11-20",
                "category": "food",
            },
        )

        assert response.json()["type"] == ['"expence" si chaguo sahihi.']

    def test_the_english_is_still_drf_s_own(self, api):
        """Nothing a client has been parsing for a release changes."""
        response = api.post(
            "/api/v1/transactions/", {}, format="json", HTTP_ACCEPT_LANGUAGE="en"
        )

        assert response.json()["type"] == ["This field is required."]

    def test_a_wrong_method_is_refused_in_kiswahili(self, api):
        response = api.put(
            "/api/v1/categories/", {}, format="json", HTTP_ACCEPT_LANGUAGE="sw"
        )

        assert response.status_code == 405
        assert response.json()["detail"].startswith("Njia")


class TestAThrottle:
    """The one refusal whose sentence carries a number DRF held privately."""

    def test_it_keeps_the_wait_in_kiswahili(self, api, monkeypatch):
        from api.voice import VoiceExtractionThrottle

        monkeypatch.setattr(
            VoiceExtractionThrottle, "THROTTLE_RATES", {"voice": "1/min"}
        )

        def read(header):
            return api.post(
                "/api/v1/voice/transactions/extract/",
                {"transcription": "I spent five thousand on food"},
                format="json",
                HTTP_ACCEPT_LANGUAGE=header,
            )

        assert read("sw").status_code == 200
        refused = read("sw")

        assert refused.status_code == 429
        message = refused.json()["detail"]
        # The seconds live on the exception, not on the message DRF
        # hands the error handler, so dropping them was the easy bug.
        assert "sekunde" in message
        assert any(character.isdigit() for character in message)

    def test_and_the_english_is_still_drf_s_own(self, api, monkeypatch):
        from api.voice import VoiceExtractionThrottle

        monkeypatch.setattr(
            VoiceExtractionThrottle, "THROTTLE_RATES", {"voice": "1/min"}
        )

        def read():
            return api.post(
                "/api/v1/voice/transactions/extract/",
                {"transcription": "I spent five thousand on food"},
                format="json",
                HTTP_ACCEPT_LANGUAGE="en",
            )

        assert read().status_code == 200
        refused = read()

        assert refused.status_code == 429
        assert refused.json()["detail"].startswith("Request was throttled.")


class TestTheDoor:
    def test_a_request_with_no_credentials_is_refused_in_kiswahili(self, anon):
        response = anon.get("/api/v1/transactions/", HTTP_ACCEPT_LANGUAGE="sw")

        assert response.status_code == 401
        assert response.json()["detail"] == "Vitambulisho vya kuingia havikutumwa."

    def test_and_in_english_by_default(self, anon):
        response = anon.get("/api/v1/transactions/")

        assert response.status_code == 401
        assert response.json()["detail"] == (
            "Authentication credentials were not provided."
        )

    def test_the_status_is_the_same_in_both(self, anon):
        """Translating must not move a 401 to a 403.

        It did, in the first attempt at this: raising `PermissionDenied`
        to get a per-request sentence turned every unauthenticated
        request into a 403 and lost the distinction the app uses to know
        when to ask someone to sign in again.
        """
        swahili = anon.get("/api/v1/transactions/", HTTP_ACCEPT_LANGUAGE="sw")
        english = anon.get("/api/v1/transactions/", HTTP_ACCEPT_LANGUAGE="en")

        assert swahili.status_code == english.status_code == 401


class TestWhatIsNotFound:
    def test_a_missing_transaction_is_reported_in_kiswahili(self, api):
        response = in_swahili(api, "get", "/api/v1/transactions/99999/")

        assert response.status_code == 404
        assert response.json()["detail"] == "Haijapatikana."

    def test_a_missing_goal_is_reported_in_kiswahili(self, api):
        response = in_swahili(api, "get", "/api/v1/savings-goals/99999/")

        assert response.status_code == 404
        assert response.json()["detail"] == "Haijapatikana."


class TestItStillNeverTouchesMoney:
    """The rule the whole money design turns on, re-checked on this path.

    A refusal is the one place where a number and a sentence travel
    together, which makes it the place where a language could start
    deciding what an amount means.
    """

    def test_an_amount_in_a_refusal_is_not_reformatted(self, api):
        swahili = in_swahili(
            api,
            "post",
            "/api/v1/savings-goals/",
            {"name": "Pikipiki", "target_minor": 10**15, "currency": "TZS"},
        )

        assert swahili.status_code == 400
        # No figure at all in this one, which is the point: the sentence
        # tells someone to check what they typed rather than quoting a
        # number back at them in a format they did not choose.
        assert not any(character.isdigit() for character in only_message(swahili))

    def test_the_currency_is_untouched_by_a_refusal(self, api, ledger):
        spend(ledger)

        # Pinned to the month the fixture spends in: asking for the
        # default period made this one pass or fail by the calendar.
        body = in_swahili(
            api, "get", "/api/v1/dashboard/summary/?anchor=2026-11-20"
        ).json()

        assert body["currency"] == "TZS"
        assert body["totals"]["expense_minor"] == 12500


class TestTheCliAndDashboardAreUnaffected:
    """Both read `str(exception)`, and neither has a language to ask about."""

    def test_an_exception_still_reads_in_english(self):
        from lifepilot.savings import InvalidGoal

        error = InvalidGoal("name", "goal.name.required")

        assert str(error) == "Give this goal a name."
        assert error.message == "Give this goal a name."

    def test_it_still_names_its_field(self):
        from lifepilot.budgets import InvalidBudget

        error = InvalidBudget("currency", "currency.unsupported", code="XYZ")

        assert error.field == "currency"
        assert error.message == "Unsupported currency: XYZ."

    def test_and_can_be_asked_for_the_other_language(self):
        from lifepilot.budgets import InvalidBudget

        error = InvalidBudget("currency", "currency.unsupported", code="XYZ")

        assert error.worded("sw") == "Sarafu hii haitumiki: XYZ."

    def test_it_is_still_a_value_error(self):
        """Callers catch `ValueError`; the base class must not have moved."""
        from lifepilot.services import InvalidTransaction

        assert issubclass(InvalidTransaction, ValueError)


class TestRegionalHeaders:
    @pytest.mark.parametrize(
        "header, expected",
        [
            ("sw", "Haijapatikana."),
            ("sw-TZ", "Haijapatikana."),
            ("sw_KE", "Haijapatikana."),
            ("sw-TZ,sw;q=0.9,en;q=0.8", "Haijapatikana."),
            ("en-GB", "Not found."),
            ("fr-FR", "Not found."),
            ("", "Not found."),
        ],
    )
    def test_a_refusal_reads_the_same_header_the_assistant_does(
        self, api, header, expected
    ):
        response = api.get(
            "/api/v1/transactions/99999/", HTTP_ACCEPT_LANGUAGE=header
        )

        assert response.json()["detail"] == expected


class TestEveryRefusalReachesTheEdge:
    """A refusal the handler does not know about answers 500.

    Release 2 Phase C found this the expensive way: `InvalidSchedule` was
    written, catalogued in both languages, raised from twenty-one places
    and checked by every test above — and `POST /recurring/` answered
    **500** to a bad interval, because `errors.FIELD_ERRORS` names each
    subclass by hand and nothing held that list against the engine.

    The failure mode is worse than the one R42 was about. An English
    sentence to a Kiswahili client is a translation gap; a 500 is a bug
    report, a logged traceback, and a client that cannot tell "your input
    was wrong" from "the server is broken".
    """

    def test_every_field_refusal_is_known_to_the_handler(self):
        import importlib

        from lifepilot import refusals

        # Imported for their side effect: a subclass that nothing has
        # imported is not in `__subclasses__()`, and these are the modules
        # that define them.
        for name in (
            "assistant", "budgets", "notifications", "periods",
            "recurrence", "savings", "services", "voice",
        ):
            importlib.import_module(f"lifepilot.{name}")

        from api import errors

        defined = {
            subclass
            for subclass in refusals.Refused.__subclasses__()
            # Raised for things that are not about one field, so it has
            # no `field` for the handler to key a response on.
            if subclass.__module__.startswith("lifepilot")
        }
        missing = sorted(
            subclass.__name__
            for subclass in defined
            if subclass not in errors.FIELD_ERRORS
        )

        assert missing == [], (
            f"{missing} would answer 500 rather than a field-keyed 400 — "
            "add them to `api.errors.FIELD_ERRORS`"
        )

    def test_there_are_subclasses_to_check(self):
        """Guards the walk from silently finding nothing."""
        from lifepilot import refusals

        assert len(refusals.Refused.__subclasses__()) >= 7
