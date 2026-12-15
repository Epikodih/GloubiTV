# Format des thèmes

Un thème change tout l'aspect de l'app TV : couleurs, police, tailles,
formes, focus et disposition de l'accueil. Il s'applique à chaud et reste
attaché au profil (menu du profil → Thème). Fonctionnement interne :
[Extensions et thèmes](../technique/extensions-et-themes.md#thèmes).

## Dossier

```text
themes/<id>/
├── theme.json
├── fonts/        # polices TTF ou OTF + leur licence (ex. OFL.txt)
└── assets/       # images : mascotte facultative (PNG)
```

- `<id>` (nom du dossier) : lettres, chiffres, `-`, `_` ; 64 caractères au
  plus. C'est lui qui identifie le thème (le champ `id` du fichier est
  remplacé par le nom du dossier).
- Le dossier des thèmes se règle dans `epikodi.toml`
  (`library.themes_dir`, `themes` par défaut). Un nouveau dossier apparaît
  sur la TV sans redémarrer.
- Seuls `fonts/` et `assets/` sont servis aux apps.

## `theme.json`

```json
{
  "name": "Gloubi Pop",
  "version": "1.0.0",
  "author": "Équipe GloubiTV",
  "description": "Prune et orangé, police ronde Fredoka…",
  "colors": {
    "background": "#1A1026",
    "surface": "#271838",
    "surface_high": "#352149",
    "primary": "#FF8A3D",
    "on_primary": "#1A1026",
    "accent": "#FFD166",
    "text": "#FFF6EC",
    "text_muted": "#D9C7E6",
    "error": "#FF9B9B",
    "focus": "#FFD166"
  },
  "typography": {
    "font_family": "Fredoka",
    "fonts": [{ "family": "Fredoka", "file": "fonts/Fredoka.ttf" }],
    "scale": 1.05,
    "heading_weight": 600,
    "display_letter_spacing": 2
  },
  "shape": { "radius": 24, "focus_width": 5 },
  "home": {
    "layout": "hero",
    "widgets": "bottom",
    "rows": ["series", "movie", "podcast", "artist"],
    "poster_scale": 1.1,
    "show_mascot": true
  }
}
```

### `colors` (obligatoire, `#RRGGBB`)

| Clé | Utilisée pour |
|---|---|
| `background` | fond des écrans |
| `surface` | cartes, panneaux, menus |
| `surface_high` | éléments en relief (puces, champs, cartes au focus) |
| `primary` | boutons principaux, éléments actifs, progression |
| `on_primary` | texte et icônes posés sur `primary` |
| `accent` | seconde couleur de marque : dégradés, halos, avatars |
| `text` | texte principal |
| `text_muted` | texte secondaire (descriptions, sous-titres) |
| `error` | erreurs, extension plantée |
| `focus` | contour de l'élément sélectionné à la télécommande |

### `typography`

| Clé | Valeurs | Défaut |
|---|---|---|
| `font_family` | une famille déclarée dans `fonts` ; absent : police du système | — |
| `fonts` | `[{family, file}]`, fichiers `fonts/*.ttf` ou `fonts/*.otf` | `[]` |
| `scale` | multiplie toutes les tailles de texte, 0,9 à 1,4 | 1,0 |
| `heading_weight` | graisse des titres, 100 à 900 par centaines | 700 |
| `display_letter_spacing` | espacement des lettres du grand titre, −2 à 16 | 8 |

Une police d'une seule famille « variable » (comme Outfit ou Fredoka) suffit
pour toutes les graisses. Joignez sa licence (OFL ou équivalent libre).

### `shape`

| Clé | Valeurs | Défaut |
|---|---|---|
| `radius` | rayon des coins des cartes, 0 à 40 (les petits et grands rayons en découlent) | 12 |
| `focus_width` | épaisseur du contour de focus, 3 à 8 | 4 |

### `home` : disposition de l'accueil

| Clé | Valeurs | Défaut |
|---|---|---|
| `layout` | `rows` : rangées d'affiches ; `hero` : grande affiche « À la une », puis les rangées | `rows` |
| `widgets` | place des widgets des extensions : `top`, `bottom`, `hidden` | `top` |
| `rows` | ordre des rangées : `movie`, `series`, `artist`, `podcast` (au moins une) | les quatre |
| `poster_scale` | taille des affiches, 0,8 à 1,3 | 1,0 |
| `show_mascot` | Gloubi sur la grande affiche | `false` |

### `mascot` (facultatif)

`"mascot": "assets/ma-mascotte.png"` remplace Gloubi par une image du thème
sur la grande affiche. Sans ce champ, `show_mascot` affiche Gloubi animé
(arrivée, coucou, puis respiration ; image fixe si les animations sont
réduites).

## Validation

Le cœur refuse un thème invalide (il n'apparaît pas dans la liste et le
journal donne la raison). En particulier, **les contrastes doivent
respecter WCAG 2.2 AA** :

| Paire | Minimum |
|---|---|
| `text` sur `background`, `surface`, `surface_high` | 4,5:1 |
| `text_muted` sur `background`, `surface` | 4,5:1 |
| `error` sur `background` | 4,5:1 |
| `on_primary` sur `primary` (libellés de boutons, gros et gras) | 3:1 |
| `focus` sur `background` | 3:1 |

Vérifier un thème : lancez le cœur (`just core`) puis
`GET /api/themes/<id>`. Un thème refusé n'est pas listé et le journal du
cœur affiche `thème refusé : <raison>` (par exemple
`contraste text_muted / surface = 3.80:1, 4.5:1 au minimum`). Les thèmes
livrés sont vérifiés en CI (`crates/api/tests/extensions.rs`).

## Thèmes livrés

| Dossier | Nom | Police | Accueil |
|---|---|---|---|
| `themes/default` | Nuit | Outfit | rangées, widgets en haut |
| `themes/alternative` | Gloubi Pop | Fredoka | grande affiche, widgets en bas, Gloubi animé |
