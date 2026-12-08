# ADR 0003 : moteur des extensions, WebAssembly interprété par wasmi

- **Statut** : accepté
- **Date** : 2026-12-05
- **Issue** : Extensions et thèmes

## Contexte

Le media center doit exécuter du code tiers (extensions source, metadata,
widget) installé à chaud depuis la TV. Ce code ne doit jamais pouvoir faire
tomber le cœur, le bloquer, épuiser sa mémoire ni accéder à ce que
l'utilisateur n'a pas accepté (fichiers, réseau local, médiathèque). Le
format, les permissions et le superviseur existaient déjà
(`ExtensionRuntime`) ; il restait à choisir le moteur qui exécute le code.

Contraintes : Windows, macOS et Linux ; build et CI sans dépendance
système ; arrêt garanti d'une boucle infinie ; une extension doit pouvoir
être écrite simplement (Rust aujourd'hui, d'autres langages plus tard).

## Options étudiées

| Option | Pour | Contre |
|---|---|---|
| Scripts (Lua, JavaScript embarqué) | simple à écrire | isolation à construire soi-même ; arrêt d'une boucle et plafond mémoire délicats ; un moteur JS pèse lourd |
| Processus séparé par extension | isolation par le système | coûteux (un processus par extension), IPC à écrire, sandbox différente sur chaque OS |
| WebAssembly avec **wasmtime** (compilation JIT) | rapide ; carburant et plafonds mémoire | dépendance lourde (Cranelift), build long, JIT refusé sur certaines plateformes |
| **WebAssembly avec wasmi** (interpréteur) | pur Rust, léger, portable ; carburant (instructions comptées) et plafonds mémoire ; aucune capacité sans import explicite | plus lent qu'un JIT |

## Décision

Les extensions sont des modules **WebAssembly** (`wasm32-unknown-unknown`)
exécutés par **wasmi** :

- le module n'importe que deux fonctions (`host_call`, `host_result`) ; pas
  de WASI : sans permission, il ne peut rien faire hors de sa mémoire ;
- les échanges sont en JSON (ABI v1, `crates/extensions/src/wasm.rs`),
  simples à produire dans n'importe quel langage qui compile en WASM ;
- chaque appel reçoit un budget d'instructions (carburant) : une boucle
  infinie s'arrête d'elle-même, le fil est libéré ;
- la mémoire linéaire est plafonnée (64 Mo) ;
- un SDK Rust (`extensions/sdk`) cache l'ABI.

## Conséquences

- Le moteur est déterministe et testable en CI sans réseau : les extensions
  de test (`crash`, `loop`, `memory`, `sneaky`) prouvent l'isolation.
- Un interpréteur est plus lent qu'un JIT : les extensions doivent rester
  légères (requêtes, petit calcul, JSON), ce qui est leur rôle. En debug,
  wasmi est compilé optimisé (`[profile.dev.package.wasmi]`) pour que le
  carburant soit consommé à vitesse réelle.
- L'ABI JSON est versionnée (`api_version`, `HOST_API_VERSION`) : une
  extension qui attend une version plus récente est refusée.
- Si un jour la performance l'exige, wasmtime peut remplacer wasmi derrière
  le même trait `ExtensionRuntime`, sans changer les extensions.
