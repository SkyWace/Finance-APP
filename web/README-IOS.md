# FinanceApp sur iPhone et iPad

C'est la version web (mêmes écrans, mêmes calculs), adaptée au tactile et utilisable hors
connexion. Deux façons de l'installer :

| | Depuis Safari | Application iOS |
|---|---|---|
| Il faut | une adresse `https://` où le site est en ligne | un Mac avec Xcode 26, ou un outil de signature |
| Coût | gratuit | gratuit (à renouveler tous les 7 jours) ou compte développeur Apple (99 $ par an) |
| Icône, plein écran, hors connexion | oui | oui |
| Copie de secours chiffrée automatique dans Fichiers | non | oui |
| Montants floutés dans le sélecteur d'applications | non | oui |

iOS 16.4 ou plus récent. **Pour un usage sans entretien et sans payer Apple, choisissez Safari.**

## Depuis Safari

1. Mettre le site en ligne, une seule fois : sur GitHub, *Settings → Pages → Source :
   GitHub Actions*, puis *Actions → Mise en ligne du site → Run workflow*. (Ou tout autre
   hébergeur : voir [README-WEB.md](README-WEB.md).) L'adresse est publique, mais le site ne
   contient que le programme, jamais vos données.
2. Sur l'iPhone ou l'iPad, ouvrir l'adresse dans **Safari** → bouton *Partager* → **Sur
   l'écran d'accueil**.
3. Ouvrir FinanceApp **depuis cette icône**, et créer ou importer le profil là : iOS sépare
   les données de l'icône de celles de Safari.

Relancer *Mise en ligne du site* suffit pour publier une nouvelle version ; les données restent.
Supprimer l'icône efface les données : faites d'abord une sauvegarde.

## Application iOS, avec un Mac

```bash
cd web
npm ci
npm run ios:open
```

Dans Xcode : *App → Signing & Capabilities* → choisir votre équipe (votre identifiant Apple
suffit ; changer le *Bundle Identifier* s'il est déjà pris), brancher l'appareil, puis ▶. Sur
l'appareil, accepter le profil : *Réglages → Général → VPN et gestion de l'appareil*.

Avec un identifiant gratuit, l'application cesse de s'ouvrir après 7 jours : relancer ▶ la
réactive, les données sont conservées. Avec un compte développeur, elle dure un an, ou se
distribue par TestFlight.

Sans Mac : *Actions → Application iOS* → artefact `FinanceApp-non-signee.ipa`, à signer et à
installer avec un outil tiers (AltStore, Sideloadly…). Même limite de 7 jours.

## Ses données sur l'iPhone et l'iPad

- **Reprendre celles de l'ordinateur** : application desktop, *Paramètres → Sauvegardes →
  Exporter pour la version web…*, déposer le fichier dans iCloud Drive, puis sur l'appareil
  *Importer une sauvegarde…*.
- **D'un appareil à l'autre** : *Paramètres → Enregistrer une sauvegarde chiffrée…* → AirDrop
  ou Fichiers, puis *Importer une sauvegarde…* sur l'autre. **Il n'y a pas de synchronisation** :
  chaque appareil a sa copie. Un profil déjà présent n'est jamais remplacé (le supprimer d'abord).
- **Copie de secours** (application iOS) : tenue à jour à chaque modification dans *Fichiers →
  Sur mon iPhone / iPad → FinanceApp*, chiffrée. Reprise toute seule si iOS efface le stockage.
  Supprimer l'application la supprime aussi.

## Pour développer

`web/ios` est un projet [Capacitor](https://capacitorjs.com) ; tout ce qui dépend de
l'appareil est dans `src/platform.ts` et `src/store/mirror.ts`. Après toute modification du
site : `npm run ios:sync`. Le workflow *Application iOS* compile et joue le parcours
`ios/essai/parcours.yaml` dans des simulateurs iPhone et iPad.
