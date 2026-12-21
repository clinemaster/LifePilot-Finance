"""What `Accept-Language` decides, and what it deliberately does not.

The app sends the header on every request. These pin down the three
things that matter: that it is read, that the question can still
override it, and that it never touches money.
"""

import pathlib
from datetime import date

import pytest

from lifepilot import assistant as brain
from lifepilot import db
from lifepilot import refusals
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


# --- every endpoint, in both languages ------------------------------------


#: Endpoints the sweep below does not send an empty body to, with why.
#:
#: Phase 2 Stage 20. Every exemption is a decision somebody can argue
#: with, which is the point of writing them down rather than filtering
#: them out in the loop.
NOT_SWEPT = {
    # Destructive. `DELETE /account/` opens a fourteen-day window, and a
    # sweep that starts somebody's deletion half way through would change
    # the answers of every endpoint after it.
    ("delete", "/api/v1/account/"): "it starts an account deletion",
    # Takes bytes through a parser rather than a JSON body, and its
    # refusals are the storage seam's — `tests/test_api_files.py` holds
    # those, in both languages.
    ("post", "/api/v1/files/upload/<token>/"): "not a JSON body",
}

#: Sentences that are legitimately the same in both languages.
#:
#: Empty so far, and worth keeping empty: `tests/test_phrases.py` and
#: `test_api_refusals.py` already fail on a Kiswahili string that is a
#: straight copy of the English, so an identical sentence here means a
#: path that never reached the catalogue at all.
SAME_IN_BOTH: dict[str, str] = {}


def _refusal_code(answer) -> str:
    """The code an answer carries, or empty.

    `errors.detail` puts the code beside the sentence (Phase 2 Stage 11),
    which is what lets a 5xx be told from a crash without reading the
    sentence in either language.
    """
    try:
        payload = answer.json()
    except Exception:  # noqa: BLE001 - an unparseable body is not a code
        return ""
    return payload.get("code", "") if isinstance(payload, dict) else ""


def _writable_paths():
    """Every URL the API serves, with its placeholders filled in.

    Read from the URL conf rather than listed, so an endpoint added later
    is swept without anybody remembering to add it — the same reason
    `test_isolation.py` walks the router and `test_api_reference.py`
    walks the same list for documentation.
    """
    import re

    from api import urls as api_urls

    filled = []
    for pattern in api_urls.urlpatterns:
        route = str(pattern.pattern)
        url = (
            route.replace("<int:pk>", "1")
            .replace("<int:file_id>", "1")
            .replace("<int:index>", "0")
            .replace("<path:token>", "x")
            .replace("<str:token>", "x")
            # Release 2 Phase K. The statement exports take a kind in the
            # path, and `income` is one the server serves -- so the sweep
            # reaches the view rather than its 404, which is what makes
            # the answer a *refusal* worth checking the language of.
            .replace("<str:kind>", "income")
            # Release 2 Phase M. A speaker label is the provider's own
            # `1` -- see `meetings/models.py`, `SpeakerAlias`. Any value
            # reaches the view, which is what the sweep is about: a label
            # that is not in the transcript answers
            # `meetings.speaker.unknown`, and that sentence has to come
            # back in the language that asked for it.
            .replace("<str:label>", "1")
        )
        # Any remaining `<int:…>` is an id, and 1 is as good as any: the
        # sweep is about the *language* of an answer, and a 404 in
        # Kiswahili is as much an answer as a 400.
        url = re.sub(r"<int:[a-z_]+>", "1", url)
        if "<" in url:
            raise AssertionError(f"a placeholder this sweep cannot fill: {route}")
        filled.append((f"/api/v1/{url}", route))
    return filled


#: A value of the wrong type for every typed field in the API.
#:
#: The second body this sweep sends, and the one that actually found R42:
#: an **empty** body trips `required` and `blank`, which the exception
#: handler words from the catalogue, while a *wrong type* trips `invalid`
#: — and `invalid` is one of the three only the form can word, because
#: "not a date" and "not a whole number" are different sentences. A form
#: built without the language in its context words those in English
#: however the request asked.
#:
#: DRF ignores a field a serializer does not declare, so one dictionary
#: can be sent to every endpoint: each one refuses whichever of these it
#: owns. Add a field here when a new serializer declares a typed one.
WRONG_TYPES = {
    "amount_minor": "nope",
    "byte_size": "nope",
    "date": "nope",
    "document_id": "nope",
    "due_on": "nope",
    "duration_ms": "nope",
    "expires_in_hours": "nope",
    "expires_on": "nope",
    "index": "nope",
    "month": "nope",
    "remind_on": "nope",
    "start_ms": "nope",
    "target_minor": "nope",
}

