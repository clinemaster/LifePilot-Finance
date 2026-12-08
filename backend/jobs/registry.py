"""Which function does which kind of work.

Separate from `queue.py` so a feature registers a handler without importing
the queue, and separate from `runner.py` because *what* runs and *where* it
runs are different questions — which is the whole reason the runner is a seam.

## A handler's contract

    @register(Kind.OCR)
    def read_a_document(job: ProcessingJob) -> None:
        ...

It takes the job and returns nothing. Four obligations, and they are the
reason this docstring exists:

**Idempotent.** It may run twice. A worker restarted mid-job leaves a row in
`running` that another worker re-claims, and the second run must not produce
a second OCR result or a second set of minutes. The way to get this right is
to check for the output before producing it, not to hope the first run
finished.

**Owner-scoped.** `job.owner_id` is the account, and every row the handler
touches is reached through `objects.owned_by(...)`. A handler that takes
`job.target_id` and looks it up unscoped is the cross-account leak with a
longer fuse — nothing is watching, and the result is written back into
somebody's records.

**Loud about failure, in a code.** Raise `JobFailed("wallet.ocr.unreadable")`.
The sentence is written at the edge in the reader's language; a handler that
raised a message would be wording a rule itself, which is the one thing
`CLAUDE.md` says no interface may do.

**Quiet about content.** It may log ids, durations and provider names. Never
the text it extracted, never a filename, never a title.
"""

from __future__ import annotations

from collections.abc import Callable
from typing import TYPE_CHECKING

from lifepilot import refusals

if TYPE_CHECKING:  # pragma: no cover - typing only
    from .models import ProcessingJob

Handler = Callable[["ProcessingJob"], None]


class JobFailed(Exception):
    """This job cannot be done, and here is the code that says why.

    Carries a refusal code rather than a sentence, like every other refusal
    in this product: the handler knows what went wrong and has no idea who
    is reading or in which language.
    """

    def __init__(self, code: str, /, **params: object) -> None:
        self.code = code
        self.params = params
        self.message = refusals.written(code, refusals.ENGLISH, **params)
        super().__init__(self.message)


class UnknownKind(Exception):
    """A kind with no handler.

    Not a `JobFailed`: a job that cannot be run is a programming mistake
    rather than a failure of the work, and it is refused when it is asked
    for rather than stored and failed later.
    """


#: kind -> the function that does it.
#:
#: Empty in Stage 1, and that is the honest state: the first handler is OCR
#: in Stage 3. A kind with no entry here cannot be enqueued, so nothing
#: lands in the table that nothing can do.
HANDLERS: dict[str, Handler] = {}


def register(kind: str) -> Callable[[Handler], Handler]:
    """Declare the handler for [kind]. Used as a decorator.

    Refuses a second registration for the same kind rather than replacing
    it. Two handlers for one kind means two imports disagree about what the
    work is, and the one that wins depends on import order — which is the
    kind of bug that behaves differently under a test runner than under a
    server.
    """

    def claim(handler: Handler) -> Handler:
        existing = HANDLERS.get(str(kind))
        if existing is not None and existing is not handler:
            raise UnknownKind(
                f"{kind} already has a handler: {existing.__module__}."
                f"{existing.__qualname__}"
            )
        HANDLERS[str(kind)] = handler
        return handler

    return claim


def handler_for(kind: str) -> Handler:
    """The function that does [kind], or `UnknownKind`."""
    found = HANDLERS.get(str(kind))
    if found is None:
        raise UnknownKind(f"no handler is registered for {kind!r}")
    return found


def is_handled(kind: str) -> bool:
    return str(kind) in HANDLERS
