//! Extensions : catalogue local, installation (permissions acceptées),
//! réglages, activation, mise à jour, désinstallation — à chaud — puis ce
//! que les extensions actives apportent : parcours d'une source, lecture,
//! widgets, informations supplémentaires sur une fiche.
//!
//! Les appels aux extensions passent par `spawn_blocking` (chacune tourne
//! dans son propre fil, avec un délai maximal) et jamais pendant que la
//! base est verrouillée.

use std::path::PathBuf;

use axum::extract::{Path, State};
use axum::http::{header, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::Json;
use serde::Deserialize;
use serde_json::{json, Map, Value};

use epikodi_domain::extension::{
    parse_version, Extension, ExtensionType, Manifest, Permission, SettingKind,
};
use epikodi_domain::parental::Visibility;
use epikodi_domain::ports::{ExtensionRepo, MediaRepo};
use epikodi_domain::protocol::{
    CatalogEntry, Event, ExtensionActionRequest, ExtensionCatalog, ExtensionList,
    ExtensionPlayRequest, ExtensionView, InstallExtensionRequest, PlayerState, SourceExtensionList,
    SourceExtensionView, UpdateExtensionRequest,
};
use epikodi_extensions::lifecycle::ExtensionManager;
use epikodi_extensions::runtime::RuntimeError;

use crate::auth::Ctx;
use crate::error::{ApiError, ApiResult};
use crate::extract::{JsonBody, PathId, QueryParams};
use crate::state::AppState;
use crate::views;

fn catalog_entry(
    path: &std::path::Path,
    m: &Manifest,
    installed: Option<&Extension>,
) -> CatalogEntry {
    CatalogEntry {
        id: m.id.clone(),
        name: m.name.clone(),
        version: m.version.clone(),
        author: m.author.clone(),
        description: m.description.clone(),
        kind: m.kind,
        permissions: views::permission_views(&m.permissions, |_| false),
        path: path.to_string_lossy().into_owned(),
        installed_version: installed.map(|e| e.version.clone()),
        domains: m.domains.clone(),
    }
}

fn notify(state: &AppState, e: &Extension) {
    state.emit(Event::ExtensionStatus {
        extension_id: e.id.clone(),
        status: e.status,
        message: e.last_error.clone(),
    });
}

/// Paquets du catalogue local (dossiers, `.zip`, `.mcx`).
async fn catalog_manifests(state: &AppState) -> Vec<(PathBuf, Manifest)> {
    let Some(dir) = state.config.extensions_catalog.clone() else {
        return Vec::new();
    };
    let install_dir = state.config.extensions_dir();
    let st = state.clone();
    tokio::task::spawn_blocking(move || {
        st.db_sync(|s| Ok(ExtensionManager::new(s, install_dir).catalog(&dir)))
            .unwrap_or_default()
    })
    .await
    .unwrap_or_default()
}

/// `GET /api/extensions`
pub async fn list(ctx: Ctx, State(state): State<AppState>) -> ApiResult<Json<ExtensionList>> {
    ctx.profile()?;
    let list = state.db(|s| Ok(s.list_extensions()?)).await?;
    let catalog = catalog_manifests(&state).await;
    let extensions = list
        .iter()
        .map(|e| {
            let mut v = views::extension_view(e);
            v.update_available = catalog
                .iter()
                .find(|(_, m)| {
                    m.id == e.id && parse_version(&m.version) > parse_version(&e.version)
                })
                .map(|(_, m)| m.version.clone());
            v
        })
        .collect();
    Ok(Json(ExtensionList { extensions }))
}

/// `GET /api/extensions/{id}`
pub async fn get(
    ctx: Ctx,
    State(state): State<AppState>,
    Path(id): Path<String>,
) -> ApiResult<Json<ExtensionView>> {
    ctx.profile()?;
    let e = state
        .db(move |s| {
            s.get_extension(&id)?
                .ok_or_else(|| ApiError::not_found("extension_not_found", "Extension introuvable."))
        })
        .await?;
    Ok(Json(views::extension_view(&e)))
}

/// `GET /api/extensions/catalog` : paquets du catalogue local.
pub async fn catalog(ctx: Ctx, State(state): State<AppState>) -> ApiResult<Json<ExtensionCatalog>> {
    ctx.admin()?;
    let manifests = catalog_manifests(&state).await;
    let installed = state.db(|s| Ok(s.list_extensions()?)).await?;
    Ok(Json(ExtensionCatalog {
        extensions: manifests
            .iter()
            .map(|(p, m)| catalog_entry(p, m, installed.iter().find(|e| e.id == m.id)))
            .collect(),
    }))
}

#[derive(Debug, Deserialize)]
pub struct PathRequest {
    pub path: String,
}

fn package_path(raw: &str) -> ApiResult<PathBuf> {
    let p = PathBuf::from(raw.trim());
    if raw.trim().is_empty() || !p.exists() {
        return Err(ApiError::validation(
            "path",
            "dossier, .zip ou .mcx introuvable sur le media center",
        ));
    }
    Ok(p)
}

/// `POST /api/extensions/inspect` : ce que demande un paquet, avant d'accepter.
pub async fn inspect(
    ctx: Ctx,
    State(state): State<AppState>,
    JsonBody(req): JsonBody<PathRequest>,
) -> ApiResult<Json<CatalogEntry>> {
    ctx.admin()?;
    let path = package_path(&req.path)?;
    let install_dir = state.config.extensions_dir();
    let entry = state
        .db(move |s| {
            let pkg = ExtensionManager::new(s, install_dir).inspect(&path)?;
            let installed = s.get_extension(&pkg.manifest.id)?;
            Ok(catalog_entry(&path, &pkg.manifest, installed.as_ref()))
        })
        .await?;
    Ok(Json(entry))
}

/// `POST /api/extensions` (201) : installe, avec les permissions acceptées,
/// et démarre l'extension tout de suite.
pub async fn install(
    ctx: Ctx,
    State(state): State<AppState>,
    JsonBody(req): JsonBody<InstallExtensionRequest>,
) -> ApiResult<(StatusCode, Json<ExtensionView>)> {
    ctx.admin()?;
    let path = package_path(&req.path)?;
    let install_dir = state.config.extensions_dir();
    let e = state
        .db(move |s| {
            Ok(ExtensionManager::new(s, install_dir).install(&path, &req.accept_permissions)?)
        })
        .await?;
    state.sync_extensions().await?;
    notify(&state, &e);
    identify_again(&state, &e);
    Ok((StatusCode::CREATED, Json(views::extension_view(&e))))
}

/// `POST /api/extensions/{id}/update` : nouvelle version, remplacée à chaud.
pub async fn update_package(
    ctx: Ctx,
    State(state): State<AppState>,
    Path(id): Path<String>,
    JsonBody(req): JsonBody<InstallExtensionRequest>,
) -> ApiResult<Json<ExtensionView>> {
    ctx.admin()?;
    let path = package_path(&req.path)?;
    let install_dir = state.config.extensions_dir();
    let e =
        state
            .db(move |s| {
                Ok(ExtensionManager::new(s, install_dir).update(
                    &id,
                    &path,
                    &req.accept_permissions,
                )?)
            })
            .await?;
    state.sync_extensions().await?;
    notify(&state, &e);
    identify_again(&state, &e);
    Ok(Json(views::extension_view(&e)))
}

/// Une extension `metadata` vient d'arriver, d'être activée ou de recevoir
/// ses réglages (sa clé d'API…) : les médias non identifiés sont cherchés
/// de nouveau tout de suite, sans attendre le prochain scan. Le scan ne
/// relit que les fichiers changés, puis passe à l'enrichissement.
fn identify_again(state: &AppState, e: &Extension) {
    if e.kind == ExtensionType::Metadata && e.enabled {
        super::sources::request_scan(state, None);
    }
}

/// `PATCH /api/extensions/{id}` : activer / désactiver, réglages.
/// Un secret renvoyé masqué (`••••••••`) est laissé tel quel.
pub async fn update(
    ctx: Ctx,
    State(state): State<AppState>,
    Path(id): Path<String>,
    JsonBody(req): JsonBody<UpdateExtensionRequest>,
) -> ApiResult<Json<ExtensionView>> {
    ctx.admin()?;
    let reconfigured = req.settings.is_some() || req.enabled == Some(true);
    let install_dir = state.config.extensions_dir();
    let e = state
        .db(move |s| {
            let mgr = ExtensionManager::new(s, install_dir);
            let mut e = s.get_extension(&id)?.ok_or_else(|| {
                ApiError::not_found("extension_not_found", "Extension introuvable.")
            })?;
            if let Some(settings) = &req.settings {
                let secrets: Vec<String> = epikodi_extensions::manifest::load_manifest(
                    std::path::Path::new(&e.install_path),
                )
                .map(|m| {
                    m.setting_specs
                        .into_iter()
                        .filter(|s| s.kind == SettingKind::Secret)
                        .map(|s| s.key)
                        .collect()
                })
                .unwrap_or_default();
                let changes: Map<String, Value> = settings
                    .iter()
                    .filter(|(k, v)| {
                        !(secrets.contains(k) && v.as_str() == Some(views::SECRET_MASK))
                    })
                    .map(|(k, v)| (k.clone(), v.clone()))
                    .collect();
                e = mgr.set_settings(&id, &changes)?;
            }
            if let Some(enabled) = req.enabled {
                e = mgr.set_enabled(&id, enabled)?;
            }
            Ok(e)
        })
        .await?;
    state.sync_extensions().await?;
    notify(&state, &e);
    state.emit(Event::ExtensionWidget {
        extension_id: e.id.clone(),
    });
    if reconfigured {
        identify_again(&state, &e);
    }
    Ok(Json(views::extension_view(&e)))
}

#[derive(Debug, Default, Deserialize)]
pub struct UninstallQuery {
    /// Garder les données de l'extension (pour une réinstallation).
    #[serde(default)]
    pub keep_data: bool,
}

/// `DELETE /api/extensions/{id}` (204) : arrête et supprime l'extension,
/// et ses données sauf `?keep_data=true`.
pub async fn uninstall(
    ctx: Ctx,
    State(state): State<AppState>,
    Path(id): Path<String>,
    QueryParams(q): QueryParams<UninstallQuery>,
) -> ApiResult<StatusCode> {
    ctx.admin()?;
    let install_dir = state.config.extensions_dir();
    let id2 = id.clone();
    state
        .db(move |s| Ok(ExtensionManager::new(s, install_dir).uninstall(&id2)?))
        .await?;
    state.sync_extensions().await?;
    if !q.keep_data {
        // `id` est validé par le manifeste (pas de « / » ni « .. »).
        let data = state.config.extension_data_dir().join(format!("{id}.json"));
        let _ = tokio::fs::remove_file(data).await;
    }
    state.emit(Event::ExtensionWidget { extension_id: id });
    Ok(StatusCode::NO_CONTENT)
}

// ------------------------------------------------- appels aux extensions

/// Appelle une extension active hors du fil async.
async fn call_ext(state: &AppState, id: &str, function: &str, input: Value) -> ApiResult<Value> {
    let host = state.extensions.clone();
    let (id, function) = (id.to_string(), function.to_string());
    tokio::task::spawn_blocking(move || {
        let mut out = host.call(&id, &function, input)?;
        // Vignettes, affiches, liens : seulement vers ce que l'extension a
        // le droit de joindre (sinon les apps les chargeraient à sa place).
        if let Some(r) = host.get(&id) {
            epikodi_extensions::permissions::scrub_urls(
                &mut out,
                r.allows(Permission::Network),
                &r.manifest.domains,
            );
        }
        Ok(out)
    })
    .await
    .map_err(ApiError::internal)?
    .map_err(runtime_error)
}

fn runtime_error(e: RuntimeError) -> ApiError {
    match e {
        RuntimeError::Load(m) if m.contains("inactive") => {
            ApiError::not_found("extension_inactive", "Extension inactive ou désactivée.")
        }
        RuntimeError::MissingFunction(f) => ApiError::new(
            StatusCode::NOT_IMPLEMENTED,
            "extension_unsupported",
            format!("L'extension ne propose pas « {f} »."),
        ),
        RuntimeError::Extension(m) => ApiError::new(StatusCode::BAD_GATEWAY, "extension_error", m),
        e => ApiError::new(
            StatusCode::BAD_GATEWAY,
            "extension_failed",
            format!("L'extension a été arrêtée : {e}"),
        ),
    }
}

/// Extension active d'un type donné, sinon 404.
fn running_of(
    state: &AppState,
    id: &str,
    kind: ExtensionType,
) -> ApiResult<std::sync::Arc<epikodi_extensions::host::Running>> {
    state
        .extensions
        .get(id)
        .filter(|r| r.ext.kind == kind)
        .ok_or_else(|| {
            ApiError::not_found("extension_inactive", "Extension inactive ou désactivée.")
        })
}

/// Le catalogue d'une source externe n'est pas classifié : les profils
/// restreints (enfants, invité) n'y ont pas accès, comme pour un média
/// sans classification.
fn unrestricted(ctx: &Ctx) -> ApiResult<()> {
    if ctx.visibility()? == Visibility::All {
        Ok(())
    } else {
        Err(ApiError::new(
            StatusCode::FORBIDDEN,
            "content_restricted",
            "Contenu non classifié : réservé aux profils sans restriction.",
        ))
    }
}

/// `GET /api/extensions/sources` : extensions « source » actives.
pub async fn sources(
    ctx: Ctx,
    State(state): State<AppState>,
) -> ApiResult<Json<SourceExtensionList>> {
    ctx.profile()?;
    let restricted = ctx.visibility()? != Visibility::All;
    let sources = if restricted {
        Vec::new()
    } else {
        state
            .extensions
            .of_kind(ExtensionType::Source)
            .iter()
            .map(|r| SourceExtensionView {
                id: r.ext.id.clone(),
                name: r.ext.name.clone(),
                description: r.manifest.description.clone(),
            })
            .collect()
    };
    Ok(Json(SourceExtensionList { sources }))
}

#[derive(Debug, Default, Deserialize)]
pub struct BrowseQuery {
    #[serde(default)]
    pub path: Option<String>,
    #[serde(default)]
    pub q: Option<String>,
    #[serde(default)]
    pub page: Option<u32>,
    #[serde(default)]
    pub item_id: Option<String>,
}

fn short(s: Option<String>, max: usize) -> ApiResult<String> {
    let s = s.unwrap_or_default();
    if s.chars().count() > max {
        return Err(ApiError::validation(
            "query",
            format!("{max} caractères au plus"),
        ));
    }
    Ok(s)
}

/// `GET /api/extensions/{id}/browse?path=/&page=1` : dossiers ou médias.
pub async fn browse(
    ctx: Ctx,
    State(state): State<AppState>,
    Path(id): Path<String>,
    QueryParams(q): QueryParams<BrowseQuery>,
) -> ApiResult<Json<Value>> {
    unrestricted(&ctx)?;
    running_of(&state, &id, ExtensionType::Source)?;
    let path = short(q.path.or(Some("/".into())), 300)?;
    let page = q.page.unwrap_or(1).clamp(1, 1000);
    let out = call_ext(
        &state,
        &id,
        "list_items",
        json!({ "path": path, "page": page }),
    )
    .await?;
    Ok(Json(out))
}

/// `GET /api/extensions/{id}/search?q=…&page=1`
pub async fn search(
    ctx: Ctx,
    State(state): State<AppState>,
    Path(id): Path<String>,
    QueryParams(q): QueryParams<BrowseQuery>,
) -> ApiResult<Json<Value>> {
    unrestricted(&ctx)?;
    running_of(&state, &id, ExtensionType::Source)?;
    let query = short(q.q, 200)?;
    let page = q.page.unwrap_or(1).clamp(1, 1000);
    let out = call_ext(
        &state,
        &id,
        "search",
        json!({ "query": query, "page": page }),
    )
    .await?;
    Ok(Json(out))
}

/// `GET /api/extensions/{id}/item?item_id=…` : fiche d'un élément.
pub async fn item(
    ctx: Ctx,
    State(state): State<AppState>,
    Path(id): Path<String>,
    QueryParams(q): QueryParams<BrowseQuery>,
) -> ApiResult<Json<Value>> {
    unrestricted(&ctx)?;
    running_of(&state, &id, ExtensionType::Source)?;
    let item_id = short(q.item_id, 200)?;
    let out = call_ext(&state, &id, "get_item", json!({ "id": item_id })).await?;
    Ok(Json(out))
}

#[derive(Debug, Default, Deserialize)]
pub struct ImageQuery {
    #[serde(default)]
    pub url: Option<String>,
}

/// Type d'une image d'après ses premiers octets (`None` : pas une image).
fn image_type(b: &[u8]) -> Option<&'static str> {
    match b {
        [0xFF, 0xD8, 0xFF, ..] => Some("image/jpeg"),
        [0x89, b'P', b'N', b'G', ..] => Some("image/png"),
        [b'G', b'I', b'F', b'8', ..] => Some("image/gif"),
        [b'R', b'I', b'F', b'F', _, _, _, _, b'W', b'E', b'B', b'P', ..] => Some("image/webp"),
        _ => None,
    }
}

