"""
Build README charts (docs/*.png) and a self-contained dashboard (docs/dashboard.html)
from the CSV files in /outputs.   Needs: matplotlib   ->   pip install matplotlib

Open docs/dashboard.html in any browser, or publish the repo with GitHub Pages
(Settings -> Pages -> deploy from /docs) to get a live link for your resume.
"""
import base64
import csv
import html
import io
import os

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

ROOT = os.path.join(os.path.dirname(__file__), "..")
OUT, DOCS = os.path.join(ROOT, "outputs"), os.path.join(ROOT, "docs")
os.makedirs(DOCS, exist_ok=True)

NAVY, TEAL, ORANGE, RED, GREY = "#1f3a5f", "#1a9e8f", "#e8833a", "#c0392b", "#9aa5b1"
plt.rcParams.update({"font.size": 10, "axes.spines.top": False, "axes.spines.right": False})


def read(name):
    with open(os.path.join(OUT, name + ".csv"), encoding="utf-8") as f:
        return list(csv.DictReader(f))


charts = {}


def save(fig, name):
    fig.tight_layout()
    fig.savefig(os.path.join(DOCS, name + ".png"), dpi=140)
    buf = io.BytesIO()
    fig.savefig(buf, format="png", dpi=110)
    charts[name] = base64.b64encode(buf.getvalue()).decode()
    plt.close(fig)


# 1 ── price per sqft by locality ------------------------------------------------
d = read("locality_price_ranking_2025")[::-1]
col = {"Premium": NAVY, "Upper-mid": TEAL, "Mid": ORANGE, "Affordable": GREY}
fig, ax = plt.subplots(figsize=(8, 7))
ax.barh([r["locality"] for r in d], [float(r["median_psf"]) for r in d], color=[col[r["tier"]] for r in d])
for i, r in enumerate(d):
    ax.text(float(r["median_psf"]) + 150, i, f"{float(r['median_psf']):,.0f}", va="center", fontsize=8)
ax.set_title("Median price per sq ft by locality, 2025 (Rs)", loc="left", fontweight="bold")
ax.legend(handles=[plt.Rectangle((0, 0), 1, 1, color=c) for c in col.values()], labels=col.keys(), loc="lower right", frameon=False)
save(fig, "price_by_locality")

# 2 ── investment scatter: yield vs appreciation ---------------------------------
d = read("investment_scorecard")
fig, ax = plt.subplots(figsize=(8, 5.5))
x = [float(r["gross_yield_pct"]) for r in d]
y = [float(r["appreciation_cagr_pct"]) for r in d]
ax.scatter(x, y, s=[float(r["median_psf_2025"]) / 60 for r in d], color=TEAL, alpha=.65, edgecolor="white")
for r, xi, yi in zip(d, x, y):
    ax.annotate(r["locality"], (xi, yi), fontsize=7.5, xytext=(4, 4), textcoords="offset points")
ax.set_xlabel("Gross rental yield % (2 BHK, 2025)")
ax.set_ylabel("Price appreciation, CAGR % (2023-2025)")
ax.set_title("Yield vs appreciation: high-growth areas pay the lowest rent yield\n(bubble size = price per sq ft)", loc="left", fontweight="bold")
save(fig, "yield_vs_appreciation")

# 3 ── quarterly trend ---------------------------------------------------------
d = read("city_quarterly_trend_2bhk")
q = [r["listing_quarter"] for r in d]
fig, ax = plt.subplots(figsize=(8, 4.2))
ax.plot(q, [float(r["median_psf"]) for r in d], marker="o", color=NAVY, label="Median 2 BHK price/sqft")
ax.plot(q, [float(r["trailing_4q_avg"]) for r in d], ls="--", color=ORANGE, label="Trailing 4-quarter average")
ax.set_title("Hyderabad 2 BHK price per sq ft by quarter (Rs)", loc="left", fontweight="bold")
ax.legend(frameon=False); plt.xticks(rotation=45)
save(fig, "quarterly_trend")

# 4 ── price drivers ------------------------------------------------------------
age = read("driver_age_band"); metro = read("driver_metro_distance"); cat = read("driver_categorical")
items = [("Age " + r["building_age"], float(r["vs_locality_median_pct"])) for r in age]
items += [("Metro: " + r["metro_position"][3:].split(" (")[0], float(r["vs_locality_median_pct"])) for r in metro]
items += [(f"{r['driver']}: {r['category']}", float(r["vs_locality_median_pct"])) for r in cat if r["category"] != "Unknown"]
items.sort(key=lambda t: t[1])
fig, ax = plt.subplots(figsize=(8, 8))
ax.barh([i[0] for i in items], [i[1] for i in items], color=[TEAL if i[1] >= 0 else RED for i in items])
ax.axvline(0, color="black", lw=.8)
ax.set_title("What moves price? % vs the locality median (same BHK, same year)", loc="left", fontweight="bold")
save(fig, "price_drivers")

# 5 ── sell speed ---------------------------------------------------------------
d = read("sell_speed_vs_pricing")
fig, ax = plt.subplots(figsize=(8, 3.8))
labels = ["Under-priced\n(>10% below)", "Slightly below", "Slightly above", "Over-priced\n(>10% above)"]
vals = [float(r["sold_within_90_days_pct"]) for r in d]
ax.bar(labels, vals, color=[TEAL, TEAL, ORANGE, RED])
for i, v in enumerate(vals):
    ax.text(i, v + .3, f"{v:.1f}%", ha="center", fontsize=9)
ax.set_ylim(85, 101); ax.set_title("% of listings sold within 90 days, by pricing vs locality median", loc="left", fontweight="bold")
save(fig, "sell_speed")

