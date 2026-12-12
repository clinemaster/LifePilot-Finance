"""A copy that does not have to fit in one object.

Phase 2 Stage 49, risk **R91**.

Stage 48 gave the export a ceiling it could enforce and said plainly what
that did not buy: *the copy*. One Fernet token is one blob, so an
artefact sealed as one envelope can never be larger than a worker can
hold three times over, and a large account was refused the thing
strategy section 7 promises everybody. The artefact is framed now —
`LPSEAL2`, the magic then `[length][envelope]` per frame — so rendering,
sealing, storing, serving and opening are each O(one frame).

Four of these are gates rather than cases.

- **`test_every_length_prefix_opens`** is the one worth reading first,
  because the defect it holds was **live and green**. `opened` stripped
  `len(SEALED_MAGIC)` bytes and decrypted the rest; against a framed
  object that leaves the first frame's four-byte length prefix glued to
  the token, and `base64` silently discards bytes outside its alphabet.
  So the reader worked or failed depending on whether a length happened
  to contain a letter, a digit, `-`, `_` or `=`. The one document this
  suite's fixtures build is 2,198 bytes — prefix `00 00 0b cc`, none of
  them base64 — so it opened, and seventeen tests passed over a reader
  that was wrong. This one plays every prefix.

- **`test_the_fragments_are_the_document`** holds the equality the whole
  stage rests on: `json.dumps` is `"".join(JSONEncoder.iterencode(...))`,
  so iterating is byte-identical. If that ever stops being true, every
  copy in every store is subtly not what the one-shot renderer would
  have produced, and nothing else would notice.

- **`test_the_job_never_renders_the_whole_document`** is the one that
  fails if somebody "simplifies" the job back to `export.rendered`. The
  memory property is not visible in an assertion about bytes; this is
  the closest thing to it that can fail.

- **`test_a_refused_copy_leaves_a_row_whose_object_is_there`** holds the
  consequence of the ordering this stage had to reverse. The ceiling is
  now checked *as the document goes into the store*, so a refusal is
  raised from inside the generator `put` is pulling — which means the
  previous artefact cannot be deleted first any more.
"""

from __future__ import annotations

import hashlib
import io
import json

import pytest

from conftest import downloaded

EXPORT = "/api/v1/account/export/"

#: The base64 alphabet, which is what `opened`'s old arithmetic was at
#: the mercy of: `base64.urlsafe_b64decode` **discards** every byte that
#: is not in here, so four length bytes could vanish and leave a valid
#: token behind, or not.
BASE64 = set(
    b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_="
)


@pytest.fixture
def account(api, tmp_path, settings_override):
    from lifepilot_api import fieldcrypt

    with settings_override(
        LIFEPILOT_STORAGE_PROVIDER="local",
        LIFEPILOT_STORAGE_ROOT=str(tmp_path / "files"),
        LIFEPILOT_FIELD_KEYS=f"k1:{fieldcrypt.generate_key()}",
    ):
        yield api


@pytest.fixture
def keys(settings_override):
    """Keys and no store, for the tests that only seal and open."""
    from lifepilot_api import fieldcrypt

    with settings_override(LIFEPILOT_FIELD_KEYS=f"k1:{fieldcrypt.generate_key()}"):
        yield


def ask_for_a_copy(api):
    """Ask, run the job, and return the row."""
    from accounts.models import AccountExport
    from jobs.models import Kind, ProcessingJob

    # One job per account per day, so a second ask on the same day is the
    # same job and does no work.
    ProcessingJob.across_accounts.filter(kind=Kind.EXPORT).delete()

    asked = api.post(EXPORT)
    assert asked.status_code == 202, asked.json()
    return AccountExport.across_accounts.order_by("-created_at").first()


def stored_bytes(row):
    from lifepilot_api import storage

    with storage.provider().open(row.storage_key, owner_id=row.owner_id) as handle:
        return handle.read()


def frame_count(raw: bytes) -> int:
    from lifepilot_api import sealed, storage

    assert raw.startswith(storage.SEALED_FRAMED_MAGIC)
    rest = io.BytesIO(raw[len(storage.SEALED_FRAMED_MAGIC) :])
    return len(list(sealed.frames_of(rest)))


# --- the reader that was wrong for most inputs ----------------------------


