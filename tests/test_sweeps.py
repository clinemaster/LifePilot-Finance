"""Expiries and note reminders, as notices.

Phase 2 Stage 8. Two features that have been collecting dates since
Stages 2 and 6 finally say something about them, and decision **D68**
says they say it through the notification pipeline that already exists
rather than through anything new.

Three layers, tested in that order:

1. **The sentence and the key** (`lifepilot.notifications`) — pure, no
   database, no Django. What gets said, and what makes saying it twice
   impossible.
2. **The sweep** (`lifepilot_api.sweeps`) — which rows are worth looking
   at, which notice each one produces, and what gets marked afterwards.
3. **The ways it runs** — a job for the worker, a management command for
   a timer, and the sync endpoint for the app.

The property that matters more than any individual assertion is the one
the module was built around: *a notice appears once and not twice*, no
matter how many of those three ways fire.
"""

from __future__ import annotations

from datetime import date as Date
from datetime import datetime, timedelta, timezone as tz

import pytest

from lifepilot import db, notifications, services


TODAY = Date(2026, 11, 29)
NOW = datetime(2026, 11, 29, 9, 30, tzinfo=tz.utc)


# --- the sentence and the key --------------------------------------------
#
# No fixture, no database, no Django: these are functions of their
# arguments, which is the whole reason they are in the engine and the
# table-reading is not.


class TestWhatAnExpiryNoticeSays:
    """The figure comes from the server; nothing here subtracts dates."""

    def test_a_document_running_out_says_how_long_is_left(self):
        notice = notifications.document_expiry_notice(
            document_id=7, title="Passport", kind="passport", days=14
        )

        assert "14 days" in notice.body
        assert notice.params["days"] == 14
        assert notice.kind == notifications.DOCUMENT_EXPIRY
        assert notice.target == "documents"
        assert notice.target_id == "7"

    def test_tomorrow_is_not_in_one_days(self):
        notice = notifications.document_expiry_notice(
            document_id=7, title="Licence", kind="driving_licence", days=1
        )

        assert "tomorrow" in notice.body
        assert "1 days" not in notice.body

    def test_today_says_today(self):
        notice = notifications.document_expiry_notice(
            document_id=7, title="Licence", kind="driving_licence", days=0
        )

        assert "today" in notice.title
        assert "today" in notice.body

    def test_a_document_that_has_gone_says_so_in_the_past(self):
        notice = notifications.document_expiry_notice(
            document_id=7, title="Licence", kind="driving_licence", days=-3
        )

        assert "expired" in notice.title
        assert "3 days ago" in notice.body
        # The figure travels as a magnitude; the state is in the key.
        assert notice.params["days"] == 3

    def test_yesterday_is_not_one_days_ago(self):
        notice = notifications.document_expiry_notice(
            document_id=7, title="Licence", kind="driving_licence", days=-1
        )

        assert "yesterday" in notice.body

    def test_the_kind_travels_so_the_app_can_use_its_own_word(self):
        """`kind` is an id, not a label.

        The app has both languages' words for the nine kinds already
        (`document_kind_labels.dart`), so sending the id lets a Kiswahili
        reader see *leseni ya udereva* without the server guessing which
        language the inbox will be read in. That is `NOTIFICATIONS.md` §5:
        the server stores the shape, the app writes the words.
        """
        notice = notifications.document_expiry_notice(
            document_id=7, title="My licence", kind="driving_licence", days=5
        )

        assert notice.params["kind"] == "driving_licence"
        assert notice.template == notifications.DOCUMENT_EXPIRING

    def test_no_date_is_nothing_to_say(self):
        assert (
            notifications.document_expiry_notice(
                document_id=7, title="Receipt", kind="other", days=None
            )
            is None
        )


