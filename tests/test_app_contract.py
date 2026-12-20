"""What the app expects of a payload, against what the server sends.

Phase 2 Stage 24. The app's API repositories are tested against
**hand-written wire fixtures** — `wireDocument`, `wireRecording`,
`wireNote` and thirty-one others, each a Dart map spelling out the JSON
the server is believed to send. They were accurate when written and tied
to nothing: rename a field server-side and every one of those tests keeps
passing while the app silently reads `null`.

The project already guards the neighbouring seams. `test_api_reference.py`
holds the server to its **documentation**. `test_api_documents.py` holds
the **mock** to the server's thresholds and labels. `test_api_recordings.py`
holds the app's `MeetingCode` to the **refusal catalogue**. Nothing held
the app's idea of a *payload* to the payload.

So: build the real thing through the API and compare.

## Names, and then types

**Every key a fixture expects must be a key the server sends.** That is
the one that catches a rename, and it is what these tests fail on.

**And every value must be the type the fixture says it is** — Phase 2
Stage 29, risk R74. Comparing names catches a rename and misses the
quieter failure: a field that keeps its name and changes type. A rename
makes the app read `null` and show an empty state; `amount_minor`
arriving as `"12500"` or `125.0` makes `_int(value)` return its fallback,
so a screen shows **zero** and nothing anywhere says why. That is Rule 2
broken at the one boundary where nothing was watching it — until this
stage, two hand-written assertions in two other files checked two fields
of two payloads, and nothing checked the rest.

Types come out of the fixtures themselves: a literal says what it is, and
a parameter or a local says what it is in its declaration. 314 of the 315
values in these files are readable that way, and a value that is not is
named in `UNTYPED`.

The first run of that gate found seven: `wireDocument`, `wireFile`,
`wireNote`, `wireFolder`, `wireRecording` and `wireMinutes` all spelled a
record's **id as a string** while every one of those endpoints sends a
Django primary key — a number. Nothing was broken, because every
repository reads an id as `'${row['id']}'`, and that is exactly what made
it invisible: the fixtures taught a contract the server has never
honoured, and `wireTransaction` beside them had it right all along.

The other direction is reported and not failed: a server that adds a
field is behaving additively, and an app that ignores it is behaving
correctly. `measured_duration_ms` is the live example — Stage 16 added it
to the recording payload and no fixture mentions it, which is fine
because nothing in the app reads it yet.

## Every fixture is named here, covered or not

Thirty-four fixtures exist and this suite builds real payloads for the
ones that carry **somebody's own records**. The rest are listed in
`NOT_COMPARED` with a reason — a derived report that needs a seeded
ledger, an assistant answer that needs a provider. A fixture nobody
compares is the one that drifts, so adding a new one without deciding
which it is fails `test_every_wire_fixture_is_accounted_for`.
"""

from __future__ import annotations

import pathlib
import re
from dataclasses import dataclass

import pytest

ROOT = pathlib.Path(__file__).resolve().parent.parent

def _fixture_files() -> tuple[str, ...]:
    """Where the app keeps its idea of the wire, **discovered**.

    This was a hand-written list of four paths until Release 2 Phase E2b,
    and a fixture in a fifth file was invisible to every test below --
    including the one whose whole job is to fail on a fixture nothing
    compares. The hole is the shape `mock_coverage_test.dart` already
    warns about: *"three of twelve counted twelve, and the thirteenth was
    not in the denominator"*.

    Any file under `mobile/test/` that declares a `wire…` fixture counts,
    so the next repository test is covered the day it is written. The
    assertion below is what keeps the discovery honest -- a glob that
    matched nothing would make every gate here pass by finding no work.
    """
    found = sorted(
        path.relative_to(ROOT).as_posix()
        for path in (ROOT / "mobile/test").rglob("*.dart")
        if "Map<String, Object?> wire" in path.read_text(encoding="utf-8")
    )

    assert len(found) >= 4, f"the fixture walk found almost nothing: {found}"
    return tuple(found)


#: Where the app keeps its idea of the wire.
FIXTURE_FILES = _fixture_files()

#: Fields whose **keys vary by row**, so a fixture's version of them
#: cannot be compared against whichever row the payload happens to hold.
#:
#: Phase 2 Stage 37 found the only one in the product on its first run:
#: `wireNotice.params` carries a budget notice's `{category, percent}`,
#: and the notice the `records` fixture builds is a document expiry,
#: whose params are `{title, kind, days}`. Both are correct; they are
#: different templates.
#:
#: The real contract for `params` is **per template**, and it is held
#: elsewhere: `tests/test_api_notifications.py` reads
#: `notice_wording.dart` against `notifications.TEMPLATES`, and
#: `mobile/test/notifications/inbox_test.dart` fails if a template has no
#: seeded notice. This table is for a field that genuinely has no fixed
#: shape — not for one nobody wants to compare.
VARIES: dict[str, str] = {
    "wireNotice.params": (
        "the keys depend on the notice's template; held per template by "
        "tests/test_api_notifications.py"
    ),
}

#: Fixtures this suite does not build a real payload for, and why.
#:
#: Each reason is a cost, not a shrug: every one of these needs something
#: the suite would otherwise not need — a seeded month of transactions, a
#: provider stub, a second account. They are covered by their own feature
#: suites instead; what they are **not** covered against is the server's
#: payload, which is this suite's whole subject.
NOT_COMPARED: dict[str, str] = {}


class Delegates(Exception):
    """This fixture has no map of its own; it calls another one."""

    def __init__(self, to: str):
        self.to = to
        super().__init__(to)


#: A declared Dart type, as a kind of thing on the wire.
_DART_KINDS = {
    "String": "str",
    "int": "int",
    "double": "double",
    "num": "double",
    "bool": "bool",
    "DateTime": None,
}


def _dart_kind(declared: str) -> str | None:
    """What a parameter's declared type means in JSON."""
    bare = declared.replace("?", "").strip()
    if bare in _DART_KINDS:
        return _DART_KINDS[bare]
    if bare.startswith("List"):
        return "list"
    if bare.startswith("Map"):
        return "map"
    return None


def _split_outside(text: str, token: str) -> tuple[str, str] | None:
    """Split on [token] at bracket depth zero and outside quotes."""
    depth = 0
    index = 0
    while index < len(text):
        character = text[index]
        if character == "'":
            closing = text.find("'", index + 1)
            index = len(text) if closing == -1 else closing
        # The match is tried before the brackets are counted, because a
        # closing bracket is itself a token somebody looks for.
        elif depth == 0 and text.startswith(token, index):
            return text[:index], text[index + len(token) :]
        elif character in "([{":
            depth += 1
        elif character in ")]}":
            depth -= 1
        index += 1
    return None


