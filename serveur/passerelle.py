#!/usr/bin/env python3
"""Passerelle entre l'app iPhone et le mini-PC, à la maison comme à distance.

Seuls les iPhone autorisés peuvent s'en servir. Chaque iPhone a une clé P-256 créée dans sa puce sécurisée ; elle est
enregistrée une fois, sur le Wi-Fi de la maison, avec un code à usage unique. Ensuite, chaque demande et chaque réponse
sont chiffrées de bout en bout (ECDH P-256, HKDF-SHA256, AES-256-GCM), en plus du HTTPS. Tout le reste reçoit un 404 vide.

Le service tourne sans aucun accès réseau : il reçoit ses prises déjà ouvertes de systemd et ne sait que lire deux
fichiers et parler à Claude par une prise locale.

Message : version (1) | appareil (16) | sel (32) | nonce (12) | chiffré + étiquette ; les 49 premiers octets sont authentifiés.
Contenu en clair : une ligne d'en-tête JSON, puis le corps tel quel.
"""
import base64
import hashlib
import hmac
import json
import os
import secrets
import socket
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from socketserver import BaseServer

from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF

ETAT = os.environ.get("PASSERELLE_ETAT", "/var/lib/pronote-passerelle")
FICHIERS = {
    "pronote": os.environ.get("PASSERELLE_PRONOTE", "/var/lib/pronote-app/pronote.json"),
    "devoirs": os.environ.get("PASSERELLE_DEVOIRS", "/run/pronote-passerelle-devoirs/devoirs.json"),
}
CLAUDE = os.environ.get("PASSERELLE_CLAUDE", "/run/pronote-app-claude.sock")
ROUTES_CLAUDE = {
    "claude",
    "claude/demarrer",
    "claude/resultat",
    "memoire/lister",
    "memoire/ajouter",
    "memoire/supprimer",
    "memoire/modifier",
}
DISTANCE = os.environ.get("PASSERELLE_DISTANCE", "").strip()
MARQUE = b"mon-pronote/1 "
ENTETE = 1 + 16 + 32
TAILLE_MAX = 1_200_000
ECART_MAX = 120
APPAREILS_MAX = 3
ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"


class Refus(Exception):
    pass


def derive(secret, sel, usage):
    return HKDF(algorithm=hashes.SHA256(), length=32, salt=sel, info=MARQUE + usage).derive(secret)


def preuve(code, role, *morceaux):
    return hmac.new(code.encode(), MARQUE + role + b"".join(morceaux), hashlib.sha256).digest()


def publique(cle):
    return cle.public_bytes(serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint)


def ecrire(nom, contenu):
    provisoire = os.path.join(ETAT, f".{nom}.tmp")
    fd = os.open(provisoire, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "wb") as f:
        f.write(contenu)
        f.flush()
        os.fsync(f.fileno())
    os.replace(provisoire, os.path.join(ETAT, nom))


def lire(nom):
    try:
        with open(os.path.join(ETAT, nom), "rb") as f:
            return f.read()
    except FileNotFoundError:
        return None