# 6 ── appreciation bars --------------------------------------------------------
d = read("locality_appreciation_2023_to_2025")[:10][::-1]
fig, ax = plt.subplots(figsize=(8, 4.5))
ax.barh([r["locality"] for r in d], [float(r["cagr_pct"]) for r in d], color=TEAL)
for i, r in enumerate(d):
    ax.text(float(r["cagr_pct"]) + .2, i, f"{float(r['cagr_pct']):.1f}%", va="center", fontsize=8)
ax.set_title("Top 10 localities by price growth, CAGR 2023-2025", loc="left", fontweight="bold")
save(fig, "top_growth")

# ── dashboard.html ------------------------------------------------------------
k = read("kpi_overview")[0]
yield_top = read("investment_scorecard")[0]
deals = read("deal_finder_active_listings")[:8]


def img(n):
    return f'<img src="data:image/png;base64,{charts[n]}" alt="{n}">'


deal_rows = "".join(
    f"<tr><td>{html.escape(r['locality'])}</td><td>{r['bhk']} BHK</td><td>{float(r['area_sqft']):,.0f}</td>"
    f"<td>{float(r['price_lakh']):.1f}</td><td>{float(r['discount_pct']):.1f}%</td><td>{r['age_years']} yrs</td><td>{r['metro_km']} km</td></tr>"
    for r in deals)

page = f"""<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Hyderabad Real Estate Dashboard</title>
<style>
:root{{--bg:#f4f6f9;--card:#fff;--text:#1d2733;--muted:#64707d;--accent:#1f3a5f}}
@media (prefers-color-scheme: dark){{:root{{--bg:#12171d;--card:#1b232c;--text:#e8edf2;--muted:#9aa7b4;--accent:#7fb2e5}}}}
*{{box-sizing:border-box}}body{{margin:0;font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif;background:var(--bg);color:var(--text)}}
header{{padding:28px 24px 8px;max-width:1150px;margin:auto}}h1{{margin:0;font-size:1.6rem}}p.sub{{color:var(--muted);margin:6px 0 0}}
main{{max-width:1150px;margin:auto;padding:12px 24px 40px}}
.kpis{{display:grid;grid-template-columns:repeat(auto-fit,minmax(190px,1fr));gap:14px;margin:16px 0}}
.kpi,.card{{background:var(--card);border-radius:12px;padding:16px 18px;box-shadow:0 1px 3px rgba(0,0,0,.08)}}
.kpi b{{display:block;font-size:1.6rem;color:var(--accent)}}.kpi span{{color:var(--muted);font-size:.85rem}}
.grid{{display:grid;grid-template-columns:repeat(auto-fit,minmax(420px,1fr));gap:16px}}
.card h2{{font-size:1rem;margin:0 0 6px}}.card img{{width:100%;height:auto;border-radius:6px;background:#fff}}
.card p{{color:var(--muted);font-size:.88rem;margin:8px 0 0}}
table{{width:100%;border-collapse:collapse;font-size:.88rem}}th,td{{padding:7px 8px;text-align:left;border-bottom:1px solid rgba(128,128,128,.25)}}
.wrap{{overflow-x:auto}}footer{{color:var(--muted);font-size:.8rem;margin-top:22px}}
@media(max-width:520px){{.grid{{grid-template-columns:1fr}}}}
</style></head><body>
<header><h1>Hyderabad Real Estate Dashboard</h1>
<p class="sub">22 localities | 11,700 cleaned listings | 6,000 rentals | Jan 2023 - Dec 2025 (synthetic, illustrative data)</p></header>
<main>
<div class="kpis">
<div class="kpi"><b>Rs {float(k['median_psf_2025']):,.0f}</b><span>Median price per sq ft, 2025</span></div>
<div class="kpi"><b>Rs {float(k['median_price_lakh_2025']):.0f} L</b><span>Median listing price, 2025</span></div>
<div class="kpi"><b>{html.escape(yield_top['locality'])}</b><span>Highest total return: {yield_top['total_return_pct']}% (yield + growth)</span></div>
<div class="kpi"><b>{float(k['avg_days_to_sell']):.0f} days</b><span>Average time to sell</span></div>
</div>
<div class="grid">
<div class="card"><h2>Price per sq ft by locality</h2>{img('price_by_locality')}<p>Jubilee and Banjara Hills are about 3.6x the price per sq ft of Shamshabad.</p></div>
<div class="card"><h2>What moves price?</h2>{img('price_drivers')}<p>Measured within the same locality, BHK and year, so location is held constant.</p></div>
<div class="card"><h2>City trend, 2 BHK</h2>{img('quarterly_trend')}</div>
<div class="card"><h2>Fastest-growing localities</h2>{img('top_growth')}</div>
<div class="card"><h2>Yield vs appreciation</h2>{img('yield_vs_appreciation')}<p>Kokapet and Financial District give the most growth but the thinnest rental yield.</p></div>
<div class="card"><h2>Pricing vs speed of sale</h2>{img('sell_speed')}</div>
</div>
<div class="card" style="margin-top:16px"><h2>Deal finder: active listings priced 12%+ below locality median (buildings up to 10 years old)</h2>
<div class="wrap"><table><tr><th>Locality</th><th>Type</th><th>Area sq ft</th><th>Price (Rs L)</th><th>Discount</th><th>Age</th><th>Metro</th></tr>{deal_rows}</table></div></div>
<footer>Synthetic data generated for portfolio purposes. Not real market quotes. Built with SQL (SQLite) + Python.</footer>
</main></body></html>"""
with open(os.path.join(DOCS, "dashboard.html"), "w", encoding="utf-8") as f:
    f.write(page)
print("charts + docs/dashboard.html written")
