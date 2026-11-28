"""One connection, for the length of one request.

Connection-per-request is already the pattern everywhere else in this
project and is the right one for SQLite: connections are cheap to open, and
a pool would add contention rather than remove it. WAL and the busy timeout
are set by `db.connect`, so a read from the phone does not block on a write
from the browser.
"""

from __future__ import annotations

from contextlib import contextmanager

from django.conf import settings

from lifepilot import db


@contextmanager
def ledger():
    """The LifePilot database, opened and closed around one unit of work."""
    with db.session(settings.LIFEPILOT_DB) as conn:
        yield conn