def _value_kind(
    text: str, known: dict[str, str | None], depth: int = 0
) -> str | None:
    """What type a fixture's value is, or None when it cannot be read.

    Phase 2 Stage 29, risk **R74**. The gate below this compared key
    *names*, which catches a rename and misses a **type change** — and a
    type change is the one Rule 2 cares about: `amount_minor` arriving as
    `"12500"` or `125.0` would pass every name check in this file while
    every figure on every screen quietly became a default.

    Most values are literals, and the rest are parameters whose types the
    signature declares. The expressions in between (`count ?? rows.length`,
    `(ratio * 100).round()`) are read far enough to be useful and no
    further: an unreadable one is **named in `UNTYPED` with a reason**
    rather than silently skipped, which is the difference between
    *this is not checked* and *this looks checked*.
    """
    text = " ".join(text.split())
    if not text or depth > 8:
        return None

    if text.startswith("const "):
        return _value_kind(text[6:], known, depth + 1)

    # A null-aware element (`'recent': ?recent`): the entry is there only
    # when the value is, and when it is there it has the value's type.
    if text.startswith("?") and re.fullmatch(r"\?\w+", text):
        return _value_kind(text[1:], known, depth + 1)

    # A suffix decides the whole expression, so it is read before the
    # operators inside it: `(utilization ?? …) * 100).round()` is an int.
    for suffix, kind in (
        (".length", "int"),
        (".round()", "int"),
        (".toIso8601String()", "str"),
    ):
        if text.endswith(suffix):
            return kind

    # Every `Duration` getter is a whole number of something, and the
    # fixtures use `.inDays` and `.inMilliseconds`.
    if re.search(r"\.in(Days|Hours|Minutes|Seconds|Milliseconds|Microseconds)$", text):
        return "int"

    if text[0] in "'\"":
        return "str"
    if text in ("true", "false"):
        return "bool"
    if text == "null":
        return "null"
    if re.fullmatch(r"-?\d+", text):
        return "int"
    if re.fullmatch(r"-?\d[\d.e+-]*", text):
        return "double"
    if text.startswith("[") or re.match(r"^<[^>]+>\[", text):
        return "list"
    if text.startswith("{") or re.match(r"^<[^>]+>\{", text):
        return "map"
    if re.match(r"^wire\w+\(", text):
        return "map"
    if text.startswith("("):
        closing = _split_outside(text[1:], ")")
        if closing is not None and not closing[1].strip():
            return _value_kind(text[1:-1], known, depth + 1)

    # `a ?? b` is a, or b when a says nothing.
    halves = _split_outside(text, "??")
    if halves is not None:
        return _value_kind(halves[0], known, depth + 1) or _value_kind(
            halves[1], known, depth + 1
        )

    # A comparison is a bool whatever its sides are.
    for comparison in ("==", "!=", ">=", "<=", " > ", " < "):
        halves = _split_outside(text, comparison)
        if halves is not None and "?" not in halves[1]:
            return "bool"

    # `condition ? a : b`, where the two arms have to agree.
    halves = _split_outside(text, "?")
    if halves is not None:
        arms = _split_outside(halves[1], ":")
        if arms is not None:
            first = _value_kind(arms[0], known, depth + 1)
            second = _value_kind(arms[1], known, depth + 1)
            if first == second:
                return first
            pair = {first, second}
            if "null" in pair:
                pair.discard("null")
                return pair.pop() if len(pair) == 1 else None
            if pair == {"int", "double"}:
                return "double"
            return None

    # Arithmetic between numbers, which is where the minor units are.
    for operator in (" - ", " + ", " * ", " / "):
        halves = _split_outside(text, operator)
        if halves is not None:
            kinds = {
                _value_kind(halves[0], known, depth + 1),
                _value_kind(halves[1], known, depth + 1),
            }
            if operator == " / ":
                return "double" if None not in kinds else None
            if kinds == {"int"}:
                return "int"
            if None not in kinds and kinds <= {"int", "double"}:
                return "double"
            return None

    base = text.rstrip("!")
    if base in known:
        return known[base]
    return None


def _names_in_scope(region: str) -> dict[str, str | None]:
    """Every name a fixture's map can refer to, with its kind.

    Two sources, and both are needed to read the values:

    * the **signature**, which declares a type for every parameter — this
      is what makes `'id': id` as checkable as `'kind': 'nida'`;
    * the **local `final`s** a longer fixture computes first (`rows`,
      `ratio`, `done`), whose kind comes from the expression assigned to
      them. Without those, eight of the nine `results` lists in these
      files would read as unknown, which is a great deal of unchecked
      shape for a gate about shape.
    """
    body = region.index("=>") if "=>" in region else len(region)
    signature = region[region.index("(") : body]

    known: dict[str, str | None] = {}
    for match in re.finditer(
        r"(?:required\s+)?([A-Za-z_][\w<>,? ]*?)\s+(\w+)\s*(?:=\s*[^,\n]+)?\s*[,}\)]",
        signature,
    ):
        known[match.group(2)] = _dart_kind(match.group(1))

    # In declaration order, so a local may use a parameter or an earlier
    # local — which `wireSavingsBoard`'s `ratio` does.
    for match in re.finditer(
        r"final\s+(?:([A-Za-z_][\w<>,? ]*?)\s+)?(\w+)\s*=\s*([^;]+);", region
    ):
        declared, name, value = match.groups()
        known[name] = _dart_kind(declared) if declared else _value_kind(value, known)
    return known


def _fixture_fields(source: str, name: str) -> dict[str, str | None]:
    """The **top-level** keys of one `wire…` map, each with its type.

    Stage 24 read the names; Stage 29 reads the value beside each one, so
    a field that changed type rather than name is caught too (risk R74).
    The type is `None` for a value this file cannot read, and every one
    of those is named in `UNTYPED`.

    ## Bounded, because the first version of this was not

    Stage 24 looked for the body by searching forward from the
    declaration. Three fixtures have no map literal of their own —
    `wireExpiryNotice` and `wireNoteReminderNotice` delegate to
    `wireNotice`, and `wireConversation` assembles a local variable — so
    the search ran past them and **silently attributed the next
    fixture's keys to them**. The accounting test still passed, because
    the names were all accounted for; it was the key sets that were
    fiction.

    Nothing was wrong in the app or the server. What was wrong was a
    check that answered confidently about something it had not read, and
    it would have become a false pass the moment one of those three was
    promoted — which is what Stage 25 does.

    So the search stops at the next declaration, three body shapes are
    recognised, and a fixture with no map of its own raises [Delegates]
    rather than guessing.
    """
    start = source.index(f"Map<String, Object?> {name}(")
    following = source.find("Map<String, Object?> ", start + 1)
    region = source[start : following if following != -1 else len(source)]

    # `=> { … }`, `return { … }`, or `final x = <String, Object?>{ … }`.
    opening = None
    for marker in ("=> {", "return {", "<String, Object?>{"):
        at = region.find(marker)
        if at != -1 and (opening is None or at < opening):
            opening = at

    if opening is None:
        # A fixture that calls another one. `wireExpiryNotice` is a
        # `wireNotice` with particular words in it.
        called = re.search(r"=>\s*(wire\w+)\(", region)
        raise Delegates(called.group(1) if called else "something unknown")

    known = _names_in_scope(region)
    at = region.index("{", opening)

    fields = _fields_in(region[at:], known)
    assert fields, f"{name} has no top-level keys"
    return fields


