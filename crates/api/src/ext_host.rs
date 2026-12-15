//! Ce que le media center offre aux extensions ([`HostServices`]) et les
//! fournisseurs d'informations venus d'extensions `metadata`.
//!
//! Ces fonctions sont appelées depuis le fil d'une extension (jamais depuis
//! le fil async) : elles peuvent bloquer brièvement sur la base ou attendre
//! une commande du lecteur.

use std::sync::{Arc, RwLock, Weak};

use serde_json::{json, Value};

use epikodi_domain::extension::{ExtensionStatus, ExtensionType};
use epikodi_domain::media::{MediaKind, MediaQuery};
use epikodi_domain::parental::Visibility;
use epikodi_domain::ports::{
    ExtensionRepo, MediaRepo, MetadataCandidate, MetadataError, MetadataProvider, MetadataQuery,
    MetadataRecord, ProfileRepo,
};
use epikodi_domain::protocol::{NotificationAction, NotificationView, PlayerCommand};
use epikodi_extensions::host::{ExtensionHost, HostServices, Notification};
use epikodi_extensions::runtime::RuntimeError;
use epikodi_extensions::supervisor::StatusChange;

use crate::state::{lock, Inner, Selection};
use crate::{views, AppState};

/// Implémentation de [`HostServices`] par l'API. Ne garde qu'une référence
/// faible vers l'état (qui possède l'hôte des extensions).
pub struct ApiHostServices {
    state: RwLock<Weak<Inner>>,
    runtime: Option<tokio::runtime::Handle>,
}

impl ApiHostServices {
    pub fn new() -> Self {
        Self {
            state: RwLock::new(Weak::new()),
            runtime: tokio::runtime::Handle::try_current().ok(),
        }
    }

    pub(crate) fn attach(&self, inner: &Arc<Inner>) {
        *self.state.write().unwrap_or_else(|e| e.into_inner()) = Arc::downgrade(inner);
    }

    fn state(&self) -> Result<AppState, String> {
        self.state
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .upgrade()
            .map(AppState)
            .ok_or_else(|| "media center en cours d'arrêt".to_string())
    }

    fn block_on<F: std::future::Future>(&self, f: F) -> Result<F::Output, String> {
        match &self.runtime {
            Some(rt) => Ok(rt.block_on(f)),
            None => Err("lecteur indisponible".into()),
        }
    }
}

impl Default for ApiHostServices {
    fn default() -> Self {
        Self::new()
    }
}

/// Ce que le profil affiché sur la TV a le droit de voir : une extension ne
/// voit jamais plus que lui (personne ou invité : catalogue « tous publics »).
fn visibility(state: &AppState) -> Visibility {
    match state.selection() {
        Selection::Account(id) => state
            .db_sync(|s| Ok(s.get_profile(id)?))
            .ok()
            .flatten()
            .map(|p| p.visibility())
            .unwrap_or(Visibility::MaxAge(0)),
        _ => Visibility::MaxAge(0),
    }
}

impl HostServices for ApiHostServices {
    fn library_search(&self, query: &str, limit: u32) -> Result<Value, String> {
        let state = self.state()?;
        let vis = visibility(&state);
        let q = MediaQuery {
            search: Some(query.to_string()).filter(|q| !q.trim().is_empty()),
            limit: limit.clamp(1, 100),
            ..Default::default()
        };
        let page = state
            .db_sync(move |s| Ok(s.list_media(&q, vis)?))
            .map_err(|e| e.message)?;
        // Uniquement les champs publics (jamais le chemin des fichiers).
        let items: Vec<Value> = page
            .items
            .iter()
            .map(|m| {
                let v = views::media_item(m);
                json!({ "id": v.id, "kind": v.kind, "title": v.title, "year": v.year })
            })
            .collect();
        Ok(Value::Array(items))
    }

