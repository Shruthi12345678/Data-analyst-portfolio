-- =====================================================================
-- 05_churn_drivers.sql  |  What is driving churn?
-- Pattern: GROUP BY a dimension -> compare to the overall rate (window fn)
-- =====================================================================

-- name: churn_by_plan
SELECT plan_name,
       COUNT(*) AS customers,
       SUM(is_churned) AS churned,
       ROUND(100.0 * SUM(is_churned) / COUNT(*), 1) AS churn_pct,
       ROUND(100.0 * SUM(is_churned) / COUNT(*) - 100.0 * SUM(SUM(is_churned)) OVER () / SUM(COUNT(*)) OVER (), 1) AS vs_overall_pp
FROM customer_base
GROUP BY plan_name
ORDER BY churn_pct DESC;

-- name: churn_by_channel
-- Which acquisition channels bring customers who stay?
SELECT acquisition_channel,
       COUNT(*) AS customers,
       ROUND(100.0 * SUM(is_churned) / COUNT(*), 1) AS churn_pct,
       ROUND(100.0 * SUM(CASE WHEN tenure_months <= 3 AND is_churned = 1 THEN 1 ELSE 0 END) / COUNT(*), 1) AS churn_within_3m_pct,
       DENSE_RANK() OVER (ORDER BY 1.0 * SUM(is_churned) / COUNT(*) DESC) AS worst_rank
FROM customer_base
GROUP BY acquisition_channel
ORDER BY churn_pct DESC;

-- name: churn_by_device
SELECT device, COUNT(*) AS customers,
       ROUND(100.0 * SUM(is_churned) / COUNT(*), 1) AS churn_pct
FROM customer_base GROUP BY device ORDER BY churn_pct DESC;

-- name: churn_by_city
SELECT city, COUNT(*) AS customers,
       ROUND(100.0 * SUM(is_churned) / COUNT(*), 1) AS churn_pct
FROM customer_base GROUP BY city ORDER BY churn_pct DESC;

-- name: churn_by_age_band
SELECT age_band, COUNT(*) AS customers,
       ROUND(100.0 * SUM(is_churned) / COUNT(*), 1) AS churn_pct
FROM customer_base GROUP BY age_band ORDER BY age_band;

-- name: churn_by_failed_payment
-- Does a failed payment predict churn? (involuntary churn)
WITH failed AS (
    SELECT customer_id, COUNT(*) AS failed_payments
    FROM payments WHERE status = 'failed'
    GROUP BY customer_id
)
SELECT CASE WHEN f.failed_payments IS NULL THEN '0 failed'
            WHEN f.failed_payments = 1 THEN '1 failed'
            ELSE '2+ failed' END AS failed_payment_bucket,
       COUNT(*) AS customers,
       ROUND(100.0 * SUM(b.is_churned) / COUNT(*), 1) AS churn_pct
FROM customer_base b
LEFT JOIN failed f ON f.customer_id = b.customer_id
GROUP BY failed_payment_bucket
ORDER BY churn_pct;

-- name: month1_churn_by_support_experience
-- Support experience in the FIRST month vs. churn at the first renewal (monthly plans only).
-- Comparing like-for-like (same tenure window) avoids survivorship bias:
-- long-tenure customers simply have more time to raise tickets.
WITH first_month_tix AS (
    SELECT t.customer_id,
           MAX(CASE WHEN t.resolution_hours > 48 THEN 1 ELSE 0 END) AS slow
    FROM tickets t
    JOIN customer_base b ON b.customer_id = t.customer_id
    WHERE t.created_date <= DATE(b.signup_date, '+30 days')
    GROUP BY t.customer_id
)
SELECT CASE WHEN f.customer_id IS NULL THEN 'No ticket in month 1'
            WHEN f.slow = 1 THEN 'Slow resolution (>48h)'
            ELSE 'Fast resolution (<=48h)' END AS first_month_support,
       COUNT(*) AS customers,
       ROUND(100.0 * SUM(CASE WHEN b.is_churned = 1 AND b.tenure_months = 1 THEN 1 ELSE 0 END) / COUNT(*), 1)
           AS churned_at_first_renewal_pct
FROM customer_base b
LEFT JOIN first_month_tix f ON f.customer_id = b.customer_id
WHERE b.billing_cycle = 'monthly' AND b.cohort_month <= '2025-10-01'
GROUP BY first_month_support
ORDER BY churned_at_first_renewal_pct;

-- name: churn_by_early_engagement_quartile
-- Engagement in the first 2 months of life, split into quartiles with NTILE().
-- Only customers who stayed 3+ months are included, so low early usage is not
-- simply a side-effect of leaving (no reverse causality).
WITH early AS (
    SELECT u.customer_id, AVG(u.watch_hours) AS avg_early_hours
    FROM usage_monthly u
    JOIN customer_base b ON b.customer_id = u.customer_id
    WHERE b.tenure_months >= 3
      AND u.usage_month <= DATE(b.signup_date, 'start of month', '+1 month')
    GROUP BY u.customer_id
),
q AS (
    SELECT customer_id, avg_early_hours,
           NTILE(4) OVER (ORDER BY avg_early_hours) AS quartile
    FROM early
)
SELECT q.quartile,
       CASE q.quartile WHEN 1 THEN 'Q1 - lowest engagement' WHEN 4 THEN 'Q4 - highest engagement' ELSE 'Q' || q.quartile END AS label,
       COUNT(*) AS customers,
       ROUND(MIN(q.avg_early_hours), 1) AS min_hours,
       ROUND(MAX(q.avg_early_hours), 1) AS max_hours,
       ROUND(100.0 * SUM(b.is_churned) / COUNT(*), 1) AS eventual_churn_pct
FROM q JOIN customer_base b ON b.customer_id = q.customer_id
GROUP BY q.quartile
ORDER BY q.quartile;

-- name: churn_by_calendar_month_ipl_effect
-- Calendar month in which customers churned, split by IPL-season joiners vs others
SELECT STRFTIME('%Y-%m', end_date) AS churn_month,
       SUM(CASE WHEN CAST(STRFTIME('%m', signup_date) AS INTEGER) IN (3,4,5) THEN 1 ELSE 0 END) AS ipl_joiners_churned,
       SUM(CASE WHEN CAST(STRFTIME('%m', signup_date) AS INTEGER) NOT IN (3,4,5) THEN 1 ELSE 0 END) AS other_churned
FROM customer_base
WHERE is_churned = 1
GROUP BY churn_month
ORDER BY churn_month;

-- name: channel_x_plan_heatmap
-- Two-dimension view: which channel + plan combinations are most dangerous?
SELECT acquisition_channel, plan_name,
       COUNT(*) AS customers,
       ROUND(100.0 * SUM(is_churned) / COUNT(*), 1) AS churn_pct
FROM customer_base
GROUP BY acquisition_channel, plan_name
HAVING COUNT(*) >= 100
ORDER BY churn_pct DESC
LIMIT 10;
