# Armenia Business Pulse

### Market & Company Intelligence \| Armenia's Top 1,000 Taxpayer Snapshots

**Armenia Business Pulse** is a data analytics portfolio project built
around quarterly Top 1,000 taxpayer publications from Armenia's State
Revenue Committee (SRC / ՊԵԿ). It turns published Excel files into a
repeatable data pipeline, a structured analytical database, SQL-based
analysis, and an interactive Power BI report.

The project explores: - Which companies appear among the largest
taxpayers in the published Top 1,000? - How concentrated are reported
tax payments among the largest taxpayers? - How do published rankings
and cumulative payment totals differ between snapshots? - How are
taxpayers and reported payments distributed across SRC-reported
locations? - What can be learned from the published payment composition?

> **Scope:** This project analyzes the SRC's published Top 1,000 lists.
> It is not a complete representation of all Armenian businesses or the
> entire Armenian economy.

## Contents

-   [Project at a glance](#project-at-a-glance)
-   [Data source and scope](#data-source-and-scope)
-   [Pipeline overview](#pipeline-overview)
-   [Project structure](#project-structure)
-   [Data preparation and quality](#data-preparation-and-quality)
-   [Database design](#database-design)
-   [SQL analysis](#sql-analysis)
-   [Power BI report](#power-bi-report)
-   [Selected findings](#selected-findings)
-   [Methodology](#methodology)
-   [How to run](#how-to-run)
-   [Tools](#tools)
-   [Project status and next steps](#project-status-and-next-steps)
-   [Limitations](#limitations)

## Project at a glance

  Item                Description
  ------------------- ----------------------------------------------------
  Project type        Data analytics / BI portfolio project
  Geography           Armenia
  Source              State Revenue Committee of the Republic of Armenia
  Dataset             Published Top 1,000 taxpayer snapshots
  Current periods     2026 Q2 and 2026 Q3
  Records processed   2,000 rows across two snapshots
  Database            DuckDB
  Analysis            SQL
  Dashboard           Power BI
  Pipeline language   Python
  Analytical grain    One taxpayer in one published snapshot

The current MVP processes two publications: - **2026 Q2:** cumulative
payments for January--June 2026 - **2026 Q3:** cumulative payments for
January--September 2026

Each snapshot contains 1,000 taxpayer records. They are retained
separately and are never added together as if they were independent
periods.

## Data source and scope

**Official source:** [SRC --- Top 1,000
taxpayers](https://src.taxservice.am/am/getMenusContents/120)

The SRC publishes Excel files containing taxpayer rankings and
payment-related fields. The current MVP includes the 2026 Q2 and Q3
publications.

### Main analytical fields

  -----------------------------------------------------------------------
  Field                               Description
  ----------------------------------- -----------------------------------
  `snapshot_period`                   Publication period, e.g. `2026_Q2`

  `rank`                              Rank published by the SRC

  `tax_id`                            Taxpayer identification number,
                                      stored as text

  `company_name`                      Name as published in the source

  `location`                          Location as published by the SRC

  `total_payments`                    Published total payments

  `tax_authority_payments`            Payments attributed to the tax
                                      authority

  `customs_authority_payments`        Payments attributed to the customs
                                      authority

  `profit_tax`                        Profit tax

  `income_tax`                        Income tax

  `vat`                               Value-added tax

  `excise_tax`                        Excise tax

  `other_taxes_fees`                  Other taxes and fees

  `vat_excise_refunds`                VAT and excise refunds

  `source_file`                       Source workbook name

  `source_file_hash`                  Source file hash

  `extracted_at`                      Extraction timestamp

  `source_excel_row`                  Original Excel row number

  `company_name_changed`              Flag for a name variation
                                      associated with the same tax ID
                                      across snapshots
  -----------------------------------------------------------------------

### Cumulative snapshot logic

The SRC publications are cumulative year-to-date (YTD) snapshots:

  Publication   Period covered
  ------------- --------------------
  Q1            January--March
  Q2            January--June
  Q3            January--September
  Q4            January--December

Q3 therefore includes amounts accumulated during Q1 and Q2 as well as
Q3. **Q3 minus Q2 is a change between cumulative snapshots; it should
not automatically be described as the exact standalone Q3 payment
amount.**

## Pipeline overview

``` text
SRC published Excel files
          |
          v
      Extraction
          |
          v
   Data transformation
   - column mapping
   - text cleanup
   - tax ID normalization
   - numeric conversion
   - source metadata and lineage
          |
          v
    Data validation
   - required fields
   - tax ID format
   - duplicate keys
   - rank continuity
   - payment reconciliation
   - missing and negative values
          |
          v
     Cleaned outputs
     - CSV
     - Excel review file
     - name-change review
     - quality report
          |
          v
       DuckDB
          |
          v
      SQL analysis
          |
          v
      Power BI report
```

DuckDB is the structured analytical store. The cleaned CSV is also used
as the Power BI import source in the current MVP.

## Project structure

``` text
Armenia-Business-Pulse-MVP-Release/
│
├── data/
│   ├── raw/src/
│   │   ├── 2026_Q2/
│   │   └── 2026_Q3/
│   ├── processed/
│   │   ├── src/
│   │   │   ├── src_top1000_cleaned.csv
│   │   │   ├── src_top1000_cleaned.xlsx
│   │   │   ├── src_name_change_review.csv
│   │   │   └── data_quality_report.xlsx
│   │   └── armenia_business_pulse.duckdb
│   ├── archive/
│   └── exports/
│
├── src/
│   ├── extractors/
│   ├── transformers/
│   │   └── clean_src.py
│   ├── validators/
│   │   └── data_quality.py
│   ├── storage/
│   │   └── load_src_to_duckdb.py
│   └── analytics/
│
├── sql/
│   ├── 01_database_overview.sql
│   ├── 02_taxpayer_rankings.sql
│   ├── 03_quarterly_comparison.sql
│   ├── 04_company_analysis.sql
│   └── 05_geographical_analysis.sql
│
├── config/
├── logs/
├── tests/
├── notebooks/run_sql.ipynb
├── powerbi/
├── scripts/
├── main.py
├── requirements.txt
├── .gitignore
└── README.md
```

Some directories are reserved for planned extensions and may currently
be empty.

## Data preparation and quality

The transformation script, `src/transformers/clean_src.py`, reads the
source workbooks and standardizes the records.

### Transformation steps

-   Reads the SRC Excel workbooks from period-specific folders.
-   Skips the workbook's metadata rows and reads the taxpayer records.
-   Maps source columns to standardized field names.
-   Cleans text and converts payment fields to numeric values.
-   Retains `tax_id` as a string and normalizes it to an eight-character
    representation so leading zeros are preserved.
-   Adds the snapshot period and source lineage fields.
-   Retains the original SRC rank and source Excel row number.
-   Produces a review file for company-name variations across snapshots.

### Company-name handling

Company names are not overwritten just to make them look consistent. A
normalized comparison is used to identify formatting-only differences,
such as spacing and quotation marks, separately from variations that may
need investigation.

The current data contains a name variation associated with tax ID
`03521619`: - 2026 Q2: `«ՄՈՒԼՏԻ-ԼԵՈՆ»` - 2026 Q3: `«ՍԻԹԻ ԳԱԶ»`

The same tax ID appears in both snapshots, but the name difference does
not by itself establish the underlying legal or business event. The
project flags it for review rather than assuming its cause.

### Validation checks

The validation process checks: - Required columns and required values -
Tax ID format - Uniqueness of the composite key (`snapshot_period`,
`tax_id`) - Numeric data types - Rank continuity within each snapshot -
Reconciliation of total payments against tax-authority and
customs-authority payments - Missing locations - Negative payment
values - Company-name variations across snapshots

### Current data-quality result

The latest report for the two-snapshot MVP recorded:

  Check summary     Result
  --------------- --------
  Total checks          10
  Passed                 7
  Warnings               3
  Failed                 0

Warnings: - **5 missing location values** across the two snapshots -
**153 negative numeric values**, retained for analysis and review - **1
company with a name variation** across snapshots

These values are not silently corrected. Missing locations remain
missing, negative amounts are preserved, and company-name variations are
flagged.

Report output: `data/processed/src/data_quality_report.xlsx`.

## Database design

The cleaned records are loaded into:

`data/processed/armenia_business_pulse.duckdb`

### Main table

`src_taxpayer_snapshots`

The table stores one row per taxpayer per snapshot.

**Composite primary key:**

``` sql
(snapshot_period, tax_id)
```

This allows the same taxpayer to appear in multiple reporting periods
while preventing duplicate taxpayer-period records.

### Loading behavior

`src/storage/load_src_to_duckdb.py` loads the cleaned CSV into DuckDB.
The loading process is designed to be re-runnable: incoming snapshot
periods are replaced within a transaction rather than appended blindly.
This avoids duplicate rows when the same input is loaded more than once.

### Current database volume

  Snapshot           Rows Rank range
  ----------- ----------- ------------
  2026 Q2           1,000 1--1,000
  2026 Q3           1,000 1--1,000
  **Total**     **2,000** ---

Tax IDs are stored as `VARCHAR`, preserving leading zeros.

## SQL analysis

Five SQL scripts form the current analytical layer. They are executed
and reviewed in `notebooks/run_sql.ipynb`.

### 1. Database overview --- `01_database_overview.sql`

-   Snapshot row counts and rank ranges
-   Total payments by snapshot
-   Table schema
-   Missing-value overview
-   Company-name differences across snapshots

### 2. Taxpayer rankings --- `02_taxpayer_rankings.sql`

-   Top 20 taxpayers in each snapshot
-   Payment composition among leading taxpayers
-   Top 10 concentration within the published Top 1,000
-   Source-rank validation
-   Differences between source order and payment-based ordering
-   Changes in Top 10 membership

### 3. Snapshot comparison --- `03_quarterly_comparison.sql`

-   Full outer join by tax ID
-   Common taxpayers and one-snapshot-only records
-   Payment changes for taxpayers present in both snapshots
-   Largest positive payment changes
-   Payment decreases, if any
-   Published rank movement
-   Entries and exits from the published Top 1,000

The analysis distinguishes the common-taxpayer cohort from the overall
Top 1,000 lists.

### 4. Company analysis --- `04_company_analysis.sql`

-   Company name and location by snapshot
-   Published rank
-   Total payments and payment change
-   Tax-payment composition
-   Rank movement
-   Company-name variation flag

The selected tax ID can be changed in the query to examine another
taxpayer.

### 5. Geographical analysis --- `05_geographical_analysis.sql`

-   Taxpayer counts by reported location
-   Payment totals by reported location
-   Location-level shares
-   Snapshot comparisons
-   Leading taxpayers within location groups
-   Missing-location records

Location values are normalized for grouping only. Missing locations are
not inferred or manually assigned.

## Power BI report

The current Power BI MVP imports the cleaned CSV. DuckDB remains the
structured analytical database; a direct DuckDB connection is not
required for the current report.

### Data model

The report includes: - `src_top1000_cleaned` --- imported taxpayer
snapshot data - `DimSnapshot` --- snapshot dimension used by the slicer
and relationships - `KeyMeasures` --- dedicated home for DAX measures

`DimSnapshot[snapshot_period]` is related to the main table's
`snapshot_period`. Tax IDs are kept as text to preserve leading zeros.

### DAX measures

**General indicators** - Total Tax Payments - Taxpayer Count - Average
Tax Payments

**Payment authority composition** - Tax Authority Share - Customs
Authority Share

**Top 10 analysis** - Top 10 Tax Payments - Top 10 Share

**Snapshot comparison** - Previous Snapshot Payments - Payment Change -
Payment Change %

**Tax categories** - Profit Tax - Income Tax - VAT - Excise Tax - Other
Taxes & Fees - VAT & Excise Refunds

### Page 1 --- Executive Overview

The first report page provides a high-level view of the selected
snapshot.


<img width="2244" height="1258" alt="Screenshot 2026-12-06 180800" src="https://github.com/user-attachments/assets/cb6a5b05-5cbc-4a11-8d5f-3e05544ab7a7" />


Current components: - Snapshot period slicer - Total Tax Payments card -
Taxpayer Count card - Average Tax Payments card - Top 10 Share card -
Total Tax Payments by Snapshot comparison chart - Payment Authority
Composition donut chart - Tax Category Breakdown chart - A note
explaining that payment figures are cumulative YTD amounts

The snapshot comparison chart is intended to retain both Q2 and Q3 even
when the slicer selection changes. The other visuals respond to the
selected snapshot.



### Page 2 --- Taxpayer Rankings

The second report page focuses on the largest taxpayers in the selected SRC snapshot and provides both a ranked overview and a detailed taxpayer table.

Current components:

- Snapshot period slicer with Q2 and Q3 selections
- Total Tax Payments card
- Taxpayer Count card
- Top 10 Tax Payments card
- Top 10 Share card
- Top 20 Taxpayers horizontal bar chart
- Top 10 Taxpayers horizontal bar chart
- Taxpayer Ranking Details table


<img width="2240" height="1260" alt="Screenshot 2026-12-17 175307" src="https://github.com/user-attachments/assets/e6547c6e-5019-4cea-bbbf-201363297f1b" />


The ranking charts use the SRC-published `rank` field to define the Top 20 and Top 10 populations and display companies by `total_payments`. The detailed table includes the published rank, company name, total payments, tax ID, and reported location.

The slicer allows the report viewer to select either snapshot or both. When both snapshots are selected, the cards and table aggregate/include records from both reporting periods. These combined values are a multi-snapshot view, **not** a single-period total and should not be interpreted as a standalone annual or quarterly figure. For period-specific ranking analysis, select one snapshot at a time.

As with the rest of the report, payment figures are cumulative year-to-date (YTD) amounts. The published SRC rank is preserved rather than recalculated from the payment values.

## Selected findings

The findings below are based only on the two currently processed SRC
snapshots. Amounts are in AMD unless stated otherwise.

### Snapshot totals

  Indicator                                       2026 Q2            2026 Q3
  ------------------------------------ ------------------ ------------------
  Published taxpayers                               1,000              1,000
  Total payments                          \~1.111 billion    \~1.639 billion
  Top 10 payments                        \~261.09 million   \~370.68 million
  Top 10 share of Top 1,000 payments               23.50%             22.62%

The Top 10 share uses the total payments of the published Top 1,000 in
the corresponding snapshot as its denominator. It is not a share of all
payments or all economic activity in Armenia.

### Leading taxpayers

The five leading taxpayers in Q2 were: 1. Zangezur Copper Molybdenum
Combine 2. Mobile Center Art 3. Ardshinbank 4. Gazprom Armenia 5. Grand
Tobacco

The five leading taxpayers in Q3 were: 1. Mobile Center Art 2. Zangezur
Copper Molybdenum Combine 3. Grand Tobacco 4. Gazprom Armenia 5.
Ardshinbank

The order changed, while the same five companies remained among the top
five.

### Top 10 membership

Eight companies remained in the Top 10 across the two snapshots. - Kapan
Mining and IMVBAM were in the Q2 Top 10 but not in the Q3 Top 10. -
Philip Morris Armenia and International Masis Tobacco appeared in the Q3
Top 10.

A company appearing in only one published Top 1,000 list should not
automatically be interpreted as newly established or closed. It may have
moved above or below the publication's Top 1,000 threshold.

### Common-taxpayer comparison

The comparison identified 935 taxpayers present in both snapshots.

For this common group: - Q2 cumulative payments: approximately AMD 1.096
billion - Q3 cumulative payments: approximately AMD 1.611 billion -
Difference between snapshots: approximately AMD 514.36 million -
Relative change from the Q2 cumulative value: approximately 46.92%

This is a comparison of cumulative snapshot values for the common group,
not a standalone measure of Q3-only payments.

### Geographical distribution

Yerevan accounted for the largest share of records and reported payments
in both snapshots.

In Q3: - 817 of the 1,000 listed taxpayers had Yerevan as their reported
location. - Yerevan represented approximately 83.09% of total payments
when measured against the full Top 1,000 snapshot total. - Syunik was
the second-largest location group by reported payments, at approximately
6.21%.

These figures describe the SRC-reported location field. They do not
necessarily describe where a company carries out all its operations.

## Methodology

The following rules guide the analysis.

1.  **Preserve each snapshot.** Q2 and Q3 are stored as separate
    observations and are not added together.
2.  **Treat payments as cumulative YTD values.** Differences between
    snapshots are changes in cumulative values, not automatically
    standalone quarterly payments.
3.  **Match taxpayers by tax ID.** Records are matched using `tax_id`,
    not company name, because names can change or have formatting
    differences.
4.  **Preserve source ranks.** The original SRC rank is retained and is
    not silently replaced with a recalculated rank.
5.  **Preserve missing and negative values.** Missing locations remain
    null. Negative payment values are retained and flagged rather than
    removed or changed to zero.
6.  **Avoid unsupported business conclusions.** Tax payments are not
    equivalent to revenue, profit, market share, company valuation, or
    economic contribution.
7.  **Interpret list entries and exits carefully.** Absence from one
    snapshot does not prove that a business was created or closed.

## How to run

### Prerequisites

-   Python
-   Git, if cloning the repository
-   Power BI Desktop, to open the report
-   SRC source Excel workbooks for the relevant snapshot periods

### 1. Clone the repository

``` bash
git clone <repository-url>
cd Armenia-Business-Pulse-MVP-Release
```

Replace `<repository-url>` with the actual GitHub repository URL.

### 2. Create and activate a virtual environment

Windows PowerShell:

``` powershell
python -m venv .venv
.\.venv\Scripts\Activate.ps1
```

### 3. Install dependencies

``` powershell
pip install -r requirements.txt
```

### 4. Place source workbooks in the expected folders

For the current MVP:

``` text
data/raw/src/2026_Q2/
data/raw/src/2026_Q3/
```

The transformer expects source workbooks matching the Top 1,000 filename
pattern configured in the script.

### 5. Transform the source data

``` powershell
python src/transformers/clean_src.py
```

This generates the cleaned CSV and Excel outputs, along with the
company-name review file.

### 6. Generate the data-quality report

``` powershell
python src/validators/data_quality.py
```

Review warnings before proceeding.

### 7. Load the data into DuckDB

``` powershell
python src/storage/load_src_to_duckdb.py
```

The database is created or updated at:

``` text
data/processed/armenia_business_pulse.duckdb
```

### 8. Run the SQL analysis

Open `notebooks/run_sql.ipynb` and run the notebook cells to execute the
five SQL scripts and inspect their results.

### 9. Open the Power BI report

Open the `.pbix` file in Power BI Desktop. The current MVP report
imports the cleaned CSV. If the CSV is moved, update the source path in
Power BI.

> **Reproducibility note:** These commands describe the current
> workflow. Full orchestration through `main.py` and automated retrieval
> of newly published SRC files are planned extensions, not prerequisites
> for running the current steps individually.

## Tools

  Tool               Role
  ------------------ ---------------------------------------------------------
  Python             Transformation, validation, and loading
  pandas             Tabular data preparation
  DuckDB             Local analytical database
  SQL                Ranking, comparison, company, and geographical analysis
  Power BI Desktop   Interactive report
  Power Query        Data import and shaping
  DAX                KPI and comparison measures
  Jupyter Notebook   Executing and reviewing SQL analysis
  Git / GitHub       Version control and portfolio presentation

## Project status and next steps

### Completed for the current MVP

-   [x] Processed 2026 Q2 and Q3 SRC snapshots
-   [x] Standardized source columns and data types
-   [x] Preserved tax IDs as text
-   [x] Added source lineage fields
-   [x] Built data-quality checks and review outputs
-   [x] Loaded 2,000 records into DuckDB
-   [x] Created the composite snapshot/tax ID key
-   [x] Completed five SQL analysis scripts
-   [x] Built the initial Power BI data model and core measures
-   [x] Built the Executive Overview page

### In progress

-   [x] Complete the Taxpayer Rankings page
-   [ ] Refine remaining Power BI report layout and interactions
-   [ ] Complete the remaining report pages

### Planned extensions

-   [ ] Add earlier historical snapshots, beginning with 2022 where
    source files are available
-   [ ] Automate detection and retrieval of newly published SRC files
-   [ ] Orchestrate the workflow through a single entry point
-   [ ] Expand automated tests and pipeline logging
-   [ ] Consider a direct DuckDB-to-Power BI connection
-   [ ] Add longer-term trend analysis when enough comparable snapshots
    are available

Longer-term trend analysis is intentionally outside the current
two-snapshot MVP. Two cumulative snapshots support a limited comparison,
not a robust multi-period trend study.

## Limitations

-   The current dataset covers only the published Top 1,000 taxpayers in
    two 2026 snapshots.
-   It does not include every registered company or every taxpayer in
    Armenia.
-   Source payment values are cumulative year-to-date amounts.
-   The SRC-reported location field may not represent the full
    geographic footprint of a business.
-   Missing location values are not inferred.
-   Negative payment values are retained, but their causes are not
    established by this dataset alone.
-   Company-name variations are flagged; legal name changes are not
    independently verified.
-   Tax payments cannot be used as a direct substitute for revenue,
    profit, market share, or company valuation.
-   Historical ingestion and automated source-file retrieval are not yet
    implemented in the current MVP.

## Disclaimer

This is an independent data analytics portfolio project based on
publicly available SRC publications. It is not affiliated with or
endorsed by the State Revenue Committee of the Republic of Armenia.

The analysis is descriptive. Findings should be interpreted within the
scope, definitions, and limitations of the published source data.
