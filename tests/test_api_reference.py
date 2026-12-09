"""The contract describes what the server serves, and nothing it does not.

Phase 2 Stage 12's acceptance gate, held as a test rather than audited
once. `docs/API_REFERENCE.md` is the only description of this API — there
is no OpenAPI document, no generated client, no schema endpoint — so an
endpoint it omits is an endpoint nobody outside this repository knows
exists, and a path it describes that the server does not serve is worse:
somebody writes a client against it.

## Why a loose match in one direction and a strict one in the other

They are different questions.

*Is every served path described?* Any honest mention counts — a heading, a
table row, a line in a request example, a sentence. So the whole document
is searched for the path's shape.

*Is every described path served?* A sentence that mentions `/withdrawals/`
while explaining the goal endpoints is prose, not a claim that such an
endpoint exists. Only the two forms that **are** claims are checked: a
table row (`| `GET` | `/notes/{id}/` | …`) and a section heading
(`### `GET /api/v1/notes/{id}/``).

## The exemptions say "not yet", on purpose

A contract that says *this does not exist yet* is doing its job, and a
test that forced those sentences out would make the document less useful
rather than more honest. So `PROMISED_NOT_BUILT` holds them — and it is
empty now, because Stage 13 built the two that were in it.
"""

from __future__ import annotations

import pathlib
import re

#: Described as deliberately absent. Each must stay absent *and* keep
#: saying so: if one is built, it moves out of this list and into the
#: table, and the test is what makes somebody do that.
#:
#: **Empty since Stage 13**, which built both of the two that were here —
#: the export and the account deletion — and this test is what noticed
#: that the contract still said they did not exist. The mechanism stays
#: for the next endpoint that is promised before it is written.
PROMISED_NOT_BUILT: set[str] = set()


def reference() -> str:
    root = pathlib.Path(__file__).resolve().parents[1]
    return (root / "docs" / "API_REFERENCE.md").read_text(encoding="utf-8")


def shape(path: str) -> str:
    """One spelling for a path, whatever it was written as.

    Drops the `/api/v1` prefix and any query string, turns every path
    parameter into `{}` — Django's `<int:pk>` and the document's `{id}`
    are the same thing — and settles the trailing slash.
    """
    path = path.split("?")[0].replace("/api/v1", "")
    path = re.sub(r"<[^>]+>", "{}", path)
    path = re.sub(r"\{[^}]*\}", "{}", path)
    stripped = path.strip("/")
    return f"/{stripped}/" if stripped else "/"


def served() -> set[str]:
    from api import urls

    return {shape(str(entry.pattern)) for entry in urls.urlpatterns}


def mentioned_anywhere() -> set[str]:
    """Every path-shaped token in the document, however it was written."""
    found = set()
    for match in re.finditer(r"/api/v1(/[A-Za-z0-9_\-/{}:.]*)", reference()):
        found.add(shape(match.group(1)))
    # Tables drop the prefix, so a bare path counts too.
    for match in re.finditer(r"`(/[A-Za-z0-9_\-/{}]*)`", reference()):
        found.add(shape(match.group(1)))
    return found


def claimed_to_exist() -> set[str]:
    """Only the two forms that assert an endpoint exists."""
    found = set()

    # A table row: | `GET` | `/notes/{id}/` | …
    for match in re.finditer(
        r"^\|\s*`[A-Z]+`\s*\|\s*`([^`]+)`", reference(), re.MULTILINE
    ):
        found.add(shape(match.group(1)))

    # A heading: ### `GET /api/v1/notes/{id}/`
    for match in re.finditer(
        r"^#{2,4}\s+`([A-Z]+ [^`]+)`", reference(), re.MULTILINE
    ):
        for part in match.group(1).split("·"):
            words = part.strip().split()
            if len(words) >= 2 and words[1].startswith("/"):
                found.add(shape(words[1]))

    return found


def test_the_walk_finds_both_sides():
    """Neither half of this file is allowed to quietly find nothing."""
    assert len(served()) >= 60, len(served())
    assert len(claimed_to_exist()) >= 40, len(claimed_to_exist())


def test_every_endpoint_the_server_serves_is_described():
    undocumented = sorted(served() - mentioned_anywhere())

    assert undocumented == [], (
        "These endpoints exist and the contract does not mention them: "
        f"{undocumented}"
    )


def test_nothing_is_described_that_the_server_does_not_serve():
    invented = sorted(claimed_to_exist() - served() - PROMISED_NOT_BUILT)

    assert invented == [], (
        "The contract describes these and the server does not serve them: "
        f"{invented}"
    )


def test_the_not_yet_endpoints_still_say_not_yet():
    """The exemptions are a promise, not a parking space.

    Each is described as absent. If one is built, this fails — which is
    the reminder to move it into the table rather than leaving the
    contract saying it does not exist.
    """
    for path in PROMISED_NOT_BUILT:
        assert path not in served(), f"{path} exists now; document it"
