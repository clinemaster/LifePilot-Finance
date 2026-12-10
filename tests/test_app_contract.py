"""What the app expects of a payload, against what the server sends.

Phase 2 Stage 24. The app's API repositories are tested against
**hand-written wire fixtures** — `wireDocument`, `wireRecording`,
`wireNote` and thirty-one others, each a Dart map spelling out the JSON
the server is believed to send. They were accurate when written and tied
to nothing: rename a field server-side and every one of those tests keeps
passing while the app silently reads `null`.

The project already guards the neighbouring seams. `test_api_reference.py`
holds the server to its **documentation**. `test_api_documents.py` holds
the **mock** to the server's thresholds and labels. `test_api_recordings.py`
holds the app's `MeetingCode` to the **refusal catalogue**. Nothing held
the app's idea of a *payload* to the payload.

So: build the real thing through the API and compare.

## The direction that matters

**Every key a fixture expects must be a key the server sends.** That is
the one that catches a rename, and it is what these tests fail on.

The other direction is reported and not failed: a server that adds a
field is behaving additively, and an app that ignores it is behaving
correctly. `measured_duration_ms` is the live example — Stage 16 added it
to the recording payload and no fixture mentions it, which is fine
because nothing in the app reads it yet.

## Every fixture is named here, covered or not

Thirty-four fixtures exist and this suite builds real payloads for the
ones that carry **somebody's own records**. The rest are listed in
`NOT_COMPARED` with a reason — a derived report that needs a seeded
ledger, an assistant answer that needs a provider. A fixture nobody
compares is the one that drifts, so adding a new one without deciding
which it is fails `test_every_wire_fixture_is_accounted_for`.
"""

from __future__ import annotations

import pathlib
import re

import pytest

ROOT = pathlib.Path(__file__).resolve().parent.parent

#: Where the app keeps its idea of the wire.
FIXTURE_FILES = (
    "mobile/test/api/fake_backend.dart",
    "mobile/test/wallet/api_wallet_repository_test.dart",
    "mobile/test/notes/api_notes_repository_test.dart",
    "mobile/test/meetings/api_meetings_repository_test.dart",
)

#: Fixtures this suite does not build a real payload for, and why.
#:
#: Each reason is a cost, not a shrug: every one of these needs something
#: the suite would otherwise not need — a seeded month of transactions, a
#: provider stub, a second account. They are covered by their own feature
#: suites instead; what they are **not** covered against is the server's
#: payload, which is this suite's whole subject.
NOT_COMPARED: dict[str, str] = {}


class Delegates(Exception):
    """This fixture has no map of its own; it calls another one."""

    def __init__(self, to: str):
        self.to = to
        super().__init__(to)


def _fixture_keys(source: str, name: str) -> set[str]:
    """The **top-level** keys of one `wire…` map.

    ## Bounded, because the first version of this was not

    Stage 24 looked for the body by searching forward from the
    declaration. Three fixtures have no map literal of their own —
    `wireExpiryNotice` and `wireNoteReminderNotice` delegate to
    `wireNotice`, and `wireConversation` assembles a local variable — so
    the search ran past them and **silently attributed the next
    fixture's keys to them**. The accounting test still passed, because
    the names were all accounted for; it was the key sets that were
    fiction.

    Nothing was wrong in the app or the server. What was wrong was a
    check that answered confidently about something it had not read, and
    it would have become a false pass the moment one of those three was
    promoted — which is what Stage 25 does.

    So the search stops at the next declaration, three body shapes are
    recognised, and a fixture with no map of its own raises [Delegates]
    rather than guessing.
    """
    import re as regex

    start = source.index(f"Map<String, Object?> {name}(")
    following = source.find("Map<String, Object?> ", start + 1)
    region = source[start : following if following != -1 else len(source)]

    # `=> { … }`, `return { … }`, or `final x = <String, Object?>{ … }`.
    opening = None
    for marker in ("=> {", "return {", "<String, Object?>{"):
        at = region.find(marker)
        if at != -1 and (opening is None or at < opening):
            opening = at

    if opening is None:
        # A fixture that calls another one. `wireExpiryNotice` is a
        # `wireNotice` with particular words in it.
        called = regex.search(r"=>\s*(wire\w+)\(", region)
        raise Delegates(called.group(1) if called else "something unknown")

    at = region.index("{", opening)
    depth = 0
    keys: set[str] = set()
    while at < len(region):
        character = region[at]
        if character == "{":
            depth += 1
        elif character == "}":
            depth -= 1
            if depth == 0:
                break
        elif depth == 1 and character == "'":
            end = region.index("'", at + 1)
            word = region[at + 1 : end]
            if region[end + 1 : end + 2] == ":" and regex.fullmatch(
                r"[a-z_][a-z0-9_]*", word
            ):
                keys.add(word)
            at = end
        at += 1

    assert keys, f"{name} has no top-level keys"
    return keys


