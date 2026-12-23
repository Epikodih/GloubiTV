//! Sources (dossiers locaux, partages réseau) et scan de la médiathèque.
//!
//! Le scan tourne en tâche de fond, sur sa propre connexion à la base
//! (SQLite en WAL : l'API continue de répondre pendant ce temps).

use std::sync::atomic::Ordering;
use std::sync::Arc;
use std::time::{Duration, Instant};

use axum::extract::State;
use axum::http::StatusCode;
use axum::Json;
use serde::Deserialize;

use epikodi_domain::ports::{ImageCache, LibraryRepo, NewSource, SourceRepo};
use epikodi_domain::protocol::{
    CreateSourceRequest, DiscoveredSourceView, DiscoveredSources, Event, ScanPhaseView,
    ScanSourcesRequest, ScanSourcesResponse, ScanStatus, ScanningSource, SourceList, SourceView,
    UpdateSourceRequest,
};
use epikodi_domain::source::{check_source_uri, Protocol, Source, SourceStatus};
use epikodi_domain::Id;
use epikodi_library::enrichment::Enricher;
use epikodi_library::scanner::{ScanControl, ScanPhase, Scanner};
use epikodi_sources::local::normalize_file_uri;

use crate::auth::Ctx;
use crate::error::{ApiError, ApiResult};
use crate::extract::{JsonBody, PathId, QueryParams};
use crate::state::{lock, AppState};
use crate::views;

fn source_not_found() -> ApiError {
    ApiError::not_found("source_not_found", "Source introuvable.")
}

/// `GET /api/sources`
pub async fn list(ctx: Ctx, State(state): State<AppState>) -> ApiResult<Json<SourceList>> {
    ctx.settings()?;
    let list = state.db(|s| Ok(s.list_sources()?)).await?;
    Ok(Json(SourceList {
        sources: list.iter().map(views::source_view).collect(),
    }))
}

/// `GET /api/sources/{id}`
pub async fn get(
    ctx: Ctx,
    State(state): State<AppState>,
    PathId(id): PathId,
) -> ApiResult<Json<SourceView>> {
    ctx.settings()?;
    let s = state
        .db(move |s| s.get_source(id)?.ok_or_else(source_not_found))
        .await?;
    Ok(Json(views::source_view(&s)))
}

/// `POST /api/sources` (201) : ajoute une source et lance son premier scan.
pub async fn create(
    ctx: Ctx,
    State(state): State<AppState>,
    JsonBody(req): JsonBody<CreateSourceRequest>,
) -> ApiResult<(StatusCode, Json<SourceView>)> {
    ctx.settings()?;
    // Adresse encodée (`Mes%20films`) : décodée, sinon le dossier reste
    // introuvable.
    let uri = normalize_file_uri(req.uri.trim().trim_end_matches('/'));
    let protocol = match req.protocol {
        Some(p) => p,
        None => protocol_of(&uri)?,
    };
    let name = match &req.name {
        Some(n) => n.trim().to_string(),
        None => default_name(&uri),
    };
    if name.is_empty() || name.chars().count() > 64 {
        return Err(ApiError::validation("name", "entre 1 et 64 caractères"));
    }
    check_source_uri(protocol, &uri)?;
    if let Some(c) = &req.credentials {
        if protocol == Protocol::Local {
            return Err(ApiError::validation(
                "credentials",
                "inutiles pour un dossier local",
            ));
        }
        if c.username.trim().is_empty() || c.username.len() > 128 || c.password.len() > 256 {
            return Err(ApiError::validation(
                "credentials",
                "identifiant ou mot de passe invalide",
            ));
        }
    }
    let new = NewSource {
        name,
        protocol,
        uri,
        credentials: req.credentials,
    };
    let source = state.db(move |s| Ok(s.create_source(&new)?)).await?;
    tracing::info!(source = source.id, uri = %source.uri, "source ajoutée");
    request_scan(&state, Some(vec![source.id]));
    Ok((StatusCode::CREATED, Json(views::source_view(&source))))
}

