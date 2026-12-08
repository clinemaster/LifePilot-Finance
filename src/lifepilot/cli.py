"""Command-line interface.

Run `lifepilot --help`, or `python -m lifepilot --help` without installing.

## Two languages

Everything this file prints comes from `phrases.py`, in English or
Kiswahili. The language is settled before the parser is built — the help
text is part of the parser, so it has to be — from, in order:
`--language`, `$LIFEPILOT_LANGUAGE`, the machine's own locale, English.

What is *typed* stays English in both: `lifepilot add`, `--month`,
`--from`. A command name is an interface contract in the same way a JSON
field name is, and a flag that changed with a locale would make every
example in every README wrong for half its readers. `phrases.py` says
more about where that line sits.
"""

from __future__ import annotations

import argparse
import sys
from datetime import date as Date

from . import categorize, db, importers, phrases, refusals, reports, web, wording
from .dialect import Connection
from .models import UNCATEGORIZED, Budget, Rule, Transaction, parse_date
from .money import format_money, parse_money


def _(code: str, language: str, /, **parts) -> str:
    """One phrase. Short because it appears on nearly every line below."""
    return phrases.written(code, language, **parts)


# --- output helpers -------------------------------------------------------


def _table(
    headers: list[str],
    rows: list[list[str]],
    *,
    right: set[int] = frozenset(),
    language: str = wording.ENGLISH,
) -> str:
    if not rows:
        return _("cli.nothing_to_show", language)
    widths = [len(h) for h in headers]
    for row in rows:
        for i, cell in enumerate(row):
            widths[i] = max(widths[i], len(cell))

    def fmt(cells: list[str]) -> str:
        return "  ".join(
            cell.rjust(widths[i]) if i in right else cell.ljust(widths[i])
            for i, cell in enumerate(cells)
        ).rstrip()

    lines = [fmt(headers), "  ".join("-" * w for w in widths)]
    lines.extend(fmt(row) for row in rows)
    return "\n".join(lines)


def _columns(language: str, *codes: str) -> list[str]:
    """Table headings, which this interface prints in capitals.

    Codes are spelled in full at the call sites rather than built from a
    suffix here. That is deliberate: `tests/test_phrases.py` reads the
    source and checks every code against the catalogue, and a code
    assembled at runtime is a code that test cannot see.

    Kiswahili headings are longer than their English counterparts and a
    column is as wide as its widest cell, so `_table` absorbs the
    difference. Nothing is truncated to fit: a heading cut to
    "KILICHOTUM..." would be worse than a wider table.
    """
    return [_(code, language) for code in codes]


def _bar(share: float, width: int = 20) -> str:
    filled = max(0, min(width, round(share * width)))
    return "#" * filled + "." * (width - filled)


def _resolve_range(args: argparse.Namespace) -> tuple[str | None, str | None]:
    """Turn --month / --from / --to into inclusive ISO bounds."""
    if getattr(args, "month", None):
        return reports.month_bounds(args.month)
    start = parse_date(args.start).isoformat() if getattr(args, "start", None) else None
    end = parse_date(args.end).isoformat() if getattr(args, "end", None) else None
    return start, end


def _range_label(start: str | None, end: str | None, language: str) -> str:
    if start and end:
        return _("range.between", language, start=start, end=end)
    if start:
        return _("range.since", language, start=start)
    if end:
        return _("range.until", language, end=end)
    return _("range.all", language)


# --- commands -------------------------------------------------------------


def cmd_init(args: argparse.Namespace, conn: Connection) -> int:
    language = args.language
    path = db.resolve_db_path(args.db)
    added = 0 if args.no_seed else categorize.seed_default_rules(conn,
                                                                 owner_id=db.local_owner(conn))
    print(_("cli.init.ready", language, path=path))
    if added:
        print(_("cli.init.seeded", language, count=added))
    return 0


def cmd_add(args: argparse.Namespace, conn: Connection) -> int:
    language = args.language
    tx = Transaction(
        date=parse_date(args.date) if args.date else Date.today(),
        description=args.description,
        amount_cents=parse_money(args.amount),
        account=args.account,
        category=args.category or categorize.categorize(args.description, db.list_rules(conn,
                                                                                        owner_id=db.local_owner(conn))),
        notes=args.notes or "",
    )
    tx_id = db.add_transaction(conn, tx, owner_id=db.local_owner(conn))
    if tx_id is None:
        print(_("cli.add.duplicate", language))
        return 1
    print(
        _(
            "cli.add.added",
            language,
            id=tx_id,
            date=tx.date,
            description=tx.description,
            amount=format_money(tx.amount_cents),
            category=tx.category,
        )
    )
    return 0


