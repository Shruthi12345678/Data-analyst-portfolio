-- =====================================================================
-- 04_cohort_retention.sql  |  Monthly cohort retention analysis
-- A customer is "retained at month k" if they are still subscribed k months
-- after signup. Only cohorts old enough to be observed at month k are counted.
-- =====================================================================

-- name: cohort_retention_long
WITH RECURSIVE months(k) AS (
    SELECT 0 UNION ALL SELECT k + 1 FROM months WHERE k < 12
),
cohorts AS (
    SELECT cohort_month,
           COUNT(*) AS cohort_size,
           (2025 - CAST(STRFTIME('%Y', cohort_month) AS INTEGER)) * 12
           + (12 - CAST(STRFTIME('%m', cohort_month) AS INTEGER)) AS cohort_age
    FROM customer_base
    GROUP BY cohort_month
)
SELECT c.cohort_month,
       c.cohort_size,
       m.k AS month_number,
       SUM(CASE WHEN b.is_churned = 0 OR b.tenure_months > m.k THEN 1 ELSE 0 END) AS retained,
       ROUND(100.0 * SUM(CASE WHEN b.is_churned = 0 OR b.tenure_months > m.k THEN 1 ELSE 0 END)
             / c.cohort_size, 1) AS retention_pct
FROM cohorts c
CROSS JOIN months m
JOIN customer_base b ON b.cohort_month = c.cohort_month
WHERE m.k <= c.cohort_age
GROUP BY c.cohort_month, c.cohort_size, m.k
ORDER BY c.cohort_month, m.k;

-- name: cohort_retention_pivot
-- Classic cohort table: one row per cohort, columns = M0, M1, M3, M6, M9, M12
WITH cohorts AS (
    SELECT cohort_month, COUNT(*) AS cohort_size,
           (2025 - CAST(STRFTIME('%Y', cohort_month) AS INTEGER)) * 12
           + (12 - CAST(STRFTIME('%m', cohort_month) AS INTEGER)) AS cohort_age
    FROM customer_base GROUP BY cohort_month
)
SELECT c.cohort_month, c.cohort_size,
  ROUND(100.0 * SUM(CASE WHEN b.is_churned = 0 OR b.tenure_months > 1  THEN 1 ELSE 0 END) / c.cohort_size, 1) AS m1_pct,
  CASE WHEN c.cohort_age >= 3  THEN ROUND(100.0 * SUM(CASE WHEN b.is_churned = 0 OR b.tenure_months > 3  THEN 1 ELSE 0 END) / c.cohort_size, 1) END AS m3_pct,
  CASE WHEN c.cohort_age >= 6  THEN ROUND(100.0 * SUM(CASE WHEN b.is_churned = 0 OR b.tenure_months > 6  THEN 1 ELSE 0 END) / c.cohort_size, 1) END AS m6_pct,
  CASE WHEN c.cohort_age >= 9  THEN ROUND(100.0 * SUM(CASE WHEN b.is_churned = 0 OR b.tenure_months > 9  THEN 1 ELSE 0 END) / c.cohort_size, 1) END AS m9_pct,
  CASE WHEN c.cohort_age >= 12 THEN ROUND(100.0 * SUM(CASE WHEN b.is_churned = 0 OR b.tenure_months > 12 THEN 1 ELSE 0 END) / c.cohort_size, 1) END AS m12_pct
FROM cohorts c
JOIN customer_base b ON b.cohort_month = c.cohort_month
GROUP BY c.cohort_month, c.cohort_size, c.cohort_age
ORDER BY c.cohort_month;

-- name: blended_retention_curve
-- Weighted average curve across all cohorts + month-over-month drop using LAG()
WITH RECURSIVE months(k) AS (
    SELECT 0 UNION ALL SELECT k + 1 FROM months WHERE k < 12
),
cohorts AS (
    SELECT cohort_month,
           (2025 - CAST(STRFTIME('%Y', cohort_month) AS INTEGER)) * 12
           + (12 - CAST(STRFTIME('%m', cohort_month) AS INTEGER)) AS cohort_age
    FROM customer_base GROUP BY cohort_month
),
curve AS (
    SELECT m.k AS month_number,
           COUNT(*) AS eligible_customers,
           SUM(CASE WHEN b.is_churned = 0 OR b.tenure_months > m.k THEN 1 ELSE 0 END) AS retained
    FROM months m
    JOIN cohorts c        ON m.k <= c.cohort_age
    JOIN customer_base b  ON b.cohort_month = c.cohort_month
    GROUP BY m.k
)
SELECT month_number,
       eligible_customers,
       ROUND(100.0 * retained / eligible_customers, 1) AS retention_pct,
       ROUND(100.0 * retained / eligible_customers
             - LAG(100.0 * retained / eligible_customers) OVER (ORDER BY month_number), 1) AS change_vs_prev_month_pp
FROM curve
ORDER BY month_number;

-- name: early_life_churn_by_plan
-- Share of customers lost within their first 3 months, by plan
SELECT plan_name,
       COUNT(*) AS customers,
       ROUND(100.0 * SUM(CASE WHEN is_churned = 1 AND tenure_months <= 3 THEN 1 ELSE 0 END) / COUNT(*), 1) AS churned_within_3m_pct,
       RANK() OVER (ORDER BY 1.0 * SUM(CASE WHEN is_churned = 1 AND tenure_months <= 3 THEN 1 ELSE 0 END) / COUNT(*) DESC) AS risk_rank
FROM customer_base
WHERE cohort_month <= '2025-08-01'      -- only customers with a full 3-month window
GROUP BY plan_name
ORDER BY risk_rank;

-- name: ipl_vs_other_cohorts_m6
-- Do customers who join in IPL season (Mar-May) retain worse?
SELECT CASE WHEN CAST(STRFTIME('%m', cohort_month) AS INTEGER) IN (3, 4, 5)
            THEN 'IPL season joiners (Mar-May)' ELSE 'Other months' END AS segment,
       COUNT(*) AS customers,
       ROUND(100.0 * SUM(CASE WHEN is_churned = 0 OR tenure_months > 6 THEN 1 ELSE 0 END) / COUNT(*), 1) AS retained_at_m6_pct
FROM customer_base
WHERE cohort_month <= '2025-06-01'
GROUP BY segment;
