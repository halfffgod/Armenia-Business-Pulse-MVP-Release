-- =============================================================================
-- ARMENIA BUSINESS PULSE
-- 03_QUARTERLY_COMPARISON.SQL
--
-- PURPOSE:
-- Compares taxpayer records between the 2026 Q2 and 2026 Q3 SRC snapshots.
--
-- IMPORTANT METHODOLOGICAL NOTE:
-- SRC figures are cumulative year-to-date amounts:
--   2026_Q2 = January through June
--   2026_Q3 = January through September
--
-- Therefore:
--   Q3 total - Q2 total = change in cumulative reported payments
--
-- This difference must NOT be interpreted as an exact standalone Q3 amount.
--
-- The comparison uses tax_id as the company identifier.
-- Original SRC ranks are preserved and are not recalculated or overwritten.
-- =============================================================================


-- QUERY 1: COMPANY-LEVEL COMPARISON — Q2 VS Q3
--
-- PURPOSE:
-- Compares each taxpayer's reported total payments between Q2 and Q3.
--
-- METHOD:
-- FULL OUTER JOIN ensures that companies appearing in only one snapshot
-- are also included in the result.
--
-- KEY COLUMNS:
-- q2_total_payments / q3_total_payments:
--   Reported cumulative payments in each snapshot.
--
-- payment_change:
--   Q3 cumulative payments minus Q2 cumulative payments.
--
-- payment_change_pct:
--   Percentage change relative to Q2 cumulative payments.
--   NULL is returned when the Q2 amount is zero or unavailable.
--
-- presence_status:
--   Present in both snapshots / New in Q3 / Missing in Q3.
--
-- IMPORTANT:
-- A company appearing only in one snapshot may still exist outside the
-- published Top 1000 in the other snapshot.
--
-- BUSINESS QUESTIONS:
-- How did reported cumulative payments change for each company?
-- Which companies appear in both snapshots?
-- Which companies appear in only one published Top 1000 list?

WITH q2 AS (
    SELECT
        tax_id,
        company_name,
        location,
        rank AS q2_source_rank,
        total_payments AS q2_total_payments
    FROM src_taxpayer_snapshots
    WHERE snapshot_period = '2026_Q2'
),

q3 AS (
    SELECT
        tax_id,
        company_name,
        location,
        rank AS q3_source_rank,
        total_payments AS q3_total_payments
    FROM src_taxpayer_snapshots
    WHERE snapshot_period = '2026_Q3'
)

SELECT
    COALESCE(q2.tax_id, q3.tax_id) AS tax_id,

    q2.company_name AS q2_company_name,
    q3.company_name AS q3_company_name,

    COALESCE(q3.company_name, q2.company_name) AS company_name,

    COALESCE(q3.location, q2.location) AS location,

    q2.q2_source_rank,
    q3.q3_source_rank,

    q2.q2_total_payments,
    q3.q3_total_payments,

    CASE
        WHEN q2.tax_id IS NOT NULL
         AND q3.tax_id IS NOT NULL
        THEN q3.q3_total_payments - q2.q2_total_payments
        ELSE NULL
    END AS payment_change,

    CASE
        WHEN q2.tax_id IS NOT NULL
         AND q3.tax_id IS NOT NULL
         AND q2.q2_total_payments IS NOT NULL
         AND q2.q2_total_payments <> 0
        THEN ROUND(
            (
                q3.q3_total_payments - q2.q2_total_payments
            ) / q2.q2_total_payments * 100,
            2
        )
        ELSE NULL
    END AS payment_change_pct,

    CASE
        WHEN q2.tax_id IS NOT NULL
         AND q3.tax_id IS NOT NULL
        THEN 'Present in both snapshots'

        WHEN q2.tax_id IS NULL
        THEN 'New in Q3 Top 1000'

        WHEN q3.tax_id IS NULL
        THEN 'Missing from Q3 Top 1000'
    END AS presence_status

FROM q2
FULL OUTER JOIN q3
    ON q2.tax_id = q3.tax_id

