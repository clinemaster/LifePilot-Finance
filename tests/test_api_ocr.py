"""Reading a document: the seam, the job, the states, and the trigger.

The point of this stage is not any one engine — it is that a reading is
**asked for**, happens elsewhere, can fail without losing the file, and can
be asked for twice without costing twice.

The real `local` provider is exercised where it can be: a text-layer PDF
needs nothing but `pypdf`, so that path runs for real. The Tesseract path
cannot run here (no binary on this machine or on CI), and the tests about it
are tests of what the server *says* when it cannot read — which is the part
that was worth getting right anyway.
"""

from __future__ import annotations

import pytest

DOCUMENTS = "/api/v1/documents/"

JPEG = b"\xff\xd8\xff\xe0" + b"\x00" * 64


def a_text_pdf(words: str = "NIDA 19920411 Amina Hassan") -> bytes:
    """A real PDF with a real text layer, built with `pypdf`.

    Hand-rolled rather than committed as a fixture file: the bytes are the
    point of the test, and a reader can see exactly what the text layer
    contains instead of trusting a binary blob in the repository.

    **The font resource is load-bearing.** Without `/Resources /Font /F1`
    the content stream is still valid PDF and `extract_text()` returns
    nothing — so the first version of this helper produced a file that
    tested the *no text layer* path while claiming to test the other one,
    and twelve tests agreed with each other about the wrong thing.
    """
    import io

    from pypdf import PdfWriter
    from pypdf.generic import DecodedStreamObject, DictionaryObject, NameObject

    writer = PdfWriter()
    page = writer.add_blank_page(width=200, height=200)

    font = DictionaryObject()
    font.update(
        {
            NameObject("/Type"): NameObject("/Font"),
            NameObject("/Subtype"): NameObject("/Type1"),
            NameObject("/BaseFont"): NameObject("/Helvetica"),
        }
    )
    fonts = DictionaryObject()
    fonts[NameObject("/F1")] = font
    resources = DictionaryObject()
    resources[NameObject("/Font")] = fonts
    page[NameObject("/Resources")] = resources

    stream = DecodedStreamObject()
    stream.set_data(f"BT /F1 12 Tf 10 100 Td ({words}) Tj ET".encode("latin-1"))
    page[NameObject("/Contents")] = stream

    buffer = io.BytesIO()
    writer.write(buffer)
    return buffer.getvalue()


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


@pytest.fixture
def wallet(api, store):
    return api


def a_document(client) -> int:
    created = client.post(
        DOCUMENTS, {"kind": "nida", "title": "National ID"}, format="json"
    )
    assert created.status_code == 201, created.json()
    return created.json()["id"]


def with_file(client, body=JPEG, content_type="image/jpeg") -> tuple[int, int]:
    """A document with one stored file. Returns both ids."""
    from rest_framework.test import APIClient

    document_id = a_document(client)
    ticket = client.post(
        f"{DOCUMENTS}{document_id}/files/",
        {"content_type": content_type, "byte_size": len(body)},
        format="json",
    )
    assert ticket.status_code == 201, ticket.json()
    issued = ticket.json()

    sent = APIClient().put(
        issued["upload_url"], data=body, content_type=content_type
    )
    assert sent.status_code == 201, sent.content

    confirmed = client.post(
        f"{DOCUMENTS}{document_id}/files/{issued['id']}/confirm/"
    )
    assert confirmed.status_code == 200, confirmed.json()
    return document_id, issued["id"]


def ocr_url(document_id: int, file_id: int) -> str:
    return f"{DOCUMENTS}{document_id}/files/{file_id}/ocr/"


# --- nothing reads a document unless somebody asks ------------------------


def test_confirming_an_upload_does_not_start_a_reading(wallet):
    """The directive's *"make expensive AI operations explicit and
    controllable by the user"*, implemented as the absence of a trigger.

    This test is the whole of that absence. If a later stage ever makes
    confirm queue OCR, this is what says so.
    """
    from jobs.models import ProcessingJob

    document_id, file_id = with_file(wallet)

    files = wallet.get(f"{DOCUMENTS}{document_id}/files/").json()["results"]
    assert files[0]["ocr_state"] == "none"
    assert ProcessingJob.across_accounts.count() == 0


def test_a_document_with_no_reading_says_so_rather_than_nothing(wallet):
    document_id, _ = with_file(wallet)

    assert wallet.get(f"{DOCUMENTS}{document_id}/").json()["ocr_state"] == "none"


