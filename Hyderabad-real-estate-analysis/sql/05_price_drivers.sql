-- =====================================================================
-- 05_price_drivers.sql | What makes one flat cost more than another?
-- Raw price/sqft comparisons are misleading (a Jubilee Hills flat is always dearer than
-- an Uppal flat). So each listing is first converted to a PRICE INDEX:
--     index = its price/sqft  /  median price/sqft of the same locality + BHK + year
-- 1.00 = fair for that locality. Drivers are then measured against this index.
-- =====================================================================

-- name: price_index_base_check
-- Sanity check: the index should average ~1.00
WITH base AS (
    SELECT locality, bhk, listing_year, price_per_sqft,
           ROW_NUMBER() OVER (PARTITION BY locality, bhk, listing_year ORDER BY price_per_sqft) AS rn,
           COUNT(*)     OVER (PARTITION BY locality, bhk, listing_year) AS cnt
    FROM v_listings
),
med AS (
    SELECT locality, bhk, listing_year, AVG(price_per_sqft) AS med_psf
    FROM base WHERE rn IN ((cnt + 1) / 2, (cnt + 2) / 2)
    GROUP BY locality, bhk, listing_year
)
SELECT ROUND(AVG(v.price_per_sqft / m.med_psf), 3) AS avg_index, COUNT(*) AS listings
FROM v_listings v JOIN med m USING (locality, bhk, listing_year);

-- name: driver_age_band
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
)
SELECT CASE WHEN age_years <= 2 THEN '0-2 yrs (new)' WHEN age_years <= 5 THEN '3-5 yrs'
            WHEN age_years <= 10 THEN '6-10 yrs' ELSE '10+ yrs' END AS building_age,
       COUNT(*) AS listings,
       ROUND(AVG(price_index), 3) AS avg_price_index,
       ROUND(100 * (AVG(price_index) - 1), 1) AS vs_locality_median_pct
FROM idx GROUP BY building_age ORDER BY MIN(age_years);

-- name: driver_metro_distance
-- Distance measured relative to the locality's own average, so we compare like with like
WITH base AS (
    SELECT locality, bhk, listing_year, price_per_sqft,
           ROW_NUMBER() OVER (PARTITION BY locality, bhk, listing_year ORDER BY price_per_sqft) AS rn,
           COUNT(*)     OVER (PARTITION BY locality, bhk, listing_year) AS cnt
    FROM v_listings
),
med AS (SELECT locality, bhk, listing_year, AVG(price_per_sqft) AS med_psf
        FROM base WHERE rn IN ((cnt + 1) / 2, (cnt + 2) / 2) GROUP BY locality, bhk, listing_year),
idx AS (
    SELECT v.*, v.price_per_sqft / m.med_psf AS price_index,
           v.metro_km - AVG(v.metro_km) OVER (PARTITION BY v.locality) AS metro_gap_km
    FROM v_listings v JOIN med m USING (locality, bhk, listing_year)
)
SELECT CASE WHEN metro_gap_km <= -1.5 THEN 'a) Much closer to metro than locality norm (>1.5 km)'
            WHEN metro_gap_km <= -0.5 THEN 'b) Somewhat closer'
            WHEN metro_gap_km <   0.5 THEN 'c) Typical'
            WHEN metro_gap_km <   1.5 THEN 'd) Somewhat farther'
            ELSE 'e) Much farther (>1.5 km)' END AS metro_position,
       COUNT(*) AS listings,
       ROUND(AVG(price_index), 3) AS avg_price_index,
       ROUND(100 * (AVG(price_index) - 1), 1) AS vs_locality_median_pct
FROM idx GROUP BY metro_position ORDER BY metro_position;

-- name: driver_slopes_per_unit
-- Regression slopes in pure SQL:  slope = SUM((x-mean_x)*(y-mean_y)) / SUM((x-mean_x)^2)
-- Reads as: "each extra km from metro changes price index by X %" / "each year of age by X %"
WITH base AS (
    SELECT locality, bhk, listing_year, price_per_sqft,
           ROW_NUMBER() OVER (PARTITION BY locality, bhk, listing_year ORDER BY price_per_sqft) AS rn,
           COUNT(*)     OVER (PARTITION BY locality, bhk, listing_year) AS cnt
    FROM v_listings
),
med AS (SELECT locality, bhk, listing_year, AVG(price_per_sqft) AS med_psf
        FROM base WHERE rn IN ((cnt + 1) / 2, (cnt + 2) / 2) GROUP BY locality, bhk, listing_year),
idx AS (
    SELECT v.locality, v.price_per_sqft / m.med_psf AS y,
           v.metro_km - AVG(v.metro_km) OVER (PARTITION BY v.locality) AS x_metro,
           v.age_years - AVG(v.age_years) OVER (PARTITION BY v.locality) AS x_age,
           v.floor_no  - AVG(v.floor_no)  OVER (PARTITION BY v.locality) AS x_floor
    FROM v_listings v JOIN med m USING (locality, bhk, listing_year)
),
ctr AS (SELECT *, y - AVG(y) OVER (PARTITION BY locality) AS yc FROM idx)
SELECT ROUND(100 * SUM(x_metro * yc)  / SUM(x_metro * x_metro), 2) AS pct_change_per_extra_km_from_metro,
       ROUND(100 * SUM(x_age * yc)    / SUM(x_age * x_age), 2)     AS pct_change_per_extra_year_of_age,
       ROUND(100 * SUM(x_floor * yc)  / SUM(x_floor * x_floor), 2) AS pct_change_per_higher_floor
FROM ctr;

-- name: driver_categorical
-- Furnishing, builder type and RERA registration vs the locality-adjusted price index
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
)
SELECT 'Furnishing' AS driver, furnishing AS category, COUNT(*) AS listings,
       ROUND(100 * (AVG(price_index) - 1), 1) AS vs_locality_median_pct FROM idx GROUP BY furnishing
UNION ALL
SELECT 'Builder', builder_type, COUNT(*), ROUND(100 * (AVG(price_index) - 1), 1) FROM idx GROUP BY builder_type
UNION ALL
SELECT 'RERA', CASE rera WHEN 1 THEN 'RERA registered' ELSE 'Not registered' END, COUNT(*),
       ROUND(100 * (AVG(price_index) - 1), 1) FROM idx GROUP BY rera
ORDER BY driver, vs_locality_median_pct DESC;
