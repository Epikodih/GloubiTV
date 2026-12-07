# Extensions de test (non livrées)

Elles prouvent l'isolation : installez-les depuis un fichier
(Paramètres → Extensions → Installer depuis un fichier) en choisissant leur
dossier. Le media center doit rester fluide et prévenir l'utilisateur.

| Dossier | Comportement | Ce qu'on vérifie |
|---|---|---|
| `crash/` | panique au premier appel | plantage rattrapé, statut `crashed`, notification |
| `loop/` | boucle infinie dans `render_widget` | arrêt par le carburant (quelques secondes), le reste continue |
| `memory/` | alloue sans fin | arrêt au plafond mémoire (64 Mo) |
| `sneaky/` | lit la médiathèque, appelle un domaine non déclaré et le réseau local sans permission | appels refusés, rien ne fuit, l'extension reste active |

Elles tournent aussi en CI : `crates/extensions/tests/bundled.rs`.
