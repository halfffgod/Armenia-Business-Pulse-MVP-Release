
-- ============================================================
-- ARMENIA BUSINESS PULSE
-- 02 - TAXPAYER RANKINGS
-- ============================================================
--
-- PURPOSE:
-- Analyze the largest taxpayers included in SRC Top 1000
-- snapshots and examine their payment structure and rankings.
--
-- TABLE:
-- src_taxpayer_snapshots
--
-- ANALYSIS:
-- 1. Top 20 taxpayers per snapshot
-- 2. Top 10 payment composition
-- 3. Top 10 concentration
-- 4. Source rank validation summary
-- 5. Detailed source rank differences
-- 6. Top 10 membership comparison: Q2 vs Q3
--
-- IMPORTANT DATA NOTES:
-- - Each snapshot is stored separately.
-- - Q2 and Q3 figures are cumulative year-to-date amounts.
-- - Source rank is preserved and is not overwritten.
-- - Calculated rank is used for analytical comparison.
-- - Tax payments are not equivalent to revenue or profit.
-- - Negative payment values, if present, are not removed.
-- ============================================================


-- ------------------------------------------------------------
-- QUERY 1: TOP 20 TAXPAYERS PER SNAPSHOT
-- ------------------------------------------------------------
-- PURPOSE:
-- Returns the 20 largest taxpayers by total payments
-- separately for each available snapshot.
--
-- METHOD:
-- ROW_NUMBER() assigns a calculated position within each
-- snapshot, ordered by total_payments in descending order.
--
-- tax_id is used as a secondary sorting field to make the
-- ordering deterministic when payment amounts are equal.
--
-- The original SRC rank is displayed separately and preserved.
--
-- BUSINESS QUESTIONS:
-- - Who are the largest taxpayers in each snapshot?
-- - Which companies consistently appear among the leaders?
-- - How does the order of leading taxpayers change?
-- ------------------------------------------------------------

SELECT
    snapshot_period,
    rank AS source_rank,
    tax_id,
    company_name,
    location,
    ROUND(total_payments, 2) AS total_payments,
    ROUND(tax_authority_payments, 2) AS tax_authority_payments,
    ROUND(customs_authority_payments, 2) AS customs_authority_payments

FROM src_taxpayer_snapshots

QUALIFY ROW_NUMBER() OVER (
    PARTITION BY snapshot_period
    ORDER BY total_payments DESC, tax_id
) <= 20

ORDER BY snapshot_period, source_rank;


-- ------------------------------------------------------------
-- QUERY 2: TOP 10 PAYMENT COMPOSITION
-- ------------------------------------------------------------
-- PURPOSE:
-- Examines how the total payments of the Top 10 taxpayers
-- are distributed between tax and customs authorities.
--
-- METRICS:
-- - total_payments
-- - tax_authority_payments
-- - customs_authority_payments
-- - tax_authority_share_pct
-- - customs_authority_share_pct
--
-- The percentage columns show the share of each payment
-- category in the company's total reported payments.
--
-- NULLIF prevents division by zero.
--
-- BUSINESS QUESTIONS:
-- - Which companies have a larger customs payment share?
-- - Are payment structures similar across companies?
-- - Does the payment composition change between snapshots?
--
-- IMPORTANT:
-- Payment composition alone does not explain a company's
-- business model or profitability.
-- ------------------------------------------------------------

SELECT
    snapshot_period,
    rank AS source_rank,
    tax_id,
    company_name,

    ROUND(total_payments, 2) AS total_payments,
    ROUND(tax_authority_payments, 2) AS tax_authority_payments,
    ROUND(customs_authority_payments, 2) AS customs_authority_payments,

    ROUND(
        100.0 * tax_authority_payments
        / NULLIF(total_payments, 0),
        2
    ) AS tax_authority_share_pct,

    ROUND(
        100.0 * customs_authority_payments
        / NULLIF(total_payments, 0),
        2
    ) AS customs_authority_share_pct

FROM src_taxpayer_snapshots

QUALIFY ROW_NUMBER() OVER (
    PARTITION BY snapshot_period
    ORDER BY total_payments DESC, tax_id
) <= 10

ORDER BY snapshot_period, source_rank;