@dataclass(frozen=True)
class Shape:
    """A value's type, and — for a map or a list of maps — what is inside.

    Phase 2 Stage 37, risk **R75**. Stages 24 and 29 compared a fixture's
    **top-level** keys and their types; fifty-six of those values are a
    map or a list, and what was inside them was compared by nothing. A
    nested map written inline — a recording's `transcript`, a report's
    `metrics`, a notice's `params` — could disagree with the server in
    every field it has and every gate stayed green.
    """

    #: `str`, `int`, `double`, `bool`, `list`, `map`, `null`, or None for
    #: a value this file cannot read.
    kind: str | None

    #: For a map literal: the fields inside it, recursively.
    children: tuple[tuple[str, "Shape"], ...] = ()

    #: For a list whose first element is a map literal: that element's
    #: shape, so a page of rows is compared against the first row.
    item: "Shape | None" = None

    #: For a value that is another fixture — `wireTotals(income: 1)` —
    #: the fixture's name. Nothing to compare here; the gate checks that
    #: the fixture it delegates to is itself compared.
    delegate: str = ""

    @property
    def inside(self) -> dict[str, "Shape"]:
        return dict(self.children)


def _fields_in(block: str, known: dict[str, str | None]) -> dict[str, Shape]:
    """Every `'key': value` at the top level of one `{ … }` block.

    [block] starts at the opening brace. Nested braces are skipped by the
    depth counter and read by recursion, which is what makes a map inside
    a map inside a list visible to the gate.
    """
    at = 0
    depth = 0
    fields: dict[str, Shape] = {}

    while at < len(block):
        character = block[at]
        if character == "{":
            depth += 1
        elif character == "}":
            depth -= 1
            if depth == 0:
                break
        elif character == "'" and depth != 1:
            # A quoted string outside the level being read: skip it so a
            # colon or a brace inside it cannot be mistaken for syntax.
            closing = block.find("'", at + 1)
            at = len(block) if closing == -1 else closing
        elif depth == 1 and character == "'":
            end = block.index("'", at + 1)
            word = block[at + 1 : end]
            # Any identifier-shaped key, **capitals included**. It used
            # to be `[a-z_][a-z0-9_]*`, which skipped a mis-cased key
            # rather than reporting it — so a fixture whose
            # `target_minor` had been renamed to `targetMinor` simply
            # lost the field from its shape, and every gate stayed green.
            # Found by breaking this gate on purpose in Release 2 Phase
            # F2a; a key nothing can read is the shape of gate this suite
            # exists to not be.
            #
            # Every key on this wire is snake_case, so an uppercase one
            # is always a mistake and the name gate below is the right
            # place for it to surface. A map genuinely keyed by
            # something else — a currency code, say — goes in `VARIES`,
            # which is what that table is for.
            if block[end + 1 : end + 2] == ":" and re.fullmatch(
                r"[A-Za-z_][A-Za-z0-9_]*", word
            ):
                fields[word] = _shape_of(_value_source(block, end + 2), known)
            at = end
        at += 1

    return fields


def _shape_of(text: str, known: dict[str, str | None]) -> Shape:
    """A value's kind, and its insides when it has any."""
    kind = _value_kind(text, known)
    trimmed = " ".join(text.split())

    if trimmed.startswith("const "):
        trimmed = trimmed[6:].lstrip()

    called = re.match(r"^(wire\w+)\(", trimmed)
    if called:
        return Shape(kind=kind, delegate=called.group(1))

    if kind == "map":
        opening = trimmed.find("{")
        if opening != -1:
            return Shape(
                kind=kind,
                children=tuple(_fields_in(trimmed[opening:], known).items()),
            )
        return Shape(kind=kind)

    if kind == "list":
        opening = trimmed.find("[")
        if opening == -1:
            return Shape(kind=kind)
        first = _first_element(trimmed[opening + 1 :])
        if first is None:
            return Shape(kind=kind)
        return Shape(kind=kind, item=_shape_of(first, known))

    return Shape(kind=kind)


def _first_element(text: str) -> str | None:
    """The first element of a list literal, or None for an empty one."""
    depth = 0
    index = 0
    while index < len(text):
        character = text[index]
        if character == "'":
            closing = text.find("'", index + 1)
            index = len(text) if closing == -1 else closing
        elif character in "([{":
            depth += 1
        elif character == "]" and depth == 0:
            return None
        elif character in ")]}":
            depth -= 1
        elif character == "," and depth == 0:
            return text[:index].strip() or None
        index += 1
    return text.strip() or None


def _value_source(region: str, start: int) -> str:
    """The text of one value: from after its colon to its own comma."""
    at = start
    depth = 0
    while at < len(region):
        character = region[at]
        if character in "([{":
            depth += 1
        elif character in ")]}":
            if depth == 0:
                break
            depth -= 1
        elif character == "," and depth == 0:
            break
        elif character == "'":
            closing = region.find("'", at + 1)
            at = len(region) if closing == -1 else closing
        at += 1
    return region[start:at]


def _all_fixtures() -> dict[str, tuple[str, dict[str, str | None]]]:
    """Every `wire…` the app defines, by name, with the file it is in.

    A delegating fixture gets an empty key set and an entry in
    `DELEGATES`: it has no shape of its own, so there is nothing to
    compare and something else to check instead — that what it delegates
    to is itself compared.
    """
    found: dict[str, tuple[str, dict[str, str | None]]] = {}
    DELEGATES.clear()
    for name in FIXTURE_FILES:
        source = (ROOT / name).read_text(encoding="utf-8")
        for match in re.finditer(r"Map<String, Object\?> (wire\w+)\(", source):
            fixture = match.group(1)
            try:
                found[fixture] = (name, _fixture_fields(source, fixture))
            except Delegates as delegation:
                DELEGATES[fixture] = delegation.to
                found[fixture] = (name, {})
    return found


#: Fixtures that are another fixture with particular words in them.
#:
#: Filled by `_all_fixtures`. Read by the accounting test, which asks the
#: only question a delegating fixture raises: is the thing it delegates to
#: compared?
DELEGATES: dict[str, str] = {}


