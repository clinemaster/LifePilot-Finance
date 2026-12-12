"""The copy of everything, and what it looks like at rest.

Phase 2 Stage 17, closing risk **R62**. The account export was the one
object in this product that undid the product's own encryption: a document
number is sealed in its column (Stage 2), a transcript segment is sealed in
its column (Stage 15), and the export wrote **both of them, decrypted,
into one readable JSON file** and left it in the store for up to a day.

`tests/test_data_rights.py` is about what the document *says* — every table
an account owns, in both languages, with its audit trail. This file is
about what the bytes *are*, which is the same division
`tests/test_meeting_privacy.py` made for a transcript: one suite reads the
feature, one reads the storage.

Three of these are gates rather than cases, in the sense that they fail for
a mistake nobody has made yet:

- **`test_no_artefact_type_means_plaintext`** reads `ARTEFACT_BYTES` and
  fails if a type is ever added that is not sealed. That list held
  `application/json` for four stages and that is exactly how the risk came
  to exist, so the fix is structural: there is no artefact type that means
  readable, and this is what keeps it so.
- **`test_a_server_with_no_keys_writes_nothing`** holds the rule that
  matters more than the encryption — *a server that cannot protect it does
  not keep it*. A fallback that wrote plaintext "just this once" would
  reopen R62 in full while every other test here still passed.
- **`test_a_token_for_something_else_is_not_opened`** fences the one new
  power in the product: an unauthenticated endpoint that decrypts. It may
  only ever open an export.
"""

from __future__ import annotations

import hashlib
import json

import pytest

from conftest import downloaded

EXPORT = "/api/v1/account/export/"
DOCUMENTS = "/api/v1/documents/"
JPEG = b"\xff\xd8\xff\xe0" + b"0" * 64 + b"\xff\xd9"

#: What these assertions look for in the stored bytes.
#:
#: A **note body**, and not a document number, which is the one thing the
#: writing around this risk had wrong: the export calls
#: `document_payload` without `reveal`, so a number arrives *masked* and
#: the full value is in the file only by way of a scan's OCR text (which
#: is why D112 encrypts that column too). A note body is in the clear by
#: design (D128, so search can work) and is therefore in the export
#: verbatim, which makes it the right thing to grep for.
SECRET = "the bridge budget was agreed with Amina"

#: A document, because an export of an account with no documents proves
#: less. Its number is masked in the file either way — see above.
NIDA = "19900101-12345-00001-23"


@pytest.fixture
def account(api, tmp_path, settings_override):
    """A signed-in account, a store, keys, and one document to find."""
    from lifepilot_api import fieldcrypt

    with settings_override(
        LIFEPILOT_STORAGE_PROVIDER="local",
        LIFEPILOT_STORAGE_ROOT=str(tmp_path / "files"),
        LIFEPILOT_FIELD_KEYS=f"k1:{fieldcrypt.generate_key()}",
    ):
        made = api.post(
            DOCUMENTS,
            {
                "kind": "nida",
                "title": "NIDA",
                "document_number": NIDA,
            },
            format="json",
        )
        assert made.status_code == 201, made.json()

        note = api.post(
            "/api/v1/notes/",
            {"title": "Bridge meeting", "body": SECRET},
            format="json",
        )
        assert note.status_code == 201, note.json()

        yield api


def artefact(api):
    """Ask for a copy, run the job, and return `(row, raw bytes)`."""
    from accounts.models import AccountExport
    from lifepilot_api import storage

    asked = api.post(EXPORT)
    assert asked.status_code == 202, asked.json()

    row = AccountExport.across_accounts.order_by("-created_at").first()
    assert row is not None, "the job produced no artefact"

    with storage.provider().open(row.storage_key, owner_id=row.owner_id) as handle:
        return row, handle.read()


# --- what is in the store -------------------------------------------------


def test_the_object_in_the_store_is_not_readable(account):
    """R62, as the one assertion that says it.

    Not *"it is encrypted"* — *"the number is not in it"*. A test that
    only looked for a magic number would pass over a file that carried
    the header and the plaintext behind it.
    """
    from lifepilot_api import sealed

    row, raw = artefact(account)

    assert SECRET.encode("utf-8") not in raw
    assert b"lifepilot_export" not in raw

    with pytest.raises(Exception):
        json.loads(raw.decode("utf-8", "replace"))

    # The other half, and the half that makes the assertions above mean
    # something: these are the same bytes, and the sentence is in them.
    # Without this, every assertion here would also pass on an empty file.
    assert SECRET.encode("utf-8") in sealed.opened(raw, row.key_id)