/// `GET /api/extensions/{id}/image?url=…` : une vignette de la source,
/// relayée par le cœur. La télécommande web ne peut pas afficher les images
/// d'un site qui ne l'autorise pas (CORS : archive.org) ; le cœur, si.
/// Mêmes règles que les requêtes de l'extension : permission `network`,
/// domaines déclarés seulement ; et seulement des images.
pub async fn image(
    ctx: Ctx,
    State(state): State<AppState>,
    Path(id): Path<String>,
    QueryParams(q): QueryParams<ImageQuery>,
) -> ApiResult<Response> {
    unrestricted(&ctx)?;
    running_of(&state, &id, ExtensionType::Source)?;
    let url = short(q.url, 2000)?;
    if !url.starts_with("https://") {
        return Err(ApiError::validation("url", "adresse https attendue"));
    }
    let host = state.extensions.clone();
    let res = tokio::task::spawn_blocking(move || host.fetch_for(&id, &url))
        .await
        .map_err(|e| ApiError::internal(e.to_string()))?
        .map_err(|e| ApiError::not_found("image_unavailable", e))?;
    let kind = (res.status == 200)
        .then(|| image_type(&res.body))
        .flatten()
        .ok_or_else(|| ApiError::not_found("image_unavailable", "Image indisponible."))?;
    Ok((
        [
            (header::CONTENT_TYPE, kind),
            (header::CACHE_CONTROL, "private, max-age=86400"),
        ],
        res.body,
    )
        .into_response())
}