def _first_row(insights: list) -> dict:
    """The first insight row there is, from whichever insight has them."""
    for insight in insights:
        rows = insight.get("rows") or []
        if rows:
            return rows[0]
    raise AssertionError(
        "no insight carried a row, so there is nothing to compare "
        "`wireInsightRow` against — ask the assistant something that "
        "produces a breakdown"
    )


# --- the real payloads ----------------------------------------------------


@pytest.fixture
def records(api, tmp_path, settings_override):
    """One of each kind of record, as the server answers for them.

    Built through the API rather than assembled, for the reason the
    export tests build through the API: a payload this suite composed
    itself would be this suite's idea of the contract, which is the thing
    being checked.
    """
    from lifepilot_api import fieldcrypt

    with settings_override(
        LIFEPILOT_STORAGE_PROVIDER="local",
        LIFEPILOT_STORAGE_ROOT=str(tmp_path / "files"),
        LIFEPILOT_FIELD_KEYS=f"k1:{fieldcrypt.generate_key()}",
        LIFEPILOT_JOB_RUNNER="inline",
    ):
        made: dict[str, dict] = {}

        custom_category = api.post(
            "/api/v1/categories/custom/",
            {"type": "expense", "label": "Shule"},
            format="json",
        )
        assert custom_category.status_code == 201, custom_category.json()
        made["custom_category"] = custom_category.json()

        document = api.post(
            "/api/v1/documents/",
            {
                "kind": "driving_licence",
                "title": "Licence",
                "document_number": "4001123456",
                "expires_on": "2026-10-23",
            },
            format="json",
        )
        assert document.status_code == 201, document.json()
        made["document"] = document.json()

        jpeg = b"\xff\xd8\xff\xe0" + b"0" * 64 + b"\xff\xd9"
        ticket = api.post(
            f"/api/v1/documents/{made['document']['id']}/files/",
            {"content_type": "image/jpeg", "byte_size": len(jpeg)},
            format="json",
        )
        assert ticket.status_code == 201, ticket.json()
        made["ticket"] = ticket.json()

        from rest_framework.test import APIClient

        sent = APIClient().put(
            made["ticket"]["upload_url"], data=jpeg, content_type="image/jpeg"
        )
        assert sent.status_code == 201, sent.content
        confirmed = api.post(
            f"/api/v1/documents/{made['document']['id']}"
            f"/files/{made['ticket']['id']}/confirm/"
        )
        assert confirmed.status_code == 200, confirmed.json()
        made["file"] = confirmed.json()

        share = api.post(
            f"/api/v1/documents/{made['document']['id']}/shares/",
            {"expires_in_hours": 24},
            format="json",
        )
        assert share.status_code == 201, share.json()
        made["share"] = share.json()

        note = api.post(
            "/api/v1/notes/",
            {"title": "Bridge meeting", "body": "the budget was agreed"},
            format="json",
        )
        assert note.status_code == 201, note.json()
        made["note"] = note.json()

        folder = api.post("/api/v1/folders/", {"name": "Work"}, format="json")
        assert folder.status_code == 201, folder.json()
        made["folder"] = folder.json()

        transaction = api.post(
            "/api/v1/transactions/",
            {
                "type": "expense",
                "amount_minor": 12_000,
                "currency": "TZS",
                "category": "food",
                "date": "2026-11-20",
                "description": "Lunch",
            },
            format="json",
        )
        assert transaction.status_code == 201, transaction.json()
        made["transaction"] = transaction.json()

        budget = api.post(
            "/api/v1/budgets/",
            {
                "budget_type": "category",
                "category": "food",
                "amount_minor": 200_000,
                "currency": "TZS",
                "month": "2026-11",
            },
            format="json",
        )
        assert budget.status_code == 201, budget.json()
        made["budget"] = budget.json()

        goal = api.post(
            "/api/v1/savings-goals/",
            {"name": "Boda boda", "target_minor": 2_500_000, "currency": "TZS"},
            format="json",
        )
        assert goal.status_code == 201, goal.json()
        made["goal"] = goal.json()

        recording = api.post(
            "/api/v1/recordings/",
            {
                "consent_acknowledged": True,
                "duration_ms": 2_730_000,
                "language_hint": "mixed",
                "title": "Board meeting",
            },
            format="json",
        )
        assert recording.status_code == 201, recording.json()
        made["recording"] = recording.json()

        # **The transcript and the minutes too**, because those are the
        # payloads this phase changed most: Stage 15 encrypted what they
        # carry, Stage 16 added a field to the recording, Stage 10 built
        # the citations. A suite that compared everything except the
        # moving parts would be checking the settled ones.
        made |= _said_and_decided(api, made["recording"]["id"], tmp_path)

        # **Read back, after the transcript and the minutes exist.**
        # Stage 37 (risk R75) took the comparison into nested maps, and
        # found that `wireRecording.transcript` and `.minutes` were never
        # reached: the payload captured above is the *create* response,
        # where both are null, and a null says nothing about a shape. The
        # fixture describes a recording that has been transcribed and
        # written up, so the payload it is compared against has to be one
        # too.
        again = api.get(f"/api/v1/recordings/{made['recording']['id']}/")
        assert again.status_code == 200, again.json()
        assert again.json()["transcript"], "the recording has no transcript"
        assert again.json()["minutes"], "the recording has no minutes"
        made["recording"] = again.json()

        # A position, Release 2 Phase I. Three records, because the app
        # has a fixture for each -- and then the summary and the history
        # **read back**, for the reason the recording is read back above:
        # a create response says nothing about the shapes a derived
        # payload carries, and the totals and the journal lines are the
        # whole of this feature's contract.
        account = api.post(
            "/api/v1/position/accounts/",
            {
                "name": "CRDB current",
                "account_type": "bank",
                "institution": "CRDB Bank",
                "currency": "TZS",
                "opened_on": "2026-01-15",
                "opening_balance_minor": 450_000,
            },
            format="json",
        )
        assert account.status_code == 201, account.json()
        made["position_account"] = account.json()

        asset = api.post(
            "/api/v1/position/assets/",
            {
                "name": "Plot, Mbezi Beach",
                "category": "land",
                "description": "Half an acre",
                "currency": "TZS",
                "valued_on": "2026-10-20",
                "acquired_on": "2020-05-02",
                "value_minor": 28_000_000,
            },
            format="json",
        )
        assert asset.status_code == 201, asset.json()
        made["position_asset"] = asset.json()

        liability = api.post(
            "/api/v1/position/liabilities/",
            {
                "name": "NMB home loan",
                "category": "mortgage",
                "lender": "NMB Bank",
                "repayment": "240,000 on the 5th",
                "currency": "TZS",
                "opened_on": "2022-01-05",
                "original_minor": 40_000_000,
                "outstanding_minor": 11_800_000,
                "interest_rate_bp": 1_550,
            },
            format="json",
        )
        assert liability.status_code == 201, liability.json()
        made["position_liability"] = liability.json()

        position = api.get("/api/v1/position/")
        assert position.status_code == 200, position.json()
        assert position.json()["totals"], "a position with no totals proves nothing"
        made["position"] = position.json()

        history = api.get("/api/v1/position/history/")
        assert history.status_code == 200, history.json()
        assert history.json()["results"], "no entries behind the position"
        assert history.json()["results"][0]["lines"], "an entry with no lines"
        made["position_history"] = history.json()

        kinds = api.get("/api/v1/position/kinds/")
        assert kinds.status_code == 200, kinds.json()
        made["position_kinds"] = kinds.json()

        # And everything derived (Stage 25, risk R73). Stage 24 left
        # twenty-three fixtures classified rather than compared, each
        # wanting "a seeded ledger or a provider stub" — and both turned
        # out to be cheaper than that reads: the ledger is the four rows
        # above, and the assistant and the dictation provider both
        # default to one that runs in process.
        made |= _derived(api, made)

        yield made


