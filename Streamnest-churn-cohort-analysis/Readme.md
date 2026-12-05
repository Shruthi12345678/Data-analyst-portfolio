# StreamNest: Customer Churn & Cohort Retention Analysis (SQL)

> **Business question:** *Why are StreamNest subscribers leaving, which customers are about to leave next, and what is the ₹ value of fixing it?*

An end-to-end SQL analytics project on a subscription streaming business (fictional Indian OTT platform):
data cleaning → exploratory analysis → **cohort retention** → **churn-driver analysis** → **rule-based risk scoring** → **revenue impact & recommendations**.

**Tools:** SQL (CTEs, window functions, recursive CTEs, joins across 5 tables) · SQLite · Python (data generation, query runner, charts) · Power BI/Tableau (optional dashboard, see `docs/POWERBI_GUIDE.md`)

---

## Dataset (synthetic, deliberately messy)

Real subscription data is confidential, so `scripts/generate_data.py` simulates 20,000 customers month by month (Jan 2024 – Dec 2025) with realistic churn behaviour and **real-world data problems** injected. The patterns are *not* handed over: the SQL has to discover them.

| Table | Rows | Description |
|---|---|---|
| `customers` | 20,240 raw → 20,000 clean | demographics, city, channel, device |
| `subscriptions` | 20,000 | plan, start/end date, status |
| `plans` | 5 | Mobile / Standard / Premium, monthly or annual |
| `payments` | 156,466 raw → 155,688 clean | successful & failed payments |
| `usage_monthly` | 205,341 | watch hours & sessions per customer-month |
| `tickets` | 12,165 | support tickets with resolution time |

**Data-quality problems found and fixed in `02_data_cleaning.sql`:** 240 duplicate customers, 778 duplicate payments, 32 spellings of 9 cities (`Hyd`, `Bangalore`, `HYDERABAD `…), 10 gender codes, 654 missing and 106 impossible ages (0, 150, 999), 791 blank acquisition channels, missing payment amounts (imputed from plan price).

> Want to use a real dataset instead? The Kaggle *Telco Customer Churn* dataset works with the same approach: swap the loader, keep the analysis logic.

## Project structure

```
├── scripts/
│   ├── generate_data.py     # creates the raw CSVs in /data
│   ├── build_db.py          # loads CSVs -> SQLite, runs cleaning
│   ├── run_queries.py       # runs every named query -> /outputs/*.csv
│   └── make_charts.py       # charts for this README
├── sql/
│   ├── 01_schema.sql            # raw tables
│   ├── 02_data_cleaning.sql     # dedupe, standardise, impute, build customer_base
│   ├── 03_eda.sql               # data quality + KPIs + seasonality
│   ├── 04_cohort_retention.sql  # cohort tables, retention curve, LAG()
│   ├── 05_churn_drivers.sql     # plan/channel/device/payment/support/engagement
│   ├── 06_churn_risk_scoring.sql# who churns next? + backtest
│   └── 07_revenue_impact.sql    # MRR bridge, LTV, ₹ scenarios
├── data/      outputs/      docs/
```

## How to run

```bash
python scripts/generate_data.py   # 1. create data (seeded, reproducible)
python scripts/build_db.py        # 2. build streamnest.db + clean tables
python scripts/run_queries.py     # 3. run all 29 queries -> outputs/*.csv
python scripts/make_charts.py     # 4. (optional, needs matplotlib)
```
Python 3.8+ with the standard library only (SQLite ≥ 3.25 for window functions). You can also open `streamnest.db` in DBeaver / DB Browser for SQLite and run the `.sql` files by hand.
*Porting to PostgreSQL/MySQL:* replace `STRFTIME`/`DATE(x,'start of month')` with `DATE_TRUNC`/`EXTRACT` or `DATE_FORMAT`; window functions and CTEs work as-is.

---

## Key findings

**Overall:** 49.6% of all customers acquired have churned (9,911 of 20,000). Current MRR is **₹44.8 lakh** from 10,089 active customers (the monthly MRR bridge in `07` reconciles exactly to this figure).

### 1. Retention drops hardest in the first 3 months, and again at month 12
Blended retention: **91.6% at M1 → 79.8% at M3 → 70.2% at M6 → 58.4% at M11 → 52.0% at M12**. The M11→M12 cliff (−6.4 pp, vs −2.2 pp the months before) is annual plans coming up for renewal.

![cohort heatmap](docs/cohort_heatmap.png)

