-- =====================================================================
-- 03_eda.sql  |  Data quality checks + exploratory analysis
-- =====================================================================

-- name: dq_raw_vs_clean_rowcounts
-- How many bad rows did cleaning remove?
SELECT 'customers' AS tbl,
       (SELECT COUNT(*) FROM raw_customers) AS raw_rows,
       (SELECT COUNT(*) FROM customers)     AS clean_rows,
       (SELECT COUNT(*) FROM raw_customers) - (SELECT COUNT(*) FROM customers) AS duplicates_removed
UNION ALL
SELECT 'payments',
       (SELECT COUNT(*) FROM raw_payments),
       (SELECT COUNT(*) FROM payments),
       (SELECT COUNT(*) FROM raw_payments) - (SELECT COUNT(*) FROM payments);

-- name: dq_raw_city_variants
-- Same city spelled many ways in the raw table
SELECT city AS raw_city_value, COUNT(*) AS rows_
FROM raw_customers
GROUP BY city
ORDER BY LOWER(TRIM(city)), rows_ DESC;

-- name: dq_null_and_invalid_checks
SELECT
    SUM(CASE WHEN age = '' THEN 1 ELSE 0 END)                                   AS missing_age,
    SUM(CASE WHEN age <> '' AND CAST(age AS INTEGER) NOT BETWEEN 16 AND 90 THEN 1 ELSE 0 END) AS invalid_age,
    SUM(CASE WHEN TRIM(acquisition_channel) = '' THEN 1 ELSE 0 END)             AS blank_channel,
    COUNT(DISTINCT gender)                                                      AS gender_spellings
FROM raw_customers;

-- name: kpi_overview
SELECT
    COUNT(*)                                            AS total_customers,
    SUM(is_churned)                                     AS churned_customers,
    COUNT(*) - SUM(is_churned)                          AS active_customers,
    ROUND(100.0 * SUM(is_churned) / COUNT(*), 1)        AS churn_pct,
    ROUND(AVG(CASE WHEN is_churned = 1 THEN tenure_months END), 1) AS avg_tenure_of_churned_months,
    ROUND(SUM(CASE WHEN is_churned = 0 THEN monthly_equivalent END), 0) AS current_mrr_inr
FROM customer_base;

-- name: signups_by_month
-- Spot seasonality (IPL months) with a running total
SELECT cohort_month,
       COUNT(*)                                                   AS signups,
       SUM(COUNT(*)) OVER (ORDER BY cohort_month)                 AS cumulative_signups
FROM customer_base
GROUP BY cohort_month
ORDER BY cohort_month;

-- name: plan_mix
SELECT plan_name, billing_cycle,
       COUNT(*)                                              AS customers,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)    AS pct_of_base,
       SUM(is_churned)                                       AS churned
FROM customer_base
GROUP BY plan_name, billing_cycle
ORDER BY customers DESC;