def _derived(api, made: dict) -> dict:
    """The payloads computed from what is already there.

    Every one of these is a **read**, so nothing here changes what the
    rest of the suite sees — except the contribution, which is a write
    and is made last for that reason.
    """
    found: dict[str, dict] = {}

    summary = api.get(
        "/api/v1/reports/summary/?period=month&anchor=2026-11-20"
    )
    assert summary.status_code == 200, summary.json()
    found["report"] = summary.json()

    # `period` and `anchor`, the way `test_api_reports.py` asks: a bare
    # `month=` is not a window this endpoint knows, and it answers with
    # an empty breakdown rather than refusing — which is how the first
    # version of this reached `categories[0]` of nothing.
    categories = api.get(
        "/api/v1/reports/categories/?period=month&anchor=2026-11-20"
    )
    assert categories.status_code == 200, categories.json()
    found["categories"] = categories.json()

    budgets = api.get("/api/v1/budgets/summary/?month=2026-11")
    if budgets.status_code != 200:
        budgets = api.get("/api/v1/budgets/summary/")
    assert budgets.status_code == 200, budgets.json()
    found["budget_board"] = budgets.json()

    goals = api.get("/api/v1/savings-goals/summary/")
    assert goals.status_code == 200, goals.json()
    found["savings_board"] = goals.json()

    dashboard = api.get("/api/v1/dashboard/summary/")
    assert dashboard.status_code == 200, dashboard.json()
    found["dashboard"] = dashboard.json()

    # The assistant and the dictation reader both run in process and need
    # no credential, which is decision D24's whole point: a default that
    # works is a default somebody can review.
    asked = api.post(
        "/api/v1/assistant/chat/",
        {
            # A question the rule-based assistant answers **with
            # insights**, because the insight payload is a shape the app
            # has a fixture for. "How much did I spend" answers in
            # prose and carries none, which is a correct answer and not
            # a payload — the same lesson the minutes drafter taught in
            # Stage 24.
            "message": "Habari za fedha zangu?",
            "today": "2026-11-29",
        },
        format="json",
    )
    assert asked.status_code == 200, asked.json()
    found["answer"] = asked.json()

    usage = api.get("/api/v1/assistant/usage/")
    assert usage.status_code == 200, usage.json()
    found["assistant_usage"] = usage.json()

    conversations = api.get("/api/v1/assistant/conversations/")
    assert conversations.status_code == 200, conversations.json()
    found["conversations"] = conversations.json()

    extracted = api.post(
        "/api/v1/voice/transactions/extract/",
        {
            "transcription": "nilitumia elfu kumi kwa chakula leo",
            "today": "2026-11-29",
        },
        format="json",
    )
    assert extracted.status_code == 200, extracted.json()
    found["extraction"] = extracted.json()

    # The other two readers behind the same seam (Release 2 Phase F).
    # Sentences that read cleanly, so every field the app's fixtures name
    # is actually populated — a null would make a type comparison vacuous.
    spoken_budget = api.post(
        "/api/v1/voice/budgets/extract/",
        {
            "transcription": "bajeti ya chakula laki tatu mwezi huu",
            "today": "2026-11-29",
        },
        format="json",
    )
    assert spoken_budget.status_code == 200, spoken_budget.json()
    found["spoken_budget"] = spoken_budget.json()

    spoken_goal = api.post(
        "/api/v1/voice/goals/extract/",
        {
            "transcription": "save two million for a car within 12 months",
            "today": "2026-11-29",
        },
        format="json",
    )
    assert spoken_goal.status_code == 200, spoken_goal.json()
    found["spoken_goal"] = spoken_goal.json()

    # A sweep first, so the inbox has something in it: the document above
    # expired in October, which is exactly what a notice is for.
    synced = api.post("/api/v1/notifications/sync/")
    assert synced.status_code == 200, synced.json()
    found["sync"] = synced.json()

    inbox = api.get("/api/v1/notifications/")
    assert inbox.status_code == 200, inbox.json()
    found["inbox"] = inbox.json()

    # Everything above has been recorded, so the trail has rows in it —
    # which is what makes `wireActivityEntry` comparable (Stage 31).
    history = api.get("/api/v1/account/activity/")
    assert history.status_code == 200, history.json()
    assert history.json()["results"], "nothing was audited by all of that"
    found["activity"] = history.json()

    listed = api.get("/api/v1/transactions/?limit=5")
    assert listed.status_code == 200, listed.json()
    found["page"] = listed.json()

    conversation = api.get(
        f"/api/v1/assistant/conversations/{found['answer']['conversation_id']}/"
    )
    assert conversation.status_code == 200, conversation.json()
    found["conversation_detail"] = conversation.json()

    # The write, last.
    contributed = api.post(
        f"/api/v1/savings-goals/{made['goal']['id']}/contributions/",
        {"amount_minor": 50_000, "date": "2026-11-21", "note": "First"},
        format="json",
    )
    assert contributed.status_code == 201, contributed.json()
    found["movement_result"] = contributed.json()

    movements = api.get(
        f"/api/v1/savings-goals/{made['goal']['id']}/movements/"
    )
    assert movements.status_code == 200, movements.json()
    found["movement_page"] = movements.json()

    return found


