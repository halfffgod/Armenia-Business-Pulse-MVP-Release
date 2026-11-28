
-- ============================================================
-- ARMENIA BUSINESS PULSE
-- 04. COMPANY ANALYSIS
-- ============================================================
--
-- PURPOSE:
-- Analyze one selected taxpayer across available SRC snapshots.
--
-- IMPORTANT:
-- Change the selected Tax ID in each query's selected_company CTE.
--
-- DATA NOTES:
-- 1. SRC snapshots contain cumulative YTD payments.
-- 2. Q3 - Q2 is a difference between cumulative snapshots,
--    not necessarily standalone Q3 payments.
-- 3. Tax payments are not equivalent to revenue or profit.
-- 4. Original SRC ranks and company names are preserved.
--
-- ============================================================


-- ============================================================
-- QUERY 1: COMPANY OVERVIEW
-- PURPOSE:
-- Show the selected company's main information in each snapshot.
-- ============================================================

WITH selected_company AS (
    SELECT '03521619'::VARCHAR AS selected_tax_id
)

SELECT
    snapshot_period,
    tax_id,
    company_name,
    location,
    rank AS source_rank,
    total_payments,
    tax_authority_payments,
    customs_authority_payments,
    profit_tax,
    income_tax,
    vat,
    excise_tax,
    other_taxes_fees,
    vat_excise_refunds
FROM src_taxpayer_snapshots
WHERE tax_id = (SELECT selected_tax_id FROM selected_company)
ORDER BY snapshot_period;


-- ============================================================
-- QUERY 2: PAYMENT CHANNEL COMPOSITION
-- PURPOSE:
-- Compare payments made through tax and customs authorities.
-- Shares are calculated against total payments.
-- ============================================================

WITH selected_company AS (
    SELECT '03521619'::VARCHAR AS selected_tax_id
),

company_data AS (
    SELECT
        snapshot_period,
        tax_authority_payments,
        customs_authority_payments,
        total_payments
    FROM src_taxpayer_snapshots
    WHERE tax_id = (SELECT selected_tax_id FROM selected_company)
),

payment_channels AS (
    SELECT
        snapshot_period,
        'Tax authority payments' AS payment_channel,
        tax_authority_payments AS amount,
        total_payments
    FROM company_data

    UNION ALL

    SELECT
        snapshot_period,
        'Customs authority payments' AS payment_channel,
        customs_authority_payments AS amount,
        total_payments
    FROM company_data
)

SELECT
    snapshot_period,
    payment_channel,
    amount,
    total_payments,
    ROUND(
        100.0 * amount / NULLIF(total_payments, 0),
        2
    ) AS share_of_total_pct
FROM payment_channels
ORDER BY snapshot_period, payment_channel;


-- ============================================================
-- QUERY 3: TAX CATEGORY COMPARISON
-- PURPOSE:
-- Compare individual tax categories between Q2 and Q3.
--
-- NOTE:
-- These categories are displayed separately. Do not assume
-- their sum must equal total_payments.
-- ============================================================

WITH selected_company AS (
    SELECT '03521619'::VARCHAR AS selected_tax_id
),

q2 AS (
    SELECT *
    FROM src_taxpayer_snapshots
    WHERE tax_id = (SELECT selected_tax_id FROM selected_company)
      AND snapshot_period = '2026_Q2'
),

q3 AS (
    SELECT *
    FROM src_taxpayer_snapshots
    WHERE tax_id = (SELECT selected_tax_id FROM selected_company)
      AND snapshot_period = '2026_Q3'
),