def test_it_says_what_it_is_in_its_first_bytes(account):
    """A sealed object announces itself, like every other stored type.

    So the question *is this file encrypted?* is answerable from the bytes
    by a reader with no row and no key — which is what makes an unsealed
    artefact something somebody can **notice**, rather than only test for.
    """
    from lifepilot_api import sealed, storage

    _, raw = artefact(account)

    # The framed magic since Stage 49, and `is_sealed` is what every
    # other caller asks: both formats answer it, and the reason the
    # question is worth being able to ask from the bytes alone is that an
    # artefact in the clear is then something somebody can **notice**.
    assert raw.startswith(storage.SEALED_FRAMED_MAGIC)
    assert sealed.is_sealed(raw)
    assert sealed.is_framed(raw)


def test_the_row_keeps_the_key_and_the_plaintexts_figures(account):
    """The row describes what the owner receives, not what the store holds."""
    row, raw = artefact(account)

    assert row.key_id == "k1"
    # Sealing adds base64, so the object is bigger than the document. Were
    # these ever equal, the row would be describing the envelope.
    assert len(raw) > row.byte_size > 0
    assert len(row.checksum_sha256) == 64


def test_no_artefact_type_means_plaintext():
    """The structural half of the fix (gate).

    `ARTEFACT_BYTES` is the only list this service may write to the store
    through, and every entry on it is sealed. Adding a readable artefact
    type is how R62 happened; this fails the moment somebody does it
    again.
    """
    from lifepilot_api import sealed, storage

    assert set(storage.ARTEFACT_BYTES) == {sealed.CONTENT_TYPE}, (
        "an artefact type that is not sealed means a readable copy of "
        "somebody's records at rest — see docs/RELEASE_1_PHASE_2_STAGE_17.md"
    )

    # And the type the export used to be written as is refused, so the old
    # path is not merely unused but unavailable.
    with pytest.raises(storage.StorageRefused):
        storage.declared_type("application/json", allowed=storage.limits())


def test_the_store_refuses_an_unsealed_artefact(tmp_path, settings_override):
    """The check is on the bytes, not on the caller.

    `check_contents` used to accept anything whose first non-space byte
    was `{`, which is every readable document this service could write.
    The evidence now is the envelope's own magic number.
    """
    import io

    from lifepilot_api import sealed, storage

    with settings_override(
        LIFEPILOT_STORAGE_PROVIDER="local",
        LIFEPILOT_STORAGE_ROOT=str(tmp_path / "files"),
    ):
        store = storage.provider()
        key = storage.new_key(1)

        with pytest.raises(storage.StorageRefused) as refused:
            store.put(
                key,
                io.BytesIO(b'{"everything": "about you"}'),
                owner_id=1,
                content_type=sealed.CONTENT_TYPE,
            )

        assert refused.value.code == "storage.file.content.mismatch"
        # And the attempt left nothing behind.
        assert not store.exists(key, owner_id=1)


# --- a server that cannot protect it --------------------------------------


def test_a_server_with_no_keys_writes_nothing(api, tmp_path, settings_override):
    """Stage 15's rule, applied to the file that holds every transcript.

    The job fails with a code the edge can word, and — the half worth
    testing — **nothing reaches the store**. A plaintext fallback here
    would reopen R62 completely while every other assertion in this file
    still passed.
    """
    from accounts.models import AccountExport
    from jobs.models import Kind, ProcessingJob, State

    with settings_override(
        LIFEPILOT_STORAGE_PROVIDER="local",
        LIFEPILOT_STORAGE_ROOT=str(tmp_path / "files"),
        LIFEPILOT_FIELD_KEYS="",
    ):
        asked = api.post(EXPORT)
        assert asked.status_code == 202, asked.json()

        job = (
            ProcessingJob.across_accounts.filter(kind=Kind.EXPORT)
            .order_by("-requested_at")
            .first()
        )
        # The code is the assertion. The *state* is whatever the queue's
        # generic policy says — back to `queued` while attempts remain,
        # `failed` once they are gone — and that policy is not this
        # stage's to change: it is the same one OCR gets on a server with
        # no Tesseract.
        assert job.state in (State.FAILED, State.QUEUED)
        assert job.failure_code == "account.export.unprotected"

        assert not AccountExport.across_accounts.exists()

        written = [
            path for path in (tmp_path / "files").rglob("*") if path.is_file()
        ]
        assert written == []


