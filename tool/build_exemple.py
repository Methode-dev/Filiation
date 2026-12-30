"""Écrit assets/exemple.ged : une famille entièrement inventée, sur neuf générations."""
import random, pathlib
R = random.Random(12)
NOMS = "Lavergne Roussel Tessier Marchal Perrot Vasseur Delmas Guérin Bonnet Chauvin Leroux Fabre Colin Besson Hamel Pruvost Lacombe Morvan Aubry Delattre Carlier Texier Pasquier Bouvier Rolland Maillard Cordier Lemoine Barbier Gaillard Ferrand Thibault Joubert Poirier Vidal Breton Jacquot Sabatier Mercadier Quentin".split()
H = "Jean Pierre Louis François Antoine Joseph Claude Étienne Jacques Nicolas Henri Émile Jules Auguste Charles Paul Marcel Georges André Gaston Lucien Benoît Mathieu Blaise".split()
F = "Marie Jeanne Marguerite Anne Catherine Louise Françoise Élisabeth Madeleine Joséphine Rosalie Eugénie Adèle Berthe Germaine Suzanne Yvonne Lucie Hélène Claudine Thérèse Clémence Augustine".split()
L = [["Mâcon, 71", "Cluny, 71", "Tournus, 71", "Solutré-Pouilly, 71", "Beaune, 21"], ["Roubaix, 59", "Tourcoing, 59", "Lille, 59", "Bailleul, 59"], ["Quimper, 29", "Douarnenez, 29", "Vannes, 56", "Lorient, 56"], ["Limoges, 87", "Tulle, 19", "Brive-la-Gaillarde, 19", "Aubusson, 23"]]
M = [["Vigneron", "Tonnelier", "Cultivateur", "Aubergiste"], ["Tisserand", "Peigneur de laine", "Négociant", "Fileuse"], ["Marin", "Pêcheur", "Cordier", "Sardinière"], ["Maçon", "Porcelainier", "Laboureur", "Lissier"]]
MO = "JAN FEB MAR APR MAY JUN JUL AUG SEP OCT NOV DEC".split()
P, FAM, noms = [], [], iter(NOMS * 9)
def dat(y): return f"{R.randint(1,28)} {R.choice(MO)} {y}"
def flou(y, g):
    x = R.random()
    return f"ABT {y}" if g > 5 and x < .35 else f"{y}" if g > 4 and x < .5 else dat(y)
def person(sex, nom, y, reg, g, given=None):
    pre = given or " ".join(R.sample(H if sex == "M" else F, 1 if R.random() < .4 else 2))
    p = dict(id=f"I{len(P)+1}", sex=sex, given=pre, nom=nom, y=y, reg=reg, g=g, famc=None, fams=[]); P.append(p)
    p["dec"] = None if y > 1938 else min(y + int(R.triangular(24, 97, 74)), 2019)
    p["src"] = R.random() < (.75 if g < 5 else .4); return p
def monte(p, g):
    stop = [0, 0, 0, .04, .12, .2, .3, .45, 1][g]
    if R.random() < stop: return
    f = dict(id=f"F{len(FAM)+1}", ch=[p]); FAM.append(f); p["famc"] = f
    y = p["y"]; hy = y - R.randint(24, 38); wy = hy + R.randint(0, 6)
    a = person("M", p["nom"], hy, p["reg"], g + 1)
    reg = R.choice([p["reg"]] * 3 + [0, 1, 2, 3]) if g > 1 else (p["reg"] + 1 + g) % 4
    b = person("F", next(noms), wy, reg, g + 1)
    f.update(h=a, w=b, m=max(hy, wy) + R.randint(19, 23)); f["m"] = min(f["m"], y - 1)
    a["fams"].append(f); b["fams"].append(f)
    for q in (a, b):
        if q["dec"] and q["dec"] <= y + 6: q["dec"] = y + R.randint(7, 40)
    if g < 6:
        for ecart in R.sample([e for e in (-6, -4, -2, 2, 4, 6) if y + e > f["m"] and y + e - max(hy, wy) > 18], R.choice([0, 1, 1, 2])):
            s = person(R.choice("MF"), p["nom"], y + ecart, p["reg"], g); s["famc"] = f; f["ch"].append(s)
    f["ch"].sort(key=lambda c: c["y"]); monte(a, g + 1); monte(b, g + 1)
