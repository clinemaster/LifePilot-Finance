"""Orchestration shared by the interfaces.

The layer the architecture document asks for: everything an interface needs
to *do* with a transaction, above the storage and reporting layers and below
HTTP. The API calls it; the CLI could. It holds no SQL of its own and no new
financial rules — the arithmetic stays in `reports`, the SQL stays in `db` —
only the steps that any interface would otherwise have to repeat, and the
semantic validation that no interface should be free to skip.

Framework-free, like everything below the interface layer (architecture
Rule 3): no Django import reaches this file, and nothing here knows that
HTTP exists. Failures are raised as [InvalidTransaction] and translated into
status codes at the edge.
"""

from __future__ import annotations

import hashlib
import uuid
from collections.abc import Sequence
from dataclasses import dataclass, replace
from datetime import date as Date

from . import budgets, categories, currencies, db, money, notifications
from . import payments
from . import positions
from . import periods, recurrence, refusals, reports, savings
from .filters import CurrencyTotals, TransactionQuery
from . import models
from .models import Transaction, parse_date


class InvalidTransaction(refusals.Refused):
    """Input that cannot become a transaction.

    Carries the offending field so the interface can attach the message to
    the control the user typed into, rather than showing a form-level error
    that leaves them hunting for which line is wrong.
    """


@dataclass(frozen=True, slots=True)
class TransactionPage:
    """One page of transactions, and the figures that describe the whole set."""

    rows: list[Transaction]

    #: How many rows match the filter, across every page.
    match_count: int

    #: How many rows exist with no filter at all. What lets a client tell
    #: "you have recorded nothing yet" from "nothing matches that search" —
    #: two states that need completely different words and different ways out.
    total_count: int

    #: One entry per currency present in the filtered set. Never summed
    #: across currencies; see `reports.totals_by_currency`.
    totals: list[CurrencyTotals]

    #: Where the next page starts, or None when this is the last one.
    next_offset: int | None


def kind_of(tx: Transaction) -> str:
    """Which side of the ledger a stored row is on.

    The sign is the type. Storing a separate type column would create a
    second source of truth that could contradict the amount, and the
    contradiction would be invisible until a total came out wrong.
    """
    return categories.EXPENSE if tx.amount_cents < 0 else categories.INCOME


# --- reading --------------------------------------------------------------


def list_page(
    conn,
    query: TransactionQuery | None = None,
    *,
    limit: int = 50,
    offset: int = 0,
    order: str = db.DEFAULT_ORDERING,
    owner_id: int,
) -> TransactionPage:
    """A page of matching rows, with the totals for *all* of them.

    The totals cover the whole filtered set rather than the page, because
    they answer "what does this search add up to" and a figure that changed
    as the user scrolled would be worse than no figure.
    """
    query = query or TransactionQuery()

    rows = db.query_transactions(conn, query, limit=limit, offset=offset, order=order,
                                 owner_id=owner_id)
    match_count = db.count_transactions(conn, query, owner_id=owner_id)
    total_count = db.count_transactions(conn, owner_id=owner_id)
    totals = reports.totals_by_currency(conn, query, owner_id=owner_id)

    consumed = offset + len(rows)
    return TransactionPage(
        rows=rows,
        match_count=match_count,
        total_count=total_count,
        totals=totals,
        next_offset=consumed if consumed < match_count else None,
    )


# --- writing --------------------------------------------------------------


def create_transaction(
    conn,
    *,
    kind: str,
    amount_minor: int,
    date: Date | str,
    currency: str | None = None,
    category: str | None = None,
    description: str = "",
    notes: str = "",
    merchant: str = "",
    payment_method: str = "",
    account: str = "default",
    idempotency_key: str | None = None,
    status: str = models.CONFIRMED,
    schedule_id: int = models.MANUAL,
    owner_id: int,
) -> tuple[Transaction, bool]:
    """Record one transaction. Returns it, and whether it was newly created.

    `amount_minor` is the magnitude the user typed — always positive — and
    `kind` decides the sign. Taking the sign from an explicit choice rather
    than from the number means a form cannot produce a negative income by
    letting someone type a minus, and there is exactly one line in the
    system that knows which way round it goes.

    `idempotency_key`, if given, makes a retried request return the record
    the first attempt created instead of creating a second one. Without it,
    two identical entries are two entries — a second identical coffee on the
    same day is a real coffee, not a duplicate.
    """
    kind = _valid_kind(kind)
    when = _valid_date(date)
    code = _valid_currency(currency)
    amount = _valid_amount(amount_minor)
    filed_under = _valid_category(
        category, kind, custom=own_categories(conn, owner_id=owner_id, kind=kind)
    )
    state = _valid_status(status)
    paid_by = _valid_payment_method(payment_method)

    tx = Transaction(
        date=when,
        description=description.strip(),
        amount_cents=amount if kind == categories.INCOME else -amount,
        account=account or "default",
        category=filed_under,
        notes=notes.strip(),
        currency=code,
        # Both default to what every caller written before Release 2 Phase
        # B meant: money that moved, scheduled by nobody. So the voice
        # flow, the CSV importer, the CLI and the app's own form keep
        # writing exactly what they wrote before.
        status=state,
        schedule_id=int(schedule_id),
        # Release 2 Phase G. Both default to "", which is what every
        # caller written before this phase passes without knowing it:
        # nobody was asked, and that is not the same as cash.
        merchant=_trimmed_merchant(merchant),
        payment_method=paid_by,
    )

    # A client write never uses the content fingerprint. That hash exists so
    # that re-importing a CSV skips rows already imported; applied here it
    # would refuse the second of two identical coffees bought on the same
    # day, which is a real second coffee. So the key decides: one supplied
    # by the client makes a retry idempotent, and one generated here makes
    # the write unique when the client did not ask for that protection.
    fingerprint = _fingerprint_for(idempotency_key or f"generated:{uuid.uuid4()}")
    new_id = db.add_transaction(conn, tx, fingerprint=fingerprint, owner_id=owner_id)

    if new_id is None:
        # Only reachable with a client key: this is the retry it is for.
        existing = db.get_by_fingerprint(conn, fingerprint, owner_id=owner_id)
        if existing is not None:
            return existing, False
        raise InvalidTransaction("non_field_errors", "transaction.store_failed")

    stored = db.get_transaction(conn, new_id, owner_id=owner_id)
    assert stored is not None  # just inserted, inside the same connection
    return stored, True


def _valid_status(status: str) -> str:
    """One of the two things a transaction can be, or a refusal."""
    if status not in models.TRANSACTION_STATUSES:
        raise InvalidTransaction("status", "transaction.status.invalid")
    return status


def set_transaction_status(
    conn,
    tx_id: int,
    *,
    status: str,
    owner_id: int,
) -> Transaction | None:
    """Say whether a transaction records money that moved. None if gone.

    Release 2 Phase B. The directive asks that users be able to *"update
    their status accordingly"*, which is two directions rather than one:
    confirming a scheduled entry when the rent actually went out, and
    putting a confirmed one back when it turns out it did not. The same
    verb serves both, so neither is a special case.

    Idempotent on purpose. Confirming something already confirmed returns
    the row rather than refusing, because the gesture that gets repeated is
    a tap on a phone with a slow connection, and a refusal there would read
    as a failure to the person who already got what they wanted.
    """
    state = _valid_status(status)
    current = db.get_transaction(conn, tx_id, owner_id=owner_id)
    if current is None:
        return None
    if current.status == state:
        return current

    db.set_transaction_status(conn, tx_id, state, owner_id=owner_id)
    return db.get_transaction(conn, tx_id, owner_id=owner_id)


def replace_transaction(
    conn,
    tx_id: int,
    *,
    kind: str | None = None,
    amount_minor: int | None = None,
    date: Date | str | None = None,
    currency: str | None = None,
    category: str | None = None,
    description: str | None = None,
    notes: str | None = None,
    merchant: str | None = None,
    payment_method: str | None = None,
    account: str | None = None,
    owner_id: int,
) -> Transaction | None:
    """Apply a partial edit. Returns the stored row, or None if it is gone.

    Every argument left as None means "leave this as it is", so a client can
    send only what the user changed. The fields interact — changing the kind
    without the category can leave an expense filed under "Salary" — so the
    result is validated as a whole rather than field by field.
    """
    current = db.get_transaction(conn, tx_id, owner_id=owner_id)
    if current is None:
        return None

    next_kind = _valid_kind(kind) if kind is not None else kind_of(current)
    next_amount = (
        _valid_amount(amount_minor)
        if amount_minor is not None
        else abs(current.amount_cents)
    )
    next_date = _valid_date(date) if date is not None else current.date
    next_currency = _valid_currency(currency) if currency is not None else (
        current.currency or currencies.DEFAULT_CURRENCY
    )

    # A kind change moves the category to the other side of the ledger,
    # where the old id may not exist. Asking for it explicitly is better
    # than silently filing income under "Groceries".
    requested_category = category if category is not None else current.category
    next_category = _valid_category(
        requested_category,
        next_kind,
        custom=own_categories(conn, owner_id=owner_id, kind=next_kind),
    )

    edited = Transaction(
        id=tx_id,
        date=next_date,
        description=(
            description.strip() if description is not None else current.description
        ),
        amount_cents=next_amount if next_kind == categories.INCOME else -next_amount,
        account=account or current.account,
        category=next_category,
        notes=notes.strip() if notes is not None else current.notes,
        currency=next_currency,
        # Carried rather than defaulted. `db.update_transaction` writes
        # both columns, so a record built without them here would wipe
        # the merchant off any row somebody edited the description of.
        merchant=(
            _trimmed_merchant(merchant)
            if merchant is not None
            else current.merchant
        ),
        payment_method=(
            _valid_payment_method(payment_method)
            if payment_method is not None
            else current.payment_method
        ),
    )

    if not db.update_transaction(conn, tx_id, edited, owner_id=owner_id):
        return None
    return db.get_transaction(conn, tx_id, owner_id=owner_id)


def delete_transaction(conn, tx_id: int, *, owner_id: int) -> bool:
    return db.delete_transaction(conn, tx_id, owner_id=owner_id)


# --- validation -----------------------------------------------------------


def _valid_kind(kind: str | None) -> str:
    if kind in (categories.INCOME, categories.EXPENSE):
        return kind
    raise InvalidTransaction("type", "transaction.type.invalid")


def _valid_amount(amount_minor: int | None) -> int:
    if amount_minor is None or isinstance(amount_minor, bool):
        raise InvalidTransaction("amount_minor", "amount.required")
    if not isinstance(amount_minor, int):
        # Floats are refused rather than rounded. Money that arrives as
        # 0.1 + 0.2 has already lost its last digit, and accepting it here
        # would put that loss in the ledger.
        raise InvalidTransaction("amount_minor", "transaction.amount.not_whole")
    if amount_minor <= 0:
        raise InvalidTransaction("amount_minor", "transaction.amount.not_positive")
    return amount_minor


def _valid_currency(code: str | None) -> str:
    if code is None or code == "":
        return currencies.DEFAULT_CURRENCY
    if not currencies.is_supported(code):
        raise InvalidTransaction("currency", "currency.unsupported", code=code)
    return currencies.normalize(code)


def _valid_category(
    category_id: str | None,
    kind: str,
    *,
    custom: Sequence[categories.Category] = (),
) -> str:
    """The id a transaction will be filed under, or a refusal.

    [custom] is the account's own categories (Release 2 Phase E2). It is
    a keyword with a default so that the many callers who are asking
    "is this one of the ones we ship?" keep working — but every **write**
    has to pass it, because a transaction filed under `custom:shule` by
    an account that has no *Shule* is a row referring to nothing.
    """
    found = categories.find(category_id, kind, custom=custom)
    if found is None:
        raise InvalidTransaction(
            "category",
            "transaction.category.not_income"
            if kind == categories.INCOME
            else "transaction.category.not_expense",
            category=category_id or "A category",
        )
    return found.id


#: How long a merchant name may be.
#:
#: The same ceiling a description has, because it is the same kind of
#: thing -- a short phrase somebody says -- and a second number would be
#: a second rule to keep in step.
MAX_MERCHANT = 120


def _trimmed_merchant(value: str | None) -> str:
    """A merchant name, cut rather than refused.

    Cut, because the alternative is refusing to record a transaction
    over the length of a shop's name -- and because the voice reader is
    one of the things that fills this, where an over-long value means it
    took in more of the sentence than it should have rather than that
    the user did anything wrong.
    """
    collapsed = " ".join((value or "").split())
    return collapsed[:MAX_MERCHANT]