def test_the_client_is_told_it_failed_rather_than_that_it_is_working(
    api, tmp_path, settings_override
):
    """Risk **R69**, where somebody actually meets it (Stage 18).

    The refusal above is only useful if it reaches the person waiting. It
    did not: a coded failure with attempts left went back to `queued`, and
    `GET /account/export/` reads `queued` as *your copy is still being
    prepared*. The app then disabled its "ask again" button, because it
    believed work was in progress — so the one control that would have
    resolved it was unreachable, and the spinner was permanent.
    """
    from jobs.models import Kind, ProcessingJob, State

    with settings_override(
        LIFEPILOT_STORAGE_PROVIDER="local",
        LIFEPILOT_STORAGE_ROOT=str(tmp_path / "files"),
        LIFEPILOT_FIELD_KEYS="",
    ):
        api.post(EXPORT)

        job = (
            ProcessingJob.across_accounts.filter(kind=Kind.EXPORT)
            .order_by("-requested_at")
            .first()
        )
        assert job.state == State.FAILED
        # Attempts to spare, and finished anyway: the job learnt that this
        # server cannot do the work.
        assert job.attempts < job.max_attempts

        asked = api.get(EXPORT)

        assert asked.status_code == 409
        assert asked.json()["code"] == "account.export.unprotected"
        # And not the other 409 this endpoint can give, which is the one
        # that means *wait*.
        assert "Retry-After" not in asked


def test_asking_again_works_once_the_server_is_fixed(
    api, tmp_path, settings_override
):
    """The half that keeps a fixable failure fixable.

    `may_be_retried` is true for a failed job, so the whole point of
    ending it early is that **the person decides** when to try again —
    after configuring the key, in this case, which is the only thing that
    could have changed.
    """
    from lifepilot_api import fieldcrypt

    store = dict(
        LIFEPILOT_STORAGE_PROVIDER="local",
        LIFEPILOT_STORAGE_ROOT=str(tmp_path / "files"),
    )

    with settings_override(**store, LIFEPILOT_FIELD_KEYS=""):
        api.post(EXPORT)
        assert api.get(EXPORT).status_code == 409

    with settings_override(
        **store, LIFEPILOT_FIELD_KEYS=f"k1:{fieldcrypt.generate_key()}"
    ):
        again = api.post(EXPORT)
        assert again.status_code in (200, 202), again.json()

        ready = api.get(EXPORT)
        assert ready.status_code == 200, ready.json()
        assert ready.json()["byte_size"] > 0


def test_the_refusal_is_worded_in_both_languages():
    """Both new codes, both languages — the catalogue's own rule."""
    from lifepilot.refusals import CATALOGUE

    for code in ("account.export.unprotected", "account.export.unreadable"):
        said = CATALOGUE[code]
        assert said["en"].strip()
        assert said["sw"].strip()
        assert said["en"] != said["sw"]


# --- getting it back ------------------------------------------------------


def test_the_link_hands_over_the_document_itself(account):
    """Opened on the way out: plaintext in flight and nowhere else."""
    from rest_framework.test import APIClient

    row, _ = artefact(account)

    url = account.get(EXPORT).json()["url"]
    served = APIClient().get(url)

    assert served.status_code == 200
    assert served["Content-Type"] == "application/json"

    body = downloaded(served)
    document = json.loads(body.decode("utf-8"))
    assert document["lifepilot_export"]
    # Readable **here**, by the person it belongs to, which is the whole
    # point of an export and the reason it could not simply be left
    # sealed.
    assert SECRET in body.decode("utf-8")

    # What the row promised is what arrived.
    assert len(body) == row.byte_size
    assert hashlib.sha256(body).hexdigest() == row.checksum_sha256
    # And the figure is declared, so a client can tell a whole download
    # from a truncated one (Stage 49).
    assert served["Content-Length"] == str(row.byte_size)