class TestTheKeyIsTheState:
    """Not the day count — which is what stops thirty notices."""

    @staticmethod
    def key_at(days):
        return notifications.document_expiry_notice(
            document_id=7, title="Passport", kind="passport", days=days
        ).key

    def test_every_day_inside_the_window_is_the_same_notice(self):
        assert self.key_at(30) == self.key_at(29) == self.key_at(1)

    def test_and_expiring_is_a_different_notice_from_expired(self):
        assert self.key_at(1) != self.key_at(-1)

    def test_two_documents_are_never_the_same_notice(self):
        other = notifications.document_expiry_notice(
            document_id=8, title="Passport", kind="passport", days=30
        )

        assert other.key != self.key_at(30)


class TestTheLockScreenStillSaysNothing:
    """The quiet wording is why `quiet_title` exists at all.

    A document's title is *"Amina's passport"* and a note's is whatever
    somebody wrote at the top of their own writing. Both are exactly the
    case `TestTheLockScreenIsPrivateByDefault` was written for in Stage 0,
    and both arrive with the title dropped.
    """

    def test_an_expiry_notice_does_not_name_the_document_quietly(self):
        notice = notifications.document_expiry_notice(
            document_id=7, title="Amina's passport", kind="passport", days=10
        )

        assert "Amina" in notice.title
        assert "Amina" not in notice.quiet_title
        assert "Amina" not in notice.quiet_body
        assert "passport" not in notice.quiet_title.lower()

    def test_a_note_reminder_does_not_name_the_note_quietly(self):
        notice = notifications.note_reminder_notice(
            note_id=3, title="Call the clinic back", at="2026-11-29T09:00:00"
        )

        assert "clinic" in notice.title
        assert "clinic" not in notice.quiet_title
        assert "clinic" not in notice.quiet_body


class TestWhatANoteReminderSays:
    def test_it_is_keyed_on_the_moment_that_was_asked_for(self):
        """So moving a reminder makes a new notice and sweeping twice makes
        none."""
        first = notifications.note_reminder_notice(
            note_id=3, title="Call back", at="2026-11-29T09:00:00"
        )
        again = notifications.note_reminder_notice(
            note_id=3, title="Call back", at="2026-11-29T09:00:00"
        )
        moved = notifications.note_reminder_notice(
            note_id=3, title="Call back", at="2026-11-30T09:00:00"
        )

        assert first.key == again.key
        assert moved.key != first.key

    def test_a_note_with_no_title_still_has_something_to_be_called(self):
        notice = notifications.note_reminder_notice(
            note_id=3, title="   ", at="2026-11-29T09:00:00"
        )

        assert notice.title.strip()
        assert notice.target == "notes"
        assert notice.template == notifications.NOTE_REMINDER_DUE


def test_both_new_kinds_have_a_channel_a_target_and_a_template():
    """The three maps a notice is looked up in.

    A kind missing from one of them is a `KeyError` at the moment somebody
    has something to be told, which is the worst time to find out.
    """
    for kind in (notifications.DOCUMENT_EXPIRY, notifications.NOTE_REMINDER):
        assert kind in notifications.KINDS
        assert notifications.CHANNELS[kind] in notifications.ALL_CHANNELS
        assert notifications.TARGETS[kind]

    for template in (
        notifications.DOCUMENT_EXPIRING,
        notifications.DOCUMENT_EXPIRED,
        notifications.NOTE_REMINDER_DUE,
    ):
        assert template in notifications.TEMPLATES


def test_both_new_channels_are_on_by_default():
    """Unlike the two reminder channels, which are off.

    The difference is who is asking whom. A transaction reminder is the app
    asking the user to come and do some bookkeeping; an expiring passport
    is the user's own earlier request being answered. Somebody who filed a
    document with an expiry date and a reminder window has already said
    they want to hear about it, and defaulting that off would mean the
    feature does nothing until a settings screen is found.
    """
    defaults = notifications.DEFAULT_CHANNELS

    assert defaults["document_expiry"] is True
    assert defaults["note_reminders"] is True


# --- the sweep ------------------------------------------------------------