def test_every_length_prefix_opens(keys):
    """The gate. A reader that strips a fixed prefix passes sometimes.

    One frame, every plausible document length, and the assertion is
    exact equality rather than *"it opened"* — a reader that drops four
    bytes off the front of the plaintext would also open.
    """
    from lifepilot_api import sealed

    played = 0

    for length in range(1, 400):
        body = "x" * length
        raw = b"".join(sealed.seal_frames([body]))

        assert sealed.opened(raw).decode("utf-8") == body, length

        # And how many of those were the trap: a length prefix carrying a
        # byte `base64` would have **kept**, which is what corrupts the
        # token rather than politely vanishing from in front of it.
        prefix = raw[8:12]
        if any(byte in BASE64 for byte in prefix):
            played += 1

    # The canary, and Stage 37's lesson in one line: without it this test
    # could sweep four hundred lengths that all happen to be the easy
    # case, and prove nothing about the one that was broken.
    assert played > 0, "no length put a base64 byte in the prefix"


def test_and_the_prefix_a_reader_must_not_simply_skip(keys):
    """The specific case `opened` used to get wrong, named.

    Not a sweep: one document whose first frame's length is `00 00 00 78`
    — and `0x78` is `x`, so the old reader handed `base64` four bytes of
    which one survived, and the token came apart.
    """
    from lifepilot_api import sealed

    for length in range(1, 400):
        raw = b"".join(sealed.seal_frames(["y" * length]))
        if raw[11] in BASE64:
            assert sealed.opened(raw).decode("utf-8") == "y" * length
            return

    pytest.fail("no length produced a base64 byte in the low prefix byte")


def test_only_one_module_takes_a_magic_number_off_an_artefact():
    """The duplication is the defect, so the duplication is what is fenced.

    `opened` was wrong and `rotation._reseal` was wrong **in the same
    way**, because it held its own copy of the same two lines: slice off
    `len(SEALED_MAGIC)`, decrypt the rest. One of them being fixed would
    have left the other, and the rotation's version is the one an
    operator runs against a store full of objects.

    So: whatever reads an artefact goes through `sealed`, and nothing
    else may measure a magic number in order to step past it. A
    substring and not a parser, deliberately — a source-reading gate
    written by eye gets written several times too.
    """
    import pathlib

    backend = pathlib.Path(__file__).resolve().parent.parent / "backend"
    allowed = {"sealed.py"}

    found = []
    for source in backend.rglob("*.py"):
        if source.name in allowed:
            continue
        text = source.read_text(encoding="utf-8")
        for spelling in ("len(SEALED_MAGIC)", "len(storage.SEALED"):
            if spelling in text:
                found.append(f"{source.name}: {spelling}")

    assert found == [], (
        "these step past an artefact's magic number themselves instead of "
        f"asking `sealed`: {found}"
    )


# --- the equality the stage rests on --------------------------------------


def test_the_fragments_are_the_document(keys):
    """`iterencode` is what `dumps` concatenates, and that is testable."""
    from lifepilot_api import export

    document = {
        "lifepilot_export": {"version": 1},
        "notes": [
            {"title": "Mkutano wa daraja", "body": "Tumekubaliana — 12,500/="},
            {"title": "a", "body": "b" * 5000},
        ],
        "totals": [{"currency": "TZS", "amount_minor": 1250000}],
        "nothing": None,
    }

    joined = b"".join(
        piece.encode("utf-8") for piece in export.rendered_fragments(document)
    )

    assert joined == export.rendered(document)
    # And it really is in pieces, or the equality is about one string.
    assert len(list(export.rendered_fragments(document))) > 1


def test_a_frame_never_splits_a_character(keys, monkeypatch):
    """Which is why `seal_frames` takes text and not bytes.

    Every fragment here is one multibyte character and the frame is one
    byte, so a boundary is attempted between every pair of them. A writer
    that batched **bytes** would cut a character in half and the frame
    would not decode.
    """
    from lifepilot_api import sealed

    monkeypatch.setattr(sealed, "FRAME_BYTES", 1)

    body = "Tumekubaliana — 12,500/= 🙂 ndiyo"
    raw = b"".join(sealed.seal_frames(list(body)))

    assert frame_count(raw) == len(body), "a frame per character"
    assert sealed.opened(raw).decode("utf-8") == body