def _said_and_decided(api, recording_id: str, tmp_path) -> dict:
    """Give a recording audio, a transcript and a set of minutes."""
    from rest_framework.test import APIClient

    from meetings import segments, transcribe

    audio = (
        b"\x00\x00\x00\x18ftypmp42"
        + b"\x00" * 8
        + b"mp42isom"
        + b"\x00" * 32
    )

    ticket = api.post(
        f"/api/v1/recordings/{recording_id}/audio/",
        {
            "content_type": "audio/mp4",
            "byte_size": len(audio),
            # Checked here before any bytes move, which is why it is
            # required (D72).
            "duration_ms": 2_730_000,
        },
        format="json",
    )
    assert ticket.status_code == 201, ticket.json()
    sent = APIClient().put(
        ticket.json()["upload_url"], data=audio, content_type="audio/mp4"
    )
    assert sent.status_code == 201, sent.content
    confirmed = api.post(f"/api/v1/recordings/{recording_id}/audio/confirm/")
    assert confirmed.status_code == 200, confirmed.json()

    class Heard:
        name = "fake"
        sends_file_offsite = False

        def listen(self, handle, *, content_type, language):
            handle.read()
            return segments.normalise(
                # The same five lines `test_api_minutes.py` uses, because
                # the extractive drafter only finds what announces
                # itself: a transcript of pleasantries drafts to nothing,
                # which is a legitimate answer and not a payload.
                [
                    (0, 4_000, "Habari za asubuhi, tuanze kikao.", ""),
                    (4_000, 9_000, "So we agreed to use the Ubungo supplier.", ""),
                    (9_000, 14_000, "Action for Juma to send the quotation.", ""),
                    (
                        14_000,
                        19_000,
                        "The problem is the permit may not arrive in time.",
                        "",
                    ),
                    (19_000, 23_000, "Asanteni sana, tuonane wiki ijayo.", ""),
                ],
                language="sw",
            )

    previous = transcribe.PROVIDERS.get("fake")
    transcribe.PROVIDERS["fake"] = Heard
    try:
        from django.test import override_settings

        with override_settings(LIFEPILOT_TRANSCRIPTION_PROVIDER="fake"):
            asked = api.post(f"/api/v1/recordings/{recording_id}/transcribe/")
            assert asked.status_code in (200, 202), asked.json()

        transcript = api.get(f"/api/v1/recordings/{recording_id}/transcript/")
        assert transcript.status_code == 200, transcript.json()

        drafted = api.post(f"/api/v1/recordings/{recording_id}/minutes/")
        assert drafted.status_code in (200, 202), drafted.json()
        minutes = api.get(f"/api/v1/recordings/{recording_id}/minutes/")
        assert minutes.status_code == 200, minutes.json()
    finally:
        if previous is None:
            transcribe.PROVIDERS.pop("fake", None)
        else:
            transcribe.PROVIDERS["fake"] = previous

    # The segments are a **page** of their own, not a field on the
    # transcript: Stage 10 split them out so a citation can point at one
    # and an edit can replace one.
    body = transcript.json()
    segments_page = body.get("segments") or body.get("results") or []
    if not segments_page:
        listed = api.get(f"/api/v1/recordings/{recording_id}/transcript/segments/")
        assert listed.status_code == 200, listed.json()
        segments_page = listed.json()["results"]

    assert segments_page, "a transcript with no segments proves nothing"
    return {"segment": segments_page[0], "minutes": minutes.json()}


#: Which fixture is which payload, and how to reach it.
#:
#: A callable rather than a key, because half of these are **nested**: a
#: slice lives inside a report, a notice inside an inbox, an insight
#: inside an answer. Comparing a nested fixture against its container
#: would pass for the wrong reason — the container's keys are not the
#: slice's.
COMPARED = {
    # --- a person's own records ----------------------------------------
    "wireDocument": lambda r: r["document"],
    "wireFile": lambda r: r["file"],
    "wireNote": lambda r: r["note"],
    "wireFolder": lambda r: r["folder"],
    "wireTransaction": lambda r: r["transaction"],
    # Release 2 Phase E2. One of the account's own categories, which is
    # the only payload in the product carrying two ids for one thing --
    # the row, which the delete addresses, and the category id, which
    # every other endpoint speaks.
    "wireCustomCategory": lambda r: r["custom_category"],
    "wireBudget": lambda r: r["budget"],
    "wireGoal": lambda r: r["goal"],
    "wireRecording": lambda r: r["recording"],
    "wireSegment": lambda r: r["segment"],
    "wireMinutes": lambda r: r["minutes"],
    # --- derived, which is where the arithmetic lives ------------------
    "wireReport": lambda r: r["dashboard"],
    "wireReportSummary": lambda r: r["report"],
    "wireBudgetBoard": lambda r: r["budget_board"],
    "wireSavingsBoard": lambda r: r["savings_board"],
    "wirePoint": lambda r: r["report"]["points"][0],
    "wireTotals": lambda r: r["report"]["totals"],
    "wireSlice": lambda r: r["categories"]["categories"][0],
    "wirePage": lambda r: r["page"],
    # --- savings movements --------------------------------------------
    "wireMovement": lambda r: r["movement_page"]["results"][0],
    "wireMovementPage": lambda r: r["movement_page"],
    "wireMovementResult": lambda r: r["movement_result"],
    # --- the assistant and dictation, on their in-process providers ----
    "wireAnswer": lambda r: r["answer"],
    "wireAssistantUsage": lambda r: r["assistant_usage"],
    "wireConversations": lambda r: r["conversations"],
    "wireConversation": lambda r: r["conversations"]["results"][0],
    "wireChatMessage": lambda r: r["conversation_detail"]["messages"][0],
    "wireInsight": lambda r: r["answer"]["insights"][0],
    # Not `insights[0]["rows"][0]`: the first insight is a headline with
    # no rows under it, and the rows live on the breakdown beside it.
    "wireInsightRow": lambda r: _first_row(r["answer"]["insights"]),
    "wireExtraction": lambda r: r["extraction"],
    "wireSpokenBudget": lambda r: r["spoken_budget"],
    "wireSpokenGoal": lambda r: r["spoken_goal"],
    # --- notices -------------------------------------------------------
    "wireInbox": lambda r: r["inbox"],
    "wireNotice": lambda r: r["inbox"]["results"][0],
    "wireNoticeSettings": lambda r: r["sync"]["preferences"],
    "wireSyncResult": lambda r: r["sync"],
    # --- what happened to the account ----------------------------------
    "wireActivityEntry": lambda r: r["activity"]["results"][0],
    # --- where somebody stands (Release 2 Phase I) ---------------------
    "wirePositionAccount": lambda r: r["position_account"],
    "wirePositionAsset": lambda r: r["position_asset"],
    "wirePositionLiability": lambda r: r["position_liability"],
    # The shape Rule 2 asks every amount to take. Reached through an
    # account's balance rather than compared on its own: it has no
    # endpoint of its own, which is the point of it.
    "wireMoney": lambda r: r["position_account"]["current_balance"],
    "wireFinancialPosition": lambda r: r["position"],
    "wirePositionTotals": lambda r: r["position"]["totals"][0],
    "wirePositionHistory": lambda r: r["position_history"],
    "wirePositionEntry": lambda r: r["position_history"]["results"][0],
    "wirePositionLine": lambda r: r["position_history"]["results"][0]["lines"][0],
    "wirePositionKinds": lambda r: r["position_kinds"],
}