@pytest.fixture
def owner(ledger_path):
    from django.contrib.auth import get_user_model

    return get_user_model().objects.create_user(email="amina.hassan@gmail.com")


@pytest.fixture
def stranger(ledger_path):
    from django.contrib.auth import get_user_model

    return get_user_model().objects.create_user(email="juma.said@gmail.com")


@pytest.fixture
def sweeps():
    from lifepilot_api import sweeps as module

    return module


def a_document(owner, *, expires_in=None, window=30, title="Passport", **extra):
    """One document, optionally [expires_in] days from `TODAY`."""
    from wallet.models import Document

    return Document.objects.create_for(
        owner,
        kind="passport",
        title=title,
        expires_on=None if expires_in is None else TODAY + timedelta(days=expires_in),
        remind_days_before=window,
        **extra,
    )


def a_note(owner, *, remind_in=None, title="Call the clinic", **extra):
    """One note, optionally reminding [remind_in] hours from `NOW`."""
    from notes.models import Note

    return Note.objects.create_for(
        owner,
        title=title,
        body="Ask about the results.",
        remind_at=None if remind_in is None else NOW + timedelta(hours=remind_in),
        **extra,
    )


class TestWhichDocumentsAreWorthMentioning:
    def test_one_inside_its_own_window_is(self, owner, sweeps):
        a_document(owner, expires_in=10, window=30)

        [notice] = list(sweeps.documents_due(owner, today=TODAY))

        assert notice.kind == notifications.DOCUMENT_EXPIRY
        assert notice.params["days"] == 10

    def test_one_that_has_expired_is(self, owner, sweeps):
        a_document(owner, expires_in=-2)

        [notice] = list(sweeps.documents_due(owner, today=TODAY))

        assert "expired" in notice.title

    def test_one_still_comfortably_valid_is_not(self, owner, sweeps):
        a_document(owner, expires_in=200, window=30)

        assert list(sweeps.documents_due(owner, today=TODAY)) == []

    def test_the_window_is_the_document_s_own(self, owner, sweeps):
        """Which is why the query cannot filter on one date.

        Two documents the same distance out, one of which is news and one
        of which is not. A sweep that compared both against a single
        threshold would be holding a second copy of `expiry.state_of`, and
        the user would see a badge and a notice disagreeing.
        """
        a_document(owner, expires_in=60, window=7, title="Licence")
        a_document(owner, expires_in=60, window=365, title="Passport")

        titles = {
            notice.params["title"]
            for notice in sweeps.documents_due(owner, today=TODAY)
        }

        assert titles == {"Passport"}

    def test_a_document_with_no_expiry_date_is_not(self, owner, sweeps):
        a_document(owner, expires_in=None)

        assert list(sweeps.documents_due(owner, today=TODAY)) == []

    def test_a_deleted_document_is_not(self, owner, sweeps):
        from django.utils import timezone

        a_document(owner, expires_in=5, deleted_at=timezone.now())

        assert list(sweeps.documents_due(owner, today=TODAY)) == []

    def test_somebody_else_s_document_is_never(self, owner, stranger, sweeps):
        a_document(stranger, expires_in=5)

        assert list(sweeps.documents_due(owner, today=TODAY)) == []

    def test_a_sweep_is_bounded(self, owner, sweeps, monkeypatch):
        """A loop that would write five hundred notices is a bug, and a
        notice storm is the worst possible way to find out."""
        monkeypatch.setattr(sweeps, "LIMIT", 3)
        for day in range(6):
            a_document(owner, expires_in=day, title=f"Card {day}")

        assert len(list(sweeps.documents_due(owner, today=TODAY))) == 3


