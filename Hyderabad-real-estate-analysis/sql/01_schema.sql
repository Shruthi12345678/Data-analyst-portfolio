-- =====================================================================
-- 01_schema.sql | Raw layer (loaded exactly as received) + reference table
-- =====================================================================
DROP TABLE IF EXISTS raw_listings;
DROP TABLE IF EXISTS raw_rentals;
DROP TABLE IF EXISTS locality_map;

CREATE TABLE raw_listings (
    listing_id      INTEGER,
    listing_date    TEXT,
    locality        TEXT,
    zone            TEXT,
    bhk             TEXT,
    area            TEXT,      -- "1200 sqft", "133 sq yd", "1200", ""
    price_text      TEXT,      -- "1.25 Cr", "85 Lakh", "8500000", "8,500,000"
    age_years       INTEGER,
    floor_no        INTEGER,
    furnishing      TEXT,
    builder_type    TEXT,
    rera_registered TEXT,
    metro_km        REAL,
    it_hub_km       REAL,
    status          TEXT,
    sold_date       TEXT,
    days_to_sell    TEXT
);

CREATE TABLE raw_rentals (
    rental_id    INTEGER,
    listing_date TEXT,
    locality     TEXT,
    bhk          TEXT,
    area_sqft    INTEGER,
    monthly_rent INTEGER,
    furnishing   TEXT
);

-- Lookup of known misspellings (lower-cased, trimmed) -> official locality name
CREATE TABLE locality_map (variant TEXT PRIMARY KEY, canonical TEXT);
INSERT INTO locality_map VALUES
 ('hitech city','HITEC City'),('hi-tech city','HITEC City'),('hitec city','HITEC City'),
 ('kphb','Kukatpally'),
 ('financial dist.','Financial District'),('financial district','Financial District'),('fd','Financial District'),
 ('banjara hills','Banjara Hills'),('banjarahills','Banjara Hills'),
 ('jubilee hills','Jubilee Hills'),('jublee hills','Jubilee Hills'),
 ('l b nagar','LB Nagar'),('lb nagar','LB Nagar'),
 ('secbad','Secunderabad'),('bachupalli','Bachupally');
