"""Everything one account holds, as one document.

Phase 2 Stage 13, and the first half of strategy §7's data rights. The
second half is deletion, which `retention.purge_account` carries out.

## Why it is here and not in `accounts/`

The same reason `sweeps.py` and `retention.py` are here: it reads the
ledger, `wallet`, `notes`, `meetings`, `jobs` and `audit`, so it cannot
live in any one of them; it is not HTTP, so it does not belong in `api`;
and the engine cannot see Django's tables (Rule 3).

## What is in it, and what is deliberately not

**Every row the account owns.** Transactions, rules, budget plans, goals
and their movements, conversations and their messages, notices and
preferences from the engine's tables; documents, files, OCR text, notes,
folders, tags, recordings, transcripts, minutes and the audit trail from
the ORM's.

**No derived figures.** No report, no budget board, no savings ratio.
Every one of them is computed from the rows that are here (Rule 1), and a
figure written into a file is a figure that goes stale — somebody reading
this next year should get the same answer from it that the server would,
which is only true of the rows.

**No bytes.** A scan and a meeting's audio are named, measured and
checksummed, with the path that serves them, and they are not inlined. A
hundred megabytes of base64 inside a JSON document is a file nothing can
open, and the paths work for as long as the account does.

## What it holds in the clear, exactly

The most sensitive single object this product can produce, and worth being
precise about because the first version of this paragraph was not:

- **every transcript segment and every set of minutes**, which are
  encrypted in their columns (Stage 15) and readable here;
- **the full text of every scan**, through `ocr_payload`, which is
  encrypted in its column (D112) and readable here — and the text of a
  NIDA card *is* the number on it, which is why that column is encrypted
  in the first place;
- **every note body**, which is in the clear in the database anyway (D128,
  so search can work);
- and a document's **number only as the masked last four**, because this
  builds `document_payload` without `reveal`. The header says *"your
  document numbers"*, which is true by way of the OCR text above and not
  true of the field itself — see R68.

So:

- the document says what it is, in both languages, in its own header;
- **the object in the store is sealed** (Stage 17, `sealed.py`), and
  `api.account.AccountExportDownload` opens it for the owner;
- it is reached only by a signed expiring link;
- and the retention policy removes it after a day
  (`LIFEPILOT_RETAIN_EXPORT_HOURS`), which is short on purpose.

## Shapes come from the API where the API has them

`document_payload`, `note_payload`, `recording_payload`,
`minutes_payload` and the rest are the functions the endpoints use, so an
export of a document is the document the API would have served. Where the
engine has no public payload function its dataclasses are dumped as
records instead — an export is a row dump, and inventing a second shape
for a row is how two descriptions of the same thing drift apart.
"""

from __future__ import annotations

import dataclasses
import json
from datetime import date, datetime
from decimal import Decimal
from typing import Any

#: Bumped when the document's shape changes in a way a reader would
#: notice. A reader that does not recognise the version should say so
#: rather than guess.
VERSION = 1

WARNING = {
    "en": (
        "This file contains everything in your LifePilot account, including "
        "your document numbers and the full text of your meetings, in plain "
        "text. Keep it somewhere safe and delete it when you are done."
    ),
    "sw": (
        "Faili hili lina kila kitu kwenye akaunti yako ya LifePilot, "
        "pamoja na namba za hati zako na maandishi yote ya mikutano yako, "
        "kwa maandishi ya wazi. Liweke mahali salama na ulifute ukimaliza."
    ),
}


def _plain(value: Any) -> Any:
    """Whatever JSON cannot hold, as something it can."""
    if isinstance(value, (datetime, date)):
        return value.isoformat()
    if isinstance(value, Decimal):
        # Not a money amount — Rule 2 keeps those integers. This is for a
        # stray value from a row, and `str` keeps every digit where
        # `float` would not.
        return str(value)
    if isinstance(value, (set, frozenset, tuple)):
        return list(value)
    if dataclasses.is_dataclass(value) and not isinstance(value, type):
        return dataclasses.asdict(value)
    return str(value)


def _records(rows) -> list[dict]:
    """A list of engine dataclasses or dicts, as records."""
    out = []
    for row in rows:
        if dataclasses.is_dataclass(row) and not isinstance(row, type):
            out.append(dataclasses.asdict(row))
        elif isinstance(row, dict):
            out.append(dict(row))
        else:
            out.append({"value": _plain(row)})
    return out


