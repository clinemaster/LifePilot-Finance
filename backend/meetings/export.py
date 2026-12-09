"""The record of a meeting, as a file somebody can keep.

Phase 2 Stage 10. No Django — decision D67's division — so this is a
function from values to a string, and every case below is testable without
a request, a database or a file.

## Two formats, and why not three

Decision **D78**: Markdown and plain text first; PDF only if asked for. A
PDF needs a rendering dependency (`reportlab` or `weasyprint`), and this
install's whole posture is that `pip install -e .` needs nothing. Markdown
and text need nothing at all, open everywhere, and are what somebody
actually pastes into an email.

The two differ by less than it looks. Markdown has headings and bullets;
text has the same structure with underlines and dashes, because a record
of a meeting is a structured document either way and a wall of prose would
be a worse plain-text file, not a simpler one.

## Where the words come from

`lifepilot.phrases`, the same catalogue the CLI and the dashboard use —
because an exported file, like those two, **has no translation files of
its own**. A heading is prose and is translated; `decision` as a kind id
is not, the same line `phrases.py` draws for column keys.

That makes this the third interface on that catalogue, and the reason the
mechanism was built the way it was: *one module serves a DRF view, a
`print()` and an HTML template* — and now a downloaded file.

## What an export is not

It is not a transcript dump with a summary on top. The transcript is
**optional** (`?transcript=true`), off by default, for one reason: an
export is the document somebody forwards, and ninety minutes of verbatim
speech attached to a one-page summary is how other people's words end up
in an email thread nobody meant to send them to. Asking for it is a
deliberate act.

Every item carries its **timestamp**, which is the exported form of the
citation: a reader with the recording can find the moment, and a reader
without it can at least see that there was one.
"""

from __future__ import annotations

from dataclasses import dataclass

from lifepilot import phrases

from . import minutes

#: The formats an export may be asked for.
MARKDOWN = "md"
TEXT = "txt"
FORMATS = (MARKDOWN, TEXT)

#: What each one is served as.
CONTENT_TYPES = {
    MARKDOWN: "text/markdown; charset=utf-8",
    TEXT: "text/plain; charset=utf-8",
}

#: The heading each kind of item sits under.
#:
#: A map and **not** an f-string over the kind, which is what this was
#: first. `phrases.written` returns an unknown code verbatim rather than
#: raising, so the only thing guaranteeing a code exists is the test that
#: reads this source for literal codes — and a code assembled at runtime
#: is invisible to it. `tests/test_phrases.py` caught exactly that.
HEADINGS = {
    minutes.DECISION: "meetings.export.decisions",
    minutes.ACTION: "meetings.export.actions",
    minutes.RISK: "meetings.export.risks",
}


@dataclass(frozen=True, slots=True)
class Line:
    """One item, with everything the file needs to show about it."""

    kind: str
    text: str
    at_ms: int
    responsible_name: str = ""
    due_on: object = None
    state: str = minutes.OPEN


@dataclass(frozen=True, slots=True)
class Spoken:
    """One transcript segment, for the optional verbatim section."""

    at_ms: int
    speaker_label: str
    text: str


def render(
    *,
    fmt: str,
    title: str,
    started_at: str,
    duration_ms: int,
    language: str,
    body: str,
    items,
    state: str,
    approved_at: str = "",
    segments=(),
    tongue: str = phrases.ENGLISH,
) -> str:
    """The whole document.

    Everything is passed in rather than read, which is what keeps this
    framework-free and what lets a test render a ninety-minute meeting
    without one existing.

    [tongue] picks the language of the **headings**. The body, the items
    and the transcript are what was written and said, and are never
    touched.
    """
    draw = _MARKDOWN if fmt == MARKDOWN else _TEXT
    out: list[str] = []

    out.append(draw.title(title))
    out.append("")
    out.extend(
        draw.meta(
            [
                (_("meetings.export.held", tongue), started_at),
                (_("meetings.export.length", tongue), _minutes_label(duration_ms, tongue)),
                (
                    _("meetings.export.language", tongue),
                    language or _("meetings.export.language.unknown", tongue),
                ),
                (
                    _("meetings.export.status", tongue),
                    _status_label(state, approved_at, tongue),
                ),
            ]
        )
    )
    out.append("")

    if body.strip():
        out.append(draw.heading(_("meetings.export.summary", tongue)))
        out.append("")
        # Kept exactly, including its whitespace: the layout is part of
        # what somebody wrote, and reflowing it would be editing the
        # document rather than exporting it.
        out.append(body.rstrip())
        out.append("")

    for kind in minutes.READING_ORDER:
        of_kind = [line for line in items if line.kind == kind]
        if not of_kind:
            continue
        out.append(draw.heading(_(HEADINGS[kind], tongue)))
        out.append("")
        for line in of_kind:
            out.append(draw.item(line, tongue))
        out.append("")

    if segments:
        out.append(draw.heading(_("meetings.export.transcript", tongue)))
        out.append("")
        for said in segments:
            out.append(draw.spoken(said))
        out.append("")

    if not body.strip() and not items:
        out.append(_("meetings.export.nothing", tongue))
        out.append("")

    # One trailing newline, no more: a file that ends in four blank lines
    # is a file that was assembled rather than written.
    return "\n".join(out).rstrip() + "\n"


