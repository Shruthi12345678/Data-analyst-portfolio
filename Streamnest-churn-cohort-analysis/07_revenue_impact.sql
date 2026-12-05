-- =====================================================================
-- 07_revenue_impact.sql  |  Putting a rupee value on churn + recommendations
-- =====================================================================

-- name: monthly_mrr_movement
-- New, churned and net MRR per month, running total (SUM OVER) and MoM growth (LAG).
-- Reconciliation check: ending MRR in 2025-12 must equal current MRR from kpi_overview.
WITH events AS (
    SELECT STRFTIME('%Y-%m', signup_date) AS month, monthly_equivalent AS new_mrr, 0 AS churned_mrr
    FROM customer_base
    UNION ALL
    SELECT STRFTIME('%Y-%m', end_date), 0, monthly_equivalent
    FROM customer_base WHERE is_churned = 1
),
monthly AS (
    SELECT month, SUM(new_mrr) AS new_mrr, SUM(churned_mrr) AS churned_mrr,
           SUM(new_mrr) - SUM(churned_mrr) AS net_new_mrr
    FROM events GROUP BY month
),
running AS (
    SELECT *, SUM(net_new_mrr) OVER (ORDER BY month) AS ending_mrr FROM monthly
)
SELECT month,
       ROUND(new_mrr, 0)     AS new_mrr,
       ROUND(churned_mrr, 0) AS churned_mrr,
       ROUND(net_new_mrr, 0) AS net_new_mrr,
       ROUND(ending_mrr, 0)  AS ending_mrr,
       ROUND(100.0 * (ending_mrr - LAG(ending_mrr) OVER (ORDER BY month))
             / LAG(ending_mrr) OVER (ORDER BY month), 1) AS mrr_growth_pct
FROM running
ORDER BY month;

-- name: lifetime_value_by_channel
-- Realised revenue per customer by channel (successful payments only).
-- Payments are pre-aggregated per customer so the join cannot inflate other metrics.
WITH rev AS (
    SELECT customer_id, SUM(amount) AS revenue
    FROM payments WHERE status = 'success'
    GROUP BY customer_id
)
SELECT b.acquisition_channel,
       COUNT(*) AS customers,
       ROUND(AVG(r.revenue), 0) AS avg_revenue_per_customer_inr,
       ROUND(100.0 * SUM(b.is_churned) / COUNT(*), 1) AS churn_pct
FROM customer_base b
JOIN rev r ON r.customer_id = b.customer_id
GROUP BY b.acquisition_channel
ORDER BY avg_revenue_per_customer_inr DESC;

-- name: revenue_lost_to_involuntary_churn
-- Customers whose last payment attempt failed and who then left
WITH last_pay AS (
    SELECT customer_id, status,
           ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY payment_date DESC, payment_id DESC) AS rn
    FROM payments
)
SELECT COUNT(*) AS involuntary_churners,
       ROUND(SUM(b.monthly_equivalent), 0) AS monthly_revenue_lost_inr,
       ROUND(SUM(b.monthly_equivalent) * 12, 0) AS annualised_revenue_lost_inr,
       ROUND(100.0 * COUNT(*) / (SELECT SUM(is_churned) FROM customer_base), 1) AS pct_of_all_churn
FROM last_pay lp
JOIN customer_base b ON b.customer_id = lp.customer_id
WHERE lp.rn = 1 AND lp.status = 'failed' AND b.is_churned = 1;

-- name: scenario_reduce_early_churn
-- What if we cut first-3-month churn on Mobile Monthly by 20% (e.g. onboarding nudges)?
WITH early AS (
    SELECT COUNT(*) AS early_churners, SUM(monthly_equivalent) AS mrr_lost
    FROM customer_base
    WHERE plan_name = 'Mobile Monthly' AND is_churned = 1 AND tenure_months <= 3
)
SELECT early_churners,
       ROUND(0.20 * early_churners)                    AS customers_saved,
       ROUND(0.20 * mrr_lost, 0)                       AS mrr_recovered_inr,
       ROUND(0.20 * mrr_lost * 12, 0)                  AS annual_revenue_impact_inr
FROM early;

-- name: scenario_fix_slow_support
-- If month-1 tickets that took >48h had been resolved fast, how many first-renewal churners are saved?
WITH tix AS (
    SELECT t.customer_id, MAX(CASE WHEN t.resolution_hours > 48 THEN 1 ELSE 0 END) AS slow
    FROM tickets t JOIN customer_base b ON b.customer_id = t.customer_id
    WHERE t.created_date <= DATE(b.signup_date, '+30 days')
    GROUP BY t.customer_id
),
rates AS (
    SELECT x.slow, COUNT(*) AS n,
           1.0 * SUM(CASE WHEN b.is_churned = 1 AND b.tenure_months = 1 THEN 1 ELSE 0 END) / COUNT(*) AS churn_rate,
           AVG(b.monthly_equivalent) AS avg_mrr
    FROM tix x JOIN customer_base b ON b.customer_id = x.customer_id
    WHERE b.billing_cycle = 'monthly' AND b.cohort_month <= '2025-10-01'
    GROUP BY x.slow
)
SELECT s.n AS slow_ticket_customers,
       ROUND(100 * s.churn_rate, 1) AS slow_churn_pct,
       ROUND(100 * f.churn_rate, 1) AS fast_churn_pct,
       ROUND(s.n * (s.churn_rate - f.churn_rate)) AS customers_saved,
       ROUND(s.n * (s.churn_rate - f.churn_rate) * s.avg_mrr * 12, 0) AS annual_revenue_impact_inr
FROM rates s JOIN rates f ON s.slow = 1 AND f.slow = 0;
