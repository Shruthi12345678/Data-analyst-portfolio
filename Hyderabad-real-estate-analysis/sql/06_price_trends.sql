-- =====================================================================
-- 06_price_trends.sql | How fast are prices rising, and where?
-- To avoid mix effects (more big flats in one quarter), trends use 2 BHK only.
-- =====================================================================

-- name: city_quarterly_trend_2bhk
-- Median 2 BHK price/sqft per quarter; QoQ and YoY via LAG()
WITH r AS (
    SELECT listing_quarter, price_per_sqft,
           ROW_NUMBER() OVER (PARTITION BY listing_quarter ORDER BY price_per_sqft) AS rn,
           COUNT(*)     OVER (PARTITION BY listing_quarter) AS cnt
    FROM v_listings WHERE bhk = 2
),
q AS (
    SELECT listing_quarter, MAX(cnt) AS listings, AVG(price_per_sqft) AS median_psf
    FROM r WHERE rn IN ((cnt + 1) / 2, (cnt + 2) / 2) GROUP BY listing_quarter
)
SELECT listing_quarter, listings, ROUND(median_psf, 0) AS median_psf,
       ROUND(100.0 * (median_psf / LAG(median_psf, 1) OVER (ORDER BY listing_quarter) - 1), 1) AS qoq_pct,
       ROUND(100.0 * (median_psf / LAG(median_psf, 4) OVER (ORDER BY listing_quarter) - 1), 1) AS yoy_pct,
       ROUND(AVG(median_psf) OVER (ORDER BY listing_quarter ROWS BETWEEN 3 PRECEDING AND CURRENT ROW), 0) AS trailing_4q_avg
FROM q ORDER BY listing_quarter;

-- name: locality_appreciation_2023_to_2025
-- Median 2 BHK price/sqft in 2023 vs 2025 -> 2-year CAGR, ranked
WITH r AS (
    SELECT locality, listing_year, price_per_sqft,
           ROW_NUMBER() OVER (PARTITION BY locality, listing_year ORDER BY price_per_sqft) AS rn,
           COUNT(*)     OVER (PARTITION BY locality, listing_year) AS cnt
    FROM v_listings WHERE bhk = 2 AND listing_year IN (2023, 2025)
),
m AS (SELECT locality, listing_year, AVG(price_per_sqft) AS med_psf
      FROM r WHERE rn IN ((cnt + 1) / 2, (cnt + 2) / 2) GROUP BY locality, listing_year),
w AS (
    SELECT locality,
           MAX(CASE WHEN listing_year = 2023 THEN med_psf END) AS psf_2023,
           MAX(CASE WHEN listing_year = 2025 THEN med_psf END) AS psf_2025
    FROM m GROUP BY locality
)
SELECT RANK() OVER (ORDER BY POWER(psf_2025 / psf_2023, 0.5) DESC) AS growth_rank,
       locality, ROUND(psf_2023, 0) AS median_psf_2023, ROUND(psf_2025, 0) AS median_psf_2025,
       ROUND(100.0 * (psf_2025 / psf_2023 - 1), 1)                AS total_growth_pct,
       ROUND(100.0 * (POWER(psf_2025 / psf_2023, 0.5) - 1), 1)    AS cagr_pct
FROM w ORDER BY growth_rank;

-- name: monthly_trend_hot_vs_rest
-- Do the "hot" localities (Kokapet, Financial District, Tellapur) really pull away? 3-month moving average.
WITH m AS (
    SELECT STRFTIME('%Y-%m', listing_date) AS month,
           CASE WHEN locality IN ('Kokapet', 'Financial District', 'Tellapur') THEN 'Hot: Kokapet/FD/Tellapur'
                ELSE 'Rest of Hyderabad' END AS segment,
           AVG(price_per_sqft) AS avg_psf
    FROM v_listings WHERE bhk = 2
    GROUP BY month, segment
)
SELECT month, segment, ROUND(avg_psf, 0) AS avg_psf,
       ROUND(AVG(avg_psf) OVER (PARTITION BY segment ORDER BY month ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 0) AS moving_avg_3m,
       ROUND(100.0 * (avg_psf / FIRST_VALUE(avg_psf) OVER (PARTITION BY segment ORDER BY month) - 1), 1) AS growth_since_jan23_pct
FROM m ORDER BY segment, month;

-- name: affordability_shift_2bhk
-- Median 2 BHK ticket size (Rs lakh) by year: the buyer's view
WITH r AS (
    SELECT listing_year, price_lakh,
           ROW_NUMBER() OVER (PARTITION BY listing_year ORDER BY price_lakh) AS rn,
           COUNT(*)     OVER (PARTITION BY listing_year) AS cnt
    FROM v_listings WHERE bhk = 2
)
SELECT listing_year, ROUND(AVG(price_lakh), 1) AS median_2bhk_price_lakh,
       ROUND(100.0 * (AVG(price_lakh) / LAG(AVG(price_lakh)) OVER (ORDER BY listing_year) - 1), 1) AS yoy_pct
FROM r WHERE rn IN ((cnt + 1) / 2, (cnt + 2) / 2)
GROUP BY listing_year ORDER BY listing_year;