class Registre:
    """Clé du mini-PC, appareils autorisés, code à usage unique et demandes déjà vues."""

    def __init__(self):
        self.verrou = threading.Lock()
        self.depart = time.time()
        self.vus = {}
        self.dernier_essai = 0.0
        pem = lire("cle.pem")
        if pem is None:
            pem = ec.generate_private_key(ec.SECP256R1()).private_bytes(
                serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption())
            ecrire("cle.pem", pem)
        self.cle = serialization.load_pem_private_key(pem, None)
        self.publique = publique(self.cle.public_key())
        self.appareils = json.loads(lire("appareils.json") or b"[]")
        self.secrets = {}
        for a in self.appareils:
            self.activer(base64.b64decode(a["cle"]))
        if lire("code") is None:
            self.nouveau_code()

    def nouveau_code(self):
        code = "-".join("".join(secrets.choice(ALPHABET) for _ in range(4)) for _ in range(4))
        ecrire("code", code.encode() + b"\n")

    def activer(self, cle):
        point = ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(), cle)
        self.secrets[hashlib.sha256(cle).digest()[:16]] = self.cle.exchange(ec.ECDH(), point)

    def autoriser(self, demande):
        """Enregistre un iPhone qui prouve qu'il connaît le code, sans jamais l'envoyer. Le code change ensuite."""
        with self.verrou:
            if time.monotonic() - self.dernier_essai < 1:
                raise Refus
            self.dernier_essai = time.monotonic()
            try:
                d = json.loads(demande)
                cle, nom = base64.b64decode(d["cle"], validate=True), d["nom"]
                recue = base64.b64decode(d["preuve"], validate=True)
                if len(cle) != 65 or not isinstance(nom, str) or not 0 < len(nom) <= 60 or not nom.isprintable():
                    raise Refus
            except (ValueError, KeyError, TypeError) as exc:
                raise Refus from exc
            code = lire("code").decode().strip()
            if not hmac.compare_digest(recue, preuve(code, b"telephone", cle, nom.encode())):
                print("autorisation refusée : mauvais code", flush=True)
                raise Refus
            b64 = base64.b64encode(cle).decode()
            autres = [a for a in self.appareils if a["cle"] != b64]
            if len(autres) >= APPAREILS_MAX:
                print("autorisation refusée : trop d'appareils", flush=True)
                raise Refus
            try:
                self.activer(cle)
            except ValueError as exc:
                raise Refus from exc
            self.appareils = autres + [{"nom": nom, "cle": b64, "ajoute": time.strftime("%Y-%m-%d %H:%M")}]
            ecrire("appareils.json", json.dumps(self.appareils, ensure_ascii=False, indent=1).encode())
            self.nouveau_code()
            print(f"appareil autorisé : {nom}", flush=True)
            return json.dumps({
                "cle": base64.b64encode(self.publique).decode(), "adresse": DISTANCE,
                "preuve": base64.b64encode(preuve(code, b"minipc", self.publique, cle, DISTANCE.encode())).decode(),
            }).encode()

    def ouvrir(self, entete, boite):
        """Déchiffre une demande. Renvoie (en-tête JSON, corps, à l'heure ?) ou lève Refus."""
        secret, sel = self.secrets[entete[1:17]], entete[17:]
        try:
            clair = AESGCM(derive(secret, sel, b"requete")).decrypt(boite[:12], boite[12:], entete)
            ligne, _, corps = clair.partition(b"\n")
            tete = json.loads(ligne)
            heure, route = float(tete["t"]), tete["route"]
        except (InvalidTag, ValueError, KeyError, TypeError) as exc:
            raise Refus from exc
        maintenant = time.time()
        with self.verrou:
            self.vus = {s: t for s, t in self.vus.items() if t > maintenant}
            if sel in self.vus:
                raise Refus
            self.vus[sel] = maintenant + 2 * ECART_MAX + 10
        # Une demande d'avant le démarrage pourrait avoir déjà servi : la mémoire des demandes vues repart de zéro.
        a_l_heure = abs(maintenant - heure) <= ECART_MAX and heure >= self.depart - 1
        return route, corps, a_l_heure

    def fermer(self, entete, statut, corps):
        cle = derive(self.secrets[entete[1:17]], entete[17:], b"reponse")
        nonce = os.urandom(12)
        ligne = json.dumps({"statut": statut, "adresse": DISTANCE, "t": time.time()}).encode()
        return nonce + AESGCM(cle).encrypt(nonce, ligne + b"\n" + corps, entete)


def demander_claude(corps, route="claude"):
    with socket.socket(socket.AF_UNIX) as s:
        s.settimeout(320 if route == "claude" else 30)
        s.connect(CLAUDE)
        if route != "claude":
            s.sendall(f"{route}\n".encode("utf-8"))
        s.sendall(corps)
        s.shutdown(socket.SHUT_WR)
        recu = b"".join(iter(lambda: s.recv(65536), b""))
    statut, _, reponse = recu.partition(b"\n")
    return int(statut), reponse


def traiter(route, corps):
    try:
        if route == "etat":
            return 200, b"{}"
        if route in FICHIERS:
            with open(FICHIERS[route], "rb") as f:
                return 200, f.read()
        if route in ROUTES_CLAUDE:
            return demander_claude(corps, route)
    except (OSError, ValueError) as exc:
        print(f"erreur {route} : {type(exc).__name__}", flush=True)
        return 503, b"{}"
    return 404, b"{}"