def filename_for(*, title: str, started_at: str, fmt: str) -> str:
    """A safe, recognisable filename.

    The date first so a folder of them sorts chronologically, then as much
    of the title as survives being made safe. **Nothing a client sent
    reaches a filesystem through this** — it is a `Content-Disposition`
    header and the caller writes the file — but the same rule applies:
    only letters, digits, dashes and underscores get through, so a title
    with a slash or a quote in it cannot produce a header that means
    something else.
    """
    day = (started_at or "")[:10] or "meeting"
    safe = "".join(
        character if character.isalnum() else "-" for character in (title or "")
    ).strip("-")
    while "--" in safe:
        safe = safe.replace("--", "-")
    stem = f"{day}-{safe}".strip("-")[:80] or "meeting"
    return f"{stem}.{fmt if fmt in FORMATS else TEXT}"


# --- the two renderers ----------------------------------------------------


class _Markdown:
    """Headings, bullets, and a timestamp in code ticks."""

    @staticmethod
    def title(text: str) -> str:
        return f"# {text}"

    @staticmethod
    def heading(text: str) -> str:
        return f"## {text}"

    @staticmethod
    def meta(rows) -> list[str]:
        return [f"**{label}:** {value}" for label, value in rows if value]

    @staticmethod
    def item(line: Line, tongue: str) -> str:
        return f"- {_item_text(line, tongue)} `{_clock(line.at_ms)}`"

    @staticmethod
    def spoken(said: Spoken) -> str:
        who = f"**{said.speaker_label}** " if said.speaker_label else ""
        return f"`{_clock(said.at_ms)}` {who}{said.text}"


class _Text:
    """The same structure, with underlines instead of hashes.

    A record of a meeting is a structured document in plain text too; a
    wall of prose would be a worse file, not a simpler one.
    """

    @staticmethod
    def title(text: str) -> str:
        return f"{text}\n{'=' * max(3, len(text))}"

    @staticmethod
    def heading(text: str) -> str:
        return f"{text}\n{'-' * max(3, len(text))}"

    @staticmethod
    def meta(rows) -> list[str]:
        return [f"{label}: {value}" for label, value in rows if value]

    @staticmethod
    def item(line: Line, tongue: str) -> str:
        return f"* {_item_text(line, tongue)} [{_clock(line.at_ms)}]"

    @staticmethod
    def spoken(said: Spoken) -> str:
        who = f"{said.speaker_label}: " if said.speaker_label else ""
        return f"[{_clock(said.at_ms)}] {who}{said.text}"


_MARKDOWN = _Markdown()
_TEXT = _Text()


# --- the small shared pieces ----------------------------------------------


def _(code: str, tongue: str, **parts: object) -> str:
    """One phrase, in the reader's language.

    Spelled out at every call site rather than assembled, because
    `phrases.written` returns an unknown code verbatim rather than
    raising — so the only thing guaranteeing a code exists is the test
    that reads this source, and a code built at runtime is invisible to
    it.
    """
    return phrases.written(code, tongue, **parts)


def _item_text(line: Line, tongue: str) -> str:
    """One item as a sentence, with who and when if it has them.

    Every code below is a double-quoted literal on its own line, which
    looks fussier than interpolating it and is the only form the
    dead-phrase scan can see.
    """
    parts = [line.text]

    if line.responsible_name:
        label = _("meetings.export.responsible", tongue)
        parts.append(f"({label}: {line.responsible_name})")
    if line.due_on:
        label = _("meetings.export.due", tongue)
        parts.append(f"({label}: {line.due_on})")
    if line.state == minutes.DONE:
        label = _("meetings.export.done", tongue)
        parts.append(f"[{label}]")
    elif line.state == minutes.DROPPED:
        label = _("meetings.export.dropped", tongue)
        parts.append(f"[{label}]")

    return " ".join(parts)


def _clock(at_ms: int) -> str:
    """`12:34`, or `1:02:03` for a meeting past the hour.

    The exported form of a citation. Minutes and seconds from
    milliseconds, which is arithmetic on a figure the server produced
    rather than a figure this invented — the same line Rule 1 draws for a
    chart axis.
    """
    total = max(0, int(at_ms)) // 1000
    hours, rest = divmod(total, 3600)
    mins, secs = divmod(rest, 60)
    if hours:
        return f"{hours}:{mins:02d}:{secs:02d}"
    return f"{mins}:{secs:02d}"


def _minutes_label(duration_ms: int, tongue: str) -> str:
    """How long the meeting was, in whole minutes."""
    count = max(0, int(duration_ms)) // 60_000
    return _("meetings.export.minutes", tongue, count=count)


def _status_label(state: str, approved_at: str, tongue: str) -> str:
    if state == minutes.APPROVED:
        return _("meetings.export.approved", tongue, at=approved_at or "")
    return _("meetings.export.draft", tongue)
