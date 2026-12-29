"""Build excel/supply_chain_delay_report.xlsx from the analytics.orders table.

The pivot sheets are native Excel PivotTables. The file stores the pivot layout plus the
values as of the build, and Excel re-reads the Orders sheet each time the file is opened.

Usage:  python scripts/build_excel_report.py [postgres-connection-string] [output.xlsx]
Needs:  pip install openpyxl psycopg2-binary
"""
import re
import sys
import zipfile
from datetime import datetime, time

import psycopg2
from openpyxl import Workbook
from openpyxl.chart import BarChart, Reference
from openpyxl.chart.label import DataLabelList
from openpyxl.formatting.rule import ColorScaleRule
from openpyxl.pivot.cache import (CacheDefinition, CacheField, CacheSource, SharedItems,
                                  WorksheetSource)
from openpyxl.pivot.fields import Index, Number, Text
from openpyxl.pivot.table import (DataField, FieldItem, Location, PageField, PivotField,
                                  PivotTableStyle, RowColField, RowColItem, TableDefinition)
from openpyxl.styles import Alignment, Border, Font, PatternFill, Side
from openpyxl.utils import get_column_letter as L
from openpyxl.worksheet.table import Table, TableStyleInfo

DSN = sys.argv[1] if len(sys.argv) > 1 else "dbname=supply_chain"
OUT = sys.argv[2] if len(sys.argv) > 2 else "excel/supply_chain_delay_report.xlsx"

BLUE, ORANGE, INK, MUTED = "257DE0", "F47230", "191919", "666666"
F = lambda **k: Font(name="Arial", size=k.pop("size", 10), color=k.pop("color", INK), **k)
HEAD_FILL = PatternFill("solid", fgColor="E8F1FC")
RULE = Border(bottom=Side(style="thin", color="C9C9C9"))
TOP = Border(top=Side(style="thin", color="C9C9C9"))
PCT, INT, DEC = "0.0%", "#,##0", "0.00"

# ---------------------------------------------------------------- data
MODES = ["Same Day", "First Class", "Second Class", "Standard Class"]
MONTHS = "Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec".split()
COLS = ["Order ID", "Order date", "Year", "Month", "Shipping mode", "Market", "Region",
        "Customer segment", "Promised days", "Actual days", "Late", "Net sales"]

with psycopg2.connect(DSN) as con, con.cursor() as cur:
    cur.execute("""
        SELECT order_id, order_date, to_char(order_date, 'YYYY'), to_char(order_date, 'Mon'),
               shipping_mode, market, order_region, customer_segment,
               days_promised, days_actual, is_late::int, net_sales::float
        FROM analytics.shipped_orders ORDER BY order_date, order_id""")
    rows = cur.fetchall()
    cur.execute("SELECT count(*) FROM analytics.orders WHERE is_cancelled")
    cancelled = cur.fetchone()[0]

col = {c: i for i, c in enumerate(COLS)}
ORDERED = {"Shipping mode": MODES, "Month": MONTHS}


def members(field, subset=rows):
    present = {r[col[field]] for r in subset}
    if field in ORDERED:
        return [m for m in ORDERED[field] if m in present]
    return sorted(present)


wb = Workbook()
wb.remove(wb.active)
summary = wb.create_sheet("Summary")

# ---------------------------------------------------------------- native PivotTables
AXIS_FIELDS = ["Year", "Month", "Shipping mode", "Market", "Region", "Customer segment", "Actual days"]
SHARED = {f: members(f) for f in AXIS_FIELDS}


def midnight(d):
    return datetime.combine(d, time())