def _valid_payment_method(method: str | None) -> str:
    """One of `payments.IDS`, or the honest absence of one.

    Refused rather than cleared, unlike a merchant: the id is stored and
    read back as a label, so a value nothing can label is a row that
    renders as nothing. A client that sent one has a bug, and silently
    dropping it would hide the bug in somebody's ledger.
    """
    if payments.is_valid(method):
        return method or payments.UNSTATED
    raise InvalidTransaction(
        "payment_method", "transaction.payment_method.invalid"
    )


def _valid_date(value: Date | str) -> Date:
    if isinstance(value, Date):
        return value
    try:
        return parse_date(value)
    except ValueError as error:
        raise InvalidTransaction("date", "date.format", example="2026-11-20") from None


def _fingerprint_for(key: str) -> str:
    """Turn a client's idempotency key into a storable fingerprint.

    Hashed rather than stored raw so the column keeps one shape whatever the
    client sends, and truncated to the same width the import fingerprints
    use so the two can never be told apart by length.
    """
    return hashlib.sha256(f"client:{key}".encode("utf-8")).hexdigest()[:32]


# --- analysis -------------------------------------------------------------
#
# Everything below produces figures, and every one of them is produced
# here rather than on a client (architecture Rule 1). The shapes are
# deliberately close to what the approved screens draw, but they carry
# numbers and dates only: labels, month names and formatted amounts are
# the client's business, because the client knows the language and the
# locale and this layer does not.


@dataclass(frozen=True, slots=True)
class Totals:
    """What one window adds up to, in one currency."""

    currency: str
    income: int = 0
    expense: int = 0
    count: int = 0

    @property
    def net(self) -> int:
        """Income minus expenses.

        A movement, not a balance. LifePilot records what the user tells
        it and has no connection to any account, so it cannot know what
        anyone holds — and a figure labelled "balance" would claim it did.
        """
        return self.income - self.expense


@dataclass(frozen=True, slots=True)
class Point:
    """One column of a trend chart."""

    start: Date
    end: Date
    totals: Totals | None
    month_of_year: int | None = None


@dataclass(frozen=True, slots=True)
class CategoryShare:
    category: str
    amount: int
    share: float
    count: int
    rank: int


@dataclass(frozen=True, slots=True)
class Change:
    """One figure, then and now."""

    key: str
    earlier: int
    later: int

    @property
    def delta(self) -> int:
        return self.later - self.earlier

    @property
    def percent(self) -> float | None:
        """Relative change, or None where there is no honest one.

        Division by a zero baseline is the obvious case: "up 100% from
        nothing" is not a fact. The less obvious one is a baseline that
        was negative — a month that ended down 40,000 followed by one that
        ended up 10,000 is an improvement no percentage describes — so the
        magnitude of the baseline is used, and the sign comes from the
        delta.
        """
        if self.earlier == 0:
            return None
        return self.delta / abs(self.earlier)


@dataclass(frozen=True, slots=True)
class PeriodReport:
    period: object
    currency: str
    currencies: list[str]
    totals: Totals
    previous: Totals | None
    categories: list[CategoryShare]
    points: list[Point]
    metrics: dict
    is_in_progress: bool


@dataclass(frozen=True, slots=True)
class AnnualReport:
    year: int
    currency: str
    currencies: list[str]
    totals: Totals
    months: list[Totals | None]
    categories: list[CategoryShare]
    previous: Totals | None
    metrics: dict
    is_in_progress: bool


@dataclass(frozen=True, slots=True)
class Comparison:
    earlier: object
    later: object
    currency: str
    earlier_totals: Totals
    later_totals: Totals
    lines: list[Change]
    categories: dict[str, Change]
    earlier_is_complete: bool
    later_is_complete: bool


def _totals_for(conn, window, currency: str, *, owner_id: int) -> Totals:
    found = reports.summary(conn,
        start=window.start.isoformat(),
        end=window.end.isoformat(),
        currency=currency, owner_id=owner_id)
    return Totals(
        currency=currency,
        income=found.income_cents,
        expense=found.expense_cents,
        count=found.count,
    )


def _categories_for(conn, window, currency: str, *, owner_id: int) -> list[CategoryShare]:
    ranked = reports.by_category(conn,
        start=window.start.isoformat(),
        end=window.end.isoformat(),
        currency=currency, owner_id=owner_id)
    return [
        CategoryShare(
            category=entry.category,
            amount=entry.total_cents,
            share=entry.share,
            count=entry.count,
            rank=index + 1,
        )
        for index, entry in enumerate(ranked)
    ]


def working_currency(
    conn, window, requested: str | None = None,
    *,
    owner_id: int,
) -> tuple[str, list[str]]:
    """Which currency a report is about, and what else is in the window.

    A report has to be about one currency, because adding shillings to
    dollars needs a rate nobody has supplied. When the client does not say
    which, the one with the most records in the window wins — the account's
    working currency, in every ordinary case — and the others are named so
    the screen can say it is not showing them rather than quietly leaving
    them out.
    """
    present = reports.currencies_present(conn, start=window.start.isoformat(), end=window.end.isoformat(),
                                         owner_id=owner_id)

    if requested:
        chosen = currencies.normalize(requested)
    elif present:
        chosen = present[0]
    else:
        chosen = currencies.DEFAULT_CURRENCY

    return chosen, [code for code in present if code != chosen]


def period_report(
    conn,
    window,
    *,
    currency: str | None = None,
    today: Date,
    with_previous: bool = True,
    owner_id: int,
) -> PeriodReport:
    """Everything one report screen renders, for one window."""
    chosen, others = working_currency(conn, window, currency, owner_id=owner_id)

    totals = _totals_for(conn, window, chosen, owner_id=owner_id)
    columns = periods.buckets(window, today=today)

    series = reports.bucket_series(
        conn,
        [(b.start.isoformat(), b.end.isoformat()) for b in columns],
        currency=chosen,
     owner_id=owner_id)

    points = [
        Point(
            start=column.start,
            end=column.end,
            month_of_year=column.month_of_year,
            # A bucket that has not happened is a gap whatever the query
            # says, so the future is filtered here rather than relied on
            # being empty — a transaction dated next week would otherwise
            # make a future column look like a past one.
            totals=(
                Totals(
                    currency=chosen,
                    income=found.income_cents,
                    expense=found.expense_cents,
                    count=found.count,
                )
                if column.possible and found is not None
                else None
            ),
        )
        for column, found in zip(columns, series)
    ]

    ranked = _categories_for(conn, window, chosen, owner_id=owner_id)
    earlier = (
        _totals_for(conn, periods.previous(window), chosen,
                    owner_id=owner_id) if with_previous else None
    )

    metrics = _metrics_for(window, totals, ranked)

    # A year is summarised by its months, not by its days: "you spend
    # about 275,000 a month" is a figure someone can act on, and "about
    # 9,000 a day" is not. Costs one more query, on year reports only.
    if window.kind == periods.YEAR:
        metrics.update(
            _monthly_averages(conn, window.start.year, chosen, owner_id=owner_id)
        )

    return PeriodReport(
        period=window,
        currency=chosen,
        currencies=others,
        totals=totals,
        previous=earlier,
        categories=ranked,
        points=points,
        metrics=metrics,
        is_in_progress=window.is_in_progress(today),
    )


def _monthly_averages(conn, year: int, currency: str, *, owner_id: int) -> dict:
    """Mean income and spending per month, over the months with records.

    Not over twelve. A year with three months of data has an average of
    those three; dividing by twelve would report a quarter of the truth
    and make every part-year look frugal.
    """
    recorded = [
        month
        for month in reports.month_series(conn, year, currency=currency, owner_id=owner_id)
        if month is not None
    ]

    if not recorded:
        return {
            "months_with_records": 0,
            "monthly_average_expense_minor": 0,
            "monthly_average_income_minor": 0,
        }

    return {
        "months_with_records": len(recorded),
        "monthly_average_expense_minor": round(
            sum(month.expense_cents for month in recorded) / len(recorded)
        ),
        "monthly_average_income_minor": round(
            sum(month.income_cents for month in recorded) / len(recorded)
        ),
    }


def _metrics_for(window, totals: Totals, ranked: list[CategoryShare]) -> dict:
    """The secondary figures, computed rather than described.

    Values only: how they are worded, and which of them a given screen
    shows, is presentation. What matters here is that the division happens
    on this side of the wire.
    """
    days = max(window.days, 1)

    return {
        "transaction_count": totals.count,
        "daily_average_expense_minor": round(totals.expense / days),
        "daily_average_income_minor": round(totals.income / days),
        "largest_category": ranked[0].category if ranked else None,
        "largest_category_share": ranked[0].share if ranked else None,
    }


def annual_report(
    conn, year: int, *, currency: str | None = None, today: Date,
    owner_id: int,
) -> AnnualReport:
    """One calendar year, month by month.

    Twelve entries, always, January to December. A month with no records
    is None rather than a zero — the distinction between "spent nothing"
    and "no records" is the whole reason the series is nullable — but it
    is never *missing*, so a chart always has twelve slots to draw and
    the months line up with their names.
    """
    window = periods.resolve(periods.YEAR, anchor=Date(year, 1, 1))
    chosen, others = working_currency(conn, window, currency, owner_id=owner_id)

    series = reports.month_series(conn, year, currency=chosen, owner_id=owner_id)
    months = [
        Totals(
            currency=chosen,
            income=found.income_cents,
            expense=found.expense_cents,
            count=found.count,
        )
        if found is not None
        else None
        for found in series
    ]

    totals = _totals_for(conn, window, chosen, owner_id=owner_id)
    ranked = _categories_for(conn, window, chosen, owner_id=owner_id)
    previous = _totals_for(conn, periods.previous(window), chosen, owner_id=owner_id)

    recorded = [(index + 1, m) for index, m in enumerate(months) if m is not None]
    with_spending = [(month, m) for month, m in recorded if m.expense > 0]
    with_income = [(month, m) for month, m in recorded if m.income > 0]

    metrics = {
        "transaction_count": totals.count,
        "months_with_records": len(recorded),
        # Averaged over the months that have records, not over twelve: a
        # year with three months of data has an average of those three,
        # and dividing by twelve would report a quarter of the truth.
        "monthly_average_expense_minor": (
            round(sum(m.expense for _, m in recorded) / len(recorded))
            if recorded
            else 0
        ),
        "monthly_average_income_minor": (
            round(sum(m.income for _, m in recorded) / len(recorded))
            if recorded
            else 0
        ),
        "highest_expense_month": (
            max(with_spending, key=lambda pair: pair[1].expense)[0]
            if with_spending
            else None
        ),
        "highest_expense_month_minor": (
            max(m.expense for _, m in with_spending) if with_spending else None
        ),
        "highest_income_month": (
            max(with_income, key=lambda pair: pair[1].income)[0]
            if with_income
            else None
        ),
        "highest_income_month_minor": (
            max(m.income for _, m in with_income) if with_income else None
        ),
        "largest_category": ranked[0].category if ranked else None,
        "largest_category_share": ranked[0].share if ranked else None,
    }

    return AnnualReport(
        year=year,
        currency=chosen,
        currencies=others,
        totals=totals,
        months=months,
        categories=ranked,
        previous=previous,
        metrics=metrics,
        is_in_progress=window.is_in_progress(today),
    )


def compare(
    conn,
    earlier,
    later,
    *,
    currency: str | None = None,
    today: Date,
    owner_id: int,
) -> Comparison:
    """Two windows, side by side, with the arithmetic already done.

    Both windows are read in the same currency — the one the later window
    is mostly in, unless the caller says otherwise — because comparing
    shillings with dollars is not a comparison.
    """
    chosen, _ = working_currency(conn, later, currency, owner_id=owner_id)

    earlier_totals = _totals_for(conn, earlier, chosen, owner_id=owner_id)
    later_totals = _totals_for(conn, later, chosen, owner_id=owner_id)

    lines = [
        Change("income", earlier_totals.income, later_totals.income),
        Change("expense", earlier_totals.expense, later_totals.expense),
        Change("net", earlier_totals.net, later_totals.net),
    ]

    earlier_categories = {c.category: c for c in _categories_for(conn, earlier, chosen,
                                                                 owner_id=owner_id)}
    later_categories = {c.category: c for c in _categories_for(conn, later, chosen,
                                                               owner_id=owner_id)}

    per_category = {
        name: Change(
            name,
            earlier_categories[name].amount if name in earlier_categories else 0,
            later_categories[name].amount if name in later_categories else 0,
        )
        for name in {*earlier_categories, *later_categories}
    }

    return Comparison(
        earlier=earlier,
        later=later,
        currency=chosen,
        earlier_totals=earlier_totals,
        later_totals=later_totals,
        lines=lines,
        categories=per_category,
        # A window is comparable once it has finished and has something in
        # it. Measuring a complete year against four months of another
        # produces a confident number that means nothing, so the client is
        # told rather than left to work it out.
        earlier_is_complete=earlier_totals.count > 0
        and not earlier.is_in_progress(today),
        later_is_complete=later_totals.count > 0 and not later.is_in_progress(today),
    )


