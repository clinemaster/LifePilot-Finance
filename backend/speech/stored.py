"""The one place an event's text is sealed, and the one place it is opened.

`meetings/encrypted.py`'s arrangement, for the same reason: when there is
exactly one reader and one writer, a screen or a serialiser cannot quietly
start reading the column directly and a key rotation has one thing to walk.

## Why a dictated sentence is encrypted

Phase 2 Stage 15 settled this for a meeting's transcript and the argument
carries. The thing that makes a note's body readable on the server is D128 —
the product searches notes, and a database cannot search what it cannot read.
**Nothing searches a speech event.** So the exception does not apply, and
what is left is somebody's own words sitting in a column.

## A server with no keys refuses rather than storing plaintext

`FieldCryptUnavailable` is raised and not swallowed. The alternative — write
it in the clear and carry on — is the failure mode this product has
deliberately avoided twice (`export`'s `LPSEAL`, the transcript's own
columns), because a plaintext row is indistinguishable from an encrypted one
to everything except the person reading the disk.
"""

from __future__ import annotations

from lifepilot_api import fieldcrypt


def sealed(text: str) -> dict:
    """[text] as the two columns that hold it.

    Returned as a mapping so a caller can splat it into `create` without
    naming the column pair twice -- the names are this module's business.
    """
    # `normalise=False`, which is `meetings/encrypted.py`'s choice and for
    # its reason: what somebody said is **content**, and a security
    # primitive that silently reformatted it would be deciding something
    # about the transcript. `events.reconcile` has already trimmed the ends.
    cipher, key_id, _ = fieldcrypt.encrypt(text or "", normalise=False)
    return {"text_cipher": cipher, "text_key_id": key_id}


def said(event) -> str:
    """What [event] holds, in the clear.

    Empty for an event whose cipher is empty, which is a row that stored
    nothing rather than an error.
    """
    cipher = bytes(event.text_cipher or b"")
    if not cipher:
        return ""
    return fieldcrypt.decrypt(cipher, event.text_key_id or "")


def available() -> bool:
    """Whether this server can store an event's text at all."""
    return fieldcrypt.available()
