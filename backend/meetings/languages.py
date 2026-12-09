"""Which language a meeting was held in, which is not which language the app is in.

Phase 2 Stage 9. The directive asks for *English and Kiswahili
transcription*, and the thing that makes that more than a setting is that
real meetings in Dar es Salaam are held in **both at once**.

So there are four values and not two:

| Hint | What it means |
|---|---|
| `en` | English throughout |
| `sw` | Kiswahili throughout |
| `mixed` | Both, switching — the ordinary case here, and the hard one |
| `unknown` | Nobody said, and the provider should work it out |

## Why it is a hint and not a setting

It is what the **owner** says before the work starts; what the transcript
records is what the provider actually found (`Transcript.language`). The
two are allowed to disagree, and a transcript saying `sw` for a recording
hinted `en` is information rather than an error — the hint was a guess and
the audio is the evidence.

This is the same distinction `wallet/ocr.py` draws between the language a
reading was asked for and the language it came back as, and §10 of the
inspection is explicit that an interface must not assume the interface
language and the content language agree. A Kiswahili speaker photographs
English certificates and holds English meetings.

## What `mixed` does

Nothing clever. It asks the provider for **no** language, which is what
makes a multilingual model detect per segment rather than force everything
through one language's vocabulary. A model told "this is English" will
transcribe Kiswahili as nonsense English words, confidently, which is the
worst of the available failures: wrong and plausible.

A provider that cannot detect is told so by `for_provider` returning None,
and it is the provider's business what to do about that — `LocalWhisper`
lets its model decide, and a provider that cannot detect must say it
cannot (`TranscriptionUnavailable`) rather than guessing.

No Django here — decision D67's division. Four strings and two functions.
"""

from __future__ import annotations

#: English throughout.
ENGLISH = "en"

#: Kiswahili throughout.
SWAHILI = "sw"

#: Both, switching within the meeting. The ordinary case in this market.
MIXED = "mixed"

#: Nobody said. The provider decides.
UNKNOWN = "unknown"

#: Every hint a client may send, and the only ones stored.
HINTS = (ENGLISH, SWAHILI, MIXED, UNKNOWN)

#: What a recording gets when the client says nothing.
#:
#: `unknown` and not `en`. Defaulting to English would make the common
#: Kiswahili meeting the one that needs configuring, and this product is
#: built for a market where that is the wrong way round.
DEFAULT = UNKNOWN

#: The two languages a provider may be *told*, as ISO-639-1.
#:
#: `mixed` and `unknown` are deliberately absent: neither is a language,
#: and the point of both is that nothing is forced.
SPOKEN = (ENGLISH, SWAHILI)


def is_valid(hint: object) -> bool:
    """Whether [hint] is one of the four.

    An unrecognised hint is a **400 and not silence**, which is the
    contract's rule for every query value in this API: a client sending
    `sw-TZ` and being quietly given `unknown` would be a client whose
    Kiswahili meetings were transcribed as English for a year.
    """
    return isinstance(hint, str) and hint.strip().lower() in HINTS


def normalised(hint: object) -> str:
    """[hint] as one of the four, or `DEFAULT` for nothing at all.

    Only empty and `None` become the default. Anything else that is not a
    hint is refused by `is_valid` at the edge, before this is reached.
    """
    if hint is None:
        return DEFAULT
    text = str(hint).strip().lower()
    if not text:
        return DEFAULT
    return text if text in HINTS else DEFAULT


def for_provider(hint: object) -> str | None:
    """The language to *tell* the provider, or None to let it decide.

    None for `mixed` and `unknown`, and that is the whole function: a
    multilingual model given no language detects; given the wrong one it
    produces confident nonsense.
    """
    settled = normalised(hint)
    return settled if settled in SPOKEN else None