def dashboard_summary(
    conn, window, *, currency: str | None = None, today: Date, recent: int = 5,
    owner_id: int,
) -> dict:
    """The dashboard, in one answer.

    One call rather than one per card: the screen shows a single period
    and six parallel requests would be six chances to fail and six
    spinners to coordinate.

    The recent list ignores the period on purpose. "Recent activity" means
    recent — a user switching to the year view is not asking to see
    January again.
    """
    report = period_report(conn, window, currency=currency, today=today, owner_id=owner_id)

    latest = db.query_transactions(conn, TransactionQuery(), limit=recent,
                                   owner_id=owner_id)

    return {
        "report": report,
        "recent": latest,
    }


# --- budgets --------------------------------------------------------------
#
# A budget is a plan; what was spent against it is a property of the
# transactions. Nothing here stores a spent figure — it is measured on
# every read, from the same engine the reports use, so a budget card and
# a report of the same month cannot disagree.


def budget_currency(conn, month_key: str, requested: str | None = None, *, owner_id: int) -> str:
    """Which currency a month's budgets are in.

    The plans decide, not the transactions. Someone whose budgets are in
    shillings and who happened to record one dollar expense this month
    is still budgeting in shillings, and resolving by transaction volume
    would hand them an empty board.
    """
    if requested:
        return currencies.normalize(requested)

    stored = db.list_budget_plans(conn, month=month_key, owner_id=owner_id)
    if stored:
        counts: dict[str, int] = {}
        for plan in stored:
            counts[plan.currency] = counts.get(plan.currency, 0) + 1

        # Most plans wins. On a tie the account's default currency takes
        # it, rather than whichever code sorts last — a user who set one
        # budget in each should see the one they mostly live in.
        return max(
            counts,
            key=lambda code: (
                counts[code],
                code == currencies.DEFAULT_CURRENCY,
                code,
            ),
        )

    window = periods.resolve(periods.MONTH, anchor=_first_of(month_key))
    chosen, _ = working_currency(conn, window, owner_id=owner_id)
    return chosen


def _first_of(month_key: str) -> Date:
    year, month = month_key.split("-")
    return Date(int(year), int(month), 1)


def budget_board(
    conn, *, year: int, month: int, currency: str | None = None,
    owner_id: int,
) -> budgets.BudgetBoard:
    """One month of budgets, measured against what was actually spent."""
    key = budgets.month_key(year, month)
    code = budget_currency(conn, key, currency, owner_id=owner_id)

    window = periods.resolve(periods.MONTH, anchor=Date(year, month, 1))
    in_force = budgets.resolve(
        db.list_budget_plans(conn, month=key, currency=code, owner_id=owner_id), key
    )

    # Two queries for the whole board: the per-category totals and the
    # month's total. Measuring each budget with its own query would be
    # one round trip per card.
    by_category = {
        entry.category: entry
        for entry in reports.by_category(conn,
            start=window.start.isoformat(),
            end=window.end.isoformat(),
            currency=code, owner_id=owner_id)
    }
    month_total = reports.summary(conn,
        start=window.start.isoformat(),
        end=window.end.isoformat(),
        currency=code, owner_id=owner_id)

    overall_plan = next((plan for plan in in_force if plan.is_overall), None)
    category_plans = [plan for plan in in_force if not plan.is_overall]

    category_progress = [
        budgets.BudgetProgress(
            plan=plan,
            spent=by_category[plan.category].total_cents
            if plan.category in by_category
            else 0,
            transaction_count=by_category[plan.category].count
            if plan.category in by_category
            else 0,
        )
        for plan in category_plans
    ]

    # The ones needing attention first, then the largest. A list ordered
    # by category name would bury the budget that is 140% spent.
    category_progress.sort(key=lambda p: (-p.ratio, -p.plan.amount))

    budgeted = sum(plan.amount for plan in category_plans)
    covered = {plan.category for plan in category_plans}
    unbudgeted = sum(
        entry.total_cents
        for category, entry in by_category.items()
        if category not in covered
    )

    return budgets.BudgetBoard(
        year=year,
        month=month,
        currency=code,
        overall=budgets.BudgetProgress(
            plan=overall_plan,
            spent=month_total.expense_cents,
            transaction_count=month_total.count,
        )
        if overall_plan
        else None,
        categories=category_progress,
        total_budgeted=budgeted,
        total_spent=month_total.expense_cents,
        unbudgeted_spending=unbudgeted,
    )


def create_budget(
    conn,
    *,
    kind: str,
    amount_minor: int | None,
    currency: str | None = None,
    category: str | None = None,
    month: str | None = None,
    note: str = "",
    owner_id: int,
) -> budgets.BudgetPlan:
    """Record one budget.

    A second budget for the same thing in the same month is refused by
    name rather than by constraint violation: "you already have a food
    budget for November" is something a form can show next to the
    category, and "UNIQUE constraint failed" is not.
    """
    kind, amount, code, resolved, key = budgets.validate(
        kind=kind,
        amount=amount_minor,
        currency=currency,
        category=category,
        month=month,
        custom=own_categories(conn, owner_id=owner_id, kind=categories.EXPENSE),
    )

    existing = db.find_budget_plan(conn, kind=kind, category=resolved, month=key, currency=code,
                                   owner_id=owner_id)
    if existing is not None:
        code, parts = _already_exists(existing)
        raise budgets.InvalidBudget(
            "category" if kind == budgets.CATEGORY else "budget_type",
            code,
            **parts,
        )

    new_id = db.add_budget_plan(conn,
        kind=kind,
        category=resolved,
        amount=amount,
        currency=code,
        month=key,
        note=note.strip(), owner_id=owner_id)

    stored = db.get_budget_plan(conn, new_id, owner_id=owner_id)
    assert stored is not None  # just inserted, same connection
    return stored


def _already_exists(plan: budgets.BudgetPlan) -> tuple[str, dict]:
    """Which refusal a clashing plan is, and the parts of its sentence.

    Returns the code rather than the sentence because the reader's
    language is not known here and must not have to be: see
    `refusals.py`. The category travels as its id and is named in prose
    by `CATEGORY_NAMES`, which is the one message that does that.
    """
    where = "every month" if plan.is_recurring else plan.month
    if plan.is_overall:
        return "budget.duplicate.overall", {"where": where}
    return "budget.duplicate.category", {
        "category_label": plan.category,
        "where": where,
    }


def replace_budget(
    conn,
    plan_id: int,
    *,
    kind: str | None = None,
    amount_minor: int | None = None,
    currency: str | None = None,
    category: str | None = None,
    month: str | None = None,
    clear_category: bool = False,
    note: str | None = None,
    owner_id: int,
) -> budgets.BudgetPlan | None:
    """Apply a partial edit. None if the budget is gone.

    Validated as a whole rather than field by field, because the fields
    interact: turning a category budget into an overall one has to drop
    the category, and moving one to a month that already has its own
    budget for the same thing is the duplicate case again.
    """
    current = db.get_budget_plan(conn, plan_id, owner_id=owner_id)
    if current is None:
        return None

    next_kind = kind if kind is not None else current.kind
    requested_category = current.category
    if clear_category or next_kind == budgets.OVERALL:
        requested_category = None
    if category is not None:
        requested_category = category

    next_kind, amount, code, resolved, key = budgets.validate(
        kind=next_kind,
        amount=amount_minor if amount_minor is not None else current.amount,
        currency=currency if currency is not None else current.currency,
        category=requested_category,
        month=month if month is not None else current.month,
    )

    clash = db.find_budget_plan(conn, kind=next_kind, category=resolved, month=key, currency=code,
                                owner_id=owner_id)
    if clash is not None and clash.id != plan_id:
        code, parts = _already_exists(clash)
        raise budgets.InvalidBudget(
            "category" if next_kind == budgets.CATEGORY else "budget_type",
            code,
            **parts,
        )

    db.update_budget_plan(conn,
        plan_id,
        kind=next_kind,
        category=resolved,
        amount=amount,
        currency=code,
        month=key,
        note=note.strip() if note is not None else current.note, owner_id=owner_id)
    return db.get_budget_plan(conn, plan_id, owner_id=owner_id)


def remove_budget(conn, plan_id: int, *, owner_id: int) -> bool:
    return db.delete_budget_plan(conn, plan_id, owner_id=owner_id)


def budget_summary(conn, *, year: int, month: int, currency: str | None = None, owner_id: int) -> dict:
    """The month's budgets in one answer, counted by how they are doing."""
    board = budget_board(conn, year=year, month=month, currency=currency, owner_id=owner_id)

    everything = ([board.overall] if board.overall else []) + board.categories
    counts = {
        budgets.ON_TRACK: 0,
        budgets.APPROACHING: 0,
        budgets.NEAR_LIMIT: 0,
        budgets.OVER: 0,
    }
    for progress in everything:
        counts[progress.status] += 1

    return {
        "board": board,
        "counts": counts,
        "budget_count": len(everything),
    }


# --- savings goals --------------------------------------------------------
#
# A goal is a plan; the balance is its movements, added up. Nothing here
# stores a total, for the same reason budgets store no `spent`: a figure
# kept alongside the records that produce it is a figure that will
# eventually disagree with them.
#
# None of this touches transactions. Setting money aside is not spending
# it and taking it back is not earning it, so a movement never becomes a
# transaction, never reaches the reports, and never moves a budget bar.


def savings_currency(conn, requested: str | None = None, *, owner_id: int) -> str:
    """Which currency a savings board is about.

    The one asked for, else the one most goals are held in, else the
    account default. Never a conversion — there are no exchange rates in
    LifePilot, and a board that silently added shillings to dollars
    would be worse than one that showed only half the goals.
    """
    if requested:
        return currencies.normalize(requested)

    tally: dict[str, int] = {}
    for goal in db.list_savings_goals(conn, owner_id=owner_id):
        tally[goal.currency] = tally.get(goal.currency, 0) + 1

    if not tally:
        return currencies.DEFAULT_CURRENCY

    best = max(tally.values())
    # A tie goes to the default currency, so an account that happens to
    # hold one goal in each of two currencies still opens on its own.
    if tally.get(currencies.DEFAULT_CURRENCY, 0) == best:
        return currencies.DEFAULT_CURRENCY

    return sorted(code for code, count in tally.items() if count == best)[0]


def _movements_by_goal(conn, goal_ids: list[int], *, owner_id: int) -> dict[int, list]:
    """Every movement for these goals, in one query.

    One query rather than one per goal: a board of eight goals is two
    round trips, not nine. The grouping is done here because the
    progress figures — contributed, withdrawn, the count, the date the
    target was reached — all come from the same rows, and computing them
    in four separate aggregates would be four chances for them to
    disagree.
    """
    if not goal_ids:
        return {}

    grouped: dict[int, list] = {goal_id: [] for goal_id in goal_ids}
    wanted = set(goal_ids)

    for movement in db.list_goal_movements(conn, owner_id=owner_id):
        if movement.goal_id in wanted:
            grouped[movement.goal_id].append(movement)

    return grouped


def savings_board(conn, *, currency: str | None = None, owner_id: int) -> savings.SavingsBoard:
    """Every goal in one currency, measured."""
    code = savings_currency(conn, currency, owner_id=owner_id)

    everything = db.list_savings_goals(conn, owner_id=owner_id)
    mine = [goal for goal in everything if goal.currency == code]

    others: dict[str, int] = {}
    for goal in everything:
        if goal.currency != code:
            others[goal.currency] = others.get(goal.currency, 0) + 1

    movements = _movements_by_goal(conn, [goal.id for goal in mine], owner_id=owner_id)
    measured = [savings.measure(goal, movements.get(goal.id, [])) for goal in mine]

    active = savings.sort_active([p for p in measured if not p.is_complete])
    completed = savings.sort_completed([p for p in measured if p.is_complete])

    return savings.SavingsBoard(
        currency=code,
        active=active,
        completed=completed,
        # Across the active goals only: rolling the finished ones in
        # makes the headline climb every time one completes, which reads
        # as progress on what is left when it is the opposite.
        total_saved=sum(p.saved for p in active),
        total_target=sum(p.goal.target for p in active),
        other_currencies=others,
    )


def goal_progress(conn, goal_id: int, *, owner_id: int) -> savings.GoalProgress | None:
    """One goal, measured. None when it is gone."""
    goal = db.get_savings_goal(conn, goal_id, owner_id=owner_id)
    if goal is None:
        return None

    return savings.measure(goal, db.list_goal_movements(conn, goal_id, owner_id=owner_id))