#: Values this file cannot read a type from, and why.
#:
#: Empty, and kept for the reason `NOT_COMPARED` is: an expression nobody
#: can type is a field nobody is checking, and the next person to write
#: one should have to say so here rather than have it pass quietly.
UNTYPED: dict[str, str] = {}

#: What a JSON value of each kind must be.
#:
#: `bool` is checked before `int` deliberately — in Python `True` *is* an
#: `int`, so an int test would accept a boolean and a field that turned
#: from a count into a flag would pass.
_ACCEPTS: dict[str, tuple[type, ...]] = {
    "str": (str,),
    "bool": (bool,),
    "int": (int,),
    "double": (int, float),
    "list": (list,),
    "map": (dict,),
}

#: Keys whose value is an amount of money, in the currency's minor unit.
#:
#: Rule 2: *integer minor units cross every boundary — storage, domain,
#: JSON, Dart. Never float, never Decimal, never a formatted string as
#: the only representation.* The boundary is this payload, and until
#: Stage 29 two tests checked two fields of it by hand.
_MINOR_UNIT = re.compile(r"(^|_)(minor|cents)$")


def _is_amount(key: str) -> bool:
    return bool(_MINOR_UNIT.search(key))


def _amounts(payload, path: str = "") -> list[tuple[str, object]]:
    """Every minor-unit value anywhere in a payload, with where it is."""
    found: list[tuple[str, object]] = []
    if isinstance(payload, dict):
        for key, value in payload.items():
            here = f"{path}.{key}" if path else key
            if isinstance(key, str) and _is_amount(key):
                found.append((here, value))
            found.extend(_amounts(value, here))
    elif isinstance(payload, list):
        for index, value in enumerate(payload):
            found.extend(_amounts(value, f"{path}[{index}]"))
    return found


# --- walking a fixture against a payload ---------------------------------


def _walk(
    fixture: str,
    fields: dict[str, Shape],
    payload: dict,
    *,
    path: str = "",
    missing: list[str] | None = None,
    wrong: list[str] | None = None,
    counted: list[int] | None = None,
    delegates: set[str] | None = None,
) -> None:
    """Compare one level of a fixture against one level of a payload.

    Phase 2 Stage 37 (risk **R75**). Stages 24 and 29 stopped at the top
    level; a map written inline inside a fixture — a recording's
    `transcript`, a report's `metrics`, a notice's `params` — was compared
    by nothing, in either direction. This recurses into a map, and into
    the first element of a list of maps, which is where a page's rows are.

    Everything it finds goes into the caller's lists so that one walk
    serves the name gate and the type gate without building the tree
    twice.
    """
    for key, shape in sorted(fields.items()):
        here = f"{path}{key}"

        if shape.delegate and delegates is not None:
            delegates.add(shape.delegate)

        if f"{fixture}.{here}" in VARIES:
            # Its keys are not a shape — see `VARIES`. The field itself
            # is still checked for being present and being a map; what is
            # inside it is not.
            shape = Shape(kind=shape.kind)

        if key not in payload:
            if missing is not None:
                missing.append(f"{fixture} expects {here!r}; the payload has none")
            continue

        sent = payload[key]
        if sent is None:
            # A null says nothing about the type: the field is nullable
            # and this record has none of it.
            continue

        if shape.kind not in (None, "null"):
            accepts = _ACCEPTS[shape.kind]
            ok = isinstance(sent, accepts) and not (
                shape.kind != "bool" and isinstance(sent, bool)
            )
            if counted is not None:
                counted[0] += 1
            if not ok and wrong is not None:
                wrong.append(
                    f"{fixture}.{here}: the app reads {shape.kind}, the "
                    f"server sends {type(sent).__name__} ({sent!r})"
                )

        if shape.children and isinstance(sent, dict):
            _walk(
                fixture,
                shape.inside,
                sent,
                path=f"{here}.",
                missing=missing,
                wrong=wrong,
                counted=counted,
                delegates=delegates,
            )

        if shape.item is not None and isinstance(sent, list) and sent:
            first = sent[0]
            if shape.item.children and isinstance(first, dict):
                _walk(
                    fixture,
                    shape.item.inside,
                    first,
                    path=f"{here}[0].",
                    missing=missing,
                    wrong=wrong,
                    counted=counted,
                    delegates=delegates,
                )
            if shape.item.delegate and delegates is not None:
                delegates.add(shape.item.delegate)


def _every_field(fields: dict[str, Shape], path: str = ""):
    """Every field a fixture declares, at any depth, with its shape.

    Stage 37. The version of this test before that stage read the top
    level only — and once a field became a `Shape` rather than a kind
    string, `kind is None` was never true and the gate passed vacuously.
    Which is the shape of mistake this file is full of warnings about, so
    it is written down here too.
    """
    for key, shape in sorted(fields.items()):
        here = f"{path}{key}"
        yield here, shape
        if shape.children:
            yield from _every_field(shape.inside, f"{here}.")
        if shape.item is not None:
            yield from _every_field(shape.item.inside, f"{here}[0].")


def _amounts_in(fields: dict[str, Shape], path: str = ""):
    """Every minor-unit field a fixture declares, at any depth."""
    for key, shape in sorted(fields.items()):
        here = f"{path}{key}"
        if _is_amount(key):
            yield here, shape
        if shape.children:
            yield from _amounts_in(shape.inside, f"{here}.")
        if shape.item is not None and shape.item.children:
            yield from _amounts_in(shape.item.inside, f"{here}[0].")


def test_every_key_the_app_expects_is_a_key_the_server_sends(records):
    """The gate. A rename server-side fails here and nowhere else.

    **At any depth** since Stage 37 (risk R75): a map written inline
    inside a fixture was compared by nothing, and fifty-six of the
    fixtures' fields are a map or a list.
    """
    fixtures = _all_fixtures()
    missing: list[str] = []

    for fixture, reach in COMPARED.items():
        assert fixture in fixtures, f"{fixture} is no longer defined"
        _, fields = fixtures[fixture]

        payload = reach(records)
        assert isinstance(payload, dict), f"{fixture} reaches no object"

        _walk(fixture, fields, payload, missing=missing)

    assert missing == [], (
        "the app reads a field the server does not send — a screen will "
        f"show a default and nothing will say why: {missing}"
    )


