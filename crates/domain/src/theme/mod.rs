//! Thèmes : couleurs, typographie et disposition de l'accueil, déclarés
//! dans `themes/<id>/theme.json`. Un thème est purement déclaratif (aucun
//! code) ; le cœur le valide avant de le proposer : un thème illisible
//! (contraste insuffisant, texte trop petit) est refusé.

use serde::{Deserialize, Serialize};

use crate::{DomainError, DomainResult};

/// Contraste minimal du texte (WCAG 2.2 AA, texte courant).
pub const MIN_CONTRAST: f64 = 4.5;
/// Contraste minimal du contour de focus et des éléments d'interface.
pub const MIN_UI_CONTRAST: f64 = 3.0;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Theme {
    #[serde(default)]
    pub id: String,
    pub name: String,
    #[serde(default = "one")]
    pub version: String,
    #[serde(default)]
    pub author: String,
    #[serde(default)]
    pub description: String,
    pub colors: ThemeColors,
    #[serde(default)]
    pub typography: Typography,
    #[serde(default)]
    pub shape: Shape,
    #[serde(default)]
    pub home: HomeLayout,
    /// Image de la mascotte (`assets/…`), affichée sur l'accueil.
    #[serde(default)]
    pub mascot: Option<String>,
}

fn one() -> String {
    "1.0.0".into()
}

/// Couleurs `#RRGGBB`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ThemeColors {
    pub background: String,
    pub surface: String,
    pub surface_high: String,
    pub primary: String,
    pub on_primary: String,
    /// Deuxième couleur de marque (dégradés, halos).
    pub accent: String,
    pub text: String,
    pub text_muted: String,
    pub error: String,
    /// Contour de focus (visible à 3 mètres).
    pub focus: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields, default)]
pub struct Typography {
    /// Famille principale ; `None` : police du système.
    pub font_family: Option<String>,
    /// Fichiers de police (`fonts/…`, TTF ou OTF, licence libre).
    pub fonts: Vec<FontFile>,
    /// Multiplie toutes les tailles de texte (0,9 à 1,4).
    pub scale: f64,
    /// Graisse des titres (100 à 900).
    pub heading_weight: u16,
    /// Espacement des lettres du grand titre.
    pub display_letter_spacing: f64,
}

impl Default for Typography {
    fn default() -> Self {
        Self {
            font_family: None,
            fonts: Vec::new(),
            scale: 1.0,
            heading_weight: 700,
            display_letter_spacing: 8.0,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct FontFile {
    pub family: String,
    pub file: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields, default)]
pub struct Shape {
    /// Rayon des coins des cartes (0 à 40).
    pub radius: f64,
    /// Épaisseur du contour de focus (3 à 8).
    pub focus_width: f64,
}

impl Default for Shape {
    fn default() -> Self {
        Self {
            radius: 12.0,
            focus_width: 4.0,
        }
    }
}

/// Disposition de l'écran d'accueil.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields, default)]
pub struct HomeLayout {
    /// `rows` : rangées d'affiches ; `hero` : grande affiche en tête, puis
    /// les rangées.
    pub layout: String,
    /// Place des widgets des extensions : `top`, `bottom` ou `hidden`.
    pub widgets: String,
    /// Ordre des rangées : `movie`, `series`, `artist`, `podcast`.
    pub rows: Vec<String>,
    /// Taille des affiches (0,8 à 1,3).
    pub poster_scale: f64,
    /// Afficher la mascotte sur l'accueil.
    pub show_mascot: bool,
}

impl Default for HomeLayout {
    fn default() -> Self {
        Self {
            layout: "rows".into(),
            widgets: "top".into(),
            rows: ["movie", "series", "artist", "podcast"]
                .map(String::from)
                .to_vec(),
            poster_scale: 1.0,
            show_mascot: false,
        }
    }
}

/// `#RRGGBB` → (r, g, b).
pub fn parse_hex(c: &str) -> Option<(u8, u8, u8)> {
    let hex = c.strip_prefix('#')?;
    if hex.len() != 6 || !hex.chars().all(|c| c.is_ascii_hexdigit()) {
        return None;
    }
    let v = u32::from_str_radix(hex, 16).ok()?;
    Some(((v >> 16) as u8, (v >> 8) as u8, v as u8))
}

fn luminance((r, g, b): (u8, u8, u8)) -> f64 {
    let ch = |c: u8| {
        let c = c as f64 / 255.0;
        if c <= 0.03928 {
            c / 12.92
        } else {
            ((c + 0.055) / 1.055).powf(2.4)
        }
    };
    0.2126 * ch(r) + 0.7152 * ch(g) + 0.0722 * ch(b)
}

/// Rapport de contraste WCAG entre deux couleurs (1 à 21).
pub fn contrast(a: &str, b: &str) -> Option<f64> {
    let (la, lb) = (luminance(parse_hex(a)?), luminance(parse_hex(b)?));
    let (hi, lo) = if la > lb { (la, lb) } else { (lb, la) };
    Some((hi + 0.05) / (lo + 0.05))
}

/// Chemin relatif sûr dans le dossier du thème (`fonts/x.ttf`).
pub fn safe_relative(path: &str, dir: &str) -> bool {
    path.starts_with(&format!("{dir}/"))
        && path.len() <= 200
        && !path
            .split('/')
            .any(|p| p.is_empty() || p == "." || p == "..")
        && path
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, '/' | '.' | '-' | '_'))
}

