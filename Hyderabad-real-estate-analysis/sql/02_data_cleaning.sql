-- =====================================================================
-- 02_data_cleaning.sql | Raw -> analysis-ready tables
-- Problems fixed:
--   * price typed as "1.25 Cr" / "85 Lakh" / "8,500,000"      -> single unit: Rs lakhs
--   * area typed as "1200 sqft" / "133 sq yd" / blank         -> sqft (1 sq yd = 9 sqft), NULL if blank
--   * 22 spellings of localities                              -> lookup table + TRIM/LOWER
--   * BHK as "2BHK", "2 bhk", "Two BHK", "2"                  -> integer
--   * duplicate re-posted listings (new id, same property)    -> ROW_NUMBER de-dup
--   * price typos (x10 or /10)                                -> flagged with sensible psf bounds
-- =====================================================================
DROP TABLE IF EXISTS listings;
CREATE TABLE listings AS
WITH dedup AS (
    SELECT *,
           ROW_NUMBER() OVER (
               PARTITION BY locality, bhk, area, price_text, age_years, floor_no, builder_type
               ORDER BY listing_date, listing_id) AS rn
    FROM raw_listings
),
step1 AS (   -- strip noise from the price text
    SELECT *,
           REPLACE(REPLACE(REPLACE(REPLACE(LOWER(TRIM(price_text)), 'rs', ''), ',', ''), ' ', ''), '.', '.') AS p
    FROM dedup WHERE rn = 1
),
step2 AS (
    SELECT *,
           CASE
             WHEN p LIKE '%cr%' THEN CAST(REPLACE(REPLACE(p, 'crore', ''), 'cr', '') AS REAL) * 100.0
             WHEN p LIKE '%l%'  THEN CAST(REPLACE(REPLACE(REPLACE(p, 'lakhs', ''), 'lakh', ''), 'l', '') AS REAL)
             ELSE CAST(p AS REAL) / 100000.0
           END AS price_lakh,
           LOWER(TRIM(area)) AS a
    FROM step1
),
step3 AS (
    SELECT *,
           CASE
             WHEN a = '' THEN NULL
             WHEN a LIKE '%yd%' THEN CAST(REPLACE(REPLACE(a, 'sq yd', ''), ' ', '') AS REAL) * 9
             ELSE CAST(REPLACE(REPLACE(REPLACE(REPLACE(a, 'sq.ft', ''), 'sq ft', ''), 'sqft', ''), ' ', '') AS REAL)
           END AS area_sqft
    FROM step2
),
step4 AS (
    SELECT s.listing_id,
           s.listing_date,
           COALESCE(m.canonical,
                    UPPER(SUBSTR(TRIM(s.locality), 1, 1)) || LOWER(SUBSTR(TRIM(s.locality), 2))) AS locality,
           s.zone,
           CASE WHEN LOWER(s.bhk) LIKE '%1%' THEN 1
                WHEN LOWER(s.bhk) LIKE '%2%' OR LOWER(s.bhk) LIKE '%two%'   THEN 2
                WHEN LOWER(s.bhk) LIKE '%3%' OR LOWER(s.bhk) LIKE '%three%' THEN 3
                WHEN LOWER(s.bhk) LIKE '%4%' THEN 4 END AS bhk,
           ROUND(s.area_sqft, 0) AS area_sqft,
           ROUND(s.price_lakh, 2) AS price_lakh,
           s.age_years, s.floor_no,
           CASE WHEN TRIM(COALESCE(s.furnishing, '')) = '' THEN 'Unknown' ELSE s.furnishing END AS furnishing,
           s.builder_type,
           CASE WHEN s.rera_registered = 'Yes' THEN 1 ELSE 0 END AS rera,
           s.metro_km, s.it_hub_km, s.status,
           NULLIF(s.sold_date, '') AS sold_date,
           CAST(NULLIF(s.days_to_sell, '') AS INTEGER) AS days_to_sell
    FROM step3 s
    LEFT JOIN locality_map m ON m.variant = LOWER(TRIM(s.locality))
)
SELECT *,
       ROUND(price_lakh * 100000.0 / area_sqft, 0) AS price_per_sqft,
       -- quality flags (kept, not deleted, so the cleaning is auditable)
       CASE WHEN area_sqft IS NULL THEN 1 ELSE 0 END AS missing_area,
       CASE WHEN area_sqft IS NOT NULL
             AND (price_lakh * 100000.0 / area_sqft < 1500 OR price_lakh * 100000.0 / area_sqft > 40000)
            THEN 1 ELSE 0 END AS is_outlier,
       CAST(STRFTIME('%Y', listing_date) AS INTEGER) AS listing_year,
       STRFTIME('%Y', listing_date) || '-Q' || ((CAST(STRFTIME('%m', listing_date) AS INTEGER) + 2) / 3) AS listing_quarter
FROM step4;

-- Analysis view: only trustworthy rows (area known, no price typos)
DROP VIEW IF EXISTS v_listings;
CREATE VIEW v_listings AS
SELECT * FROM listings WHERE missing_area = 0 AND is_outlier = 0;

-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS rentals;
CREATE TABLE rentals AS
SELECT r.rental_id,
       r.listing_date,
       COALESCE(m.canonical, UPPER(SUBSTR(TRIM(r.locality), 1, 1)) || LOWER(SUBSTR(TRIM(r.locality), 2))) AS locality,
       CASE WHEN LOWER(r.bhk) LIKE '%1%' THEN 1
            WHEN LOWER(r.bhk) LIKE '%2%' OR LOWER(r.bhk) LIKE '%two%'   THEN 2
            WHEN LOWER(r.bhk) LIKE '%3%' OR LOWER(r.bhk) LIKE '%three%' THEN 3
            WHEN LOWER(r.bhk) LIKE '%4%' THEN 4 END AS bhk,
       r.area_sqft, r.monthly_rent, r.furnishing,
       ROUND(1.0 * r.monthly_rent / r.area_sqft, 1) AS rent_per_sqft,
       CAST(STRFTIME('%Y', r.listing_date) AS INTEGER) AS listing_year
FROM raw_rentals r
LEFT JOIN locality_map m ON m.variant = LOWER(TRIM(r.locality));

CREATE INDEX idx_l_loc ON listings(locality, bhk, listing_year);
CREATE INDEX idx_r_loc ON rentals(locality, bhk, listing_year);
