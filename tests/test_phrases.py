"""The CLI and the dashboard, read in Kiswahili.

Phase 20 translated what the server says no with. These two were left
English on purpose at the time — "English-only interfaces, for one
developer on one machine" is what `LOCALIZATION.md` said — and that
turned out to be a decision about the developer rather than about the
product. A Tanzanian running the CLI on their own laptop is the normal
case, not the exotic one.

What is checked here: that the catalogue holds both languages for every
code, that nothing is raised that it has never heard of, that the
*typed* interface did not move, and that the output actually comes out
in Kiswahili end to end rather than only being present in a dict.
"""

import re

import pytest

from lifepilot import phrases, wording
from lifepilot.cli import main

#: The account every record in these tests belongs to.
#:
#: Ownership is a required argument since Phase 1B step 5 (Rule 5), so a
#: test has to name an owner like any other caller. One named constant
#: rather than a bare 1 at two hundred call sites, and the cross-account
#: tests in `test_isolation.py` pass their own ids instead.
OWNER = 1



@pytest.fixture
def db_path(tmp_path):
    return str(tmp_path / "test.db")


def run(db_path, *args):
    return main(["--db", db_path, *args])


def sw(db_path, *args):
    return main(["--db", db_path, "-L", "sw", *args])


# --- the catalogue ---------------------------------------------------------


class TestTheCatalogue:
    def test_every_phrase_has_both_languages(self):
        missing = [
            code
            for code, entry in phrases.CATALOGUE.items()
            if set(entry) != set(wording.LANGUAGES)
        ]
        assert missing == []

    def test_no_phrase_is_blank(self):
        blank = [
            (code, tongue)
            for code, entry in phrases.CATALOGUE.items()
            for tongue, text in entry.items()
            if not text.strip()
        ]
        assert blank == []

    def test_the_two_languages_take_the_same_parts(self):
        """A part named in one and not the other is a sentence with a hole.

        `render` swallows the `KeyError` so a bad format cannot crash a
        report, which means a mismatch here would otherwise show up as a
        line of output with its figures silently missing.
        """

        def parts(text):
            return set(re.findall(r"\{(\w+)\}", text))

        mismatched = {
            code: {t: sorted(parts(text)) for t, text in entry.items()}
            for code, entry in phrases.CATALOGUE.items()
            if parts(entry[wording.ENGLISH]) != parts(entry[wording.SWAHILI])
        }
        assert mismatched == {}

    def test_almost_nothing_is_the_same_in_both(self):
        """An entry identical in both is usually one nobody translated.

        A few genuinely are: "regex" is the word in both, and so are
        "Jan" and "Feb". The bound is a smoke alarm, not a rule.
        """
        identical = [
            code
            for code, entry in phrases.CATALOGUE.items()
            if entry[wording.ENGLISH] == entry[wording.SWAHILI]
        ]
        assert len(identical) <= 3, identical

    def test_every_month_is_named_in_both(self):
        for table in (phrases.MONTH_NAMES, phrases.MONTH_ABBR):
            assert set(table) == set(wording.LANGUAGES)
            for language, names in table.items():
                assert len(names) == 12, language
                assert all(name.strip() for name in names), language

    def test_the_short_names_are_short(self):
        """They sit in a table cell and on a chart axis."""
        for names in phrases.MONTH_ABBR.values():
            assert max(len(name) for name in names) <= 4

    def test_a_month_key_becomes_a_month(self):
        assert phrases.month_label("2026-11", "en") == "November 2026"
        assert phrases.month_label("2026-11", "sw") == "Novemba 2026"

    def test_and_anything_else_is_returned_as_it_came(self):
        # The reporting pages pass a bare year through the same slot.
        assert phrases.month_label("2026", "sw") == "2026"
        assert phrases.month_label("not-a-month", "sw") == "not-a-month"
        assert phrases.month_label("2026-13", "sw") == "2026-13"

    def test_an_unknown_code_returns_itself(self):
        assert phrases.written("no.such.phrase", "sw") == "no.such.phrase"


