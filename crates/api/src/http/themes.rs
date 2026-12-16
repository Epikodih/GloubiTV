//! Thèmes : liste, définition validée, fichiers (polices, images).
//!
//! Un thème vit dans `themes/<id>/theme.json` (format : voir
//! `docs/extensions/themes.md`). Le cœur refuse un thème illisible
//! (contrastes, tailles) ; il n'est alors pas proposé. Le changement de
//! thème passe par `PATCH /api/me/preferences` (`theme`) : la TV recharge
//! ses couleurs et polices sans redémarrer.

use std::path::PathBuf;

use axum::body::Body;
use axum::extract::{Path, State};
use axum::http::{header, StatusCode};
use axum::response::Response;
use axum::Json;

use epikodi_domain::protocol::{ThemeList, ThemeView};
use epikodi_domain::theme::{safe_relative, Theme};

use crate::auth::Ctx;
use crate::error::{ApiError, ApiResult};
use crate::state::AppState;

/// Taille maximale d'un fichier de thème servi (police, image).
const MAX_FILE: u64 = 4 * 1024 * 1024;

fn valid_id(id: &str) -> bool {
    (1..=64).contains(&id.len())
        && id
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, '-' | '_'))
}

fn theme_dir(state: &AppState, id: &str) -> Option<PathBuf> {
    let dir = state.config.themes_dir.as_ref()?;
    valid_id(id).then(|| dir.join(id))
}

/// Lit et valide un thème ; les fichiers déclarés doivent exister.
pub fn load_theme(dir: &std::path::Path, id: &str) -> Result<Theme, String> {
    let text = std::fs::read_to_string(dir.join("theme.json")).map_err(|e| e.to_string())?;
    let mut theme: Theme = serde_json::from_str(&text).map_err(|e| e.to_string())?;
    theme.id = id.to_string();
    theme.validate().map_err(|e| e.to_string())?;
    let files = theme
        .typography
        .fonts
        .iter()
        .map(|f| f.file.as_str())
        .chain(theme.mascot.as_deref());
    for f in files {
        if !dir.join(f).is_file() {
            return Err(format!("fichier « {f} » absent"));
        }
    }
    Ok(theme)
}

/// Thèmes valides du dossier des thèmes, triés par identifiant.
pub fn available(state: &AppState) -> Vec<Theme> {
    let Some(root) = &state.config.themes_dir else {
        return Vec::new();
    };
    let Ok(read) = std::fs::read_dir(root) else {
        return Vec::new();
    };
    let mut out: Vec<Theme> = read
        .flatten()
        .filter(|e| e.path().is_dir())
        .filter_map(|e| {
            let id = e.file_name().to_string_lossy().into_owned();
            if !valid_id(&id) {
                return None;
            }
            match load_theme(&e.path(), &id) {
                Ok(t) => Some(t),
                Err(err) => {
                    tracing::warn!(theme = %id, "thème refusé : {err}");
                    None
                }
            }
        })
        .collect();
    out.sort_by(|a, b| a.id.cmp(&b.id));
    out
}

/// `GET /api/themes` : thèmes installés et valides.
pub async fn list(_: Ctx, State(state): State<AppState>) -> ApiResult<Json<ThemeList>> {
    let st = state.clone();
    let themes = tokio::task::spawn_blocking(move || available(&st))
        .await
        .map_err(ApiError::internal)?;
    let mut themes: Vec<ThemeView> = themes
        .into_iter()
        .map(|t| ThemeView {
            id: t.id,
            name: t.name,
            description: t.description,
        })
        .collect();
    if themes.is_empty() {
        // Sans dossier de thèmes : le thème intégré à l'app.
        themes.push(ThemeView {
            id: "default".into(),
            name: "Par défaut".into(),
            description: String::new(),
        });
    }
    Ok(Json(ThemeList { themes }))
}

/// `GET /api/themes/{id}` : définition complète, validée.
pub async fn get(
    _: Ctx,
    State(state): State<AppState>,
    Path(id): Path<String>,
) -> ApiResult<Json<Theme>> {
    let dir = theme_dir(&state, &id).ok_or_else(not_found)?;
    // Thème absent : 404, quelle que soit la langue du message d'erreur du
    // système (« No such file » sous Linux, autre texte sous Windows).
    if !dir.join("theme.json").is_file() {
        return Err(not_found());
    }
    let theme = tokio::task::spawn_blocking(move || load_theme(&dir, &id))
        .await
        .map_err(ApiError::internal)?
        .map_err(|e| ApiError::new(StatusCode::UNPROCESSABLE_ENTITY, "theme_invalid", e))?;
    Ok(Json(theme))
}

fn not_found() -> ApiError {
    ApiError::not_found("theme_not_found", "Thème introuvable.")
}

/// `GET /api/themes/{id}/files/{*path}` : police (`fonts/…`) ou image
/// (`assets/…`) d'un thème. Rien d'autre n'est servi.
pub async fn file(
    State(state): State<AppState>,
    Path((id, path)): Path<(String, String)>,
) -> ApiResult<Response> {
    let dir = theme_dir(&state, &id).ok_or_else(not_found)?;
    if !(safe_relative(&path, "fonts") || safe_relative(&path, "assets")) {
        return Err(not_found());
    }
    let content_type = match path.rsplit('.').next().unwrap_or("") {
        "ttf" => "font/ttf",
        "otf" => "font/otf",
        "png" => "image/png",
        "webp" => "image/webp",
        "jpg" => "image/jpeg",
        _ => return Err(not_found()),
    };
    let full = dir.join(&path);
    // Pas de lien symbolique qui sortirait du dossier du thème.
    let (canon_dir, canon) = match (dir.canonicalize(), full.canonicalize()) {
        (Ok(d), Ok(f)) => (d, f),
        _ => return Err(not_found()),
    };
    if !canon.starts_with(&canon_dir) {
        return Err(not_found());
    }
    let meta = tokio::fs::metadata(&canon).await.map_err(|_| not_found())?;
    if !meta.is_file() || meta.len() > MAX_FILE {
        return Err(not_found());
    }
    let bytes = tokio::fs::read(&canon).await.map_err(|_| not_found())?;
    Response::builder()
        .header(header::CONTENT_TYPE, content_type)
        .header(header::CACHE_CONTROL, "max-age=3600")
        .body(Body::from(bytes))
        .map_err(ApiError::internal)
}
