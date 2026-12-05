"""Build hyderabad.db: create raw tables, load CSVs, run the cleaning script."""
import csv, os, sqlite3
ROOT = os.path.join(os.path.dirname(__file__), "..")
DB = os.path.join(ROOT, "hyderabad.db")
if os.path.exists(DB):
    os.remove(DB)
con = sqlite3.connect(DB)
con.executescript(open(os.path.join(ROOT, "sql", "01_schema.sql"), encoding="utf-8").read())
for table, fname in {"raw_listings": "raw_listings.csv", "raw_rentals": "raw_rentals.csv"}.items():
    with open(os.path.join(ROOT, "data", fname), newline="", encoding="utf-8") as f:
        rd = csv.reader(f); header = next(rd); rows = list(rd)
    con.executemany(f"INSERT INTO {table} ({','.join(header)}) VALUES ({','.join('?' * len(header))})", rows)
    print(f"loaded {table:<14}{len(rows):>8,} rows")
con.executescript(open(os.path.join(ROOT, "sql", "02_data_cleaning.sql"), encoding="utf-8").read())
con.commit()
for t in ("listings", "v_listings", "rentals"):
    print(f"clean {t:<12}{con.execute(f'SELECT COUNT(*) FROM {t}').fetchone()[0]:>8,} rows")
con.close()
