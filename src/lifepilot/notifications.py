"""Telling someone something about their money, once.

## The hard part is not sending; it is not sending again

A budget crossing 75% is a fact about a month, not an event that
happens whenever anyone looks. The same read runs on every sync, so the
whole design is built around a **key** — one string naming the account's
situation exactly — and a table that refuses a second row for a key it
already holds.

`budget:food:2026-11:approaching` is that key. Spending more food money
does not produce a second notice; crossing the next threshold produces a
different key, which is a different thing worth saying.

## Nothing is invented and nothing is scolding

A notice is only written when the figures behind it are real: a budget
that exists, a goal that exists, a month with records in it. The wording
says what happened and what is left, never what the user should have
done. "You have used 90% of your Food budget" is a fact; "you are
overspending again" is a judgement nobody asked this app for.

## Privacy

Every notice carries two forms of its own text: the plain one, and a
quiet one that names no figures. Which is shown is the user's choice,
and the quiet one is what a lock screen gets when they ask for it.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from datetime import date as Date

from . import budgets as plans
from . import categories as catalogue
from . import refusals
from .money import percent as _percent

# --- what a notice can be about -------------------------------------------

BUDGET = "budget"
SAVINGS_MILESTONE = "savings_milestone"
MONTHLY_SUMMARY = "monthly_summary"
BUDGET_PERIOD = "budget_period"
TRANSACTION_REMINDER = "transaction_reminder"
SAVINGS_REMINDER = "savings_reminder"

#: A document that is running out of time. Phase 2 Stage 8, decision D68:
#: *through the existing notification pipeline as new templates*, because
#: an expiring licence is the same shape of problem as a budget crossing a
#: threshold — something true about the account that is worth one sentence.
DOCUMENT_EXPIRY = "document_expiry"

#: A reminder somebody set on a note. The phone has already rung for it
#: (decision D138); this is the record in the inbox.
NOTE_REMINDER = "note_reminder"

#: A schedule recorded something. Release 2 Phase D2.
#:
#: The only notice in this product about a row the **product** wrote. Every
#: other one says something has become true about records the user made; this
#: one says the ledger changed without them touching it, which is exactly the
#: thing to tell somebody about.
RECURRING_GENERATED = "recurring_generated"

KINDS = (
    BUDGET,
    SAVINGS_MILESTONE,
    MONTHLY_SUMMARY,
    BUDGET_PERIOD,
    TRANSACTION_REMINDER,
    SAVINGS_REMINDER,
    DOCUMENT_EXPIRY,
    NOTE_REMINDER,
    RECURRING_GENERATED,
)

#: Which preference switch governs each kind. A notice whose channel is
#: off is never written, not written-and-hidden: an inbox that fills up
#: with things the user said they did not want is the same intrusion by
#: a quieter route.
CHANNELS = {
    BUDGET: "budget_alerts",
    SAVINGS_MILESTONE: "savings_milestones",
    MONTHLY_SUMMARY: "monthly_summary",
    BUDGET_PERIOD: "budget_alerts",
    TRANSACTION_REMINDER: "transaction_reminders",
    SAVINGS_REMINDER: "savings_reminders",
    DOCUMENT_EXPIRY: "document_expiry",
    NOTE_REMINDER: "note_reminders",
    RECURRING_GENERATED: "recurring_generated",
}

ALL_CHANNELS = (
    "budget_alerts",
    "savings_milestones",
    "savings_reminders",
    "transaction_reminders",
    "monthly_summary",
    # Phase 2 Stage 8, stored by schema v11.
    "document_expiry",
    "note_reminders",
    # Release 2 Phase D2, stored by schema v14.
    "recurring_generated",
)

#: What a fresh account starts with. The two that act on the user's own
#: money are on; the rest are not. An app that arrives shouting is an
#: app whose notifications get turned off wholesale in the first week.
DEFAULT_CHANNELS = {
    "budget_alerts": True,
    "savings_milestones": True,
    "savings_reminders": False,
    "transaction_reminders": False,
    "monthly_summary": False,
    # Both **on**, which is the opposite of the two above them and worth
    # the sentence: a nudge to record a transaction is the app asking for
    # something, and these two are the app answering. A licence that
    # expires costs somebody a morning at a government office, and a note
    # reminder was explicitly asked for — switching it off by default
    # would be ignoring a request the user had already made.
    "document_expiry": True,
    "note_reminders": True,
    # **On**, for the same reason those two are: this is the app
    # answering rather than asking. A transaction appeared in somebody's
    # ledger that they did not type, and defaulting that to silence would
    # mean the product changing their records without telling them.
    "recurring_generated": True,
}

#: Where tapping a notice should land.
TARGETS = {
    BUDGET: "budgets",
    BUDGET_PERIOD: "budgets",
    SAVINGS_MILESTONE: "savings",
    SAVINGS_REMINDER: "savings",
    MONTHLY_SUMMARY: "reports",
    TRANSACTION_REMINDER: "transactions",
    DOCUMENT_EXPIRY: "documents",
    NOTE_REMINDER: "notes",
    # The rows themselves, not the schedule that wrote them: the thing to
    # do with this notice is look at what was recorded, and confirm it if
    # it needs confirming.
    RECURRING_GENERATED: "transactions",
}


class InvalidPreference(refusals.Refused):
    """A preference that cannot be stored, with the field to blame."""


# --- thresholds, in one place --------------------------------------------

#: The budget levels worth saying something about.
#:
#: The same numbers `lifepilot.budgets` uses to colour a bar, because a
#: notice that disagrees with the screen it links to is worse than no
#: notice. Changing them here changes both.
BUDGET_THRESHOLDS = (
    (plans.APPROACHING, plans.STANDARD.approaching),
    (plans.NEAR_LIMIT, plans.STANDARD.near_limit),
    (plans.OVER, plans.STANDARD.over),
)

#: How far along a goal is worth remarking on. Quarters, because a
#: milestone at every ten percent is ten interruptions for one goal.
SAVINGS_MILESTONES = (0.25, 0.50, 0.75, 1.00)


def budget_level(ratio: float) -> str | None:
    """The highest threshold [ratio] has reached, or None below them all.

    Above 100% returns `over` rather than a new level per overspend:
    someone who has passed a limit is told once, and the amount by which
    they passed it changes on the screen, not in their notifications.
    """
    reached = None
    for name, at in BUDGET_THRESHOLDS:
        if ratio >= at:
            reached = name
    return reached


def milestone_reached(ratio: float) -> float | None:
    """The highest savings milestone [ratio] has reached, or None."""
    reached = None
    for milestone in SAVINGS_MILESTONES:
        if ratio >= milestone:
            reached = milestone
    return reached


# --- a notice -------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class Notice:
    """One thing worth telling someone, once."""

    #: What makes this notice the same notice. Two reads of the same
    #: situation produce the same key, and the second is dropped.
    key: str

    kind: str
    title: str
    body: str

    #: The same message with every figure taken out, for a lock screen
    #: when the user has asked for that.
    quiet_title: str
    quiet_body: str

    #: Where tapping it should land, and which row to open.
    target: str = ""
    target_id: str = ""

    #: Which sentence this is, and what it is about.
    #:
    #: The app writes the words from these, in whichever language the
    #: reader is in today — which is not necessarily the one in force
    #: when the row was written. [title] and [body] stay as the English
    #: form, for a client with no translations of its own.
    template: str = ""
    params: dict = field(default_factory=dict)

    @property
    def channel(self) -> str:
        return CHANNELS[self.kind]


# --- the shapes a sentence can take ---------------------------------------
#
# One id per sentence shape, paired with the parts it needs. The app has
# a string for each, so adding a shape here means adding one there — and
# an id the app does not know falls back to the English sentence rather
# than to nothing.

BUDGET_OVER = "budget_over"
BUDGET_PAST = "budget_past"
BUDGET_NEAR = "budget_near"
BUDGET_APPROACHING = "budget_approaching"
SAVINGS_COMPLETE = "savings_complete"
SAVINGS_PROGRESS = "savings_progress"
SUMMARY_PLAIN = "summary_plain"
SUMMARY_WITH_TOP = "summary_with_top"
PERIOD_BUDGETS = "period_budgets"

#: Phase 2 Stage 8. Three sentences the app has its own words for.
DOCUMENT_EXPIRING = "document_expiring"
DOCUMENT_EXPIRED = "document_expired"
NOTE_REMINDER_DUE = "note_reminder_due"

#: Release 2 Phase D2. Two shapes, and the difference between them is
#: whether the reader has to do anything.
#:
#: A schedule the owner called reliable writes records of money that
#: moved: there is nothing to confirm, and the notice is information. Every
#: other schedule writes a forecast, and the notice is a request. Wording
#: those identically would make the second kind invisible among the first,
#: which is the whole reason there are two.
RECURRING_RECORDED = "recurring_recorded"
RECURRING_TO_CONFIRM = "recurring_to_confirm"

TEMPLATES = (
    BUDGET_OVER,
    BUDGET_PAST,
    BUDGET_NEAR,
    BUDGET_APPROACHING,
    SAVINGS_COMPLETE,
    SAVINGS_PROGRESS,
    SUMMARY_PLAIN,
    SUMMARY_WITH_TOP,
    PERIOD_BUDGETS,
    DOCUMENT_EXPIRING,
    DOCUMENT_EXPIRED,
    NOTE_REMINDER_DUE,
    RECURRING_RECORDED,
    RECURRING_TO_CONFIRM,
)


# --- wording --------------------------------------------------------------
#
# English here; the app translates. Each notice carries a `template` id
# and the `params` behind it, and the app writes the sentence from those
# — so a notice written while the app was in English reads in Kiswahili
# the moment the user switches, rather than staying in the language it
# happened to be stored in.
#
# The English sentence is still produced and still stored: the CLI and
# the web dashboard have no translation files, and a server with no app
# attached must be able to say what happened.


def budget_notice(progress, *, month: str) -> Notice | None:
    """What to say about one budget, if anything."""
    level = budget_level(progress.ratio)
    if level is None:
        return None

    plan = progress.plan
    name = (
        "overall"
        if plan.is_overall
        else catalogue.label_for(plan.category, catalogue.EXPENSE)
    )
    key_part = plan.category or "overall"
    # The same rounding the budgets endpoint uses. A notice saying
    # 92% that links to a screen saying 93% is a notice nobody
    # trusts twice.
    percent = _percent(progress.ratio)

    if level == plans.OVER:
        title = f"{_titled(name)} budget reached"
        if progress.overspend == 0:
            template = BUDGET_OVER
            body = f"You have used all of your {name} budget for this month."
        else:
            template = BUDGET_PAST
            body = f"You have gone past your {name} budget for this month."
    elif level == plans.NEAR_LIMIT:
        template = BUDGET_NEAR
        title = f"{_titled(name)} budget nearly used"
        body = f"You have used {percent}% of your {name} budget."
    else:
        template = BUDGET_APPROACHING
        title = f"{_titled(name)} budget at {percent}%"
        body = f"You have used {percent}% of your {name} budget."

    return Notice(
        key=f"{BUDGET}:{key_part}:{month}:{level}",
        kind=BUDGET,
        title=title,
        body=body,
        quiet_title="Budget update",
        quiet_body="Open LifePilot to see how your budgets are going.",
        target=TARGETS[BUDGET],
        target_id=str(plan.id),
        template=template,
        # The category's *id*, not its label: the app names a category
        # in the reader's language, and a stored English label would be
        # the one word on a Kiswahili card that is not Kiswahili.
        params={"category": plan.category or "", "percent": percent},
    )


def savings_notice(progress) -> Notice | None:
    """What to say about one goal, if anything."""
    milestone = milestone_reached(progress.ratio)
    if milestone is None:
        return None

    name = progress.goal.name

    # Two different numbers, on purpose.
    #
    # [at] is the quarter just crossed, and it keys the notice: that is
    # what makes this one notice per milestone rather than one per
    # contribution, which would be ten interruptions for one goal.
    #
    # [reached] is where the goal actually stands, and it words the
    # notice. They used to be the same number, so a goal at 60% was
    # announced as "50% there" — true about the milestone, and wrong
    # about the only thing the reader can check it against, which is
    # the figure on the goal's own screen.
    at = _percent(milestone)
    reached = _percent(progress.ratio)

    if milestone >= 1.0:
        template = SAVINGS_COMPLETE
        title = f"{name} complete"
        body = f"You have reached your {name} goal. That is the whole thing saved."
    else:
        # 999,999 of 1,000,000 rounds to 100, and a goal that is not
        # finished must not say it is. Below this branch the goal is
        # never complete — `milestone_reached` returns 1.0 the moment
        # the ratio does — so the ceiling applies unconditionally.
        reached = min(reached, 99)

        template = SAVINGS_PROGRESS
        title = f"{name} is {reached}% there"
        body = f"Good progress — you have reached {reached}% of your {name} goal."

    return Notice(
        # Keyed on the milestone, not on the balance: saving more does
        # not produce a second notice, and reaching the next quarter
        # produces a different one.
        key=f"{SAVINGS_MILESTONE}:{progress.goal.id}:{at}",
        kind=SAVINGS_MILESTONE,
        title=title,
        body=body,
        quiet_title="Savings update",
        quiet_body="Open LifePilot to see how your goals are going.",
        target=TARGETS[SAVINGS_MILESTONE],
        target_id=str(progress.goal.id),
        template=template,
        # The goal's name is the user's own words, so it is carried as
        # written — translating what somebody called their own savings
        # goal would be presumptuous as well as wrong.
        params={"goal": name, "percent": reached},
    )


def monthly_summary_notice(
    *,
    month: str,
    month_name: str,
    income: str,
    expense: str,
    top: str | None,
    top_category: str | None = None,
) -> Notice:
    """The month in one message."""
    body = f"You received {income} and spent {expense}."
    if top:
        body += f" Most of it went on {top}."

    return Notice(
        key=f"{MONTHLY_SUMMARY}:{month}",
        kind=MONTHLY_SUMMARY,
        title=f"Your {month_name} summary is ready",
        body=body,
        quiet_title=f"Your {month_name} summary is ready",
        quiet_body="Open LifePilot to see how the month went.",
        target=TARGETS[MONTHLY_SUMMARY],
        template=SUMMARY_WITH_TOP if top else SUMMARY_PLAIN,
        # `month` is the key, not the name: the app writes "Novemba"
        # from it. The amounts arrive formatted, because formatting
        # money is the engine's job and a shilling has no decimals.
        params={
            "month": month,
            "income": income,
            "expense": expense,
            # The category's id, so the app can name it; the label in
            # `body` above is the English form.
            "top": top_category or "",
        },
    )


def budget_period_notice(*, month: str, month_name: str, count: int) -> Notice:
    """A new month, and the budgets that carry into it."""
    return Notice(
        key=f"{BUDGET_PERIOD}:{month}",
        kind=BUDGET_PERIOD,
        title=f"Your {month_name} budgets are ready",
        body=(
            f"{count} budget is set for this month. Spending counts from today."
            if count == 1
            else f"{count} budgets are set for this month. Spending counts from today."
        ),
        quiet_title=f"Your {month_name} budgets are ready",
        quiet_body="Open LifePilot to start the month.",
        target=TARGETS[BUDGET_PERIOD],
        template=PERIOD_BUDGETS,
        params={"month": month, "count": count},
    )


def document_expiry_notice(
    *,
    document_id: object,
    title: str,
    kind: str,
    days: int,
) -> Notice | None:
    """What to say about a document that is running out, if anything.

    ## Why this takes values rather than a document

    A document is a Django row (`wallet.Document`) and Rule 3 keeps this
    module framework-free, so the sweep that reads the table lives in
    `backend/lifepilot_api/sweeps.py` and hands the parts over. What stays
    here is the *sentence* and the *key*, for the same reason every other
    notice shape does: they are the two things that must not be invented
    twice.

    [days] is the server's own figure (`wallet.expiry.days_until`),
    negative once the date has passed. Nothing here subtracts dates.

    ## Two notices per document, deliberately

    The key carries the state, so *"expires in 30 days"* and *"expired"*
    are different notices — they are different things to tell somebody,
    and the second is the one that matters. Re-running the sweep inside
    one state produces the same key and is dropped.
    """
    if days is None:
        return None

    expired = days < 0
    passed = abs(int(days))

    if expired:
        template = DOCUMENT_EXPIRED
        state = "expired"
        headline = f"{title} has expired"
        sentence = (
            f"Your {title} expired {passed} days ago."
            if passed != 1
            else f"Your {title} expired yesterday."
        )
    else:
        template = DOCUMENT_EXPIRING
        state = "expiring"
        headline = f"{title} expires soon"
        sentence = (
            f"Your {title} expires in {passed} days."
            if passed != 1
            else f"Your {title} expires tomorrow."
        )
        if passed == 0:
            headline = f"{title} expires today"
            sentence = f"Your {title} expires today."

    return Notice(
        # Keyed on the state rather than on the day count: a licence
        # inside its window for a month is one notice, not thirty.
        key=f"{DOCUMENT_EXPIRY}:{document_id}:{state}",
        kind=DOCUMENT_EXPIRY,
        title=headline,
        body=sentence,
        # The title of a document is the one thing here that identifies a
        # person — "Amina's passport" — so the quiet wording drops it.
        # That is what quiet wording is for, and an expiring document on a
        # lock screen is exactly the case it was written for.
        quiet_title="A document needs renewing",
        quiet_body="Open LifePilot to see which one.",
        target=TARGETS[DOCUMENT_EXPIRY],
        target_id=str(document_id),
        template=template,
        # `kind` travels so the app can draw the right icon and use its
        # own word for the kind; `title` is the user's own words and is
        # carried as written.
        params={"title": title, "kind": kind, "days": passed},
    )


def note_reminder_notice(*, note_id: object, title: str, at: str) -> Notice:
    """A reminder somebody set on a note, as a notice.

    ## This is the quietest notice in the product

    The phone has already rung for it — a note reminder is scheduled as a
    local alarm the moment it is set (Stage 7, decision D138), because a
    server cannot ring a phone about something that has not happened.
    This row is the **record**, so that the reminder is in the inbox
    beside everything else and so that somebody whose phone was off still
    finds it.

    Which means the app must not raise it again: *"the phone rings for a
    note reminder; the server records it"*. That rule lives in the app's
    sync handler, where the alarm does — see `docs/NOTIFICATIONS.md`.

    [at] is the reminder's own timestamp and it keys the notice, so moving
    a reminder makes a new one — which is right, because a moved reminder
    is a new request — and running the sweep twice makes none.
    """
    name = title.strip() or "A note"

    return Notice(
        key=f"{NOTE_REMINDER}:{note_id}:{at}",
        kind=NOTE_REMINDER,
        title=name,
        body="You asked to be reminded about this note.",
        # A note's title is whatever somebody wrote at the top of their
        # own writing, which is not for a lock screen.
        quiet_title="A note is waiting",
        quiet_body="Open LifePilot to see which one.",
        target=TARGETS[NOTE_REMINDER],
        target_id=str(note_id),
        template=NOTE_REMINDER_DUE,
        # The title **as written**, empty included — not [name]. The
        # stand-in above is English, for the CLI and the dashboard, which
        # have no translation files; sending it as a parameter as well
        # would leave a Kiswahili reader looking at the word "note". The
        # app has its own word for an untitled note, which is the whole
        # point of sending a shape rather than a sentence.
        params={"title": title.strip()},
    )


def recurring_notice(
    *,
    schedule_id: object,
    name: str,
    count: int,
    through: str,
    needs_confirming: bool,
) -> Notice:
    """A schedule recorded something, said once per run.

    Release 2 Phase D2.

    ## Keyed on the run, not on the occurrence

    `recurring_generated:{schedule}:{through}` — the newest date the run
    carried the schedule to. A catch-up that writes sixty daily
    transactions produces **one** notice rather than sixty, and running the
    catch-up again writes nothing and so builds no notice at all. A later
    run that reaches a further date is a different key, because that is a
    different thing to tell somebody.

    ## Two shapes, because one of them is a request

    A schedule the owner called reliable records money that moved: there is
    nothing to confirm and this is information. Every other schedule
    records a forecast, and the notice is asking the reader to confirm it.
    Wording those the same way would bury the ones that need attention.

    ## The quiet wording names no amount and no schedule

    A lock screen is read by whoever is holding the phone, which is not
    always its owner — and *"House rent, 400,000"* on a lock screen is the
    kind of disclosure the quiet setting exists to prevent. The inbox shows
    the real sentence.
    """
    label = name.strip() or "A repeating entry"

    return Notice(
        key=f"{RECURRING_GENERATED}:{schedule_id}:{through}",
        kind=RECURRING_GENERATED,
        title=_titled(label),
        body=(
            f"{count} entr{'y' if count == 1 else 'ies'} recorded. "
            "Confirm them once the money has actually moved."
            if needs_confirming
            else f"{count} entr{'y' if count == 1 else 'ies'} recorded."
        ),
        quiet_title="Something was recorded for you",
        quiet_body="Open LifePilot to see what.",
        target=TARGETS[RECURRING_GENERATED],
        # The schedule, so a tapped notice can land somewhere useful, even
        # though the destination is the transaction list: a client that
        # wants to filter by schedule has the id.
        target_id=str(schedule_id),
        template=(
            RECURRING_TO_CONFIRM if needs_confirming else RECURRING_RECORDED
        ),
        # The name **as written**, empty included -- not `label`. The
        # stand-in above is English, for the CLI and the dashboard, which
        # have no translation files; sending it as a parameter as well
        # would leave a Kiswahili reader looking at an English phrase. The
        # app has its own word for an unnamed schedule, which is the whole
        # point of sending a shape rather than a sentence.
        params={"name": name.strip(), "count": int(count)},
    )


def _titled(name: str) -> str:
    return name[0].upper() + name[1:] if name else name


# --- preferences ----------------------------------------------------------


@dataclass(frozen=True, slots=True)
class Preferences:
    """What the user wants to hear about, and how.

    Stored on the server so the choice follows the account to a second
    device. The *scheduling* of a device reminder stays on the device
    that fires it — a phone cannot schedule an alarm on another phone.
    """

    channels: dict[str, bool]

    #: True hides every figure from a notification's text. The inbox
    #: still shows the real wording; it is the lock screen this is for.
    #:
    #: On by default, which is the direction that needs no explanation:
    #: a notification is read by whoever is holding the phone, and that
    #: is not always its owner. Someone who wants the figure on the
    #: lock screen can say so in one tap; someone who did not want it
    #: there cannot un-see it.
    quiet_content: bool = True

    #: When a daily reminder should fire, as minutes past midnight in
    #: the user's own time. The device turns this into an alarm.
    reminder_minute: int = 20 * 60

    #: Which days a reminder fires, Monday = 0. Empty means every day.
    reminder_days: tuple[int, ...] = ()

    #: Master switch. Off means nothing is written and nothing is
    #: scheduled, whatever the individual channels say.
    enabled: bool = True

    def wants(self, kind: str) -> bool:
        if not self.enabled:
            return False
        return self.channels.get(CHANNELS[kind], False)

    @property
    def on_count(self) -> int:
        return sum(1 for on in self.channels.values() if on)


def default_preferences() -> Preferences:
    return Preferences(channels=dict(DEFAULT_CHANNELS))


def validate_preferences(
    *,
    channels: dict | None,
    quiet_content: object = None,
    reminder_minute: object = None,
    reminder_days: object = None,
    enabled: object = None,
    current: Preferences,
) -> Preferences:
    """Check a change and return the whole preference set.

    Partial: anything not sent keeps its current value, so a client
    toggling one switch does not have to restate the rest and cannot
    silently reset it.
    """
    merged = dict(current.channels)

    if channels is not None:
        if not isinstance(channels, dict):
            raise InvalidPreference("channels", "preference.channels.not_object")
        for name, value in channels.items():
            if name not in ALL_CHANNELS:
                raise InvalidPreference("channels", "preference.channel.unknown", name=name)
            if not isinstance(value, bool):
                raise InvalidPreference(
                    "channels", "preference.flag.invalid", field=name
                )
            merged[name] = value

    minute = current.reminder_minute
    if reminder_minute is not None:
        if (
            isinstance(reminder_minute, bool)
            or not isinstance(reminder_minute, int)
            or not 0 <= reminder_minute < 24 * 60
        ):
            raise InvalidPreference(
                "reminder_minute", "preference.reminder_minute.invalid"
            )
        minute = reminder_minute

    days = current.reminder_days
    if reminder_days is not None:
        if not isinstance(reminder_days, (list, tuple)):
            raise InvalidPreference("reminder_days", "preference.reminder_days.not_list")
        seen = []
        for day in reminder_days:
            if isinstance(day, bool) or not isinstance(day, int) or not 0 <= day <= 6:
                raise InvalidPreference(
                    "reminder_days", "preference.reminder_days.invalid"
                )
            if day not in seen:
                seen.append(day)
        days = tuple(sorted(seen))

    return Preferences(
        channels=merged,
        quiet_content=_flag(quiet_content, current.quiet_content, "quiet_content"),
        reminder_minute=minute,
        reminder_days=days,
        enabled=_flag(enabled, current.enabled, "enabled"),
    )


def _flag(value: object, fallback: bool, field: str) -> bool:
    if value is None:
        return fallback
    if not isinstance(value, bool):
        raise InvalidPreference(field, "preference.flag.invalid", field=field)
    return value


# --- when a month is worth summarising ------------------------------------


def previous_month(today: Date) -> tuple[int, int]:
    """The month before [today]'s, as (year, month)."""
    if today.month == 1:
        return today.year - 1, 12
    return today.year, today.month - 1


def month_key(year: int, month: int) -> str:
    return f"{year:04d}-{month:02d}"


MONTH_NAMES = (
    "January",
    "February",
    "March",
    "April",
    "May",
    "June",
    "July",
    "August",
    "September",
    "October",
    "November",
    "December",
)


def month_name(month: int) -> str:
    return MONTH_NAMES[month - 1]
