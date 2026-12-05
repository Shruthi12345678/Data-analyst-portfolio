"""
Generate synthetic (illustrative, NOT real market quotes) Hyderabad property listings.

Run: python scripts/generate_data.py   -> raw, messy CSVs in /data

Hidden "ground truth" the SQL analysis has to rediscover:
  * locality price levels and yearly appreciation (Kokapet / Financial District / Tellapur grow fastest)
  * price/sqft falls with distance from metro (within a locality)
  * price/sqft falls with building age, rises with furnishing, RERA and tier-1 builders
  * overpriced listings take longer to sell
  * rental yields differ by locality (IT corridor higher, Jubilee/Banjara Hills lower)
Real-world mess: mixed price units (Cr / L / plain rupees), mixed area units (sqft / sq yd),
locality & BHK spellings, duplicate re-posted listings, price typos, missing areas.
"""
import csv
import math
import os
import random
from datetime import date, timedelta

random.seed(7)
OUT = os.path.join(os.path.dirname(__file__), "..", "data")
os.makedirs(OUT, exist_ok=True)
START, END = date(2023, 1, 1), date(2025, 12, 31)
N_LISTINGS, N_RENTALS = 12000, 6000

# locality, zone, base psf (Jan-2023, Rs), yearly growth, mean metro km, mean IT-hub km, gross rental yield, weight
L = [
    ("Gachibowli", "West IT Corridor", 9200, .10, 3.0, 2.0, .036, 9),
    ("Kondapur", "West IT Corridor", 7900, .10, 2.5, 3.0, .037, 9),
    ("Madhapur", "West IT Corridor", 10500, .09, 1.2, 1.5, .034, 8),
    ("HITEC City", "West IT Corridor", 10000, .09, 0.6, 1.0, .035, 6),
    ("Kokapet", "West IT Corridor", 8200, .20, 8.0, 5.0, .032, 6),
    ("Financial District", "West IT Corridor", 7800, .17, 6.0, 2.5, .034, 6),
    ("Narsingi", "West IT Corridor", 6500, .12, 7.0, 7.0, .034, 5),
    ("Manikonda", "West IT Corridor", 6400, .10, 5.0, 5.0, .036, 5),
    ("Tellapur", "West Outskirts", 5200, .15, 10.0, 10.0, .033, 4),
    ("Kukatpally", "North West", 6200, .08, 1.0, 8.0, .037, 8),
    ("Miyapur", "North West", 5600, .08, 0.8, 10.0, .038, 6),
    ("Bachupally", "North West", 5000, .09, 4.0, 12.0, .038, 5),
    ("Nizampet", "North West", 5200, .09, 3.0, 11.0, .038, 5),
    ("Attapur", "South West", 5500, .07, 2.5, 12.0, .035, 3),
    ("Banjara Hills", "Central Premium", 13500, .06, 1.5, 6.0, .026, 4),
    ("Jubilee Hills", "Central Premium", 14500, .06, 1.0, 5.0, .025, 4),
    ("Secunderabad", "Central", 7600, .06, 0.8, 15.0, .030, 4),
    ("Uppal", "East", 5000, .07, 0.7, 20.0, .034, 5),
    ("LB Nagar", "East", 4600, .07, 0.6, 22.0, .035, 4),
    ("Dilsukhnagar", "East", 4800, .07, 0.9, 20.0, .035, 3),
    ("Shamshabad", "South Outskirts", 3500, .13, 15.0, 25.0, .033, 3),
    ("Ameenpur", "West Outskirts", 4000, .12, 9.0, 14.0, .036, 3),
]
BHK = {1: ((550, 750), 1.08), 2: ((900, 1300), 1.00), 3: ((1350, 1900), .97), 4: ((2200, 3500), 1.03)}
BHK_W = [(1, 12), (2, 45), (3, 35), (4, 8)]
FURN = {"Unfurnished": 1.0, "Semi-Furnished": 1.03, "Fully Furnished": 1.07}
BUILDER = {"Tier-1 Builder": 1.10, "Local Builder": 1.0, "Resale / Individual": 0.95}


def wch(items):
    r = random.random() * sum(w for _, w in items)
    a = 0
    for v, w in items:
        a += w
        if r <= a:
            return v
    return items[-1][0]


def rdate():
    return START + timedelta(days=random.randint(0, (END - START).days))


loc_w = [(l, l[7]) for l in L]


def make_listing(i):
    l = wch(loc_w)
    name, zone, base, g, mm, im, yld, _ = l
    bhk = wch(BHK_W)
    (a0, a1), bf = BHK[bhk]
    area = random.randint(a0, a1)
    d = rdate()
    yrs = (d - START).days / 365.25
    metro = max(0.1, random.gauss(mm, mm * .35))
    it = max(0.2, random.gauss(im, im * .3))
    age = min(30, max(0, int(random.expovariate(1 / 6))))
    furn = wch([("Unfurnished", 45), ("Semi-Furnished", 38), ("Fully Furnished", 17)])
    bld = wch([("Tier-1 Builder", 25), ("Local Builder", 35), ("Resale / Individual", 40)])
    if age > 8 and bld == "Tier-1 Builder":
        bld = "Resale / Individual"
    rera = random.random() < (0.75 if age <= 5 else 0.2)
    floor = random.randint(0, 25)
    noise = random.gauss(0, .08)           # pricing noise = over/under-pricing vs fair value
    psf = (base * (1 + g) ** yrs * bf * math.exp(-0.04 * (metro - mm)) * (1 - 0.012 * age)
           * FURN[furn] * BUILDER[bld] * (1.03 if rera else 1.0) * (1 + 0.004 * min(floor, 20)) * math.exp(noise))
    price = psf * area
    dom = max(4, int(35 * math.exp(5 * noise) * random.uniform(.6, 1.6)))
    sold_date = d + timedelta(days=dom)
    status, sold = ("sold", sold_date.isoformat()) if sold_date <= END else ("active", "")
    return dict(id=i, name=name, zone=zone, bhk=bhk, area=area, price=price, d=d, metro=round(metro, 2),
                it=round(it, 2), age=age, furn=furn, bld=bld, rera=rera, floor=floor, status=status,
                sold=sold, dom=dom if sold else "")