ORDER BY
    CASE
        WHEN q2.tax_id IS NOT NULL
         AND q3.tax_id IS NOT NULL
        THEN 1
        ELSE 2
    END,
    payment_change DESC NULLS LAST,
    tax_id;


-- QUERY 2: PAYMENT CHANGE SUMMARY — COMMON COMPANIES
--
-- PURPOSE:
-- Summarizes the change in cumulative reported payments for companies
-- present in BOTH Q2 and Q3.
--
-- METRICS:
-- common_companies:
--   Number of companies found in both snapshots.
--
-- q2_common_total:
--   Sum of Q2 cumulative payments for those companies.
--
-- q3_common_total:
--   Sum of Q3 cumulative payments for those same companies.
--
-- total_payment_change:
--   Difference between the two cumulative totals.
--
-- total_payment_change_pct:
--   Percentage change relative to the Q2 total.
--
-- IMPORTANT:
-- This comparison uses only companies present in both snapshots.
-- It does not include companies entering or leaving the published Top 1000.
--
-- The result describes cumulative payment changes, not standalone Q3 payments.

WITH q2 AS (
    SELECT
        tax_id,
        total_payments AS q2_total_payments
    FROM src_taxpayer_snapshots
    WHERE snapshot_period = '2026_Q2'
),

q3 AS (
    SELECT
        tax_id,
        total_payments AS q3_total_payments
    FROM src_taxpayer_snapshots
    WHERE snapshot_period = '2026_Q3'
),

common_companies AS (
    SELECT
        q2.tax_id,
        q2.q2_total_payments,
        q3.q3_total_payments
    FROM q2
    INNER JOIN q3
        ON q2.tax_id = q3.tax_id
)

SELECT
    COUNT(*) AS common_companies,

    SUM(q2_total_payments) AS q2_common_total,

    SUM(q3_total_payments) AS q3_common_total,

    SUM(q3_total_payments)
        - SUM(q2_total_payments) AS total_payment_change,

    ROUND(
        (
            SUM(q3_total_payments)
            - SUM(q2_total_payments)
        ) / NULLIF(SUM(q2_total_payments), 0) * 100,
        2
    ) AS total_payment_change_pct

FROM common_companies;


-- QUERY 3: BIGGEST PAYMENT INCREASES
--
-- PURPOSE:
-- Identifies companies with the largest positive changes in cumulative
-- reported payments between Q2 and Q3.
--
-- METHOD:
-- Only companies present in both snapshots are included.
--
-- payment_change:
--   Q3 cumulative payments minus Q2 cumulative payments.
--
-- payment_change_pct:
--   Percentage change relative to Q2 cumulative payments.
--
-- LIMIT:
-- Returns the 20 companies with the largest positive payment changes.
--
-- IMPORTANT:
-- These are changes between cumulative snapshots, not exact Q3-only amounts.
--
-- BUSINESS QUESTIONS:
-- Which companies show the largest increases?
-- Are the largest absolute increases also the largest percentage increases?

WITH q2 AS (
    SELECT
        tax_id,
        company_name,
        rank AS q2_source_rank,
        total_payments AS q2_total_payments
    FROM src_taxpayer_snapshots
    WHERE snapshot_period = '2026_Q2'
),

q3 AS (
    SELECT
        tax_id,
        company_name,
        rank AS q3_source_rank,
        total_payments AS q3_total_payments
    FROM src_taxpayer_snapshots
    WHERE snapshot_period = '2026_Q3'
),

comparison AS (
    SELECT
        q2.tax_id,

        q2.company_name AS q2_company_name,
        q3.company_name AS q3_company_name,

        q2.q2_source_rank,
        q3.q3_source_rank,

        q2.q2_total_payments,
        q3.q3_total_payments,

        q3.q3_total_payments
            - q2.q2_total_payments AS payment_change,

        (
            q3.q3_total_payments
            - q2.q2_total_payments
        ) / NULLIF(q2.q2_total_payments, 0) * 100
            AS payment_change_pct

    FROM q2
    INNER JOIN q3
        ON q2.tax_id = q3.tax_id

    WHERE q2.q2_total_payments IS NOT NULL
      AND q3.q3_total_payments IS NOT NULL
)