-- ------------------------------------------------------------
-- QUERY 3: TOP 10 CONCENTRATION
-- ------------------------------------------------------------
-- PURPOSE:
-- Measures what percentage of all reported payments in each
-- snapshot is represented by the 10 largest taxpayers.
--
-- CALCULATION:
-- Top 10 share =
-- (Total payments of the Top 10 / Total payments of all
--  companies in the snapshot) * 100
--
-- CTEs:
-- 1. ranked_taxpayers: calculates payment-based ranking.
-- 2. snapshot_totals: calculates total payments per snapshot.
-- 3. top_10_totals: calculates payments of the Top 10.
--
-- BUSINESS QUESTIONS:
-- - What share of reported payments comes from the Top 10?
-- - Does the concentration level change between snapshots?
--
-- IMPORTANT:
-- This is concentration within the published Top 1000 list,
-- not concentration across the entire Armenian economy.
-- ------------------------------------------------------------

WITH ranked_taxpayers AS (
    SELECT
        snapshot_period,
        tax_id,
        total_payments,

        ROW_NUMBER() OVER (
            PARTITION BY snapshot_period
            ORDER BY total_payments DESC, tax_id
        ) AS payment_rank

    FROM src_taxpayer_snapshots
),

snapshot_totals AS (
    SELECT
        snapshot_period,
        SUM(total_payments) AS snapshot_total

    FROM src_taxpayer_snapshots
    GROUP BY snapshot_period
),

top_10_totals AS (
    SELECT
        snapshot_period,
        SUM(total_payments) AS top_10_total

    FROM ranked_taxpayers
    WHERE payment_rank <= 10
    GROUP BY snapshot_period
)

SELECT
    s.snapshot_period,

    ROUND(s.snapshot_total, 2) AS snapshot_total,
    ROUND(t.top_10_total, 2) AS top_10_total,

    ROUND(
        100.0 * t.top_10_total
        / NULLIF(s.snapshot_total, 0),
        2
    ) AS top_10_share_pct

FROM snapshot_totals s

JOIN top_10_totals t
    ON s.snapshot_period = t.snapshot_period

ORDER BY s.snapshot_period;


-- ------------------------------------------------------------
-- QUERY 4: SOURCE RANK VALIDATION SUMMARY
-- ------------------------------------------------------------
-- PURPOSE:
-- Compares the original SRC rank with a rank independently
-- calculated from total_payments.
--
-- RANKING METHOD:
-- ROW_NUMBER() ordered by:
-- 1. total_payments DESC
-- 2. tax_id ASC as a deterministic tie-breaker
--
-- METRICS:
-- - total_companies: number of records
-- - matching_ranks: records where both ranks are equal
-- - different_ranks: records where ranks differ
-- - rank_match_pct: percentage of matching records
--
-- IMPORTANT:
-- A difference does not automatically mean that the source
-- data is incorrect. The source may use a different ordering
-- rule or tie-breaking method.
--
-- PREVIOUSLY OBSERVED:
-- Q2: 996 matching ranks and 4 different ranks.
-- Q3: 1,000 matching ranks and 0 different ranks.
--
-- The detailed Q2 differences are examined in Query 5.
-- ------------------------------------------------------------

WITH calculated_ranks AS (
    SELECT
        snapshot_period,
        tax_id,
        rank AS source_rank,
        total_payments,

        ROW_NUMBER() OVER (
            PARTITION BY snapshot_period
            ORDER BY total_payments DESC, tax_id
        ) AS calculated_rank

    FROM src_taxpayer_snapshots
)

SELECT
    snapshot_period,

    COUNT(*) AS total_companies,

    SUM(
        CASE
            WHEN source_rank = calculated_rank THEN 1
            ELSE 0
        END
    ) AS matching_ranks,

    SUM(
        CASE
            WHEN source_rank <> calculated_rank THEN 1
            ELSE 0
        END
    ) AS different_ranks,

    ROUND(
        100.0 * SUM(
            CASE
                WHEN source_rank = calculated_rank THEN 1
                ELSE 0
            END
        ) / NULLIF(COUNT(*), 0),
        2
    ) AS rank_match_pct

FROM calculated_ranks

GROUP BY snapshot_period
ORDER BY snapshot_period;


-- ------------------------------------------------------------
-- QUERY 5: DETAILED SOURCE RANK DIFFERENCES
-- ------------------------------------------------------------
-- PURPOSE:
-- Lists individual records where the source rank differs
-- from the independently calculated payment rank.
--
-- WHY IT MATTERS:
-- The summary in Query 4 shows how many differences exist.
-- This query identifies the exact companies and values.
--
-- rank_difference:
-- - Positive: source rank number is larger than calculated rank.
-- - Negative: source rank number is smaller than calculated rank.
--
-- This query supports manual investigation of discrepancies.
-- It does not modify the original source rank.
-- ------------------------------------------------------------