class TestWhichNotesAreDue:
    def test_a_reminder_that_has_arrived_is(self, owner, sweeps):
        a_note(owner, remind_in=-1)

        [(note, notice)] = list(sweeps.notes_due(owner, now=NOW))

        assert notice.kind == notifications.NOTE_REMINDER
        assert notice.target_id == str(note.pk)

    def test_a_reminder_still_to_come_is_not(self, owner, sweeps):
        a_note(owner, remind_in=4)

        assert list(sweeps.notes_due(owner, now=NOW)) == []

    def test_a_note_with_no_reminder_is_not(self, owner, sweeps):
        a_note(owner, remind_in=None)

        assert list(sweeps.notes_due(owner, now=NOW)) == []

    def test_one_already_reminded_is_not(self, owner, sweeps):
        a_note(owner, remind_in=-1, reminded_at=NOW)

        assert list(sweeps.notes_due(owner, now=NOW)) == []

    def test_a_deleted_note_is_not(self, owner, sweeps):
        from django.utils import timezone

        a_note(owner, remind_in=-1, deleted_at=timezone.now())

        assert list(sweeps.notes_due(owner, now=NOW)) == []

    def test_somebody_else_s_note_is_never(self, owner, stranger, sweeps):
        a_note(stranger, remind_in=-1)

        assert list(sweeps.notes_due(owner, now=NOW)) == []

    def test_an_untitled_note_is_called_by_its_opening_words(
        self, owner, sweeps
    ):
        a_note(owner, remind_in=-1, title="")

        [(_, notice)] = list(sweeps.notes_due(owner, now=NOW))

        assert notice.title.strip()

    def test_the_stand_in_for_a_missing_title_is_the_note_s_own_words(
        self, owner, sweeps
    ):
        """The same chain the app already uses on screen.

        `Note.heading` in the app is title, then the excerpt, then the
        word *Untitled*. The first two are the user's own writing and
        travel as written; only the third is a word, and the server never
        has to send it, because a note empty in both fields is one the
        API refuses.
        """
        a_note(owner, remind_in=-1, title="")

        [(_, notice)] = list(sweeps.notes_due(owner, now=NOW))

        assert notice.params["title"].startswith("Ask about")


class TestRunningIt:
    def test_it_writes_both_kinds(self, owner, ledger, sweeps):
        a_document(owner, expires_in=9)
        a_note(owner, remind_in=-1)

        written = sweeps.run(ledger, owner, today=TODAY, now=NOW)

        assert {row["kind"] for row in written} == {
            notifications.DOCUMENT_EXPIRY,
            notifications.NOTE_REMINDER,
        }

    def test_the_second_run_writes_nothing(self, owner, ledger, sweeps):
        """The property this whole stage turns on.

        A nightly job, an app opening, and an operator running the command
        by hand all do the same work, so *once* cannot be a matter of only
        sweeping once.
        """
        a_document(owner, expires_in=9)
        a_note(owner, remind_in=-1)

        first = sweeps.run(ledger, owner, today=TODAY, now=NOW)
        again = sweeps.run(ledger, owner, today=TODAY, now=NOW)

        assert len(first) == 2
        assert again == []

    def test_crossing_into_expired_is_worth_saying(self, owner, ledger, sweeps):
        """The one case where a document speaks twice, deliberately."""
        document = a_document(owner, expires_in=1)

        inside = sweeps.run(ledger, owner, today=TODAY, now=NOW)
        passed = sweeps.run(
            ledger, owner, today=TODAY + timedelta(days=5), now=NOW
        )

        assert len(inside) == 1
        assert len(passed) == 1
        assert str(document.pk) == passed[0]["target_id"]
        assert "expired" in passed[0]["title"]

    def test_a_note_that_goes_out_is_marked(self, owner, ledger, sweeps):
        from notes.models import Note

        note = a_note(owner, remind_in=-1)

        sweeps.run(ledger, owner, today=TODAY, now=NOW)

        assert Note.across_accounts.get(pk=note.pk).reminded_at == NOW

    def test_a_note_whose_channel_is_off_is_not_marked(
        self, owner, ledger, sweeps
    ):
        """Because it has not gone out, and the switch may come back on.

        Marking it regardless would be the quietest possible data loss: a
        reminder somebody set, silently consumed by a sweep that was never
        allowed to say anything about it.
        """
        from notes.models import Note

        services.save_notification_preferences(
            ledger, channels={"note_reminders": False}, owner_id=owner.pk
        )
        note = a_note(owner, remind_in=-1)

        assert sweeps.run(ledger, owner, today=TODAY, now=NOW) == []
        assert Note.across_accounts.get(pk=note.pk).reminded_at is None

    def test_a_switched_off_expiry_channel_writes_nothing(
        self, owner, ledger, sweeps
    ):
        services.save_notification_preferences(
            ledger, channels={"document_expiry": False}, owner_id=owner.pk
        )
        a_document(owner, expires_in=9)

        assert sweeps.run(ledger, owner, today=TODAY, now=NOW) == []

    def test_nothing_due_writes_nothing(self, owner, ledger, sweeps):
        a_document(owner, expires_in=400, window=30)
        a_note(owner, remind_in=12)

        assert sweeps.run(ledger, owner, today=TODAY, now=NOW) == []

    def test_a_sweep_writes_into_the_sweeper_s_own_inbox_only(
        self, owner, stranger, ledger, sweeps
    ):
        a_document(stranger, expires_in=3)

        assert sweeps.run(ledger, owner, today=TODAY, now=NOW) == []
        assert db.count_notifications(ledger, owner_id=stranger.pk) == 0


