#!/usr/bin/env python3
"""Génère source.json (source AltStore / SideStore) pour la dernière IPA publiée.

Variables d'environnement : VERSION, BUILD, IPA (chemin), COMMIT_MSG, REPO (owner/nom), TAG.
"""
import json, os
from datetime import datetime, timezone

repo = os.environ.get("REPO", "Rayanslm/devoirs-app")
tag = os.environ.get("TAG", "latest")
ipa = os.environ.get("IPA", "Devoirs.ipa")
icon = f"https://raw.githubusercontent.com/{repo}/main/App/Assets.xcassets/AppIcon.appiconset/icon.png"
tint = "#5B8DEF"
description = "Devoirs, notes et cours PRONOTE analysés par le mini-PC de la maison."

source = {
    "name": "Mon Pronote",
    "identifier": "com.rayanslm.devoirs.source",
    "subtitle": "Mises à jour de l'app Mon Pronote",
    "description": description,
    "iconURL": icon,
    "website": f"https://github.com/{repo}",
    "tintColor": tint,
    "apps": [{
        "name": "Mon Pronote",
        "bundleIdentifier": "com.rayanslm.devoirs",
        "developerName": "Rayanslm",
        "subtitle": "Devoirs, notes et cours PRONOTE",
        "localizedDescription": description,
        "iconURL": icon,
        "tintColor": tint,
        "versions": [{
            "version": os.environ["VERSION"],
            "buildVersion": os.environ["BUILD"],
            "date": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "localizedDescription": os.environ.get("COMMIT_MSG", "").strip() or "Nouvelle version",
            "downloadURL": f"https://github.com/{repo}/releases/download/{tag}/Devoirs.ipa",
            "size": os.path.getsize(ipa),
            "minOSVersion": "26.0",
        }],
    }],
    "news": [],
}

with open("source.json", "w", encoding="utf-8") as f:
    json.dump(source, f, ensure_ascii=False, indent=2)
print(f"source.json : version {os.environ['VERSION']} ({os.environ['BUILD']}), {source['apps'][0]['versions'][0]['size']} octets")
