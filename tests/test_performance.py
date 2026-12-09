"""A list of fifty costs what a list of one costs, plus the rows.

Phase 2 Stage 12's performance pass. What it found is worth saying plainly:
**every list endpoint already avoids the N+1**, because each stage that
added one was careful about it — `_counts` for the wallet in Stage 2,
`select_related("folder").prefetch_related("tags", …)` for the notepad in
Stage 6, `_transcripts_for` in Stage 9 and `_minutes_for` in Stage 11.

So this file fixes nothing. It **holds** what three stages each decided
separately, which is the part that was missing: a page assembled one row
at a time is invisible in a test that asserts on the payload, invisible in
review when the loop is a comprehension, and obvious only on a phone with
four hundred documents on it — by which time it is in somebody's hands.

## Why counts and not timings

A timing test fails on a busy machine and passes on a fast one, so nobody
trusts it and eventually it is deleted. The number of queries is a
property of the code: it either grows with the rows or it does not.

The absolute number is deliberately not asserted. It is allowed to change
— a new field, a new join — and pinning it would make every honest change
look like a regression. What may not change is the **shape**: constant in
the number of rows.

## What this cannot see, and why it does not pretend to

The ledger. Transactions, budgets, goals and every report are the engine's
tables, reached through `dialect.Connection` over a SQLite file or a
PostgreSQL schema — **not** through Django's connection, which is the only
thing `CaptureQueriesContext` can count. A transactions test in this file
would have watched an instrument that cannot see the endpoint and passed
whatever the endpoint did, which is worse than having no test: it reads as
coverage.

The engine's lists are one statement each by construction, because the
aggregation *is* the SQL (`reports.py`, and the note in `CLAUDE.md` about
why that SQL is not in an interface). What is covered here is the half
that is assembled in Python: the three ORM-backed lists Phase 2 added, and
the job list.
"""

from __future__ import annotations

import pytest
from django.db import connection
from django.test.utils import CaptureQueriesContext

DOCUMENTS = "/api/v1/documents/"
NOTES = "/api/v1/notes/"
RECORDINGS = "/api/v1/recordings/"
JPEG = b"\xff\xd8\xff\xe0" + b"0" * 64 + b"\xff\xd9"


@pytest.fixture
def store(tmp_path, ledger_path, settings_override):
    from lifepilot_api import fieldcrypt
    from lifepilot_api import storage as module

    with settings_override(
        LIFEPILOT_STORAGE_PROVIDER="local",
        LIFEPILOT_STORAGE_ROOT=str(tmp_path / "files"),
        LIFEPILOT_FIELD_KEYS=f"k1:{fieldcrypt.generate_key()}",
    ):
        yield module


def queries_for(client, url: str) -> int:
    with CaptureQueriesContext(connection) as counted:
        answered = client.get(url)
    assert answered.status_code == 200, answered.json()
    return len(counted)


def a_document(client, title: str) -> int:
    created = client.post(
        DOCUMENTS,
        {"kind": "driving_licence", "title": title},
        format="json",
    )
    assert created.status_code == 201, created.json()
    return created.json()["id"]


def with_a_file(client, document_id: int) -> None:
    from rest_framework.test import APIClient

    ticket = client.post(
        f"{DOCUMENTS}{document_id}/files/",
        {"content_type": "image/jpeg", "byte_size": len(JPEG)},
        format="json",
    )
    assert ticket.status_code == 201, ticket.json()
    issued = ticket.json()

    sent = APIClient().put(
        issued["upload_url"], data=JPEG, content_type="image/jpeg"
    )
    assert sent.status_code == 201, sent.content

    confirmed = client.post(
        f"{DOCUMENTS}{document_id}/files/{issued['id']}/confirm/"
    )
    assert confirmed.status_code == 200, confirmed.json()


def a_note(client, title: str) -> int:
    created = client.post(
        NOTES, {"title": title, "body": "something"}, format="json"
    )
    assert created.status_code == 201, created.json()
    return created.json()["id"]


def a_recording(client) -> int:
    created = client.post(
        RECORDINGS,
        {
            "consent_acknowledged": True,
            "duration_ms": 60_000,
            "language_hint": "mixed",
        },
        format="json",
    )
    assert created.status_code == 201, created.json()
    return created.json()["id"]


def constant_in_the_rows(client, url: str, add) -> tuple[int, int]:
    """Query counts for a page of one row and a page of six.

    The first request is thrown away: signing in creates an account row on
    the first call of a session, and the throttle and the language header
    each read something once. Counting a warmed client measures the
    endpoint rather than the first-request machinery.
    """
    add(1)
    queries_for(client, url)

    with_one = queries_for(client, url)

    for index in range(2, 7):
        add(index)

    with_six = queries_for(client, url)
    return with_one, with_six


# --- the three lists Phase 2 added ----------------------------------------


def test_the_document_list_does_not_grow_a_query_per_document(api, store):
    """Each row carries a file count, a byte total and an OCR state.

    All three are per-document figures, which is exactly the shape that
    becomes a query per row if somebody computes them in the loop that
    builds the payload. `_counts` does it in two queries for the page.
    """

    def add(index: int) -> None:
        document_id = a_document(api, f"Document {index}")
        with_a_file(api, document_id)

    with_one, with_six = constant_in_the_rows(api, DOCUMENTS, add)

    assert with_six == with_one, (with_one, with_six)


def test_the_note_list_does_not_grow_a_query_per_note(api):
    """A note's folder, its tags and its attachments are all joins."""

    def add(index: int) -> None:
        a_note(api, f"Note {index}")

    with_one, with_six = constant_in_the_rows(api, NOTES, add)

    assert with_six == with_one, (with_one, with_six)


def test_the_recording_list_does_not_grow_a_query_per_recording(api, store):
    """The transcript summary and the minutes summary, one query each.

    This is the one with history: the minutes summary counts items, so
    Stage 11 needed `prefetch_related("items")` to keep a page of fifty
    recordings from being fifty-one queries. Nothing asserted it until
    now.
    """

    def add(index: int) -> None:
        a_recording(api)

    with_one, with_six = constant_in_the_rows(api, RECORDINGS, add)

    assert with_six == with_one, (with_one, with_six)


def test_a_recording_list_with_transcripts_and_minutes_stays_constant(
    api, store
):
    """The same, with the two summaries actually populated.

    An empty summary is `None` and costs nothing to render, so a list of
    bare recordings would pass the test above even if both lookups were
    per-row. These have a transcript and a set of minutes each.
    """
    from django.contrib.auth import get_user_model

    from meetings.models import Minutes, Transcript

    api.get("/api/v1/account/")
    owner = get_user_model().objects.first()

    def add(index: int) -> None:
        from meetings.models import Recording

        recording = Recording.across_accounts.get(pk=a_recording(api))
        Transcript.objects.create(
            recording=recording, segment_count=3, character_count=120
        )
        Minutes.objects.create_for(owner, recording=recording)

    with_one, with_six = constant_in_the_rows(api, RECORDINGS, add)

    assert with_six == with_one, (with_one, with_six)


# --- and the operational one ----------------------------------------------


def test_the_job_list_does_not_grow_a_query_per_job(api):
    from django.contrib.auth import get_user_model

    from jobs.models import Kind, ProcessingJob

    api.get("/api/v1/account/")
    owner = get_user_model().objects.first()

    def add(index: int) -> None:
        ProcessingJob.objects.create_for(
            owner, kind=Kind.OCR, idempotency_key=f"job-{index}"
        )

    with_one, with_six = constant_in_the_rows(api, "/api/v1/jobs/", add)

    assert with_six == with_one, (with_one, with_six)
