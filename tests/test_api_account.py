"""The account's own profile, and its own history.

There were no account endpoints at all until Stage 1: an account existed, every
record belonged to one, and a client could not read or change a single thing
about it. `accounts.User` has carried the profile fields the app collects
during onboarding since step 3 — *"so that signing in on a second device
restores what was chosen on the first"* — and nothing could read them.
"""

from __future__ import annotations

import pytest

ACCOUNT = "/api/v1/account/"
ACTIVITY = "/api/v1/account/activity/"


# --- reading --------------------------------------------------------------


def test_the_profile_is_what_onboarding_collected(api, owner_email):
    body = api.get(ACCOUNT).json()

    assert body["email"] == owner_email
    assert set(body) == {
        "email",
        "display_name",
        "phone",
        "country",
        "preferred_currency",
        # Release 2 Phase L, §6. Beside the preferred currency and not
        # instead of it: one pre-fills a form, the other states what
        # consolidated figures are converted into, and somebody earning in
        # dollars in Dar wants them different.
        "reporting_currency",
        "preferred_language",
        "created_at",
        "last_seen_at",
        # Stage 2. See `test_storage_arrived_as_stage_1_promised`.
        "storage",
        # Stage 13. `null` for an account that has not asked to be
        # deleted, which is every account that has not asked — on the
        # payload rather than behind its own endpoint, because every
        # screen showing the account has to be able to draw the banner.
        "deletion",
    }


def test_the_payload_carries_no_row_id(api):
    """A client has no use for it — the account comes from the credential —
    and a payload that carried one would invite a request body that carried
    one too, which the contract promises will never be read."""
    assert "id" not in api.get(ACCOUNT).json()


def test_the_defaults_are_the_launch_markets(api):
    body = api.get(ACCOUNT).json()

    assert body["country"] == "TZ"
    assert body["preferred_currency"] == "TZS"


def test_storage_arrived_as_stage_1_promised(api):
    """This test is the other half of the one it replaced.

    Stage 1 asserted `storage` was **absent**, deliberately, so that adding
    it would be a decision somebody made rather than a drift nobody noticed.
    Stage 2 gave it documents to measure, so this is the same property from
    the other side: the block is here, and every figure in it is the
    server's.
    """
    storage = api.get(ACCOUNT).json()["storage"]

    assert set(storage) == {
        "used_bytes",
        "quota_bytes",
        "remaining_bytes",
        "portion_used",
        "document_count",
        "file_count",
        # Stage 14. `used_bytes` spans the wallet and the recorder now, so
        # a client showing the figure beside a count of documents was
        # showing two true numbers that contradicted each other.
        "recording_count",
    }
    # An account with nothing in it: zero used, the whole allowance left.
    assert storage["used_bytes"] == 0
    assert storage["quota_bytes"] > 0
    assert storage["remaining_bytes"] == storage["quota_bytes"]
    assert storage["portion_used"] == 0.0


def test_entitlements_are_still_not_here(api):
    """And for the reason `storage` was not, until it could be true.

    Nothing in this product bills and no plan exists, so an
    `{"ocr": false}` would be false because the feature is unbuilt rather
    than unpaid-for — a distinction a client cannot see and would cache.
    """
    assert "entitlements" not in api.get(ACCOUNT).json()


def test_an_unauthenticated_caller_gets_nothing(anon):
    assert anon.get(ACCOUNT).status_code == 401
    assert anon.get(ACTIVITY).status_code == 401


# --- changing -------------------------------------------------------------


def test_a_profile_can_be_changed_and_stays_changed(api):
    changed = api.patch(
        ACCOUNT,
        {
            "display_name": "Amina H.",
            "phone": "+255700000001",
            "country": "ke",
            "preferred_currency": "kes",
            "preferred_language": "sw",
        },
        format="json",
    )

    assert changed.status_code == 200
    body = changed.json()
    assert body["display_name"] == "Amina H."
    assert body["phone"] == "+255700000001"
    # Normalised on the way in, so a client sending lower case does not
    # store a country the next reader has to fold.
    assert body["country"] == "KE"
    assert body["preferred_currency"] == "KES"
    assert body["preferred_language"] == "sw"

    assert api.get(ACCOUNT).json()["display_name"] == "Amina H."


