# Devoirs

App iPhone / iPad (iOS 26, design Liquid Glass) qui affiche les devoirs PRONOTE analysés par le mini-PC :
temps estimé, résumé, brouillon expliqué préparé par Claude, synchronisation automatique dans **Rappels**
et widgets (écran d'accueil et écran verrouillé).

Les données viennent du mini-PC de la maison (`http://192.168.10.100:8790/api/devoirs.json`) : elles se
mettent à jour sur le Wi-Fi de la maison ; ailleurs, l'app et les widgets gardent la dernière version.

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
| `serveur/` | Export PRONOTE (notes, cours, absences) et serveurs locaux protégés par un code d'accès (données, et questions à Claude) |
| `Widget/` | Widgets WidgetKit : petit, moyen, grand, écran verrouillé |
| `Shared/` | Modèle de données et lecture de l'API du mini-PC |
| `project.yml` | Projet Xcode généré par XcodeGen |
| `.github/workflows/build.yml` | Compilation sur un Mac GitHub et publication de l'IPA non signée |

Chaque rappel porte l'identifiant `#DEV-xxxxxxxx` dans sa note : l'app le met à jour au lieu d'en créer
un doublon, et le coche quand le devoir est marqué fait dans PRONOTE.
