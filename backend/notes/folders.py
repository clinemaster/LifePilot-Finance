"""The rules a folder tree has to obey, as functions over a parent map.

No Django — decision D67, and the same reasoning as `wallet/expiry.py`: the
awkward cases here are all *shape*, and shape is better tested as a table
than through a database and three requests.

So every function takes `parent_of`, a mapping of folder id to parent id (or
None for a root). A caller builds it from one query; these decide.

## The cases that matter, and most of them are awkward

- **A folder moved inside itself.** `Work → Work` is the obvious one and the
  one nobody writes by accident. `Work → Projects` where `Projects` is
  already inside `Work` is the same mistake and is easy to make by dragging.
  Both are [would_cycle].
- **A chain that is already broken.** A parent map read from a database that
  somehow holds a cycle must not hang the request that found it. Every walk
  here is bounded by [limits.MAX_FOLDER_DEPTH] + 1 steps and gives up rather
  than looping.
- **A move that makes a deep tree deeper.** Moving a folder moves its whole
  subtree, so the check is not "how deep is this folder" but "how deep would
  its deepest child end up" — [depth_after].
"""

from __future__ import annotations

from collections.abc import Iterable, Mapping

from . import limits

#: What a move or a rename can be refused for. The codes are
#: `src/lifepilot/refusals.py`'s, worded at the edge.
CYCLE = "notes.folder.cycle"
TOO_DEEP = "notes.folder.too_deep"


def normalise_name(name: object) -> str:
    """A folder name as it should be stored.

    Collapses whitespace, because "My  Notes" and "My Notes" are the same
    folder to everybody except a database, and trims — a name that is only
    spaces is an empty name.
    """
    return " ".join(str(name or "").split())[: limits.MAX_FOLDER_NAME]


def ancestors(
    folder_id: int | None, parent_of: Mapping[int, int | None]
) -> list[int]:
    """The ids from [folder_id] up to its root, [folder_id] first.

    Bounded: a map holding a cycle stops at the depth ceiling rather than
    spinning. A caller that needs to know a cycle was found should ask
    [would_cycle] instead, which is the question anybody actually has.
    """
    walked: list[int] = []
    seen: set[int] = set()
    current = folder_id

    # One more step than the deepest legal tree, so a legal tree always
    # finishes and an illegal one always stops.
    for _ in range(limits.MAX_FOLDER_DEPTH + 1):
        if current is None or current in seen:
            break
        walked.append(current)
        seen.add(current)
        current = parent_of.get(current)

    return walked


def depth_of(folder_id: int | None, parent_of: Mapping[int, int | None]) -> int:
    """How many levels down [folder_id] sits. A root is 1; None is 0.

    None is 0 rather than 1 because it is not a folder: it is the absence of
    one, which is where a note with no folder lives.
    """
    return len(ancestors(folder_id, parent_of))


def would_cycle(
    folder_id: int,
    new_parent_id: int | None,
    parent_of: Mapping[int, int | None],
) -> bool:
    """Whether moving [folder_id] under [new_parent_id] eats its own tail.

    True for the obvious case — a folder inside itself — and for the one
    that is easy to do by dragging: moving a folder into one of its own
    descendants.
    """
    if new_parent_id is None:
        # Moving to the root can never cycle: the root is not a folder.
        return False
    if new_parent_id == folder_id:
        return True

    # The new parent is inside the folder being moved if the folder is one
    # of the new parent's ancestors.
    return folder_id in ancestors(new_parent_id, parent_of)


def subtree_height(
    folder_id: int, children_of: Mapping[int | None, Iterable[int]]
) -> int:
    """How many levels [folder_id] carries under it, counting itself as 1.

    A leaf is 1. Bounded like everything else here, so a `children_of` map
    holding a loop returns the ceiling instead of recursing for ever.
    """

    def walk(current: int, remaining: int) -> int:
        if remaining <= 1:
            return 1
        heights = [
            walk(child, remaining - 1) for child in children_of.get(current, ())
        ]
        return 1 + max(heights, default=0)

    return walk(folder_id, limits.MAX_FOLDER_DEPTH + 1)


def depth_after(
    folder_id: int,
    new_parent_id: int | None,
    parent_of: Mapping[int, int | None],
    children_of: Mapping[int | None, Iterable[int]],
) -> int:
    """How deep the tree would be after the move, at its deepest point.

    Moving a folder moves everything under it, which is why this asks about
    the subtree and not about the folder. Moving a three-level branch under
    a six-level parent is what the ceiling is for.
    """
    return depth_of(new_parent_id, parent_of) + subtree_height(
        folder_id, children_of
    )


def refuse_move(
    folder_id: int,
    new_parent_id: int | None,
    parent_of: Mapping[int, int | None],
    children_of: Mapping[int | None, Iterable[int]],
) -> str | None:
    """The code this move should be refused with, or None if it is fine.

    One function so a view asks one question. The order matters: a cycle is
    checked first, because a cycle makes any depth answer meaningless.
    """
    if would_cycle(folder_id, new_parent_id, parent_of):
        return CYCLE
    if depth_after(folder_id, new_parent_id, parent_of, children_of) > (
        limits.MAX_FOLDER_DEPTH
    ):
        return TOO_DEEP
    return None


def refuse_new(
    parent_id: int | None, parent_of: Mapping[int, int | None]
) -> str | None:
    """The same question for a folder that does not exist yet.

    A new folder is a leaf, so only the depth can be wrong.
    """
    if depth_of(parent_id, parent_of) + 1 > limits.MAX_FOLDER_DEPTH:
        return TOO_DEEP
    return None


def path_of(
    folder_id: int | None,
    parent_of: Mapping[int, int | None],
    names: Mapping[int, str],
) -> list[str]:
    """The names from the root down to [folder_id].

    What a client shows as a breadcrumb. Built here rather than in a
    serializer because the walk is the same walk, and a second one would be
    a second place for a cycle to hang.
    """
    return [names.get(found, "") for found in reversed(ancestors(folder_id, parent_of))]