/// `POST /api/extensions/{id}/play` : l'extension donne l'URL du flux, le
/// cœur la fait lire par la TV. L'URL doit viser un domaine déclaré par
/// l'extension (jamais un fichier local ni le réseau local).
pub async fn play(
    ctx: Ctx,
    State(state): State<AppState>,
    Path(id): Path<String>,
    JsonBody(req): JsonBody<ExtensionPlayRequest>,
) -> ApiResult<Json<PlayerState>> {
    unrestricted(&ctx)?;
    let running = running_of(&state, &id, ExtensionType::Source)?;
    let item_id = short(Some(req.item_id), 200)?;
    let out = call_ext(&state, &id, "resolve_stream", json!({ "id": item_id })).await?;
    let url = out["url"].as_str().unwrap_or("").to_string();
    let allowed = url.len() <= 2048
        && !url.contains(char::is_whitespace)
        && epikodi_extensions::permissions::check_outbound_url(&url).is_ok()
        && epikodi_extensions::permissions::check_domain(&url, &running.manifest.domains).is_ok();
    if !allowed {
        tracing::warn!(extension = %id, "flux refusé : {url}");
        return Err(ApiError::new(
            StatusCode::BAD_GATEWAY,
            "extension_error",
            "Adresse du flux refusée.",
        ));
    }
    let title = out["title"]
        .as_str()
        .unwrap_or(&running.ext.name)
        .chars()
        .take(200)
        .collect();
    Ok(Json(crate::http::player::start_cast(&state, title, url)))
}