category_comparison AS (
    SELECT
        'Profit tax' AS tax_category,
        q2.profit_tax AS q2_amount,
        q3.profit_tax AS q3_amount
    FROM q2 FULL OUTER JOIN q3 ON q2.tax_id = q3.tax_id

    UNION ALL

    SELECT
        'Income tax',
        q2.income_tax,
        q3.income_tax
    FROM q2 FULL OUTER JOIN q3 ON q2.tax_id = q3.tax_id

    UNION ALL

    SELECT
        'VAT',
        q2.vat,
        q3.vat
    FROM q2 FULL OUTER JOIN q3 ON q2.tax_id = q3.tax_id

    UNION ALL

    SELECT
        'Excise tax',
        q2.excise_tax,
        q3.excise_tax
    FROM q2 FULL OUTER JOIN q3 ON q2.tax_id = q3.tax_id

    UNION ALL

    SELECT
        'Other taxes and fees',
        q2.other_taxes_fees,
        q3.other_taxes_fees
    FROM q2 FULL OUTER JOIN q3 ON q2.tax_id = q3.tax_id

    UNION ALL

    SELECT
        'VAT and excise refunds',
        q2.vat_excise_refunds,
        q3.vat_excise_refunds
    FROM q2 FULL OUTER JOIN q3 ON q2.tax_id = q3.tax_id
)

SELECT
    tax_category,
    q2_amount,
    q3_amount,
    q3_amount - q2_amount AS amount_change,
    ROUND(
        100.0 * (q3_amount - q2_amount) / NULLIF(q2_amount, 0),
        2
    ) AS change_pct
FROM category_comparison
ORDER BY tax_category;


-- ============================================================
-- QUERY 4: RANK MOVEMENT
-- PURPOSE:
-- Show how the company's original SRC rank changed.
--
-- Positive rank movement = moved up.
-- Negative rank movement = moved down.
-- ============================================================

WITH selected_company AS (
    SELECT '03521619'::VARCHAR AS selected_tax_id
),

q2 AS (
    SELECT
        tax_id,
        company_name,
        rank AS q2_rank,
        total_payments AS q2_total_payments
    FROM src_taxpayer_snapshots
    WHERE tax_id = (SELECT selected_tax_id FROM selected_company)
      AND snapshot_period = '2026_Q2'
),

q3 AS (
    SELECT
        tax_id,
        company_name,
        rank AS q3_rank,
        total_payments AS q3_total_payments
    FROM src_taxpayer_snapshots
    WHERE tax_id = (SELECT selected_tax_id FROM selected_company)
      AND snapshot_period = '2026_Q3'
)

SELECT
    COALESCE(q2.tax_id, q3.tax_id) AS tax_id,
    q2.company_name AS q2_company_name,
    q3.company_name AS q3_company_name,
    q2.q2_rank,
    q3.q3_rank,
    q2.q2_rank - q3.q3_rank AS rank_movement,
    q2.q2_total_payments,
    q3.q3_total_payments,
    q3.q3_total_payments - q2.q2_total_payments AS payment_change
FROM q2
FULL OUTER JOIN q3
    ON q2.tax_id = q3.tax_id;


-- ============================================================
-- QUERY 5: COMPANY NAME HISTORY
-- PURPOSE:
-- Compare the original company name across snapshots.
-- No automatic name correction is applied.
-- ============================================================

WITH selected_company AS (
    SELECT '03521619'::VARCHAR AS selected_tax_id
)

SELECT
    tax_id,
    snapshot_period,
    company_name,
    company_name_changed,
    source_file
FROM src_taxpayer_snapshots
WHERE tax_id = (SELECT selected_tax_id FROM selected_company)
ORDER BY snapshot_period;


-- ============================================================
-- QUERY 6: SOURCE AND DATA QUALITY DETAILS
-- PURPOSE:
-- Inspect source metadata and basic data-quality indicators
-- for the selected company.
-- ============================================================

WITH selected_company AS (
    SELECT '03521619'::VARCHAR AS selected_tax_id
)

SELECT
    snapshot_period,
    tax_id,
    rank AS source_rank,
    company_name,
    location,
    total_payments,
    CASE
        WHEN location IS NULL THEN 'Missing location'
        ELSE 'Location available'
    END AS location_status,
    CASE
        WHEN total_payments < 0 THEN 'Negative total payments'
        WHEN total_payments IS NULL THEN 'Missing total payments'
        ELSE 'Non-negative total payments'
    END AS payment_status,
    source_file,
    source_file_hash,
    extracted_at,
    source_excel_row
FROM src_taxpayer_snapshots
WHERE tax_id = (SELECT selected_tax_id FROM selected_company)
ORDER BY snapshot_period;


-- ============================================================
-- END OF FILE
-- ============================================================