/// Protocole déduit du schéma de l'URI (`file://` local, `smb://`...).
fn protocol_of(uri: &str) -> ApiResult<Protocol> {
    let lower = uri.to_ascii_lowercase();
    [
        Protocol::Local,
        Protocol::Smb,
        Protocol::Nfs,
        Protocol::Webdav,
    ]
    .into_iter()
    .find(|p| p.uri_schemes().iter().any(|s| lower.starts_with(s)))
    .ok_or_else(|| ApiError::validation("uri", "URI non reconnue (file://, smb://...)"))
}

/// Nom par défaut : le dernier segment du chemin.
fn default_name(uri: &str) -> String {
    let last = uri
        .trim_end_matches('/')
        .rsplit('/')
        .next()
        .unwrap_or_default();
    last.replace("%20", " ").chars().take(64).collect()
}

/// `POST /api/sources/scan` (202) : relance le scan de tous les dossiers, ou
/// seulement de ceux de `uris`. Si un scan tourne, celui-ci suit.
pub async fn scan_sources(
    ctx: Ctx,
    State(state): State<AppState>,
    body: axum::body::Bytes,
) -> ApiResult<(StatusCode, Json<ScanSourcesResponse>)> {
    ctx.settings()?;
    let req: ScanSourcesRequest = if body.iter().all(u8::is_ascii_whitespace) {
        ScanSourcesRequest::default()
    } else {
        serde_json::from_slice::<Option<ScanSourcesRequest>>(&body)
            .map_err(|_| ApiError::validation("uris", "liste d'URI attendue"))?
            .unwrap_or_default()
    };
    let all = state.db(|s| Ok(s.list_sources()?)).await?;
    if req.reset {
        // Depuis zéro : toute la médiathèque, donc tous les dossiers.
        if !req.uris.is_empty() {
            return Err(ApiError::validation(
                "reset",
                "un scan depuis zéro porte sur tous les dossiers",
            ));
        }
        start_scan_with(&state, None, None, true)?;
        return Ok((
            StatusCode::ACCEPTED,
            Json(ScanSourcesResponse {
                scanning: all
                    .iter()
                    .map(|s| ScanningSource {
                        id: s.id,
                        name: s.name.clone(),
                        uri: s.uri.clone(),
                    })
                    .collect(),
            }),
        ));
    }
    let targets: Vec<&Source> = if req.uris.is_empty() {
        all.iter().collect()
    } else {
        let norm = |u: &str| normalize_file_uri(u.trim().trim_end_matches('/'));
        let mut out = Vec::new();
        for uri in &req.uris {
            match all.iter().find(|s| norm(&s.uri) == norm(uri)) {
                Some(s) => out.push(s),
                None => {
                    return Err(ApiError::validation(
                        "uris",
                        format!("dossier inconnu : {uri}"),
                    ))
                }
            }
        }
        out
    };
    // Exactement les dossiers demandés ; sans liste, tous.
    let target = (!req.uris.is_empty()).then(|| targets.iter().map(|s| s.id).collect());
    if !targets.is_empty() {
        request_scan(&state, target);
    }
    Ok((
        StatusCode::ACCEPTED,
        Json(ScanSourcesResponse {
            scanning: targets
                .iter()
                .map(|s| ScanningSource {
                    id: s.id,
                    name: s.name.clone(),
                    uri: s.uri.clone(),
                })
                .collect(),
        }),
    ))
}

/// `PATCH /api/sources/{id}` : nom, identifiants (`null` pour les effacer).
pub async fn update(
    ctx: Ctx,
    State(state): State<AppState>,
    PathId(id): PathId,
    JsonBody(req): JsonBody<UpdateSourceRequest>,
) -> ApiResult<Json<SourceView>> {
    ctx.settings()?;
    let s = state
        .db(move |s| {
            // nom et identifiants changent ensemble, ou pas du tout
            s.transaction(|_| {
                s.get_source(id)?.ok_or_else(source_not_found)?;
                if let Some(name) = &req.name {
                    let name = name.trim();
                    if name.is_empty() || name.chars().count() > 64 {
                        return Err(ApiError::validation("name", "entre 1 et 64 caractères"));
                    }
                    s.rename_source(id, name)?;
                }
                if let Some(creds) = &req.credentials {
                    s.set_source_credentials(id, creds.as_ref())?;
                }
                s.get_source(id)?.ok_or_else(source_not_found)
            })
        })
        .await?;
    Ok(Json(views::source_view(&s)))
}