class TestWhoNeedsSweeping:
    def test_an_account_with_an_expiring_document_does(self, owner, sweeps):
        a_document(owner, expires_in=5)

        assert sweeps.accounts_with_anything_due(today=TODAY, now=NOW) == [
            owner.pk
        ]

    def test_an_account_with_a_due_reminder_does(self, owner, sweeps):
        a_note(owner, remind_in=-2)

        assert sweeps.accounts_with_anything_due(today=TODAY, now=NOW) == [
            owner.pk
        ]

    def test_an_account_with_nothing_does_not(self, owner, sweeps):
        a_document(owner, expires_in=None)
        a_note(owner, remind_in=None)

        assert sweeps.accounts_with_anything_due(today=TODAY, now=NOW) == []

    def test_it_asks_once_for_each_account_and_not_once_per_row(
        self, owner, stranger, sweeps
    ):
        for day in range(4):
            a_document(owner, expires_in=day)
        a_note(stranger, remind_in=-1)

        due = sweeps.accounts_with_anything_due(today=TODAY, now=NOW)

        assert due == sorted([owner.pk, stranger.pk])

    def test_a_document_outside_every_window_is_still_asked_about(
        self, owner, sweeps
    ):
        """The coarse query is deliberately coarser than the decision.

        It bounds the work with the longest window the product allows and
        leaves the per-document answer to `expiry.state_of`, so this names
        an account whose sweep will then write nothing. That is the right
        way round: the alternative is a copy of the rule in a `WHERE`
        clause.
        """
        a_document(owner, expires_in=400, window=7)

        assert sweeps.accounts_with_anything_due(today=TODAY, now=NOW) == [
            owner.pk
        ]


# --- the ways it runs -----------------------------------------------------


