-- =====================================================================
-- 07_investment_insights.sql | Rental yield, total return, deal finder, sell-speed
-- =====================================================================

-- name: rental_yield_by_locality_2025
-- Gross yield = (median monthly rent per sqft * 12) / median purchase price per sqft, 2 BHK, 2025
WITH sale AS (
    SELECT locality, price_per_sqft AS v,
           ROW_NUMBER() OVER (PARTITION BY locality ORDER BY price_per_sqft) AS rn,
           COUNT(*) OVER (PARTITION BY locality) AS cnt
    FROM v_listings WHERE bhk = 2 AND listing_year = 2025
),
sale_med AS (SELECT locality, AVG(v) AS median_sale_psf FROM sale WHERE rn IN ((cnt + 1) / 2, (cnt + 2) / 2) GROUP BY locality),
rent AS (
    SELECT locality, rent_per_sqft AS v,
           ROW_NUMBER() OVER (PARTITION BY locality ORDER BY rent_per_sqft) AS rn,
           COUNT(*) OVER (PARTITION BY locality) AS cnt
    FROM rentals WHERE bhk = 2 AND listing_year = 2025
),
rent_med AS (SELECT locality, AVG(v) AS median_rent_psf FROM rent WHERE rn IN ((cnt + 1) / 2, (cnt + 2) / 2) GROUP BY locality)
SELECT RANK() OVER (ORDER BY 12.0 * r.median_rent_psf / s.median_sale_psf DESC) AS yield_rank,
       s.locality,
       ROUND(s.median_sale_psf, 0)  AS median_sale_psf,
       ROUND(r.median_rent_psf, 1)  AS median_rent_psf_per_month,
       ROUND(100.0 * 12 * r.median_rent_psf / s.median_sale_psf, 2) AS gross_yield_pct
FROM sale_med s JOIN rent_med r USING (locality)
ORDER BY yield_rank;

-- name: investment_scorecard
-- Total annual return proxy = rental yield + price appreciation (CAGR). Combines 3 CTEs from 2 tables.
WITH sale AS (
    SELECT locality, listing_year, price_per_sqft AS v,
           ROW_NUMBER() OVER (PARTITION BY locality, listing_year ORDER BY price_per_sqft) AS rn,
           COUNT(*) OVER (PARTITION BY locality, listing_year) AS cnt
    FROM v_listings WHERE bhk = 2 AND listing_year IN (2023, 2025)
),
sm AS (SELECT locality, listing_year, AVG(v) AS med FROM sale WHERE rn IN ((cnt + 1) / 2, (cnt + 2) / 2) GROUP BY locality, listing_year),
growth AS (
    SELECT locality,
           MAX(CASE WHEN listing_year = 2023 THEN med END) AS p23,
           MAX(CASE WHEN listing_year = 2025 THEN med END) AS p25
    FROM sm GROUP BY locality
),
rent AS (
    SELECT locality, rent_per_sqft AS v,
           ROW_NUMBER() OVER (PARTITION BY locality ORDER BY rent_per_sqft) AS rn,
           COUNT(*) OVER (PARTITION BY locality) AS cnt
    FROM rentals WHERE bhk = 2 AND listing_year = 2025
),
rm AS (SELECT locality, AVG(v) AS rent_psf FROM rent WHERE rn IN ((cnt + 1) / 2, (cnt + 2) / 2) GROUP BY locality)
SELECT RANK() OVER (ORDER BY 100.0 * (POWER(g.p25 / g.p23, 0.5) - 1) + 100.0 * 12 * r.rent_psf / g.p25 DESC) AS return_rank,
       g.locality,
       ROUND(100.0 * 12 * r.rent_psf / g.p25, 2)               AS gross_yield_pct,
       ROUND(100.0 * (POWER(g.p25 / g.p23, 0.5) - 1), 2)       AS appreciation_cagr_pct,
       ROUND(100.0 * (POWER(g.p25 / g.p23, 0.5) - 1) + 100.0 * 12 * r.rent_psf / g.p25, 2) AS total_return_pct,
       ROUND(g.p25, 0) AS median_psf_2025
FROM growth g JOIN rm r USING (locality)
ORDER BY return_rank;

