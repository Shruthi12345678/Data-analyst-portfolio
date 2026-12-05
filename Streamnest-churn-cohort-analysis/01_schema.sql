-- =====================================================================
-- 01_schema.sql  |  Raw layer tables (data is loaded exactly as received)
-- =====================================================================
DROP TABLE IF EXISTS raw_customers;
DROP TABLE IF EXISTS raw_payments;
DROP TABLE IF EXISTS raw_tickets;
DROP TABLE IF EXISTS plans;
DROP TABLE IF EXISTS subscriptions;
DROP TABLE IF EXISTS usage_monthly;

CREATE TABLE plans (
    plan_id            INTEGER PRIMARY KEY,
    plan_name          TEXT,
    billing_cycle      TEXT,      -- monthly / annual
    price_per_cycle    REAL,
    monthly_equivalent REAL
);

CREATE TABLE raw_customers (
    customer_id         INTEGER,
    signup_date         TEXT,
    city                TEXT,
    age                 TEXT,
    gender              TEXT,
    acquisition_channel TEXT,
    device              TEXT
);

CREATE TABLE subscriptions (
    subscription_id INTEGER PRIMARY KEY,
    customer_id     INTEGER,
    plan_id         INTEGER REFERENCES plans(plan_id),
    start_date      TEXT,
    end_date        TEXT,         -- NULL while the subscription is active
    status          TEXT          -- active / churned
);

CREATE TABLE raw_payments (
    payment_id   INTEGER,
    customer_id  INTEGER,
    payment_date TEXT,
    amount       TEXT,
    status       TEXT
);

CREATE TABLE usage_monthly (
    customer_id INTEGER,
    usage_month TEXT,             -- first day of month
    watch_hours REAL,
    sessions    INTEGER
);

CREATE TABLE raw_tickets (
    ticket_id        INTEGER,
    customer_id      INTEGER,
    created_date     TEXT,
    category         TEXT,
    resolution_hours TEXT
);