#: How many journal entries an export carries: all of them.
#:
#: `position_history` pages for a screen, which is the right default
#: there and the wrong one here -- an export that stopped at fifty would
#: be a copy of part of somebody's books, which is worse than none of it
#: because nothing would say so. The ceiling is a sanity bound rather
#: than a page size, and `ARTEFACT_PLAINTEXT_BYTES` is what actually
#: refuses an account too large to copy.
_ALL_ENTRIES = 1_000_000


# --- the engine's half ----------------------------------------------------


def _finance(conn, *, owner_id: int) -> dict:
    """Every row in the ledger belonging to this account.

    Through the engine's own readers, so this adds no SQL to an interface
    (`CLAUDE.md`: an interface holding SQL is a defect) and inherits every
    scoping rule they already enforce — ownership is a required argument
    on all of them.
    """
    from lifepilot import db, services

    goals = db.list_savings_goals(conn, owner_id=owner_id)
    conversations = db.list_conversations(conn, owner_id=owner_id)

    return {
        "transactions": _records(db.list_transactions(conn, owner_id=owner_id)),
        "categorization_rules": _records(db.list_rules(conn, owner_id=owner_id)),
        "budget_plans": _records(
            db.list_budget_plans(conn, owner_id=owner_id, include_inactive=True)
        ),
        "savings_goals": _records(goals),
        # Release 2 Phase A. Cancelled ones too, unlike a dismissed notice
        # below: a cancelled schedule is the only record of where its
        # transactions came from, which is why cancelling does not delete
        # it, and an export that left it out would hand somebody a ledger
        # full of rows nothing explains.
        "recurring_schedules": _records(
            db.list_recurring_schedules(conn, owner_id=owner_id)
        ),
        # Release 2 Phase E2, and the gate above asked for it before I
        # thought to: these are the only record of what an account's own
        # category *means*. Every row filed under one carries the id
        # `custom:shule`, so an export without this hands somebody a
        # ledger of ids whose words are gone -- R82's shape, which is why
        # that test reads the schema rather than a list.
        "custom_categories": [
            {"id": one.id, "label": one.label, "kind": one.kind}
            for one in db.list_custom_categories(conn, owner_id=owner_id)
        ],
        # Release 2 Phase I. The four that make a financial position, and
        # the books underneath them.
        #
        # `financial_accounts`, `assets` and `liabilities` go out with
        # their **derived** balances, because that is the figure somebody
        # reading their own export is looking for and it is in no column
        # -- `services` sums it from the journal, and an export of the
        # domain rows alone would hand over a list of names with no money
        # beside them.
        #
        # `journal_entries` carries its lines, for the same reason
        # `conversations` carries its messages: a line without its entry
        # is a debit with no date and no reason, and an entry without its
        # lines is a reason with no figures. Strategy §7 promises a copy
        # of what the account holds, and a ledger is only a ledger when
        # both halves are in it.
        "financial_accounts": _records(
            services.list_financial_accounts(
                conn, owner_id=owner_id, include_inactive=True
            )
        ),
        "assets": _records(
            services.list_assets(conn, owner_id=owner_id, include_inactive=True)
        ),
        "liabilities": _records(
            services.list_liabilities(
                conn, owner_id=owner_id, include_inactive=True
            )
        ),
        "ledger_accounts": _records(
            db.list_ledger_accounts(conn, owner_id=owner_id)
        ),
        "journal_entries": _records(
            services.position_history(
                conn, owner_id=owner_id, limit=_ALL_ENTRIES
            )["entries"]
        ),
        # Release 2 Phase J. A rate somebody recorded is a fact they
        # entered, and §8 asks for the rate and its effective date to be
        # recorded -- so a copy of what the account holds has to include
        # them, or a converted figure in the rest of this document could
        # not be checked by the person reading it.
        "exchange_rates": _records(
            db.list_exchange_rates(conn, owner_id=owner_id, limit=_ALL_ENTRIES)
        ),
        # Release 2 Phase K. A statement somebody issued is a document
        # they made, with the figures it said at the time -- so a copy of
        # what the account holds has to include it, and the figures go out
        # as they were stored rather than re-derived, which is the whole
        # point of having kept them.
        "saved_statements": _records(
            services.list_statements(conn, owner_id=owner_id)
        ),
        "goal_movements": [
            {
                "goal_id": goal.id,
                "movements": _records(
                    db.list_goal_movements(conn, goal.id, owner_id=owner_id)
                ),
            }
            for goal in goals
        ],
        "conversations": [
            {
                **dict(conversation),
                "messages": _records(
                    db.list_messages(
                        conn, conversation["id"], owner_id=owner_id
                    )
                ),
            }
            for conversation in conversations
        ],
        # Dismissed notices are left out, because the reader that lists
        # them leaves them out: a notice somebody dismissed is one they
        # said they were done with, and the export is what the product
        # would show them.
        "notifications": _records(
            db.list_notifications(conn, owner_id=owner_id)
        ),
        "notification_settings": db.read_preferences(conn, owner_id=owner_id),
    }


