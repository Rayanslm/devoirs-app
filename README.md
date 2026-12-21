# Devoirs

App iPhone / iPad (iOS 26, design Liquid Glass) qui affiche les devoirs PRONOTE analysés par le mini-PC :
temps estimé, résumé, brouillon expliqué préparé par Claude, synchronisation automatique dans **Rappels**
et widgets (écran d'accueil et écran verrouillé).

Les données viennent du mini-PC de la maison, à travers une passerelle chiffrée (voir « Accès sécurisé »). Les
widgets, eux, se mettent à jour sur le Wi-Fi de la maison et gardent ailleurs la dernière version.

## Installer sur l'iPhone (sans Mac, avec Sideloadly)

1. Télécharge **Devoirs.ipa** depuis la [dernière release](../../releases/tag/latest) (compilée
   automatiquement par GitHub Actions à chaque modification).
2. Sur le PC Windows, installe **Sideloadly** (sideloadly.io) et **iTunes** (version du site d'Apple,
   pas celle du Microsoft Store), puis branche l'iPhone en USB et choisis « Faire confiance ».
3. Dans Sideloadly : glisse `Devoirs.ipa`, saisis ton identifiant Apple, clique sur **Start**.
4. Sur l'iPhone : **Réglages › Général › VPN et gestion de l'appareil** › ton identifiant › **Faire confiance**.
   Active aussi le **Mode développeur** si iOS le demande (Réglages › Confidentialité et sécurité).
5. Au premier lancement, accepte l'accès au **réseau local** et à **Rappels**.

Avec un compte Apple gratuit, l'app expire au bout de **7 jours** : relance Sideloadly (ou active son
rafraîchissement automatique en Wi-Fi) pour la réinstaller. Tes réglages sont conservés.

## Fonctionnement

| Élément | Rôle |
|---|---|
| `App/` | App SwiftUI : liste, détail avec brouillon, réglages, synchro Rappels (EventKit) |
| `serveur/` | Export PRONOTE (notes, cours, absences), passerelle chiffrée et réponses de Claude, sur le mini-PC |
| `Widget/` | Widgets WidgetKit : petit, moyen, grand, écran verrouillé |
| `Shared/` | Modèle de données et lecture de l'API du mini-PC |
| `project.yml` | Projet Xcode généré par XcodeGen |
| `.github/workflows/build.yml` | Compilation sur un Mac GitHub et publication de l'IPA non signée |

Chaque rappel porte l'identifiant `#DEV-xxxxxxxx` dans sa note : l'app le met à jour au lieu d'en créer
un doublon, et le coche quand le devoir est marqué fait dans PRONOTE.

## Accès sécurisé

`sudo serveur/installer.sh` installe la partie mini-PC. L'accès à distance reste fermé par défaut.

- **Autoriser un iPhone** : `sudo mon-pronote code`, puis Réglages › Accès sécurisé dans l'app, sur le Wi-Fi de la
  maison. Le code sert une seule fois et ne circule pas : chaque côté prouve à l'autre qu'il le connaît.
- **Clé** : créée dans la Secure Enclave de l'iPhone, elle ne peut pas en sortir.
- **Chiffrement** : chaque demande et chaque réponse sont chiffrées de bout en bout (ECDH P-256, HKDF-SHA256,
  AES-256-GCM), datées et utilisables une seule fois. Tout le reste reçoit un 404 vide.
- **Isolement** : la passerelle n'a aucun accès réseau et ne voit que les fichiers à servir. Claude n'a aucun outil.
- **À distance** : `sudo mon-pronote ouvrir` passe par Tailscale Funnel, sans VPN sur l'iPhone ni port ouvert sur la
  box. `sudo mon-pronote couper` referme, `sudo mon-pronote revoquer NOM` retire un appareil.