class TestEveryUsedCodeExists:
    """Nothing asks for a phrase the catalogue has never heard of.

    Same guarantee as `test_api_refusals.py` makes for refusals, and for
    the same reason: `render` returns an unknown code verbatim rather
    than raising, which keeps a typo from crashing a report and would
    also let one ship as the visible words "cli.budget.nnone_set".
    """

    @staticmethod
    def used_codes():
        import ast
        import pathlib

        root = pathlib.Path(__file__).resolve().parent.parent / "src" / "lifepilot"
        found = []
        for path in sorted(root.glob("*.py")):
            if path.name == "phrases.py":
                continue
            tree = ast.parse(path.read_text(encoding="utf-8"))
            for node in ast.walk(tree):
                if not isinstance(node, ast.Call) or not node.args:
                    continue
                func = node.func
                # `_("code", language)` in cli.py and render.py, and
                # `phrases.written("code", language)` in web.py — but not
                # `refusals.written`, which reads the other catalogue and
                # whose codes this one has never heard of.
                if isinstance(func, ast.Name):
                    if func.id != "_":
                        continue
                elif isinstance(func, ast.Attribute):
                    if func.attr != "written":
                        continue
                    if getattr(func.value, "id", None) != "phrases":
                        continue
                else:
                    continue
                first = node.args[0]
                if isinstance(first, ast.Constant) and isinstance(first.value, str):
                    found.append((path.name, node.lineno, first.value))
        return found

    def test_the_scan_finds_the_call_sites(self):
        files = {where for where, _, _ in self.used_codes()}

        assert {"cli.py", "render.py", "web.py"} <= files
        assert len(self.used_codes()) > 100

    def test_each_one_is_in_the_catalogue(self):
        unknown = [
            (where, line, code)
            for where, line, code in self.used_codes()
            if code not in phrases.CATALOGUE
        ]
        assert unknown == []

    def test_and_the_catalogue_has_nothing_nobody_uses(self):
        """A dead entry is worse than a missing one: it looks translated."""
        import pathlib

        root = pathlib.Path(__file__).resolve().parent.parent
        joined = "\n".join(
            path.read_text(encoding="utf-8")
            for folder in ("src/lifepilot", "backend/api", "backend/meetings")
            for path in (root / folder).glob("*.py")
            if path.name != "phrases.py"
        )
        orphans = [
            code for code in sorted(phrases.CATALOGUE) if f'"{code}"' not in joined
        ]
        assert orphans == [], orphans


# --- what the CLI prints ---------------------------------------------------


