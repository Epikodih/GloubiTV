# Journal des décisions d'architecture (ADR)

Chaque décision structurante est consignée dans un fichier `NNNN-titre.md` : contexte, options, choix retenu, conséquences. Une décision acceptée n'est jamais réécrite : si elle change, on crée un nouvel ADR qui la remplace.

| N° | Décision | Statut |
|---|---|---|
| [0001](0001-moteur-de-lecture.md) | Moteur de lecture de l'app TV : media_kit (libmpv) | accepté |
| [0002](0002-lecture-pilotee-par-le-coeur.md) | Lecture pilotée par le cœur (`player.command`), sans route de flux | accepté |
| [0003](0003-moteur-extensions-wasmi.md) | Moteur des extensions : WebAssembly interprété par wasmi | accepté |

## Modèle

```markdown
# ADR NNNN : titre

- **Statut** : proposé | accepté | remplacé par NNNN
- **Date** : AAAA-MM-JJ
- **Issue** : #

## Contexte
## Options étudiées
## Décision
## Conséquences
```
