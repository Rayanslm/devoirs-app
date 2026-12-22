#!/bin/sh
# Installe l'export, la passerelle et Mentor (Gemini) pour l'app iPhone sur le mini-PC. À lancer avec sudo.
# L'accès à distance reste fermé tant que « sudo mon-pronote ouvrir » n'a pas été lancé.
set -eu
cd "$(dirname "$0")"
id pronote-app >/dev/null 2>&1 || useradd --system --user-group --no-create-home --home-dir /nonexistent --shell /usr/sbin/nologin pronote-app

# Ancienne version : serveurs directement sur le réseau local, avec un code fixe
if [ -e /etc/systemd/system/pronote-app-web.service ]; then
    systemctl disable --now pronote-app-web.service pronote-app-claude.service
    rm -f /etc/systemd/system/pronote-app-web.service /opt/pronote-app/serveur.py /etc/pronote-app/code
    ufw delete allow in on enp2s0 proto tcp from 192.168.10.0/24 to 192.168.10.100 port 8792
fi

install -d -m 755 /opt/pronote-app /etc/pronote-app
getent group pronote-app >/dev/null || groupadd --system pronote-app
install -d -o pronote-app -g pronote-app -m 2770 /var/lib/pronote-mentor /var/lib/pronote-mentor/requests /var/lib/pronote-mentor/responses /var/lib/pronote-mentor/jobs
install -m 644 export.py passerelle.py claude.py /opt/pronote-app/
install -m 755 mon-pronote /usr/local/sbin/mon-pronote
install -m 644 pronote-app-export.service pronote-app-export.timer pronote-app-maison.socket pronote-app-distance.socket \
    pronote-app-passerelle.service pronote-app-claude.socket pronote-app-claude.service /etc/systemd/system/
systemctl daemon-reload
systemctl start pronote-app-export.service || echo "Premier export incomplet : voir journalctl -u pronote-app-export"
systemctl enable --now pronote-app-export.timer pronote-app-claude.socket pronote-app-maison.socket pronote-app-distance.socket
systemctl enable pronote-app-claude.service pronote-app-passerelle.service
systemctl restart pronote-app-claude.service pronote-app-passerelle.service
ufw allow in on enp2s0 proto tcp from 192.168.10.0/24 to 192.168.10.100 port 8791 comment 'App Pronote LAN'
echo "Installé. Code pour autoriser l'iPhone (usage unique) : sudo mon-pronote code"