/// Carte d'un widget (`render_widget`), `None` si l'extension ne répond pas.
pub async fn render_widget(state: &AppState, id: &str) -> Option<Value> {
    match call_ext(state, id, "render_widget", Value::Null).await {
        Ok(v) if v.is_object() => Some(v),
        Ok(_) => None,
        Err(e) => {
            tracing::debug!(extension = %id, "widget : {}", e.message);
            None
        }
    }
}

/// `GET /api/extensions/{id}/widget`
pub async fn widget(
    ctx: Ctx,
    State(state): State<AppState>,
    Path(id): Path<String>,
) -> ApiResult<Json<Value>> {
    ctx.profile()?;
    let r = state
        .extensions
        .get(&id)
        .filter(|r| r.allows(Permission::UiHome))
        .ok_or_else(|| ApiError::not_found("extension_inactive", "Widget indisponible."))?;
    let card = call_ext(&state, &r.ext.id, "render_widget", Value::Null).await?;
    Ok(Json(card))
}

/// `POST /api/extensions/{id}/action` : bouton d'un widget ou d'une
/// notification. Renvoie la carte du widget à jour.
pub async fn action(
    ctx: Ctx,
    State(state): State<AppState>,
    Path(id): Path<String>,
    JsonBody(req): JsonBody<ExtensionActionRequest>,
) -> ApiResult<Json<Value>> {
    ctx.profile()?;
    if req.action.is_empty() || req.action.len() > 64 {
        return Err(ApiError::validation("action", "1 à 64 caractères"));
    }
    if state.extensions.get(&id).is_none() {
        return Err(ApiError::not_found(
            "extension_inactive",
            "Extension inactive.",
        ));
    }
    let out = call_ext(&state, &id, "on_action", json!({ "action": req.action })).await?;
    state.emit(Event::ExtensionWidget { extension_id: id });
    Ok(Json(out))
}

