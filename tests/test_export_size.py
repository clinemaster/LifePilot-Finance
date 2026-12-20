"""How big one copy of everything may be.

Phase 2 Stage 48, risk **R91**.

`ARTEFACT_BYTES`'s comment has reasoned since Stage 17 about a 64 MB
document fitting a 96 MB sealed object, and ended:

> *"The export would otherwise build successfully and be refused on the
> way into the store, which is the worst of both."*

Which is what happened, because **nothing enforced the 64 MB**. The
sealed ceiling is checked by `put`, after the document has been built,
rendered and sealed — three copies in a worker's memory — so a large
account did the whole job and was then told its file was too big.

Two of these are the fix. The rest are the relation between three
numbers that live in two modules and had nothing holding them together:
what a row costs, what a document may weigh, and what the object may
weigh.

Stage 49 kept every one of them and changed two of the numbers. The
ceiling is no longer about a worker holding three copies — the artefact
is framed, and nothing holds the document whole — so what bounds a copy
now is `export.build`, which still materialises every row before any of
them are rendered. `tests/test_export_frames.py` is that stage;
this file is still the arithmetic.
"""

from __future__ import annotations

import pytest

EXPORT = "/api/v1/account/export/"


@pytest.fixture
def account(api, tmp_path, settings_override):
    from lifepilot_api import fieldcrypt

    with settings_override(
        LIFEPILOT_STORAGE_PROVIDER="local",
        LIFEPILOT_STORAGE_ROOT=str(tmp_path / "files"),
        LIFEPILOT_FIELD_KEYS=f"k1:{fieldcrypt.generate_key()}",
    ):
        yield api


def build(api):
    """Ask for a copy and return `(job, row)`."""
    from accounts.models import AccountExport
    from jobs.models import Kind, ProcessingJob

    # The job's key is `export:<date>`, so a second ask on the same day is
    # the same job and does no work. Cleared, because these tests want it
    # built again with the account in a different state.
    ProcessingJob.across_accounts.filter(kind=Kind.EXPORT).delete()

    asked = api.post(EXPORT)
    assert asked.status_code == 202, asked.json()

    job = (
        ProcessingJob.across_accounts.filter(kind=Kind.EXPORT)
        .order_by("-requested_at")
        .first()
    )
    row = AccountExport.across_accounts.order_by("-created_at").first()
    return job, row


def a_transaction(api, index: int):
    sent = api.post(
        "/api/v1/transactions/",
        {
            "amount_minor": 125_00 + index,
            "type": "expense",
            "date": "2026-11-20",
            "category": "food",
            "description": f"Shoprite Mlimani City run {index}",
        },
        format="json",
    )
    assert sent.status_code == 201, sent.json()


# --- the fix --------------------------------------------------------------


def test_a_copy_too_large_to_hold_is_refused_before_it_is_sealed(
    account, monkeypatch
):
    """And refused with a sentence about the situation, not about a file.

    `storage.file.too_large` is worded for an upload — *"A file may be at
    most 96 MB"* — which is true and useless to somebody who did not
    choose a file. This one says what happened to **their records**.
    """
    from lifepilot_api import export_job, storage
    from accounts.models import AccountExport

    a_transaction(account, 1)

    # A ceiling smaller than any real document, so the refusal is the
    # subject rather than an account with a hundred thousand rows.
    monkeypatch.setattr(storage, "ARTEFACT_PLAINTEXT_BYTES", 100)

    job, row = build(account)

    assert job.failure_code == "account.export.too_large"
    assert row is None, "nothing was written"
    assert not AccountExport.across_accounts.exists()

    # And it is **final**: asking again will not make the account smaller,
    # which is Stage 18's rule about what deserves another attempt.
    assert job.attempts == 1


def test_and_the_sentence_is_in_both_languages(account, monkeypatch):
    from lifepilot import refusals
    from lifepilot_api import storage

    a_transaction(account, 1)
    monkeypatch.setattr(storage, "ARTEFACT_PLAINTEXT_BYTES", 100)
    build(account)

    for tongue in ("en", "sw"):
        said = refusals.written("account.export.too_large", tongue, megabytes=64)
        # The number in the sentence is whatever the ceiling is; 64 here
        # is the formatting, not the limit.
        assert said, tongue
        assert "64" in said