def cmd_import(args: argparse.Namespace, conn: Connection) -> int:
    language = args.language
    try:
        result = importers.read_csv(
            args.path,
            account=args.account,
            date_column=args.date_column,
            description_column=args.description_column,
            amount_column=args.amount_column,
            flip_signs=args.flip_signs,
        )
    except (OSError, ValueError) as exc:
        print(_("cli.import.failed", language, message=exc), file=sys.stderr)
        return 2

    rules = db.list_rules(conn, owner_id=db.local_owner(conn))
    for tx in result.transactions:
        tx.category = categorize.categorize(tx.description, rules)

    for warning in result.warnings:
        print(_("cli.warning", language, message=warning), file=sys.stderr)

    if args.dry_run:
        rows = [
            [tx.date.isoformat(), tx.description[:40], format_money(tx.amount_cents), tx.category]
            for tx in result.transactions[: args.limit]
        ]
        print(
            _table(
                _columns(
                    language,
                    "cli.column.date",
                    "cli.column.description",
                    "cli.column.amount",
                    "cli.column.category",
                ),
                rows,
                right={2},
                language=language,
            )
        )
        print(
            "\n"
            + _("cli.import.dry_run", language, count=len(result.transactions))
        )
        return 0

    inserted, skipped = db.add_transactions(conn, result.transactions,
                                            owner_id=db.local_owner(conn))
    print(
        _("cli.import.imported", language, count=inserted, account=args.account)
    )
    if skipped:
        print(_("cli.import.skipped", language, count=skipped))
    uncategorized = sum(1 for tx in result.transactions if tx.category == UNCATEGORIZED)
    if uncategorized:
        print(_("cli.import.uncategorized", language, count=uncategorized))
    return 0


def cmd_list(args: argparse.Namespace, conn: Connection) -> int:
    language = args.language
    start, end = _resolve_range(args)
    txs = db.list_transactions(conn,
        start=start,
        end=end,
        category=args.category,
        account=args.account,
        search=args.search,
        limit=args.limit, owner_id=db.local_owner(conn))
    rows = [
        [
            str(tx.id),
            tx.date.isoformat(),
            tx.description[:44],
            format_money(tx.amount_cents),
            tx.category,
            tx.account,
        ]
        for tx in txs
    ]
    print(
        _table(
            _columns(
                language,
                "cli.column.id",
                "cli.column.date",
                "cli.column.description",
                "cli.column.amount",
                "cli.column.category",
                "cli.column.account",
            ),
            rows,
            right={0, 3},
            language=language,
        )
    )
    if txs:
        total = sum(tx.amount_cents for tx in txs)
        print(
            "\n"
            + _(
                "cli.list.footer",
                language,
                count=len(txs),
                net=format_money(total),
            )
        )
    return 0


def cmd_recategorize(args: argparse.Namespace, conn: Connection) -> int:
    language = args.language
    changed = categorize.apply_rules(conn, only_uncategorized=not args.all,
                                     owner_id=db.local_owner(conn))
    scope = _(
        "cli.recategorize.scope.all" if args.all else "cli.recategorize.scope.uncategorized",
        language,
    )
    print(_("cli.recategorize.done", language, count=changed, scope=scope))
    return 0


def cmd_set_category(args: argparse.Namespace, conn: Connection) -> int:
    language = args.language
    if not db.set_category(conn, args.id, args.category, owner_id=db.local_owner(conn)):
        print(_("cli.transaction.missing", language, id=args.id), file=sys.stderr)
        return 1
    print(
        _("cli.transaction.recategorized", language, id=args.id, category=args.category)
    )
    return 0


def cmd_delete(args: argparse.Namespace, conn: Connection) -> int:
    language = args.language
    if not db.delete_transaction(conn, args.id, owner_id=db.local_owner(conn)):
        print(_("cli.transaction.missing", language, id=args.id), file=sys.stderr)
        return 1
    print(_("cli.transaction.deleted", language, id=args.id))
    return 0