def new_cache():
    fields = []
    for c in COLS:
        if c in SHARED:
            vals = SHARED[c]
            if isinstance(vals[0], str):
                items = SharedItems(_fields=[Text(v=v) for v in vals], count=len(vals))
            else:
                items = SharedItems(_fields=[Number(v=v) for v in vals], count=len(vals),
                                    containsSemiMixedTypes=False, containsString=False,
                                    containsNumber=True, containsInteger=True,
                                    minValue=min(vals), maxValue=max(vals))
        elif c == "Order date":
            items = SharedItems(containsSemiMixedTypes=False, containsNonDate=False,
                                containsDate=True, containsString=False,
                                minDate=midnight(min(r[1] for r in rows)),
                                maxDate=midnight(max(r[1] for r in rows)))
        else:
            vals = [r[col[c]] for r in rows]
            items = SharedItems(containsSemiMixedTypes=False, containsString=False,
                                containsNumber=True, containsInteger=c != "Net sales" or None,
                                minValue=min(vals), maxValue=max(vals))
        fields.append(CacheField(name=c, numFmtId=14 if c == "Order date" else 0, sharedItems=items))
    return CacheDefinition(
        cacheSource=CacheSource(type="worksheet", worksheetSource=WorksheetSource(name="tblOrders")),
        cacheFields=fields, refreshOnLoad=True, saveData=False, refreshedBy="build script",
        createdVersion=6, refreshedVersion=6, minRefreshableVersion=3, recordCount=len(rows))


CACHE = new_cache()


def aggregate(subset, field, how):
    vals = [r[col[field]] for r in subset]
    if not vals:
        return None
    return {"count": len(vals), "sum": sum(vals), "average": sum(vals) / len(vals)}[how]


def number_format_id(fmt):
    builtin = {INT: 3, DEC: 2}
    if fmt in builtin:
        return builtin[fmt]
    return 164 + wb._number_formats.add(fmt)


def pivot(ws, name, row_fields, values, col_field=None, filters=(), top=6):
    """values: list of (source field, 'count'|'sum'|'average', caption, number format).
    Either one or more values, or one value spread over col_field."""
    assert col_field is None or len(values) == 1
    n = len(COLS)
    pf = []
    for c in COLS:
        used = {v[0] for v in values}
        kw = dict(showAll=False, dataField=True if c in used else None)
        if c in row_fields or c == col_field or c in filters:
            axis = "axisRow" if c in row_fields else "axisCol" if c == col_field else "axisPage"
            kw.update(axis=axis, items=[FieldItem(x=i) for i in range(len(SHARED[c]))]
                      + [FieldItem(t="default")])
        pf.append(PivotField(**kw))

    # ---- write the values the pivot shows, in the same cells Excel will use
    for i, f in enumerate(filters):
        r = top - len(filters) - 1 + i
        ws.cell(r, 1, f).font = F(color=MUTED)
        ws.cell(r, 2, "(All)").font = F()
    head = top + (1 if col_field else 0)
    if col_field:
        cols = [(m, [m]) for m in SHARED[col_field]] + [("Grand Total", SHARED[col_field])]
        ws.cell(top, 1, values[0][2]); ws.cell(top, 2, col_field)
        captions = [m for m, _ in cols]
    else:
        captions = [v[2] for v in values]
    ws.cell(head, 1, "Row Labels")
    for j, cap in enumerate(captions, 2):
        ws.cell(head, j, cap)
    for r in range(top, head + 1):
        for j in range(1, len(captions) + 2):
            c = ws.cell(r, j); c.font = F(bold=True); c.fill = HEAD_FILL; c.border = RULE
            c.alignment = Alignment(horizontal="left" if j == 1 else "right", wrap_text=True, vertical="top")

    row_items, r = [], head + 1

    def put(label, subset, level, grand=False):
        nonlocal r
        c = ws.cell(r, 1, label); c.alignment = Alignment(indent=level, horizontal="left")
        bold = grand or (len(row_fields) > 1 and level == 0)
        c.font = F(bold=bold)
        for j in range(len(captions)):
            if col_field:
                sub = [x for x in subset if x[col[col_field]] in cols[j][1]]
                field, how, _, fmt = values[0]
            else:
                sub = subset; field, how, _, fmt = values[j]
            v = ws.cell(r, j + 2, aggregate(sub, field, how))
            v.number_format = fmt; v.font = F(bold=bold)
        if grand:
            for j in range(1, len(captions) + 2):
                ws.cell(r, j).border = TOP
        r += 1

    f0 = row_fields[0]
    for i, m in enumerate(SHARED[f0]):
        sub = [x for x in rows if x[col[f0]] == m]
        put(m, sub, 0); row_items.append(RowColItem(x=[Index(v=i)]))
        if len(row_fields) > 1:
            f1 = row_fields[1]
            for k in (SHARED[f1].index(v) for v in members(f1, sub)):
                put(SHARED[f1][k], [x for x in sub if x[col[f1]] == SHARED[f1][k]], 1)
                row_items.append(RowColItem(r=1, x=[Index(v=k)]))
    put("Grand Total", rows, 0, grand=True)
    row_items.append(RowColItem(t="grand", x=[Index(v=0)]))

    if col_field:
        col_fields = [RowColField(x=col[col_field])]
        col_items = [RowColItem(x=[Index(v=i)]) for i in range(len(SHARED[col_field]))]
        col_items.append(RowColItem(t="grand", x=[Index(v=0)]))
    else:
        col_fields = [RowColField(x=-2)]
        col_items = [RowColItem(i=i or 0, x=[Index(v=i)]) for i in range(len(values))]

    last = f"{L(len(captions) + 1)}{r - 1}"
    t = TableDefinition(
        name=name, cacheId=1, dataCaption="Values", applyNumberFormats=False,
        applyBorderFormats=False, applyFontFormats=False, applyPatternFormats=False,
        applyAlignmentFormats=False, applyWidthHeightFormats=True, updatedVersion=6,
        minRefreshableVersion=3, createdVersion=6, useAutoFormatting=False, itemPrintTitles=True,
        indent=0, outline=True, outlineData=True, multipleFieldFilters=False,
        rowHeaderCaption="Row Labels", colHeaderCaption=col_field,
        location=Location(ref=f"A{top}:{last}", firstHeaderRow=1 if col_field else 0,
                          firstDataRow=2 if col_field else 1, firstDataCol=1,
                          rowPageCount=len(filters) or None, colPageCount=1 if filters else None),
        pivotFields=pf,
        rowFields=[RowColField(x=col[f]) for f in row_fields], rowItems=row_items,
        colFields=col_fields, colItems=col_items,
        pageFields=[PageField(fld=col[f], hier=-1) for f in filters],
        dataFields=[DataField(name=cap, fld=col[f], subtotal=how,
                              baseField=0, baseItem=0, numFmtId=number_format_id(fmt))
                    for f, how, cap, fmt in values],
        pivotTableStyleInfo=PivotTableStyle(name="PivotStyleLight16", showRowHeaders=True,
                                            showColHeaders=True, showRowStripes=False,
                                            showColStripes=False, showLastColumn=True))
    t.cache = CACHE
    ws.add_pivot(t)
    return head + 1, r - 1


