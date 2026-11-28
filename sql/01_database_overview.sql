
-- ============================================================
-- ARMENIA BUSINESS PULSE
-- 01 - DATABASE OVERVIEW
-- ============================================================
--
-- PURPOSE:
-- This SQL file provides an initial overview of the DuckDB
-- database and the SRC Top 1000 taxpayer snapshot dataset.
--
-- TABLE:
-- src_taxpayer_snapshots
--
-- ANALYSIS:
-- 1. Snapshot overview
-- 2. Total payments by snapshot
-- 3. Database table structure
-- 4. Missing values overview
-- 5. Company name variations across snapshots
--
-- IMPORTANT DATA NOTES:
-- - Each snapshot is stored separately.
-- - SRC quarterly reports contain cumulative YTD figures.
-- - Missing locations are preserved as NULL.
-- - Negative payment values are preserved.
-- - Tax IDs are stored as VARCHAR to preserve leading zeros.
-- ============================================================


-- ------------------------------------------------------------
-- QUERY 1: SNAPSHOT OVERVIEW
-- ------------------------------------------------------------
-- PURPOSE:
-- Shows how many taxpayer records are stored for each snapshot.
--
-- METRICS:
-- - total_companies: number of records
-- - min_rank / max_rank: minimum and maximum source rank
-- - unique_tax_ids: number of distinct taxpayer IDs
--
-- EXPECTED RESULT:
-- Each snapshot should contain 1,000 records with ranks
-- ranging from 1 to 1,000.
--
-- WHY IT MATTERS:
-- This is an initial completeness check for the loaded dataset.
-- ------------------------------------------------------------

SELECT
    snapshot_period,
    COUNT(*) AS total_companies,
    COUNT(DISTINCT tax_id) AS unique_tax_ids,
    MIN(rank) AS min_rank,
    MAX(rank) AS max_rank

FROM src_taxpayer_snapshots

GROUP BY snapshot_period
ORDER BY snapshot_period;


-- ------------------------------------------------------------
-- QUERY 2: TOTAL PAYMENTS BY SNAPSHOT
-- ------------------------------------------------------------
-- PURPOSE:
-- Calculates the sum of reported total payments for each
-- available snapshot.
--
-- METRICS:
-- - total_payments: sum of total payments
-- - tax_authority_payments: payments to the tax authority
-- - customs_authority_payments: payments to the customs authority
--
-- IMPORTANT:
-- SRC snapshots contain cumulative year-to-date figures.
-- For example:
-- - Q2 covers January through June.
-- - Q3 covers January through September.
--
-- Therefore, the difference between Q2 and Q3 is not a
-- standalone Q3 payment amount.
--
-- These totals describe the companies included in the
-- published Top 1000 dataset, not all Armenian businesses.
-- ------------------------------------------------------------

SELECT
    snapshot_period,

    COUNT(*) AS total_companies,

    ROUND(
        SUM(total_payments), 2
    ) AS total_payments,

    ROUND(
        SUM(tax_authority_payments), 2
    ) AS tax_authority_payments,

    ROUND(
        SUM(customs_authority_payments), 2
    ) AS customs_authority_payments

FROM src_taxpayer_snapshots

GROUP BY snapshot_period
ORDER BY snapshot_period;


-- ------------------------------------------------------------
-- QUERY 3: DATABASE TABLE STRUCTURE
-- ------------------------------------------------------------
-- PURPOSE:
-- Displays the schema of the taxpayer snapshot table.
--
-- WHAT TO CHECK:
-- - Column names
-- - Data types
-- - Nullability
-- - Primary key information
--
-- IMPORTANT:
-- tax_id is stored as VARCHAR rather than an integer.
-- This preserves leading zeros in taxpayer identification
-- numbers.
--
-- snapshot_period and tax_id together form the composite key.
-- ------------------------------------------------------------

DESCRIBE src_taxpayer_snapshots;


-- ------------------------------------------------------------
-- QUERY 4: MISSING VALUES OVERVIEW
-- ------------------------------------------------------------
-- PURPOSE:
-- Counts missing values in important business and financial
-- columns for each snapshot.
--
-- METRICS:
-- - missing_company_names
-- - missing_locations
-- - missing_total_payments
-- - missing_tax_authority_payments
-- - missing_customs_authority_payments
--
-- IMPORTANT:
-- Missing locations are not automatically filled or inferred.
-- They remain NULL to preserve source data integrity.
--
-- WHY IT MATTERS:
-- Missing values can affect geographical analysis and
-- financial aggregations.
-- ------------------------------------------------------------

SELECT
    snapshot_period,

    COUNT(*) FILTER (
        WHERE company_name IS NULL OR TRIM(company_name) = ''
    ) AS missing_company_names,

    COUNT(*) FILTER (
        WHERE location IS NULL OR TRIM(location) = ''
    ) AS missing_locations,

    COUNT(*) FILTER (
        WHERE total_payments IS NULL
    ) AS missing_total_payments,

    COUNT(*) FILTER (
        WHERE tax_authority_payments IS NULL
    ) AS missing_tax_authority_payments,

    COUNT(*) FILTER (
        WHERE customs_authority_payments IS NULL
    ) AS missing_customs_authority_payments

FROM src_taxpayer_snapshots

GROUP BY snapshot_period
ORDER BY snapshot_period;


-- ------------------------------------------------------------
-- QUERY 5: COMPANY NAME VARIATIONS ACROSS SNAPSHOTS
-- ------------------------------------------------------------
-- PURPOSE:
-- Identifies taxpayer IDs whose original company name differs
-- between available snapshots.
--
-- WHY IT MATTERS:
-- Company names may change, or the source may use different
-- quotation marks, spacing, abbreviations, or legal suffixes.
--
-- IMPORTANT:
-- This query compares original company_name values.
-- It does not normalize quotation marks or whitespace.
--
-- Therefore, some returned records may represent formatting
-- differences rather than genuine company name changes.
--
-- The results should be reviewed before interpreting them
-- as actual legal name changes.
-- ------------------------------------------------------------

SELECT
    tax_id,

    COUNT(DISTINCT snapshot_period) AS snapshots_found,

    COUNT(DISTINCT company_name) AS distinct_name_versions,

    STRING_AGG(
        DISTINCT snapshot_period || ': ' || company_name,
        ' | '
        ORDER BY snapshot_period || ': ' || company_name
    ) AS name_history

FROM src_taxpayer_snapshots

GROUP BY tax_id

HAVING COUNT(DISTINCT company_name) > 1

ORDER BY tax_id;
