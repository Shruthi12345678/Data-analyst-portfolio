-- =====================================================================
-- 02_data_cleaning.sql  |  Raw -> clean layer
-- Issues found (see 03_eda.sql data-quality section) and how they are fixed:
--   * duplicate customer rows            -> ROW_NUMBER() de-dup
--   * city spelling / case / spaces      -> TRIM + LOWER + CASE mapping
--   * gender coded 6 different ways      -> CASE standardisation
--   * invalid / missing ages             -> NULL out ages outside 16-90
--   * blank acquisition channel          -> 'Unknown'
--   * duplicate payment rows             -> ROW_NUMBER() de-dup
--   * missing payment amount             -> imputed from plan price
--   * inconsistent status / category text-> LOWER / TRIM / standardise
-- =====================================================================

-- ---------- customers ------------------------------------------------
DROP TABLE IF EXISTS customers;
CREATE TABLE customers AS
WITH dedup AS (
    SELECT *,
           ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY rowid) AS rn
    FROM raw_customers
),
std AS (
    SELECT
        customer_id,
        signup_date,
        CASE LOWER(TRIM(city))
            WHEN 'hyd'       THEN 'Hyderabad'
            WHEN 'blr'       THEN 'Bengaluru'
            WHEN 'bangalore' THEN 'Bengaluru'
            WHEN 'new delhi' THEN 'Delhi'
            ELSE UPPER(SUBSTR(TRIM(city), 1, 1)) || LOWER(SUBSTR(TRIM(city), 2))
        END AS city,
        CASE WHEN CAST(NULLIF(age, '') AS INTEGER) BETWEEN 16 AND 90
             THEN CAST(age AS INTEGER) END AS age,
        CASE WHEN UPPER(TRIM(gender)) IN ('M', 'MALE')   THEN 'Male'
             WHEN UPPER(TRIM(gender)) IN ('F', 'FEMALE') THEN 'Female'
             WHEN UPPER(TRIM(gender)) = 'OTHER'          THEN 'Other'
             ELSE 'Unknown' END AS gender,
        COALESCE(NULLIF(TRIM(acquisition_channel), ''), 'Unknown') AS acquisition_channel,
        device
    FROM dedup
    WHERE rn = 1
)
SELECT *,
       CASE WHEN age IS NULL THEN 'Unknown'
            WHEN age < 25 THEN '18-24'
            WHEN age < 35 THEN '25-34'
            WHEN age < 45 THEN '35-44'
            ELSE '45+' END AS age_band
FROM std;

-- ---------- payments -------------------------------------------------
DROP TABLE IF EXISTS payments;
CREATE TABLE payments AS
WITH dedup AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY payment_id ORDER BY rowid) AS rn
    FROM raw_payments
)
SELECT
    d.payment_id,
    d.customer_id,
    d.payment_date,
    -- impute missing amounts with the price of the customer's plan
    COALESCE(CAST(NULLIF(d.amount, '') AS REAL), p.price_per_cycle) AS amount,
    LOWER(TRIM(d.status)) AS status
FROM dedup d
JOIN subscriptions s ON s.customer_id = d.customer_id
JOIN plans p         ON p.plan_id = s.plan_id
WHERE d.rn = 1;

-- ---------- support tickets ------------------------------------------
DROP TABLE IF EXISTS tickets;
CREATE TABLE tickets AS
SELECT
    ticket_id,
    customer_id,
    created_date,
    TRIM(CASE WHEN LOWER(TRIM(category)) LIKE 'buffering%' THEN 'Buffering / Streaming Quality'
              WHEN LOWER(TRIM(category)) = 'billing'       THEN 'Billing'
              WHEN LOWER(TRIM(category)) = 'login issue'   THEN 'Login Issue'
              WHEN LOWER(TRIM(category)) = 'content request' THEN 'Content Request'
              ELSE 'Other' END) AS category,
    CAST(NULLIF(resolution_hours, '') AS REAL) AS resolution_hours   -- NULL = still open
FROM raw_tickets;

-- ---------- analysis base table (one row per customer) ----------------
-- snapshot date = last date in the dataset
DROP TABLE IF EXISTS customer_base;
CREATE TABLE customer_base AS
SELECT
    c.customer_id,
    c.signup_date,
    DATE(c.signup_date, 'start of month')            AS cohort_month,
    c.city, c.age_band, c.gender, c.acquisition_channel, c.device,
    p.plan_name, p.billing_cycle, p.monthly_equivalent,
    s.end_date,
    CASE WHEN s.status = 'churned' THEN 1 ELSE 0 END AS is_churned,
    -- tenure in whole months: churn date (or snapshot for active customers)
    (CAST(STRFTIME('%Y', COALESCE(NULLIF(s.end_date,''), '2025-12-31')) AS INTEGER)
       - CAST(STRFTIME('%Y', c.signup_date) AS INTEGER)) * 12
    + CAST(STRFTIME('%m', COALESCE(NULLIF(s.end_date,''), '2025-12-31')) AS INTEGER)
       - CAST(STRFTIME('%m', c.signup_date) AS INTEGER)  AS tenure_months
FROM customers c
JOIN subscriptions s ON s.customer_id = c.customer_id
JOIN plans p         ON p.plan_id = s.plan_id;

CREATE INDEX idx_cb_cohort ON customer_base(cohort_month);
CREATE INDEX idx_pay_cust  ON payments(customer_id);
CREATE INDEX idx_use_cust  ON usage_monthly(customer_id);
CREATE INDEX idx_tix_cust  ON tickets(customer_id);
