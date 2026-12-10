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
NOT_COMPARED = {
    "wireAnswer": "an assistant answer; needs an assistant provider",
    "wireAssistantUsage": "the assistant's allowance, same provider",
    "wireChatMessage": "one turn of a conversation, same provider",
    "wireConversation": "a conversation, same provider",
    "wireConversations": "a page of them, same provider",
    "wireExtraction": "a dictated transaction; needs a voice provider",
    "wireInsight": "a derived insight; needs a seeded ledger",
    "wireInsightRow": "a row of one, same",
    "wireReport": "a derived report; needs a seeded ledger",
    "wireSlice": "a category slice of one, same",
    "wirePoint": "a point on a trend, same",
    "wireTotals": "the totals of one, same",
    "wireBudgetBoard": "budgets with their spending, needs a seeded month",
    "wireSavingsBoard": "goals with their progress, same",
    "wireMovementPage": "a page of contributions, same",
    "wireMovementResult": "what a contribution answered with, same",
    "wireMovement": "one contribution, same",
    "wirePage": "the generic page wrapper, which has no endpoint of its own",
    "wireSyncResult": "what a notification sync answered with",
    "wireNoticeSettings": "the notice channels; covered by test_api_notifications",
    "wireNotice": "one notice; needs a swept expiry or reminder",
    "wireExpiryNotice": "the same, for a document",
    "wireNoteReminderNotice": "the same, for a note",
    "wireInbox": "a page of notices, same",
}


def _fixture_keys(source: str, name: str) -> set[str]:
    """The **top-level** keys of one `wire…` map.

    Brace-aware rather than regex-to-the-end: `wireRecording` embeds a
    transcript and a set of minutes, and a flat scan would report their
    keys as the recording's own — which is how the first version of this
    read thirty-seven keys off a nineteen-key payload and briefly looked
    like a drift.
    """
    start = source.index(f"Map<String, Object?> {name}(")

    # Two shapes, and the first version of this only knew one. An arrow
    # body is `=> { … }`; a block body computes something first and then
    # `return { … }`. Looking only for the arrow walked past `wireGoal`
    # into the next fixture and reported *its* keys as the goal's — which
    # looked exactly like a drift and was a parser bug.
    arrow = source.find("=> {", start)
    block = source.find("return {", start)
    candidates = [at for at in (arrow, block) if at != -1]
    assert candidates, f"{name} has no map body"
    first = min(candidates)
    opening = source.index("{", first)

    depth = 0
    keys: set[str] = set()
    at = opening
    while at < len(source):
        character = source[at]
        if character == "{":
            depth += 1
        elif character == "}":
            depth -= 1
            if depth == 0:
                break
        elif depth == 1 and character == "'":
            end = source.index("'", at + 1)
            word = source[at + 1 : end]
            after = source[end + 1 : end + 2]
            if after == ":" and re.fullmatch(r"[a-z_][a-z0-9_]*", word):
                keys.add(word)
            at = end
        at += 1

    assert keys, f"{name} has no top-level keys"
    return keys


def _all_fixtures() -> dict[str, tuple[str, set[str]]]:
    """Every `wire…` the app defines, by name, with the file it is in."""
    found: dict[str, tuple[str, set[str]]] = {}
    for name in FIXTURE_FILES:
        source = (ROOT / name).read_text(encoding="utf-8")
        for match in re.finditer(r"Map<String, Object\?> (wire\w+)\(", source):
            fixture = match.group(1)
            found[fixture] = (name, _fixture_keys(source, fixture))
    return found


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

        yield made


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


#: Which fixture is which payload.
COMPARED = {
    "wireDocument": "document",
    "wireFile": "file",
    "wireNote": "note",
    "wireFolder": "folder",
    "wireTransaction": "transaction",
    "wireBudget": "budget",
    "wireGoal": "goal",
    "wireRecording": "recording",
    "wireSegment": "segment",
    "wireMinutes": "minutes",
}


def test_every_key_the_app_expects_is_a_key_the_server_sends(records):
    """The gate. A rename server-side fails here and nowhere else."""
    fixtures = _all_fixtures()
    wrong: list[str] = []

    for fixture, which in COMPARED.items():
        assert fixture in fixtures, f"{fixture} is no longer defined"
        _, expected = fixtures[fixture]
        sent = set(records[which])

        for key in sorted(expected - sent):
            wrong.append(f"{fixture} expects {key!r}, {which} payload has no such key")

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

    for fixture, which in COMPARED.items():
        _, expected = fixtures[fixture]
        extra = sorted(set(records[which]) - expected)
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
        if name not in COMPARED and name not in NOT_COMPARED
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
