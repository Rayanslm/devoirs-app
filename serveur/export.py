#!/usr/bin/env python3
"""Exporte notes, cours, absences et retards PRONOTE pour l'app iPhone (lancé en tant que pronote-mcp).

Une partie illisible n'efface pas la version précédente : elle est reprise de l'ancien fichier.
"""
import hashlib
import importlib.util
import json
import os
import sys
from datetime import date, datetime, timedelta
from zoneinfo import ZoneInfo

OUT = os.environ.get("PRONOTE_APP_OUT", "/var/lib/pronote-app/pronote.json")
BRIDGE = "/opt/pronote-mcp/pronote-bridge.py"
TZ = ZoneInfo("Europe/Paris")
JOURS = 21
NOMS = {
    "ANGLAIS LV1": "Anglais", "ARTS APPL.CULT.ARTIS": "Arts appliqués",
    "CO INTER FRANÇAIS": "Co-intervention Français", "CO INTER MATHS": "Co-intervention Maths",
    "ECONOMIE-GESTION": "Économie-gestion", "ED.PHYSIQUE & SPORT.": "EPS",
    "ENS.TECHNOL.PROFESS.": "Enseignement professionnel", "FRANCAIS": "Français",
    "HIST.GEO.EN.MOR.CIV.": "Histoire-géo", "MATHEMATIQUES": "Maths", "PREVENT.-SANTE-ENV.": "PSE",
    "SC.PHYS.& PHYS.APPLI": "Physique-chimie", "SOUTIEN AU PARCOURS": "Soutien",
}
MENTIONS = {"NonNote": "Non noté", "NonRendu": "Non rendu", "NonRenduZero": "Non rendu", "AbsentZero": "Absent",
            "Dispense": "Dispensé", "Inapte": "Inapte", "Absent": "Absent"}


def texte(v):
    return "" if v is None else str(v).strip()


def nombre(v):
    try:
        return float(texte(v).replace(",", "."))
    except ValueError:
        return None


def normaliser(brut):
    """« Co Inter Maths > Co Inter Maths » → « CO INTER MATHS »."""
    return brut.split(" > ")[-1].strip().upper()


def groupes(periode):
    """Identifiant PRONOTE → (clé, nom). Une matière à plusieurs profs a une moyenne par prof : on les numérote."""
    sujets = [m.subject for m in periode.averages]
    codes = [normaliser(s.name) for s in sujets]
    out, rang = {}, {}
    for s, code in zip(sujets, codes):
        k = rang[code] = rang.get(code, 0) + 1
        plusieurs = codes.count(code) > 1
        out[s.id] = (f"{code}#{k}", f"{nom(code)} {k}") if plusieurs else (code, nom(code))
    return out


def nom(code):
    return NOMS.get(code, code[:1] + code[1:].lower())


def heure(v):
    return (v.replace(tzinfo=TZ) if v.tzinfo is None else v.astimezone(TZ)).strftime("%Y-%m-%dT%H:%M:%S")


def cle(*parties):
    """Les identifiants PRONOTE changent à chaque session : on en fabrique un avec le contenu."""
    return hashlib.sha256("|".join(map(str, parties)).encode()).hexdigest()[:20]


def uniques(elements):
    vus = {}
    for e in elements:
        n = vus[e["id"]] = vus.get(e["id"], 0) + 1
        if n > 1:
            e["id"] += f"-{n}"
    return elements


def lire_notes(periode, code_de):
    out, groupe_de = [], groupes(periode)
    for n in periode.grades:
        code, brut = normaliser(code_de(n)), texte(n.grade)
        groupe, libelle = groupe_de.get(n.subject.id, (code, nom(code)))
        valeur = nombre(brut)
        out.append({
            "id": cle(code, n.date, n.comment, brut, n.out_of, n.coefficient), "code": code,
            "groupe": groupe, "matiere": libelle,
            "note": valeur, "mention": "" if valeur is not None else MENTIONS.get(brut, brut),
            "sur": nombre(n.out_of) or 20.0, "coef": nombre(n.coefficient) or 1.0, "date": n.date.isoformat(),
            "commentaire": texte(n.comment), "classe": nombre(n.average), "min": nombre(n.min), "max": nombre(n.max),
        })
    return uniques(sorted(out, key=lambda e: e["date"], reverse=True))


