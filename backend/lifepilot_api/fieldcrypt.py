"""Encrypting one field, and being able to rotate the key afterwards.

Phase 2 Stage 1 built the storage seam; Stage 2 needs the one thing in the
wallet that is sensitive even when the file it came from is safely stored: a
**document number**. A NIDA number, an NSSF number, a driving licence number
— the string on the card that identifies a person, which is the part of a
scan somebody would most want and the part a database dump would hand over.

Decision D76, from `RELEASE_1_PHASE_1_REVIEW.md` §11.4: encrypted at rest,
masked in every response by default, full value only on an explicit
`?reveal=true`, never in a list payload, and every reveal written to the
audit trail. This module is the first of those.

## Why `last4` is stored separately, in the clear

So that a list of twenty documents can render `••••7781` **without
decrypting anything**. Decryption on a list endpoint would mean twenty
private-key operations per page and, worse, the full number in the server's
memory twenty times for a screen that does not show it. The last four digits
are the part the owner uses to recognise their own card; they are not the
part that identifies them to a stranger.

## Why a key id travels with the ciphertext

Because rotation is the whole reason this is not a one-liner. A key that can
never be replaced is a key that will eventually have to be, in a hurry, over
rows nobody can read. So every ciphertext records **which key encrypted it**,
`LIFEPILOT_FIELD_KEYS` can name several, and re-encrypting a row is a read
and a write rather than a migration with a flag day.

The newest key is the one that encrypts. The others only decrypt. Dropping a
key from the list is what makes the rows it encrypted unreadable, which is a
thing to do deliberately after re-encrypting them and never by accident —
`unreadable_with_current_keys` is how a sweep finds the rows that still need
it.

## Why an unset key refuses rather than falls back

A missing key could be handled three ways: store the number in plain text,
derive a key from `SECRET_KEY`, or refuse. The first is the failure this
module exists to prevent. The second is worse than it looks — rotating
`SECRET_KEY`, which a deployment should be able to do, would silently
destroy every stored number, and nothing would notice until somebody asked
to see one.

So it refuses, names the setting, and the rest of the wallet works without
it: a document with no number is an ordinary document. That is the same
choice `api.extraction` and `lifepilot_api.storage` make — fail loudly on
configuration rather than quietly do something else.

## What this is not

Not a substitute for encryption at rest on the disk or the bucket, which is
a property of the deployment and still a launch requirement. This protects
the *column*: a database dump, a backup, or a stray `SELECT` yields
ciphertext and four digits. It does nothing about an attacker who already
has the server's environment, and it is not meant to.
"""

from __future__ import annotations

import base64
import re

from django.conf import settings

from lifepilot import refusals

#: The newest key's id and bytes come first; the rest only decrypt.
#:
#: Declared as `id:key` pairs, comma-separated, so a rotation is a
#: configuration change rather than a deployment with two states:
#:
#:     LIFEPILOT_FIELD_KEYS="k2:<urlsafe-base64>,k1:<urlsafe-base64>"
#:
#: An id is short and opaque on purpose. It is stored beside every row, so
#: it should not be a date or a hostname that tells a reader of the table
#: something about the deployment.
KEY_PATTERN = re.compile(r"^[A-Za-z0-9_-]{1,16}$")


class FieldCryptUnavailable(Exception):
    """There is no key, or the configured keys cannot be read.

    Carries a code, like every other refusal in this project, so the edge
    words it in the reader's language.
    """

    def __init__(self, code: str = "wallet.number.unavailable", /, **params: object) -> None:
        self.code = code
        self.params = params
        self.message = refusals.written(code, refusals.ENGLISH, **params)
        super().__init__(self.message)


def generate_key() -> str:
    """A fresh key, printable. For `docs/BACKEND_SETUP.md`'s instructions."""
    from cryptography.fernet import Fernet

    return Fernet.generate_key().decode("ascii")


def _configured() -> list[tuple[str, bytes]]:
    """The keys, newest first, as `(id, raw)` pairs.

    Parsed on each call rather than cached. These are read on a path that
    already does a database write, the string is a few dozen bytes, and a
    cache would mean a rotation needed a restart to take effect — which is
    the opposite of what rotation support is for.
    """
    raw = (getattr(settings, "LIFEPILOT_FIELD_KEYS", "") or "").strip()
    if not raw:
        raise FieldCryptUnavailable()

    keys: list[tuple[str, bytes]] = []
    for entry in raw.split(","):
        entry = entry.strip()
        if not entry:
            continue
        key_id, _, material = entry.partition(":")
        key_id = key_id.strip()
        material = material.strip()
        if not material or not KEY_PATTERN.match(key_id):
            # A malformed key list is a configuration mistake, and it fails
            # here rather than at the first document somebody tries to save.
            raise FieldCryptUnavailable()
        keys.append((key_id, material.encode("ascii")))

    if not keys:
        raise FieldCryptUnavailable()
    return keys