def test_one_field_at_a_time_leaves_the_rest_alone(api):
    api.patch(ACCOUNT, {"display_name": "Amina"}, format="json")
    api.patch(ACCOUNT, {"phone": "+255700000002"}, format="json")

    body = api.get(ACCOUNT).json()
    assert body["display_name"] == "Amina"
    assert body["phone"] == "+255700000002"


def test_the_email_cannot_be_changed(api, owner_email):
    """The address is the identifier and it comes from a verified token.
    A PATCH that could rename the account would let a client point it at
    somebody else's address, and it would then answer to a credential it
    was never issued."""
    api.patch(ACCOUNT, {"email": "someone.else@gmail.com"}, format="json")

    assert api.get(ACCOUNT).json()["email"] == owner_email


def test_changing_nothing_is_not_an_error(api):
    response = api.patch(ACCOUNT, {}, format="json")

    assert response.status_code == 200
    assert response.json()["email"]


def test_an_unsupported_currency_is_refused_by_the_engines_own_rule(api):
    """The same code the transactions endpoint raises for the same value: a
    rule is worded once."""
    refused = api.patch(ACCOUNT, {"preferred_currency": "XYZ"}, format="json")

    assert refused.status_code == 400
    assert "XYZ" in refused.json()["preferred_currency"][0]


def test_and_in_kiswahili_when_that_is_what_was_asked(api):
    refused = api.patch(
        ACCOUNT,
        {"preferred_currency": "XYZ"},
        format="json",
        HTTP_ACCEPT_LANGUAGE="sw",
    )

    assert "Sarafu" in refused.json()["preferred_currency"][0]


def test_a_third_language_is_refused(api):
    """A value this product has no words for. The app, the CLI, the
    dashboard and every refusal are complete in two languages and in
    nothing else, so a third would be a language with no words."""
    refused = api.patch(ACCOUNT, {"preferred_language": "fr"}, format="json")

    assert refused.status_code == 400
    assert "fr" in refused.json()["preferred_language"][0]


def test_the_language_refusal_is_itself_translated(api):
    refused = api.patch(
        ACCOUNT,
        {"preferred_language": "fr"},
        format="json",
        HTTP_ACCEPT_LANGUAGE="sw",
    )

    assert "Kiswahili" in refused.json()["preferred_language"][0]
    assert "LifePilot speaks" not in refused.json()["preferred_language"][0]


@pytest.mark.parametrize("country", ["T", "TZA", "1Z"])
def test_a_country_that_is_not_two_letters_is_refused(api, country):
    refused = api.patch(ACCOUNT, {"country": country}, format="json")

    assert refused.status_code == 400
    assert "country" in refused.json()


def test_a_name_past_its_limit_is_refused_with_the_limit(api):
    refused = api.patch(ACCOUNT, {"display_name": "A" * 200}, format="json")

    assert refused.status_code == 400
    assert "120" in refused.json()["display_name"][0]


# --- the activity trail ---------------------------------------------------


def test_signing_in_is_in_the_trail(api):
    """`audit.AuditEntry` has been written to since step 7 and never
    readable. *"Who opened my shared passport?"* is the question it was
    built for, and a trail nobody can read answers nobody's question."""
    body = api.get(ACTIVITY).json()

    events = [row["event"] for row in body["results"]]
    assert "signed_in" in events
    assert "account_created" in events


def test_an_entry_says_what_happened_and_carries_no_content(api):
    row = api.get(ACTIVITY).json()["results"][0]

    assert set(row) == {
        "event",
        "label",
        "target_kind",
        "target_id",
        "source_address",
        "at",
    }
    # There is no free-text column to leak, by design — see `audit/models.py`.
    assert "details" not in row
    assert "message" not in row


def test_the_machine_value_and_the_english_both_travel(api):
    """The app writes the Kiswahili from `event`, the way it writes a
    notification's words from its template. `label` is the English, so a
    server with no app attached can still say what happened."""
    row = next(
        entry
        for entry in api.get(ACTIVITY).json()["results"]
        if entry["event"] == "signed_in"
    )

    assert row["label"] == "Signed in"