def test_asking_for_a_reading_queues_one_and_says_it_accepted_the_work(wallet):
    document_id, file_id = with_file(wallet)

    asked = wallet.post(ocr_url(document_id, file_id))

    assert asked.status_code == 202
    assert asked.json()["job"]["kind"] == "ocr"
    assert asked.json()["job"]["target_id"] == file_id


def test_asking_twice_is_one_reading(wallet):
    """The key is derived from the work, so a second request returns the
    first job rather than reading the same file twice — which is the whole
    of why `jobs` was built before it had a customer."""
    from jobs.models import ProcessingJob

    document_id, file_id = with_file(wallet)

    first = wallet.post(ocr_url(document_id, file_id))
    second = wallet.post(ocr_url(document_id, file_id))

    assert first.status_code == 202
    # Also 202, and deliberately: asking again *submits* the job that
    # already exists rather than handing back a row nothing will run. What
    # is idempotent is the **work** — one job, one reading, one bill.
    assert second.status_code == 202
    assert first.json()["job"]["id"] == second.json()["job"]["id"]
    assert ProcessingJob.across_accounts.count() == 1


def test_a_file_with_no_bytes_cannot_be_read(wallet):
    document_id = a_document(wallet)
    ticket = wallet.post(
        f"{DOCUMENTS}{document_id}/files/",
        {"content_type": "image/jpeg", "byte_size": 68},
        format="json",
    ).json()

    refused = wallet.post(ocr_url(document_id, ticket["id"]))

    assert refused.status_code == 409
    assert "not been uploaded" in refused.json()["detail"]


def test_a_reading_counts_against_a_daily_allowance(wallet, settings_override):
    """A cost ceiling, not a product tier. Nothing is spent without a tap,
    so this bounds a loop in a client rather than a person."""
    document_id, file_id = with_file(wallet)

    with settings_override(LIFEPILOT_OCR_DAILY_LIMIT=0):
        refused = wallet.post(ocr_url(document_id, file_id))

    assert refused.status_code == 429
    assert "limit" in refused.json()["detail"].lower()


# --- the real text-layer path ---------------------------------------------


def test_a_pdf_with_a_text_layer_is_read_for_real(wallet):
    """No binary, no credential, nothing to provision: `pypdf` lifts the
    text and this whole path runs in-process."""
    document_id, file_id = with_file(
        wallet, body=a_text_pdf(), content_type="application/pdf"
    )

    asked = wallet.post(ocr_url(document_id, file_id))
    assert asked.status_code == 202

    # The `inline` runner ran it inside the request that asked.
    text = wallet.get(ocr_url(document_id, file_id))

    assert text.status_code == 200
    body = text.json()
    assert "19920411" in body["text"]
    assert body["provider"] == "local"
    assert body["character_count"] > 0


def test_a_file_that_has_been_read_reports_done(wallet):
    document_id, file_id = with_file(
        wallet, body=a_text_pdf(), content_type="application/pdf"
    )
    wallet.post(ocr_url(document_id, file_id))

    files = wallet.get(f"{DOCUMENTS}{document_id}/files/").json()["results"]

    assert files[0]["ocr_state"] == "done"
    assert wallet.get(f"{DOCUMENTS}{document_id}/").json()["ocr_state"] == "done"


def test_asking_again_after_a_reading_returns_the_text_rather_than_requeueing(
    wallet,
):
    from jobs.models import ProcessingJob

    document_id, file_id = with_file(
        wallet, body=a_text_pdf(), content_type="application/pdf"
    )
    wallet.post(ocr_url(document_id, file_id))

    again = wallet.post(ocr_url(document_id, file_id))

    assert again.status_code == 200
    assert "19920411" in again.json()["text"]
    assert ProcessingJob.across_accounts.count() == 1


def test_a_reading_is_idempotent_even_if_the_job_runs_twice(wallet):
    """A worker restarted mid-job leaves the row `running` and another
    worker re-claims it. The handler checks for the **output** rather than
    trusting the state, so a re-run produces one result and not two."""
    from jobs import queue
    from jobs.models import Kind, ProcessingJob, State
    from wallet.models import OcrResult

    document_id, file_id = with_file(
        wallet, body=a_text_pdf(), content_type="application/pdf"
    )
    wallet.post(ocr_url(document_id, file_id))
    assert OcrResult.objects.count() == 1

    # Put the job back and run it again, which is exactly what
    # `reclaim_stale` does to a stranded one.
    job = ProcessingJob.across_accounts.get(kind=Kind.OCR)
    ProcessingJob.across_accounts.filter(pk=job.pk).update(state=State.QUEUED)
    queue.execute(job.pk)

    assert OcrResult.objects.count() == 1