/// `GET /api/media/{id}/extra` : informations ajoutées par les extensions
/// `metadata` (notes, récompenses…). Une extension lente ou en panne est
/// simplement absente de la liste.
pub async fn media_extra(
    ctx: Ctx,
    State(state): State<AppState>,
    PathId(media_id): PathId,
) -> ApiResult<Json<Value>> {
    let vis = ctx.visibility()?;
    let (m, details) = state
        .db(move |s| {
            let m = s
                .get_visible_media(media_id, vis)?
                .ok_or_else(|| ApiError::not_found("media_not_found", "Média introuvable."))?;
            Ok((m, s.get_details(media_id)?.unwrap_or_default()))
        })
        .await?;
    let media = json!({
        "id": m.id, "kind": m.kind, "title": m.title, "year": m.year,
        "details": { "external_ids": details.external_ids },
    });
    let mut extra = Vec::new();
    for r in state.extensions.of_kind(ExtensionType::Metadata) {
        match call_ext(&state, &r.ext.id, "details", json!({ "media": media })).await {
            Ok(v) if v.is_object() => {
                let mut v = v;
                v["extension_id"] = json!(r.ext.id);
                extra.push(v);
            }
            Ok(_) => {}
            Err(e) => tracing::debug!(extension = %r.ext.id, "details : {}", e.message),
        }
    }
    Ok(Json(json!({ "media_id": media_id, "extra": extra })))
}

#[cfg(test)]
mod tests {
    use super::image_type;

    #[test]
    fn seules_les_images_passent() {
        assert_eq!(image_type(&[0xFF, 0xD8, 0xFF, 0xE0]), Some("image/jpeg"));
        assert_eq!(image_type(b"\x89PNG\r\n"), Some("image/png"));
        assert_eq!(image_type(b"GIF89a"), Some("image/gif"));
        assert_eq!(image_type(b"RIFF\0\0\0\0WEBPVP8 "), Some("image/webp"));
        assert_eq!(image_type(b"<!DOCTYPE html>"), None);
        assert_eq!(image_type(b"<svg onload=x>"), None);
        assert_eq!(image_type(b""), None);
    }
}