def test_fields_the_server_added_are_reported_not_failed(records, capsys):
    """Additive is allowed, and worth seeing.

    Printed rather than asserted: a server that adds a field is behaving
    correctly and an app that ignores it is too. The list is here so that
    *deciding* to ignore one is a thing somebody does on purpose —
    `measured_duration_ms` has been ignorable since Stage 16, and this is
    where that becomes visible.
    """
    fixtures = _all_fixtures()
    unread = {}

    for fixture, reach in COMPARED.items():
        _, fields = fixtures[fixture]
        extra = sorted(set(reach(records)) - set(fields))
        if extra:
            unread[fixture] = extra

    # Not an assertion about the count: an assertion that nothing is
    # hidden. The print is the deliverable.
    print("\nfields the server sends that no fixture mentions:")
    for fixture, keys in sorted(unread.items()):
        print(f"  {fixture}: {', '.join(keys)}")

    assert isinstance(unread, dict)


def test_every_wire_fixture_is_accounted_for():
    """A fixture nobody compares is the one that drifts (gate).

    Thirty-four exist. Each is either compared against a real payload or
    named in `NOT_COMPARED` with the reason it is not — so a thirty-fifth
    cannot arrive unnoticed.
    """
    fixtures = _all_fixtures()
    unaccounted = sorted(
        name
        for name in fixtures
        if name not in COMPARED
        and name not in NOT_COMPARED
        and name not in DELEGATES
    )

    assert unaccounted == [], (
        "a wire fixture nothing holds to the server: compare it in "
        f"COMPARED, or say why not in NOT_COMPARED — {unaccounted}"
    )

    gone = sorted(
        name
        for name in list(COMPARED) + list(NOT_COMPARED)
        if name not in fixtures
    )
    assert gone == [], f"named here and no longer in the app: {gone}"

    # A fixture named **inside** another one — `wireReport.totals` is a
    # `wireTotals(...)` — has nothing to compare at that spot either, and
    # the same question applies: is the fixture it defers to compared?
    # (Stage 37: before this, a nested delegate was invisible, so a
    # fixture reachable only through another one could have gone
    # uncompared with every gate green.)
    nested: set[str] = set()
    for name in COMPARED:
        _walk(name, fixtures[name][1], {}, delegates=nested)

    adrift_inside = sorted(
        f"{one} (named inside a compared fixture)"
        for one in nested
        if one not in COMPARED and one not in NOT_COMPARED
    )
    assert adrift_inside == [], (
        "a fixture is used inside another and compared nowhere: "
        f"{adrift_inside}"
    )

    # A delegating fixture has no shape of its own — `wireExpiryNotice`
    # is a `wireNotice` with particular words in it — so the question it
    # raises is whether the thing it delegates to is compared.
    adrift = sorted(
        f"{name} -> {to}"
        for name, to in DELEGATES.items()
        if to not in COMPARED
    )
    assert adrift == [], (
        "a fixture delegates to one nothing compares, so neither is held "
        f"to the server: {adrift}"
    )


def test_every_type_the_app_expects_is_the_type_the_server_sends(records):
    """The second gate, and R74's answer (Stage 29) — now at any depth.

    Stage 24 compared **names**, which catches a rename and misses a type
    change — and a type change is the quieter failure of the two. A
    renamed field makes the app read `null` and show its empty state; a
    field that turns from `12500` into `"12500"` or `125.0` makes
    `_int(value)` return its fallback, so every screen shows **zero** and
    says nothing is wrong. That is Rule 2 broken at the one boundary
    where nothing was watching it.

    Types come from the fixtures themselves: a literal says what it is,
    and a parameter or a local says what it is in its declaration.
    Stage 37 (risk R75) took the same comparison into the maps and the
    rows inside them, where fifty-six of the fixtures' fields live.
    """
    fixtures = _all_fixtures()
    wrong: list[str] = []
    counted = [0]

    for fixture, reach in COMPARED.items():
        _, fields = fixtures[fixture]
        _walk(fixture, fields, reach(records), wrong=wrong, counted=counted)

    assert wrong == [], (
        "the app reads a field at the wrong type — the value is there and "
        f"the figure will be a default: {wrong}"
    )
    # A gate that compared nothing would pass too.
    assert counted[0] > 300, f"only {counted[0]} values were type-checked"


def test_every_value_this_suite_cannot_type_is_named(records):
    """The honest half of the gate above.

    A field whose type cannot be read is a field this suite does not
    check, and the difference between *not checked* and *looks checked*
    is this table. An expression too clever to read is allowed — it just
    has to be written down.
    """
    fixtures = _all_fixtures()
    unreadable = sorted(
        f"{fixture}.{where}"
        for fixture in COMPARED
        for where, shape in _every_field(fixtures[fixture][1])
        if shape.kind is None
    )

    assert unreadable == sorted(UNTYPED), (
        "a fixture value whose type nothing can read: simplify it, or "
        f"name it in UNTYPED with a reason — {unreadable}"
    )


def test_every_amount_on_the_wire_is_an_integer_number_of_minor_units(records):
    """Rule 2, at the boundary it is stated about (Stage 29).

    > *Integer minor units cross every boundary — storage, domain, JSON,
    > Dart. Never float, never `Decimal`, never a formatted string as the
    > only representation.*

    Two tests checked two fields of one payload each
    (`test_api_transactions.py`, `test_api_reports.py`). This walks every
    payload this suite builds, to any depth, and holds every `*_minor`
    and `*_cents` value in all of them — which is where a `Decimal` that
    serialised itself as a string, or a division that produced a float,
    would appear.
    """
    wrong: list[str] = []
    checked = 0

    for fixture, reach in COMPARED.items():
        for where, value in _amounts(reach(records)):
            if value is None:
                continue  # a month with no records is null, not zero
            checked += 1
            if isinstance(value, bool) or not isinstance(value, int):
                wrong.append(
                    f"{fixture}.{where} is {type(value).__name__} ({value!r})"
                )

    assert wrong == [], f"an amount that is not an integer minor unit: {wrong}"
    assert checked > 20, f"only {checked} amounts were found to check"


def test_no_fixture_spells_an_amount_as_anything_but_an_integer():
    """And the app's side of the same rule, at any depth.

    A fixture is what every repository test is reviewed against, so a
    fixture that spelled `amount_minor` as `'12500'` would teach the next
    person the wrong contract even while the server was right. Checked
    against the fixtures rather than a payload, so it covers the ones no
    payload here reaches — and since Stage 37 it reaches the amounts
    inside a nested map and inside a page's first row.
    """
    wrong: list[str] = []

    for fixture, (_, fields) in sorted(_all_fixtures().items()):
        for where, shape in _amounts_in(fields):
            if shape.kind in (None, "int", "null", "list", "map"):
                # `list` and `map` are the totals-per-currency shapes,
                # whose own amounts are checked one level down.
                continue
            wrong.append(f"{fixture}.{where} is written as {shape.kind}")

    assert wrong == [], (
        "a wire fixture spells an amount as something other than an "
        f"integer, which is Rule 2 written down wrongly: {wrong}"
    )