### 2. Mobile Monthly is the leak
| Plan | Churn % | Churned within 3 months |
|---|---|---|
| Mobile Monthly | **70.3%** | **32.2%** |
| Standard Monthly | 54.3% | 22.0% |
| Premium Monthly | 47.5% | 18.6% |
| Standard Annual | 13.0% | 0% |
| Premium Annual | 11.5% | 0% |

Mobile Monthly is 34% of the customer base but accounts for 48% of all churned customers.

### 3. Acquisition channel and device matter
Telecom Bundle (54.4%) and Instagram Ads (54.2%) churn most; Referral (44.1%) and Organic (46.1%) least. The worst combo, **Telecom Bundle × Mobile Monthly, loses 76.4%** of customers. **Smart TV** users churn at 37.2% versus **57.1% on Mobile**.

![churn by plan and channel](docs/churn_by_plan_channel.png)

### 4. The "IPL hangover"
Signups spike in Mar–May (IPL season). Those customers retain worse (**67.5% vs 72.5% at M6**) and cancel in a visible wave in **June–July**: 454 IPL-joiners churned in June 2024 vs 58 other customers.

![IPL hangover](docs/ipl_hangover.png)

### 5. Engagement and payments are the early-warning signals
- Customers in the lowest early-engagement quartile churn at **50.8%** vs **30.3%** in the top quartile (customers who stayed 3+ months only, to avoid reverse causality).
- Customers with **1 failed payment churn at 71.1%** vs 41.4% with none.
- A >50% drop in last-month watch time separates leavers from stayers: **90.3% vs 39.9%** churn.
- **~33% of all churn (3,242 customers) is involuntary**: the last payment attempt failed.

### 6. Support speed has a small effect (and I checked for bias)
A naive comparison says "customers with tickets churn *less*", which is **survivorship bias** (long-tenure customers simply have more time to file tickets). Comparing like-for-like (month-1 tickets vs churn at first renewal, monthly plans): no ticket 10.5%, fast resolution 13.0%, **slow resolution 15.7%**. The effect exists but is small and the sample is limited (286 slow cases), so it is *not* the first thing to fix.

## Recommendations

| # | Action | Evidence | Estimated impact |
|---|---|---|---|
| 1 | **Onboarding nudges for Mobile Monthly in the first 30 days** (content recommendations, "finish your first show" push) | 32% churn within 3 months; lowest-engagement quartile churns 50.8% | Cutting early Mobile Monthly churn by 20% saves ~437 customers ≈ **₹7.8 lakh annual revenue** |
| 2 | **Payment recovery**: smart retries, UPI-autopay/card-update reminders before the billing date | ~33% of churn is involuntary; failed payment → 71% churn | Up to **₹1.33 crore annualised revenue** is tied to involuntary churners (upper bound) |
| 3 | **Re-balance acquisition spend** from Telecom Bundle / Instagram toward Referral & Organic, or push bundle users onto annual plans | 54% vs 44% churn; Referral customers generate the highest revenue each | Higher LTV per ₹ of marketing |
| 4 | **Pre-empt the IPL hangover**: offer an annual-plan upgrade or cricket-off-season content in May | June–July churn spike for Mar–May joiners | Smooths the 5 pp M6 retention gap |
| 5 | **Daily at-risk list** from `06_churn_risk_scoring.sql` for the retention team | 177 high-risk and 767 medium-risk active monthly customers (₹3.8 lakh MRR combined) | Targeted save-offers instead of blanket discounts |

## Limitations (honest notes)
- Data is **synthetic**; effect sizes are cleaner than in real life. The *method* is what transfers.
- Associations are not proof of causation (e.g. failed payments are partly the *result* of already-disengaged customers).
- The risk score is a transparent rule-based model, not machine learning. A natural next step is logistic regression / gradient boosting in Python, validated with a time-based split.
- The "annualised revenue" figures assume a saved customer is retained for 12 months.

## SQL techniques demonstrated
`ROW_NUMBER` de-duplication · `RECURSIVE` CTE number series · multi-step CTE pipelines · `LAG` (MoM change) · `NTILE` (quartiles) · `RANK`/`DENSE_RANK` · running totals with `SUM() OVER` · rolling average frame (`ROWS BETWEEN 3 PRECEDING AND 1 PRECEDING`) · conditional aggregation (pivot tables via `CASE`) · `LEFT JOIN` anti-patterns & join fan-out prevention · data imputation · reconciliation checks.