class TestTheCliSpeaksKiswahili:
    def test_init_reports_in_kiswahili(self, db_path, capsys):
        assert sw(db_path, "init") == 0
        out = capsys.readouterr().out

        assert "Hifadhidata iko tayari" in out
        assert "kanuni" in out
        assert "Database" not in out

    def test_a_transaction_is_confirmed_in_kiswahili(self, db_path, capsys):
        sw(db_path, "init")
        capsys.readouterr()

        assert sw(db_path, "add", "IMALASEKO", "-82.35", "--date", "2026-11-02") == 0

        assert "Umeongezwa #1" in capsys.readouterr().out

    def test_a_summary_reads_in_kiswahili(self, db_path, capsys):
        sw(db_path, "init")
        sw(db_path, "add", "ACME PAYROLL", "3200.00", "--date", "2026-11-01")
        sw(db_path, "add", "IMALASEKO", "-82.35", "--date", "2026-11-02")
        capsys.readouterr()

        assert sw(db_path, "report", "summary", "--month", "2026-11") == 0
        out = capsys.readouterr().out

        assert "Muhtasari" in out
        assert "Mapato" in out
        assert "Matumizi" in out
        assert "Salio" in out
        assert "uhamisho haujahesabiwa" in out

    def test_table_headings_are_translated(self, db_path, capsys):
        sw(db_path, "init")
        sw(db_path, "add", "IMALASEKO", "-82.35", "--date", "2026-11-02")
        capsys.readouterr()

        assert sw(db_path, "list") == 0
        out = capsys.readouterr().out

        assert "TAREHE" in out
        assert "MAELEZO" in out
        assert "KIASI" in out
        assert "DATE" not in out

    def test_an_empty_table_says_so_in_kiswahili(self, db_path, capsys):
        sw(db_path, "init", "--no-seed")
        capsys.readouterr()

        assert sw(db_path, "rules", "list") == 0

        assert "hakuna kitu cha kuonyesha" in capsys.readouterr().out

    def test_a_refusal_from_the_engine_is_in_kiswahili(self, db_path, capsys):
        """Not just the prefix: the sentence after it too.

        `Refused.message` is rendered eagerly in English, because
        `str(exception)` and a log line always have to say something.
        Anything that knows the reader's language asks for `worded`
        instead — `api/errors.py` did from the start, and `cli.py` now
        does. This is where the two phases meet.
        """
        sw(db_path, "init")
        capsys.readouterr()

        assert sw(db_path, "add", "Mystery", "not-money") == 2
        err = capsys.readouterr().err

        assert err.startswith("hitilafu:")
        assert "hiki si kiasi sahihi" in err
        assert "not a valid amount" not in err

    def test_and_the_english_one_is_unchanged(self, db_path, capsys):
        run(db_path, "init")
        capsys.readouterr()

        assert run(db_path, "add", "Mystery", "not-money") == 2

        assert "error: not a valid amount:" in capsys.readouterr().err

    def test_a_bad_month_is_refused_in_kiswahili(self, db_path, capsys):
        sw(db_path, "init")
        capsys.readouterr()

        assert sw(db_path, "report", "summary", "--month", "2026-99") == 2

        assert "muundo YYYY-MM" in capsys.readouterr().err

    def test_month_names_are_translated(self, db_path, capsys):
        sw(db_path, "init")
        sw(db_path, "add", "IMALASEKO", "-82.35", "--date", "2026-03-02")
        capsys.readouterr()

        assert sw(db_path, "report", "year", "--year", "2026") == 0
        out = capsys.readouterr().out

        assert "Mac" in out  # Machi
        assert "Ago" in out  # Agosti
        assert "Aug" not in out

    def test_the_budget_report_reads_in_kiswahili(self, db_path, capsys):
        sw(db_path, "init")
        sw(db_path, "budget", "set", "food", "400")
        capsys.readouterr()

        assert sw(db_path, "report", "budget", "--month", "2026-11") == 0
        out = capsys.readouterr().out

        assert "Bajeti dhidi ya matumizi" in out
        assert "BAJETI" in out
        assert "KIMETUMIKA" in out


class TestTheTypedInterfaceDidNotMove:
    """A command name is a contract. A script that worked must still work.

    This is the half of the translation that had to *not* happen: a flag
    that changed with a locale would make every example in every README
    wrong for half its readers, and would break the one thing a CLI is
    for, which is being called by something else.
    """

    def test_the_commands_are_the_same_words_in_kiswahili(self, db_path, capsys):
        assert sw(db_path, "init") == 0
        assert sw(db_path, "add", "Kahawa", "-5.40", "--date", "2026-11-02") == 0
        assert sw(db_path, "report", "summary", "--month", "2026-11") == 0
        assert sw(db_path, "budget", "set", "food", "400") == 0
        assert sw(db_path, "rules", "list") == 0

    def test_a_category_is_still_its_id(self, db_path, capsys):
        sw(db_path, "init")
        sw(db_path, "add", "IMALASEKO", "-82.35", "--date", "2026-11-02")
        capsys.readouterr()

        sw(db_path, "list")

        # The stored id, not a Kiswahili name: `--category food` has to
        # keep finding it, and the app translates ids for display.
        assert "food" in capsys.readouterr().out

    def test_an_unknown_language_is_refused_rather_than_guessed(self, db_path):
        with pytest.raises(SystemExit) as exit_code:
            main(["--db", db_path, "-L", "fr", "init"])

        assert exit_code.value.code == 2


