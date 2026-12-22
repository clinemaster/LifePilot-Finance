"""What a meeting said, kept encrypted at rest.

Phase 2 Stage 15, closing risk **R49**. The transcript, the minutes and the
items drawn from them were stored in the clear for six stages, and
`CLAUDE.md` said so plainly the whole time: *"a transcript is stored in the
clear, by the same argument as a note's body — and that is a bigger
exposure than a note."*

It is a bigger exposure for two reasons that are worth separating:

- **A transcript is other people's words.** Every other row in this product
  holds one person's own information. A note is something somebody chose to
  write; a transcript is everything anybody in the room happened to say,
  including the things they would not have written down.
- **The argument that kept a note in the clear does not apply.** D128 keeps
  a note's body readable because the directive asks for search and a
  database cannot search what it cannot read. **Nothing searches a
  transcript** — not here, not on the server, by decision (`docs/MEETINGS.md`
  §8) — so the only thing plaintext was buying was convenience.

## The same envelope the wallet uses

`lifepilot_api.fieldcrypt`, decisions D76 and D112. A cipher column, a
`key_id` beside it so a rotation is a read and a write rather than a flag
day, and the counts left in the clear.

## A server with no key cannot keep a transcript

That is a **failure** rather than a quiet plaintext fallback, and it is the
third time this product has given that answer: a document number without a
key is refused, an OCR reading without a key fails its job, and a
transcription without a key now fails its job too. `LIFEPILOT_FIELD_KEYS`
was already required for the wallet; it is required for Module C from this
stage, and `docs/BACKEND_SETUP.md` says so.

## Reading an old row

`read` takes the plaintext column as a fallback, so rows written before the
migration stay readable. That is Rule 4's price for an additive change —
no column was dropped, no type changed — and it is why
`manage.py encrypt_meeting_text` exists: without it the old rows stay in
the clear forever and the risk is only stopped from growing rather than
closed.

Once that command has run, the plaintext columns hold empty strings and
`read` never reaches the fallback. The columns stay because Rule 4 says
they stay.

## What is deliberately still in the clear

A recording's **title**, a segment's **speaker label**, the language and
the provider. A title is in the clear everywhere in this product — a
document's, a note's — and the two labels are identifiers rather than
content: `S1` names nobody, which is the whole reason Stage 9 refused to
try. `tests/test_meeting_privacy.py` holds that classification by walking
the models, so a content field added later has to be classified rather
than quietly stored.
"""

from __future__ import annotations

from lifepilot_api import fieldcrypt
from lifepilot_api.fieldcrypt import FieldCryptUnavailable

__all__ = [
    "FieldCryptUnavailable",
    "read",
    "responsible",
    "said",
    "statement",
    "summary",
    "write",
]


def write(text: str) -> tuple[bytes, str]:
    """Encrypt [text] for storage. Raises if no key is configured.

    Returns the cipher and the id of the key that made it. The caller
    stores both and stores **nothing** in the plaintext column — a row
    written after this stage has an empty one.
    """
    # `normalise=False`: what was said and what a reviewer wrote are
    # documents rather than values, and whitespace in them is content.
    # Stage 10 kept a minutes body's layout exactly as typed, and
    # `encrypt`'s default `strip()` — which is right for a document
    # number — would have undone that silently.
    cipher, key_id, _ = fieldcrypt.encrypt(text or "", normalise=False)
    return cipher, key_id


def read(cipher: bytes | memoryview | None, key_id: str, legacy: str = "") -> str:
    """Decrypt a stored value, falling back to a pre-migration row.

    The fallback is the only thing that makes this additive, and it is
    also the thing `encrypt_meeting_text` exists to make unnecessary. An
    empty cipher means *this row predates Stage 15*; a cipher no
    configured key can open raises, because answering with the fallback
    there would quietly serve plaintext from a row that was supposed to
    be protected.
    """
    raw = bytes(cipher) if cipher else b""
    if not raw:
        return legacy or ""
    return fieldcrypt.decrypt(raw, key_id)


# --- the four fields, named where they are read ---------------------------
#
# Six readers rather than one `text_of(row, field)`, because the call
# sites read better for it and because each of these is a different kind
# of sensitive: what somebody said, what a reviewer concluded, what the
# engine extracted, whose name is on an action, what a sentence used to
# say, and what the owner calls one of the voices.


def said(segment) -> str:
    """What was said in one stretch of a meeting."""
    return read(segment.text_cipher, segment.text_key_id, segment.text)


def summary(minutes) -> str:
    """The reviewer's own words about the meeting."""
    return read(minutes.body_cipher, minutes.body_key_id, minutes.body)


def short_summary(minutes) -> str:
    """The short summary. Release 2 Phase Q, §2."""
    return read(minutes.summary_cipher, minutes.summary_key_id, minutes.summary)


def detail(item) -> str:
    """The description under an item's title. Release 2 Phase Q, §4."""
    return read(item.detail_cipher, item.detail_key_id, item.detail)


def topic(item) -> str:
    """What an item is filed under. Release 2 Phase Q, §4."""
    return read(item.topic_cipher, item.topic_key_id, item.topic)


def statement(item) -> str:
    """One decision, action or concern, as the engine put it."""
    return read(item.text_cipher, item.text_key_id, item.text)


def responsible(item) -> str:
    """Who an action was given to.

    A name the meeting said out loud, which is personal data about
    somebody who may never have used this product — see `meetings/
    minutes.py` on why it is a name and never an account.
    """
    return read(
        item.responsible_cipher,
        item.responsible_key_id,
        item.responsible_name,
    )


def earlier(revision) -> str:
    """What one version of a segment said.

    Phase M. The same envelope the segment itself uses: a previous version
    of a meeting's words is still a meeting's words, and keeping the
    history in the clear beside an encrypted present would be the hole the
    encryption exists to close.

    No legacy column -- this table was born after Stage 15, so there has
    never been a plaintext row to fall back to.
    """
    return read(revision.text_cipher, revision.text_key_id)


def speaker(alias) -> str:
    """What the owner calls one of the voices in their meeting.

    A person's name, often somebody who has never used this product --
    `responsible` above is the same kind of value for the same reason.
    """
    return read(alias.name_cipher, alias.name_key_id)

