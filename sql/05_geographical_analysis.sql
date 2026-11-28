
-- ============================================================
-- ARMENIA BUSINESS PULSE
-- 05. GEOGRAPHICAL ANALYSIS
-- ============================================================
--
-- PURPOSE:
-- Analyze the geographical distribution of taxpayers and
-- their cumulative tax payments across SRC snapshots.
--
-- IMPORTANT:
-- 1. Location values come directly from SRC source data.
-- 2. Missing locations are not inferred or filled.
-- 3. Location values are normalized for grouping:
--    - leading/trailing spaces are removed;
--    - text is converted to uppercase;
--    - NULL and empty values are grouped as MISSING.
-- 4. Payment figures are cumulative YTD snapshot values.
-- 5. Analysis covers only the published Top 1000 taxpayers.
-- 6. Location does not necessarily represent the actual
--    geographical distribution of business operations.
--
-- ============================================================


-- ============================================================
-- QUERY 1: TAXPAYER DISTRIBUTION BY LOCATION
-- PURPOSE:
-- Count taxpayers in each location for every snapshot.
-- ============================================================

WITH location_data AS (
    SELECT
        snapshot_period,
        CASE
            WHEN location IS NULL OR TRIM(location) = ''
                THEN 'MISSING'
            ELSE UPPER(TRIM(location))
        END AS normalized_location,
        tax_id,
        total_payments
    FROM src_taxpayer_snapshots
)

SELECT
    snapshot_period,
    normalized_location AS location,
    COUNT(*) AS taxpayer_count,
    ROUND(
        100.0 * COUNT(*) /
        SUM(COUNT(*)) OVER (PARTITION BY snapshot_period),
        2
    ) AS taxpayer_share_pct,
    SUM(total_payments) AS total_payments
FROM location_data
GROUP BY
    snapshot_period,
    normalized_location
ORDER BY
    snapshot_period,
    taxpayer_count DESC;


-- ============================================================
-- QUERY 2: PAYMENT VOLUME BY LOCATION
-- PURPOSE:
-- Compare cumulative payments across locations.
-- Calculate each location's share of all Top 1000 payments.
-- ============================================================

WITH location_totals AS (
    SELECT
        snapshot_period,
        CASE
            WHEN location IS NULL OR TRIM(location) = ''
                THEN 'MISSING'
            ELSE UPPER(TRIM(location))
        END AS normalized_location,
        COUNT(*) AS taxpayer_count,
        SUM(total_payments) AS location_payments
    FROM src_taxpayer_snapshots
    GROUP BY
        snapshot_period,
        normalized_location
)

SELECT
    snapshot_period,
    normalized_location AS location,
    taxpayer_count,
    location_payments,
    ROUND(
        100.0 * location_payments /
        NULLIF(
            SUM(location_payments) OVER (
                PARTITION BY snapshot_period
            ),
            0
        ),
        2
    ) AS payment_share_pct
FROM location_totals
ORDER BY
    snapshot_period,
    location_payments DESC;


-- ============================================================
-- QUERY 3: LOCATION COMPARISON BETWEEN Q2 AND Q3
-- PURPOSE:
-- Compare taxpayer counts and cumulative payments by location.
--
-- Positive payment change = higher Q3 cumulative payments.
-- Negative payment change = lower Q3 cumulative payments.
-- ============================================================

WITH location_data AS (
    SELECT
        snapshot_period,
        CASE
            WHEN location IS NULL OR TRIM(location) = ''
                THEN 'MISSING'
            ELSE UPPER(TRIM(location))
        END AS normalized_location,
        tax_id,
        total_payments
    FROM src_taxpayer_snapshots
),

q2 AS (
    SELECT
        normalized_location,
        COUNT(*) AS q2_taxpayer_count,
        SUM(total_payments) AS q2_payments
    FROM location_data
    WHERE snapshot_period = '2026_Q2'
    GROUP BY normalized_location
),

q3 AS (
    SELECT
        normalized_location,
        COUNT(*) AS q3_taxpayer_count,
        SUM(total_payments) AS q3_payments
    FROM location_data
    WHERE snapshot_period = '2026_Q3'
    GROUP BY normalized_location
)

SELECT
    COALESCE(q2.normalized_location, q3.normalized_location)
        AS location,
    q2.q2_taxpayer_count,
    q3.q3_taxpayer_count,
    q3.q3_taxpayer_count - q2.q2_taxpayer_count
        AS taxpayer_count_change,
    q2.q2_payments,
    q3.q3_payments,
    q3.q3_payments - q2.q2_payments
        AS payment_change,
    ROUND(
        100.0 * (q3.q3_payments - q2.q2_payments)
        / NULLIF(q2.q2_payments, 0),
        2
    ) AS payment_change_pct