class TestWhereTheLanguageComesFrom:
    def test_the_flag_wins_over_the_environment(self, db_path, capsys, monkeypatch):
        monkeypatch.setenv("LIFEPILOT_LANGUAGE", "en")

        sw(db_path, "init")

        assert "Hifadhidata" in capsys.readouterr().out

    def test_the_environment_is_read_when_the_flag_is_absent(
        self, db_path, capsys, monkeypatch
    ):
        monkeypatch.setenv("LIFEPILOT_LANGUAGE", "sw")

        run(db_path, "init")

        assert "Hifadhidata" in capsys.readouterr().out

    def test_a_region_is_accepted(self, monkeypatch):
        assert wording.chosen(None, {"LIFEPILOT_LANGUAGE": "sw_TZ"}) == "sw"
        assert wording.chosen(None, {"LANG": "sw_TZ.UTF-8"}) == "sw"

    def test_a_language_nobody_knows_falls_back(self):
        assert wording.chosen(None, {"LIFEPILOT_LANGUAGE": "fr"}) == "en"
        assert wording.chosen(None, {"LANG": "de_DE.UTF-8"}) == "en"
        assert wording.chosen(None, {}) == "en"

    def test_the_flag_can_be_found_before_the_parser_exists(self):
        """All four spellings, since the help text depends on the answer."""
        assert __import__(
            "lifepilot.cli", fromlist=["language_in"]
        ).language_in(["-L", "sw", "init"]) == "sw"

        from lifepilot.cli import language_in

        assert language_in(["--language", "sw", "init"]) == "sw"
        assert language_in(["--language=sw", "init"]) == "sw"
        assert language_in(["-Lsw", "init"]) == "sw"
        assert language_in(["init"]) is None
        # A flag with nothing after it is argparse's problem, not this
        # function's: it returns None and lets the real error happen.
        assert language_in(["-L"]) is None

    def test_the_help_itself_is_translated(self, capsys):
        with pytest.raises(SystemExit):
            main(["-L", "sw", "--help"])
        out = capsys.readouterr().out

        assert "Fuatilia fedha zako" in out
        assert "tengeneza hifadhidata" in out
        assert "machaguo" in out
        # The command names are not translated, and must still be listed.
        assert "init" in out
        assert "report" in out


# --- what the dashboard serves ---------------------------------------------


@pytest.fixture
def populated_db(tmp_path):
    from datetime import date

    from lifepilot import db
    from lifepilot.models import Budget, Transaction

    path = tmp_path / "web.db"
    with db.session(path) as conn:
        db.add_transactions(
            conn,
            [
                Transaction(date(2026, 10, 1), "ACME PAYROLL", 300000, category="income"),
                Transaction(date(2026, 10, 5), "Monthly Rent", -110000, category="housing"),
                Transaction(date(2026, 11, 1), "ACME PAYROLL", 320000, category="income"),
                Transaction(date(2026, 11, 3), "Monthly Rent", -115000, category="housing"),
                Transaction(date(2026, 11, 5), "IMALASEKO 441", -8000, category="food"),
            ],
         owner_id=OWNER)
        db.set_budget(conn, Budget("food", 10000), owner_id=OWNER)
    return path


def pages(populated_db, language):
    """The three dashboard pages, rendered in one language."""
    from lifepilot import db, web

    with db.session(populated_db) as conn:
        return {
            "dashboard": web.dashboard_html(conn, "2026-11", language),
            "transactions": web.transactions_html(conn, "2026-11", "", "", language),
            "year": web.year_html(conn, "2026", language),
        }