def _all_fixtures() -> dict[str, tuple[str, set[str]]]:
    """Every `wire…` the app defines, by name, with the file it is in.

    A delegating fixture gets an empty key set and an entry in
    `DELEGATES`: it has no shape of its own, so there is nothing to
    compare and something else to check instead — that what it delegates
    to is itself compared.
    """
    found: dict[str, tuple[str, set[str]]] = {}
    DELEGATES.clear()
    for name in FIXTURE_FILES:
        source = (ROOT / name).read_text(encoding="utf-8")
        for match in re.finditer(r"Map<String, Object\?> (wire\w+)\(", source):
            fixture = match.group(1)
            try:
                found[fixture] = (name, _fixture_keys(source, fixture))
            except Delegates as delegation:
                DELEGATES[fixture] = delegation.to
                found[fixture] = (name, set())
    return found


#: Fixtures that are another fixture with particular words in them.
#:
#: Filled by `_all_fixtures`. Read by the accounting test, which asks the
#: only question a delegating fixture raises: is the thing it delegates to
#: compared?
DELEGATES: dict[str, str] = {}


def _first_row(insights: list) -> dict:
    """The first insight row there is, from whichever insight has them."""
    for insight in insights:
        rows = insight.get("rows") or []
        if rows:
            return rows[0]
    raise AssertionError(
        "no insight carried a row, so there is nothing to compare "
        "`wireInsightRow` against — ask the assistant something that "
        "produces a breakdown"
    )


# --- the real payloads ----------------------------------------------------