def available() -> bool:
    """Whether a number can be stored at all. For a payload to disclose."""
    try:
        _configured()
    except FieldCryptUnavailable:
        return False
    return True


def current_key_id() -> str:
    """The id of the key new values are encrypted with."""
    return _configured()[0][0]


def _fernet(material: bytes):
    from cryptography.fernet import Fernet

    try:
        return Fernet(material)
    except Exception:
        raise FieldCryptUnavailable() from None


def encrypt(value: str, *, normalise: bool = True) -> tuple[bytes, str, str]:
    """Encrypt [value]. Returns `(ciphertext, key_id, last4)`.

    The three things a row stores. `last4` is returned here rather than
    computed by the caller so that *what is kept in the clear* is decided in
    one place — a caller that stored six digits because six looked more
    useful would be making a security decision in a serializer.

    ## `normalise`, and why it is not always wanted

    This module was written for a **document number**, where stripping the
    surrounding whitespace is part of reading the value correctly: nobody
    means a different licence by typing a space after it.

    Phase 2 Stage 15 gave it a second kind of caller — a transcript
    segment, a reviewer's summary — where whitespace is **content**. Stage
    10 made a point of keeping a minutes body's layout exactly as it was
    typed (`test_the_bodys_layout_is_kept_exactly`), and a security
    primitive that silently reformatted it would have quietly undone that.

    So: `True` for a value, `False` for a document. The wallet passes
    neither and gets the behaviour it has always had.
    """
    text = str(value).strip() if normalise else str(value)
    if not text:
        return b"", "", ""

    key_id, material = _configured()[0]
    cipher = _fernet(material).encrypt(text.encode("utf-8"))
    return cipher, key_id, last_four(text)


def decrypt(cipher: bytes, key_id: str = "") -> str:
    """The value back, or `FieldCryptUnavailable`.

    [key_id] is a hint, not a requirement: the named key is tried first and
    the rest after it, so a row written before a rotation still reads during
    one. A row no configured key can open raises rather than returning an
    empty string, because "" is what a document with no number looks like
    and the two must not be confused.
    """
    if not cipher:
        return ""

    keys = _configured()
    ordered = sorted(keys, key=lambda pair: pair[0] != key_id)

    for _, material in ordered:
        try:
            return _fernet(material).decrypt(bytes(cipher)).decode("utf-8")
        except FieldCryptUnavailable:
            raise
        except Exception:
            continue

    raise FieldCryptUnavailable("wallet.number.unreadable")


def written_by_current(cipher: bytes) -> bool:
    """Whether the **current** key is the one that wrote these bytes.

    Phase 2 Stage 35, for the rotation sweep, and asked by decrypting
    rather than by comparing ids for the reason
    `unreadable_with_current_keys` gives: a row's `key_id` can name a key
    that is still configured while its bytes were written by another one.
    An id is a hint; the bytes are the fact.
    """
    if not cipher:
        return True

    key_id, material = _configured()[0]
    try:
        _fernet(material).decrypt(bytes(cipher))
    except FieldCryptUnavailable:
        raise
    except Exception:
        return False
    return True


def unreadable_with_current_keys(cipher: bytes, key_id: str = "") -> bool:
    """Whether this row would need re-encrypting before its key is dropped.

    For the rotation sweep. Asked rather than inferred from `key_id` alone,
    because a row's id can name a key that is still configured while its
    bytes were written by one that is not.
    """
    try:
        decrypt(cipher, key_id)
    except FieldCryptUnavailable:
        return True
    return False


def last_four(value: str) -> str:
    """The tail of a number, for a list that must not decrypt anything.

    Digits only, so that a number written `AB-123-4567` and the same number
    written `AB1234567` mask to the same four characters — and so that a
    mask never accidentally shows a letter pair that is part of a series
    prefix rather than the identifying tail.
    """
    digits = [character for character in str(value) if character.isdigit()]
    return "".join(digits[-4:])


def masked(last4: str) -> str:
    """What a list shows: `••••7781`, or nothing at all.

    Built here rather than in a serializer so the mask cannot drift between
    the two endpoints that show it. The bullet is U+2022, which both
    languages read the same way.
    """
    tail = str(last4 or "").strip()
    return f"••••{tail}" if tail else ""
