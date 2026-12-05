"""
Run every named query in sql/03..07 and save each result to outputs/<name>.csv
Queries are marked in the .sql files with a line:   -- name: some_query_name
"""
import csv
import glob
import os
import re
import sqlite3

ROOT = os.path.join(os.path.dirname(__file__), "..")
OUT = os.path.join(ROOT, "outputs")
os.makedirs(OUT, exist_ok=True)
con = sqlite3.connect(os.path.join(ROOT, "hyderabad.db"))

total = 0
for path in sorted(glob.glob(os.path.join(ROOT, "sql", "0[3-9]_*.sql"))):
    text = open(path, encoding="utf-8").read()
    blocks = re.split(r"^-- name:\s*(\S+)\s*$", text, flags=re.M)
    for name, body in zip(blocks[1::2], blocks[2::2]):
        cur = con.execute(body.strip().rstrip(";"))
        cols = [c[0] for c in cur.description]
        rows = cur.fetchall()
        with open(os.path.join(OUT, f"{name}.csv"), "w", newline="", encoding="utf-8") as f:
            w = csv.writer(f)
            w.writerow(cols)
            w.writerows(rows)
        total += 1
        print(f"{os.path.basename(path)[:2]} {name:<34} {len(rows):>5} rows")
print(f"\n{total} result files written to outputs/")