def create_goal(
    conn,
    *,
    name: str | None,
    target_minor: int | None,
    currency: str | None = None,
    icon: str | None = None,
    description: str | None = None,
    target_date: str | None = None,
    initial_minor: int | None = None,
    today: Date | None = None,
    owner_id: int,
) -> savings.GoalProgress:
    """Start a goal, optionally with what is already put aside.

    An opening amount is recorded as a contribution rather than stored
    on the goal, so a goal that starts at 200,000 has exactly the same
    shape as one that got there by saving: one history, one way to read
    it, and a figure that can be traced to a record.
    """
    day = today or Date.today()

    fields = savings.validate_goal(
        name=name,
        target=target_minor,
        currency=currency,
        icon=icon,
        description=description,
        target_date=target_date,
        today=day,
        is_new=True,
    )

    clash = db.find_savings_goal_named(conn, fields["name"], owner_id=owner_id)
    if clash is not None:
        raise savings.InvalidGoal("name", "goal.name.taken", name=clash.name)

    opening = _valid_opening(initial_minor, fields["target"])

    goal_id = db.add_savings_goal(conn,
        name=fields["name"],
        target=fields["target"],
        currency=fields["currency"],
        icon=fields["icon"],
        description=fields["description"],
        target_date=fields["target_date"], owner_id=owner_id)

    if opening:
        db.add_goal_movement(conn,
            goal_id=goal_id,
            kind=savings.CONTRIBUTION,
            amount=opening,
            currency=fields["currency"],
            date=day.isoformat(),
            note="Already saved", owner_id=owner_id)

    return goal_progress(conn, goal_id, owner_id=owner_id)


def _valid_opening(amount: int | None, target: int) -> int:
    if amount is None or amount == 0:
        return 0
    if isinstance(amount, bool) or not isinstance(amount, int) or amount < 0:
        raise savings.InvalidGoal("initial_minor", "amount.not_positive")
    # Capped at the target so a goal cannot be created already finished,
    # which would be a completion the app never saw happen.
    if amount > target:
        raise savings.InvalidGoal("initial_minor", "goal.opening.over_target")
    return amount


def replace_goal(
    conn,
    goal_id: int,
    *,
    name: str | None = None,
    target_minor: int | None = None,
    currency: str | None = None,
    icon: str | None = None,
    description: str | None = None,
    target_date: str | None = None,
    clear_target_date: bool = False,
    today: Date | None = None,
    owner_id: int,
) -> savings.GoalProgress | None:
    """Edit a goal. None when there is nothing at that id.

    Validated as a whole rather than field by field, because the fields
    interact: a target is checked against the opening rules, and a name
    against every other goal's.
    """
    existing = db.get_savings_goal(conn, goal_id, owner_id=owner_id)
    if existing is None:
        return None

    day = today or Date.today()

    wanted_date = existing.target_date
    if clear_target_date:
        wanted_date = None
    elif target_date is not None:
        wanted_date = target_date

    fields = savings.validate_goal(
        name=existing.name if name is None else name,
        target=existing.target if target_minor is None else target_minor,
        currency=existing.currency if currency is None else currency,
        icon=existing.icon if icon is None else icon,
        description=existing.description if description is None else description,
        target_date=wanted_date,
        today=day,
        # An unchanged date that has already passed is kept: it was true
        # when it was set, and erasing it would lose what the user
        # planned. Only a newly chosen one has to be ahead.
        is_new=target_date is not None,
    )

    clash = db.find_savings_goal_named(conn, fields["name"], excluding=goal_id,
                                       owner_id=owner_id)
    if clash is not None:
        raise savings.InvalidGoal("name", "goal.name.taken", name=clash.name)

    db.update_savings_goal(conn,
        goal_id,
        name=fields["name"],
        target=fields["target"],
        currency=fields["currency"],
        icon=fields["icon"],
        description=fields["description"],
        target_date=fields["target_date"], owner_id=owner_id)

    return goal_progress(conn, goal_id, owner_id=owner_id)


def remove_goal(conn, goal_id: int, *, owner_id: int) -> bool:
    return db.delete_savings_goal(conn, goal_id, owner_id=owner_id)


def record_movement(
    conn,
    goal_id: int,
    *,
    kind: str,
    amount_minor: int | None,
    date: str | None = None,
    note: str | None = None,
    today: Date | None = None,
    owner_id: int,
) -> tuple[savings.GoalMovement, savings.GoalProgress] | None:
    """Put money into a goal, or take it back out.

    Returns the movement and the goal as it now stands, so a client gets
    the new balance from the same response rather than having to ask
    again and risk showing a figure from between the two calls.
    """
    day = today or Date.today()

    goal = db.get_savings_goal(conn, goal_id, owner_id=owner_id)
    if goal is None:
        return None

    fields = savings.validate_movement(
        kind=kind, amount=amount_minor, date=date, note=note, today=day
    )

    movement_id = db.add_goal_movement(conn,
        goal_id=goal_id,
        kind=fields["kind"],
        amount=fields["amount"],
        # A movement is always in the goal's currency. Accepting another
        # would mean converting, and there is nothing in this system that
        # converts money.
        currency=goal.currency,
        date=fields["date"],
        note=fields["note"], owner_id=owner_id)

    recorded = next(
        m for m in db.list_goal_movements(conn, goal_id,
                                          owner_id=owner_id) if m.id == movement_id
    )
    return recorded, goal_progress(conn, goal_id, owner_id=owner_id)