def test_the_name_it_saves_under_says_what_it_is(account):
    from rest_framework.test import APIClient

    artefact(account)
    url = account.get(EXPORT).json()["url"]
    served = APIClient().get(url)

    disposition = served["Content-Disposition"]
    assert disposition.startswith("attachment;")
    assert "lifepilot-export-" in disposition
    assert disposition.endswith('.json"')
    # Nothing from inside the file and nothing a user chose: a filename is
    # content, and this one is built from a date.
    assert SECRET not in disposition
    assert NIDA not in disposition


def test_a_token_for_something_else_is_not_opened(account):
    """The one new power in the product, fenced (gate).

    `AccountExportDownload` takes no credential **and** decrypts. Those
    two are defensible together only because it refuses to open anything
    that is not an export, so a perfectly valid signature over a
    document's scan is a 404 here.
    """
    from rest_framework.test import APIClient

    from lifepilot_api import storage

    artefact(account)

    from wallet.models import Document

    document = Document.across_accounts.first()
    ticket = account.post(
        f"{DOCUMENTS}{document.pk}/files/",
        {"content_type": "image/jpeg", "byte_size": len(JPEG)},
        format="json",
    )
    assert ticket.status_code == 201, ticket.json()
    issued = ticket.json()
    sent = APIClient().put(
        issued["upload_url"], data=JPEG, content_type="image/jpeg"
    )
    assert sent.status_code == 201, sent.content

    # The ticket says which key it issued, which is the same key the row
    # ends up holding — and signing it is something only this service can
    # do, so the token below is as good as one it handed out itself.
    token = storage.sign_key(issued["key"])

    refused = APIClient().get(f"/api/v1/account/export/{token}/")

    assert refused.status_code == 404
    assert refused.json()["code"] == "account.export.none"


def test_the_generic_file_endpoint_does_not_serve_the_export(account):
    """The other half of the fence (Phase 2 Stage 42, risk **R85**).

    The test above holds that `account/export/{token}/` opens nothing
    but an export. This holds the direction nobody had checked:
    `files/{token}/` served **anything** a valid signature named, and an
    export's token is a valid signature over a key in the same store.

    Measured before the fix: 200, and 6316 bytes of sealed artefact —
    against 4666 bytes of plaintext from the export's own endpoint, the
    difference being the envelope.

    Two things made that worth closing, and the second is the one that
    matters:

    - the export has an endpoint of its own because that endpoint is
      what **opens** the envelope; served from here it is bytes nobody
      can read, which is a strange thing for a service to hand over;
    - and `export_downloaded` is written by that endpoint and by nothing
      else, so a fetch through `files/` was a copy of somebody's data
      leaving **unrecorded**. `test_the_trail_is_not_bypassed` below is
      that half.

    Not a plaintext leak: the object is sealed and `fieldcrypt` keys do
    not travel with it. An audit hole and a partition that was only half
    drawn.
    """
    from rest_framework.test import APIClient

    from lifepilot_api import storage

    row, _ = artefact(account)
    token = storage.sign_key(row.storage_key)

    refused = APIClient().get(f"/api/v1/files/{token}/")

    assert refused.status_code == 404
    assert refused.json()["code"] == "storage.file.missing"


def test_and_still_serves_a_real_scan(account):
    """The property the fence must not break.

    `files/{token}/` is how a document's scan and a meeting's audio are
    fetched, and how a **share** hands a stranger a page of images. A
    fence that refused those would have taken the wallet down with the
    export.
    """
    from rest_framework.test import APIClient

    from wallet.models import Document

    artefact(account)
    document = Document.across_accounts.first()

    ticket = account.post(
        f"{DOCUMENTS}{document.pk}/files/",
        {"content_type": "image/jpeg", "byte_size": len(JPEG)},
        format="json",
    )
    issued = ticket.json()
    assert (
        APIClient()
        .put(issued["upload_url"], data=JPEG, content_type="image/jpeg")
        .status_code
        == 201
    )
    assert (
        account.post(
            f"{DOCUMENTS}{document.pk}/files/{issued['id']}/confirm/"
        ).status_code
        == 200
    )

    link = account.get(f"{DOCUMENTS}{document.pk}/files/{issued['id']}/download/")
    assert link.status_code == 200, link.json()

    token = link.json()["url"].split("/api/v1/files/", 1)[1].rstrip("/")
    served = APIClient().get(f"/api/v1/files/{token}/")

    assert served.status_code == 200
    assert b"".join(served.streaming_content) == JPEG


