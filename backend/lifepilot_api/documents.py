"""Turning a statement into something somebody can file or send.

Release 2 Phase K, §8. A PDF to read and print, and a workbook to open in
a spreadsheet.

## Why this is in `backend/` and not in the engine

It makes **bytes**, which is decision D67's test — the same reason
storage, OCR and transcription live here and `positions.py` does not.
Architecture Rule 3 keeps `src/lifepilot/` free of anything but the
standard library and a database driver, and a PDF writer is neither.

The engine computes the statement; this renders it. Nothing here adds a
figure, and §8's last requirement — *"ensure exported figures match the
backend report calculations"* — is satisfied structurally rather than by
care: every number on the page arrives in `rows`, already summed by
`services`, and there is no arithmetic in this file to get wrong.

## The writers are lazy, and a missing one is a refusal

`pip install -e ".[reports]"` brings them. Both are imported **inside**
the function that uses them, so a deployment that never exports keeps
them off disk and every other test in the suite runs without them —
`storage.py`'s `s3` provider has the same shape for the same reason.

When one is missing the answer is a coded, worded refusal rather than an
`ImportError` from the middle of a request. That is the rule the six
provider seams already state: *fail loudly rather than quietly falling
back*, and say `…unavailable` rather than pretending.

## What a statement must carry (§8)

Branding, the reader's name, the title, the period or date, the currency,
the categories, the subtotals, the totals, the net worth, and the notes.
[Document] is that list as a dataclass, so a renderer cannot quietly omit
one: both writers take the same object, and a field added to it is a
field both must place.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from datetime import date as Date

from lifepilot import refusals


class ExportUnavailable(refusals.Refused):
    """This server cannot write that format.

    Its own class rather than a generic failure, because the remedy is an
    operator's and not a user's: the figures are fine, the request is
    fine, and what is missing is a package. The sentence says so.
    """


#: What a statement can be exported as.
PDF = "pdf"
XLSX = "xlsx"

FORMATS = (PDF, XLSX)

#: The media types each writes, which the storage layer and the response
#: both need and which must not be spelled twice.
CONTENT_TYPES = {
    PDF: "application/pdf",
    XLSX: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
}


@dataclass(frozen=True, slots=True)
class Row:
    """One line of a rendered statement.

    `depth` is what makes a section and its categories read as a
    hierarchy in a flat list: 0 is a section heading, 1 a category under
    it. A renderer indents by it rather than inferring structure.
    """

    label: str

    #: The figure as it reads on paper — grouped by thousands, with the
    #: currency's own number of decimals. The caller formats it, because
    #: only the caller knows the currency.
    amount: str = ""

    depth: int = 0
    is_total: bool = False

    #: The same figure as an **integer in minor units**, for a renderer
    #: whose output is meant to be calculated with.
    #:
    #: Both, rather than one: a PDF needs the string a person reads and a
    #: workbook needs the number a formula reads, and deriving either from
    #: the other inside a renderer would be parsing a localised string or
    #: re-implementing `_figure`. `None` is a row with no figure at all —
    #: a heading, or the sentence a statement with nothing in it carries.
    #:
    #: This field is Phase K's own defect, found by reading a produced
    #: workbook rather than by reading the code: `_xlsx` wrote
    #: `row.amount`, so every figure in it was **text**, under a docstring
    #: that said the amounts were numbers and explained why that mattered.
    #: A spreadsheet somebody cannot sum is not the thing §8 asks for.
    minor: int | None = None


@dataclass(frozen=True, slots=True)
class Document:
    """A statement, as a thing to be rendered.

    Every field §8 asks for, in one object, so a writer that forgot one
    would not compile rather than quietly producing a document missing
    its reporting date.
    """

    title: str
    reader: str
    period: str
    currency: str
    rows: list[Row] = field(default_factory=list)

    #: The notes §10 asks to be disclosed, already worded in the reader's
    #: language by the edge. This file never words anything: it has no
    #: `Accept-Language` and no catalogue, and a renderer that wrote
    #: English would be a second place the product speaks.
    notes: list[str] = field(default_factory=list)

    #: What the figures were produced from, for the footer. A statement
    #: nobody can date is a statement nobody can check.
    generated_on: Date | None = None

    #: Shown under the title. Empty for a current statement, and a
    #: sentence for one that was saved and has since been overtaken --
    #: §9's finding, placed where a reader of the paper copy will see it.
    caveat: str = ""

    #: How many decimals [currency] has, for a renderer that writes a
    #: **number**. The PDF never needs it — its figures arrive formatted
    #: — and the workbook cannot do without it: `#,##0.00` over a shilling
    #: figure invents two decimals the currency does not have.
    currency_digits: int = 0


BRAND = "LifePilot Finance"


def render(document: Document, *, fmt: str) -> bytes:
    """The document as bytes in that format, or a refusal.

    One entry point for both, so a caller chooses a format rather than a
    writer and a third format added later changes one line here.
    """
    if fmt == PDF:
        return _pdf(document)
    if fmt == XLSX:
        return _xlsx(document)

    raise ExportUnavailable("format", "statement.format.unknown", code=str(fmt))


def _pdf(document: Document) -> bytes:
    """A print-friendly statement.

    A4 with a proper margin, because §8 asks for print-friendly
    formatting and a document that loses its right-hand column in a
    printer tray is not. The table is one column of labels and one of
    figures, right-aligned, which is how every financial statement a
    person has seen is laid out.
    """
    try:
        from reportlab.lib import colors
        from reportlab.lib.pagesizes import A4
        from reportlab.lib.styles import ParagraphStyle, getSampleStyleSheet
        from reportlab.lib.units import mm
        from reportlab.platypus import (
            Paragraph,
            SimpleDocTemplate,
            Spacer,
            Table,
            TableStyle,
        )
    except ImportError as missing:  # pragma: no cover - exercised by a test
        raise ExportUnavailable(
            "format", "statement.export.unavailable", code=PDF
        ) from missing

    import io

    buffer = io.BytesIO()
    page = SimpleDocTemplate(
        buffer,
        pagesize=A4,
        leftMargin=18 * mm,
        rightMargin=18 * mm,
        topMargin=16 * mm,
        bottomMargin=16 * mm,
        title=document.title,
        author=BRAND,
    )

    sheet = getSampleStyleSheet()
    heading = ParagraphStyle(
        "LifePilotTitle", parent=sheet["Title"], fontSize=16, spaceAfter=2
    )
    sub = ParagraphStyle(
        "LifePilotSub",
        parent=sheet["Normal"],
        fontSize=9,
        textColor=colors.HexColor("#5B6470"),
    )
    note = ParagraphStyle(
        "LifePilotNote", parent=sub, fontSize=8, leading=11, spaceBefore=2
    )

    story = [
        Paragraph(BRAND, sub),
        Paragraph(document.title, heading),
        Paragraph(document.reader, sub),
        Paragraph(f"{document.period} · {document.currency}", sub),
    ]
    if document.caveat:
        story.append(Paragraph(document.caveat, note))
    story.append(Spacer(1, 8 * mm))

    # ReportLab refuses a table with no rows, and a document with no rows
    # is a real thing -- a statement for a period in which nothing
    # happened. The caller gives that a sentence; this is the floor under
    # it, so a renderer can never be the thing that fails.
    table = Table(
        [[_indented(row.label, row.depth), row.amount] for row in document.rows]
        or [["", ""]],
        colWidths=[page.width * 0.68, page.width * 0.32],
        hAlign="LEFT",
    )

    style = [
        ("ALIGN", (1, 0), (1, -1), "RIGHT"),
        ("VALIGN", (0, 0), (-1, -1), "TOP"),
        ("FONTSIZE", (0, 0), (-1, -1), 9.5),
        ("TOPPADDING", (0, 0), (-1, -1), 3),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 3),
        ("LINEBELOW", (0, 0), (-1, -1), 0.25, colors.HexColor("#E6E8EC")),
    ]
    for index, row in enumerate(document.rows):
        if row.is_total:
            # A total is bold with a rule above it, which is the one piece
            # of financial-statement convention worth hard-coding: a
            # reader scanning for the bottom line looks for exactly this.
            style.append(("FONTNAME", (0, index), (-1, index), "Helvetica-Bold"))
            style.append(
                ("LINEABOVE", (0, index), (-1, index), 0.75, colors.HexColor("#2B3038"))
            )
        elif row.depth == 0:
            style.append(("FONTNAME", (0, index), (-1, index), "Helvetica-Bold"))

    table.setStyle(TableStyle(style))
    story.append(table)

    if document.notes:
        story.append(Spacer(1, 7 * mm))
        story.append(Paragraph("Notes", sub))
        for index, line in enumerate(document.notes, start=1):
            story.append(Paragraph(f"{index}. {line}", note))

    if document.generated_on is not None:
        story.append(Spacer(1, 7 * mm))
        story.append(
            Paragraph(f"Generated {document.generated_on.isoformat()}", note)
        )

    page.build(story)
    return buffer.getvalue()


def _indented(label: str, depth: int) -> str:
    """Indentation that survives a PDF.

    Leading spaces collapse in a paragraph, so the indent is non-breaking
    spaces — unlovely in source and the only thing that actually shows a
    category sitting under its section.
    """
    return (" " * (4 * depth)) + label


def _xlsx(document: Document) -> bytes:
    """The same statement as a workbook.

    One sheet, the same rows in the same order, with the **amounts as
    numbers** rather than as the formatted strings the PDF shows — which
    is the whole reason somebody asks for Excel: a figure they can sum,
    sort and chart.

    `Row.minor` is the integer and `Row.amount` the string, and this
    writes the first with a display format over it, so the cell *reads*
    the way the PDF does and *calculates* the way a spreadsheet must.
    """
    try:
        from openpyxl import Workbook
        from openpyxl.styles import Alignment, Font, PatternFill
    except ImportError as missing:  # pragma: no cover - exercised by a test
        raise ExportUnavailable(
            "format", "statement.export.unavailable", code=XLSX
        ) from missing

    import io

    book = Workbook()
    sheet = book.active
    digits = document.currency_digits
    # Excel refuses a sheet name over 31 characters or holding : \\ / ? * [ ]
    # -- a statement title is both long and full of them, so the sheet is
    # named for what it is and the title goes in the first cell.
    sheet.title = "Statement"

    bold = Font(bold=True)
    muted = Font(color="5B6470", size=9)
    banner = PatternFill("solid", fgColor="F2F4F7")

    sheet.append([BRAND])
    sheet["A1"].font = muted
    sheet.append([document.title])
    sheet["A2"].font = Font(bold=True, size=14)
    sheet.append([document.reader])
    sheet["A3"].font = muted
    sheet.append([f"{document.period} · {document.currency}"])
    sheet["A4"].font = muted
    if document.caveat:
        sheet.append([document.caveat])
        sheet[f"A{sheet.max_row}"].font = muted
    sheet.append([])

    sheet.append(["", document.currency])
    header = sheet.max_row
    sheet[f"A{header}"].fill = banner
    sheet[f"B{header}"].fill = banner
    sheet[f"B{header}"].font = bold
    sheet[f"B{header}"].alignment = Alignment(horizontal="right")

    for row in document.rows:
        sheet.append(
            [
                _indented(row.label, row.depth).replace(" ", " "),
                # The integer, never the string. A row with no figure
                # writes nothing rather than an empty string, so a column
                # of numbers stays a column of numbers.
                row.minor if row.minor is not None else None,
            ]
        )
        at = sheet.max_row
        if row.is_total or row.depth == 0:
            sheet[f"A{at}"].font = bold
            sheet[f"B{at}"].font = bold
        sheet[f"B{at}"].alignment = Alignment(horizontal="right")
        if row.minor is not None:
            # Grouped by thousands, with the currency's own decimals, so
            # the cell reads as the PDF does. Zero decimals for TZS is the
            # point: `#,##0.00` over a shilling figure would invent two.
            sheet[f"B{at}"].number_format = _number_format(digits)

    if document.notes:
        sheet.append([])
        sheet.append(["Notes"])
        sheet[f"A{sheet.max_row}"].font = bold
        for line in document.notes:
            sheet.append([line])
            sheet[f"A{sheet.max_row}"].font = muted

    if document.generated_on is not None:
        sheet.append([])
        sheet.append([f"Generated {document.generated_on.isoformat()}"])
        sheet[f"A{sheet.max_row}"].font = muted

    sheet.column_dimensions["A"].width = 46
    sheet.column_dimensions["B"].width = 20

    buffer = io.BytesIO()
    book.save(buffer)
    return buffer.getvalue()


def _number_format(digits: int) -> str:
    """Excel's display format for a currency with that many decimals.

    A shilling has none, and `#,##0.00` over one would show *9,000,000.00*
    — two decimals this currency does not have, which is Rule 2's point
    arriving in a spreadsheet.
    """
    return "#,##0" if digits <= 0 else "#,##0." + ("0" * digits)


def available(fmt: str) -> bool:
    """Whether this server can write that format.

    What an endpoint asks before offering the option, so a client does
    not show an export button that will refuse. It imports to find out,
    which is the only honest answer — a list of installed packages can be
    right about the name and wrong about the install.
    """
    try:
        if fmt == PDF:
            import reportlab  # noqa: F401
        elif fmt == XLSX:
            import openpyxl  # noqa: F401
        else:
            return False
    except ImportError:
        return False
    return True