def sheet(title, heading, note, widths):
    ws = wb.create_sheet(title)
    ws.sheet_view.showGridLines = False
    ws["A1"] = heading; ws["A1"].font = F(bold=True, size=14)
    ws["A2"] = note; ws["A2"].font = F(color=MUTED)
    for i, w in enumerate(widths, 1):
        ws.column_dimensions[L(i)].width = w
    return ws


STANDARD = [("Order ID", "count", "Shipped orders", INT), ("Late", "sum", "Late orders", INT),
            ("Late", "average", "Late rate", PCT),
            ("Promised days", "average", "Avg promised days", DEC),
            ("Actual days", "average", "Avg actual days", DEC)]
FILTERS = ["Year", "Market", "Customer segment"]

ws = sheet("By shipping mode", "Late deliveries by shipping mode",
           "PivotTable. Use the filters in column B, or drag fields in the PivotTable pane.", [24, 14, 14, 12, 14, 14])
pivot(ws, "pvtMode", ["Shipping mode"], STANDARD, filters=FILTERS, top=8)

ws = sheet("Days taken", "How long each shipping mode really takes",
           "PivotTable. Shipped orders by actual days (rows) and shipping mode (columns).", [24] + [15] * 5)
pivot(ws, "pvtDays", ["Actual days"], [("Order ID", "count", "Shipped orders", INT)],
      col_field="Shipping mode", filters=["Year", "Market"], top=7)