@pytest.fixture
def records(api, tmp_path, settings_override):
    """One of each kind of record, as the server answers for them.

    Built through the API rather than assembled, for the reason the
    export tests build through the API: a payload this suite composed
    itself would be this suite's idea of the contract, which is the thing
    being checked.
    """
    from lifepilot_api import fieldcrypt

    with settings_override(
        LIFEPILOT_STORAGE_PROVIDER="local",
        LIFEPILOT_STORAGE_ROOT=str(tmp_path / "files"),
        LIFEPILOT_FIELD_KEYS=f"k1:{fieldcrypt.generate_key()}",
        LIFEPILOT_JOB_RUNNER="inline",
    ):
        made: dict[str, dict] = {}

        document = api.post(
            "/api/v1/documents/",
            {
                "kind": "driving_licence",
                "title": "Licence",
                "document_number": "4001123456",
                "expires_on": "2026-10-23",
            },
            format="json",
        )
        assert document.status_code == 201, document.json()
        made["document"] = document.json()

        jpeg = b"\xff\xd8\xff\xe0" + b"0" * 64 + b"\xff\xd9"
        ticket = api.post(
            f"/api/v1/documents/{made['document']['id']}/files/",
            {"content_type": "image/jpeg", "byte_size": len(jpeg)},
            format="json",
        )
        assert ticket.status_code == 201, ticket.json()
        made["ticket"] = ticket.json()

        from rest_framework.test import APIClient

        sent = APIClient().put(
            made["ticket"]["upload_url"], data=jpeg, content_type="image/jpeg"
        )
        assert sent.status_code == 201, sent.content
        confirmed = api.post(
            f"/api/v1/documents/{made['document']['id']}"
            f"/files/{made['ticket']['id']}/confirm/"
        )
        assert confirmed.status_code == 200, confirmed.json()
        made["file"] = confirmed.json()

        share = api.post(
            f"/api/v1/documents/{made['document']['id']}/shares/",
            {"expires_in_hours": 24},
            format="json",
        )
        assert share.status_code == 201, share.json()
        made["share"] = share.json()

        note = api.post(
            "/api/v1/notes/",
            {"title": "Bridge meeting", "body": "the budget was agreed"},
            format="json",
        )
        assert note.status_code == 201, note.json()
        made["note"] = note.json()

        folder = api.post("/api/v1/folders/", {"name": "Work"}, format="json")
        assert folder.status_code == 201, folder.json()
        made["folder"] = folder.json()

        transaction = api.post(
            "/api/v1/transactions/",
            {
                "type": "expense",
                "amount_minor": 12_000,
                "currency": "TZS",
                "category": "food",
                "date": "2026-11-20",
                "description": "Lunch",
            },
            format="json",
        )
        assert transaction.status_code == 201, transaction.json()
        made["transaction"] = transaction.json()

        budget = api.post(
            "/api/v1/budgets/",
            {
                "budget_type": "category",
                "category": "food",
                "amount_minor": 200_000,
                "currency": "TZS",
                "month": "2026-11",
            },
            format="json",
        )
        assert budget.status_code == 201, budget.json()
        made["budget"] = budget.json()

        goal = api.post(
            "/api/v1/savings-goals/",
            {"name": "Boda boda", "target_minor": 2_500_000, "currency": "TZS"},
            format="json",
        )
        assert goal.status_code == 201, goal.json()
        made["goal"] = goal.json()

        recording = api.post(
            "/api/v1/recordings/",
            {
                "consent_acknowledged": True,
                "duration_ms": 2_730_000,
                "language_hint": "mixed",
                "title": "Board meeting",
            },
            format="json",
        )
        assert recording.status_code == 201, recording.json()
        made["recording"] = recording.json()

        # **The transcript and the minutes too**, because those are the
        # payloads this phase changed most: Stage 15 encrypted what they
        # carry, Stage 16 added a field to the recording, Stage 10 built
        # the citations. A suite that compared everything except the
        # moving parts would be checking the settled ones.
        made |= _said_and_decided(api, made["recording"]["id"], tmp_path)

        # And everything derived (Stage 25, risk R73). Stage 24 left
        # twenty-three fixtures classified rather than compared, each
        # wanting "a seeded ledger or a provider stub" — and both turned
        # out to be cheaper than that reads: the ledger is the four rows
        # above, and the assistant and the dictation provider both
        # default to one that runs in process.
        made |= _derived(api, made)

        yield made