def test_a_document_larger_than_one_frame_is_many_frames(keys, monkeypatch):
    from lifepilot_api import sealed

    monkeypatch.setattr(sealed, "FRAME_BYTES", 64)
    fragments = [f"piece {index} " for index in range(200)]
    raw = b"".join(sealed.seal_frames(fragments))

    assert frame_count(raw) > 20
    assert sealed.opened(raw).decode("utf-8") == "".join(fragments)


def test_nothing_is_written_without_a_key(settings_override):
    """Stage 17's rule, in the framed writer.

    The check is before the first frame, so a server with no keys does
    not write a readable object **and does not write a truncated one**.
    """
    from lifepilot_api import sealed

    with settings_override(LIFEPILOT_FIELD_KEYS=""):
        with pytest.raises(sealed.CannotSeal):
            list(sealed.seal_frames(["anything"]))

        assert not sealed.can_seal()


def test_an_object_with_no_frames_is_refused_rather_than_written(keys):
    """An empty document would open to nothing and look like a success."""
    from lifepilot_api import sealed

    with pytest.raises(sealed.CannotSeal):
        list(sealed.seal_frames([]))

    with pytest.raises(sealed.CannotSeal):
        list(sealed.seal_frames(["", ""]))


def test_a_truncated_object_is_refused(keys):
    """Half a frame is not a document.

    `frames_of` checks the length it is handed against something rather
    than trusting it, which is the difference between a refusal and an
    allocation the size of whatever four bytes happen to say.
    """
    from lifepilot_api import sealed

    raw = b"".join(sealed.seal_frames(["the bridge budget"]))

    for cut in (9, 12, len(raw) - 1):
        with pytest.raises(sealed.CannotOpen):
            sealed.opened(raw[:cut])


# --- both formats open ----------------------------------------------------


def test_an_object_in_the_stage_17_format_still_opens(keys):
    """One envelope, written before this stage and sitting in a store."""
    from lifepilot_api import sealed, storage

    body = "the bridge budget was agreed with Amina"
    legacy, key_id = sealed.seal(body)

    assert legacy.startswith(storage.SEALED_MAGIC)
    assert not sealed.is_framed(legacy)
    assert sealed.is_sealed(legacy)
    assert sealed.opened(legacy, key_id).decode("utf-8") == body


def test_and_an_artefact_older_than_stage_17_is_still_handed_over(account):
    """Readable JSON, returned unchanged. The oldest fallback in the module."""
    from lifepilot_api import sealed

    plain = b'{"lifepilot_export": {"version": 1}}'
    assert sealed.opened(plain) == plain
    assert not sealed.is_sealed(plain)


def test_the_legacy_format_downloads_through_the_endpoint(account):
    """Because the object in a store right now is in it.

    The row's figures describe the plaintext, which does not change with
    the format, so an object re-written in the old shape under the same
    row is exactly what a deployment looks like on the day this ships.
    """
    from lifepilot_api import sealed, storage

    row = ask_for_a_copy(account)
    document = sealed.opened(stored_bytes(row), row.key_id)

    legacy, key_id = sealed.seal(document.decode("utf-8"))
    storage.provider().put(
        row.storage_key,
        io.BytesIO(legacy),
        owner_id=row.owner_id,
        content_type=sealed.CONTENT_TYPE,
    )
    row.key_id = key_id
    row.save(update_fields=["key_id"])

    where = account.get(EXPORT)
    served = account.get(where.json()["url"])

    assert served.status_code == 200
    assert downloaded(served) == document


def test_the_rotation_upgrades_an_old_object(account, settings_override):
    """The one walk that rewrites an artefact writes the current format."""
    from lifepilot_api import fieldcrypt, rotation, sealed, storage

    row = ask_for_a_copy(account)
    document = sealed.opened(stored_bytes(row), row.key_id)

    legacy, key_id = sealed.seal(document.decode("utf-8"))
    storage.provider().put(
        row.storage_key,
        io.BytesIO(legacy),
        owner_id=row.owner_id,
        content_type=sealed.CONTENT_TYPE,
    )
    row.key_id = key_id
    row.save(update_fields=["key_id"])

    with settings_override(
        LIFEPILOT_FIELD_KEYS=(
            f"k2:{fieldcrypt.generate_key()},k1:{_material(account)}"
        )
    ):
        rotation.rotate()

        row.refresh_from_db()
        raw = stored_bytes(row)
        assert sealed.is_framed(raw), "it was not upgraded"
        assert sealed.opened(raw, row.key_id) == document