# --- when there is nothing to read ----------------------------------------


def test_a_pdf_with_no_text_layer_is_unsupported_rather_than_failed(wallet):
    """Retrying will not help, which is what `unsupported` means — and the
    job **succeeded**: it did the work and the answer is "no text"."""
    from jobs.models import Kind, ProcessingJob, State

    document_id, file_id = with_file(
        wallet, body=a_text_pdf(words=""), content_type="application/pdf"
    )

    wallet.post(ocr_url(document_id, file_id))

    files = wallet.get(f"{DOCUMENTS}{document_id}/files/").json()["results"]
    assert files[0]["ocr_state"] == "unsupported"
    assert ProcessingJob.across_accounts.get(kind=Kind.OCR).state == State.SUCCEEDED


def test_reading_an_unsupported_file_says_there_is_nothing_rather_than_wait(
    wallet,
):
    document_id, file_id = with_file(
        wallet, body=a_text_pdf(words=""), content_type="application/pdf"
    )
    wallet.post(ocr_url(document_id, file_id))

    asked = wallet.get(ocr_url(document_id, file_id))

    assert asked.status_code == 409
    assert "no text" in asked.json()["detail"].lower()


def test_a_file_never_asked_about_is_a_404_rather_than_a_409(wallet):
    """There is nothing here, as opposed to something that is not ready."""
    document_id, file_id = with_file(wallet)

    assert wallet.get(ocr_url(document_id, file_id)).status_code == 404


# --- when the server cannot read at all -----------------------------------


@pytest.fixture
def no_reader(monkeypatch):
    """A server whose provider reports itself unavailable.

    Which is the real state of this machine and of CI for a photograph:
    Tesseract is a system package and neither has it. Forced rather than
    assumed, so the test says the same thing on a machine that does.
    """
    from wallet import ocr

    class Unavailable:
        name = "local"
        sends_file_offsite = False

        def read(self, handle, *, content_type, language):
            raise ocr.OcrUnavailable()

    monkeypatch.setitem(ocr.PROVIDERS, "local", Unavailable)
    return ocr


def test_a_server_that_cannot_read_says_so_and_keeps_the_file(wallet, no_reader):
    """The scan is somebody's document. Refusing to read it is not a reason
    to lose it."""
    from jobs.models import Kind, ProcessingJob

    document_id, file_id = with_file(wallet)

    wallet.post(ocr_url(document_id, file_id))

    files = wallet.get(f"{DOCUMENTS}{document_id}/files/").json()["results"]
    assert files[0]["ocr_state"] == "failed"
    # The file is still there, still stored, still downloadable.
    assert files[0]["is_stored"] is True
    assert (
        wallet.get(f"{DOCUMENTS}{document_id}/files/{file_id}/download/").status_code
        == 200
    )

    job = ProcessingJob.across_accounts.get(kind=Kind.OCR)
    assert job.failure_code == "wallet.ocr.unavailable"


def test_the_failure_reaches_the_client_in_its_own_language(wallet, no_reader):
    document_id, file_id = with_file(wallet)
    asked = wallet.post(ocr_url(document_id, file_id))
    job_id = asked.json()["job"]["id"]

    english = wallet.get(f"/api/v1/jobs/{job_id}/").json()["failure"]
    swahili = wallet.get(
        f"/api/v1/jobs/{job_id}/", HTTP_ACCEPT_LANGUAGE="sw"
    ).json()["failure"]

    assert "cannot read documents" in english
    assert "haiwezi kusoma" in swahili


@pytest.fixture
def broken_reader(monkeypatch):
    """A provider that fails for a reason nobody has identified.

    The fourth way `OcrState.FAILED` happens, and the only one that is
    actually about *this* reading rather than about the server.
    """
    from wallet import ocr

    class Broken:
        name = "local"
        sends_file_offsite = False

        def read(self, handle, *, content_type, language):
            raise RuntimeError("the binary segfaulted")

    monkeypatch.setitem(ocr.PROVIDERS, "local", Broken)
    return ocr