impl Theme {
    pub fn validate(&self) -> DomainResult<()> {
        let c = &self.colors;
        let all = [
            ("background", &c.background),
            ("surface", &c.surface),
            ("surface_high", &c.surface_high),
            ("primary", &c.primary),
            ("on_primary", &c.on_primary),
            ("accent", &c.accent),
            ("text", &c.text),
            ("text_muted", &c.text_muted),
            ("error", &c.error),
            ("focus", &c.focus),
        ];
        if let Some((k, _)) = all.iter().find(|(_, v)| parse_hex(v).is_none()) {
            return Err(DomainError::validation(
                "colors",
                format!("{k} : #RRGGBB attendu"),
            ));
        }
        let pairs = [
            ("text / background", &c.text, &c.background, MIN_CONTRAST),
            ("text / surface", &c.text, &c.surface, MIN_CONTRAST),
            (
                "text / surface_high",
                &c.text,
                &c.surface_high,
                MIN_CONTRAST,
            ),
            (
                "text_muted / background",
                &c.text_muted,
                &c.background,
                MIN_CONTRAST,
            ),
            (
                "text_muted / surface",
                &c.text_muted,
                &c.surface,
                MIN_CONTRAST,
            ),
            // Libellés de boutons : 24 px gras au minimum sur TV, donc
            // « grand texte » au sens WCAG (3:1).
            (
                "on_primary / primary",
                &c.on_primary,
                &c.primary,
                MIN_UI_CONTRAST,
            ),
            ("error / background", &c.error, &c.background, MIN_CONTRAST),
            (
                "focus / background",
                &c.focus,
                &c.background,
                MIN_UI_CONTRAST,
            ),
        ];
        for (name, fg, bg, min) in pairs {
            let ratio = contrast(fg, bg).unwrap_or(0.0);
            if ratio < min {
                return Err(DomainError::validation(
                    "colors",
                    format!("contraste {name} = {ratio:.2}:1, {min}:1 au minimum"),
                ));
            }
        }
        let t = &self.typography;
        if !(0.9..=1.4).contains(&t.scale) {
            return Err(DomainError::validation(
                "typography.scale",
                "entre 0,9 et 1,4",
            ));
        }
        if !(100..=900).contains(&t.heading_weight) || !t.heading_weight.is_multiple_of(100) {
            return Err(DomainError::validation(
                "typography.heading_weight",
                "100 à 900",
            ));
        }
        if !(-2.0..=16.0).contains(&t.display_letter_spacing) {
            return Err(DomainError::validation(
                "typography.display_letter_spacing",
                "-2 à 16",
            ));
        }
        if let Some(f) = t.fonts.iter().find(|f| {
            !safe_relative(&f.file, "fonts")
                || !(f.file.ends_with(".ttf") || f.file.ends_with(".otf"))
                || f.family.trim().is_empty()
                || f.family.len() > 64
        }) {
            return Err(DomainError::validation(
                "typography.fonts",
                format!("« {} » : fichier fonts/*.ttf ou .otf attendu", f.file),
            ));
        }
        if let Some(fam) = &t.font_family {
            if !t.fonts.iter().any(|f| &f.family == fam) {
                return Err(DomainError::validation(
                    "typography.font_family",
                    "famille absente de « fonts »",
                ));
            }
        }
        if !(0.0..=40.0).contains(&self.shape.radius)
            || !(3.0..=8.0).contains(&self.shape.focus_width)
        {
            return Err(DomainError::validation(
                "shape",
                "radius 0 à 40, focus_width 3 à 8",
            ));
        }
        let h = &self.home;
        if !matches!(h.layout.as_str(), "rows" | "hero") {
            return Err(DomainError::validation("home.layout", "rows ou hero"));
        }
        if !matches!(h.widgets.as_str(), "top" | "bottom" | "hidden") {
            return Err(DomainError::validation(
                "home.widgets",
                "top, bottom ou hidden",
            ));
        }
        if h.rows.is_empty()
            || h.rows
                .iter()
                .any(|r| !matches!(r.as_str(), "movie" | "series" | "artist" | "podcast"))
        {
            return Err(DomainError::validation(
                "home.rows",
                "movie, series, artist, podcast",
            ));
        }
        if !(0.8..=1.3).contains(&h.poster_scale) {
            return Err(DomainError::validation(
                "home.poster_scale",
                "entre 0,8 et 1,3",
            ));
        }
        if let Some(m) = &self.mascot {
            let image = [".png", ".webp", ".jpg"].iter().any(|e| m.ends_with(e));
            if !safe_relative(m, "assets") || !image {
                return Err(DomainError::validation(
                    "mascot",
                    "image assets/*.png attendue",
                ));
            }
        }
        if self.name.trim().is_empty() || self.name.len() > 64 {
            return Err(DomainError::validation("name", "1 à 64 caractères"));
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn theme() -> Theme {
        serde_json::from_value(serde_json::json!({
            "name": "Nuit",
            "colors": {
                "background": "#0E1116", "surface": "#181C23", "surface_high": "#232833",
                "primary": "#3D7BF2", "on_primary": "#FFFFFF", "accent": "#8B6CFF",
                "text": "#F2F4F8", "text_muted": "#B4BCCA", "error": "#FF7A7A", "focus": "#FFFFFF"
            }
        }))
        .unwrap()
    }

    #[test]
    fn contraste_wcag() {
        assert!((contrast("#000000", "#FFFFFF").unwrap() - 21.0).abs() < 0.01);
        assert!((contrast("#777777", "#FFFFFF").unwrap() - 4.48).abs() < 0.01);
        assert_eq!(contrast("bleu", "#FFFFFF"), None);
    }

    #[test]
    fn theme_valide_par_defaut() {
        let t = theme();
        t.validate().unwrap();
        assert_eq!(t.home.layout, "rows");
    }

    #[test]
    fn theme_illisible_refuse() {
        let mut t = theme();
        t.colors.text_muted = "#40444C".into();
        let err = t.validate().unwrap_err().to_string();
        assert!(err.contains("text_muted / background"), "{err}");
        let mut t = theme();
        t.typography.scale = 0.5;
        assert!(t.validate().is_err(), "texte trop petit");
    }

    #[test]
    fn chemins_et_champs_inconnus() {
        let mut t = theme();
        t.mascot = Some("../../etc/passwd.png".into());
        assert!(t.validate().is_err());
        t.mascot = Some("assets/gloubi.png".into());
        assert!(t.validate().is_ok());
        t.typography.fonts = vec![FontFile {
            family: "X".into(),
            file: "fonts/x.exe".into(),
        }];
        assert!(t.validate().is_err());
        assert!(
            serde_json::from_value::<Theme>(serde_json::json!({
                "name": "x", "colors": theme().colors, "script": "alert(1)"
            }))
            .is_err(),
            "champ inconnu refusé"
        );
    }
}