/// `DELETE /api/sources/{id}` (204) : la source et ses médias.
pub async fn delete(
    ctx: Ctx,
    State(state): State<AppState>,
    PathId(id): PathId,
) -> ApiResult<StatusCode> {
    ctx.settings()?;
    if lock(&state.scan).running && lock(&state.scan).source_id.is_none_or(|s| s == id) {
        return Err(scan_in_progress());
    }
    state.db(move |s| Ok(s.delete_source(id)?)).await?;
    Ok(StatusCode::NO_CONTENT)
}

/// `GET /api/sources/discover` : partages SMB annoncés sur le réseau local.
pub async fn discover(ctx: Ctx) -> ApiResult<Json<DiscoveredSources>> {
    ctx.settings()?;
    let found = tokio::task::spawn_blocking(|| {
        epikodi_sources::discovery::discover_smb(Duration::from_secs(2))
    })
    .await
    .map_err(ApiError::internal)?;
    Ok(Json(DiscoveredSources {
        sources: found
            .into_iter()
            .map(|d| DiscoveredSourceView {
                name: d.name,
                protocol: Protocol::Smb,
                uri: d.uri,
            })
            .collect(),
    }))
}

fn scan_in_progress() -> ApiError {
    ApiError::conflict("scan_in_progress", "Un scan est déjà en cours.")
}

#[derive(Debug, Default, Deserialize)]
pub struct ScanQuery {
    /// Scan ciblé d'un dossier (URI, comme `parent_dir`).
    pub dir: Option<String>,
}

/// `POST /api/sources/{id}/scan` (202) : scan (ciblé avec `?dir=`).
pub async fn scan_one(
    ctx: Ctx,
    State(state): State<AppState>,
    PathId(id): PathId,
    QueryParams(q): QueryParams<ScanQuery>,
) -> ApiResult<(StatusCode, Json<ScanStatus>)> {
    ctx.settings()?;
    state
        .db(move |s| s.get_source(id)?.ok_or_else(source_not_found))
        .await?;
    let status = start_scan(&state, Some(vec![id]), q.dir)?;
    Ok((StatusCode::ACCEPTED, Json(status)))
}

/// `POST /api/library/scan` (202) : toutes les sources.
pub async fn scan_all(
    ctx: Ctx,
    State(state): State<AppState>,
) -> ApiResult<(StatusCode, Json<ScanStatus>)> {
    ctx.settings()?;
    let status = start_scan(&state, None, None)?;
    Ok((StatusCode::ACCEPTED, Json(status)))
}

/// `GET /api/library/scan` : état du scan en cours (avec sa progression)
/// ou bilan du dernier.
pub async fn scan_status(ctx: Ctx, State(state): State<AppState>) -> ApiResult<Json<ScanStatus>> {
    ctx.profile()?;
    Ok(Json(scan_snapshot(&state)))
}

/// `DELETE /api/library/scan` (204) : arrête le scan en cours, entre deux
/// fichiers (ce qui est déjà rangé le reste ; rien n'est marqué disparu par
/// un scan interrompu avant la fin de son listage). Sans scan, ne fait rien.
pub async fn cancel_scan(ctx: Ctx, State(state): State<AppState>) -> ApiResult<StatusCode> {
    ctx.settings()?;
    state.scan_pending.store(false, Ordering::SeqCst);
    if let Some(c) = lock(&state.scan_control).as_ref() {
        c.cancel();
    }
    Ok(StatusCode::NO_CONTENT)
}

/// Bilan courant : l'état enregistré, complété par la progression en direct.
pub fn scan_snapshot(state: &AppState) -> ScanStatus {
    let mut s = lock(&state.scan).clone();
    if let Some(c) = lock(&state.scan_control).as_ref() {
        fill_progress(&mut s, c);
    }
    s
}

