"""Fabrique les données de la carte hors ligne. Usage : python3 tool/build_geo.py DOSSIER_DE_TRAVAIL

Sources : geo.api.gouv.fr (communes, Licence Ouverte), GeoNames (CC BY 4.0),
Natural Earth (domaine public).
"""
import concurrent.futures as cf, gzip, io, json, pathlib, sys, urllib.request, zipfile

work = pathlib.Path(sys.argv[1]); out = pathlib.Path(__file__).parent.parent / "assets/geo"
NE = "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/"
urls = {
    "communes.json": "https://geo.api.gouv.fr/communes?fields=nom,codeDepartement,centre,population",
    "anciennes.json": "https://geo.api.gouv.fr/communes_associees_deleguees?fields=nom,codeDepartement,centre",
    "deps.json": "https://geo.api.gouv.fr/departements?fields=nom,code",
    "cities.zip": "https://download.geonames.org/export/dump/cities5000.zip",
    "land.json": NE + "ne_10m_admin_0_countries.geojson",
    "adm1.json": NE + "ne_10m_admin_1_states_provinces.geojson",
    "rivers.json": NE + "ne_10m_rivers_lake_centerlines.geojson",
}

def get(item):
    name, url = item; p = work / name
    if not p.exists():
        req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
        with urllib.request.urlopen(req, timeout=100) as r: p.write_bytes(r.read())
    return name, p.stat().st_size

with cf.ThreadPoolExecutor(7) as ex:
    for r in ex.map(get, urls.items()): print(*r)

load = lambda n: json.loads((work / n).read_text("utf-8"))
rows = {}
for f in ("communes.json", "anciennes.json"):
    for c in load(f):
        if not c.get("centre"): continue
        lon, lat = c["centre"]["coordinates"]
        rows.setdefault((c["nom"], c.get("codeDepartement") or ""), (lat, lon, c.get("population") or 0, "FR"))
z = zipfile.ZipFile(work / "cities.zip")
for line in z.read(z.namelist()[0]).decode("utf-8").splitlines():
    c = line.split("\t")
    if c[8] == "FR": continue
    key = (c[1], c[8]); v = (float(c[4]), float(c[5]), int(c[14]), c[8])
    if key not in rows or rows[key][2] < v[2]: rows[key] = v
    # Le nom français d'une ville étrangère figure parmi ses variantes.
    if v[2] > 40000:
        for alt in c[3].split(","):
            if alt and alt != c[1] and len(alt) > 3 and alt.isascii() is False and all(ord(x) < 0x250 for x in alt):
                rows.setdefault((alt, c[8]), v)
# Noms français sans accent, que la base ne distingue pas des autres variantes.
FR = {"Brussels": "Bruxelles", "Antwerp": "Anvers", "Antwerpen": "Anvers", "Ghent": "Gand", "Gent": "Gand", "Brugge": "Bruges", "Kortrijk": "Courtrai", "Leuven": "Louvain",
      "Ieper": "Ypres", "Mechelen": "Malines", "Oostende": "Ostende", "London": "Londres", "Dover": "Douvres", "Basel": "Bâle", "Bern": "Berne", "Fribourg": "Fribourg", "The Hague": "La Haye",
      "Hamburg": "Hambourg", "Köln": "Cologne", "Frankfurt am Main": "Francfort", "Aachen": "Aix-la-Chapelle", "Trier": "Trèves", "Mainz": "Mayence", "Saarbrücken": "Sarrebruck",
      "Turin": "Turin", "Torino": "Turin", "Milano": "Milan", "Genoa": "Gênes", "Venice": "Venise", "Barcelona": "Barcelone", "Lisbon": "Lisbonne", "Porto": "Porto", "Warsaw": "Varsovie",
      "Vienna": "Vienne", "Moscow": "Moscou", "Copenhagen": "Copenhague", "Athens": "Athènes", "Bucharest": "Bucarest", "Algiers": "Alger", "Beirut": "Beyrouth", "Cairo": "Le Caire",
      "New York City": "New York", "Philadelphia": "Philadelphie", "New Orleans": "La Nouvelle-Orléans"}
for (n, d), v in list(rows.items()):
    if n in FR and v[3] != "FR" and v[2] > 20000:
        # Population bridée : « Vienne » seul désigne d'abord la ville de l'Isère.
        rows.setdefault((FR[n], d), (v[0], v[1], min(v[2], 50000), v[3]))
txt = "".join(f"{n}\t{d}\t{v[0]:.3f}\t{v[1]:.3f}\t{v[2]}\t{v[3]}\n" for (n, d), v in rows.items())
deps = "\n".join(f"{d['code']}\t{d['nom']}" for d in load("deps.json"))
(out / "lieux.tsv.gz").write_bytes(gzip.compress(txt.encode(), 9, mtime=0))
(out / "departements.tsv").write_text(deps, "utf-8")

def simplify(pts, eps):
    """Douglas-Peucker, sans récursion."""
    keep = [False] * len(pts); keep[0] = keep[-1] = True; st = [(0, len(pts) - 1)]
    while st:
        a, b = st.pop()
        if b - a < 2: continue
        (x1, y1), (x2, y2) = pts[a], pts[b]; dx, dy = x2 - x1, y2 - y1; n = (dx * dx + dy * dy) ** .5
        best, at = 0, a
        for i in range(a + 1, b):
            x, y = pts[i]
            d = abs(dy * (x - x1) - dx * (y - y1)) / n if n else ((x - x1) ** 2 + (y - y1) ** 2) ** .5
            if d > best: best, at = d, i
        if best > eps: keep[at] = True; st += [(a, at), (at, b)]
    return [p for p, k in zip(pts, keep) if k]

def rings(g):
    t, c = g["type"], g["coordinates"]
    if t == "Polygon": return c
    if t == "MultiPolygon": return [r for p in c for r in p]
    return [c] if t == "LineString" else c

near = lambda p: -12 < p[0] < 32 and 34 < p[1] < 62
def pack(feats, eps_near, eps_far, small):
    res = []
    for f in feats:
        if not f["geometry"]: continue
        for r in rings(f["geometry"]):
            r = [(p[0], p[1]) for p in r]; eps = eps_near if near(r[0]) else eps_far
            if eps is None: continue
            s = simplify(r, eps)
            w = max(p[0] for p in s) - min(p[0] for p in s) + max(p[1] for p in s) - min(p[1] for p in s)
            if len(s) > 2 and w > (small if near(r[0]) else small * 8): res.append([round(v * 1000) for p in s for v in p])
    return res

fr = [f for f in load("adm1.json")["features"] if f["properties"].get("adm0_a3") == "FRA"]
world = {
    "pays": pack(load("land.json")["features"], .008, .06, .05),
    "deps": pack(fr, .006, None, .03),
    "fleuves": pack([f for f in load("rivers.json")["features"] if f["properties"].get("scalerank", 9) <= 7], .01, .08, .3),
}
(out / "monde.json.gz").write_bytes(gzip.compress(json.dumps(world, separators=(",", ":")).encode(), 9, mtime=0))
print(len(rows), "lieux,", {k: len(v) for k, v in world.items()}, [(p.name, p.stat().st_size) for p in out.iterdir()])
