# EpiKodi

Media center : un serveur Rust (le cœur), une app TV (Flutter desktop) et
une télécommande sur téléphone Android (Flutter). Organisation du code :
[ARCHITECTURE.md](ARCHITECTURE.md).

## Prérequis

- **Rust** : [rustup](https://rustup.rs) (la version est fixée par
  `rust-toolchain.toml`, installée toute seule).
- **just** : `cargo install just` (ou `winget install Casey.Just`).
- **Flutter** à la version de la CI (3.44.6) : `just setup` l'installe via fvm.
- **Téléphone Android** pour la télécommande, en mode développeur avec le
  débogage USB activé.

Toutes les commandes se lancent depuis la racine du dépôt. Chaque commande
`just` a son équivalent sans `just`, indiqué à côté.

## Lancer le media center

Dans l'ordre, chacun dans son propre terminal.

### 1. Le serveur

```bash
just core                      # ou : cargo run -p epikodi-core
```

Il écoute sur le port `7878` (réglages : `epikodi.toml`, données dans
`data/`). Clé TMDB facultative pour les affiches : voir `.env.example`.

Le téléphone doit pouvoir joindre le PC : même Wi-Fi, et sous Windows le
port ouvert dans le pare-feu (une fois, dans un PowerShell administrateur) :

```powershell
New-NetFirewallRule -DisplayName "EpiKodi 7878" -Direction Inbound -Protocol TCP -LocalPort 7878 -Action Allow
```

### 2. L'app TV

```bash
just tv                        # Windows ; ou : just tv macos / just tv linux
# sans just : cd apps/tv && flutter run -d windows
```

Elle se connecte au serveur sur le même PC et affiche un code et un QR code.

**Sans téléphone**, tout se fait au clavier : `Entrée` sur l'écran d'appairage
(« Continuer sans téléphone ») mène directement à « Qui regarde ? ».

| Touche | Effet |
|---|---|
| Flèches ou `Z` `Q` `S` `D` | se déplacer, partout dans l'app |
| `Entrée` | valider ; dans la recherche : aller au premier résultat |
| `Échap` ou `Retour arrière` | retour, jusqu'à l'accueil de la médiathèque, où il propose de quitter l'app ; pour changer de profil : menu du profil (`Retour arrière` efface dans un champ de texte) |
| `Espace` | lecture / pause (aussi musique dans la barre) |
| `←` `→` contrôles masqués, ou sur la timeline du lecteur | reculer / avancer de 10 s, 5 s pour la musique (`↑` depuis les boutons pour y aller, encore `↑` : masquer les contrôles) |
| `+` `-` | volume, partout pendant une lecture |
| `M` | couper / remettre le son |
| `N` `P` | suivant / précédent |
| `B` | aller à la barre de musique et en revenir (`↓` en bas de la page y va aussi, `↑` en revient ; dans la barre, `↓` va à sa timeline, où `←` `→` avancent de 5 s) |
| `L` | file d'attente (aussi dans le menu du profil, le lecteur et la barre de musique) : `↑` pour l'historique, `→` pour retirer |
| `F11` | plein écran ; `Ctrl+Q`, l'icône en bas à gauche (`↓` tout en bas du menu de gauche), « Quitter » (menu du profil) ou `Échap` sur l'accueil ou « Qui regarde ? » : fermer l'app |

Avec `flutter run --release`, le terminal ne voit pas l'app se fermer : appuyer
sur `q` dans le terminal pour rendre la main.

### 3. La télécommande sur le téléphone

**Le plus simple : la télécommande web**, sans rien installer sur le
téléphone. Construisez-la une fois (puis après chaque changement de
`apps/remote`) :

```bash
just remote-web
```

Le cœur la sert sur `http://<ip-du-pc>:7878/remote/` (redémarrez-le après le
build). Sur le téléphone, **scannez le QR code de la TV avec l'appareil
photo** : le navigateur s'ouvre sur la télécommande, déjà appairée. Ajoutez-la
à l'écran d'accueil pour la retrouver comme une app. Le téléphone doit être
sur le même Wi-Fi que le PC.

**Ou l'app Android**, branchez le téléphone en USB (débogage USB autorisé), vérifiez qu'il est vu :

```bash
flutter devices
```

Puis :

```bash
just remote                    # ou : cd apps/remote && flutter run
```

Si Flutter demande quel appareil utiliser (PC, navigateur, téléphone…),
donnez l'id du téléphone vu par `flutter devices` :
`cd apps/remote && flutter run -d <id>`.

Pour garder l'app sur le téléphone sans câble ni mode debug (plus rapide) :

```bash
cd apps/remote && flutter run --release
# ou, sans lancer : flutter build apk --release
# puis : flutter install   (APK : build/app/outputs/flutter-apk/app-release.apk)
```

Sur le téléphone : **scannez le QR code** affiché par la TV. Il contient
l'adresse du serveur et le code, l'appairage est automatique. Si l'IP du PC
change, rescannez simplement le QR.

Sans téléphone, une télécommande simulée en ligne de commande :
`just telecommande aide`.

## Comptes et codes PIN

- Le **premier compte** se crée librement. Ensuite, créer un compte adulte
  (sans restriction) ou supprimer un compte demande le **PIN d'un adulte**
  existant : un enfant ne peut pas se créer un compte adulte.
- Les comptes enfants n'ont pas de PIN. L'**invité** voit seulement les
  contenus les plus restreints, mais peut régler les dossiers à scanner.
- **PIN oublié** : sur la machine du serveur, depuis la racine du dépôt.

  ```bash
  cargo run -p epikodi-core -- reset-pin Marc     # le PIN d'un compte
  cargo run -p epikodi-core -- reset-pin --all    # le PIN de tous les comptes
  ```

  Seul le PIN est effacé (favoris et reprises gardés). Au prochain choix du
  compte, la TV demande d'en choisir un nouveau : faites-le tout de suite.

## Tests

```bash
just test                      # tout (Rust + Flutter), comme la CI
just test-rust                 # ou test-tv, test-remote, test-flutter
just lint                      # fmt, clippy, flutter analyze
```

## Pour aller plus loin

- [docs/dev/backend.md](docs/dev/backend.md) : le serveur en détail, essayer
  l'API à la main, WSL2.
- [docs/dev/protocol.md](docs/dev/protocol.md) : toutes les routes et
  événements.
- [fixtures/README.md](fixtures/README.md) : le contrat entre le serveur et
  les apps.
- [docs/dev/ci.md](docs/dev/ci.md) : la CI et la version de Flutter.