def cmd_rules(args: argparse.Namespace, conn: Connection) -> int:
    language = args.language
    if args.rules_action == "list":
        rows = [
            [
                str(r.id),
                r.pattern,
                r.category,
                str(r.priority),
                _(
                    "cli.rule.kind.regex" if r.is_regex else "cli.rule.kind.text",
                    language,
                ),
            ]
            for r in db.list_rules(conn, owner_id=db.local_owner(conn))
        ]
        print(
            _table(
                _columns(
                    language,
                    "cli.column.id",
                    "cli.column.pattern",
                    "cli.column.category",
                    "cli.column.priority",
                    "cli.column.kind",
                ),
                rows,
                right={0, 3},
                language=language,
            )
        )
        return 0

    if args.rules_action == "add":
        rule = Rule(
            pattern=args.pattern,
            category=args.category,
            priority=args.priority,
            is_regex=args.regex,
        )
        rule_id = db.add_rule(conn, rule, owner_id=db.local_owner(conn))
        if rule_id is None:
            print(_("cli.rule.duplicate", language))
            return 1
        print(
            _(
                "cli.rule.added",
                language,
                id=rule_id,
                pattern=rule.pattern,
                category=rule.category,
            )
        )
        return 0

    if args.rules_action == "rm":
        if not db.delete_rule(conn, args.id, owner_id=db.local_owner(conn)):
            print(_("cli.rule.missing", language, id=args.id), file=sys.stderr)
            return 1
        print(_("cli.rule.deleted", language, id=args.id))
        return 0

    if args.rules_action == "seed":
        print(
            _("cli.rule.seeded", language, count=categorize.seed_default_rules(conn,
                                                                               owner_id=db.local_owner(conn)))
        )
        return 0

    return 2


def cmd_budget(args: argparse.Namespace, conn: Connection) -> int:
    language = args.language
    if args.budget_action == "list":
        rows = [[b.category, format_money(b.monthly_cents)] for b in db.list_budgets(conn,
                                                                                     owner_id=db.local_owner(conn))]
        print(
            _table(
                _columns(language, "cli.column.category", "cli.column.monthly"),
                rows,
                right={1},
                language=language,
            )
        )
        return 0

    if args.budget_action == "set":
        cents = abs(parse_money(args.amount))
        db.set_budget(conn, Budget(category=args.category, monthly_cents=cents),
                      owner_id=db.local_owner(conn))
        print(
            _(
                "cli.budget.set",
                language,
                category=args.category,
                amount=format_money(cents),
            )
        )
        return 0

    if args.budget_action == "rm":
        if not db.delete_budget(conn, args.category, owner_id=db.local_owner(conn)):
            print(
                _("cli.budget.missing", language, category=args.category),
                file=sys.stderr,
            )
            return 1
        print(_("cli.budget.removed", language, category=args.category))
        return 0

    return 2


def _figure(label: str, value: str) -> str:
    """One line of a summary block, label left and figure right.

    The label is padded rather than the figure placed at a fixed column,
    because a Kiswahili label is longer than its English counterpart and
    a hard column would put "Kilichowekwa akiba" through the number.
    """
    return f"  {label}  {value:>14}"