def test_a_sign_in_records_no_address(api):
    """An address is personal data, and collecting it for every sign-in to
    no purpose is what strategy §7 asks us not to do. It is kept for the
    entries where it is the point — a share being opened."""
    rows = api.get(ACTIVITY).json()["results"]

    assert all(row["source_address"] is None for row in rows)


def test_the_trail_is_newest_first(api):
    rows = api.get(ACTIVITY).json()["results"]

    assert [row["at"] for row in rows] == sorted(
        (row["at"] for row in rows), reverse=True
    )


def test_the_page_can_be_shortened(api):
    body = api.get(f"{ACTIVITY}?limit=1").json()

    assert body["limit"] == 1
    assert len(body["results"]) == 1


def test_a_limit_the_server_will_not_guess_at_is_a_400(api):
    assert api.get(f"{ACTIVITY}?limit=nonsense").status_code == 400
    assert api.get(f"{ACTIVITY}?limit=0").status_code == 400


# --- §6: what consolidated figures are stated in -------------------------


class TestTheReportingCurrency:
    """Release 2 Phase L, §6.

    The app has let somebody read a multi-currency position in one
    currency since Phase J, and held the choice **in memory** — so it
    lasted until the process did. §6 asks for a setting.

    The whole section turns on one sentence: *allow the user to change the
    reporting currency without modifying historical source transactions.*
    That is kept structurally rather than carefully — nothing writes with
    this value. Conversion happens where a figure is read, and
    `services._post` still refuses a cross-currency journal entry.
    """

    def test_an_account_starts_with_none_and_reads_each_on_its_own(self, api):
        """Empty is the honest default, and the migration's safety.

        Every account that existed before this column reads each currency
        separately. Defaulting to TZS would have switched all of them into
        converted reporting the day it shipped.
        """
        assert api.get(ACCOUNT).json()["reporting_currency"] is None

    def test_it_can_be_set_and_comes_back(self, api):
        api.patch(ACCOUNT, {"reporting_currency": "usd"}, format="json")

        # Upper-cased on the way in, like every other currency this
        # product stores.
        assert api.get(ACCOUNT).json()["reporting_currency"] == "USD"

    def test_it_can_be_cleared_back_to_each_on_its_own(self, api):
        """Which is why the serializer allows a blank.

        Going back is a thing somebody does, and it is the state every
        account starts in — a setting that can only be turned on is a trap.
        """
        api.patch(ACCOUNT, {"reporting_currency": "EUR"}, format="json")
        api.patch(ACCOUNT, {"reporting_currency": ""}, format="json")

        assert api.get(ACCOUNT).json()["reporting_currency"] is None

    def test_a_currency_the_server_cannot_convert_into_is_refused(self, api):
        refused = api.patch(
            ACCOUNT, {"reporting_currency": "XYZ"}, format="json"
        )

        assert refused.status_code == 400
        assert "XYZ" in refused.json()["reporting_currency"][0]

    def test_it_is_separate_from_the_preferred_currency(self, api):
        """§2's *important* note, one layer down.

        Somebody in Dar who is paid in dollars records in USD and reads
        totals in TZS. One field decides what a form pre-fills and the
        other what a report converts into, and setting either must leave
        the other alone.
        """
        api.patch(
            ACCOUNT,
            {"preferred_currency": "USD", "reporting_currency": "TZS"},
            format="json",
        )

        body = api.get(ACCOUNT).json()
        assert body["preferred_currency"] == "USD"
        assert body["reporting_currency"] == "TZS"

    def test_changing_it_modifies_no_stored_record(self, api):
        """§6's own sentence, checked rather than asserted.

        A transaction is recorded, the reporting currency is set, changed
        and cleared, and the transaction is read back. Its amount and its
        currency must be exactly what they were — which they are, because
        nothing in the write path reads this column at all.
        """
        made = api.post(
            "/api/v1/transactions/",
            {
                "type": "expense",
                "amount_minor": 600_000,
                "currency": "TZS",
                "category": "food",
                "date": "2026-02-12",
                "description": "Groceries",
            },
            format="json",
        ).json()

        for code in ("USD", "EUR", ""):
            api.patch(ACCOUNT, {"reporting_currency": code}, format="json")

        after = api.get(f"/api/v1/transactions/{made['id']}/").json()

        assert after["amount_minor"] == made["amount_minor"] == -600_000
        assert after["currency"] == "TZS"