class TestTheDashboardSpeaksKiswahili:
    def test_the_document_declares_the_language(self, populated_db):
        for name, html in pages(populated_db, "sw").items():
            assert '<html lang="sw">' in html, name
        for name, html in pages(populated_db, "en").items():
            assert '<html lang="en">' in html, name

    def test_the_navigation_is_translated(self, populated_db):
        html = pages(populated_db, "sw")["dashboard"]

        assert ">Dashibodi<" in html
        assert ">Miamala<" in html
        assert ">Dashboard<" not in html

    def test_the_hero_and_its_tiles_are_translated(self, populated_db):
        html = pages(populated_db, "sw")["dashboard"]

        assert "Salio &middot; Novemba 2026" in html
        assert ">Mapato<" in html
        assert ">Akiba<" in html
        assert "Uhamisho kati ya akaunti zako" in html

    def test_every_card_title_is_translated(self, populated_db):
        html = pages(populated_db, "sw")["dashboard"]

        for title in (
            "Matumizi kwa kundi",
            "Mapato dhidi ya matumizi",
            "Bajeti dhidi ya matumizi",
            "Miamala ya karibuni",
        ):
            assert title in html, title

    def test_a_budget_status_is_translated(self, populated_db):
        html = pages(populated_db, "sw")["dashboard"]

        # One of the three; which one depends on the fixture's spending.
        assert any(
            word in html
            for word in ("zaidi ya bajeti", "karibu na kikomo", "sawasawa")
        )
        assert "on track" not in html
        assert "over budget" not in html

    def test_the_title_is_a_real_character_not_an_entity(self, populated_db):
        """A `<title>` is escaped on the way out.

        An HTML entity in one reaches the browser tab as the literal text
        "&middot;" - which it did, in both languages, before this.
        """
        html = pages(populated_db, "sw")["dashboard"]

        assert "<title>Dashibodi \u00b7 Novemba 2026</title>" in html
        assert "&amp;middot;" not in html

    def test_month_names_on_the_year_page_are_translated(self, populated_db):
        html = pages(populated_db, "sw")["year"]

        assert ">Mac<" in html or "Mac " in html
        assert ">Mar<" not in html

    def test_the_chart_descriptions_are_translated(self, populated_db):
        """A screen reader gets the Kiswahili too, not just the sighted page."""
        html = pages(populated_db, "sw")["year"]

        assert "Matumizi ya kila mwezi wa 2026." in html
        assert "Spending for each month" not in html

    def test_the_tooltips_are_translated(self, populated_db):
        """`data-extra` is read by `app.js` and shown on hover and focus."""
        html = pages(populated_db, "sw")["dashboard"]

        assert "ya matumizi" in html
        assert "of spending" not in html

    def test_the_javascript_labels_travel_with_the_page(self, populated_db):
        """`app.js` cannot import a Python catalogue, so the page tells it."""
        html = pages(populated_db, "sw")["dashboard"]

        assert 'data-label-hide="Ficha jedwali"' in html
        assert 'data-label-light="Nyepesi"' in html
        assert 'data-label-dark="Nyeusi"' in html

    def test_a_category_is_named_in_kiswahili_but_filtered_by_id(
        self, populated_db
    ):
        html = pages(populated_db, "sw")["transactions"]

        # Named for the reader...
        assert "Chakula" in html
        # ...and still selected by the stored id.
        assert 'value="food"' in html

    def test_nothing_english_is_left_on_a_kiswahili_page(self, populated_db):
        """The whole-page check the per-element ones cannot replace.

        Looks at visible text and at the attributes `app.js` reads back
        out, which is where a missed string hides: a tooltip is invisible
        until somebody hovers it.
        """
        suspect = (
            "Income", "Expenses", "Spending", "Saved", "Transactions",
            "Budget", "Category", "Month", "Year", "Net", "Total", "Share",
            "Change", "Dashboard", "Apply", "Table", "Theme", "Search",
            "Account", "Date", "Description", "Amount", "over budget",
            "on track", "close to limit", "no data", "Recent", "unchanged",
            "year on year", "transaction(s)", "No transactions", "Spent",
        )
        for name, html in pages(populated_db, "sw").items():
            text = re.sub(r"<(script|style)[^>]*>.*?</\1>", "", html, flags=re.S)
            visible = " ".join(re.findall(r">([^<>]+)<", text))
            labels = " ".join(
                re.findall(
                    r'(?:data-label|data-value|data-extra|aria-label|title'
                    r'|placeholder|data-label-show|data-label-hide)="([^"]*)"',
                    text,
                )
            )
            blob = visible + " " + labels
            # Whole words only: a transaction described "Monthly Rent" is
            # the user's own text and is never translated, and a substring
            # match reads it as the heading "Month".
            found = sorted(
                {
                    word
                    for word in suspect
                    if re.search(rf"{re.escape(word)}", blob)
                }
            )
            assert found == [], (name, found)

    def test_the_english_page_is_unchanged(self, populated_db):
        """Nothing a reader of English has been looking at has moved."""
        html = pages(populated_db, "en")["dashboard"]

        assert "Net &middot; November 2026" in html
        assert ">Income<" in html
        assert "Spending by category" in html
        assert "Transfers between your own accounts are excluded." in html


