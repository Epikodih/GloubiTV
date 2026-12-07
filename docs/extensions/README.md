# Écrire une extension

Ce guide montre comment créer, tester et installer une extension. Le
fonctionnement interne (isolation, supervision, permissions) est décrit dans
[Extensions et thèmes](../technique/extensions-et-themes.md). Pour créer un
thème : [themes.md](themes.md).

## Prérequis

```bash
rustup target add wasm32-unknown-unknown
```

Les extensions vivent dans le workspace `extensions/` (séparé de celui du
cœur) :

```text
extensions/
├── sdk/          # epikodi-sdk : ABI, appels à l'hôte, faux hôte pour les tests
├── archive/      # source   : Internet Archive
├── omdb/         # metadata : OMDb
├── sleeptimer/   # widget   : minuteur de veille
└── tests/        # crash, loop, memory, sneaky (preuves d'isolation, non livrées)
```

## 1. Le manifeste

`manifest.toml`, à la racine du dossier de l'extension :

```toml
id = "tv.exemple.bonjour"        # unique ; lettres, chiffres, . - _
name = "Bonjour"
version = "1.0.0"                # x.y.z ; une mise à jour doit être plus récente
author = "Moi"
description = "Dit bonjour sur l'accueil."
type = "widget"                  # source | metadata | widget
api_version = 1                  # version de l'API hôte attendue
entry = "extension.wasm"         # facultatif (valeur par défaut)
permissions = ["ui.home", "storage"]
# domains = ["exemple.org"]      # obligatoire avec "network" (sous-domaines compris)
# media_kinds = ["movie"]        # extensions metadata

[[setting]]
key = "prenom"
label = "Prénom affiché"
type = "text"                    # text | secret | bool | number | choice
default = ""

[[setting]]
key = "style"
label = "Style"
type = "choice"
options = ["sobre", "joyeux"]
default = "joyeux"
```

Demandez **le minimum** de permissions : l'utilisateur les voit toutes
avant d'installer. Liste et effets : [Permissions](../technique/extensions-et-themes.md#permissions).

## 2. Le code

`Cargo.toml` :

```toml
[package]
name = "ext-bonjour"
version = "1.0.0"
edition = "2021"

[lib]
crate-type = ["cdylib", "rlib"]

[dependencies]
epikodi-sdk.workspace = true
serde_json.workspace = true
```

Ajoutez le dossier aux `members` de `extensions/Cargo.toml`.

`src/lib.rs` :

```rust
use epikodi_sdk::{export_extension, host, json, Extension, Value};

#[derive(Default)]
struct Bonjour;

impl Extension for Bonjour {
    fn call(&mut self, function: &str, input: Value) -> Result<Value, String> {
        match function {
            "render_widget" => {
                let prenom = host::setting_str("prenom");
                let vues: u64 = host::storage_get("vues").unwrap_or(0) + 1;
                host::storage_set("vues", vues)?;
                Ok(json!({
                    "icon": "star",
                    "title": "Bonjour",
                    "primary": format!("Bonjour {prenom} !"),
                    "secondary": format!("Affiché {vues} fois"),
                    "actions": [{ "id": "reset", "label": "Remettre à zéro" }],
                }))
            }
            "on_action" if input["action"] == "reset" => {
                host::storage_set("vues", 0)?;
                host::widget_refresh();
                Ok(Value::Null)
            }
            f => Err(epikodi_sdk::unknown(f)),
        }
    }
}

export_extension!(Bonjour);
```

Règles :

- **Jamais de boucle d'attente** : pour agir plus tard, `host::schedule(ms)`
  puis répondre à `on_timer`. Un calcul trop long est coupé (carburant) et
  l'extension est arrêtée.
- Renvoyer `Err("message")` pour une erreur attendue (clé d'API absente,
  réseau coupé) : le message est montré à l'utilisateur. Trois échecs de
  suite arrêtent l'extension.
- Tout l'état durable passe par `storage` : l'instance peut être recréée à
  tout moment (mise à jour, réactivation).

### Fonctions à implémenter selon le type