# --- the ORM's half -------------------------------------------------------


def _documents(owner, *, today, language: str) -> tuple[list[dict], list[dict]]:
    """The wallet, and the files it names."""
    from api.documents import document_payload, file_payload, ocr_payload
    from wallet.models import Document, DocumentFile, OcrResult

    rows = []
    files = []

    documents = Document.objects.owned_by(owner).order_by("pk")
    for document in documents:
        stored = list(
            DocumentFile.objects.filter(document=document).order_by("pk")
        )
        payload = document_payload(
            document,
            today=today,
            tongue=language,
            file_count=len(stored),
            byte_size=sum(one.byte_size for one in stored),
        )
        payload["files"] = []
        for one in stored:
            file_row = file_payload(one)
            found = OcrResult.objects.filter(document_file=one).first()
            if found is not None:
                file_row["ocr"] = ocr_payload(found, one)
            payload["files"].append(file_row)
            files.append(
                {
                    "kind": "document_file",
                    "id": one.pk,
                    "content_type": one.content_type,
                    "byte_size": one.byte_size,
                    "checksum_sha256": one.checksum_sha256,
                    "path": f"/api/v1/documents/{document.pk}/files/{one.pk}/download/",
                }
            )
        rows.append(payload)

    return rows, files


def _notes(owner, *, now, today, language: str) -> dict:
    """The notepad, bodies included.

    `body=True`, unlike the list endpoint: a list shows an excerpt because
    a phone cannot hold a thousand bodies, and an export that left them
    out would not be the notes.
    """
    from api.notes_views import folder_payload, note_payload, tag_payload
    from notes.models import Folder, Note, Tag

    folders = list(Folder.objects.owned_by(owner).order_by("pk"))
    notes = list(
        Note.objects.owned_by(owner)
        .select_related("folder")
        .prefetch_related("tags", "attachments__document")
        .order_by("pk")
    )
    tags = list(Tag.objects.owned_by(owner).order_by("pk"))

    names = {folder.pk: folder.name for folder in folders}

    return {
        "folders": [
            folder_payload(
                folder,
                note_counts={},
                child_counts={},
                parent_of={},
                names=names,
            )
            for folder in folders
        ],
        "notes": [
            note_payload(note, now=now, body=True, language=language)
            for note in notes
        ],
        "tags": [tag_payload(tag, counts={}) for tag in tags],
    }


def _meetings(owner, *, language: str) -> tuple[list[dict], list[dict]]:
    """The recorder: a meeting, what was said, what was decided."""
    from api.minutes_views import minutes_payload
    from api.recordings import recording_payload, segment_payload
    from meetings.models import (
        Minutes,
        Recording,
        Transcript,
        TranscriptSegment,
    )

    rows = []
    files = []

    for recording in Recording.objects.owned_by(owner).order_by("pk"):
        transcript = Transcript.objects.filter(recording=recording).first()
        # `owned_by`, because `Minutes` carries an owner of its own
        # (D168) and its manager has no unscoped queryset. The transcript
        # does not: it is reached through the recording, which is already
        # scoped.
        minutes = (
            Minutes.objects.owned_by(owner).filter(recording=recording).first()
        )

        payload = recording_payload(
            recording, transcript=transcript, minutes=minutes
        )
        if transcript is not None:
            payload["segments"] = [
                segment_payload(segment)
                for segment in TranscriptSegment.objects.filter(
                    transcript=transcript
                ).order_by("index")
            ]
        if minutes is not None:
            payload["minutes_full"] = minutes_payload(minutes)
        rows.append(payload)

        if recording.storage_key:
            files.append(
                {
                    "kind": "recording_audio",
                    "id": recording.pk,
                    "content_type": recording.content_type,
                    "byte_size": recording.byte_size,
                    "checksum_sha256": recording.checksum_sha256,
                    "path": f"/api/v1/recordings/{recording.pk}/audio/",
                }
            )

    return rows, files