def _derived(api, made: dict) -> dict:
    """The payloads computed from what is already there.

    Every one of these is a **read**, so nothing here changes what the
    rest of the suite sees — except the contribution, which is a write
    and is made last for that reason.
    """
    found: dict[str, dict] = {}

    summary = api.get(
        "/api/v1/reports/summary/?period=month&anchor=2026-11-20"
    )
    assert summary.status_code == 200, summary.json()
    found["report"] = summary.json()

    # `period` and `anchor`, the way `test_api_reports.py` asks: a bare
    # `month=` is not a window this endpoint knows, and it answers with
    # an empty breakdown rather than refusing — which is how the first
    # version of this reached `categories[0]` of nothing.
    categories = api.get(
        "/api/v1/reports/categories/?period=month&anchor=2026-11-20"
    )
    assert categories.status_code == 200, categories.json()
    found["categories"] = categories.json()

    budgets = api.get("/api/v1/budgets/summary/?month=2026-11")
    if budgets.status_code != 200:
        budgets = api.get("/api/v1/budgets/summary/")
    assert budgets.status_code == 200, budgets.json()
    found["budget_board"] = budgets.json()

    goals = api.get("/api/v1/savings-goals/summary/")
    assert goals.status_code == 200, goals.json()
    found["savings_board"] = goals.json()

    dashboard = api.get("/api/v1/dashboard/summary/")
    assert dashboard.status_code == 200, dashboard.json()
    found["dashboard"] = dashboard.json()

    # The assistant and the dictation reader both run in process and need
    # no credential, which is decision D24's whole point: a default that
    # works is a default somebody can review.
    asked = api.post(
        "/api/v1/assistant/chat/",
        {
            # A question the rule-based assistant answers **with
            # insights**, because the insight payload is a shape the app
            # has a fixture for. "How much did I spend" answers in
            # prose and carries none, which is a correct answer and not
            # a payload — the same lesson the minutes drafter taught in
            # Stage 24.
            "message": "Habari za fedha zangu?",
            "today": "2026-11-29",
        },
        format="json",
    )
    assert asked.status_code == 200, asked.json()
    found["answer"] = asked.json()

    usage = api.get("/api/v1/assistant/usage/")
    assert usage.status_code == 200, usage.json()
    found["assistant_usage"] = usage.json()

    conversations = api.get("/api/v1/assistant/conversations/")
    assert conversations.status_code == 200, conversations.json()
    found["conversations"] = conversations.json()

    extracted = api.post(
        "/api/v1/voice/transactions/extract/",
        {
            "transcription": "nilitumia elfu kumi kwa chakula leo",
            "today": "2026-11-29",
        },
        format="json",
    )
    assert extracted.status_code == 200, extracted.json()
    found["extraction"] = extracted.json()

    # A sweep first, so the inbox has something in it: the document above
    # expired in October, which is exactly what a notice is for.
    synced = api.post("/api/v1/notifications/sync/")
    assert synced.status_code == 200, synced.json()
    found["sync"] = synced.json()

    inbox = api.get("/api/v1/notifications/")
    assert inbox.status_code == 200, inbox.json()
    found["inbox"] = inbox.json()

    listed = api.get("/api/v1/transactions/?limit=5")
    assert listed.status_code == 200, listed.json()
    found["page"] = listed.json()

    conversation = api.get(
        f"/api/v1/assistant/conversations/{found['answer']['conversation_id']}/"
    )
    assert conversation.status_code == 200, conversation.json()
    found["conversation_detail"] = conversation.json()

    # The write, last.
    contributed = api.post(
        f"/api/v1/savings-goals/{made['goal']['id']}/contributions/",
        {"amount_minor": 50_000, "date": "2026-11-21", "note": "First"},
        format="json",
    )
    assert contributed.status_code == 201, contributed.json()
    found["movement_result"] = contributed.json()

    movements = api.get(
        f"/api/v1/savings-goals/{made['goal']['id']}/movements/"
    )
    assert movements.status_code == 200, movements.json()
    found["movement_page"] = movements.json()

    return found