root = person("F", "Lavergne", 1986, 0, 0, "Camille Hélène"); monte(root, 0)
# Quelques fautes glissées exprès, pour découvrir l'onglet Anomalies.
libres = [p for p in P if not p["fams"] and p["g"] in (3, 4, 5) and p["dec"]]
bapt, vieux, flou_, jumeau = R.sample(libres, 4)
bapt["bapt"] = bapt["y"] - 1; bapt["g"] = 3; vieux["dec"] = None; flou_["brut"] = "l’année de la grande neige"
tot = next(f for f in FAM if f["h"]["g"] == 6); tot["m"] = tot["w"]["y"] + 13
double = person(jumeau["sex"], jumeau["nom"], jumeau["y"] + 1, jumeau["reg"], 6, jumeau["given"]); double["dec"] = jumeau["dec"]; double["an"] = True
# Témoins, parrains et marraines : un tirage à part, pour ne rien changer au reste.
T = random.Random(5)
def invite(): return f"{T.choice(H)} {T.choice(['Brunel', 'Costes', 'Lagarde', 'Meunier', 'Ravel'])}"
def asso(role, q): return [f"2 ASSO @{q['id']}@", f"3 RELA {role}"] if isinstance(q, dict) else [f"2 _ASSO {q}", f"3 RELA {role}"]
def fratrie(p): return [c for c in p["famc"]["ch"] if c is not p and "an" not in c] if p["famc"] else []
for p in P:
    if p["g"] not in (1, 2, 3) or not p["famc"] or "bapt" in p: continue
    f = p["famc"]; h = [q for q in fratrie(f["h"]) if q["sex"] == "M" and q["dec"] and q["dec"] > p["y"] and p["y"] - q["y"] > 14]
    w = [q for q in fratrie(f["w"]) if q["sex"] == "F" and q["dec"] and q["dec"] > p["y"] and p["y"] - q["y"] > 14]
    if h or w: p["parrains"] = asso("Parrain", h[0] if h else invite()) + (asso("Marraine", w[0]) if w else [])
for f in FAM:
    v = [q for q in fratrie(f["h"]) + fratrie(f["w"]) if q["dec"] and q["dec"] > f["m"] and f["m"] - q["y"] > 20]
    if f["h"]["g"] in (2, 3, 4): f["temoins"] = [l for q in v[:2] + [invite()] for l in asso("Témoin", q)]
o = ["0 HEAD", "1 SOUR FILIATION", "2 NAME Filiation", "1 SUBM @U1@", "1 GEDC", "2 VERS 5.5.1", "2 FORM LINEAGE-LINKED", "1 CHAR UTF-8", "1 LANG French", "1 NOTE Famille inventée, fournie pour découvrir le logiciel.", "0 @U1@ SUBM", "1 NAME Exemple"]
S = ["Registres paroissiaux et d’état civil", "Recensements de population", "Livret de famille Lavergne", "Souvenirs recueillis auprès d’Hélène"]
def cite(l, p, k=0): return [f"{l} SOUR @S{k+1}@", f"{l+1} PAGE vue {R.randint(3, 240)}, acte {R.randint(1, 180)}"] if p["src"] else []
# Le journal de recherches, avec son propre tirage pour ne rien décaler.
RJ = random.Random(31)
CHERCHE = [("Acte de naissance", "OPEN", "Registre des baptêmes", "Archives départementales", "5 E 214", None, None),
    ("Contrat de mariage", "ASKED", "Minutes du notaire", "Archives départementales", "3 E 1187", "14 OCT 2026", "Demande envoyée par courriel, réponse sous deux mois."),
    ("Fiche matricule", "NOTHING", "Registres matricules", "Archives départementales", "1 R 560", "3 SEP 2026", "Classes voisines parcourues, rien à ce nom."),
    ("Parents et lieu d’origine", "OPEN", None, None, None, None, None),
    ("Acte de décès", "FOUND", "État civil, décès", "Mairie", "vue 88", "20 NOV 2026", "Décès déclaré par le fils aîné."),
    ("Sépulture", "NOTHING", "Table du cimetière", "Mairie", None, "2 AUG 2026", "Concession reprise en 1961.")]