SELECT
    tax_id,

    COALESCE(q3_company_name, q2_company_name) AS company_name,

    q2_source_rank,
    q3_source_rank,

    q2_total_payments,
    q3_total_payments,

    ROUND(payment_change, 2) AS payment_change,

    ROUND(payment_change_pct, 2) AS payment_change_pct

FROM comparison

WHERE payment_change > 0

ORDER BY
    payment_change DESC,
    tax_id

LIMIT 20;


-- QUERY 4: BIGGEST PAYMENT DECREASES
--
-- PURPOSE:
-- Identifies companies with the largest negative changes in cumulative
-- reported payments between Q2 and Q3.
--
-- METHOD:
-- Only companies present in both snapshots are included.
--
-- payment_change:
--   Q3 cumulative payments minus Q2 cumulative payments.
--
-- Negative values indicate that the reported cumulative amount in Q3
-- is lower than the reported cumulative amount in Q2.
--
-- LIMIT:
-- Returns the 20 companies with the largest decreases by absolute amount.
--
-- IMPORTANT:
-- A decrease does not necessarily indicate a decline in business activity.
-- It may be affected by adjustments, refunds, corrections, or source changes.
-- The figures should be investigated before drawing business conclusions.
--
-- BUSINESS QUESTIONS:
-- Which companies show the largest decreases?
-- Are there unusually large negative changes that require investigation?

WITH q2 AS (
    SELECT
        tax_id,
        company_name,
        rank AS q2_source_rank,
        total_payments AS q2_total_payments
    FROM src_taxpayer_snapshots
    WHERE snapshot_period = '2026_Q2'
),

q3 AS (
    SELECT
        tax_id,
        company_name,
        rank AS q3_source_rank,
        total_payments AS q3_total_payments
    FROM src_taxpayer_snapshots
    WHERE snapshot_period = '2026_Q3'
),

comparison AS (
    SELECT
        q2.tax_id,

        q2.company_name AS q2_company_name,
        q3.company_name AS q3_company_name,

        q2.q2_source_rank,
        q3.q3_source_rank,

        q2.q2_total_payments,
        q3.q3_total_payments,

        q3.q3_total_payments
            - q2.q2_total_payments AS payment_change,

        (
            q3.q3_total_payments
            - q2.q2_total_payments
        ) / NULLIF(q2.q2_total_payments, 0) * 100
            AS payment_change_pct

    FROM q2
    INNER JOIN q3
        ON q2.tax_id = q3.tax_id

    WHERE q2.q2_total_payments IS NOT NULL
      AND q3.q3_total_payments IS NOT NULL
)

SELECT
    tax_id,

    COALESCE(q3_company_name, q2_company_name) AS company_name,

    q2_source_rank,
    q3_source_rank,

    q2_total_payments,
    q3_total_payments,

    ROUND(payment_change, 2) AS payment_change,

    ROUND(payment_change_pct, 2) AS payment_change_pct

FROM comparison

WHERE payment_change < 0

ORDER BY
    payment_change ASC,
    tax_id

LIMIT 20;


-- QUERY 5: SOURCE RANK MOVEMENT — Q2 VS Q3
--
-- PURPOSE:
-- Examines how companies' original SRC ranking positions changed
-- between the two snapshots.
--
-- CALCULATION:
-- rank_movement = Q2 source rank - Q3 source rank
--
-- INTERPRETATION:
-- Positive value:
--   The company moved UP in the ranking.
--
-- Negative value:
--   The company moved DOWN in the ranking.
--
-- Zero:
--   The company kept the same ranking position.
--
-- IMPORTANT:
-- The original SRC ranks are used, not independently calculated ranks.
-- Only companies present in both snapshots are included.
--
-- Rank movement does not necessarily correspond to payment growth.
-- A company's position can change because other companies' payments
-- also changed.
--
-- BUSINESS QUESTIONS:
-- Which companies improved their positions?
-- Which companies lost positions?
-- Are payment changes and rank movements consistent?