def test_a_failed_reading_says_which_of_the_four_things_went_wrong(
    wallet, no_reader
):
    """Risk **R70**, and this test used to assert the opposite.

    It was called *reading a failed file says it can be asked again* and
    it ran with **no OCR provider installed** — so it asserted that a
    server with no Tesseract tells the owner their scan could not be
    read and invites them to try again, which is wrong twice over: it is
    not about the scan, and asking again will not help until somebody
    installs a package.

    `OcrState.FAILED` has four causes. The job records which, and since
    Stage 22 this endpoint reports it rather than substituting a verdict
    on the file.
    """
    document_id, file_id = with_file(wallet)
    wallet.post(ocr_url(document_id, file_id))

    asked = wallet.get(ocr_url(document_id, file_id))

    assert asked.status_code == 409
    assert asked.json()["code"] == "wallet.ocr.unavailable"
    assert "cannot read documents" in asked.json()["detail"]
    # And specifically **not** the sentence that blames the scan.
    assert "scan" not in asked.json()["detail"]


def test_and_an_unexplained_failure_is_the_one_that_says_ask_again(
    wallet, broken_reader
):
    """The fallback, which is now the only thing it is for.

    The sentence no longer says the document could not be read — nothing
    established that — and it keeps inviting another attempt, because an
    unknown cause is the one `JobInterrupted` retries (Stage 18).
    """
    document_id, file_id = with_file(wallet)
    wallet.post(ocr_url(document_id, file_id))

    asked = wallet.get(ocr_url(document_id, file_id))

    assert asked.status_code == 409
    assert asked.json()["code"] == "wallet.ocr.unreadable"
    assert "ask again" in asked.json()["detail"]


def test_a_reading_that_cannot_be_kept_says_that_instead(
    wallet, settings_override, monkeypatch
):
    """The third cause: a server with no field key.

    D112 forbids keeping the text in the clear, so the job fails — and
    *"this server cannot keep document text safely"* is something an
    operator can act on, where *"your scan could not be read"* is not.
    """
    from wallet import ocr

    class Reads:
        name = "local"
        sends_file_offsite = False

        def read(self, handle, *, content_type, language):
            return ocr.Reading(
                text="MAJINA: AMINA",
                language="en",
                confidence=0.9,
            )

    monkeypatch.setitem(ocr.PROVIDERS, "local", Reads)

    document_id, file_id = with_file(
        wallet, body=a_text_pdf(), content_type="application/pdf"
    )

    with settings_override(LIFEPILOT_FIELD_KEYS=""):
        wallet.post(ocr_url(document_id, file_id))
        asked = wallet.get(ocr_url(document_id, file_id))

    assert asked.status_code == 409
    assert asked.json()["code"] == "wallet.ocr.unstorable"


def test_a_failed_reading_can_be_asked_for_again_through_the_endpoint(
    wallet, no_reader, monkeypatch
):
    """And it works the second time, once the server can read.

    Which is the difference between `failed` and `unsupported`: one is the
    server's problem, and installing the missing piece fixes it.

    Driven through the endpoint rather than through `queue`, because the
    first version of this test went through the queue and hid a real gap:
    `enqueue` is idempotent, so the endpoint handed back the existing job
    and **nothing re-ran it**. A user tapping "try again" would have seen
    nothing happen. The endpoint now submits it.
    """
    document_id, file_id = with_file(
        wallet, body=a_text_pdf(), content_type="application/pdf"
    )
    wallet.post(ocr_url(document_id, file_id))

    files = wallet.get(f"{DOCUMENTS}{document_id}/files/").json()["results"]
    assert files[0]["ocr_state"] == "failed"

    # Somebody installs the missing piece.
    from wallet import ocr

    monkeypatch.setitem(ocr.PROVIDERS, "local", ocr.LocalExtractor)

    asked_again = wallet.post(ocr_url(document_id, file_id))
    assert asked_again.status_code == 202

    text = wallet.get(ocr_url(document_id, file_id))
    assert text.status_code == 200
    assert "19920411" in text.json()["text"]


def test_an_unknown_provider_fails_loudly(ledger_path, settings_override):
    """Rather than falling back. A server reading documents with something
    other than what it was told to use is worse than one that says it
    cannot."""
    from wallet import ocr

    with settings_override(LIFEPILOT_OCR_PROVIDER="some-cloud"):
        with pytest.raises(ocr.OcrUnavailable):
            ocr.provider()


def test_a_cloud_reader_is_absent_rather_than_stubbed(ledger_path):
    """The same decision as `s3` in the storage map and `celery` in the
    runner map: a name this server accepted and then could not honour would
    fail on somebody's first scan."""
    from wallet import ocr

    assert list(ocr.PROVIDERS) == ["local"]
    assert ocr.LocalExtractor.sends_file_offsite is False