def cmd_report(args: argparse.Namespace, conn: Connection) -> int:
    language = args.language

    if args.report_action == "summary":
        start, end = _resolve_range(args)
        s = reports.summary(conn, start=start, end=end, owner_id=db.local_owner(conn))
        width = max(
            len(_(code, language))
            for code in ("income", "expenses", "net", "saved")
        )
        print(
            _(
                "cli.report.summary",
                language,
                range=_range_label(start, end, language),
            )
        )
        print(
            _figure(_("income", language).ljust(width), format_money(s.income_cents))
        )
        print(
            _figure(
                _("expenses", language).ljust(width), format_money(s.expense_cents)
            )
        )
        print(_figure(_("net", language).ljust(width), format_money(s.net_cents)))
        if s.income_cents > 0:
            print(
                _figure(_("saved", language).ljust(width), f"{s.savings_rate:.1%}")
            )
        print(_("cli.report.transfers_excluded", language, count=s.count))
        return 0

    if args.report_action == "categories":
        start, end = _resolve_range(args)
        totals = reports.by_category(conn, start=start, end=end, expenses_only=not args.income,
                                     owner_id=db.local_owner(conn))
        kind_label = _("income" if args.income else "spending", language)
        print(
            _(
                "cli.report.by_category",
                language,
                kind_label=kind_label,
                range=_range_label(start, end, language),
            )
            + "\n"
        )
        rows = [
            [t.category, format_money(t.total_cents), str(t.count), f"{t.share:.1%}", _bar(t.share)]
            for t in totals
        ]
        print(
            _table(
                [*_columns(language, "cli.column.category", "cli.column.total"), "N",
                 _("cli.column.share", language), ""],
                rows,
                right={1, 2, 3},
                language=language,
            )
        )
        return 0

    if args.report_action == "trend":
        trend = reports.monthly_trend(conn, months=args.months,
                                      owner_id=db.local_owner(conn))
        rows = [
            [
                month,
                format_money(s.income_cents),
                format_money(s.expense_cents),
                format_money(s.net_cents),
            ]
            for month, s in trend
        ]
        print(
            _table(
                _columns(
                    language,
                    "cli.column.month",
                    "cli.column.income",
                    "cli.column.expenses",
                    "cli.column.net",
                ),
                rows,
                right={1, 2, 3},
                language=language,
            )
        )
        return 0

    if args.report_action == "year":
        year = args.year or reports.current_year()
        start, end = reports.year_bounds(year)
        s = reports.summary(conn, start=start, end=end, owner_id=db.local_owner(conn))
        width = max(
            len(_(code, language))
            for code in ("income", "spent", "net", "saved")
        )
        print(_("cli.report.year", language, year=year))
        print(
            _figure(_("income", language).ljust(width), format_money(s.income_cents))
        )
        print(
            _figure(_("spent", language).ljust(width), format_money(s.expense_cents))
        )
        print(_figure(_("net", language).ljust(width), format_money(s.net_cents)))
        if s.income_cents > 0:
            print(
                _figure(_("saved", language).ljust(width), f"{s.savings_rate:.1%}")
            )
        print(_("cli.report.transfers_excluded", language, count=s.count) + "\n")

        series = reports.month_series(conn, year, owner_id=db.local_owner(conn))
        previous = reports.month_series(conn, year - 1, owner_id=db.local_owner(conn))
        average = reports.month_average(series)
        biggest = max((m.expense_cents for m in series if m), default=0)
        rows = []
        for index, month in enumerate(series):
            label = phrases.month_abbr(index, language)
            if month is None:
                rows.append([label, "-", "", "-"])
                continue
            prior = previous[index]
            change = (
                format_money(month.expense_cents - prior.expense_cents)
                if prior is not None
                else "-"
            )
            share = month.expense_cents / biggest if biggest else 0
            rows.append([label, format_money(month.expense_cents), _bar(share), change])
        print(_("cli.report.by_month", language, average=format_money(average)))
        print(
            _table(
                [
                    *_columns(language, "cli.column.month", "cli.column.spent"),
                    "",
                    _("cli.report.vs_year", language, year=year - 1),
                ],
                rows,
                right={1, 3},
                language=language,
            )
        )

        totals = reports.yearly_summaries(conn, owner_id=db.local_owner(conn))
        if len(totals) > 1:
            print("\n" + _("cli.report.all_years", language))
            print(
                _table(
                    _columns(
                        language,
                        "cli.column.year",
                        "cli.column.income",
                        "cli.column.spent",
                        "cli.column.net",
                        "cli.column.saved",
                    ),
                    [
                        [
                            str(y),
                            format_money(v.income_cents),
                            format_money(v.expense_cents),
                            format_money(v.net_cents),
                            f"{v.savings_rate:.1%}"
                            if v.income_cents > 0
                            else _("not_available", language),
                        ]
                        for y, v in reversed(totals)
                    ],
                    right={1, 2, 3, 4},
                    language=language,
                )
            )
        return 0

    if args.report_action == "budget":
        month = args.month or reports.current_month()
        lines = reports.budget_report(conn, month, owner_id=db.local_owner(conn))
        if not lines:
            print(_("cli.budget.none_set", language))
            return 0
        print(
            _("cli.report.budget_vs_actual", language, month=month) + "\n"
        )
        rows = [
            [
                line.category,
                format_money(line.budget_cents),
                format_money(line.spent_cents),
                format_money(line.remaining_cents),
                f"{line.used_share:.0%}"
                + (_("cli.report.over", language) if line.over_budget else ""),
                _bar(min(line.used_share, 1.0)),
            ]
            for line in lines
        ]
        print(
            _table(
                [
                    *_columns(
                        language,
                        "cli.column.category",
                        "cli.column.budget",
                        "cli.column.spent",
                        "cli.column.left",
                        "cli.column.used",
                    ),
                    "",
                ],
                rows,
                right={1, 2, 3, 4},
                language=language,
            )
        )
        return 0

    return 2