fn fill_progress(s: &mut ScanStatus, c: &ScanControl) {
    s.phase = s.running.then(|| match c.phase() {
        ScanPhase::Listing => ScanPhaseView::Listing,
        ScanPhase::Processing => ScanPhaseView::Processing,
        ScanPhase::Enriching => ScanPhaseView::Enriching,
    });
    s.found = c.list.files.load(Ordering::Relaxed);
    s.total = c.total.load(Ordering::Relaxed);
    s.processed = c.processed.load(Ordering::Relaxed);
}

/// Lance un scan en tâche de fond (erreur si un scan tourne déjà) : les
/// sources `targets` (toutes si `None`), ou un seul dossier (`dir`).
pub fn start_scan(
    state: &AppState,
    targets: Option<Vec<Id>>,
    dir: Option<String>,
) -> ApiResult<ScanStatus> {
    start_scan_with(state, targets, dir, false)
}

/// [start_scan] ; `reset` : la médiathèque est vidée au début du scan (dans
/// sa tâche, donc jamais pendant un autre scan).
fn start_scan_with(
    state: &AppState,
    targets: Option<Vec<Id>>,
    dir: Option<String>,
    reset: bool,
) -> ApiResult<ScanStatus> {
    let control = Arc::new(ScanControl::default());
    let status = {
        let mut scan = lock(&state.scan);
        if scan.running {
            return Err(scan_in_progress());
        }
        *scan = ScanStatus {
            running: true,
            source_id: match targets.as_deref() {
                Some([one]) => Some(*one),
                _ => None,
            },
            started_at: Some(state.now_iso()),
            phase: Some(ScanPhaseView::Listing),
            ..Default::default()
        };
        *lock(&state.scan_control) = Some(Arc::clone(&control));
        scan.clone()
    };

    // Progression poussée aux apps, au plus une fois par seconde.
    let ticker = state.clone();
    let this_scan = Arc::clone(&control);
    tokio::spawn(async move {
        let mut every = tokio::time::interval(SCAN_PROGRESS_EVERY);
        every.tick().await;
        loop {
            every.tick().await;
            let current = lock(&ticker.scan_control)
                .as_ref()
                .is_some_and(|c| Arc::ptr_eq(c, &this_scan));
            if !current {
                break; // ce scan est fini (un autre a pu commencer)
            }
            ticker.emit(Event::LibraryScanProgress(scan_snapshot(&ticker)));
        }
    });

    let st = state.clone();
    let rt = tokio::runtime::Handle::current();
    tokio::task::spawn_blocking(move || {
        let started = Instant::now();
        // Même si le scan panique, l'état repasse « terminé » (sinon plus
        // aucun scan ne serait possible jusqu'au redémarrage).
        let result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
            if reset {
                st.open_background_store()?.clear_library()?;
                tracing::info!("médiathèque vidée : scan depuis zéro");
            }
            run_scan(&st, targets.as_deref(), dir.as_deref(), &control)
        }))
        .unwrap_or_else(|_| {
            Err(ApiError::internal(
                "le scan s'est arrêté sur une erreur inattendue",
            ))
        });
        let snapshot = {
            let mut scan = lock(&st.scan);
            if let Err(e) = result {
                scan.push_error(e.message);
            }
            scan.running = false;
            fill_progress(&mut scan, &control);
            scan.current_source = None;
            scan.cancelled = control.cancelled();
            scan.finished_at = Some(st.now_iso());
            scan.duration_ms = Some(started.elapsed().as_millis() as u64);
            *lock(&st.scan_control) = None;
            scan.clone()
        };
        tracing::info!(?snapshot, "scan terminé");
        st.emit(Event::LibraryUpdated(snapshot));
        if st.scan_pending.swap(false, Ordering::SeqCst) && !control.cancelled() {
            let again = st.clone();
            rt.spawn(async move { request_scan(&again, None) });
        }
    });
    Ok(status)
}