CITY_VAR = {
    "Gachibowli": ["gachibowli", "Gachibowli ", "GACHIBOWLI"],
    "HITEC City": ["Hitech City", "Hi-Tech City", "hitec city"],
    "Kukatpally": ["KPHB", "kukatpally", "Kukatpally "],
    "Financial District": ["Financial Dist.", "financial district", "FD"],
    "Banjara Hills": ["banjara hills", "Banjarahills"],
    "Jubilee Hills": ["jubilee hills", "Jublee Hills"],
    "Madhapur": ["madhapur", "MADHAPUR "], "Kondapur": ["kondapur", "Kondapur "],
    "LB Nagar": ["L B Nagar", "lb nagar"], "Secunderabad": ["secunderabad", "Secbad"],
    "Miyapur": ["miyapur"], "Bachupally": ["bachupally", "Bachupalli"],
}
BHK_TXT = {1: ["1 BHK", "1BHK", "1bhk", "1"], 2: ["2 BHK", "2BHK", "2bhk", "2", "Two BHK"],
           3: ["3 BHK", "3BHK", "3bhk", "3", "Three BHK"], 4: ["4 BHK", "4BHK", "4bhk", "4"]}


def price_text(p):
    lakh = p / 1e5
    r = random.random()
    if r < .30 and lakh >= 100:
        return random.choice([f"{lakh/100:.2f} Cr", f"Rs {lakh/100:.2f} Crore", f"{lakh/100:.2f}Cr"])
    if r < .60:
        return random.choice([f"{lakh:.1f} L", f"{lakh:.0f} Lakh", f"{lakh:.1f} Lakhs"])
    if r < .75:
        return f"{int(round(p, -3))}"
    return f"{int(round(p, -3)):,}"


def area_text(a):
    r = random.random()
    if r < .02:
        return ""
    if r < .06:
        return f"{a/9:.0f} sq yd"
    return random.choice([f"{a} sqft", f"{a} sq.ft", f"{a}", f"{a} sq ft"])


rows, dup_rows = [], []
for i in range(1, N_LISTINGS + 1):
    x = make_listing(i)
    price = x["price"]
    if random.random() < .005:
        price *= random.choice([10, .1])      # typo outliers
    name = x["name"]
    if name in CITY_VAR and random.random() < .22:
        name = random.choice(CITY_VAR[name])
    furn = x["furn"] if random.random() > .05 else ""
    r = [x["id"], x["d"].isoformat(), name, x["zone"], random.choice(BHK_TXT[x["bhk"]]), area_text(x["area"]),
         price_text(price), x["age"], x["floor"], furn, x["bld"], "Yes" if x["rera"] else "No", x["metro"], x["it"],
         x["status"], x["sold"], x["dom"]]
    rows.append(r)
    if random.random() < .03:  # re-posted duplicate with a new id a few days later
        dup = r[:]
        dup[0] = N_LISTINGS + len(dup_rows) + 1
        dup[1] = (x["d"] + timedelta(days=random.randint(1, 15))).isoformat()
        dup_rows.append(dup)
rows += dup_rows
random.shuffle(rows)

rentals = []
for i in range(1, N_RENTALS + 1):
    l = wch(loc_w)
    name, zone, base, g, mm, im, yld, _ = l
    bhk = wch(BHK_W)
    (a0, a1), bf = BHK[bhk]
    area = random.randint(a0, a1)
    d = rdate()
    yrs = (d - START).days / 365.25
    psf_rent = base * yld / 12 * (1.06 ** yrs) * bf * math.exp(random.gauss(0, .10))
    furn = wch([("Unfurnished", 45), ("Semi-Furnished", 38), ("Fully Furnished", 17)])
    psf_rent *= {"Unfurnished": 1.0, "Semi-Furnished": 1.08, "Fully Furnished": 1.18}[furn]
    nm = name if not (name in CITY_VAR and random.random() < .2) else random.choice(CITY_VAR[name])
    rentals.append([i, d.isoformat(), nm, random.choice(BHK_TXT[bhk]), area, int(round(psf_rent * area, -2)), furn])


def write(fn, header, data):
    with open(os.path.join(OUT, fn), "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(header)
        w.writerows(data)
    print(f"{fn:<24}{len(data):>8,} rows")


write("raw_listings.csv", ["listing_id", "listing_date", "locality", "zone", "bhk", "area", "price_text", "age_years",
                           "floor_no", "furnishing", "builder_type", "rera_registered", "metro_km", "it_hub_km",
                           "status", "sold_date", "days_to_sell"], rows)
write("raw_rentals.csv", ["rental_id", "listing_date", "locality", "bhk", "area_sqft", "monthly_rent", "furnishing"],
      rentals)