def cmd_serve(args: argparse.Namespace, conn: Connection | None) -> int:
    return web.serve(
        host=args.host,
        port=args.port,
        db_path=args.db,
        open_browser=args.open,
        language=args.language,
    )


# --- parser ---------------------------------------------------------------


class Parser(argparse.ArgumentParser):
    """An `ArgumentParser` that says as much as it can in both languages.

    `argparse` words its own grammar through `gettext` — "usage:", the
    section titles, and what it prints when an argument is missing — and
    translating those properly would mean shipping a compiled `.mo`,
    which is the one thing this design avoids. Two of them are reachable
    without that: the group titles, which are plain attributes, and this
    parser's own error prefix.

    What `argparse` writes after that prefix stays English.
    `docs/LOCALIZATION.md` §9 says so rather than leaving it to be
    discovered.
    """

    def __init__(self, *args, language: str = wording.ENGLISH, **kwargs) -> None:
        super().__init__(*args, **kwargs)
        self.language = language
        self._positionals.title = _("cli.help.positionals", language)
        self._optionals.title = _("cli.help.options", language)

    def error(self, message: str):  # noqa: D102 - argparse's own contract
        self.print_usage(sys.stderr)
        print(_("cli.error", self.language, message=message), file=sys.stderr)
        raise SystemExit(2)


def _add_range_args(parser: argparse.ArgumentParser, language: str) -> None:
    parser.add_argument("--month", help=_("cli.help.month", language))
    parser.add_argument("--from", dest="start", help=_("cli.help.from", language))
    parser.add_argument("--to", dest="end", help=_("cli.help.to", language))


def build_parser(language: str = wording.ENGLISH) -> argparse.ArgumentParser:
    """The parser, with its help text in `language`.

    The language is a parameter rather than something read in here
    because help text is baked into the parser as it is built, so it has
    to be settled before the first `add_parser` call. `main` does that.
    """
    parser = Parser(
        prog="lifepilot",
        description=_("cli.help.description", language),
        language=language,
        add_help=False,
    )
    parser.add_argument(
        "-h",
        "--help",
        action="help",
        default=argparse.SUPPRESS,
        help=_("cli.help.help", language),
    )
    parser.add_argument("--db", help=_("cli.help.db", language))
    parser.add_argument(
        "-L",
        "--language",
        choices=wording.LANGUAGES,
        help=_("cli.help.language", language),
    )
    sub = parser.add_subparsers(dest="command", required=True)

    def command(name: str, help_code: str) -> argparse.ArgumentParser:
        """One subcommand, keeping its *name* English in both languages."""
        return sub.add_parser(
            name,
            help=_(help_code, language),
            parents=[],
        )

    p = command("init", "cli.help.init")
    p.add_argument("--no-seed", action="store_true", help=_("cli.help.no_seed", language))
    p.set_defaults(func=cmd_init)

    p = command("add", "cli.help.add")
    p.add_argument("description")
    p.add_argument("amount", help=_("cli.help.add_amount", language))
    p.add_argument("--date", help=_("cli.help.default_today", language))
    p.add_argument("--account", default="default")
    p.add_argument("--category", help=_("cli.help.default_rules", language))
    p.add_argument("--notes")
    p.set_defaults(func=cmd_add)

    p = command("import", "cli.help.import")
    p.add_argument("path")
    p.add_argument("--account", default="default")
    p.add_argument("--date-column")
    p.add_argument("--description-column")
    p.add_argument("--amount-column")
    p.add_argument(
        "--flip-signs", action="store_true", help=_("cli.help.flip_signs", language)
    )
    p.add_argument("--dry-run", action="store_true", help=_("cli.help.dry_run", language))
    p.add_argument(
        "--limit", type=int, default=20, help=_("cli.help.dry_run_limit", language)
    )
    p.set_defaults(func=cmd_import)

    p = command("list", "cli.help.list")
    _add_range_args(p, language)
    p.add_argument("--category")
    p.add_argument("--account")
    p.add_argument("--search", help=_("cli.help.search", language))
    p.add_argument("--limit", type=int, default=50)
    p.set_defaults(func=cmd_list)

    p = command("recategorize", "cli.help.recategorize")
    p.add_argument(
        "--all", action="store_true", help=_("cli.help.recategorize_all", language)
    )
    p.set_defaults(func=cmd_recategorize)

    p = command("set-category", "cli.help.set_category")
    p.add_argument("id", type=int)
    p.add_argument("category")
    p.set_defaults(func=cmd_set_category)

    p = command("delete", "cli.help.delete")
    p.add_argument("id", type=int)
    p.set_defaults(func=cmd_delete)

    p = command("rules", "cli.help.rules")
    rsub = p.add_subparsers(dest="rules_action", required=True)
    rsub.add_parser("list", help=_("cli.help.rules_list", language))
    radd = rsub.add_parser("add", help=_("cli.help.rules_add", language))
    radd.add_argument("pattern")
    radd.add_argument("category")
    radd.add_argument(
        "--priority", type=int, default=100, help=_("cli.help.rules_priority", language)
    )
    radd.add_argument(
        "--regex", action="store_true", help=_("cli.help.rules_regex", language)
    )
    rrm = rsub.add_parser("rm", help=_("cli.help.rules_rm", language))
    rrm.add_argument("id", type=int)
    rsub.add_parser("seed", help=_("cli.help.rules_seed", language))
    p.set_defaults(func=cmd_rules)

    p = command("budget", "cli.help.budget")
    bsub = p.add_subparsers(dest="budget_action", required=True)
    bsub.add_parser("list", help=_("cli.help.budget_list", language))
    bset = bsub.add_parser("set", help=_("cli.help.budget_set", language))
    bset.add_argument("category")
    bset.add_argument("amount")
    brm = bsub.add_parser("rm", help=_("cli.help.budget_rm", language))
    brm.add_argument("category")
    p.set_defaults(func=cmd_budget)

    p = command("report", "cli.help.report")
    rpsub = p.add_subparsers(dest="report_action", required=True)
    rsum = rpsub.add_parser("summary", help=_("cli.help.report_summary", language))
    _add_range_args(rsum, language)
    rcat = rpsub.add_parser("categories", help=_("cli.help.report_categories", language))
    _add_range_args(rcat, language)
    rcat.add_argument(
        "--income", action="store_true", help=_("cli.help.report_income", language)
    )
    rtr = rpsub.add_parser("trend", help=_("cli.help.report_trend", language))
    rtr.add_argument("--months", type=int, default=6)
    ryr = rpsub.add_parser("year", help=_("cli.help.report_year", language))
    ryr.add_argument("--year", type=int, help=_("cli.help.default_this_year", language))
    rbud = rpsub.add_parser("budget", help=_("cli.help.report_budget", language))
    rbud.add_argument("--month", help=_("cli.help.default_this_month", language))
    p.set_defaults(func=cmd_report)

    p = command("serve", "cli.help.serve")
    p.add_argument("--host", default="127.0.0.1", help=_("cli.help.host", language))
    p.add_argument("--port", type=int, default=8765)
    p.add_argument("--open", action="store_true", help=_("cli.help.open", language))
    p.set_defaults(func=cmd_serve, needs_conn=False)

    return parser