journal = {}
for p, r in zip(RJ.sample([p for p in P if p["dec"] and 2 <= p["g"] <= 5], len(CHERCHE)), CHERCHE):
    q, etat, doc, depot, cote, quand, note = r
    journal[p["id"]] = [f"1 _TODO {q}", f"2 STAT {etat}"] + ([f"2 DATE {quand}"] if quand else []) + ([f"2 TITL {doc}"] if doc else []) + ([f"2 REPO {depot}"] if depot else []) + ([f"3 CALN {cote}"] if cote else []) + ([f"2 NOTE {note}"] if note else [])
adopte = next(p for p in P if p["g"] == 2 and not p["fams"] and p["famc"])
def prouve(l, p):
    if not l or p["g"] > 3: return l
    texte = f"… est né en cette commune un enfant du sexe masculin, auquel ont été donnés les prénoms de {p['given']}, en présence de deux témoins majeurs."
    return l + ["3 QUAY 3"] + (["3 DATA", f"4 TEXT {texte}"] if p["g"] == 2 and p["sex"] == "M" else [])
for p in P:
    lieu = lambda: R.choice(L[p["reg"]])
    o += [f"0 @{p['id']}@ INDI", f"1 NAME {p['given']} /{p['nom']}/", f"1 SEX {p['sex']}"]
    o += ["1 BIRT", "2 DATE " + (f"ABT {p['y']}" if "an" in p else flou(p['y'], p['g'])), f"2 PLAC {lieu()}"] + prouve(cite(2, p), p)
    if "bapt" in p: o += ["1 BAPM", f"2 DATE {dat(p['bapt'])}"]
    if "parrains" in p: o += ["1 BAPM", f"2 DATE {p['y']}"] + p["parrains"]
    if "brut" in p: o += ["1 EVEN", "2 TYPE Départ", f"2 DATE ({p['brut']})"]
    if p["dec"]: o += ["1 DEAT", f"2 DATE {flou(p['dec'], p['g'])}", f"2 PLAC {lieu()}"] + cite(2, p)
    if p["g"] > 1 and R.random() < .6: o += [f"1 OCCU {R.choice(M[p['reg']])}"] + (cite(2, p, 1) if R.random() < .4 else [])
    if p["g"] == 2 and p["nom"] == "Roussel": o += ["1 NOTE Sa fille racontait qu’on l’entendait chanter depuis la route."]
    o += journal.get(p["id"], [])
    if p["famc"]: o += [f"1 FAMC @{p['famc']['id']}@"] + (["2 PEDI adopted"] if p is adopte else [])
    o += [f"1 FAMS @{f['id']}@" for f in p["fams"]]
    if p["g"] < 2: o.append(f"1 SOUR @S{3 + p['g']}@")
for f in FAM:
    o += [f"0 @{f['id']}@ FAM", f"1 HUSB @{f['h']['id']}@", f"1 WIFE @{f['w']['id']}@"] + [f"1 CHIL @{c['id']}@" for c in f["ch"]]
    o += ["1 MARR", f"2 DATE {flou(f['m'], f['h']['g'])}", f"2 PLAC {R.choice(L[f['w']['reg']])}"] + f.get("temoins", []) + cite(2, f["w"])
for i, s in enumerate(S): o += [f"0 @S{i+1}@ SOUR", f"1 TITL {s}"] + ([f"1 REPO @R1@", f"2 CALN {['3 E 270/14', '6 M 118'][i]}"] if i < 2 else [])
o += ["0 @R1@ REPO", "1 NAME Archives départementales"]
o.append("0 TRLR")
pathlib.Path(__file__).parent.parent.joinpath("assets/exemple.ged").write_text("\n".join(o), "utf-8"); print(len(P), "personnes")