def lire_moyennes(periode):
    groupe_de = groupes(periode)
    return {
        "generale": nombre(periode.overall_average), "generaleClasse": nombre(periode.class_overall_average),
        "matieres": [{"id": groupe_de[m.subject.id][0], "code": normaliser(m.subject.name),
                      "nom": groupe_de[m.subject.id][1], "moyenne": nombre(m.student),
                      "classe": nombre(m.class_average), "sur": nombre(m.out_of) or 20.0} for m in periode.averages],
    }


def lire_cours(client, code_de):
    debut = date.today() - timedelta(days=date.today().weekday())
    out = []
    for c in client.lessons(debut, date.today() + timedelta(days=JOURS)):
        if not c.start or not c.end:
            continue
        code = normaliser(code_de(c))
        out.append({
            "id": cle(code, c.start, c.end, c.teacher_name, c.classroom, c.canceled), "code": code, "matiere": nom(code),
            "debut": heure(c.start), "fin": heure(c.end), "salle": texte(c.classroom),
            "prof": texte(c.teacher_name), "annule": bool(c.canceled), "statut": texte(c.status),
        })
    return uniques(sorted(out, key=lambda e: e["debut"]))


def lire_absences(periode):
    return uniques([{"id": cle(a.from_date, a.to_date), "debut": heure(a.from_date), "fin": heure(a.to_date),
                     "heures": texte(a.hours), "justifiee": bool(a.justified), "motif": ", ".join(a.reasons or [])}
                    for a in periode.absences])


def lire_retards(periode):
    return uniques([{"id": cle(r.date, r.minutes), "date": heure(r.date), "minutes": int(r.minutes or 0),
                     "justifie": bool(r.justified), "motif": ", ".join(r.reasons or [])} for r in periode.delays])


def main():
    spec = importlib.util.spec_from_file_location("bridge", BRIDGE)
    bridge = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(bridge)
    client = bridge.connexion()
    periode = client.current_period
    try:
        with open(OUT, encoding="utf-8") as f:
            ancien = json.load(f)
    except (OSError, ValueError):
        ancien = {}
    meme_periode = ancien.get("periode") == periode.name
    res = {"version": 1, "misAJour": datetime.now(TZ).strftime("%Y-%m-%dT%H:%M:%S"), "periode": periode.name}
    erreurs = 0
    for champ, lire, vide in (
        ("moyennes", lambda: lire_moyennes(periode), {"generale": None, "generaleClasse": None, "matieres": []}),
        ("notes", lambda: lire_notes(periode, bridge.matiere), []),
        ("cours", lambda: lire_cours(client, bridge.matiere), []),
        ("absences", lambda: lire_absences(periode), []),
        ("retards", lambda: lire_retards(periode), []),
    ):
        try:
            res[champ] = lire()
        except Exception as exc:
            erreurs += 1
            res[champ] = ancien.get(champ, vide) if meme_periode or champ == "cours" else vide
            print(f"{champ} : erreur {type(exc).__name__}: {str(exc)[:150]}", file=sys.stderr)
    tmp = OUT + ".tmp"
    with open(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o640), "w", encoding="utf-8") as f:
        json.dump(res, f, ensure_ascii=False)
    os.replace(tmp, OUT)
    print(f"export : {len(res['notes'])} notes, {len(res['cours'])} cours, {erreurs} erreur(s)")
    sys.exit(1 if erreurs else 0)


if __name__ == "__main__":
    main()