def months_to_reach(*, remaining: int, monthly: int) -> int | None:
    """How many months of [monthly] it would take to cover [remaining].

    A projection, and the caller is required to label it as one. None
    when there is nothing to project from — no surplus to contribute, or
    nothing left to save — because "you will reach it in 0 months" and
    "you will never reach it" are both claims this cannot support.

    Rounded up: eleven and a bit months is twelve months of saving, and
    rounding down would promise a date that arrives short.
    """
    if remaining <= 0:
        return 0
    if monthly <= 0:
        return None
    return -(-remaining // monthly)


def savings_summary(conn, *, currency: str | None = None, owner_id: int) -> dict:
    """The board, plus the counts a dashboard card needs."""
    board = savings_board(conn, currency=currency, owner_id=owner_id)

    return {
        "board": board,
        "counts": {
            savings.ACTIVE: board.active_count,
            savings.COMPLETED: board.completed_count,
        },
    }


# --- repeating income and expenses ----------------------------------------
#
# Release 2 Phase C. `recurrence.py` decides *when* and writes nothing;
# this is where a date becomes a transaction. The split is deliberate and
# is the same one `sweeps.py` keeps: the module holding the arithmetic is
# provable as a table of cases, and the module holding the writes is the
# only one that needs a database.


@dataclass(frozen=True, slots=True)
class ScheduleView:
    """A schedule, with the one figure a screen needs that is not stored.

    `next_occurrence` is computed on every read rather than kept in a
    column, because a stored next date is wrong the moment the clock
    passes it — the same reason `budgets.BudgetPlan` holds no `spent` and
    `recurrence.Schedule` holds no projection. Rule 1 puts the computing
    here rather than in Dart.
    """

    schedule: recurrence.Schedule
    next_occurrence: Date | None

    @property
    def id(self) -> int | None:
        return self.schedule.id


@dataclass(frozen=True, slots=True)
class Generated:
    """What one schedule's catch-up produced."""

    schedule_id: int
    name: str
    kind: str

    #: The rows **newly written** by this run. An occurrence that was
    #: already there is absent, because it is not news: that is the
    #: occurrence key doing its job, not something to report.
    transactions: tuple[Transaction, ...] = ()

    #: Whether the cap stopped this short of what was owed.
    more: bool = False

    #: How far the cursor was moved. None when nothing was owed.
    carried_to: Date | None = None

    def __len__(self) -> int:
        return len(self.transactions)


@dataclass(frozen=True, slots=True)
class Generation:
    """What one whole catch-up produced, across every active schedule."""

    results: tuple[Generated, ...] = ()

    @property
    def count(self) -> int:
        return sum(len(one) for one in self.results)

    @property
    def more(self) -> bool:
        """Whether any schedule is still owed occurrences.

        Reported rather than swallowed: a remainder nobody is told about
        is a silently incomplete ledger (risk R100).
        """
        return any(one.more for one in self.results)

    def __bool__(self) -> bool:
        return self.count > 0


def create_schedule(
    conn,
    *,
    kind: str,
    name: str,
    category: str | None,
    amount_minor: int | None,
    frequency: str,
    start_date: Date | str,
    currency: str | None = None,
    interval_days: int | None = None,
    day_of_month: int | None = None,
    day_of_week: int | None = None,
    month_of_year: int | None = None,
    end_date: Date | str | None = None,
    autoconfirm: bool = False,
    note: str = "",
    today: Date | None = None,
    owner_id: int,
) -> recurrence.Schedule:
    """Record one repeating income or expense.

    Validated as a whole by `recurrence.validate`, which refuses naming the
    field — so a form can put the sentence beside the control that produced
    it. Nothing is generated here: a schedule created today for the 25th
    produces its first transaction when a catch-up runs on or after the
    25th, and never retroactively unless its start date says so.
    """
    schedule = recurrence.validate(
        custom=own_categories(conn, owner_id=owner_id, kind=kind),
        kind=kind,
        name=name,
        category=category,
        amount_minor=amount_minor,
        currency=currency,
        frequency=frequency,
        start_date=_valid_date(start_date),
        interval_days=interval_days,
        day_of_month=day_of_month,
        day_of_week=day_of_week,
        month_of_year=month_of_year,
        end_date=_valid_date(end_date) if end_date else None,
        autoconfirm=autoconfirm,
        note=note,
        today=today,
    )

    new_id = db.add_recurring_schedule(conn, schedule, owner_id=owner_id)
    stored = db.get_recurring_schedule(conn, new_id, owner_id=owner_id)
    assert stored is not None  # just inserted, same connection
    return stored


def replace_schedule(
    conn,
    schedule_id: int,
    *,
    owner_id: int,
    today: Date | None = None,
    **changes,
) -> recurrence.Schedule | None:
    """Apply a partial edit. Returns the stored schedule, or None if gone.

    Every field left out means "leave it as it is", and the result is
    validated **as a whole** — the fields interact, so changing the
    frequency without clearing the interval would leave a monthly schedule
    carrying a custom gap, which `recurrence.validate` refuses by name
    rather than silently dropping.

    The **cursor is not editable**, and that is the point of this function
    rather than a general update: letting an edit move it would make "I
    corrected the amount" able to re-generate three months of
    transactions. `db.update_recurring_schedule` does not write that
    column at all.
    """
    current = db.get_recurring_schedule(conn, schedule_id, owner_id=owner_id)
    if current is None:
        return None

    fields = {
        "kind": current.kind,
        "name": current.name,
        "category": current.category,
        "amount_minor": current.amount_minor,
        "currency": current.currency,
        "frequency": current.frequency,
        "interval_days": current.interval_days,
        "day_of_month": current.day_of_month,
        "day_of_week": current.day_of_week,
        "month_of_year": current.month_of_year,
        "start_date": current.start_date,
        "end_date": current.end_date,
        "status": current.status,
        "autoconfirm": current.autoconfirm,
        "note": current.note,
    }
    for field_name, value in changes.items():
        if value is None and field_name not in ("end_date",):
            continue
        fields[field_name] = value

    for name in ("start_date", "end_date"):
        if fields[name] is not None and not isinstance(fields[name], Date):
            fields[name] = _valid_date(fields[name])

    # `today` is deliberately *not* passed on. The backdate check is about
    # a schedule somebody is creating now; applying it to an edit would
    # make a schedule that has been running for two years un-editable the
    # day it crossed the limit, which is a trap rather than a guard.
    # The account's own categories, on whichever side the edit lands --
    # `fields["kind"]` rather than the stored one, because a schedule can
    # be moved across the ledger and the new side's list is the one that
    # decides.
    edited = recurrence.validate(
        **fields,
        custom=own_categories(conn, owner_id=owner_id, kind=fields["kind"]),
    )

    db.update_recurring_schedule(conn, schedule_id, edited, owner_id=owner_id)
    return db.get_recurring_schedule(conn, schedule_id, owner_id=owner_id)


def set_schedule_status(
    conn, schedule_id: int, *, status: str, today: Date, owner_id: int
) -> recurrence.Schedule | None:
    """Pause, resume or cancel one schedule. None if it is gone.

    ## Resuming is not just a status change

    `recurrence.resumed` moves the cursor to the day before `today`, so
    the occurrences that fell due while the schedule was paused produce
    nothing. Without that, resuming would deliver the rent nobody paid in
    January and pausing would mean nothing at all — which is why this is
    one verb with the arithmetic inside it rather than a bare write that
    every caller would have to remember to pair with a cursor move.

    ## Cancelling is terminal and is not a deletion

    The directive requires that transactions already generated survive a
    schedule being cancelled, and a row that is gone cannot explain where
    its transactions came from. A cancelled schedule is refused a resume
    by name: it is over, and starting again is a new schedule with a start
    date somebody chose on purpose.
    """
    if status not in recurrence.STATUSES:
        raise recurrence.InvalidSchedule("status", "recurring.status.unknown")

    current = db.get_recurring_schedule(conn, schedule_id, owner_id=owner_id)
    if current is None:
        return None
    if current.is_cancelled and status != recurrence.CANCELLED:
        raise recurrence.InvalidSchedule("status", "recurring.schedule.cancelled")

    if status == recurrence.ACTIVE and not current.is_active:
        resumed = recurrence.resumed(current, today=today)
        db.update_recurring_schedule(conn, schedule_id, resumed, owner_id=owner_id)
        if resumed.last_generated_date is not None:
            db.carry_recurring_schedule(
                conn,
                schedule_id,
                carried=resumed.last_generated_date,
                owner_id=owner_id,
            )
    else:
        db.update_recurring_schedule(
            conn,
            schedule_id,
            replace(current, status=status),
            owner_id=owner_id,
        )

    return db.get_recurring_schedule(conn, schedule_id, owner_id=owner_id)


def list_schedules(
    conn, *, today: Date, owner_id: int, status: str | None = None
) -> list[ScheduleView]:
    """Every schedule this account has, next occurrence first.

    Ordered by when something will next happen, because that is the
    question a list of repeating payments is asked. A schedule with
    nothing ahead of it — cancelled, or past its end date — sorts last
    rather than being hidden: the directive asks that a cancelled schedule
    still be visible, and it is the only record of where its transactions
    came from.
    """
    stored = db.list_recurring_schedules(conn, owner_id=owner_id, status=status)
    views = [
        ScheduleView(
            schedule=one,
            next_occurrence=recurrence.next_after(one, today=today),
        )
        for one in stored
    ]
    return sorted(
        views,
        key=lambda view: (
            view.next_occurrence is None,
            view.next_occurrence or today,
            view.schedule.name,
        ),
    )


def generate_due(
    conn,
    *,
    today: Date,
    owner_id: int,
    limit: int = recurrence.MAX_CATCH_UP,
) -> Generation:
    """Write the transactions every active schedule owes, up to [today].

    Release 2 Phase C, and the thing every other part of this feature
    exists to make safe.

    ## Idempotent, and not by hoping

    Each occurrence is written with
    `recurrence.occurrence_key(schedule, date, owner)` as its idempotency
    key, which `create_transaction` stores in the fingerprint column. So a
    second run over the same window writes nothing and returns the rows
    the first run created — **and the user may still have edited them**,
    because `db.update_transaction` deliberately never recomputes that
    column. Both halves of the directive's duplicate rule hold without a
    second mechanism.

    ## The cursor moves behind completed work, never in front of it

    Every occurrence is written first and the cursor is carried once, at
    the end. There is no transaction around the batch — `add_transaction`
    commits per row — so a process killed half way through leaves the
    cursor where it was and the next run re-offers the whole window, where
    the rows already written are no-ops. Carrying as it went would be
    fewer wasted writes and a worse failure: the cursor would be ahead of
    an occurrence that was never stored, and nothing would ever go back
    for it.

    `carry_recurring_schedule` is conditional on the new date being later,
    so two generators at once cannot leave the cursor behind where one of
    them found it.

    ## What stops a three-year catch-up

    `limit` bounds one schedule in one run, so a schedule configured with
    a start date three years back cannot create eleven hundred
    transactions inside one request and move every figure in the product
    at once. `Generation.more` says a remainder is owed, and a caller that
    swallows it is the risk R100 names.

    ## Failures are not caught

    A refusal from `create_transaction` means a stored schedule cannot
    produce a transaction — a category that is no longer a category, an
    amount that is no longer valid — and that is a statement about the
    data, not a transient fault. It propagates, the handler turns it into
    `JobFailed`, and the job ends `failed` with a code the owner can read.
    Catching it per schedule would turn a broken schedule into one that
    silently never fires, which is the failure nobody notices.
    """
    produced: list[Generated] = []

    for schedule in db.list_recurring_schedules(
        conn, owner_id=owner_id, status=recurrence.ACTIVE
    ):
        owed = recurrence.due(schedule, today=today, limit=limit)
        if not owed:
            continue

        written: list[Transaction] = []
        for when in owed.occurrences:
            stored, created = create_transaction(
                conn,
                kind=schedule.kind,
                amount_minor=schedule.amount_minor,
                date=when,
                currency=schedule.currency,
                category=schedule.category,
                description=schedule.name,
                notes=schedule.note,
                # The owner's decision Q6, answer C, arriving at the one
                # place it decides anything: a schedule the owner called
                # reliable writes a record of money that moved, and every
                # other one writes a forecast somebody has to confirm.
                status=(
                    models.CONFIRMED if schedule.autoconfirm else models.SCHEDULED
                ),
                schedule_id=schedule.id,
                idempotency_key=recurrence.occurrence_key(
                    schedule_id=schedule.id, when=when, owner_id=owner_id
                ),
                owner_id=owner_id,
            )
            if created:
                written.append(stored)

        db.carry_recurring_schedule(
            conn, schedule.id, carried=owed.occurrences[-1], owner_id=owner_id
        )

        produced.append(
            Generated(
                schedule_id=schedule.id,
                name=schedule.name,
                kind=schedule.kind,
                transactions=tuple(written),
                more=owed.more,
                carried_to=owed.occurrences[-1],
            )
        )

    # Written here rather than left to the caller, which is a deliberate
    # departure from `sweeps.py`'s *decide nothing* posture. There are two
    # callers -- the app's own request and the worker's job -- and a caller
    # that forgot would produce the silent failure: transactions appearing
    # in somebody's ledger with nothing to tell them. Whether the notice is
    # actually written is still not decided here: `record_notices` asks the
    # account's own preference, and a channel that is off writes nothing.
    record_notices(
        conn,
        [
            notifications.recurring_notice(
                schedule_id=one.schedule_id,
                name=one.name,
                count=len(one),
                through=one.carried_to.isoformat(),
                # The status the rows were actually written with, not the
                # schedule's flag read a second time: if those two ever
                # disagreed, the sentence would be about rows that are not
                # there.
                needs_confirming=any(
                    tx.is_scheduled for tx in one.transactions
                ),
            )
            for one in produced
            if one.transactions and one.carried_to is not None
        ],
        owner_id=owner_id,
    )

    return Generation(tuple(produced))


# --- notifications --------------------------------------------------------
#
# Everything below reads the same figures the dashboard, the budgets and
# the goals screens read, and writes a notice only when there is one to
# write. Nothing here is scheduled: the sync runs when the app asks, and
# the key on each notice is what stops the same situation being reported
# twice. See `lifepilot.notifications`.


def notification_preferences(conn, *, owner_id: int) -> notifications.Preferences:
    """What the user wants to hear about.

    A fresh account has no row, and gets the defaults rather than
    silence: budget alerts and savings milestones matter enough to be on
    before anyone visits a settings screen, and the summaries do not.

    Per account since migration v10 (decision D40). The original
    `notification_prefs` held one row for the whole installation, so the
    first person to turn something off turned it off for everybody; the
    owner was accepted here and then ignored. It is honoured now.
    """
    stored = db.read_preferences(conn, owner_id=owner_id)
    if stored is None:
        return notifications.default_preferences()

    return notifications.Preferences(
        channels=stored["channels"],
        quiet_content=stored["quiet_content"],
        reminder_minute=stored["reminder_minute"],
        reminder_days=stored["reminder_days"],
        enabled=stored["enabled"],
    )


def save_notification_preferences(
    conn,
    *,
    channels: dict | None = None,
    quiet_content: object = None,
    reminder_minute: object = None,
    reminder_days: object = None,
    enabled: object = None,
    owner_id: int,
) -> notifications.Preferences:
    """Apply a change and return the whole set."""
    current = notification_preferences(conn, owner_id=owner_id)
    merged = notifications.validate_preferences(
        channels=channels,
        quiet_content=quiet_content,
        reminder_minute=reminder_minute,
        reminder_days=reminder_days,
        enabled=enabled,
        current=current,
    )

    db.write_preferences(
        conn,
        owner_id=owner_id,
        channels=merged.channels,
        quiet_content=merged.quiet_content,
        reminder_minute=merged.reminder_minute,
        reminder_days=merged.reminder_days,
        enabled=merged.enabled,
    )
    return merged


def sync_notifications(
    conn, *, today: Date, currency: str | None = None,
    owner_id: int,
) -> list[dict]:
    """Look at the account's figures and write whatever is newly true.

    Returns the notices actually written — usually none, because most of
    what it finds has already been said. The app fires those locally; the
    rest are already in the inbox.

    Run on demand rather than on a timer. A home server with one account
    does not need a scheduler to notice that a budget crossed 90%: the
    next time the app opens is soon enough, and a cron job that fires at
    3am to tell someone about their shopping is worse than one that does
    not.
    """
    return record_notices(
        conn,
        _due_notices(conn, today=today, currency=currency, owner_id=owner_id),
        owner_id=owner_id,
    )


def record_notices(conn, notices, *, owner_id: int) -> list[dict]:
    """Write whatever of [notices] is wanted and not already said.

    Returns the ones actually written, which is usually none.

    ## Why this is a function of its own

    Phase 2 Stage 8. Two kinds of notice now come from outside the engine:
    a document that is running out of time and a reminder on a note both
    live in Django's tables, which Rule 3 keeps this module unable to read.
    So the sweep that reads them is `backend/lifepilot_api/sweeps.py`, and
    it hands `Notice` objects here.

    What must not be duplicated over there is the two rules this applies:
    **a channel the user switched off is never written** — an inbox that
    fills up with things somebody said they did not want is the same
    intrusion by a quieter route — and **the key is what stops a situation
    being reported twice**. Both were inline in `sync_notifications` and
    are now in one place with two callers.
    """
    preferences = notification_preferences(conn, owner_id=owner_id)
    if not preferences.enabled:
        return []

    written: list[dict] = []

    for notice in notices:
        if notice is None:
            continue
        if not preferences.wants(notice.kind):
            continue

        notice_id = db.add_notification(conn,
            key=notice.key,
            kind=notice.kind,
            title=notice.title,
            body=notice.body,
            quiet_title=notice.quiet_title,
            quiet_body=notice.quiet_body,
            target=notice.target,
            target_id=notice.target_id,
            template=notice.template,
            params=notice.params, owner_id=owner_id)
        # None means the key was already there, which is the ordinary
        # case and not worth telling anyone about again.
        if notice_id is not None:
            written.append(db.get_notification(conn, notice_id, owner_id=owner_id))

    return written


def _due_notices(conn, *, today: Date, currency: str | None, owner_id: int):
    """Everything true about this account that is worth saying."""
    month = notifications.month_key(today.year, today.month)

    yield from _budget_notices(conn, today=today, currency=currency, month=month,
                               owner_id=owner_id)
    yield from _savings_notices(conn, currency=currency, owner_id=owner_id)
    yield from _summary_notices(conn, today=today, currency=currency, owner_id=owner_id)


def _budget_notices(conn, *, today: Date, currency: str | None, month: str, owner_id: int):
    board = budget_board(conn, year=today.year, month=today.month, currency=currency,
                         owner_id=owner_id)

    # No budgets is not a budget of zero, and a month nobody has
    # budgeted is not a month to send alerts about.
    if board.is_empty:
        return

    everything = ([board.overall] if board.overall else []) + board.categories
    for progress in everything:
        notice = notifications.budget_notice(progress, month=month)
        if notice is not None:
            yield notice

    # A new month, once, and only when there is something in it.
    if today.day <= 3:
        yield notifications.budget_period_notice(
            month=month,
            month_name=notifications.month_name(today.month),
            count=len(everything),
        )


def _savings_notices(conn, *, currency: str | None, owner_id: int):
    board = savings_board(conn, currency=currency, owner_id=owner_id)

    for progress in [*board.active, *board.completed]:
        notice = notifications.savings_notice(progress)
        if notice is not None:
            yield notice


def _summary_notices(conn, *, today: Date, currency: str | None, owner_id: int):
    """Last month, once it is over and once there is something in it."""
    year, month = notifications.previous_month(today)
    window = periods.resolve(periods.MONTH, anchor=Date(year, month, 1))

    report = period_report(conn, window, currency=currency, today=today, owner_id=owner_id)
    if report.totals.count == 0:
        return

    code = currencies.get(report.currency)
    top = report.categories[0] if report.categories else None

    def shown(amount: int) -> str:
        # With the symbol: a notification is read on a lock screen with
        # no column header to say what the number is.
        return f"{code.symbol} {money.format_amount(amount, code)}".strip()

    yield notifications.monthly_summary_notice(
        month=notifications.month_key(year, month),
        month_name=notifications.month_name(month),
        income=shown(report.totals.income),
        expense=shown(report.totals.expense),
        top=(
            categories.label_for(top.category, categories.EXPENSE)
            if top is not None
            else None
        ),
        # The id as well as the label: the sentence stored here is
        # English, and the app names the category in the reader's own
        # language from this.
        top_category=top.category if top is not None else None,
    )


# --- an account's own categories -----------------------------------------
#
# Release 2 Phase E2, answering the half of §2 that a code-defined list
# cannot: categories *"configurable without application code changes for
# every new category"*. Reading is cheap and is what the validation sites
# call; the decision is in deleting one.


@dataclass(frozen=True, slots=True)
class Removal:
    """What deleting one of an account's categories did."""

    #: The category that is now gone.
    category: categories.Category

    #: Rows moved, per table, from `db.CATEGORY_HOLDERS`. Empty when
    #: nothing pointed at it.
    moved: dict[str, int]

    @property
    def total_moved(self) -> int:
        return sum(self.moved.values())


def own_categories(
    conn, *, owner_id: int, kind: str | None = None
) -> list[categories.Category]:
    """This account's own categories, for a validation site or a picker.

    Thin on purpose. It exists so that the five call sites inside this
    module say what they mean, and so that there is one place to put a
    cache if the read ever shows up in a profile — today it is a single
    indexed query per write, against a table with at most sixty rows.
    """
    return db.list_custom_categories(conn, owner_id=owner_id, kind=kind)


def create_custom_category(
    conn, *, owner_id: int, kind: str, label: str
) -> categories.Category:
    """Give this account a category of its own.

    Five refusals, in the order a person would hit them, each naming the
    field so a form can put the sentence under the box.

    The one worth explaining is **duplicate**, which compares slugs rather
    than labels and compares against the system list as well as the
    account's own. Slugs, because the slug is what becomes the id, so
    "Shule" and "  shule  " are the same category and the second one would
    collide on a key that is already taken. And against the system list,
    because a second tile reading *Food* is a worse outcome than being
    told no — even though `custom:food` and `food` are different ids and
    nothing would actually break.
    """
    side = _valid_kind(kind)
    name = (label or "").strip()

    slug = categories.slug_for(name)
    if not slug:
        raise categories.InvalidCategory("label", "category.custom.unreadable")
    if len(name) > categories.MAX_LABEL:
        raise categories.InvalidCategory(
            "label", "category.custom.too_long", limit=categories.MAX_LABEL
        )

    for shipped in categories.for_kind(side):
        if slug in (shipped.id, categories.slug_for(shipped.label)):
            raise categories.InvalidCategory(
                "label", "category.custom.duplicate", label=shipped.label
            )

    mine = own_categories(conn, owner_id=owner_id, kind=side)
    for existing in mine:
        if existing.id == f"{categories.CUSTOM_PREFIX}{slug}":
            raise categories.InvalidCategory(
                "label", "category.custom.duplicate", label=existing.label
            )

    if len(mine) >= categories.MAX_CUSTOM:
        raise categories.InvalidCategory(
            "label", "category.custom.limit", limit=categories.MAX_CUSTOM
        )

    db.add_custom_category(
        conn, owner_id=owner_id, kind=side, slug=slug, label=name
    )
    return categories.custom_category(name, side)


def delete_custom_category(
    conn,
    category_pk: int,
    *,
    owner_id: int,
    refile_to: str | None = None,
) -> Removal | None:
    """Remove one of this account's categories. None if it has no such one.

    ## Why it refuses instead of tidying up

    Rows point at a category -- transactions, budgets, schedules and
    keyword rules, all four of `db.CATEGORY_HOLDERS` -- and there are three
    possible answers. Refusing for ever is `RESTRICT`, and leaves somebody
    stuck with a category they no longer want. Quietly reassigning to
    `other` edits their records on their behalf, which is what §7 of the
    directive is about. So this refuses with a **count**, and accepts a
    [refile_to] the user chose: the edit still happens, and it happens
    because they asked for it the second time.

    ## The schedule is the one that bites

    A cancelled schedule left pointing at a category that no longer exists
    is merely untidy. An **active** one goes on writing transactions under
    it, every month, into a category no picker offers -- which is exactly
    the defect Phase E1 found in the seeded keyword rules, arriving by a
    different door. That is why `recurring_schedules` is in the registry
    and why the count is over the registry rather than over transactions.
    """
    mine = db.get_custom_category(conn, category_pk, owner_id=owner_id)
    if mine is None:
        return None

    held = db.category_holders(conn, mine.id, owner_id=owner_id)

    if held and refile_to is None:
        raise categories.InvalidCategory(
            "category",
            "category.custom.in_use",
            count=sum(held.values()),
            label=mine.label,
        )

    moved: dict[str, int] = {}
    if held:
        destination = _valid_category(
            refile_to,
            mine.kind,
            custom=[
                one
                for one in own_categories(conn, owner_id=owner_id, kind=mine.kind)
                if one.id != mine.id
            ],
        )
        moved = db.refile_category(
            conn, owner_id=owner_id, was=mine.id, now_is=destination
        )

    db.delete_custom_category(conn, category_pk, owner_id=owner_id)
    return Removal(category=mine, moved=moved)


# --- a financial position -------------------------------------------------
#
# Release 2 Phase I. Everything a person owns or owes, and the double entry
# underneath it. The rules are `positions.py`'s and the SQL is `db.py`'s;
# what is here is the orchestration neither of them may hold -- which
# ledger account a new asset gets, what an opening balance posts against,
# and what a correction does instead of overwriting.


#: What an opening balance may be dated, measured back from today.
#:
#: `positions.MAX_YEARS_BACK` as days, resolved here because the engine's
#: rules module has no clock in it (Rule 3's discipline applied to time:
#: `recurrence.py` imports no clock either).
def _valid_effective_date(value, *, field: str, today: Date | None = None) -> Date:
    """A date somebody can have been in this position on.

    Not in the future, and not sixty years back. The future one is the
    rule worth stating: an opening balance is what was *true* on a day,
    and a day that has not happened has no truth about it yet.
    """
    if value in (None, ""):
        raise positions.InvalidPosition(field, "position.date.required")

    when = _valid_date(value)
    now = today or Date.today()
    if when > now:
        raise positions.InvalidPosition(field, "position.date.in_future")

    earliest = now.replace(year=now.year - positions.MAX_YEARS_BACK)
    if when < earliest:
        raise positions.InvalidPosition(
            field, "position.date.too_old", limit=str(positions.MAX_YEARS_BACK)
        )
    return when


def _valid_minor(value, *, field: str, allow_negative: bool = False) -> int:
    """An amount, as an integer in a currency's minor unit.

    Rule 2 at the door. A string, a float or a `Decimal` arriving here is a
    caller that has already lost precision somewhere upstream, so the type
    is refused rather than coerced.
    """
    if isinstance(value, bool) or not isinstance(value, int):
        raise positions.InvalidPosition(field, "position.amount.not_a_number")
    if value < 0 and not allow_negative:
        raise positions.InvalidPosition(field, "position.amount.negative")
    return int(value)


def _equity_account(
    conn, *, system_key: str, currency: str, owner_id: int, now: str | None = None
) -> int:
    """The owner's equity account for [system_key] in [currency].

    Created on first use rather than when an account is opened, so a
    ledger holds no accounts nobody has posted to. One per currency — an
    entry is single-currency, so a shilling opening balance and a dollar
    one can never meet in the same equity account.
    """
    found = db.find_system_account(
        conn, system_key=system_key, currency=currency, owner_id=owner_id
    )
    if found is not None:
        return found["id"]

    return db.add_ledger_account(
        conn,
        name=system_key,
        classification=positions.EQUITY,
        currency=currency,
        system_key=system_key,
        owner_id=owner_id,
        now=now,
    )


def _post(
    conn,
    *,
    lines: list[positions.Line],
    entry_date: Date,
    currency: str,
    source: str,
    reference: str = "",
    memo: str = "",
    reverses_id: int = 0,
    owner_id: int,
    now: str | None = None,
) -> int:
    """Check an entry and write it. The only way a line reaches the table.

    `positions.balanced` is called **here** and not in `db.py`, because an
    unbalanced entry is a rule being broken and rules are the engine's.
    Nothing else in this module writes a journal line, so there is one
    place where the invariant can be lost and it is guarded.

    ## And every line is in the entry's currency

    The second invariant, and the one §8 of the directive names: multiple
    currencies, never incorrectly combined. An entry that debited a
    shilling account and credited a dollar one would **balance** — the
    integers would match — and mean nothing, because the two figures are
    not in the same unit. `positions.balanced` cannot catch that: it sees
    integers and has no idea which ledger account each belongs to.

    So the check lives here, where the chart is readable, and it is the
    reason a caller cannot build a cross-currency entry by accident.
    There are no exchange rates in this product, so there is no correct
    such entry to allow.
    """
    positions.balanced(lines)

    chart = {
        ledger["id"]: ledger
        for ledger in db.list_ledger_accounts(conn, owner_id=owner_id)
    }
    for line in lines:
        ledger = chart.get(line.ledger_account_id)
        if ledger is not None and ledger["currency"] != currency:
            raise positions.InvalidPosition(
                "lines",
                "position.currency.mixed",
                first=currency,
                second=ledger["currency"],
            )

    return db.add_journal_entry(
        conn,
        entry_date=entry_date,
        currency=currency,
        source=source,
        lines=[
            (line.ledger_account_id, line.debit_minor, line.credit_minor, line.memo)
            for line in lines
        ],
        reference=reference,
        memo=memo,
        reverses_id=reverses_id,
        owner_id=owner_id,
        now=now,
    )


def _open_with(
    conn,
    *,
    ledger_account_id: int,
    classification: str,
    currency: str,
    minor: int,
    effective_on: Date,
    reference: str,
    memo: str,
    owner_id: int,
    now: str | None = None,
) -> int | None:
    """Post the opening balance of one record, or nothing for zero.

    Zero is not an error and not an entry. Somebody opening an account
    with nothing in it has recorded the account, which is the useful part;
    an entry of zero against zero would be a dated statement that nothing
    happened.
    """
    if minor == 0:
        return None

    equity = _equity_account(
        conn,
        system_key=positions.OPENING_BALANCES,
        currency=currency,
        owner_id=owner_id,
        now=now,
    )
    lines = positions.opening_lines(
        ledger_account_id=ledger_account_id,
        equity_account_id=equity,
        classification=classification,
        minor=minor,
    )
    return _post(
        conn,
        lines=lines,
        entry_date=effective_on,
        currency=currency,
        source=positions.OPENING,
        reference=reference,
        memo=memo,
        owner_id=owner_id,
        now=now,
    )


# --- financial accounts ---------------------------------------------------


def create_financial_account(
    conn,
    *,
    name: str,
    account_type: str | None = None,
    institution: str = "",
    currency: str | None = None,
    description: str = "",
    opened_on=None,
    opening_balance_minor: int = 0,
    owner_id: int,
    today: Date | None = None,
    now: str | None = None,
) -> dict:
    """Open an account, with its opening balance if there is one.

    The ledger account and the domain row are created together and the
    opening entry is posted in the same call, because a financial account
    with no ledger account behind it is a record nothing can post to —
    a half-made thing that every later read would have to allow for.
    """
    checked_name = positions.valid_name(name)
    kind = positions.valid_account_type(account_type)
    code = _valid_currency(currency)
    where = positions.valid_text(
        institution, field="institution", limit=positions.MAX_INSTITUTION
    )
    note = positions.valid_text(
        description, field="description", limit=positions.MAX_DESCRIPTION
    )
    when = _valid_effective_date(opened_on, field="opened_on", today=today)
    # Negative is allowed: an overdrawn current account is a real opening
    # position, and refusing it would make somebody record a liability for
    # money they have simply spent.
    minor = _valid_minor(
        opening_balance_minor, field="opening_balance_minor", allow_negative=True
    )

    ledger_id = db.add_ledger_account(
        conn,
        name=checked_name,
        classification=positions.ASSET,
        currency=code,
        owner_id=owner_id,
        now=now,
    )
    account_id = db.add_financial_account(
        conn,
        name=checked_name,
        account_type=kind,
        institution=where,
        currency=code,
        description=note,
        opened_on=when,
        ledger_account_id=ledger_id,
        owner_id=owner_id,
        now=now,
    )
    _open_with(
        conn,
        ledger_account_id=ledger_id,
        classification=positions.ASSET,
        currency=code,
        minor=minor,
        effective_on=when,
        reference=f"financial_account:{account_id}",
        memo=checked_name,
        owner_id=owner_id,
        now=now,
    )

    return financial_account(conn, account_id, owner_id=owner_id)


def financial_account(conn, account_id: int, *, owner_id: int) -> dict | None:
    """One account, with the balance its ledger says it has."""
    found = db.get_financial_account(conn, account_id, owner_id=owner_id)
    if found is None:
        return None

    balances = db.ledger_balances(conn, owner_id=owner_id)
    return _with_balance(found, balances)


def list_financial_accounts(
    conn, *, owner_id: int, include_inactive: bool = False
) -> list[dict]:
    balances = db.ledger_balances(conn, owner_id=owner_id)
    return [
        _with_balance(row, balances)
        for row in db.list_financial_accounts(
            conn, owner_id=owner_id, include_inactive=include_inactive
        )
    ]


def _with_balance(row: dict, balances: dict[int, int]) -> dict:
    """A domain row plus what the ledger makes of it.

    `current_balance_minor` is a **read**, never a column — see
    `positions.py`'s "a balance is a history, added up". Zero for an
    account with no entries is the truth rather than a missing value.
    """
    return {
        **row,
        "current_balance_minor": balances.get(row["ledger_account_id"], 0),
    }


def update_financial_account(
    conn,
    account_id: int,
    *,
    name: str | None = None,
    account_type: str | None = None,
    institution: str | None = None,
    description: str | None = None,
    opened_on=None,
    is_active: bool | None = None,
    owner_id: int,
    today: Date | None = None,
    now: str | None = None,
) -> dict | None:
    """Correct an account's description. **Never its balance.**

    The currency is not editable either, and that is the load-bearing
    omission: entries are already posted in it, and changing the label on
    a ledger whose history is in shillings would relabel every figure
    behind it without converting one of them. Somebody whose account is in
    the wrong currency closes it and opens the right one, which leaves the
    old entries standing and is what an audit trail is for.
    """
    current = db.get_financial_account(conn, account_id, owner_id=owner_id)
    if current is None:
        return None

    checked_name = (
        positions.valid_name(name) if name is not None else current["name"]
    )
    kind = (
        positions.valid_account_type(account_type)
        if account_type is not None
        else current["account_type"]
    )
    where = (
        positions.valid_text(
            institution, field="institution", limit=positions.MAX_INSTITUTION
        )
        if institution is not None
        else current["institution"]
    )
    note = (
        positions.valid_text(
            description, field="description", limit=positions.MAX_DESCRIPTION
        )
        if description is not None
        else current["description"]
    )
    when = (
        _valid_effective_date(opened_on, field="opened_on", today=today)
        if opened_on is not None
        else _valid_date(current["opened_on"])
    )

    db.update_financial_account(
        conn,
        account_id,
        name=checked_name,
        account_type=kind,
        institution=where,
        currency=current["currency"],
        description=note,
        opened_on=when,
        is_active=current["is_active"] if is_active is None else bool(is_active),
        owner_id=owner_id,
        now=now,
    )
    return financial_account(conn, account_id, owner_id=owner_id)


# --- assets ---------------------------------------------------------------


def create_asset(
    conn,
    *,
    name: str,
    category: str | None = None,
    description: str = "",
    currency: str | None = None,
    value_minor: int = 0,
    valued_on=None,
    acquired_on=None,
    owner_id: int,
    today: Date | None = None,
    now: str | None = None,
) -> dict:
    """Record something somebody owns, at what they say it is worth."""
    checked_name = positions.valid_name(name)
    kind = positions.valid_asset_category(category)
    code = _valid_currency(currency)
    note = positions.valid_text(
        description, field="description", limit=positions.MAX_DESCRIPTION
    )
    valued = _valid_effective_date(valued_on, field="valued_on", today=today)
    acquired = (
        _valid_effective_date(acquired_on, field="acquired_on", today=today)
        if acquired_on not in (None, "")
        else None
    )
    # A valuation before the thing was acquired is a date somebody typed
    # wrong, and it is worth catching: the two fields are next to each
    # other on the form and a year is easy to transpose.
    if acquired is not None and valued < acquired:
        raise positions.InvalidPosition("valued_on", "position.acquired.after_valued")

    minor = _valid_minor(value_minor, field="value_minor")

    ledger_id = db.add_ledger_account(
        conn,
        name=checked_name,
        classification=positions.ASSET,
        currency=code,
        owner_id=owner_id,
        now=now,
    )
    asset_id = db.add_asset(
        conn,
        name=checked_name,
        category=kind,
        description=note,
        currency=code,
        acquired_on=acquired,
        valued_on=valued,
        ledger_account_id=ledger_id,
        owner_id=owner_id,
        now=now,
    )
    _open_with(
        conn,
        ledger_account_id=ledger_id,
        classification=positions.ASSET,
        currency=code,
        minor=minor,
        effective_on=valued,
        reference=f"asset:{asset_id}",
        memo=checked_name,
        owner_id=owner_id,
        now=now,
    )

    return asset(conn, asset_id, owner_id=owner_id)


def asset(conn, asset_id: int, *, owner_id: int) -> dict | None:
    found = db.get_asset(conn, asset_id, owner_id=owner_id)
    if found is None:
        return None

    balances = db.ledger_balances(conn, owner_id=owner_id)
    return {
        **_with_balance(found, balances),
        "document_ids": db.asset_documents(conn, asset_id, owner_id=owner_id),
    }


def list_assets(conn, *, owner_id: int, include_inactive: bool = False) -> list[dict]:
    balances = db.ledger_balances(conn, owner_id=owner_id)
    return [
        _with_balance(row, balances)
        for row in db.list_assets(
            conn, owner_id=owner_id, include_inactive=include_inactive
        )
    ]


def revalue_asset(
    conn,
    asset_id: int,
    *,
    value_minor: int,
    valued_on=None,
    memo: str = "",
    owner_id: int,
    today: Date | None = None,
    now: str | None = None,
) -> dict | None:
    """Restate what an asset is worth, keeping every figure before it.

    ## Why this is an entry and not an UPDATE

    The directive asks for dated valuation records with the history
    preserved. A `current_value_minor` column overwritten in place would
    destroy exactly that, and a separate `asset_valuations` table would be
    a second history beside the journal — two places to read a figure
    from, which is the thing `savings.py` refused for the same reason.

    So a valuation is a journal entry for the **difference**, posted
    against `revaluations` equity rather than against the opening-balance
    account. That keeps the restatement out of what somebody started with,
    and keeps a revalued plot of land from ever looking like income: no
    category, no `transactions` row, nothing `reports.py` can see.
    """
    current = db.get_asset(conn, asset_id, owner_id=owner_id)
    if current is None:
        return None

    minor = _valid_minor(value_minor, field="value_minor")
    valued = _valid_effective_date(valued_on, field="valued_on", today=today)
    note = positions.valid_text(memo, field="memo", limit=positions.MAX_DESCRIPTION)

    balances = db.ledger_balances(conn, owner_id=owner_id)
    was = balances.get(current["ledger_account_id"], 0)

    lines = positions.restatement_lines(
        ledger_account_id=current["ledger_account_id"],
        equity_account_id=_equity_account(
            conn,
            system_key=positions.REVALUATIONS,
            currency=current["currency"],
            owner_id=owner_id,
            now=now,
        ),
        classification=positions.ASSET,
        was_minor=was,
        now_minor=minor,
    )
    if lines:
        _post(
            conn,
            lines=lines,
            entry_date=valued,
            currency=current["currency"],
            source=positions.VALUATION,
            reference=f"asset:{asset_id}",
            memo=note or current["name"],
            owner_id=owner_id,
            now=now,
        )

    # The date moves even when the figure did not: "I looked at this again
    # in March and it is still worth the same" is a fact worth keeping.
    db.update_asset(
        conn,
        asset_id,
        name=current["name"],
        category=current["category"],
        description=current["description"],
        currency=current["currency"],
        acquired_on=current["acquired_on"],
        valued_on=valued,
        is_active=current["is_active"],
        owner_id=owner_id,
        now=now,
    )
    return asset(conn, asset_id, owner_id=owner_id)


def update_asset(
    conn,
    asset_id: int,
    *,
    name: str | None = None,
    category: str | None = None,
    description: str | None = None,
    acquired_on=None,
    is_active: bool | None = None,
    owner_id: int,
    today: Date | None = None,
    now: str | None = None,
) -> dict | None:
    """Correct what an asset *is*. Its value moves through [revalue_asset]."""
    current = db.get_asset(conn, asset_id, owner_id=owner_id)
    if current is None:
        return None

    acquired = (
        _valid_effective_date(acquired_on, field="acquired_on", today=today)
        if acquired_on not in (None, "")
        else (_valid_date(current["acquired_on"]) if current["acquired_on"] else None)
    )

    db.update_asset(
        conn,
        asset_id,
        name=positions.valid_name(name) if name is not None else current["name"],
        category=(
            positions.valid_asset_category(category)
            if category is not None
            else current["category"]
        ),
        description=(
            positions.valid_text(
                description, field="description", limit=positions.MAX_DESCRIPTION
            )
            if description is not None
            else current["description"]
        ),
        currency=current["currency"],
        acquired_on=acquired,
        valued_on=_valid_date(current["valued_on"]),
        is_active=current["is_active"] if is_active is None else bool(is_active),
        owner_id=owner_id,
        now=now,
    )
    return asset(conn, asset_id, owner_id=owner_id)


# --- liabilities ----------------------------------------------------------


def create_liability(
    conn,
    *,
    name: str,
    category: str | None = None,
    lender: str = "",
    currency: str | None = None,
    original_minor: int = 0,
    outstanding_minor: int = 0,
    interest_rate_bp: int | None = None,
    repayment: str = "",
    description: str = "",
    opened_on=None,
    owner_id: int,
    today: Date | None = None,
    now: str | None = None,
) -> dict:
    """Record something somebody owes, at what is left of it.

    Two amounts, and they are different facts. `original_minor` is what
    was borrowed and does not change; the **outstanding** figure is what
    the opening entry posts, because that is the liability today. A
    mortgage taken out at 40,000,000 with 12,000,000 left is one record
    with both numbers, and only the second belongs in the position.
    """
    checked_name = positions.valid_name(name)
    kind = positions.valid_liability_category(category)
    code = _valid_currency(currency)
    who = positions.valid_text(lender, field="lender", limit=positions.MAX_INSTITUTION)
    note = positions.valid_text(
        description, field="description", limit=positions.MAX_DESCRIPTION
    )
    terms = positions.valid_text(
        repayment, field="repayment", limit=positions.MAX_DESCRIPTION
    )
    rate = positions.valid_rate_bp(interest_rate_bp)
    when = _valid_effective_date(opened_on, field="opened_on", today=today)
    original = _valid_minor(original_minor, field="original_minor")
    outstanding = _valid_minor(outstanding_minor, field="outstanding_minor")

    ledger_id = db.add_ledger_account(
        conn,
        name=checked_name,
        classification=positions.LIABILITY,
        currency=code,
        owner_id=owner_id,
        now=now,
    )
    liability_id = db.add_liability(
        conn,
        name=checked_name,
        category=kind,
        lender=who,
        currency=code,
        original_minor=original,
        interest_rate_bp=rate,
        repayment=terms,
        description=note,
        opened_on=when,
        ledger_account_id=ledger_id,
        owner_id=owner_id,
        now=now,
    )
    _open_with(
        conn,
        ledger_account_id=ledger_id,
        classification=positions.LIABILITY,
        currency=code,
        minor=outstanding,
        effective_on=when,
        reference=f"liability:{liability_id}",
        memo=checked_name,
        owner_id=owner_id,
        now=now,
    )

    return liability(conn, liability_id, owner_id=owner_id)


def liability(conn, liability_id: int, *, owner_id: int) -> dict | None:
    found = db.get_liability(conn, liability_id, owner_id=owner_id)
    if found is None:
        return None

    balances = db.ledger_balances(conn, owner_id=owner_id)
    return {
        **found,
        "outstanding_minor": balances.get(found["ledger_account_id"], 0),
    }


def list_liabilities(
    conn, *, owner_id: int, include_inactive: bool = False
) -> list[dict]:
    balances = db.ledger_balances(conn, owner_id=owner_id)
    return [
        {**row, "outstanding_minor": balances.get(row["ledger_account_id"], 0)}
        for row in db.list_liabilities(
            conn, owner_id=owner_id, include_inactive=include_inactive
        )
    ]


def adjust_liability(
    conn,
    liability_id: int,
    *,
    outstanding_minor: int,
    effective_on=None,
    memo: str = "",
    owner_id: int,
    today: Date | None = None,
    now: str | None = None,
) -> dict | None:
    """Restate what is left to pay, keeping what it was before.

    The same mechanism [revalue_asset] uses and for the same reason: the
    difference is posted, the history stands, and nothing in `reports.py`
    can see it. A repayment recorded as an ordinary expense **and** an
    adjustment here would be double counting, which is why Phase 2 posts
    repayments automatically and this phase does not pretend to.
    """
    current = db.get_liability(conn, liability_id, owner_id=owner_id)
    if current is None:
        return None

    minor = _valid_minor(outstanding_minor, field="outstanding_minor")
    when = _valid_effective_date(effective_on, field="effective_on", today=today)
    note = positions.valid_text(memo, field="memo", limit=positions.MAX_DESCRIPTION)

    balances = db.ledger_balances(conn, owner_id=owner_id)
    lines = positions.restatement_lines(
        ledger_account_id=current["ledger_account_id"],
        equity_account_id=_equity_account(
            conn,
            system_key=positions.REVALUATIONS,
            currency=current["currency"],
            owner_id=owner_id,
            now=now,
        ),
        classification=positions.LIABILITY,
        was_minor=balances.get(current["ledger_account_id"], 0),
        now_minor=minor,
    )
    if lines:
        _post(
            conn,
            lines=lines,
            entry_date=when,
            currency=current["currency"],
            source=positions.ADJUSTMENT,
            reference=f"liability:{liability_id}",
            memo=note or current["name"],
            owner_id=owner_id,
            now=now,
        )

    return liability(conn, liability_id, owner_id=owner_id)


def update_liability(
    conn,
    liability_id: int,
    *,
    name: str | None = None,
    category: str | None = None,
    lender: str | None = None,
    original_minor: int | None = None,
    interest_rate_bp: int | None = None,
    repayment: str | None = None,
    description: str | None = None,
    opened_on=None,
    is_active: bool | None = None,
    owner_id: int,
    today: Date | None = None,
    now: str | None = None,
) -> dict | None:
    """Correct the terms. The outstanding balance moves through
    [adjust_liability]."""
    current = db.get_liability(conn, liability_id, owner_id=owner_id)
    if current is None:
        return None

    db.update_liability(
        conn,
        liability_id,
        name=positions.valid_name(name) if name is not None else current["name"],
        category=(
            positions.valid_liability_category(category)
            if category is not None
            else current["category"]
        ),
        lender=(
            positions.valid_text(
                lender, field="lender", limit=positions.MAX_INSTITUTION
            )
            if lender is not None
            else current["lender"]
        ),
        currency=current["currency"],
        original_minor=(
            _valid_minor(original_minor, field="original_minor")
            if original_minor is not None
            else current["original_minor"]
        ),
        interest_rate_bp=(
            positions.valid_rate_bp(interest_rate_bp)
            if interest_rate_bp is not None
            else current["interest_rate_bp"]
        ),
        repayment=(
            positions.valid_text(
                repayment, field="repayment", limit=positions.MAX_DESCRIPTION
            )
            if repayment is not None
            else current["repayment"]
        ),
        description=(
            positions.valid_text(
                description, field="description", limit=positions.MAX_DESCRIPTION
            )
            if description is not None
            else current["description"]
        ),
        opened_on=(
            _valid_effective_date(opened_on, field="opened_on", today=today)
            if opened_on is not None
            else _valid_date(current["opened_on"])
        ),
        is_active=current["is_active"] if is_active is None else bool(is_active),
        owner_id=owner_id,
        now=now,
    )
    return liability(conn, liability_id, owner_id=owner_id)


#: What an opening balance can be recorded against, and how to reach it.
#:
#: The three domain tables, by the name the API and the app use for them.
#: A table added later is a line here, which is what keeps
#: `record_opening_balance` from growing a fourth branch of `if`.
OPENING_TARGETS = {
    "account": (
        db.get_financial_account,
        positions.ASSET,
        "financial_account",
    ),
    "asset": (db.get_asset, positions.ASSET, "asset"),
    "liability": (db.get_liability, positions.LIABILITY, "liability"),
}


def record_opening_balance(
    conn,
    *,
    kind: str,
    record_id: int,
    amount_minor: int,
    effective_on=None,
    owner_id: int,
    today: Date | None = None,
    now: str | None = None,
) -> dict | None:
    """Give a record its opening balance after the fact.

    ## Why this exists separately from creating the record

    §7 of the directive asks that somebody be able to **skip** a category
    during setup and finish later: set up the accounts today, find the
    loan statement next week. A record created with no balance is a real,
    useful record — it names something that exists — and this is how the
    figure arrives afterwards.

    ## It refuses a second one

    Once a record has an opening balance, changing it is an **adjustment**
    or a **reversal**, both of which leave the first figure standing. That
    is §7's "auditable process" in one rule: overwriting an opening
    balance would destroy the only evidence that it was ever different,
    and the whole of §8's audit history exists to prevent exactly that.

    The refusal says so, and names the thing to do instead.
    """
    target = OPENING_TARGETS.get(str(kind))
    if target is None:
        raise positions.InvalidPosition("kind", "position.unknown")

    read, classification, reference = target
    record = read(conn, int(record_id), owner_id=owner_id)
    if record is None:
        return None

    already = [
        entry
        for entry in db.list_journal_entries(conn, owner_id=owner_id, limit=1000)
        if entry["source"] == positions.OPENING
        and entry["reference"] == f"{reference}:{int(record_id)}"
    ]
    if already:
        raise positions.InvalidPosition(
            "amount_minor", "position.opening.already_set"
        )

    minor = _valid_minor(
        amount_minor,
        field="amount_minor",
        # An overdrawn account opens negative; a liability and an asset
        # do not.
        allow_negative=classification == positions.ASSET and kind == "account",
    )
    when = _valid_effective_date(effective_on, field="effective_on", today=today)

    _open_with(
        conn,
        ledger_account_id=record["ledger_account_id"],
        classification=classification,
        currency=record["currency"],
        minor=minor,
        effective_on=when,
        reference=f"{reference}:{int(record_id)}",
        memo=record["name"],
        owner_id=owner_id,
        now=now,
    )

    return {
        "account": financial_account,
        "asset": asset,
        "liability": liability,
    }[kind](conn, int(record_id), owner_id=owner_id)


# --- corrections ----------------------------------------------------------


def reverse_entry(
    conn,
    entry_id: int,
    *,
    memo: str = "",
    owner_id: int,
    now: str | None = None,
) -> dict | None:
    """Undo an entry by posting its opposite, keeping both.

    ## Why not a delete

    §7 of the directive asks that opening balances be editable "through an
    auditable process", and §8 asks for reversals and adjustments. A
    `DELETE` satisfies neither: the figure changes and nothing records
    that it did, which is precisely the state somebody checking their own
    books needs to be able to rule out.

    So the original stays, its mirror image is posted beside it dated the
    same day, and the two net to nothing. `reverses_id` points back, so a
    reader can see which pair belongs together.

    Reversing a reversal is refused. It is always expressible as a fresh
    entry, and allowing it would make the chain of corrections something a
    reader has to walk rather than read.
    """
    original = db.get_journal_entry(conn, entry_id, owner_id=owner_id)
    if original is None:
        return None
    if original["source"] == positions.REVERSAL:
        raise positions.InvalidPosition("entry_id", "position.entry.not_reversible")

    already = [
        entry
        for entry in db.list_journal_entries(conn, owner_id=owner_id, limit=1000)
        if entry["reverses_id"] == int(entry_id)
    ]
    if already:
        raise positions.InvalidPosition("entry_id", "position.entry.already_reversed")

    lines = [
        positions.Line(
            ledger_account_id=line["ledger_account_id"],
            debit_minor=line["debit_minor"],
            credit_minor=line["credit_minor"],
            memo=line["memo"],
        )
        for line in db.journal_lines_of(conn, entry_id, owner_id=owner_id)
    ]
    posted = _post(
        conn,
        lines=positions.reversing(lines),
        entry_date=_valid_date(original["entry_date"]),
        currency=original["currency"],
        source=positions.REVERSAL,
        reference=original["reference"],
        memo=memo or original["memo"],
        reverses_id=int(entry_id),
        owner_id=owner_id,
        now=now,
    )
    return db.get_journal_entry(conn, posted, owner_id=owner_id)


# --- what it all adds up to ----------------------------------------------


def financial_position(conn, *, owner_id: int) -> dict:
    """What somebody owns, owes and is worth — one figure per currency.

    ## Why it is a list and not a total

    There are no exchange rates in this product. `reports.py` already
    refuses to add a dollar to a shilling (`totals` is a list, one entry
    per currency) and this is the same refusal: a position in two
    currencies is two positions, reported side by side, and the app shows
    them that way.

    ## `balances` is the proof, not decoration

    Each currency carries whether `assets = liabilities + net worth` held
    for it. It is computed from the three sums rather than asserted, so a
    ledger that somehow went out of balance **says so** on the screen that
    reads it rather than quietly reporting a wrong net worth.
    """
    accounts = list_financial_accounts(conn, owner_id=owner_id)
    held = list_assets(conn, owner_id=owner_id)
    owed = list_liabilities(conn, owner_id=owner_id)
    chart = db.list_ledger_accounts(conn, owner_id=owner_id)
    balances = db.ledger_balances(conn, owner_id=owner_id)

    by_currency: dict[str, dict[str, int]] = {}
    for ledger in chart:
        tally = by_currency.setdefault(
            ledger["currency"], {"assets": 0, "liabilities": 0, "equity": 0}
        )
        amount = balances.get(ledger["id"], 0)
        if ledger["classification"] == positions.ASSET:
            tally["assets"] += amount
        elif ledger["classification"] == positions.LIABILITY:
            tally["liabilities"] += amount
        else:
            tally["equity"] += amount

    totals = [
        {
            "currency": code,
            "assets_minor": tally["assets"],
            "liabilities_minor": tally["liabilities"],
            "net_worth_minor": positions.net_worth(
                assets_minor=tally["assets"], liabilities_minor=tally["liabilities"]
            ),
            "balances": positions.equation_holds(
                assets_minor=tally["assets"],
                liabilities_minor=tally["liabilities"],
                equity_minor=tally["equity"],
            ),
        }
        for code, tally in sorted(by_currency.items())
    ]

    return {
        "totals": totals,
        "accounts": accounts,
        "assets": held,
        "liabilities": owed,
        # What the review step warns about: cash already counted as an
        # account and recorded again as an asset. Reported rather than
        # refused — see `positions.duplicates_an_account`.
        "possible_duplicates": [
            row["id"]
            for row in held
            if positions.duplicates_an_account(
                row["category"], holds_accounts=bool(accounts)
            )
        ],
        "is_empty": not (accounts or held or owed),
    }


def position_history(
    conn, *, owner_id: int, limit: int = 50, offset: int = 0
) -> dict:
    """Every entry behind the position, newest first, with its lines.

    The audit history §8 asks for. A reader can see what was posted, when
    it took effect, why, and — for a reversal — which entry it undoes.
    """
    entries = db.list_journal_entries(
        conn, owner_id=owner_id, limit=limit, offset=offset
    )
    chart = {
        ledger["id"]: ledger
        for ledger in db.list_ledger_accounts(conn, owner_id=owner_id)
    }

    return {
        "count": len(entries),
        "total": db.count_journal_entries(conn, owner_id=owner_id),
        "entries": [
            {
                **entry,
                "lines": [
                    {
                        **line,
                        "ledger_account_name": chart.get(
                            line["ledger_account_id"], {}
                        ).get("name", ""),
                        "classification": chart.get(
                            line["ledger_account_id"], {}
                        ).get("classification", ""),
                        # The key, not a sentence. A system account's
                        # `name` column holds its key -- `opening_balances`
                        # -- because the engine has no reader to word it
                        # for, so the edge words it from `positions.LABELS`
                        # and an account named after somebody's own record
                        # is left exactly as they typed it.
                        "system_key": chart.get(
                            line["ledger_account_id"], {}
                        ).get("system_key", ""),
                    }
                    for line in db.journal_lines_of(
                        conn, entry["id"], owner_id=owner_id
                    )
                ],
            }
            for entry in entries
        ],
    }