ws = sheet("By region", "Late deliveries by market and region",
           "PivotTable. Collapse a market with the - button next to its name.", [24, 14, 14, 12, 14, 14])
pivot(ws, "pvtRegion", ["Market", "Region"], STANDARD, filters=["Year", "Shipping mode"], top=7)

ws = sheet("Region by mode", "Late rate by region and shipping mode",
           "PivotTable. Read down a column: regions barely differ. Read across a row: modes differ a lot.", [24] + [15] * 5)
a, b = pivot(ws, "pvtRegionMode", ["Region"], [("Late", "average", "Late rate", PCT)],
             col_field="Shipping mode", filters=["Year"], top=6)
ws.conditional_formatting.add(f"B{a}:E{b - 1}", ColorScaleRule(
    start_type="num", start_value=0, start_color="FFFFFF", end_type="num", end_value=1, end_color="84B9F3"))

ws = sheet("By month", "Late deliveries by month",
           "PivotTable. Filter by shipping mode to follow one service over time.", [24, 14, 14, 12, 14, 14])
pivot(ws, "pvtMonth", ["Year", "Month"], STANDARD, filters=["Shipping mode", "Market"], top=7)

for ws in wb.worksheets[1:]:
    ws.page_setup.orientation = "landscape"; ws.page_setup.fitToWidth = 1; ws.page_setup.fitToHeight = 1
    ws.sheet_properties.pageSetUpPr.fitToPage = True

# ---------------------------------------------------------------- data sheet
data = wb.create_sheet("Orders")
data.append(COLS)
for row in rows:
    data.append(row)
for i, w in enumerate([10, 12, 8, 8, 16, 14, 18, 18, 14, 12, 8, 12], 1):
    data.column_dimensions[L(i)].width = w
body = F()
for r in data.iter_rows(min_row=2):
    for c in r:
        c.font = body
    r[1].number_format = "yyyy-mm-dd"; r[11].number_format = "#,##0.00"
for c in data[1]:
    c.font = F(bold=True, color="FFFFFF")
t = Table(displayName="tblOrders", ref=f"A1:{L(len(COLS))}{len(rows) + 1}")
t.tableStyleInfo = TableStyleInfo(name="TableStyleMedium2", showRowStripes=False)
data.add_table(t)
data.freeze_panes = "A2"

# ---------------------------------------------------------------- summary (live formulas)
s = summary
s.sheet_view.showGridLines = False
for i, w in enumerate([22, 15, 15, 19, 15, 16, 16], 1):
    s.column_dimensions[L(i)].width = w
s["A1"] = "Supply chain delay report"; s["A1"].font = F(bold=True, size=16)
s["A2"] = ('="Orders placed "&TEXT(MIN(tblOrders[Order date]),"d mmm yyyy")&" to "'
           '&TEXT(MAX(tblOrders[Order date]),"d mmm yyyy")&". Late = took more days than promised."')
s["A2"].font = F(color=MUTED)

for j, (label, formula, fmt) in enumerate([
        ("Shipped orders", "=COUNT(tblOrders[Order ID])", INT),
        ("Late orders", "=SUM(tblOrders[Late])", INT),
        ("Late rate", "=B5/A5", PCT),
        ("Late sales", '=SUMIFS(tblOrders[Net sales],tblOrders[Late],1)', "$#,##0")]):
    a = s.cell(4, j + 1, label); a.font = F(color=MUTED)
    v = s.cell(5, j + 1, formula); v.font = F(bold=True, size=16); v.number_format = fmt
    for c in (a, v):
        c.alignment = Alignment(horizontal="left")

heads = ["Shipping mode", "Shipped orders", "Late orders", "Late rate", "Promised days",
         "Avg actual days", "Share of all late"]
for j, h in enumerate(heads, 1):
    c = s.cell(8, j, h); c.font = F(bold=True); c.fill = HEAD_FILL; c.border = RULE
    c.alignment = Alignment(horizontal="left" if j == 1 else "right", wrap_text=True)
