# FinanceApp pour iPhone et iPad

Application native en Swift (SwiftUI), iOS 17 ou plus récent. Aucune dépendance tierce.
Tout est calculé et chiffré sur l'appareil ; la seule connexion possible, facultative, lit la copie
déposée par l'ordinateur dans votre dépôt GitHub privé.

## Installer

**Avec un Mac** (Xcode 26) : ouvrir `ios/FinanceApp.xcodeproj` → *FinanceApp → Signing &
Capabilities* → choisir son équipe (un identifiant Apple suffit ; changer le *Bundle Identifier*
s'il est déjà pris) → brancher l'appareil → ▶. Sur l'appareil, activer *Réglages →
Confidentialité et sécurité → Mode développeur*, puis accepter le profil dans *Général → VPN et
gestion de l'appareil*.

**Sans Mac** : sur GitHub, *Actions → Application iOS* → dernier essai réussi → artefact
`FinanceApp-non-signee.ipa`, à signer et installer avec un outil tiers (Sideloadly, AltStore…).

Avec un identifiant Apple gratuit, l'application cesse de s'ouvrir après 7 jours ; la réinstaller
par-dessus la réactive sans perdre les données. Avec un compte développeur (99 $ par an), elle dure
un an, ou se distribue par TestFlight.

## Ses données

- **Depuis l'ordinateur, par GitHub** : sur l'ordinateur, *Paramètres → Sauvegarde sur GitHub →
  Activer pour iPhone / iPad…* (mot de passe au choix) ; sur l'appareil, *Récupérer depuis GitHub…*
  avec le dépôt et un jeton *Contents : Read-only*. Ensuite, *Paramètres → Mettre à jour depuis
  GitHub* reprend la dernière version, après confirmation : elle remplace ce qui a été saisi sur
  l'appareil. L'application n'écrit jamais dans le dépôt.
- **Depuis l'ordinateur, par fichier** : *Paramètres → Sauvegardes → Exporter pour la version web…*, déposer le
  fichier dans iCloud Drive, puis *Importer une sauvegarde…* sur l'appareil.
- **Vers l'ordinateur ou un autre appareil** : *Paramètres → Enregistrer une sauvegarde chiffrée…*.
- **Pas de synchronisation** : chaque appareil a sa copie. Un profil déjà présent n'est jamais
  remplacé par un import (le supprimer d'abord).
- Supprimer l'application efface ses données : faire une sauvegarde avant.

## Sécurité

Même coffre que le site ([README-WEB.md](../web/README-WEB.md#sécurité)) : AES-256-GCM, clé dérivée
du mot de passe par PBKDF2-SHA-256 (600 000 itérations), avec CryptoKit et CommonCrypto. En plus :
fichiers illisibles quand l'appareil est verrouillé, montants floutés dans le sélecteur
d'applications, verrouillage après inactivité. Le jeton GitHub reste dans le trousseau de l'appareil
et n'est envoyé qu'à `api.github.com`.

## Pour développer

| Dossier | Contenu |
|---|---|
| `FinanceCore` | calculs, format des données, chiffrement ; sans interface |
| `FinanceApp` | écrans SwiftUI et stockage (`Store.swift`) |
| `FinanceAppUITests` | parcours complet dans un simulateur |

`swift test --package-path ios/FinanceCore` (Mac ou Linux) compare les résultats aux fichiers de
référence du site et du desktop. Une règle de calcul modifiée d'un côté doit l'être partout :
Java, `web/src/domain`, `FinanceCore`.