#: Keys whose value is **not** prose, and must read the same in both.
#:
#: `code` is the refusal's name, sent beside the sentence since Stage 11
#: so a client can act differently without copying the catalogue. A code
#: that changed with `Accept-Language` would be the defect, not the fix —
#: which is why this sweep has to know the difference between a string
#: for a reader and a string for a program.
NOT_PROSE = frozenset({"code"})


def _sentences(response):
    """Every string a refusal says to a **person**, flattened, in order."""
    try:
        body = response.json()
    except Exception:
        return []

    found = []

    def walk(value, *, key=""):
        if key in NOT_PROSE:
            return
        if isinstance(value, str):
            found.append(value)
        elif isinstance(value, dict):
            for name, one in value.items():
                walk(one, key=name)
        elif isinstance(value, list):
            for one in value:
                walk(one, key=key)

    walk(body)
    return found



def _one_of_everything(api):
    """Make the rows the id-bearing endpoints look for.

    Without this, half the sweep never reaches a form: `PATCH
    /documents/1/` with an empty body is refused at the **lookup**, so
    the validation that R42 lived in is never asked. Seeding one document
    and one recording is what turns those rows from a 404 into a real
    field refusal.

    It is also why the source gate beside this test exists. Even with
    these, an endpoint can refuse before validating — an unstored
    recording cannot be transcribed, whatever the body says — so the two
    halves cover different ground: this one proves the sentences, and the
    other proves no view can take the shortcut in the first place.
    """
    made = api.post(
        "/api/v1/documents/",
        {"kind": "nida", "title": "NIDA"},
        format="json",
    )
    assert made.status_code == 201, made.json()

    recorded = api.post(
        "/api/v1/recordings/",
        {
            "consent_acknowledged": True,
            "duration_ms": 60_000,
            "language_hint": "mixed",
            "title": "Board meeting",
        },
        format="json",
    )
    assert recorded.status_code == 201, recorded.json()

    noted = api.post(
        "/api/v1/notes/", {"title": "A note", "body": "x"}, format="json"
    )
    assert noted.status_code == 201, noted.json()

    foldered = api.post("/api/v1/folders/", {"name": "Work"}, format="json")
    assert foldered.status_code == 201, foldered.json()