    fn library_get(&self, media_id: i64) -> Result<Value, String> {
        let state = self.state()?;
        let vis = visibility(&state);
        let (m, details) = state
            .db_sync(move |s| {
                let m = s.get_visible_media(media_id, vis)?;
                let d = s.get_details(media_id)?;
                Ok((m, d))
            })
            .map_err(|e| e.message)?;
        let m = m.ok_or("média introuvable")?;
        let d = details.unwrap_or_default();
        Ok(json!({
            "id": m.id, "kind": m.kind, "title": m.title, "year": m.year,
            "duration_s": m.duration_s,
            "genres": d.genres, "overview": d.overview,
            "external_ids": d.external_ids,
        }))
    }

    fn playback(&self, action: &str, level: Option<i64>) -> Result<Value, String> {
        let cmd = match action {
            "play" => PlayerCommand::Play,
            "pause" => PlayerCommand::Pause,
            "toggle" => PlayerCommand::Toggle,
            "stop" => PlayerCommand::Stop,
            "next" => PlayerCommand::Next,
            "previous" => PlayerCommand::Previous,
            "volume" => PlayerCommand::Volume {
                level: level.ok_or("level manquant")?.clamp(0, 100),
            },
            other => return Err(format!("commande inconnue : {other}")),
        };
        let state = self.state()?;
        self.block_on(crate::http::player::apply_command(&state, cmd))?
            .map(|_| Value::Null)
            .map_err(|e| e.message)
    }

    fn playback_state(&self) -> Result<Value, String> {
        let state = self.state()?;
        let p = lock(&state.player).state.clone();
        let media = p.now_playing.as_ref().and_then(|n| n.media.as_ref());
        Ok(json!({
            "status": p.status,
            "position_s": p.position_s,
            "duration_s": p.duration_s,
            "volume": p.volume,
            "muted": p.muted,
            "media": media.map(|m| json!({ "id": m.id, "kind": m.kind, "title": m.title })),
            "title": p.now_playing.as_ref().map(|n| n.title.clone()),
        }))
    }

    fn notify(&self, n: Notification) {
        if let Ok(state) = self.state() {
            state.emit(epikodi_domain::protocol::Event::Notification(
                NotificationView {
                    extension_id: Some(n.extension_id),
                    title: n.extension_name,
                    level: n.level,
                    text: n.text,
                    actions: n
                        .actions
                        .into_iter()
                        .map(|a| NotificationAction {
                            id: a.id,
                            label: a.label,
                        })
                        .collect(),
                },
            ));
        }
    }

    fn widget_changed(&self, extension_id: &str) {
        if let Ok(state) = self.state() {
            state.emit(epikodi_domain::protocol::Event::ExtensionWidget {
                extension_id: extension_id.to_string(),
            });
        }
    }

    fn status_changed(&self, c: StatusChange) {
        let Ok(state) = self.state() else { return };
        let id = c.extension_id.clone();
        let msg = c.message.clone();
        let status = c.status;
        let name = state
            .db_sync(move |s| {
                s.set_extension_status(&id, status, msg.as_deref())?;
                Ok(s.get_extension(&id)?.map(|e| e.name))
            })
            .ok()
            .flatten()
            .unwrap_or_else(|| c.extension_id.clone());
        state.emit(epikodi_domain::protocol::Event::ExtensionStatus {
            extension_id: c.extension_id.clone(),
            status: c.status,
            message: c.message.clone(),
        });
        if c.status == ExtensionStatus::Crashed {
            state.emit(epikodi_domain::protocol::Event::Notification(NotificationView {
                extension_id: None,
                title: name.clone(),
                level: "error".into(),
                text: format!(
                    "L'extension « {name} » a été arrêtée : {}. Le media center continue normalement.",
                    c.message.as_deref().unwrap_or("erreur")
                ),
                actions: vec![],
            }));
        }
    }
}

/// Une extension `metadata` vue comme un fournisseur d'informations : elle
/// sert la correction manuelle (`search` puis `fetch`) comme TMDB.
pub struct ExtensionProvider {
    host: ExtensionHost,
    id: String,
    kinds: Vec<MediaKind>,
}