/// Intervalle des événements `library.scan_progress`.
const SCAN_PROGRESS_EVERY: Duration = Duration::from_secs(1);

/// Lance un scan, ou le programme pour la fin du scan en cours (toutes les
/// sources) : une demande n'est jamais perdue.
pub fn request_scan(state: &AppState, targets: Option<Vec<Id>>) {
    if start_scan(state, targets, None).is_err() {
        state.scan_pending.store(true, Ordering::SeqCst);
        // le scan a pu se terminer entre-temps : on réessaie une fois
        if !lock(&state.scan).running && state.scan_pending.swap(false, Ordering::SeqCst) {
            let _ = start_scan(state, None, None);
        }
    }
}

fn run_scan(
    state: &AppState,
    targets: Option<&[Id]>,
    dir: Option<&str>,
    control: &ScanControl,
) -> ApiResult<()> {
    let store = state.open_background_store()?;
    let sources: Vec<Source> = match targets {
        Some(ids) => ids
            .iter()
            .map(|id| store.get_source(*id)?.ok_or_else(source_not_found))
            .collect::<ApiResult<_>>()?,
        None => store.list_sources()?,
    };
    for src in sources {
        if control.cancelled() {
            break;
        }
        lock(&state.scan).current_source = Some(src.name.clone());
        // Identifiants illisibles (clé `secret.key` changée...) : la source
        // est signalée en erreur, pas scannée sans identifiants en silence.
        let creds = match store.source_credentials(src.id) {
            Ok(c) => c,
            Err(e) => {
                store.set_source_scanned(src.id, SourceStatus::Error, &state.now_iso())?;
                state.emit(Event::SourceStatus {
                    source_id: src.id,
                    status: SourceStatus::Error,
                });
                lock(&state.scan)
                    .push_error(format!("{} : identifiants illisibles ({e})", src.name));
                continue;
            }
        };
        let file_source = match epikodi_sources::open_source(src.protocol, &src.uri, creds) {
            Ok(f) => f,
            Err(e) => {
                store.set_source_scanned(src.id, SourceStatus::Error, &state.now_iso())?;
                state.emit(Event::SourceStatus {
                    source_id: src.id,
                    status: SourceStatus::Error,
                });
                lock(&state.scan).push_error(format!("{} : {e}", src.name));
                continue;
            }
        };
        let scanner = Scanner::new(&store, file_source.as_ref(), src.id).with_control(control);
        let report = match dir {
            Some(d) => scanner.scan_dir(d)?,
            None => scanner.scan()?,
        };
        let status = if report.source_error.is_some() {
            store
                .get_source(src.id)?
                .map(|s| s.status)
                .unwrap_or(SourceStatus::Error)
        } else {
            SourceStatus::Online
        };
        if !report.cancelled {
            state.emit(Event::SourceStatus {
                source_id: src.id,
                status,
            });
        }
        let mut scan = lock(&state.scan);
        scan.added += report.added;
        scan.updated += report.updated;
        scan.moved += report.moved;
        scan.missing += report.missing;
        scan.unchanged += report.unchanged;
        scan.skipped += report.skipped;
        scan.purged += report.purged;
        for e in report.errors {
            scan.push_error(format!("{} : {e}", src.name));
        }
        if let Some(e) = report.source_error {
            scan.push_error(format!("{} : {e}", src.name));
        }
    }
    lock(&state.scan).current_source = None;
    // Enrichissement : hors connexion, on s'arrête sans erreur.
    // Fournisseurs du cœur et des extensions actives.
    let providers = state.all_providers();
    if !providers.is_empty() && !control.cancelled() {
        control.set_phase(ScanPhase::Enriching);
        let images: &dyn ImageCache = state.images.as_ref();
        match Enricher::new(&store, &providers, images)
            .with_cancel(&control.list.cancel)
            .enrich_unmatched(500)
        {
            Ok(r) => lock(&state.scan).enriched = r.enriched,
            Err(e) => lock(&state.scan).push_error(format!("enrichissement : {e}")),
        }
    }
    Ok(())
}
