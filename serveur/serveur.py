#!/usr/bin/env python3
"""Sert pronote.json à l'app iPhone, sur le réseau local, à qui présente le code d'accès."""
import hmac
import os
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

FICHIER = os.environ.get("PRONOTE_APP_OUT", "/var/lib/pronote-app/pronote.json")
ADRESSE = os.environ.get("PRONOTE_APP_ADRESSE", "192.168.10.100")
PORT = int(os.environ.get("PRONOTE_APP_PORT", "8791"))
with open(os.path.join(os.environ["CREDENTIALS_DIRECTORY"], "code"), encoding="ascii") as f:
    CODE = f.read().strip()
if len(CODE) < 16:
    raise SystemExit("code d'accès absent ou trop court")


class Requete(BaseHTTPRequestHandler):
    timeout = 10

    def repondre(self, statut, corps=b"{}"):
        self.send_response(statut)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(corps)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(corps)

    def do_GET(self):
        recu = self.headers.get("Authorization", "").encode("utf-8", "replace")
        if not hmac.compare_digest(recu, f"Bearer {CODE}".encode()):
            time.sleep(1)
            return self.repondre(401)
        if self.path != "/api/pronote.json":
            return self.repondre(404)
        try:
            with open(FICHIER, "rb") as f:
                self.repondre(200, f.read())
        except FileNotFoundError:
            self.repondre(503)


if __name__ == "__main__":
    ThreadingHTTPServer((ADRESSE, PORT), Requete).serve_forever()