s["A7"] = "Shipping mode decides whether an order is late"; s["A7"].font = F(bold=True, size=12)
for r, m in enumerate(MODES, 9):
    vals = [m, f"=COUNTIFS(tblOrders[Shipping mode],A{r})",
            f"=SUMIFS(tblOrders[Late],tblOrders[Shipping mode],A{r})", f"=C{r}/B{r}",
            f"=AVERAGEIFS(tblOrders[Promised days],tblOrders[Shipping mode],A{r})",
            f"=AVERAGEIFS(tblOrders[Actual days],tblOrders[Shipping mode],A{r})", f"=C{r}/$C$13"]
    for j, (v, fmt) in enumerate(zip(vals, [None, INT, INT, PCT, "0", "0.0", PCT]), 1):
        c = s.cell(r, j, v); c.font = F()
        if fmt: c.number_format = fmt
total = ["All modes", "=SUM(B9:B12)", "=SUM(C9:C12)", "=C13/B13", None,
         "=AVERAGE(tblOrders[Actual days])", "=SUM(G9:G12)"]
for j, (v, fmt) in enumerate(zip(total, [None, INT, INT, PCT, None, "0.0", PCT]), 1):
    c = s.cell(13, j, v); c.font = F(bold=True); c.border = TOP
    if fmt: c.number_format = fmt


def bars(title, cols, colors, fmt, anchor, legend):
    ch = BarChart(); ch.type = "bar"; ch.gapWidth = 60; ch.title = title
    for cidx, color in zip(cols, colors):
        ch.add_data(Reference(s, min_col=cidx, min_row=8, max_row=12), titles_from_data=True)
        ser = ch.series[-1]
        ser.graphicalProperties.solidFill = color; ser.graphicalProperties.line.noFill = True
        ser.dLbls = DataLabelList(); ser.dLbls.showVal = True; ser.dLbls.numFmt = fmt
        for k in ("showSerName", "showCatName", "showLegendKey", "showPercent"):
            setattr(ser.dLbls, k, False)
    ch.set_categories(Reference(s, min_col=1, min_row=9, max_row=12))
    ch.x_axis.scaling.orientation = "maxMin"
    ch.x_axis.delete = False; ch.y_axis.delete = True
    ch.y_axis.majorGridlines = None; ch.y_axis.scaling.min = 0
    ch.roundedCorners = False; ch.title.overlay = False
    if legend:
        ch.legend.position = "b"; ch.legend.overlay = False
    else:
        ch.legend = None
    ch.width, ch.height = 13.5, 7.5
    s.add_chart(ch, anchor)


bars("Late rate", [4], [BLUE], "0%", "A15", False)
bars("Days promised and days taken (average)", [5, 6], ["B8B8B8", BLUE], "0.0", "E15", True)

s["A32"] = "Notes"; s["A32"].font = F(bold=True, size=12)
for i, n in enumerate([
        f"{cancelled:,} cancelled orders (including suspected fraud) are excluded: they never shipped.",
        "One row per order. The source file has one row per product line, which would count large orders several times.",
        "Late sales is the net sales value of late orders. It is not money lost.",
        "PivotTables refresh when the file opens. If Excel shows Protected View, click Enable Editing first.",
        "Source: DataCo Smart Supply Chain dataset (Kaggle), cleaned in PostgreSQL by sql/02_clean.sql.",
        "The day counts in the source are unusually regular, which suggests simulated data. See README."], 33):
    s.cell(i, 1, n).font = F(color=INK)
s.page_setup.orientation = "landscape"; s.page_setup.fitToWidth = 1; s.page_setup.fitToHeight = 1
s.sheet_properties.pageSetUpPr.fitToPage = True

wb.save(OUT)

# openpyxl writes an r:id attribute on each PivotTable that the Open XML schema does not
# allow. Remove it so the file is strictly valid.
with zipfile.ZipFile(OUT) as z:
    parts = [(i, z.read(i)) for i in z.infolist()]
with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED) as z:
    for info, content in parts:
        if info.filename.startswith("xl/pivotTables/pivotTable"):
            content = re.sub(rb' r:id="[^"]*"', b"", content, count=1)
        z.writestr(info.filename, content)
print(f"{OUT}: {len(rows):,} shipped orders, {cancelled:,} cancelled excluded")
