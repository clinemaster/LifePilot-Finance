"""The `s3` storage provider, against a fake object store.

Added in the Phase 2 close-out, thirteen stages after the Protocol
described it.

## What a fake proves, and what it cannot

`FakeS3` implements the eight calls `S3Storage` makes, from the shapes
boto3 documents: `upload_fileobj`, `get_object`, `head_object`,
`delete_object`, `delete_objects`, `list_objects_v2`,
`generate_presigned_url`. So these tests hold **this provider's logic** —
that the owner check happens, that the size cap is enforced while the
bytes stream rather than after, that a missing key becomes
`storage.file.missing`, that a prefix delete pages.

What they do not and cannot hold is that **AWS agrees**. No test here has
spoken to an object store. The provider is unverified against a real
bucket, and `docs/RELEASE_1_PHASE_2_CLOSE_OUT.md` says so in the list of
things nobody has watched run — one manual upload-and-fetch against a
real bucket is what closes that, and it needs Q4 answered first.

Said plainly here because a green suite over a fake is exactly the shape
this project has been caught by before: *a green check is a statement
about the input it was given.*
"""

from __future__ import annotations

import datetime as dt
import io

import pytest

JPEG = b"\xff\xd8\xff\xe0" + b"0" * 4096 + b"\xff\xd9"


class FakeS3:
    """An in-memory object store with boto3's method names.

    Deliberately strict about two things, because both are mistakes this
    provider could make and a lenient fake would hide: it raises boto3's
    404 shape for an absent key, and `list_objects_v2` **paginates**, so
    a provider that ignored `NextContinuationToken` would see one page.
    """

    def __init__(self, page: int = 2) -> None:
        self.objects: dict[str, dict] = {}
        self.page = page
        self.presigned: list[tuple[str, int]] = []
        self.deleted_batches: list[int] = []

    # --- what boto3 raises ------------------------------------------

    @staticmethod
    def _absent(key: str) -> Exception:
        error = Exception(f"no such key: {key}")
        error.response = {
            "Error": {"Code": "NoSuchKey"},
            "ResponseMetadata": {"HTTPStatusCode": 404},
        }
        return error

    # --- the calls the provider makes -------------------------------

    def upload_fileobj(self, fileobj, bucket, key, ExtraArgs=None):
        body = b""
        while True:
            chunk = fileobj.read(64 * 1024)
            if not chunk:
                break
            body += chunk
        self.objects[key] = {
            "body": body,
            "type": (ExtraArgs or {}).get("ContentType", ""),
            "when": dt.datetime.now(dt.timezone.utc),
        }

    def get_object(self, Bucket, Key):
        if Key not in self.objects:
            raise self._absent(Key)
        return {"Body": io.BytesIO(self.objects[Key]["body"])}

    def head_object(self, Bucket, Key):
        if Key not in self.objects:
            raise self._absent(Key)
        held = self.objects[Key]
        return {"ContentLength": len(held["body"]), "LastModified": held["when"]}

    def delete_object(self, Bucket, Key):
        self.objects.pop(Key, None)
        return {}

    def delete_objects(self, Bucket, Delete):
        batch = Delete["Objects"]
        self.deleted_batches.append(len(batch))
        for one in batch:
            self.objects.pop(one["Key"], None)
        return {}

    def list_objects_v2(self, Bucket, Prefix="", MaxKeys=1000, ContinuationToken=""):
        keys = sorted(k for k in self.objects if k.startswith(Prefix))
        start = int(ContinuationToken) if ContinuationToken else 0
        window = keys[start : start + min(self.page, MaxKeys)]
        done = start + len(window) >= len(keys)
        answer = {
            "Contents": [
                {
                    "Key": k,
                    "Size": len(self.objects[k]["body"]),
                    "LastModified": self.objects[k]["when"],
                }
                for k in window
            ],
            "IsTruncated": not done,
        }
        if not done:
            answer["NextContinuationToken"] = str(start + len(window))
        return answer

    def generate_presigned_url(self, operation, Params=None, ExpiresIn=0):
        self.presigned.append((operation, ExpiresIn))
        key = (Params or {}).get("Key", "")
        return f"https://bucket.example/{key}?signed=1&expires={ExpiresIn}"