| Type | Fonctions | Entrée → sortie |
|---|---|---|
| `source` | `list_items` | `{path, page}` → `{items: [{id, kind: "folder"\|"movie", title, year?, thumbnail?}], has_more}` |
| | `search` | `{query, page}` → même forme |
| | `get_item` | `{id}` → `{id, kind, title, year, overview, duration_s, thumbnail, license, playable}` |
| | `resolve_stream` | `{id}` → `{url, title}` (URL `https` d'un domaine déclaré) |
| `metadata` | `details` | `{media}` → `{ratings: [{source, label, display, score_100}], awards?, box_office?, certification?}` |
| | `search` / `fetch` | correction manuelle : candidats, puis fiche complète |
| `widget` | `render_widget` | → carte `{icon, title, primary, secondary?, progress?, actions?, accessible_label?}` |
| tous | `on_action` | `{action}` : bouton d'un widget ou d'une notification |
| tous | `on_timer` | rappel demandé avec `schedule` |
| `playback.events` | `on_event` | `{type, media, position_s, duration_s}` (`media.kind` : `movie`, `episode`, `track`… ou `stream` hors médiathèque) ; à `playback.ended`, `{"prevent_default": true}` empêche d'enchaîner |

Icônes de carte (`icon`) : `timer`, `bedtime`, `weather`, `music`, `movie`,
`info`, `star` ; une autre valeur affiche la pièce de puzzle.

Les trois extensions livrées documentent leurs entrées / sorties en tête
de `src/lib.rs` : partez de celle du même type.

### Appels à l'hôte (`epikodi_sdk::host`)

| Fonction | Permission |
|---|---|
| `http_get(url)`, `http_get_json(url)` | `network` (domaines déclarés, pas de réseau local) |
| `library_search(query, limit)`, `library_get(id)` | `library.read` |
| `playback(action)`, `set_volume(level)` | `playback.control` |
| `playback_state()` | `playback.events` |
| `storage_get(key)`, `storage_set(key, value)` | `storage` (2 Mo) |
| `widget_refresh()` | `ui.home` |
| `settings()`, `setting_str(key)` | aucune |
| `now_ms()`, `schedule(ms)`, `log(level, msg)` | aucune |
| `notify(level, text, actions)` | aucune (6 par minute) |

## 3. Tester

Hors WebAssembly, `cargo test` utilise un faux hôte :

```rust
#[test]
fn widget() {
    epikodi_sdk::mock::set_host(|call| match call["call"].as_str() {
        Some("settings_get") => Ok(json!({ "prenom": "Camille" })),
        Some("storage_get") => Ok(Value::Null),
        Some("storage_set") => Ok(Value::Null),
        c => Err(format!("inattendu : {c:?}")),
    });
    let out = Bonjour.call("render_widget", Value::Null).unwrap();
    assert_eq!(out["primary"], "Bonjour Camille !");
}
```

```bash
cd extensions && cargo test
```

Puis dans le vrai moteur, avec ses limites : ajoutez un cas à
`crates/extensions/tests/bundled.rs`.

## 4. Compiler

```bash
just extensions
```

compile toutes les extensions (`scripts/build-extensions.sh`) et copie
chaque module en `extension.wasm` à côté de son manifeste. Ajoutez la
vôtre à la liste du script.

## 5. Installer

- **Catalogue** : un dossier de `extensions/` (réglage
  `library.extensions_catalog`) apparaît dans « Disponibles » sur la TV.
- **Fichier** : TV → menu du profil → Extensions → « Depuis un fichier… »,
  puis choisir le dossier ou le `.zip` (contenant `manifest.toml` et
  `extension.wasm`).

La TV montre les permissions et les domaines ; après acceptation,
l'extension démarre tout de suite. Pour publier une nouvelle version,
augmentez `version` et utilisez « Mettre à jour » ; une nouvelle
permission doit être acceptée à nouveau.

## Dépannage

| Symptôme | Cause probable |
|---|---|
| statut « Plantée », « bloquée (trop de calculs) » | boucle ou calcul trop long : utilisez `schedule` |
| « bloquée (délai dépassé) » | appel de plus de 20 s (réseau lent ?) |
| « mémoire » | plus de 64 Mo : traitez les données par morceaux |
| `permission refusée : network` | domaine absent de `domains`, adresse locale, ou permission non accordée |
| « 3 échecs consécutifs » | erreurs répétées : regardez le message, puis réactivez |
| installation refusée | `api_version` trop récente, `id` invalide, version pas plus récente |