def test_the_trail_is_not_bypassed(account):
    """Why the partition is worth drawing at all.

    `export_downloaded` means *a copy of everything you hold left this
    server*, and it is written in one place. Before the fence there were
    two ways out and only one of them wrote it down.
    """
    from rest_framework.test import APIClient

    from audit.models import AuditEntry, Event
    from lifepilot_api import storage

    row, _ = artefact(account)
    token = storage.sign_key(row.storage_key)

    before = AuditEntry.objects.filter(event=Event.EXPORT_DOWNLOADED).count()
    through_files = APIClient().get(f"/api/v1/files/{token}/")
    after = AuditEntry.objects.filter(event=Event.EXPORT_DOWNLOADED).count()

    # **Both halves, and the first is what makes the second mean
    # anything.** Written with only the second, this test passed with
    # the fence removed — an unrecorded fetch that *succeeds* also
    # records nothing. That is Stage 37's vacuous gate in miniature, and
    # it was caught here by breaking the fence rather than by reading.
    assert through_files.status_code == 404, "the bytes did not leave"
    assert after == before, "and nothing was written down about it"

    # And the way that **is** meant to work still records one.
    where = account.get(EXPORT)
    assert account.get(where.json()["url"]).status_code == 200
    assert (
        AuditEntry.objects.filter(event=Event.EXPORT_DOWNLOADED).count()
        == before + 1
    )


def test_a_tampered_link_is_a_404(account):
    from rest_framework.test import APIClient

    artefact(account)
    url = account.get(EXPORT).json()["url"]

    # One character of the signature changed.
    broken = url[:-3] + ("a" if url[-3] != "a" else "b") + url[-2:]

    assert APIClient().get(broken).status_code == 404


def test_an_object_no_key_opens_is_a_refusal_not_a_crash(account):
    """A rotated-away key, which is the one honest failure left.

    The sentence tells them to ask for a new copy, and a new copy is
    sealed with a key the server has. Anything else — a 500, or an answer
    that handed over the envelope — would be worse than both.
    """
    from rest_framework.test import APIClient

    from lifepilot_api import storage

    row, _ = artefact(account)
    url = account.get(EXPORT).json()["url"]

    # Written as an envelope no configured key opens, because that is what
    # a retired key looks like from this view: the magic number is there,
    # the row is there, and the bytes behind it cannot be read.
    store = storage.provider()
    store.delete(row.storage_key, owner_id=row.owner_id)
    store._path(row.storage_key, owner_id=row.owner_id).write_bytes(
        storage.SEALED_MAGIC + b"not a token anybody here holds a key for"
    )

    refused = APIClient().get(url)

    assert refused.status_code == 409
    assert refused.json()["code"] == "account.export.unreadable"


# --- what came before this stage ------------------------------------------


def test_an_unsealed_artefact_still_opens(account):
    """The fallback, and why there is no backfill command.

    An install deploying this has readable artefacts in its store right
    now. `sealed.opened` returns bytes carrying no magic number unchanged,
    so those still download — and they are gone within a day, because an
    export lives a day. Stage 15 needed a command for the same migration;
    this one needs a sentence.
    """
    from rest_framework.test import APIClient

    from accounts.models import AccountExport
    from lifepilot_api import sealed, storage

    row, raw = artefact(account)
    document = sealed.opened(raw, row.key_id)

    # Put the plaintext back where the sealed object was, as a database
    # written before Stage 17 would have it.
    store = storage.provider()
    store.delete(row.storage_key, owner_id=row.owner_id)
    store._path(row.storage_key, owner_id=row.owner_id).write_bytes(document)

    AccountExport.across_accounts.filter(pk=row.pk).update(key_id="")

    url = account.get(EXPORT).json()["url"]
    served = APIClient().get(url)

    assert served.status_code == 200
    assert json.loads(downloaded(served).decode("utf-8"))["lifepilot_export"]