@pytest.fixture
def s3(monkeypatch, settings_override):
    """An `S3Storage` whose client is the fake. Returns `(store, fake)`."""
    from lifepilot_api import storage

    fake = FakeS3()

    with settings_override(
        LIFEPILOT_STORAGE_PROVIDER="s3",
        LIFEPILOT_S3_BUCKET="lifepilot-test",
        LIFEPILOT_S3_REGION="af-south-1",
    ):
        monkeypatch.setattr(
            storage.S3Storage, "client", lambda self: fake, raising=True
        )
        yield storage.provider(), fake


# --- the seam ------------------------------------------------------------


def test_the_factory_builds_it_when_configured(s3):
    from lifepilot_api import storage

    store, _ = s3
    assert isinstance(store, storage.S3Storage)
    assert store.name == "s3"


def test_no_bucket_is_refused_rather_than_guessed(settings_override):
    """A default bucket name is a server storing documents nowhere chosen."""
    from lifepilot_api import storage

    with settings_override(
        LIFEPILOT_STORAGE_PROVIDER="s3", LIFEPILOT_S3_BUCKET=""
    ):
        with pytest.raises(storage.StorageRefused) as refused:
            storage.provider()

    assert refused.value.code == "storage.unconfigured"


def test_a_missing_dependency_says_so_rather_than_pretending(
    monkeypatch, settings_override
):
    """The same shape as OCR with no Tesseract.

    Deliberately not using the `s3` fixture: that one replaces `client`
    with the fake, which is the method under test here.
    """
    import builtins

    from lifepilot_api import storage

    real = builtins.__import__

    def refuse(name, *rest):
        if name == "boto3":
            raise ModuleNotFoundError("No module named 'boto3'")
        return real(name, *rest)

    monkeypatch.setattr(builtins, "__import__", refuse)

    with pytest.raises(storage.StorageRefused) as broke:
        storage.S3Storage(bucket="b").client()

    assert broke.value.code == "storage.unconfigured"


# --- putting and getting -------------------------------------------------


def test_a_file_goes_in_and_comes_back(s3):
    from lifepilot_api import storage

    store, fake = s3
    key = storage.new_key(7)

    stored = store.put(
        key, io.BytesIO(JPEG), owner_id=7, content_type="image/jpeg"
    )

    assert stored.byte_size == len(JPEG)
    assert len(stored.checksum_sha256) == 64
    assert fake.objects[key]["type"] == "image/jpeg"

    with store.open(key, owner_id=7) as handle:
        assert handle.read() == JPEG


def test_the_bytes_are_checked_against_their_declared_type(s3):
    """By content, not by extension — the directive's words.

    The check happens on the **first chunk**, as boto3 pulls it, which is
    the only place a streaming upload can be validated without holding
    the file.
    """
    from lifepilot_api import storage

    store, fake = s3
    key = storage.new_key(7)

    with pytest.raises(storage.StorageRefused) as refused:
        store.put(
            key,
            io.BytesIO(b"this is not a jpeg at all" * 10),
            owner_id=7,
            content_type="image/jpeg",
        )

    assert refused.value.code == "storage.file.content.mismatch"


def test_a_file_over_its_cap_is_refused_while_it_streams(s3, monkeypatch):
    """Not after it lands, which is what a client could otherwise get away
    with: declare one megabyte, send nine, be charged for one."""
    from lifepilot_api import storage

    store, fake = s3
    monkeypatch.setitem(storage.MAX_BYTES, "image/jpeg", 2048)
    key = storage.new_key(7)

    with pytest.raises(storage.StorageRefused) as refused:
        store.put(
            key, io.BytesIO(JPEG), owner_id=7, content_type="image/jpeg"
        )

    assert refused.value.code == "storage.file.too_large"


def test_an_empty_object_is_refused_and_removed(s3):
    from lifepilot_api import storage

    store, fake = s3
    key = storage.new_key(7)

    with pytest.raises(storage.StorageRefused) as refused:
        store.put(key, io.BytesIO(b""), owner_id=7, content_type="image/jpeg")

    assert refused.value.code == "storage.file.empty"
    assert key not in fake.objects, "a key was left naming nothing"


def test_a_key_belonging_to_somebody_else_is_refused(s3):
    """There is no path traversal on an object store, and a key naming
    another account is the same defect for the same reason."""
    from lifepilot_api import storage

    store, _ = s3
    theirs = storage.new_key(9)

    for call in (
        lambda: store.open(theirs, owner_id=7),
        lambda: store.exists(theirs, owner_id=7),
        lambda: store.delete(theirs, owner_id=7),
        lambda: store.url(theirs, owner_id=7),
    ):
        with pytest.raises(storage.StorageRefused):
            call()