def _said_and_decided(api, recording_id: str, tmp_path) -> dict:
    """Give a recording audio, a transcript and a set of minutes."""
    from rest_framework.test import APIClient

    from meetings import segments, transcribe

    audio = (
        b"\x00\x00\x00\x18ftypmp42"
        + b"\x00" * 8
        + b"mp42isom"
        + b"\x00" * 32
    )

    ticket = api.post(
        f"/api/v1/recordings/{recording_id}/audio/",
        {
            "content_type": "audio/mp4",
            "byte_size": len(audio),
            # Checked here before any bytes move, which is why it is
            # required (D72).
            "duration_ms": 2_730_000,
        },
        format="json",
    )
    assert ticket.status_code == 201, ticket.json()
    sent = APIClient().put(
        ticket.json()["upload_url"], data=audio, content_type="audio/mp4"
    )
    assert sent.status_code == 201, sent.content
    confirmed = api.post(f"/api/v1/recordings/{recording_id}/audio/confirm/")
    assert confirmed.status_code == 200, confirmed.json()

    class Heard:
        name = "fake"
        sends_file_offsite = False

        def listen(self, handle, *, content_type, language):
            handle.read()
            return segments.normalise(
                # The same five lines `test_api_minutes.py` uses, because
                # the extractive drafter only finds what announces
                # itself: a transcript of pleasantries drafts to nothing,
                # which is a legitimate answer and not a payload.
                [
                    (0, 4_000, "Habari za asubuhi, tuanze kikao.", ""),
                    (4_000, 9_000, "So we agreed to use the Ubungo supplier.", ""),
                    (9_000, 14_000, "Action for Juma to send the quotation.", ""),
                    (
                        14_000,
                        19_000,
                        "The problem is the permit may not arrive in time.",
                        "",
                    ),
                    (19_000, 23_000, "Asanteni sana, tuonane wiki ijayo.", ""),
                ],
                language="sw",
            )

    previous = transcribe.PROVIDERS.get("fake")
    transcribe.PROVIDERS["fake"] = Heard
    try:
        from django.test import override_settings

        with override_settings(LIFEPILOT_TRANSCRIPTION_PROVIDER="fake"):
            asked = api.post(f"/api/v1/recordings/{recording_id}/transcribe/")
            assert asked.status_code in (200, 202), asked.json()

        transcript = api.get(f"/api/v1/recordings/{recording_id}/transcript/")
        assert transcript.status_code == 200, transcript.json()

        drafted = api.post(f"/api/v1/recordings/{recording_id}/minutes/")
        assert drafted.status_code in (200, 202), drafted.json()
        minutes = api.get(f"/api/v1/recordings/{recording_id}/minutes/")
        assert minutes.status_code == 200, minutes.json()
    finally:
        if previous is None:
            transcribe.PROVIDERS.pop("fake", None)
        else:
            transcribe.PROVIDERS["fake"] = previous

    # The segments are a **page** of their own, not a field on the
    # transcript: Stage 10 split them out so a citation can point at one
    # and an edit can replace one.
    body = transcript.json()
    segments_page = body.get("segments") or body.get("results") or []
    if not segments_page:
        listed = api.get(f"/api/v1/recordings/{recording_id}/transcript/segments/")
        assert listed.status_code == 200, listed.json()
        segments_page = listed.json()["results"]

    assert segments_page, "a transcript with no segments proves nothing"
    return {"segment": segments_page[0], "minutes": minutes.json()}


#: Which fixture is which payload, and how to reach it.
#:
#: A callable rather than a key, because half of these are **nested**: a
#: slice lives inside a report, a notice inside an inbox, an insight
#: inside an answer. Comparing a nested fixture against its container
#: would pass for the wrong reason — the container's keys are not the
#: slice's.
COMPARED = {
    # --- a person's own records ----------------------------------------
    "wireDocument": lambda r: r["document"],
    "wireFile": lambda r: r["file"],
    "wireNote": lambda r: r["note"],
    "wireFolder": lambda r: r["folder"],
    "wireTransaction": lambda r: r["transaction"],
    "wireBudget": lambda r: r["budget"],
    "wireGoal": lambda r: r["goal"],
    "wireRecording": lambda r: r["recording"],
    "wireSegment": lambda r: r["segment"],
    "wireMinutes": lambda r: r["minutes"],
    # --- derived, which is where the arithmetic lives ------------------
    "wireReport": lambda r: r["dashboard"],
    "wireReportSummary": lambda r: r["report"],
    "wireBudgetBoard": lambda r: r["budget_board"],
    "wireSavingsBoard": lambda r: r["savings_board"],
    "wirePoint": lambda r: r["report"]["points"][0],
    "wireTotals": lambda r: r["report"]["totals"],
    "wireSlice": lambda r: r["categories"]["categories"][0],
    "wirePage": lambda r: r["page"],
    # --- savings movements --------------------------------------------
    "wireMovement": lambda r: r["movement_page"]["results"][0],
    "wireMovementPage": lambda r: r["movement_page"],
    "wireMovementResult": lambda r: r["movement_result"],
    # --- the assistant and dictation, on their in-process providers ----
    "wireAnswer": lambda r: r["answer"],
    "wireAssistantUsage": lambda r: r["assistant_usage"],
    "wireConversations": lambda r: r["conversations"],
    "wireConversation": lambda r: r["conversations"]["results"][0],
    "wireChatMessage": lambda r: r["conversation_detail"]["messages"][0],
    "wireInsight": lambda r: r["answer"]["insights"][0],
    # Not `insights[0]["rows"][0]`: the first insight is a headline with
    # no rows under it, and the rows live on the breakdown beside it.
    "wireInsightRow": lambda r: _first_row(r["answer"]["insights"]),
    "wireExtraction": lambda r: r["extraction"],
    # --- notices -------------------------------------------------------
    "wireInbox": lambda r: r["inbox"],
    "wireNotice": lambda r: r["inbox"]["results"][0],
    "wireNoticeSettings": lambda r: r["sync"]["preferences"],
    "wireSyncResult": lambda r: r["sync"],
}