class TestEveryRefusalIsTranslated:
    """The gate for risk **R42**, which is a class and not a case.

    A refusal that comes back **identical** in English and Kiswahili is a
    refusal that was never translated. That is the whole invariant, and it
    needs no catalogue lookup: `tests/test_phrases.py` already forbids a
    Kiswahili string that copies the English, so two identical answers
    mean the sentence came from somewhere else — DRF's own defaults,
    almost always, through a view that **returned** `form.errors` instead
    of raising them.

    R42 was exactly that, for four call sites in two modules, and it
    survived nineteen stages of a project whose localization tests are
    otherwise thorough: every one of those tests asks *is the catalogue
    complete?* and none asked *does this endpoint use it?*
    """

    def test_every_write_endpoint_is_refused_in_the_language_that_asked(
        self, api
    ):
        """Every write endpoint, with two bodies, in both languages.

        **An empty body** reaches DRF's own `required` and `blank`, which
        the exception handler words from the catalogue — so a view that
        returns `form.errors` instead of raising is caught here.

        **A wrong type** reaches `invalid`, which only the form can word
        because "not a date" and "not a whole number" are different
        sentences — so a view that builds its form without the language
        in its context is caught here too. That second one is the half
        R42 actually leaked on, and the half an empty body would have
        missed: `DocumentWrite` has no required fields, so `{}` is a
        perfectly valid patch.
        """
        from django.core.cache import cache

        _one_of_everything(api)

        checked = []
        leaked = []
        broke = []

        for url, route in _writable_paths():
            for method, body in (
                ("post", {}),
                ("patch", {}),
                ("post", WRONG_TYPES),
                ("patch", WRONG_TYPES),
            ):
                if NOT_SWEPT.get((method, f"/api/v1/{route}")):
                    continue

                # The rate limiter's memory is per process and this sweep
                # makes a hundred requests. Without clearing it, the
                # endpoints late in the list answer **429** — which is
                # translated, so the test would still pass while checking
                # the throttle over and over instead of each endpoint.
                cache.clear()

                swahili = getattr(api, method)(
                    url, body, format="json", HTTP_ACCEPT_LANGUAGE="sw"
                )
                cache.clear()
                english = getattr(api, method)(
                    url, body, format="json", HTTP_ACCEPT_LANGUAGE="en"
                )

                # **Nothing may answer 500.** Cheap, and worth saying
                # out loud because a 500 is invisible to the rest of this
                # test: its sentence comes from the catalogue like any
                # other, so it differs by language and reads as a refusal
                # working correctly.
                #
                # It is **not** a safety net for this sweep's blind spot.
                # Stage 20 put a `NameError` into `shares.py` on a line
                # that only runs once validation has *passed*, and no
                # body this sweep sends gets that far — `tests/
                # test_api_shares.py` is what caught it. The sweep's reach
                # ends where validation ends, which is the honest limit of
                # a test that refuses everything on purpose.
                for answer in (swahili, english):
                    if answer.status_code < 500:
                        continue
                    # Release 2 Phase M. A 5xx carrying one of **this
                    # product's own codes** is a refusal, not a crash.
                    #
                    # `errors.detail` answers 503 for six existing things
                    # — a transcript a keyless server cannot store, a
                    # provider that is not installed — and Phase M added
                    # `meetings.live.unavailable`, which is the first one
                    # reachable before validation and therefore the first
                    # this sweep ever saw. Those are deliberate, worded
                    # from the catalogue, and still checked for their
                    # language by everything below.
                    #
                    # What stays a failure is a 5xx with no code: DRF's
                    # own 500 page, an unhandled exception, anything whose
                    # sentence did not come from `refusals.py`. That is
                    # what this clause was written to catch and it still
                    # catches it.
                    if _refusal_code(answer) in refusals.CATALOGUE:
                        continue
                    broke.append(f"{method.upper()} {url} -> {answer.status_code}")

                # Only refusals. An empty body is a **valid** no-op patch
                # on some endpoints, and a 200 carrying somebody's email
                # address is supposed to read the same in both languages.
                if swahili.status_code < 400 or english.status_code < 400:
                    continue

                said_sw = _sentences(swahili)
                said_en = _sentences(english)

                if not said_sw or not said_en:
                    continue

                checked.append(f"{method.upper()} {url}")

                for one_sw, one_en in zip(said_sw, said_en):
                    if one_sw != one_en:
                        continue
                    if one_sw in SAME_IN_BOTH:
                        continue
                    leaked.append(f"{method.upper()} {url}: {one_sw!r}")

        assert broke == [], (
            "an endpoint raised rather than refusing, on a path this sweep "
            f"does reach — {broke}"
        )
        assert leaked == [], (
            "a refusal that reads the same in both languages was never "
            f"translated — see risk R42 — {leaked}"
        )
        # And the sweep actually swept something: a filter that quietly
        # matched nothing would pass for ever.
        assert len(checked) > 20, checked


def test_no_view_returns_drfs_own_errors():
    """The source half of the same gate.

    `Response(form.errors)` is the one line that produces R42, and it is
    easier to see in a diff than in a response body. `api.serializers.validated`
    is the only way a view may read a body: it puts the language in the
    form's context **and** raises, and both halves are needed.
    """
    import ast

    root = pathlib.Path(__file__).resolve().parent.parent / "backend/api"
    offending = []

    # Parsed rather than grepped, because the first version of this test
    # matched **its own docstring** — the sentence explaining the rule
    # contains the line that breaks it. A regex over source cannot tell
    # code from prose about code.
    for path in sorted(root.glob("*.py")):
        tree = ast.parse(path.read_text(encoding="utf-8"))
        for node in ast.walk(tree):
            if not isinstance(node, ast.Call):
                continue
            called = node.func
            if not (isinstance(called, ast.Name) and called.id == "Response"):
                continue
            if not node.args:
                continue
            first = node.args[0]
            if isinstance(first, ast.Attribute) and first.attr == "errors":
                offending.append(f"{path.name}:{node.lineno}")

    assert offending == [], (
        "a view returning DRF's own errors answers in English whatever "
        f"language was asked for — use `serializers.validated` — {offending}"
    )