def test_a_key_that_is_not_there_is_a_refusal_and_not_a_crash(s3):
    from lifepilot_api import storage

    store, _ = s3
    key = storage.new_key(7)

    with pytest.raises(storage.StorageRefused) as refused:
        store.open(key, owner_id=7)

    assert refused.value.code == "storage.file.missing"
    assert store.exists(key, owner_id=7) is False
    assert store.delete(key, owner_id=7) is False


# --- the reason this provider exists -------------------------------------


def test_a_link_goes_to_the_store_and_not_through_this_server(s3):
    """The rule in the module docstring, and what `local` cannot do.

    `docs/STORAGE.md` names streaming bytes through a worker as the thing
    not to do in production. Here the link is the store's.
    """
    store, fake = s3
    key = "7/abcdef"
    fake.objects[key] = {
        "body": JPEG,
        "type": "image/jpeg",
        "when": dt.datetime.now(dt.timezone.utc),
    }

    link = store.url(key, owner_id=7, ttl=300)

    assert link.startswith("https://bucket.example/")
    assert fake.presigned == [("get_object", 300)]
    assert "/api/v1/" not in link, "the link came back to this server"


def test_an_upload_still_goes_through_this_server(s3):
    """Deliberately, and the docstring says why: `put` is the only place a
    file is checked against its actual content."""
    store, _ = s3

    ticket = store.ticket(
        owner_id=7, content_type="image/jpeg", byte_size=1024
    )

    assert ticket.url.startswith("/api/v1/files/upload/")
    assert ticket.method == "PUT"


# --- listing, which Stage 53 needs ---------------------------------------


def test_holdings_pages_through_everything(s3):
    """A provider that ignored the continuation token would see two keys."""
    from lifepilot_api import storage

    store, fake = s3
    keys = set()
    for _ in range(5):
        key = storage.new_key(7)
        store.put(key, io.BytesIO(JPEG), owner_id=7, content_type="image/jpeg")
        keys.add(key)

    # Another account's object, which must not appear.
    store.put(
        storage.new_key(9), io.BytesIO(JPEG), owner_id=9,
        content_type="image/jpeg",
    )

    held = list(store.holdings(7))
    assert {one.key for one in held} == keys
    assert all(one.byte_size == len(JPEG) for one in held)
    assert all(one.written_at is not None for one in held)


def test_holdings_answers_from_metadata(s3):
    """No object is read to find out how old it is.

    Which is what the Stage 53 sweep wants from a store it may be asked
    to list a thousand objects of.
    """
    from lifepilot_api import storage

    store, fake = s3
    key = storage.new_key(7)
    store.put(key, io.BytesIO(JPEG), owner_id=7, content_type="image/jpeg")

    reads = []
    original = fake.get_object
    fake.get_object = lambda **kw: reads.append(kw) or original(**kw)

    list(store.holdings(7))
    assert reads == [], "an object was read during a listing"


def test_forgetting_an_account_deletes_its_prefix_in_batches(s3):
    """An account with ten thousand scans is requests, not objects."""
    from lifepilot_api import storage

    store, fake = s3
    for _ in range(5):
        store.put(
            storage.new_key(7), io.BytesIO(JPEG), owner_id=7,
            content_type="image/jpeg",
        )
    mine = storage.new_key(9)
    store.put(mine, io.BytesIO(JPEG), owner_id=9, content_type="image/jpeg")

    assert store.forget_everything_for(7) == 5
    assert list(store.holdings(7)) == []
    assert store.exists(mine, owner_id=9), "another account was swept"
    assert fake.deleted_batches, "nothing was batched"


def test_the_provider_implements_the_whole_protocol():
    """A gate: a Protocol method nobody implemented is a runtime surprise.

    Python's `Protocol` is not enforced at runtime for a class that does
    not inherit it, and neither provider does — so this is what notices
    that the next method added to the Protocol has two implementations
    and not one.
    """
    from lifepilot_api import storage

    expected = {
        name
        for name in vars(storage.StorageProvider)
        if not name.startswith("_")
    }
    assert expected, "the Protocol has no methods, which cannot be right"

    for provider in storage.PROVIDERS.values():
        missing = sorted(
            name for name in expected if not callable(getattr(provider, name, None))
        )
        assert missing == [], f"{provider.__name__} is missing {missing}"
