# Power BI DAX cheatsheet for data analysts

A practical Power BI and DAX cheatsheet built on one real-looking model: kirana store sales from India. It covers data modeling, calculated columns versus measures, a fiscal-year Date table, `CALCULATE` and filter context, time intelligence for the Indian April-to-March fiscal year, ranking, dynamic measures, row-level security, Power Query cleaning, common mistakes and interview questions.

Every measure is also in the [`measures/`](measures) folder as plain text, ready to copy into Power BI Desktop.

New to Power BI? Start with [Power BI for beginners: your first dashboard](https://sikhonow.in/blog/power-bi-for-beginners-first-dashboard), then come back here.

## Contents

- [The model](#the-model)
- [Modeling basics](#modeling-basics)
- [Calculated columns vs measures](#calculated-columns-vs-measures)
- [Date table](#date-table)
- [Aggregation basics](#aggregation-basics)
- [CALCULATE and filter context](#calculate-and-filter-context)
- [Variables and DIVIDE](#variables-and-divide)
- [Time intelligence (Indian fiscal year)](#time-intelligence-indian-fiscal-year)
- [Ranking and top N](#ranking-and-top-n)
- [Dynamic measures and scope](#dynamic-measures-and-scope)
- [USERELATIONSHIP](#userelationship)
- [Row-level security](#row-level-security)
- [Power Query cleaning](#power-query-cleaning)
- [Performance tips](#performance-tips)
- [Common mistakes](#common-mistakes)
- [10 DAX interview questions](#10-dax-interview-questions)

## The model

Data: [`kirana-store-sales.csv`](https://github.com/SikhoNow/datasets/blob/main/data/kirana-store-sales.csv) from [SikhoNow/datasets](https://github.com/SikhoNow/datasets), 2,500 synthetic bill lines from six fictional kirana stores in five Indian cities, April 2025 to March 2026. Columns: `invoice_id`, `date`, `store`, `city`, `category`, `product`, `qty`, `unit_price`, `discount` (rupees off the whole line), `payment_mode`.

Split it into a star schema:

| Table | Type | Columns | Key |
|---|---|---|---|
| `Sales` | Fact | invoice_id, date, store, product, qty, unit_price, discount, payment_mode | - |
| `Store` | Dimension | store, city | store |
| `Product` | Dimension | product, category | product |
| `Date` | Dimension | Date, Year, Month, Fiscal Year, ... | Date |

```mermaid
flowchart LR
    D[Date] -- "1 to many" --> S[Sales]
    ST[Store] -- "1 to many" --> S
    P[Product] -- "1 to many" --> S
```

Build `Store` and `Product` in Power Query: reference the Sales query, keep only the dimension columns, then **Remove duplicates**. Then remove `city` and `category` from Sales.

## Modeling basics

- **Star schema:** one fact table (events with numbers: sales lines) surrounded by dimension tables (things you slice by: store, product, date). Filters flow from dimensions to the fact.
- **Relationships:** connect each dimension key to the matching fact column, for example `Store[store]` to `Sales[store]`.
- **Cardinality:** dimension to fact is **one to many** (`1:*`). If Power BI suggests many to many, your dimension key has duplicates: fix the data instead.
- **Cross-filter direction:** keep it **Single** (dimension filters fact). Use **Both** only when you have a clear reason, because it can create ambiguous paths and slow reports.
- **Mark as date table:** select the Date table, **Table tools > Mark as date table**, and pick the `Date` column. Time intelligence functions need a date table with one row per day and no gaps.
- **Hide keys and fact columns** used only for relationships, so report authors use the dimension columns.
- **One active relationship** between two tables at a time. Extra ones are inactive and are switched on with `USERELATIONSHIP`.

## Calculated columns vs measures

| | Calculated column | Measure |
|---|---|---|
| Evaluated | Once per row, at data refresh | At query time, for each cell of a visual |
| Context | Row context | Filter context |
| Stored | Yes, takes memory | No |
| Use for | Slicing, grouping, sorting, relationships | Totals, ratios, KPIs, anything aggregated |

Rule of thumb: if you will put it on an axis or a slicer, a column; if you will put it in Values, a measure.

```dax
-- Column in Sales: line revenue, used for bucketing bills
Line Revenue = Sales[qty] * Sales[unit_price] - Sales[discount]

-- Column in Sales: bill size band for a slicer
Bill Size =
SWITCH (
    TRUE (),
    Sales[Line Revenue] >= 1000, "1,000 and above",
    Sales[Line Revenue] >= 500, "500 to 999",
    "Below 500"
)

-- RELATED brings a value from the "one" side into a fact row
Store City = RELATED ( Store[city] )

-- RELATEDTABLE returns the related "many" rows; here in Store
Store Bills = COUNTROWS ( RELATEDTABLE ( Sales ) )
```

All in [`measures/calculated-columns.dax`](measures/calculated-columns.dax).

## Date table

A calculated table covering the dataset's fiscal year, with Indian fiscal year columns:

```dax
Date =
VAR FirstDate = DATE ( 2025, 4, 1 )
VAR LastDate  = DATE ( 2026, 3, 31 )
RETURN
    ADDCOLUMNS (
        CALENDAR ( FirstDate, LastDate ),
        "Year", YEAR ( [Date] ),
        "Month Number", MONTH ( [Date] ),
        "Month", FORMAT ( [Date], "MMM" ),
        "Year Month", FORMAT ( [Date], "YYYY-MM" ),
        "Weekday", FORMAT ( [Date], "ddd" ),
        "Weekday Number", WEEKDAY ( [Date], 2 ),
        "Is Weekend", WEEKDAY ( [Date], 2 ) >= 6,
        "Fiscal Year",
            VAR StartYear = IF ( MONTH ( [Date] ) >= 4, YEAR ( [Date] ), YEAR ( [Date] ) - 1 )
            RETURN "FY " & StartYear & "-" & RIGHT ( StartYear + 1, 2 ),
        "Fiscal Month Number", MOD ( MONTH ( [Date] ) + 8, 12 ) + 1,
        "Fiscal Quarter", "Q" & ( INT ( MOD ( MONTH ( [Date] ) + 8, 12 ) / 3 ) + 1 )
    )
```

- `Fiscal Month Number` is 1 for April and 12 for March. Select the `Month` column, **Sort by column > Fiscal Month Number**, so charts run April to March.
- `CALENDARAUTO ( 3 )` is an alternative that builds full fiscal years (ending in March) around the dates in your model.
- Then mark it as a date table and relate `'Date'[Date]` to `Sales[date]`.

File: [`measures/date-table.dax`](measures/date-table.dax).

## Aggregation basics

```dax
Gross Sales = SUMX ( Sales, Sales[qty] * Sales[unit_price] )
Total Discount = SUM ( Sales[discount] )
Revenue = SUMX ( Sales, Sales[qty] * Sales[unit_price] - Sales[discount] )
Units Sold = SUM ( Sales[qty] )
Bills = COUNTROWS ( Sales )
Products Sold = DISTINCTCOUNT ( Sales[product] )
Average Revenue per Store = AVERAGEX ( VALUES ( Store[store] ), [Revenue] )
```

- `SUM` adds up one column. `SUMX` evaluates an expression **for each row** of a table, then adds the results. You need `SUMX` for `qty * unit_price`, because "sum of qty times sum of price" is not the same number.
- `COUNTROWS ( Sales )` counts rows; `DISTINCTCOUNT` counts unique values.
- `AVERAGEX ( VALUES ( Store[store] ), [Revenue] )` computes revenue per store first, then averages those values.

File: [`measures/basics.dax`](measures/basics.dax).

## CALCULATE and filter context

**Filter context** is the set of filters active for a cell: from the visual's rows and columns, slicers, page and report filters. `CALCULATE` evaluates an expression in a **modified** filter context.

```dax
-- Replace any filter on category with Dairy
Dairy Revenue = CALCULATE ( [Revenue], Product[category] = "Dairy" )

-- Intersect with the existing filter instead of replacing it
Dairy Revenue (keep filters) =
CALCULATE ( [Revenue], KEEPFILTERS ( Product[category] = "Dairy" ) )

-- FILTER for conditions on expressions or several columns
Revenue from Big Bills =
CALCULATE (
    [Revenue],
    FILTER ( Sales, Sales[qty] * Sales[unit_price] - Sales[discount] >= 1000 )
)

-- Share of grand total: ALL removes every filter on Store
City Share of Total % =
DIVIDE ( [Revenue], CALCULATE ( [Revenue], ALL ( Store ) ) )

-- REMOVEFILTERS: same as ALL when used inside CALCULATE, clearer name
Revenue All Categories =
CALCULATE ( [Revenue], REMOVEFILTERS ( Product[category] ) )

-- % of what the user selected in slicers
Share of Visible Total % =
DIVIDE ( [Revenue], CALCULATE ( [Revenue], ALLSELECTED ( Product[category] ) ) )

-- Keep only the city filter on Store, remove the rest
Store Share within City % =
DIVIDE ( [Revenue], CALCULATE ( [Revenue], ALLEXCEPT ( Store, Store[city] ) ) )
```

| Function | What it does |
|---|---|
| `ALL ( Table or Column )` | Removes filters. Also returns all rows as a table outside `CALCULATE`. |
| `REMOVEFILTERS ( ... )` | Removes filters; only works as a `CALCULATE` modifier. |
| `ALLEXCEPT ( Table, Column, ... )` | Removes filters on the table except the listed columns. |
| `ALLSELECTED ( ... )` | Removes filters from the current visual but keeps outside filters such as slicers. |
| `KEEPFILTERS ( ... )` | Adds a filter that intersects with the existing one instead of replacing it. |
| `FILTER ( Table, Condition )` | Returns rows of a table that meet a condition. Iterates, so filter the smallest table possible. |

**Context transition:** when `CALCULATE` (or a measure reference, which has an implicit `CALCULATE`) runs inside a row context, the current row becomes a filter. That is why `AVERAGEX ( VALUES ( Store[store] ), [Revenue] )` gives revenue per store.

File: [`measures/filter-context.dax`](measures/filter-context.dax).

## Variables and DIVIDE

```dax
Discount % =
VAR GrossValue = [Gross Sales]
VAR DiscountValue = [Total Discount]
RETURN
    DIVIDE ( DiscountValue, GrossValue )
```

- `VAR` stores a value once; the formula is easier to read and the value is not recalculated.
- Variables are evaluated where they are **defined**, not where they are used. A variable used inside `CALCULATE` does not change with the new filters.
- `DIVIDE ( a, b )` returns BLANK (or an optional third argument) when `b` is 0 or BLANK, instead of an error. Use it instead of `/` for ratios.

## Time intelligence (Indian fiscal year)

Indian companies report on a fiscal year from **1 April to 31 March**. Year-to-date functions take a year-end date as text: `"3/31"`.

```dax
Revenue FYTD = TOTALYTD ( [Revenue], 'Date'[Date], "3/31" )
Revenue FYTD (DATESYTD) = CALCULATE ( [Revenue], DATESYTD ( 'Date'[Date], "3/31" ) )
Revenue MTD = TOTALMTD ( [Revenue], 'Date'[Date] )
Revenue QTD = TOTALQTD ( [Revenue], 'Date'[Date] )

Revenue LY = CALCULATE ( [Revenue], SAMEPERIODLASTYEAR ( 'Date'[Date] ) )
Revenue YoY % =
VAR CurrentRevenue = [Revenue]
VAR LastYearRevenue = [Revenue LY]
RETURN
    DIVIDE ( CurrentRevenue - LastYearRevenue, LastYearRevenue )

Revenue PM = CALCULATE ( [Revenue], DATEADD ( 'Date'[Date], -1, MONTH ) )
Revenue MoM % = DIVIDE ( [Revenue] - [Revenue PM], [Revenue PM] )
Revenue Previous Full Month = CALCULATE ( [Revenue], PREVIOUSMONTH ( 'Date'[Date] ) )

Revenue Rolling 3M =
CALCULATE (
    [Revenue],
    DATESINPERIOD ( 'Date'[Date], MAX ( 'Date'[Date] ), -3, MONTH )
)

Revenue Running Total =
CALCULATE (
    [Revenue],
    FILTER ( ALL ( 'Date'[Date] ), 'Date'[Date] <= MAX ( 'Date'[Date] ) )
)
```

- The sample data covers one fiscal year, so `Revenue LY` and `Revenue YoY %` return BLANK until you add a second year. That is expected, not a bug.
- `DATEADD ( ..., -1, MONTH )` shifts the dates in context by one month; `PREVIOUSMONTH` always returns the whole previous calendar month.
- `DATESINPERIOD ( dates, end, -3, MONTH )` returns the 3 months ending on `end`: the standard rolling window.
- Calendar quarters (Jan-Mar, Apr-Jun, ...) match Indian fiscal quarters, so `TOTALQTD` needs no extra argument. Label them with the `Fiscal Quarter` column.

File, including a rolling 3-month average: [`measures/time-intelligence.dax`](measures/time-intelligence.dax).

## Ranking and top N

```dax
Store Rank =
IF (
    HASONEVALUE ( Store[store] ),
    RANKX ( ALL ( Store[store] ), [Revenue], , DESC, DENSE )
)

Top 5 Products Revenue =
CALCULATE (
    [Revenue],
    TOPN ( 5, ALL ( Product[product] ), [Revenue], DESC )
)
```

- `RANKX` needs `ALL ( Store[store] )` (or `ALLSELECTED`) as its table. With only the current store in context, every store would rank 1.
- Ties: `DENSE` gives 1, 2, 2, 3; the default `SKIP` gives 1, 2, 2, 4.
- `HASONEVALUE` hides the rank on the total row, where it means nothing.
- `TOPN` can return more than N rows when values tie at the cut-off.
- For a simple "top 5 in a chart", the visual's **Top N** filter is often enough; use DAX when the top N must feed another calculation.

File: [`measures/ranking.dax`](measures/ranking.dax).

## Dynamic measures and scope

A metric picker: create a disconnected table (no relationships) and use it as a slicer.

```dax
Metric Picker =
DATATABLE (
    "Metric", STRING, "Order", INTEGER,
    { { "Revenue", 1 }, { "Units Sold", 2 }, { "Bills", 3 }, { "Average Bill Value", 4 } }
)

Selected Metric =
SWITCH (
    SELECTEDVALUE ( 'Metric Picker'[Metric], "Revenue" ),
    "Revenue", [Revenue],
    "Units Sold", [Units Sold],
    "Bills", [Bills],
    "Average Bill Value", [Average Bill Value]
)

Selected Metric Title = SELECTEDVALUE ( 'Metric Picker'[Metric], "Revenue" ) & " by month"
```

- `SELECTEDVALUE ( column, alternate )` returns the value when exactly one is selected, otherwise the alternate.
- `SWITCH ( TRUE (), cond1, result1, cond2, result2, else )` is a readable replacement for nested `IF`.
- `HASONEVALUE ( column )` is true when exactly one value is in the filter context.
- `ISINSCOPE ( column )` is true when the visual is grouping by that column at the current level. Use it in matrices to show different logic per level:

```dax
Share of Parent % =
SWITCH (
    TRUE (),
    ISINSCOPE ( Store[store] ),
        DIVIDE ( [Revenue], CALCULATE ( [Revenue], ALLEXCEPT ( Store, Store[city] ) ) ),
    ISINSCOPE ( Store[city] ),
        DIVIDE ( [Revenue], CALCULATE ( [Revenue], ALL ( Store ) ) ),
    1
)
```

Check the deepest level first: at the store level, `ISINSCOPE ( Store[city] )` is also true.

File: [`measures/dynamic-and-context.dax`](measures/dynamic-and-context.dax).

## USERELATIONSHIP

Two date columns in a fact table (for example order date and delivery date) can both relate to the Date table, but only one relationship can be active. Activate the other inside a measure:

```dax
Revenue by Delivery Date =
CALCULATE ( [Revenue], USERELATIONSHIP ( Sales[delivery_date], 'Date'[Date] ) )
```

The kirana dataset has only one date column, so this is a pattern to remember rather than a measure for this model.

## Row-level security

**Modeling > Manage roles**, pick a table and write a DAX filter that returns TRUE for the rows a role may see:

```dax
-- Static role "Pune managers", on the Store table
[city] = "Pune"

-- Dynamic role, on a mapping table StoreAccess ( email, store )
[email] = USERPRINCIPALNAME ()
```

- Filters on a dimension flow to the fact table through relationships, so filtering `Store` restricts `Sales`.
- Test with **Modeling > View as**. Assign users to roles in the Power BI service.
- RLS restricts viewers in the service. It does not hide data from people who can edit the report in Desktop.

File: [`measures/row-level-security.dax`](measures/row-level-security.dax).

## Power Query cleaning

[`kirana-store-sales-raw.csv`](https://github.com/SikhoNow/datasets/blob/main/data/kirana-store-sales-raw.csv) is the messy twin of the clean file: 40 exact duplicate rows, three date formats in one column, inconsistent city casing and spaces, blank discounts and payment modes, and payment mode variants such as `upi` and `Upi`.

Steps, in order:

1. **Remove duplicates** (Home > Remove rows > Remove duplicates with all columns selected).
2. **Trim** text columns (Transform > Format > Trim) and use **Capitalize each word** on `city`.
3. **Standardize payment mode** to `UPI`, `Cash`, `Card`; turn blanks into `Unknown` so they stay visible.
4. **Parse dates** that come in `YYYY-MM-DD`, `DD/MM/YYYY` and `D-Mon-YYYY` into one date type.
5. **Replace blank discounts with 0** and set number types on `qty`, `unit_price` and `discount`.
6. **Remove duplicates again**: some rows only become identical after cleaning.

The full M query is in [`measures/power-query-cleaning.m`](measures/power-query-cleaning.m). Compare your row count with the clean file: it should end close to 2,500 rows.

## Performance tips

- Keep a star schema. Avoid wide, flat tables and many-to-many relationships.
- Remove columns you do not use, especially high-cardinality text such as IDs you never report on.
- Prefer measures over calculated columns for anything aggregated.
- In `CALCULATE`, filter columns (`Product[category] = "Dairy"`) rather than whole tables (`FILTER ( Sales, ... )`) where you can.
- Use variables instead of repeating the same measure several times in one formula.
- Use **Performance analyzer** (View > Performance analyzer) to find slow visuals before guessing.
- Set data types correctly in Power Query: whole numbers and dates compress better than text.

## Common mistakes

- **Using `SUM` for a product of columns.** `SUM ( qty ) * SUM ( unit_price )` is wrong; use `SUMX`.
- **Dividing with `/`.** A zero denominator shows an error; use `DIVIDE`.
- **No marked date table.** Time intelligence returns wrong or blank results with a date column taken from the fact table.
- **Date table with gaps** or not covering every date in the fact table.
- **Sorting months alphabetically.** Use Sort by column with a month number (fiscal or calendar).
- **`RANKX` without `ALL`.** Every row ranks 1.
- **Bidirectional filters everywhere.** Causes ambiguity and slow reports.
- **Implicit measures** (dragging a numeric column into Values). Write explicit measures so the logic is visible and reusable.
- **Expecting a variable to change inside `CALCULATE`.** Variables are fixed where they are defined.

## 10 DAX interview questions

1. **What is the difference between a calculated column and a measure?**
   A column is computed per row at refresh and stored; a measure is computed at query time in the current filter context and not stored.
2. **What does `CALCULATE` do?**
   It evaluates an expression after modifying the filter context with the filter arguments you give it, and it performs context transition when called in a row context.
3. **Row context vs filter context?**
   Row context is "the current row" during iteration (calculated columns, `SUMX`). Filter context is the set of filters on the model for a visual cell. Row context does not filter related tables by itself; `CALCULATE` turns it into a filter.
4. **`SUM` vs `SUMX`?**
   `SUM` adds one column. `SUMX` evaluates an expression row by row over a table and then adds the results.
5. **`ALL` vs `ALLSELECTED` vs `ALLEXCEPT`?**
   `ALL` removes all filters on the table or column; `ALLSELECTED` removes filters from the visual but keeps outside filters like slicers; `ALLEXCEPT` removes all filters on a table except the listed columns.
6. **Why do you need a Date table?**
   Time intelligence functions need a continuous table with one row per date, marked as a date table, to shift and accumulate periods correctly.
7. **How do you calculate fiscal-year-to-date for an April to March year?**
   `TOTALYTD ( [Revenue], 'Date'[Date], "3/31" )`, or `CALCULATE` with `DATESYTD ( 'Date'[Date], "3/31" )`.
8. **What does `USERELATIONSHIP` do?**
   It activates an inactive relationship for the duration of one `CALCULATE`.
9. **Why use `DIVIDE` instead of `/`?**
   It handles division by zero or BLANK safely and returns BLANK or an alternate result instead of an error.
10. **How would you show each store's rank by revenue?**
    `RANKX ( ALL ( Store[store] ), [Revenue], , DESC, DENSE )`, wrapped in `HASONEVALUE` to hide it on totals.

More questions with longer answers: [Power BI DAX interview questions for freshers](https://sikhonow.in/blog/power-bi-dax-interview-questions-freshers). Short definitions with examples: [Power BI terms in the SikhoNow glossary](https://github.com/SikhoNow/data-analytics-glossary/blob/main/terms/power-bi.md).

## Practice projects

- [Power BI HR attrition dashboard](https://github.com/SikhoNow/data-analyst-portfolio-projects/blob/main/projects/03-power-bi-hr-attrition-dashboard.md)
- [Power BI sales dashboard on kirana data](https://github.com/SikhoNow/data-analyst-portfolio-projects/blob/main/projects/04-power-bi-sales-dashboard-kirana.md)
- [All portfolio projects](https://github.com/SikhoNow/data-analyst-portfolio-projects)

## Reference

- [DAX function reference (Microsoft Learn)](https://learn.microsoft.com/en-us/dax/)

## Contributing

Found a mistake or have a better pattern? Open an issue with the measure name and your version.

## License

[CC BY 4.0](LICENSE). Please credit: "Power BI DAX cheatsheet by SikhoNow (https://sikhonow.in)".

## About SikhoNow

[SikhoNow](https://sikhonow.in) teaches data analysis to Indian college students and freshers: Excel, SQL, Python, Power BI and using AI the smart way, in a live, small-batch program with real projects.

Free resources:
- [Free data analyst skill assessment](https://sikhonow.in/free-assessment): 10 minutes, AI-graded, with an honest report
- [SQL practice in the browser](https://sikhonow.in/sql-practice)
- [Portfolio projects with step-by-step guides](https://sikhonow.in/projects)
- [Free practice datasets](https://github.com/SikhoNow/datasets)
- [Data analytics glossary](https://sikhonow.in/glossary)
- [Free data tools](https://sikhonow.in/tools) and [blog](https://sikhonow.in/blog)
