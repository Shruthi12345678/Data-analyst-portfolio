-- =====================================================================
-- 03_eda.sql | Data quality audit + market overview
-- =====================================================================

-- name: dq_cleaning_funnel
SELECT 'Raw listings scraped'                         AS step, COUNT(*) AS rows_ FROM raw_listings
UNION ALL SELECT 'After removing re-posted duplicates', COUNT(*) FROM listings
UNION ALL SELECT '  - missing area (excluded)',        SUM(missing_area) FROM listings
UNION ALL SELECT '  - price typos / outliers (excluded)', SUM(is_outlier) FROM listings
UNION ALL SELECT 'Rows used for analysis',             COUNT(*) FROM v_listings;

-- name: dq_price_format_mix
-- 4 different ways of writing a price in the raw data (Crore text, Lakh text, plain, comma-separated)
SELECT CASE WHEN LOWER(price_text) LIKE '%cr%'  THEN 'Crore text (1.2 Cr)'
            WHEN LOWER(price_text) LIKE '%l%'   THEN 'Lakh text (85 L / Lakhs)'
            WHEN price_text LIKE '%,%'          THEN 'Plain rupees with commas'
            ELSE 'Plain rupees' END AS price_format,
       COUNT(*) AS listings,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct
FROM raw_listings GROUP BY price_format ORDER BY listings DESC;

-- name: dq_locality_spelling_variants
-- How many raw spellings map to each official locality (top offenders)
SELECT l.locality, COUNT(DISTINCT r.locality) AS raw_spellings
FROM raw_listings r
JOIN listings l ON l.listing_id = r.listing_id
GROUP BY l.locality
HAVING raw_spellings > 1
ORDER BY raw_spellings DESC, l.locality;

-- name: kpi_overview
WITH ranked AS (
    SELECT price_per_sqft, price_lakh,
           ROW_NUMBER() OVER (ORDER BY price_per_sqft) AS rn_psf,
           ROW_NUMBER() OVER (ORDER BY price_lakh)     AS rn_price,
           COUNT(*) OVER () AS n
    FROM v_listings WHERE listing_year = 2025
)
SELECT (SELECT COUNT(*) FROM v_listings)                                        AS clean_listings,
       (SELECT COUNT(DISTINCT locality) FROM v_listings)                        AS localities,
       ROUND((SELECT AVG(price_per_sqft) FROM ranked WHERE rn_psf IN ((n+1)/2, (n+2)/2)), 0)   AS median_psf_2025,
       ROUND((SELECT AVG(price_lakh)     FROM ranked WHERE rn_price IN ((n+1)/2, (n+2)/2)), 1) AS median_price_lakh_2025,
       ROUND(100.0 * (SELECT SUM(status = 'sold') FROM v_listings) / (SELECT COUNT(*) FROM v_listings), 1) AS pct_sold,
       (SELECT ROUND(AVG(days_to_sell), 0) FROM v_listings WHERE status = 'sold')       AS avg_days_to_sell
;

-- name: listings_by_quarter
SELECT listing_quarter, COUNT(*) AS listings,
       SUM(COUNT(*)) OVER (ORDER BY listing_quarter) AS cumulative
FROM v_listings GROUP BY listing_quarter ORDER BY listing_quarter;

-- name: bhk_mix
SELECT bhk, COUNT(*) AS listings,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_listings,
       ROUND(AVG(area_sqft), 0) AS avg_area_sqft,
       ROUND(AVG(price_lakh), 1) AS avg_price_lakh
FROM v_listings GROUP BY bhk ORDER BY bhk;