class TestTheJob:
    def test_the_sweep_kind_has_a_handler_now(self):
        from jobs.models import Kind
        from jobs.registry import is_handled

        assert is_handled(Kind.SWEEP)

    def test_running_the_job_writes_the_notices(self, owner, ledger):
        from jobs import queue
        from jobs.models import Kind, State

        a_document(owner, expires_in=9)

        job = queue.enqueue(owner=owner, kind=Kind.SWEEP, start=False)
        ended = queue.execute(job.pk)

        assert ended.state == State.SUCCEEDED
        assert db.count_notifications(ledger, owner_id=owner.pk) == 1

    def test_running_it_twice_writes_one_notice(self, owner, ledger):
        from jobs import queue
        from jobs.models import Kind

        a_document(owner, expires_in=9)

        first = queue.enqueue(
            owner=owner, kind=Kind.SWEEP, idempotency_key="a", start=False
        )
        second = queue.enqueue(
            owner=owner, kind=Kind.SWEEP, idempotency_key="b", start=False
        )
        queue.execute(first.pk)
        queue.execute(second.pk)

        assert db.count_notifications(ledger, owner_id=owner.pk) == 1

    def test_a_job_for_an_account_that_no_longer_exists_is_not_a_failure(
        self, owner, ledger
    ):
        """The work is moot, and nothing is wrong.

        A failing job retries and then sits in `failed` where somebody
        eventually looks at it; a deleted account is not something to look
        at.
        """
        from jobs import queue
        from jobs.models import Kind, State

        job = queue.enqueue(owner=owner, kind=Kind.SWEEP, start=False)
        job_id = job.pk
        owner.delete()

        ended = queue.execute(job_id)

        assert ended is None or ended.state == State.SUCCEEDED

    def test_the_job_logs_a_count_and_not_a_title(self, owner, ledger, caplog):
        import logging

        from jobs import queue
        from jobs.models import Kind

        a_document(owner, expires_in=9, title="Amina's passport")

        with caplog.at_level(logging.INFO):
            job = queue.enqueue(owner=owner, kind=Kind.SWEEP, start=False)
            queue.execute(job.pk)

        assert "Amina" not in caplog.text
        assert "passport" not in caplog.text


class TestTheCommand:
    @staticmethod
    def run(**options):
        from io import StringIO

        from django.core.management import call_command

        out = StringIO()
        call_command("sweep_reminders", stdout=out, **options)
        return out.getvalue()

    def test_it_queues_one_sweep_for_an_account_with_something_due(
        self, owner, ledger
    ):
        from jobs.models import Kind, ProcessingJob

        a_document(owner, expires_in=5)

        self.run()

        [job] = list(ProcessingJob.across_accounts.all())
        assert job.kind == Kind.SWEEP
        assert job.owner_id == owner.pk

    def test_it_queues_nothing_for_an_account_with_nothing_due(
        self, owner, ledger
    ):
        from jobs.models import ProcessingJob

        a_document(owner, expires_in=None)

        assert "Nothing due" in self.run()
        assert ProcessingJob.across_accounts.count() == 0

    def test_running_it_twice_in_a_day_queues_one_sweep(self, owner, ledger):
        from jobs.models import ProcessingJob

        a_document(owner, expires_in=5)

        self.run()
        self.run()

        assert ProcessingJob.across_accounts.count() == 1

    def test_a_dry_run_queues_nothing(self, owner, ledger):
        from jobs.models import ProcessingJob

        a_document(owner, expires_in=5)

        report = self.run(dry_run=True)

        assert "queued nothing" in report
        assert ProcessingJob.across_accounts.count() == 0

    def test_it_queues_without_running_by_default(self, owner, ledger):
        """So that a command whose only job is writing rows cannot be the
        thing that was slow, and `run_jobs` stays the one place work
        happens."""
        from jobs.models import ProcessingJob, State

        a_document(owner, expires_in=5)

        self.run()

        [job] = list(ProcessingJob.across_accounts.all())
        assert job.state == State.QUEUED
        assert db.count_notifications(ledger, owner_id=owner.pk) == 0

    def test_and_does_the_work_when_asked_to(self, owner, ledger):
        a_document(owner, expires_in=5)

        self.run(run=True)

        assert db.count_notifications(ledger, owner_id=owner.pk) == 1

    def test_it_sweeps_each_account_separately(
        self, owner, stranger, ledger
    ):
        a_document(owner, expires_in=5, title="Amina's passport")
        a_document(stranger, expires_in=5, title="Juma's licence")

        self.run(run=True)

        for account in (owner, stranger):
            assert db.count_notifications(ledger, owner_id=account.pk) == 1

    def test_the_command_logs_no_titles(self, owner, ledger):
        a_document(owner, expires_in=5, title="Amina's passport")

        report = self.run(run=True)

        assert "Amina" not in report
        assert "passport" not in report