def _material(api) -> str:
    """The key the `account` fixture configured, as written."""
    from django.conf import settings

    return settings.LIFEPILOT_FIELD_KEYS.split(":", 1)[1]


# --- the job, and the ordering it had to reverse --------------------------


def test_the_job_never_renders_the_whole_document(account, monkeypatch):
    """The memory property, held by the only thing that can fail.

    `export.rendered` is the one-shot renderer, kept because every test
    that reads an export compares against it. The job must not be the
    thing that calls it.
    """
    from lifepilot_api import export

    def refuse(document):
        raise AssertionError("the job rendered the whole document")

    monkeypatch.setattr(export, "rendered", refuse)

    row = ask_for_a_copy(account)
    assert row is not None
    assert frame_count(stored_bytes(row)) >= 1


def test_a_refused_copy_leaves_a_row_whose_object_is_there(
    account, monkeypatch
):
    """The ordering, as the property it exists to keep.

    The refusal is now raised from inside the generator `put` is pulling,
    so the previous artefact cannot be removed first. A row naming an
    object that is not there is the failure this ordering prevents, and
    it is worth more than the few seconds in which two copies overlap.
    """
    from lifepilot_api import storage

    first = ask_for_a_copy(account)
    assert first is not None

    monkeypatch.setattr(storage, "ARTEFACT_PLAINTEXT_BYTES", 100)
    refused = ask_for_a_copy(account)

    # The row from before is still the row, and the bytes it names are
    # still in the store.
    assert refused is not None
    assert refused.pk == first.pk
    assert storage.provider().exists(
        refused.storage_key, owner_id=refused.owner_id
    )
    assert stored_bytes(refused)


def test_a_second_copy_replaces_the_first(account):
    """One artefact per account, which the retention window relies on."""
    from accounts.models import AccountExport
    from lifepilot_api import storage

    first = ask_for_a_copy(account)
    was_at = first.storage_key

    second = ask_for_a_copy(account)
    assert second.storage_key != was_at

    assert AccountExport.across_accounts.count() == 1
    assert not storage.provider().exists(was_at, owner_id=second.owner_id)


# --- all the way through, at the real frame size --------------------------


def test_a_document_bigger_than_one_frame_goes_all_the_way_through(account):
    """The stage, in one test, with nothing patched.

    Twenty-five notes at the body limit is about 1.3 MB of document,
    which is more than `FRAME_BYTES` — so this is a genuinely multi-frame
    artefact built by the job, stored by the store, and handed over by
    the endpoint. Before this stage the same document was one envelope;
    the ceiling it could not exceed was a worker's memory, and Stage 48
    had to refuse an account whose records went past it.
    """
    from lifepilot_api import sealed

    body = "Tumekubaliana kuhusu bajeti ya daraja. " * 1200
    assert len(body) < 50_000

    for index in range(25):
        made = account.post(
            "/api/v1/notes/",
            {"title": f"Mkutano {index}", "body": body},
            format="json",
        )
        assert made.status_code == 201, made.json()

    row = ask_for_a_copy(account)
    assert row is not None
    assert row.byte_size > sealed.FRAME_BYTES, "not actually more than one frame"

    raw = stored_bytes(row)
    assert frame_count(raw) > 1

    # R62 on a multi-frame object: the note bodies are in the clear in
    # the database by design (D128) and must not be in the file.
    assert body.encode("utf-8") not in raw

    where = account.get(EXPORT)
    served = account.get(where.json()["url"])
    assert served.status_code == 200

    # And it is handed over a frame at a time. Without this, a later
    # "simplification" back to `HttpResponse(sealed.opened(...))` would
    # pass every other assertion in this file while putting the whole
    # document back into a request worker's memory — the one end of the
    # journey that still had it.
    assert hasattr(served, "streaming_content"), "the view read it whole"

    got = downloaded(served)
    assert len(got) == row.byte_size
    assert hashlib.sha256(got).hexdigest() == row.checksum_sha256
    assert served["Content-Length"] == str(row.byte_size)

    # And it is the document, not merely the right number of bytes.
    assert len(json.loads(got.decode("utf-8"))["notes"]["notes"]) == 25
