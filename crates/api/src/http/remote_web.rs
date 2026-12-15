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
use axum::http::{header, HeaderValue, StatusCode};
use axum::response::{IntoResponse, Redirect, Response};

use crate::error::ApiError;
use crate::state::AppState;

/// `GET /` et `GET /remote` : vers la télécommande web.
pub async fn redirect() -> Redirect {
    Redirect::temporary("/remote/")
}

/// `GET /remote/` : la page de la télécommande.
pub async fn index(State(state): State<AppState>) -> Response {
    serve(&state, "index.html").await
}

/// `GET /remote/{fichier}` : un fichier du build (js, wasm, polices...).
/// Chemin inconnu sans extension : la page (adresse tapée à la main).
pub async fn file(State(state): State<AppState>, UrlPath(path): UrlPath<String>) -> Response {
    serve(&state, &path).await
}

async fn serve(state: &AppState, path: &str) -> Response {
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
    let mut res = Response::new(Body::from(bytes));
    let headers = res.headers_mut();
    headers.insert(
        header::CONTENT_TYPE,
        HeaderValue::from_static(content_type(&target)),
    );
    // La page et le chargeur changent à chaque build : toujours relus.
    let name = target.file_name().and_then(|n| n.to_str()).unwrap_or("");
    let cache = if matches!(
        name,
        "index.html" | "flutter_bootstrap.js" | "flutter_service_worker.js" | "version.json"
    ) {
        "no-cache"
    } else {
        "public, max-age=3600"
    };
    headers.insert(header::CACHE_CONTROL, HeaderValue::from_static(cache));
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