def test_nothing_is_sealed_or_stored_when_it_is_refused(
    account, monkeypatch, tmp_path
):
    """The point of refusing early, measured where it shows.

    Sealing is the second copy of the document and `BytesIO` the third.
    Refusing after them is what the old ceiling did; refusing here means
    the store never hears about it.
    """
    from lifepilot_api import storage

    a_transaction(account, 1)
    monkeypatch.setattr(storage, "ARTEFACT_PLAINTEXT_BYTES", 100)

    build(account)

    written = [path for path in (tmp_path / "files").rglob("*") if path.is_file()]
    assert written == [], "the store was asked for something"


def test_a_previous_copy_survives_a_refusal(account, monkeypatch):
    """Yesterday's copy is not the price of today's being too big.

    The same property Stage 17 holds for a server with no keys: the
    refusal happens before anything is removed.
    """
    from accounts.models import AccountExport
    from lifepilot_api import storage

    a_transaction(account, 1)
    _, first = build(account)
    assert first is not None
    before = first.storage_key

    monkeypatch.setattr(storage, "ARTEFACT_PLAINTEXT_BYTES", 100)
    job, _ = build(account)

    assert job.failure_code == "account.export.too_large"
    kept = AccountExport.across_accounts.order_by("-created_at").first()
    assert kept is not None, "the previous copy was taken away"
    assert kept.storage_key == before


# --- the relation ---------------------------------------------------------


def test_the_sealed_ceiling_holds_a_full_document():
    """Sealing adds about a third, so the pair has to stay in that ratio.

    This is the arithmetic the Stage 17 comment did by hand. Written down
    it cannot drift: raising one number without the other makes a
    document that passes the first check and is refused by `put`, which
    is the failure this stage exists to remove.
    """
    from lifepilot_api import storage

    sealed_ceiling = storage.ARTEFACT_BYTES[
        "application/vnd.lifepilot.sealed"
    ]
    plaintext = storage.ARTEFACT_PLAINTEXT_BYTES

    # A Fernet token is about four thirds of what went in.
    assert sealed_ceiling >= plaintext * 4 // 3, (
        f"{plaintext} bytes of document seals to about "
        f"{plaintext * 4 // 3}, and the object ceiling is "
        f"{sealed_ceiling} — so a document inside its own limit would be "
        "refused by the store"
    )


def test_the_ceiling_covers_the_number_of_records_it_claims(account):
    """The claim and the measurement, in one place (gate).

    Stage 48's comment said 64 MB *"left room for an account with a
    decade of records"*. A transaction measured at **574 bytes**, so a
    decade at a thousand a month — 120,000 rows — is about 69 MB and did
    **not** fit. The comment states a measured number instead, and this
    re-measures it on every run: the row format is allowed to change and
    the claim is not allowed to stop being true.

    Stage 49 raised the ceiling to 256 MB, because frames took memory
    out of the reason — so the claim it is held to went up with it, to
    the *few hundred thousand transactions* its comment now says.

    **And Release 2 Phase J made it fall**, which is the first time this
    gate has fired for the reason it exists. Schema v18 put four more
    fields on a transaction, a row in the export grew from 574 bytes to
    about 790, and the 400,000 this asserted stopped being true — with
    nothing broken and nothing to fix but the claim. The floor is 300,000
    now, and re-measuring is the right response to it firing again rather
    than lowering the floor each time.
    """
    from lifepilot_api import storage

    _, empty = build(account)
    assert empty is not None
    nothing = empty.byte_size

    rows = 20
    for index in range(rows):
        a_transaction(account, index)

    _, filled = build(account)
    assert filled is not None

    per_row = (filled.byte_size - nothing) / rows
    assert per_row > 0, "a transaction weighs nothing, so this proves nothing"

    covers = storage.ARTEFACT_PLAINTEXT_BYTES / per_row

    # What `ARTEFACT_PLAINTEXT_BYTES`'s comment says it holds.
    assert covers >= 300_000, (
        f"a transaction costs {per_row:.0f} bytes, so the {
            storage.ARTEFACT_PLAINTEXT_BYTES // (1024 * 1024)
        } MB "
        f"ceiling holds about {covers:.0f} of them — fewer than the "
        "300,000 its comment claims"
    )
