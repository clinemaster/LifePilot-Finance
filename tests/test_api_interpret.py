"""One sentence in, the right part of LifePilot out.

Phase 3, §2's Stage B over HTTP. What the engine tests
(`test_intent.py`, `test_spoken_notes.py`, `test_when.py`) hold is the
*reading*; what this holds is the **dispatch** — that each intent reaches
the reader that belongs to it, that a question is routed rather than
answered, and that nothing is created by any of it.
"""

from __future__ import annotations

import pytest

INTERPRET = "/api/v1/voice/interpret/"


def ask(api, sentence: str, **extra):
    return api.post(
        INTERPRET,
        {"transcription": sentence, "today": "2026-12-16", **extra},
        format="json",
    )


class TestItRoutes:
    @pytest.mark.parametrize(
        "sentence,intent",
        [
            ("I spent 45,000 shillings on fuel", "transaction"),
            ("Nimepokea mshahara wa milioni moja", "transaction"),
            ("Set a budget of fifty thousand for transport", "budget"),
            ("I want to save 2 million shillings by December", "goal"),
            ("Create a note about the new business idea", "note"),
            ("Remind me to submit the report on Monday", "reminder"),
            ("How much did I spend this month", "question"),
        ],
    )
    def test_each_intent_reaches_its_own_reader(self, api, sentence, intent):
        answered = ask(api, sentence)

        assert answered.status_code == 200, answered.json()
        assert answered.json()["intent"] == intent, sentence

    def test_a_transaction_comes_back_in_the_shape_the_app_already_reads(
        self, api
    ):
        # The whole reason this dispatches rather than being a fourth
        # reader: a client that handles `/voice/transactions/extract/`
        # handles this too, so the review screens are reused rather than
        # rewritten.
        answered = ask(api, "I spent 45,000 shillings on fuel").json()

        assert answered["intent"] == "transaction"
        assert answered["transaction"]["amount_minor"] == 45000
        assert answered["transaction"]["type"] == "expense"
        assert "confidence" in answered

    def test_a_sentence_it_cannot_place_says_so(self, api):
        # Not filed under the commonest intent. The app offers the choice in
        # a tap, which is cheaper for the user than cancelling a form.
        answered = ask(api, "Habari za asubuhi").json()

        assert answered["intent"] is None
        assert answered["transcription"] == "Habari za asubuhi"
        assert "transaction" not in answered


class TestAQuestionIsRoutedAndNotAnswered:
    def test_nothing_is_read_out_of_it(self, api):
        # "How much did I spend" carries `spend`; a reader would find an
        # amount in it and offer to file an expense.
        answered = ask(api, "How much did I spend this month").json()

        assert answered["intent"] == "question"
        assert "transaction" not in answered
        assert answered["transcription"] == "How much did I spend this month"

    def test_and_the_assistant_is_not_called(self, api, monkeypatch):
        """§11: speech recognition costs and AI interpretation costs are
        distinguished, and two endpoints is how that stays honest."""
        from api import assistant

        def fail(*arguments, **named):  # pragma: no cover - must not run
            raise AssertionError("the assistant was called from interpret")

        monkeypatch.setattr(assistant, "provider", fail)

        assert ask(api, "Which goals are overdue").status_code == 200


class TestANote:
    def test_the_title_is_shortened_and_the_body_is_everything(self, api):
        answered = ask(api, "Create a note about the new business idea").json()

        assert answered["note"]["title"] == "The new business idea"
        assert answered["note"]["body"] == (
            "Create a note about the new business idea"
        )

    def test_a_reminder_carries_its_day_and_hour(self, api):
        answered = ask(
            api, "Remind me to call John tomorrow at ten in the morning"
        ).json()

        assert answered["intent"] == "reminder"
        assert answered["is_reminder"] is True
        assert answered["note"]["remind_on"] == "2026-12-17"
        assert answered["note"]["remind_at"] == "10:00"

    def test_an_ambiguous_hour_is_reported_for_the_screen_to_ask_about(
        self, api
    ):
        # §5's *if a date or time is ambiguous, ask the user to clarify*.
        answered = ask(api, "Remind me to call John at ten").json()

        assert "meridiem" in answered["unclear"]

    def test_a_note_has_no_reminder_it_did_not_ask_for(self, api):
        answered = ask(api, "Remember that we met on Monday").json()

        assert answered["intent"] == "note"
        assert answered["note"]["remind_on"] is None
        assert answered["is_reminder"] is False


class TestTheCurrency:
    """§3: *do not assume all spoken amounts are in TZS*."""

    def test_the_account_s_own_currency_is_used_when_none_is_named(self, api):
        answered = ask(
            api, "I spent 45,000 on fuel", currency="KES"
        ).json()

        assert answered["transaction"]["currency"] == "KES"

    def test_a_currency_named_in_the_sentence_wins(self, api):
        answered = ask(
            api, "I spent 45,000 shillings on fuel", currency="USD"
        ).json()

        # `shillings` names one, and what the sentence says beats what the
        # profile says — somebody spending in another country says so.
        assert answered["transaction"]["currency"] == "TZS"

    def test_a_currency_this_server_does_not_know_is_refused(self, api):
        answered = ask(api, "I spent 45,000 on fuel", currency="XYZ")

        assert answered.status_code == 400
        assert "currency" in answered.json()


class TestItCreatesNothing:
    """§2's Stage C, and the prohibition the whole phase rests on."""

    def test_no_transaction_is_posted(self, api):
        before = api.get("/api/v1/transactions/").json()

        ask(api, "I spent 45,000 shillings on fuel")

        assert api.get("/api/v1/transactions/").json() == before

    def test_no_note_is_created(self, api):
        before = api.get("/api/v1/notes/").json()

        ask(api, "Create a note about the new business idea")
        ask(api, "Remind me to submit the report on Monday")

        assert api.get("/api/v1/notes/").json() == before

    def test_no_budget_or_goal_either(self, api):
        budgets = api.get("/api/v1/budgets/").json()
        goals = api.get("/api/v1/savings-goals/").json()

        ask(api, "Set a budget of fifty thousand for transport")
        ask(api, "I want to save 2 million shillings by December")

        assert api.get("/api/v1/budgets/").json() == budgets
        assert api.get("/api/v1/savings-goals/").json() == goals


class TestTheEdges:
    def test_a_missing_transcription_is_refused_in_the_readers_language(
        self, api
    ):
        answered = api.post(INTERPRET, {}, format="json")

        assert answered.status_code == 400
        assert "transcription" in answered.json()

    def test_nothing_answers_without_a_credential(self, ledger_path):
        from rest_framework.test import APIClient

        answered = APIClient().post(
            INTERPRET, {"transcription": "I spent 1000"}, format="json"
        )

        assert answered.status_code in (401, 403)
