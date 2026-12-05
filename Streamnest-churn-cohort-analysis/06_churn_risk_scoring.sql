-- =====================================================================
-- 06_churn_risk_scoring.sql  |  Who is likely to churn NEXT?
-- Rule-based risk score for ACTIVE monthly customers (explainable, no ML).
-- Signals (from the drivers found in 05):
--   +3  watch hours fell >50% vs. their own average of the previous 3 months
--   +2  failed payment in the last 60 days
--   +2  support ticket resolved slowly (>48h) in the last 60 days
--   +1  tenure <= 3 months (early-life risk)
--   +1  Mobile Monthly plan
-- Score >= 4 -> High, 2-3 -> Medium, else Low
-- =====================================================================

-- name: risk_score_distribution
WITH usage_trend AS (
    SELECT customer_id, usage_month, watch_hours,
           AVG(watch_hours) OVER (PARTITION BY customer_id ORDER BY usage_month
                                  ROWS BETWEEN 3 PRECEDING AND 1 PRECEDING) AS prev3_avg,
           ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY usage_month DESC) AS recency
    FROM usage_monthly
),
latest_usage AS (
    SELECT customer_id,
           CASE WHEN prev3_avg > 0 AND watch_hours < 0.5 * prev3_avg THEN 1 ELSE 0 END AS usage_drop
    FROM usage_trend WHERE recency = 1
),
recent_fail AS (
    SELECT DISTINCT customer_id, 1 AS failed_recent
    FROM payments WHERE status = 'failed' AND payment_date >= DATE('2025-12-31', '-60 days')
),
recent_slow AS (
    SELECT DISTINCT customer_id, 1 AS slow_ticket_recent
    FROM tickets WHERE resolution_hours > 48 AND created_date >= DATE('2025-12-31', '-60 days')
),
scored AS (
    SELECT b.customer_id, b.plan_name, b.acquisition_channel, b.monthly_equivalent,
           COALESCE(u.usage_drop, 0) * 3
         + COALESCE(f.failed_recent, 0) * 2
         + COALESCE(s.slow_ticket_recent, 0) * 2
         + CASE WHEN b.tenure_months <= 3 THEN 1 ELSE 0 END
         + CASE WHEN b.plan_name = 'Mobile Monthly' THEN 1 ELSE 0 END AS risk_score
    FROM customer_base b
    LEFT JOIN latest_usage u ON u.customer_id = b.customer_id
    LEFT JOIN recent_fail f  ON f.customer_id = b.customer_id
    LEFT JOIN recent_slow s  ON s.customer_id = b.customer_id
    WHERE b.is_churned = 0 AND b.billing_cycle = 'monthly'
)
SELECT CASE WHEN risk_score >= 4 THEN 'High' WHEN risk_score >= 2 THEN 'Medium' ELSE 'Low' END AS risk_band,
       COUNT(*) AS customers,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_active_monthly,
       ROUND(SUM(monthly_equivalent), 0) AS monthly_revenue_at_stake_inr
FROM scored
GROUP BY risk_band
ORDER BY CASE risk_band WHEN 'High' THEN 1 WHEN 'Medium' THEN 2 ELSE 3 END;

-- name: backtest_risk_signals
-- Sanity check: do the same signals separate churners from stayers historically?
-- (uses each customer's LAST observed usage month vs prior 3-month average)
WITH usage_trend AS (
    SELECT customer_id, usage_month, watch_hours,
           AVG(watch_hours) OVER (PARTITION BY customer_id ORDER BY usage_month
                                  ROWS BETWEEN 3 PRECEDING AND 1 PRECEDING) AS prev3_avg,
           ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY usage_month DESC) AS recency
    FROM usage_monthly
)
SELECT CASE WHEN t.prev3_avg > 0 AND t.watch_hours < 0.5 * t.prev3_avg THEN 'Usage dropped >50% in last month'
            ELSE 'Usage stable' END AS last_month_usage_signal,
       COUNT(*) AS customers,
       ROUND(100.0 * SUM(b.is_churned) / COUNT(*), 1) AS churned_pct
FROM usage_trend t
JOIN customer_base b ON b.customer_id = t.customer_id
WHERE t.recency = 1 AND t.prev3_avg IS NOT NULL AND b.billing_cycle = 'monthly'
GROUP BY last_month_usage_signal;

-- name: top_50_high_risk_customers
WITH usage_trend AS (
    SELECT customer_id, watch_hours,
           AVG(watch_hours) OVER (PARTITION BY customer_id ORDER BY usage_month
                                  ROWS BETWEEN 3 PRECEDING AND 1 PRECEDING) AS prev3_avg,
           ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY usage_month DESC) AS recency
    FROM usage_monthly
),
lu AS (
    SELECT customer_id, ROUND(watch_hours, 1) AS last_month_hours, ROUND(prev3_avg, 1) AS prev3_avg_hours,
           CASE WHEN prev3_avg > 0 AND watch_hours < 0.5 * prev3_avg THEN 1 ELSE 0 END AS usage_drop
    FROM usage_trend WHERE recency = 1
),
rf AS (SELECT DISTINCT customer_id, 1 AS f FROM payments
       WHERE status = 'failed' AND payment_date >= DATE('2025-12-31', '-60 days')),
rs AS (SELECT DISTINCT customer_id, 1 AS s FROM tickets
       WHERE resolution_hours > 48 AND created_date >= DATE('2025-12-31', '-60 days'))
SELECT b.customer_id, b.plan_name, b.city, b.acquisition_channel, b.tenure_months,
       lu.last_month_hours, lu.prev3_avg_hours,
       COALESCE(lu.usage_drop,0)*3 + COALESCE(rf.f,0)*2 + COALESCE(rs.s,0)*2
         + CASE WHEN b.tenure_months <= 3 THEN 1 ELSE 0 END
         + CASE WHEN b.plan_name = 'Mobile Monthly' THEN 1 ELSE 0 END AS risk_score
FROM customer_base b
LEFT JOIN lu ON lu.customer_id = b.customer_id
LEFT JOIN rf ON rf.customer_id = b.customer_id
LEFT JOIN rs ON rs.customer_id = b.customer_id
WHERE b.is_churned = 0 AND b.billing_cycle = 'monthly'
ORDER BY risk_score DESC, b.monthly_equivalent DESC, b.customer_id
LIMIT 50;
