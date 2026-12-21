#!/bin/sh
# Installe l'export et le serveur de l'app sur le mini-PC. À lancer avec sudo.
set -eu
cd "$(dirname "$0")"
install -d -m 755 /opt/pronote-app
install -m 644 export.py serveur.py claude.py /opt/pronote-app/
install -d -m 700 /etc/pronote-app
if [ ! -s /etc/pronote-app/code ]; then
    (umask 077; python3 -c 'import secrets; a="ABCDEFGHJKMNPQRSTUVWXYZ23456789"; print("-".join("".join(secrets.choice(a) for _ in range(4)) for _ in range(4)))' > /etc/pronote-app/code)
fi
install -m 644 pronote-app-export.service pronote-app-export.timer pronote-app-web.service pronote-app-claude.service /etc/systemd/system/
systemctl daemon-reload
systemctl start pronote-app-export.service || echo "Premier export incomplet : voir journalctl -u pronote-app-export"
systemctl enable --now pronote-app-export.timer pronote-app-web.service pronote-app-claude.service
systemctl restart pronote-app-web.service pronote-app-claude.service
ufw allow in on enp2s0 proto tcp from 192.168.10.0/24 to 192.168.10.100 port 8791 comment 'App Pronote LAN'
ufw allow in on enp2s0 proto tcp from 192.168.10.0/24 to 192.168.10.100 port 8792 comment 'App Pronote Claude LAN'
echo "Installé. Code d'accès à saisir dans l'app : sudo cat /etc/pronote-app/code"