class Requete(BaseHTTPRequestHandler):
    timeout = 10
    refus, dernier_bilan = 0, time.monotonic()

    def repondre(self, statut, corps=b""):
        self.send_response_only(statut)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Length", str(len(corps)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(corps)

    def refuser(self):
        Requete.refus += 1
        if time.monotonic() - Requete.dernier_bilan > 60:
            print(f"{Requete.refus} demande(s) refusée(s)", flush=True)
            Requete.refus, Requete.dernier_bilan = 0, time.monotonic()
        self.close_connection = True
        self.repondre(404)

    def send_error(self, code, message=None, explain=None):
        self.refuser()

    def log_message(self, *args):
        pass

    def recevoir(self, taille, limite):
        morceaux = []
        while taille:
            reste = limite - time.monotonic()
            if reste <= 0:
                raise Refus
            self.connection.settimeout(reste)
            m = self.rfile.read1(min(taille, 65536))
            if not m:
                raise Refus
            morceaux.append(m)
            taille -= len(m)
        return b"".join(morceaux)

    def do_POST(self):
        registre, limite = self.server.registre, time.monotonic() + 15
        try:
            longueur = self.headers.get("Content-Length", "")
            if not (longueur.isascii() and longueur.isdigit() and len(longueur) < 8):
                raise Refus
            longueur = int(longueur)
            if self.path == "/autoriser" and self.server.maison:
                if longueur > 2000:
                    raise Refus
                return self.repondre(200, registre.autoriser(self.recevoir(longueur, limite)))
            if self.path != "/" or not ENTETE + 28 <= longueur <= TAILLE_MAX:
                raise Refus
            entete = self.recevoir(ENTETE, limite)
            if entete[0] != 1 or entete[1:17] not in registre.secrets:
                raise Refus
            route, corps, a_l_heure = registre.ouvrir(entete, self.recevoir(longueur - ENTETE, limite))
        except (Refus, TimeoutError):
            return self.refuser()
        statut, reponse = traiter(route, corps) if a_l_heure else (408, b"{}")
        self.connection.settimeout(30)
        self.repondre(200, registre.fermer(entete, statut, reponse))


class Serveur(ThreadingHTTPServer):
    daemon_threads = True

    def __init__(self, prise, maison, registre):
        # Sans passer par TCPServer, qui créerait une prise : le service n'en a pas le droit
        BaseServer.__init__(self, prise.getsockname(), Requete)
        self.socket, self.maison, self.registre = prise, maison, registre
        self.places = threading.BoundedSemaphore(12)

    def process_request(self, request, client_address):
        if not self.places.acquire(blocking=False):
            return self.shutdown_request(request)
        super().process_request(request, client_address)

    def process_request_thread(self, request, client_address):
        try:
            super().process_request_thread(request, client_address)
        finally:
            self.places.release()

    def handle_error(self, request, client_address):
        print(f"connexion interrompue : {sys.exc_info()[0].__name__}", flush=True)


def servir():
    noms = os.environ.get("LISTEN_FDNAMES", "").split(":")
    if os.environ.get("LISTEN_PID") != str(os.getpid()) or not set(noms) <= {"maison", "distance"}:
        raise SystemExit("à lancer par systemd (pronote-app-maison.socket et pronote-app-distance.socket)")
    registre = Registre()
    fils = []
    for i, nom in enumerate(noms):
        serveur = Serveur(socket.socket(fileno=3 + i), nom == "maison", registre)
        fils.append(threading.Thread(target=serveur.serve_forever))
        fils[-1].start()
    for f in fils:
        f.join()


def main():
    if len(sys.argv) == 1:
        return servir()
    appareils = json.loads(lire("appareils.json") or b"[]")
    if sys.argv[1] == "appareils":
        for a in appareils:
            print(f"{a['nom']}  (autorisé le {a['ajoute']}, {a['cle'][-8:]})")
        if not appareils:
            print("Aucun appareil autorisé.")
    elif sys.argv[1] == "revoquer" and len(sys.argv) == 3:
        gardes = [a for a in appareils if sys.argv[2] not in (a["nom"], a["cle"][-8:])]
        if len(gardes) == len(appareils):
            raise SystemExit("Appareil inconnu.")
        ecrire("appareils.json", json.dumps(gardes, ensure_ascii=False, indent=1).encode())
        print(f"{len(appareils) - len(gardes)} appareil(s) retiré(s).")
    else:
        raise SystemExit("usage : passerelle.py [appareils | revoquer NOM]")


if __name__ == "__main__":
    main()