# --- a hostile file is refused before anything opens it -------------------


def test_a_pdf_with_too_many_pages_is_refused_before_it_is_read(
    wallet, monkeypatch
):
    """A render bomb is a small file that is expensive to *open*. The cap is
    checked from the page tree, before a page is rendered — which is the
    only point at which refusing is cheap.
    """
    from jobs.models import Kind, ProcessingJob
    from lifepilot_api import storage

    monkeypatch.setattr(storage, "MAX_PDF_PAGES", 0)

    document_id, file_id = with_file(
        wallet, body=a_text_pdf(), content_type="application/pdf"
    )
    wallet.post(ocr_url(document_id, file_id))

    files = wallet.get(f"{DOCUMENTS}{document_id}/files/").json()["results"]
    assert files[0]["ocr_state"] == "failed"
    # And the file is kept: it is somebody's document.
    assert files[0]["is_stored"] is True

    job = ProcessingJob.across_accounts.get(kind=Kind.OCR)
    assert job.failure_code == "storage.file.pages.too_many"


def test_the_refusal_names_the_limit_in_both_languages(wallet, monkeypatch):
    from lifepilot_api import storage

    monkeypatch.setattr(storage, "MAX_PDF_PAGES", 0)
    document_id, file_id = with_file(
        wallet, body=a_text_pdf(), content_type="application/pdf"
    )
    job_id = wallet.post(ocr_url(document_id, file_id)).json()["job"]["id"]

    english = wallet.get(f"/api/v1/jobs/{job_id}/").json()["failure"]
    swahili = wallet.get(
        f"/api/v1/jobs/{job_id}/", HTTP_ACCEPT_LANGUAGE="sw"
    ).json()["failure"]

    assert "pages" in english
    assert "kurasa" in swahili


def test_measuring_a_file_fills_the_columns_that_have_been_null_since_stage_2(
    wallet,
):
    document_id, file_id = with_file(
        wallet, body=a_text_pdf(), content_type="application/pdf"
    )

    wallet.post(ocr_url(document_id, file_id))

    files = wallet.get(f"{DOCUMENTS}{document_id}/files/").json()["results"]
    assert files[0]["page_count"] == 1


# --- several files, one document ------------------------------------------


def test_a_document_reports_text_if_any_of_its_files_has_some(wallet):
    """`done` above `failed` in the precedence, which is the load-bearing
    part: if one file was read, there **is** text, and a document saying
    "could not read" while holding text would be wrong in the direction
    that matters."""
    from rest_framework.test import APIClient

    document_id, first = with_file(
        wallet, body=a_text_pdf(), content_type="application/pdf"
    )
    wallet.post(ocr_url(document_id, first))

    # A second file that cannot be read.
    ticket = wallet.post(
        f"{DOCUMENTS}{document_id}/files/",
        {"content_type": "application/pdf", "byte_size": len(a_text_pdf(""))},
        format="json",
    ).json()
    APIClient().put(
        ticket["upload_url"], data=a_text_pdf(""), content_type="application/pdf"
    )
    wallet.post(f"{DOCUMENTS}{document_id}/files/{ticket['id']}/confirm/")
    wallet.post(ocr_url(document_id, ticket["id"]))

    assert wallet.get(f"{DOCUMENTS}{document_id}/").json()["ocr_state"] == "done"


@pytest.mark.parametrize(
    "states, expected",
    [
        ([], "none"),
        (["none"], "none"),
        (["done"], "done"),
        (["failed"], "failed"),
        (["unsupported"], "unsupported"),
        # Anything in flight wins, so a client can show a spinner.
        (["done", "queued"], "queued"),
        (["done", "running"], "running"),
        # Text beats no text.
        (["done", "failed"], "done"),
        (["done", "unsupported"], "done"),
        # Something to act on beats something that cannot be acted on.
        (["failed", "unsupported"], "failed"),
        (["unsupported", "none"], "unsupported"),
    ],
)
def test_the_precedence_is_an_argument_rather_than_an_aggregate(states, expected):
    from wallet.ocr import state_of_document

    assert state_of_document(states) == expected


# --- what is logged -------------------------------------------------------