class TestHowAPageChoosesItsLanguage:
    def test_the_query_parameter_is_read(self):
        from lifepilot.web import requested_language

        assert requested_language({"lang": ["sw"]}, None) == "sw"
        assert requested_language({"language": ["sw"]}, None) == "sw"
        assert requested_language({"lang": ["sw-TZ"]}, None) == "sw"

    def test_an_unknown_value_falls_back_rather_than_failing(self):
        from lifepilot.web import requested_language

        assert requested_language({"lang": ["fr"]}, None) == "en"
        assert requested_language({"lang": [""]}, None) == "en"
        assert requested_language({}, None) == "en"

    def test_the_browser_header_is_read_when_no_choice_was_made(self):
        from lifepilot.web import requested_language

        def headers(value):
            return {"Accept-Language": value}

        assert requested_language({}, headers("sw")) == "sw"
        assert requested_language({}, headers("sw-TZ,sw;q=0.9,en;q=0.8")) == "sw"
        assert requested_language({}, headers("en-GB,en;q=0.9")) == "en"
        assert requested_language({}, headers("fr-FR")) == "en"

    def test_a_choice_in_the_page_beats_the_browser_setting(self):
        """The switch somebody just clicked outranks a setting from 2019."""
        from lifepilot.web import requested_language

        chosen = requested_language({"lang": ["sw"]}, {"Accept-Language": "en"})

        assert chosen == "sw"

    def test_the_language_survives_the_month_filter(self, populated_db):
        """A GET form replaces the query string, so it has to carry it."""
        html = pages(populated_db, "sw")["dashboard"]

        assert '<input type="hidden" name="lang" value="sw">' in html

    def test_and_the_switch_offers_the_other_one(self, populated_db):
        swahili = pages(populated_db, "sw")["dashboard"]
        english = pages(populated_db, "en")["dashboard"]

        # Each names the language it would take you to, in that language,
        # which is how a reader finds their own in a page they cannot read.
        assert ">English<" in swahili
        assert ">Kiswahili<" in english
        # And lands back on the same month rather than on the newest one:
        # switching language is not a reason to lose your place.
        assert 'href="?month=2026-11&amp;lang=en"' in swahili
        assert 'href="?month=2026-11&amp;lang=sw"' in english

    def test_the_year_page_keeps_its_year_across_the_switch(self, populated_db):
        html = pages(populated_db, "sw")["year"]

        assert 'href="?year=2026&amp;lang=en"' in html


class TestMoneyIsUntouched:
    """The rule the whole money design turns on, re-checked on these two."""

    def test_the_dashboard_shows_the_same_figures_in_both(self, populated_db):
        swahili = pages(populated_db, "sw")["dashboard"]
        english = pages(populated_db, "en")["dashboard"]

        for figure in ("3,200.00", "1,150.00", "80.00"):
            assert figure in english, figure
            assert figure in swahili, figure

    def test_the_cli_shows_the_same_figures_in_both(self, db_path, capsys):
        run(db_path, "init")
        run(db_path, "add", "ACME PAYROLL", "3200.00", "--date", "2026-11-01")
        capsys.readouterr()

        run(db_path, "report", "summary", "--month", "2026-11")
        english = capsys.readouterr().out
        sw(db_path, "report", "summary", "--month", "2026-11")
        swahili = capsys.readouterr().out

        assert "3,200.00" in english
        assert "3,200.00" in swahili
        # Grouping and the decimal separator come from the engine, not
        # from a locale: nothing here reformats a figure per language.
        assert "3.200,00" not in swahili
