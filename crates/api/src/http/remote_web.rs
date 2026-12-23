//! Télécommande web servie par le cœur : `GET /remote/` (et `/` y mène).
//!
//! La page et l'API ont la même adresse (`http://IP:7878`) : le navigateur
//! du téléphone la joint sans blocage (pas de page https qui appelle du http
//! local, pas de CORS). Le QR de la TV y mène directement, avec le code
//! d'appairage : scanner avec l'appareil photo suffit.
//!
//! Les fichiers viennent du build web de la télécommande
//! (`flutter build web --base-href /remote/`), dans le dossier
//! [`crate::state::ApiConfig::remote_web_dir`].

use std::path::{Component, Path, PathBuf};

use axum::body::Body;
use axum::extract::{Path as UrlPath, State};
use axum::http::{header, HeaderMap, HeaderValue, StatusCode};
use axum::response::{IntoResponse, Redirect, Response};

use crate::error::ApiError;
use crate::state::AppState;

/// `GET /` et `GET /remote` : vers la télécommande web.
pub async fn redirect() -> Redirect {
    Redirect::temporary("/remote/")
}

/// `GET /remote/` : la page de la télécommande.
pub async fn index(State(state): State<AppState>, headers: HeaderMap) -> Response {
    serve(&state, "index.html", &headers).await
}

/// `GET /remote/{fichier}` : un fichier du build (js, wasm, polices...).
/// Chemin inconnu sans extension : la page (adresse tapée à la main).
pub async fn file(
    State(state): State<AppState>,
    UrlPath(path): UrlPath<String>,
    headers: HeaderMap,
) -> Response {
    serve(&state, &path, &headers).await
}

/// Version d'un fichier du build : sa taille et sa date. Un nouveau build
/// change la date, donc l'ETag.
async fn etag(path: &Path, len: usize) -> String {
    let modified = tokio::fs::metadata(path)
        .await
        .ok()
        .and_then(|m| m.modified().ok())
        .and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok())
        .map_or(0, |d| d.as_nanos());
    format!("\"{len:x}-{modified:x}\"")
}

async fn serve(state: &AppState, path: &str, request: &HeaderMap) -> Response {
    let Some(dir) = state.config.remote_web_dir.clone() else {
        return not_available();
    };
    let Some(rel) = safe_relative(path) else {
        return ApiError::not_found("route_not_found", "Fichier inconnu.").into_response();
    };
    let mut target = dir.join(&rel);
    if path.is_empty() || path.ends_with('/') {
        target = target.join("index.html");
    }
    let bytes = match tokio::fs::read(&target).await {
        Ok(b) => b,
        // Adresse de page (sans extension) : la page, qui gère elle-même.
        Err(_) if rel.extension().is_none() || rel == Path::new("index.html") => {
            match tokio::fs::read(dir.join("index.html")).await {
                Ok(b) => {
                    target = dir.join("index.html");
                    b
                }
                Err(_) => return not_available(),
            }
        }
        Err(_) => {
            return ApiError::not_found("route_not_found", "Fichier inconnu.").into_response()
        }
    };
    // Les fichiers du build gardent le même nom d'une version à l'autre
    // (`main.dart.js`, la police d'icônes...) : le navigateur les garde mais
    // demande à chaque chargement s'ils ont changé (ETag). Inchangés : 304,
    // presque rien à transférer. Après une mise à jour du serveur, le
    // téléphone a tout de suite la nouvelle télécommande, jamais un mélange
    // de l'ancienne et de la nouvelle.
    let tag = etag(&target, bytes.len()).await;
    let unchanged = request
        .get(header::IF_NONE_MATCH)
        .and_then(|v| v.to_str().ok())
        .is_some_and(|v| v.split(',').any(|t| t.trim() == tag || t.trim() == "*"));
    let mut res = if unchanged {
        let mut r = Response::new(Body::empty());
        *r.status_mut() = StatusCode::NOT_MODIFIED;
        r
    } else {
        Response::new(Body::from(bytes))
    };
    let headers = res.headers_mut();
    headers.insert(
        header::CONTENT_TYPE,
        HeaderValue::from_static(content_type(&target)),
    );
    headers.insert(header::CACHE_CONTROL, HeaderValue::from_static("no-cache"));
    if let Ok(v) = HeaderValue::from_str(&tag) {
        headers.insert(header::ETAG, v);
    }
    res
}

/// Pas de build web à côté du cœur : on le dit simplement.
fn not_available() -> Response {
    (
        StatusCode::NOT_FOUND,
        [(header::CONTENT_TYPE, "text/html; charset=utf-8")],
        "<!doctype html><meta charset=utf-8><title>Gloubi</title>\
         <p>La télécommande web n'est pas installée avec ce serveur.</p>\
         <p>Construisez-la avec <code>just remote-web</code>.</p>",
    )
        .into_response()
}

/// Chemin relatif sûr : pas de `..`, pas de chemin absolu ni de lecteur.
fn safe_relative(path: &str) -> Option<PathBuf> {
    let p = Path::new(path);
    let mut out = PathBuf::new();
    for c in p.components() {
        match c {
            Component::Normal(part) => out.push(part),
            Component::CurDir => {}
            _ => return None,
        }
    }
    Some(out)
}

fn content_type(path: &Path) -> &'static str {
    match path
        .extension()
        .and_then(|e| e.to_str())
        .map(str::to_ascii_lowercase)
        .as_deref()
    {
        Some("html") => "text/html; charset=utf-8",
        Some("js" | "mjs") => "text/javascript; charset=utf-8",
        Some("json") => "application/json",
        Some("wasm") => "application/wasm",
        Some("css") => "text/css; charset=utf-8",
        Some("png") => "image/png",
        Some("jpg" | "jpeg") => "image/jpeg",
        Some("svg") => "image/svg+xml",
        Some("ico") => "image/x-icon",
        Some("ttf") => "font/ttf",
        Some("otf") => "font/otf",
        Some("woff2") => "font/woff2",
        Some("txt") => "text/plain; charset=utf-8",
        _ => "application/octet-stream",
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn chemins_refuses() {
        assert!(safe_relative("../secret").is_none());
        assert!(safe_relative("a/../../b").is_none());
        assert!(safe_relative("/etc/passwd").is_none());
        assert_eq!(
            safe_relative("assets/fonts/a.ttf").unwrap(),
            PathBuf::from("assets/fonts/a.ttf")
        );
    }

    #[test]
    fn types() {
        assert_eq!(
            content_type(Path::new("main.dart.wasm")),
            "application/wasm"
        );
        assert_eq!(
            content_type(Path::new("index.html")),
            "text/html; charset=utf-8"
        );
    }
}
