-- =====================================================================
-- 04_locality_pricing.sql | Where is Hyderabad expensive? (2025 snapshot)
-- SQLite has no MEDIAN(): it is built with ROW_NUMBER() + COUNT() OVER.
-- Median is used instead of average because prices are right-skewed.
-- =====================================================================

-- name: locality_price_ranking_2025
WITH ranked AS (
    SELECT locality, price_per_sqft,
           ROW_NUMBER() OVER (PARTITION BY locality ORDER BY price_per_sqft) AS rn,
           COUNT(*)     OVER (PARTITION BY locality) AS cnt
    FROM v_listings WHERE listing_year = 2025
),
med AS (
    SELECT locality, MAX(cnt) AS listings,
           AVG(price_per_sqft) AS median_psf
    FROM ranked WHERE rn IN ((cnt + 1) / 2, (cnt + 2) / 2)
    GROUP BY locality
),
city AS (
    SELECT AVG(median_psf) AS city_avg_of_medians FROM med
)
SELECT RANK() OVER (ORDER BY median_psf DESC)                  AS price_rank,
       m.locality,
       m.listings,
       ROUND(m.median_psf, 0)                                   AS median_psf,
       ROUND(100.0 * (m.median_psf / c.city_avg_of_medians - 1), 0) AS premium_vs_city_pct,
       CASE NTILE(4) OVER (ORDER BY m.median_psf DESC)
            WHEN 1 THEN 'Premium' WHEN 2 THEN 'Upper-mid' WHEN 3 THEN 'Mid' ELSE 'Affordable' END AS tier
FROM med m CROSS JOIN city c
ORDER BY price_rank;

-- name: zone_summary_2025
SELECT zone, COUNT(*) AS listings,
       ROUND(AVG(price_per_sqft), 0) AS avg_psf,
       ROUND(AVG(price_lakh), 1)     AS avg_price_lakh,
       ROUND(AVG(metro_km), 1)       AS avg_metro_km
FROM v_listings WHERE listing_year = 2025
GROUP BY zone ORDER BY avg_psf DESC;

-- name: median_2bhk_price_by_locality_2025
-- For buyers: what does a typical 2 BHK cost in each locality?
WITH r AS (
    SELECT locality, price_lakh, area_sqft,
           ROW_NUMBER() OVER (PARTITION BY locality ORDER BY price_lakh) AS rn,
           COUNT(*)     OVER (PARTITION BY locality) AS cnt
    FROM v_listings WHERE listing_year = 2025 AND bhk = 2
)
SELECT locality, MAX(cnt) AS listings,
       ROUND(AVG(price_lakh), 1) AS median_2bhk_price_lakh,
       ROUND(AVG(area_sqft), 0)  AS typical_area_sqft
FROM r WHERE rn IN ((cnt + 1) / 2, (cnt + 2) / 2)
GROUP BY locality ORDER BY median_2bhk_price_lakh;

-- name: locality_price_consistency
-- Coefficient of variation = stdev / mean. High value = unpredictable pricing within a locality.
-- (stdev computed by hand: sqrt(E[x^2] - E[x]^2))
SELECT locality, COUNT(*) AS listings,
       ROUND(AVG(price_per_sqft), 0) AS mean_psf,
       ROUND(SQRT(AVG(price_per_sqft * price_per_sqft) - AVG(price_per_sqft) * AVG(price_per_sqft)), 0) AS stdev_psf,
       ROUND(100.0 * SQRT(AVG(price_per_sqft * price_per_sqft) - AVG(price_per_sqft) * AVG(price_per_sqft))
             / AVG(price_per_sqft), 1) AS coeff_of_variation_pct
FROM v_listings
WHERE listing_year = 2025 AND bhk = 2
GROUP BY locality
ORDER BY coeff_of_variation_pct DESC
LIMIT 10;