FROM q2
FULL OUTER JOIN q3
    ON q2.normalized_location = q3.normalized_location
ORDER BY
    q3.q3_payments DESC NULLS LAST;


-- ============================================================
-- QUERY 4: TOP 5 TAXPAYERS IN EACH LOCATION
-- PURPOSE:
-- Identify the five largest taxpayers by cumulative payments
-- within each location and snapshot.
--
-- Original SRC rank is preserved separately.
-- ============================================================

WITH location_data AS (
    SELECT
        snapshot_period,
        tax_id,
        company_name,
        CASE
            WHEN location IS NULL OR TRIM(location) = ''
                THEN 'MISSING'
            ELSE UPPER(TRIM(location))
        END AS normalized_location,
        rank AS source_rank,
        total_payments
    FROM src_taxpayer_snapshots
),

ranked_taxpayers AS (
    SELECT
        *,
        ROW_NUMBER() OVER (
            PARTITION BY snapshot_period, normalized_location
            ORDER BY total_payments DESC NULLS LAST
        ) AS location_payment_rank
    FROM location_data
)

SELECT
    snapshot_period,
    normalized_location AS location,
    location_payment_rank,
    tax_id,
    company_name,
    source_rank,
    total_payments
FROM ranked_taxpayers
WHERE location_payment_rank <= 5
ORDER BY
    snapshot_period,
    normalized_location,
    location_payment_rank;


-- ============================================================
-- QUERY 5: LOCATION DATA QUALITY
-- PURPOSE:
-- Measure missing and available location values per snapshot.
-- ============================================================

SELECT
    snapshot_period,
    COUNT(*) AS total_taxpayers,

    SUM(
        CASE
            WHEN location IS NULL OR TRIM(location) = ''
                THEN 1
            ELSE 0
        END
    ) AS missing_location_count,

    SUM(
        CASE
            WHEN location IS NOT NULL AND TRIM(location) <> ''
                THEN 1
            ELSE 0
        END
    ) AS available_location_count,

    ROUND(
        100.0 * SUM(
            CASE
                WHEN location IS NULL OR TRIM(location) = ''
                    THEN 1
                ELSE 0
            END
        ) / NULLIF(COUNT(*), 0),
        2
    ) AS missing_location_pct,

    COUNT(
        DISTINCT CASE
            WHEN location IS NOT NULL AND TRIM(location) <> ''
                THEN UPPER(TRIM(location))
        END
    ) AS distinct_locations

FROM src_taxpayer_snapshots
GROUP BY snapshot_period
ORDER BY snapshot_period;


-- ============================================================
-- QUERY 6: TOP 3 LOCATION PAYMENT CONCENTRATION
-- PURPOSE:
-- Measure how much of all Top 1000 cumulative payments
-- comes from the three largest non-missing location groups.
--
-- The denominator includes all Top 1000 taxpayers,
-- including those with missing locations.
-- ============================================================

WITH location_totals AS (
    SELECT
        snapshot_period,
        UPPER(TRIM(location)) AS normalized_location,
        SUM(total_payments) AS location_payments
    FROM src_taxpayer_snapshots
    WHERE location IS NOT NULL
      AND TRIM(location) <> ''
    GROUP BY
        snapshot_period,
        UPPER(TRIM(location))
),

ranked_locations AS (
    SELECT
        *,
        ROW_NUMBER() OVER (
            PARTITION BY snapshot_period
            ORDER BY location_payments DESC
        ) AS location_rank
    FROM location_totals
),

top_three AS (
    SELECT
        snapshot_period,
        SUM(location_payments) AS top_three_payments,
        COUNT(*) AS locations_in_top_three
    FROM ranked_locations
    WHERE location_rank <= 3
    GROUP BY snapshot_period
),

snapshot_totals AS (
    SELECT
        snapshot_period,
        SUM(total_payments) AS all_taxpayer_payments
    FROM src_taxpayer_snapshots
    GROUP BY snapshot_period
)

SELECT
    s.snapshot_period,
    t.locations_in_top_three,
    t.top_three_payments,
    s.all_taxpayer_payments,
    ROUND(
        100.0 * t.top_three_payments
        / NULLIF(s.all_taxpayer_payments, 0),
        2
    ) AS top_three_location_share_pct
FROM snapshot_totals s
LEFT JOIN top_three t
    ON s.snapshot_period = t.snapshot_period
ORDER BY s.snapshot_period;


-- ============================================================
-- END OF FILE
-- ============================================================