-- name: sell_speed_vs_pricing
-- Overpriced listings sell slower. Only listings posted by 30-Sep-2025 are used so every listing
-- had at least 90 days to sell (avoids censoring bias).
WITH base AS (
    SELECT locality, bhk, listing_year, price_per_sqft,
           ROW_NUMBER() OVER (PARTITION BY locality, bhk, listing_year ORDER BY price_per_sqft) AS rn,
           COUNT(*)     OVER (PARTITION BY locality, bhk, listing_year) AS cnt
    FROM v_listings
),
med AS (SELECT locality, bhk, listing_year, AVG(price_per_sqft) AS med_psf
        FROM base WHERE rn IN ((cnt + 1) / 2, (cnt + 2) / 2) GROUP BY locality, bhk, listing_year),
idx AS (
    SELECT v.*, v.price_per_sqft / m.med_psf AS price_index
    FROM v_listings v JOIN med m USING (locality, bhk, listing_year)
    WHERE v.listing_date <= '2025-09-30'
)
SELECT CASE WHEN price_index < 0.90 THEN 'a) Under-priced (>10% below locality)'
            WHEN price_index < 1.00 THEN 'b) Slightly below median'
            WHEN price_index < 1.10 THEN 'c) Slightly above median'
            ELSE 'd) Over-priced (>10% above)' END AS pricing_position,
       COUNT(*) AS listings,
       ROUND(100.0 * SUM(CASE WHEN days_to_sell IS NOT NULL AND days_to_sell <= 90 THEN 1 ELSE 0 END) / COUNT(*), 1) AS sold_within_90_days_pct,
       ROUND(AVG(CASE WHEN days_to_sell <= 90 THEN days_to_sell END), 0) AS avg_days_if_sold_fast
FROM idx GROUP BY pricing_position ORDER BY pricing_position;

-- name: deal_finder_active_listings
-- Active listings (posted Oct-Dec 2025) priced >= 12% below their locality+BHK 2025 median,
-- ranked by discount. Restricted to buildings <= 10 years old so the "discount" is not just an
-- old building. Metro distance is shown so a buyer can sanity-check the discount.
WITH base AS (
    SELECT locality, bhk, price_per_sqft,
           ROW_NUMBER() OVER (PARTITION BY locality, bhk ORDER BY price_per_sqft) AS rn,
           COUNT(*)     OVER (PARTITION BY locality, bhk) AS cnt
    FROM v_listings WHERE listing_year = 2025
),
med AS (SELECT locality, bhk, AVG(price_per_sqft) AS med_psf, MAX(cnt) AS comps
        FROM base WHERE rn IN ((cnt + 1) / 2, (cnt + 2) / 2) GROUP BY locality, bhk)
SELECT v.listing_id, v.locality, v.bhk, v.area_sqft, v.price_lakh,
       v.price_per_sqft, ROUND(m.med_psf, 0) AS locality_median_psf,
       ROUND(100.0 * (1 - v.price_per_sqft / m.med_psf), 1) AS discount_pct,
       v.age_years, v.metro_km, v.builder_type, v.rera, m.comps
FROM v_listings v
JOIN med m ON m.locality = v.locality AND m.bhk = v.bhk
WHERE v.status = 'active' AND v.listing_date >= '2025-10-01'
  AND m.comps >= 30 AND v.age_years <= 10
  AND v.price_per_sqft <= 0.88 * m.med_psf
ORDER BY discount_pct DESC
LIMIT 25;

-- name: budget_finder_2bhk_under_80_lakh
-- "I have Rs 80 lakh: where can I buy a 2 BHK?"  (2025 listings)
WITH r AS (
    SELECT locality, price_lakh, area_sqft, metro_km,
           ROW_NUMBER() OVER (PARTITION BY locality ORDER BY price_lakh) AS rn,
           COUNT(*) OVER (PARTITION BY locality) AS cnt
    FROM v_listings WHERE bhk = 2 AND listing_year = 2025
),
tot AS (
    SELECT locality,
           MAX(cnt) AS all_2bhk,
           SUM(CASE WHEN price_lakh <= 80 THEN 1 ELSE 0 END) AS within_budget,
           AVG(CASE WHEN price_lakh <= 80 THEN metro_km END) AS avg_metro_km
    FROM r GROUP BY locality
)
SELECT locality, all_2bhk, within_budget,
       ROUND(100.0 * within_budget / all_2bhk, 0) AS pct_in_budget,
       ROUND(avg_metro_km, 1) AS avg_metro_km_of_options
FROM tot WHERE within_budget > 0
ORDER BY pct_in_budget DESC, within_budget DESC;