def _history(owner, *, language: str) -> dict:
    """The job table and the audit trail.

    Both are operational rather than content, and both are the account's:
    *who opened my passport* is the question the trail was built for, and
    an export that omitted it would leave out the only answer.
    """
    from api.jobs_views import payload as job_payload
    from audit import trail
    from jobs.models import ProcessingJob

    return {
        "jobs": [
            job_payload(job, tongue=language)
            for job in ProcessingJob.objects.owned_by(owner).order_by("pk")
        ],
        # The whole trail, not the hundred entries the endpoint pages
        # through: `for_owner`'s default limit is there so a screen does
        # not ask for ten thousand rows, and an export is the one caller
        # that wants them all. Bounded anyway, by the retention policy.
        "activity": [
            {
                "event": entry.event,
                "target_kind": entry.target_kind,
                "target_id": entry.target_id,
                "source_address": entry.source_address,
                "at": entry.at.isoformat(),
            }
            for entry in trail.for_owner(owner.pk, limit=1_000_000)
        ],
    }


# --- the document ---------------------------------------------------------


def build(owner, *, conn, now: datetime, language: str = "en") -> dict:
    """Everything [owner] holds, as one dictionary.

    [conn] is a ledger connection, because half of this is the engine's
    tables and the engine is reached through a connection rather than a
    model. The caller opens it — `export_job` does, in the worker — for
    the same reason `sweep_job` does: a module that opened its own would
    be one that decides where the database is.
    """
    today = now.date()

    account = {
        "id": owner.pk,
        "email": owner.email,
        "display_name": owner.display_name,
        "phone": owner.phone,
        "country": owner.country,
        "preferred_currency": owner.preferred_currency,
        "preferred_language": owner.preferred_language,
        "created_at": owner.created_at.isoformat(),
        "last_seen_at": (
            owner.last_seen_at.isoformat() if owner.last_seen_at else None
        ),
        "deletion_requested_at": (
            owner.deletion_requested_at.isoformat()
            if owner.deletion_requested_at
            else None
        ),
    }

    documents, document_files = _documents(
        owner, today=today, language=language
    )
    meetings, audio = _meetings(owner, language=language)

    return {
        "lifepilot_export": {
            "version": VERSION,
            "created_at": now.isoformat(),
            "account_id": owner.pk,
            "warning": WARNING,
        },
        "account": account,
        "finance": _finance(conn, owner_id=owner.pk),
        "wallet": {"documents": documents},
        "notes": _notes(owner, now=now, today=today, language=language),
        "meetings": {"recordings": meetings},
        "history": _history(owner, language=language),
        # Named, measured, checksummed — and not inlined. See the module
        # docstring on why a hundred megabytes of base64 is not an export.
        "files": [*document_files, *audio],
    }


def rendered(document: dict) -> bytes:
    """The document as one bytes object. **Not what the job writes.**

    Indented, because somebody will open it in a text editor and the
    difference between two megabytes and two and a half is not worth the
    file being unreadable. Sorted keys, so two exports of the same account
    differ only where the data does.

    Kept exactly as it was when Stage 49 made the artefact framed, and
    kept deliberately rather than redefined as `b"".join` over the
    fragments: `tests/test_export_frames.py` holds the two against each
    other, and a one-shot renderer *defined* as the join of the
    fragments would make that test a tautology — which is what it was
    for an hour, until the gate was broken on purpose and did not fail.

    So this stays a plain `json.dumps` and every test that reads an
    export still compares against it.
    """
    return json.dumps(
        document,
        ensure_ascii=False,
        indent=2,
        sort_keys=True,
        default=_plain,
    ).encode("utf-8")


def rendered_fragments(document: dict):
    """The same document, as the pieces `json` writes it in.

    Phase 2 Stage 49, risk **R91**. `json.dumps` is
    `"".join(JSONEncoder.iterencode(...))` — the encoder yields the
    fragments and `dumps` concatenates them — so iterating gives
    **byte-identical** output without ever holding the whole thing.
    `tests/test_export_frames.py` asserts that equality against
    `rendered` rather than trusting it, because "identical" is the only
    thing that makes this safe to put under the artefact: every copy in
    every store would otherwise be subtly not what the renderer every
    other test compares against would have produced.

    The fragments are `str` and not `bytes` on purpose: a frame boundary
    chosen in bytes can fall inside a UTF-8 character, and
    `sealed.seal_frames` encrypts text. See its docstring.

    Keeping `rendered` as the one-shot version matters: every test that
    reads an export compares against it, and the two must not be allowed
    to drift.
    """
    return json.JSONEncoder(
        ensure_ascii=False,
        indent=2,
        sort_keys=True,
        default=_plain,
    ).iterencode(document)