def test_nothing_logs_the_text(wallet, caplog):
    """Somebody reading the server log must not learn what is on somebody's
    identity card."""
    import logging

    secret = "19920411 Amina Hassan"
    document_id, file_id = with_file(
        wallet, body=a_text_pdf(words=secret), content_type="application/pdf"
    )

    with caplog.at_level(logging.DEBUG):
        wallet.post(ocr_url(document_id, file_id))

    logged = "\n".join(record.getMessage() for record in caplog.records)
    assert "19920411" not in logged
    assert "Amina Hassan" not in logged
    # The useful part is there: a provider and a character count.
    assert "local" in logged


# --- the text is encrypted too (R34, decision D112) -----------------------


def test_the_text_is_not_in_the_database_in_the_clear(wallet):
    """The correction R34 asked for.

    `document_number` was encrypted and the OCR text of the same card —
    which contains that same number — was not, which made the careful
    column decoration.
    """
    from wallet.models import OcrResult

    secret = "19920411 Amina Hassan"
    document_id, file_id = with_file(
        wallet, body=a_text_pdf(words=secret), content_type="application/pdf"
    )
    wallet.post(ocr_url(document_id, file_id))

    row = OcrResult.objects.get()
    assert b"19920411" not in bytes(row.text_cipher)
    assert b"Amina" not in bytes(row.text_cipher)
    # And nothing else on the row carries it either.
    assert secret not in str(row.__dict__)


def test_how_much_text_there_is_can_be_known_without_a_key(wallet):
    """`character_count` is in the clear for the reason `last4` is: asking
    *is there text, and how much* should not need a key, and a length
    identifies nobody."""
    from wallet.models import OcrResult

    document_id, file_id = with_file(
        wallet, body=a_text_pdf(), content_type="application/pdf"
    )
    wallet.post(ocr_url(document_id, file_id))

    row = OcrResult.objects.get()
    assert row.character_count > 0
    assert row.has_text is True


def test_with_no_key_a_reading_is_not_kept_in_the_clear(
    api, ledger_path, tmp_path, settings_override
):
    """The same answer the document-number path gives, for the same reason:
    a server that cannot keep it safely does not keep it."""
    from jobs.models import Kind, ProcessingJob
    from wallet.models import OcrResult

    with settings_override(
        LIFEPILOT_STORAGE_PROVIDER="local",
        LIFEPILOT_STORAGE_ROOT=str(tmp_path / "files"),
        LIFEPILOT_FIELD_KEYS="",
    ):
        document_id, file_id = with_file(
            api, body=a_text_pdf(), content_type="application/pdf"
        )
        asked = api.post(ocr_url(document_id, file_id))

        assert asked.status_code == 202
        assert OcrResult.objects.count() == 0

        job = ProcessingJob.across_accounts.get(kind=Kind.OCR)
        assert job.failure_code == "wallet.ocr.unstorable"

        files = api.get(f"{DOCUMENTS}{document_id}/files/").json()["results"]
        assert files[0]["ocr_state"] == "failed"
        # The scan itself is untouched.
        assert files[0]["is_stored"] is True


def test_a_reading_whose_key_is_gone_says_so_rather_than_saying_there_is_none(
    wallet, settings_override
):
    """503, not 404. A reader told "there is no text" would stop asking; one
    told the server cannot read it knows somebody can fix that."""
    document_id, file_id = with_file(
        wallet, body=a_text_pdf(), content_type="application/pdf"
    )
    wallet.post(ocr_url(document_id, file_id))

    from lifepilot_api import fieldcrypt

    with settings_override(LIFEPILOT_FIELD_KEYS=f"k9:{fieldcrypt.generate_key()}"):
        asked = wallet.get(ocr_url(document_id, file_id))

    assert asked.status_code == 503
    assert "cannot be read" in asked.json()["detail"]


def test_the_text_survives_a_key_rotation(wallet, settings_override):
    """Which is what the key id is for: write with the new key, read
    everything written with either."""
    from lifepilot_api import fieldcrypt

    document_id, file_id = with_file(
        wallet, body=a_text_pdf(), content_type="application/pdf"
    )
    wallet.post(ocr_url(document_id, file_id))

    from django.conf import settings as django_settings

    older = django_settings.LIFEPILOT_FIELD_KEYS
    rotated = f"k2:{fieldcrypt.generate_key()},{older}"

    with settings_override(LIFEPILOT_FIELD_KEYS=rotated):
        text = wallet.get(ocr_url(document_id, file_id))

    assert text.status_code == 200
    assert "19920411" in text.json()["text"]