WITH calculated_ranks AS (
    SELECT
        snapshot_period,
        tax_id,
        company_name,
        rank AS source_rank,
        total_payments,

        ROW_NUMBER() OVER (
            PARTITION BY snapshot_period
            ORDER BY total_payments DESC, tax_id
        ) AS calculated_rank

    FROM src_taxpayer_snapshots
)

SELECT
    snapshot_period,
    tax_id,
    company_name,
    source_rank,
    calculated_rank,

    ROUND(total_payments, 2) AS total_payments,

    source_rank - calculated_rank AS rank_difference

FROM calculated_ranks

WHERE source_rank <> calculated_rank

ORDER BY snapshot_period, source_rank;


-- ------------------------------------------------------------
-- QUERY 6: TOP 10 MEMBERSHIP COMPARISON — Q2 VS Q3
-- ------------------------------------------------------------
-- PURPOSE:
-- Compares the companies appearing in the Top 10 of Q2 and Q3.
--
-- The Top 10 is calculated independently for each snapshot
-- using total_payments in descending order.
--
-- OUTPUT:
-- - q2_rank / q3_rank: original SRC ranks in each snapshot.
-- - q2_total_payments / q3_total_payments: reported cumulative
--   payments in each snapshot.
-- - membership_status: whether the company stayed in the
--   Top 10, entered it, or exited it.
--
-- MEMBERSHIP STATUS:
-- - Present in both snapshots
-- - Entered Top 10 in Q3
-- - Exited Top 10 in Q3
--
-- IMPORTANT:
-- Q2 and Q3 are cumulative YTD snapshots.
-- Their payment values should not be interpreted as separate
-- quarterly payments.
--
-- A company missing from one side of this comparison was not
-- in that snapshot's Top 10. It may still exist elsewhere in
-- that snapshot's Top 1000.
-- ------------------------------------------------------------

WITH ranked_taxpayers AS (
    SELECT
        snapshot_period,
        tax_id,
        company_name,
        rank,
        total_payments,

        ROW_NUMBER() OVER (
            PARTITION BY snapshot_period
            ORDER BY total_payments DESC, tax_id
        ) AS payment_rank

    FROM src_taxpayer_snapshots
),

top_10 AS (
    SELECT *
    FROM ranked_taxpayers
    WHERE payment_rank <= 10
),

comparison AS (
    SELECT
        tax_id,

        MAX(
            CASE
                WHEN snapshot_period = '2026_Q2'
                THEN company_name
            END
        ) AS q2_company_name,

        MAX(
            CASE
                WHEN snapshot_period = '2026_Q3'
                THEN company_name
            END
        ) AS q3_company_name,

        MAX(
            CASE
                WHEN snapshot_period = '2026_Q2'
                THEN rank
            END
        ) AS q2_rank,

        MAX(
            CASE
                WHEN snapshot_period = '2026_Q3'
                THEN rank
            END
        ) AS q3_rank,

        MAX(
            CASE
                WHEN snapshot_period = '2026_Q2'
                THEN total_payments
            END
        ) AS q2_total_payments,

        MAX(
            CASE
                WHEN snapshot_period = '2026_Q3'
                THEN total_payments
            END
        ) AS q3_total_payments

    FROM top_10

    GROUP BY tax_id
)

SELECT
    tax_id,

    COALESCE(q3_company_name, q2_company_name) AS company_name,

    q2_company_name,
    q3_company_name,

    q2_rank,
    q3_rank,

    ROUND(q2_total_payments, 2) AS q2_total_payments,
    ROUND(q3_total_payments, 2) AS q3_total_payments,

    CASE
        WHEN q2_rank IS NOT NULL AND q3_rank IS NOT NULL
            THEN 'Present in both snapshots'

        WHEN q2_rank IS NULL AND q3_rank IS NOT NULL
            THEN 'Entered Top 10 in Q3'

        WHEN q2_rank IS NOT NULL AND q3_rank IS NULL
            THEN 'Exited Top 10 in Q3'
    END AS membership_status

FROM comparison

ORDER BY
    CASE
        WHEN q3_rank IS NOT NULL THEN q3_rank
        ELSE q2_rank
    END;