def test_every_key_the_app_expects_is_a_key_the_server_sends(records):
    """The gate. A rename server-side fails here and nowhere else."""
    fixtures = _all_fixtures()
    wrong: list[str] = []

    for fixture, reach in COMPARED.items():
        assert fixture in fixtures, f"{fixture} is no longer defined"
        _, expected = fixtures[fixture]

        payload = reach(records)
        assert isinstance(payload, dict), f"{fixture} reaches no object"
        sent = set(payload)

        for key in sorted(expected - sent):
            wrong.append(f"{fixture} expects {key!r}; the payload has no such key")

    assert wrong == [], (
        "the app reads a field the server does not send — a screen will "
        f"show a default and nothing will say why: {wrong}"
    )


def test_fields_the_server_added_are_reported_not_failed(records, capsys):
    """Additive is allowed, and worth seeing.

    Printed rather than asserted: a server that adds a field is behaving
    correctly and an app that ignores it is too. The list is here so that
    *deciding* to ignore one is a thing somebody does on purpose —
    `measured_duration_ms` has been ignorable since Stage 16, and this is
    where that becomes visible.
    """
    fixtures = _all_fixtures()
    unread = {}

    for fixture, reach in COMPARED.items():
        _, expected = fixtures[fixture]
        extra = sorted(set(reach(records)) - expected)
        if extra:
            unread[fixture] = extra

    # Not an assertion about the count: an assertion that nothing is
    # hidden. The print is the deliverable.
    print("\nfields the server sends that no fixture mentions:")
    for fixture, keys in sorted(unread.items()):
        print(f"  {fixture}: {', '.join(keys)}")

    assert isinstance(unread, dict)


def test_every_wire_fixture_is_accounted_for():
    """A fixture nobody compares is the one that drifts (gate).

    Thirty-four exist. Each is either compared against a real payload or
    named in `NOT_COMPARED` with the reason it is not — so a thirty-fifth
    cannot arrive unnoticed.
    """
    fixtures = _all_fixtures()
    unaccounted = sorted(
        name
        for name in fixtures
        if name not in COMPARED
        and name not in NOT_COMPARED
        and name not in DELEGATES
    )

    assert unaccounted == [], (
        "a wire fixture nothing holds to the server: compare it in "
        f"COMPARED, or say why not in NOT_COMPARED — {unaccounted}"
    )

    gone = sorted(
        name
        for name in list(COMPARED) + list(NOT_COMPARED)
        if name not in fixtures
    )
    assert gone == [], f"named here and no longer in the app: {gone}"

    # A delegating fixture has no shape of its own — `wireExpiryNotice`
    # is a `wireNotice` with particular words in it — so the question it
    # raises is whether the thing it delegates to is compared.
    adrift = sorted(
        f"{name} -> {to}"
        for name, to in DELEGATES.items()
        if to not in COMPARED
    )
    assert adrift == [], (
        "a fixture delegates to one nothing compares, so neither is held "
        f"to the server: {adrift}"
    )