impl ExtensionProvider {
    /// Fournisseurs des extensions `metadata` actives.
    pub fn all(host: &ExtensionHost) -> Vec<Arc<dyn MetadataProvider>> {
        host.of_kind(ExtensionType::Metadata)
            .into_iter()
            .map(|r| {
                let kinds = r
                    .manifest
                    .media_kinds
                    .iter()
                    .filter_map(|k| serde_json::from_value(Value::from(k.as_str())).ok())
                    .collect();
                Arc::new(Self {
                    host: host.clone(),
                    id: r.ext.id.clone(),
                    kinds,
                }) as Arc<dyn MetadataProvider>
            })
            .collect()
    }

    fn call(&self, f: &str, input: Value) -> Result<Value, MetadataError> {
        let mut out = self.host.call(&self.id, f, input).map_err(|e| match e {
            RuntimeError::Extension(m) if m.contains("introuvable") => MetadataError::NotFound,
            e => MetadataError::Unavailable(e.to_string()),
        })?;
        // Affiches des candidats : montrées par les apps, donc limitées aux
        // domaines de l'extension (voir `scrub_urls`).
        if let Some(r) = self.host.get(&self.id) {
            epikodi_extensions::permissions::scrub_urls(
                &mut out,
                r.allows(epikodi_domain::extension::Permission::Network),
                &r.manifest.domains,
            );
        }
        Ok(out)
    }
}

impl MetadataProvider for ExtensionProvider {
    /// Le nom est l'identifiant de l'extension : c'est lui qui revient dans
    /// `POST /api/media/{id}/match` pour retrouver le fournisseur.
    fn name(&self) -> &str {
        &self.id
    }

    fn supports(&self, kind: MediaKind) -> bool {
        self.kinds.is_empty() || self.kinds.contains(&kind)
    }

    fn search(&self, q: &MetadataQuery) -> Result<Vec<MetadataCandidate>, MetadataError> {
        let v = self.call(
            "search",
            json!({ "kind": q.kind, "title": q.title, "year": q.year }),
        )?;
        let list = v.as_array().cloned().unwrap_or_default();
        Ok(list
            .into_iter()
            .filter_map(|c| {
                Some(MetadataCandidate {
                    provider: self.id.clone(),
                    external_id: c["external_id"].as_str()?.chars().take(64).collect(),
                    kind: serde_json::from_value(c["kind"].clone()).ok()?,
                    title: c["title"].as_str()?.chars().take(300).collect(),
                    year: c["year"].as_i64().map(|y| y as i32),
                    overview: c["overview"].as_str().map(String::from),
                    poster_url: c["poster_url"].as_str().map(String::from),
                })
            })
            .take(20)
            .collect())
    }

    fn fetch(&self, kind: MediaKind, external_id: &str) -> Result<MetadataRecord, MetadataError> {
        let v = self.call("fetch", json!({ "kind": kind, "external_id": external_id }))?;
        let mut details: epikodi_domain::media::MediaDetails =
            serde_json::from_value(v["details"].clone())
                .map_err(|e| MetadataError::Invalid(e.to_string()))?;
        details.provider.get_or_insert_with(|| self.id.clone());
        Ok(MetadataRecord {
            title: v["title"].as_str().map(String::from),
            year: v["year"].as_i64().map(|y| y as i32),
            age_rating: v["age_rating"].as_u64().map(|a| a.min(18) as u8),
            duration_s: v["duration_s"].as_i64(),
            poster_url: v["poster_url"].as_str().map(String::from),
            details,
        })
    }

    fn fetch_image(&self, url: &str) -> Result<Vec<u8>, MetadataError> {
        // Les affiches passent par les mêmes contrôles que les requêtes de
        // l'extension : permission network, domaines déclarés.
        let res = self
            .host
            .fetch_for(&self.id, url)
            .map_err(MetadataError::Unavailable)?;
        if res.status != 200 {
            return Err(MetadataError::Unavailable(format!("HTTP {}", res.status)));
        }
        Ok(res.body)
    }
}