def language_in(argv: list[str]) -> str | None:
    """`--language` as typed, before the parser exists to read it.

    A chicken-and-egg: the help text is part of the parser, so the
    language has to be known before the parser is built, so it cannot be
    the parser that finds it. Deliberately forgiving — anything it does
    not understand is left for `argparse` to refuse properly, with the
    real error message and the real usage line.
    """
    for index, token in enumerate(argv):
        if token in ("-L", "--language"):
            return argv[index + 1] if index + 1 < len(argv) else None
        if token.startswith("--language="):
            return token.partition("=")[2]
        if token.startswith("-L") and len(token) > 2:
            return token[2:]
    return None


def main(argv: list[str] | None = None) -> int:
    argv = sys.argv[1:] if argv is None else list(argv)
    language = wording.chosen(language_in(argv))

    args = build_parser(language).parse_args(argv)
    # `--language` is parsed as well as peeked at, so an invalid value is
    # refused by argparse rather than silently falling back to English.
    args.language = language

    try:
        if not getattr(args, "needs_conn", True):
            return args.func(args, None)
        with db.session(args.db) as conn:
            return args.func(args, conn)
    except ValueError as exc:
        # A refusal from the engine carries a code, so it can be worded
        # here rather than arriving pre-rendered in English. Anything
        # else is a plain `ValueError` and is printed as it came.
        said = (
            exc.worded(language)
            if isinstance(exc, refusals.Refused)
            else exc
        )
        print(_("cli.error", language, message=said), file=sys.stderr)
        return 2
    except KeyboardInterrupt:
        return 130


if __name__ == "__main__":
    raise SystemExit(main())