WITH q2 AS (
    SELECT
        tax_id,
        company_name,
        rank AS q2_source_rank,
        total_payments AS q2_total_payments
    FROM src_taxpayer_snapshots
    WHERE snapshot_period = '2026_Q2'
),

q3 AS (
    SELECT
        tax_id,
        company_name,
        rank AS q3_source_rank,
        total_payments AS q3_total_payments
    FROM src_taxpayer_snapshots
    WHERE snapshot_period = '2026_Q3'
)

SELECT
    q2.tax_id,

    COALESCE(q3.company_name, q2.company_name) AS company_name,

    q2.q2_source_rank,
    q3.q3_source_rank,

    q2.q2_total_payments,
    q3.q3_total_payments,

    q2.q2_source_rank
        - q3.q3_source_rank AS rank_movement,

    CASE
        WHEN q2.q2_source_rank > q3.q3_source_rank
        THEN 'Moved up'

        WHEN q2.q2_source_rank < q3.q3_source_rank
        THEN 'Moved down'

        ELSE 'No change'
    END AS rank_movement_status

FROM q2
INNER JOIN q3
    ON q2.tax_id = q3.tax_id

ORDER BY
    rank_movement DESC,
    q2.tax_id;


-- QUERY 6: NEW ENTRIES AND EXITS — TOP 1000
--
-- PURPOSE:
-- Identifies taxpayers that appear in only one of the two published
-- Top 1000 snapshots.
--
-- METHOD:
-- FULL OUTER JOIN compares Q2 and Q3 using tax_id.
--
-- MEMBERSHIP STATUS:
-- New in Q3 Top 1000:
--   The taxpayer appears in Q3 but not in Q2.
--
-- Missing from Q3 Top 1000:
--   The taxpayer appears in Q2 but not in Q3.
--
-- OUTPUT:
-- Company name, location, source rank, and reported payments
-- for the snapshot in which the taxpayer appears.
--
-- IMPORTANT:
-- "Missing from Q3 Top 1000" does NOT mean the company stopped operating.
-- It may simply have fallen below the published Top 1000 threshold.
--
-- Similarly, "New in Q3 Top 1000" does NOT necessarily mean that
-- the company was newly established.
--
-- BUSINESS QUESTIONS:
-- Which taxpayers entered the published Top 1000?
-- Which taxpayers no longer appear in the Q3 list?
-- What were their positions and reported payments?

WITH q2 AS (
    SELECT
        tax_id,
        company_name,
        location,
        rank AS q2_source_rank,
        total_payments AS q2_total_payments
    FROM src_taxpayer_snapshots
    WHERE snapshot_period = '2026_Q2'
),

q3 AS (
    SELECT
        tax_id,
        company_name,
        location,
        rank AS q3_source_rank,
        total_payments AS q3_total_payments
    FROM src_taxpayer_snapshots
    WHERE snapshot_period = '2026_Q3'
)

SELECT
    COALESCE(q2.tax_id, q3.tax_id) AS tax_id,

    COALESCE(q3.company_name, q2.company_name) AS company_name,

    COALESCE(q3.location, q2.location) AS location,

    q2.q2_source_rank,
    q3.q3_source_rank,

    q2.q2_total_payments,
    q3.q3_total_payments,

    CASE
        WHEN q2.tax_id IS NULL
        THEN 'New in Q3 Top 1000'

        WHEN q3.tax_id IS NULL
        THEN 'Missing from Q3 Top 1000'
    END AS membership_status

FROM q2
FULL OUTER JOIN q3
    ON q2.tax_id = q3.tax_id

WHERE q2.tax_id IS NULL
   OR q3.tax_id IS NULL

ORDER BY
    membership_status,
    COALESCE(q3.q3_source_rank, q2.q2_source_rank);