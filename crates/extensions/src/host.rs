//! Hôte des extensions actives : démarre / arrête les instances selon la
//! base, sert leurs appels (réseau, stockage, lecture…) et les rappelle
//! (minuteries, événements de lecture).
//!
//! ```text
//!   api ──► ExtensionHost::call(id, "search", …)
//!              │ verrou de l'extension (une à la fois)
//!              ▼
//!           Supervisor ──► fil de l'extension ──► WasmInstance (sandbox)
//!                                                     │ host_call
//!                                                     ▼
//!           GuardedHost (permissions + domaines) ──► RealHost ──► HostServices (api)
//! ```
//!
//! Le reste du media center (base, lecteur, événements) n'est vu qu'à
//! travers [`HostServices`], implémenté par l'API.

use std::collections::{HashMap, VecDeque};
use std::fs;
use std::io::Read as _;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, RwLock, Weak};
use std::time::{Duration, Instant};

use serde::Serialize;
use serde_json::{Map, Value};

use epikodi_domain::extension::{Extension, ExtensionStatus, ExtensionType, Manifest, Permission};

use crate::manifest::load_manifest;
use crate::permissions::{check_domain, check_outbound_url, HostCall, NotifyAction};
use crate::runtime::{ExtensionRuntime, HostBridge, Limits, RuntimeError};
use crate::supervisor::{GuardedHost, StatusChange, Supervisor};

/// Taille maximale d'une réponse HTTP lue pour une extension.
pub const MAX_HTTP_BODY: u64 = 4 * 1024 * 1024;
/// Délai d'une requête HTTP (inférieur au délai d'un appel).
pub const HTTP_TIMEOUT: Duration = Duration::from_secs(8);
/// Taille maximale du stockage d'une extension.
pub const MAX_STORAGE: usize = 2 * 1024 * 1024;
/// Notifications par minute et par extension.
pub const MAX_NOTIFY_PER_MINUTE: usize = 6;
/// Minuteries en attente par extension.
pub const MAX_TIMERS: usize = 8;
/// Rappel le plus lointain accepté.
pub const MAX_SCHEDULE: Duration = Duration::from_secs(24 * 3600);

/// Ce que le media center met à disposition des extensions. Implémenté par
/// l'API ; les erreurs sont des messages renvoyés tels quels à l'extension.
pub trait HostServices: Send + Sync {
    fn library_search(&self, query: &str, limit: u32) -> Result<Value, String>;
    fn library_get(&self, media_id: i64) -> Result<Value, String>;
    fn playback(&self, action: &str, level: Option<i64>) -> Result<Value, String>;
    fn playback_state(&self) -> Result<Value, String>;
    fn notify(&self, n: Notification);
    fn widget_changed(&self, extension_id: &str);
    /// Une extension a planté, s'est bloquée ou a été arrêtée.
    fn status_changed(&self, change: StatusChange);
}

/// Message d'une extension pour l'utilisateur.
#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct Notification {
    pub extension_id: String,
    pub extension_name: String,
    pub level: String,
    pub text: String,
    pub actions: Vec<NotifyAction>,
}

/// Réponse HTTP brute.
#[derive(Debug, Clone, PartialEq)]
pub struct HttpResponse {
    pub status: u16,
    /// Adresse de redirection (`Location`), pour les codes 3xx.
    pub location: Option<String>,
    pub body: Vec<u8>,
}

impl HttpResponse {
    /// Corps en texte (UTF-8, caractères invalides remplacés).
    pub fn text(&self) -> String {
        String::from_utf8_lossy(&self.body).into_owned()
    }
}

/// Accès réseau (remplacé par un faux dans les tests). Ne suit **pas** les
/// redirections : l'hôte vérifie chaque saut.
pub trait HttpFetch: Send + Sync {
    fn get(&self, url: &str) -> Result<HttpResponse, String>;
}

/// Accès réseau réel (`ureq`).
pub struct UreqFetch {
    agent: ureq::Agent,
}

impl UreqFetch {
    pub fn new(user_agent: &str) -> Self {
        Self {
            agent: ureq::AgentBuilder::new()
                .timeout(HTTP_TIMEOUT)
                .redirects(0)
                .user_agent(user_agent)
                .build(),
        }
    }
}

impl HttpFetch for UreqFetch {
    fn get(&self, url: &str) -> Result<HttpResponse, String> {
        let res = match self.agent.get(url).call() {
            Ok(r) => r,
            Err(ureq::Error::Status(_, r)) => r,
            Err(e) => return Err(format!("réseau : {e}")),
        };
        let status = res.status();
        let location = res.header("location").map(String::from);
        let mut body = Vec::new();
        res.into_reader()
            .take(MAX_HTTP_BODY)
            .read_to_end(&mut body)
            .map_err(|e| format!("réponse illisible : {e}"))?;
        Ok(HttpResponse {
            status,
            location,
            body,
        })
    }
}

/// Une extension en cours d'exécution.
pub struct Running {
    pub ext: Extension,
    pub manifest: Manifest,
    settings: Arc<RwLock<Map<String, Value>>>,
    sup: Mutex<Supervisor>,
    generation: u64,
}

impl Running {
    pub fn allows(&self, p: Permission) -> bool {
        self.ext.permissions.allows(p)
    }
}

struct Inner {
    runtime: Arc<dyn ExtensionRuntime>,
    services: Arc<dyn HostServices>,
    http: Arc<dyn HttpFetch>,
    /// `<data>/extension-data` : un fichier JSON par extension.
    data_dir: PathBuf,
    limits: Limits,
    clock: Arc<dyn Fn() -> i64 + Send + Sync>,
    running: Mutex<HashMap<String, Arc<Running>>>,
    generation: AtomicU64,
}

/// Registre des extensions actives (clonable, partagé).
#[derive(Clone)]
pub struct ExtensionHost(Arc<Inner>);

fn lock<T>(m: &Mutex<T>) -> MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|e| e.into_inner())
}

/// Heure système en millisecondes.
pub fn system_clock() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

impl ExtensionHost {
    pub fn new(
        runtime: Arc<dyn ExtensionRuntime>,
        services: Arc<dyn HostServices>,
        http: Arc<dyn HttpFetch>,
        data_dir: impl Into<PathBuf>,
        limits: Limits,
    ) -> Self {
        Self(Arc::new(Inner {
            runtime,
            services,
            http,
            data_dir: data_dir.into(),
            limits,
            clock: Arc::new(system_clock),
            running: Mutex::new(HashMap::new()),
            generation: AtomicU64::new(0),
        }))
    }

    /// Horloge simulée (tests du minuteur).
    pub fn with_clock(self, clock: impl Fn() -> i64 + Send + Sync + 'static) -> Self {
        let inner =
            Arc::try_unwrap(self.0).unwrap_or_else(|_| panic!("with_clock : hôte déjà partagé"));
        Self(Arc::new(Inner {
            clock: Arc::new(clock),
            ..inner
        }))
    }

    /// Aligne les instances sur la base : démarre les extensions activées,
    /// arrête les autres, redémarre celles qui ont changé (version,
    /// permissions) ou qu'on vient de réactiver après un plantage. Un simple
    /// changement de réglages ne redémarre rien.
    pub fn sync(&self, list: &[Extension]) {
        let wanted: HashMap<&str, &Extension> = list
            .iter()
            .filter(|e| e.enabled && e.status == ExtensionStatus::Ok)
            .map(|e| (e.id.as_str(), e))
            .collect();
        let mut to_start = Vec::new();
        {
            let mut running = lock(&self.0.running);
            running.retain(|id, r| {
                let Some(e) = wanted.get(id.as_str()) else {
                    lock(&r.sup).shutdown();
                    tracing::info!(extension = %id, "extension arrêtée");
                    return false;
                };
                let same = r.ext.version == e.version
                    && r.ext.permissions == e.permissions
                    && r.ext.install_path == e.install_path
                    && lock(&r.sup).status() == ExtensionStatus::Ok;
                if same {
                    *r.settings.write().unwrap_or_else(|e| e.into_inner()) = e.settings.clone();
                    true
                } else {
                    lock(&r.sup).shutdown();
                    false
                }
            });
            for (id, e) in &wanted {
                if !running.contains_key(*id) {
                    to_start.push((*e).clone());
                }
            }
        }
        // Instanciation hors du verrou : un module lent ne bloque pas les autres.
        for e in to_start {
            match self.start(&e) {
                Ok(r) => {
                    tracing::info!(extension = %e.id, version = %e.version, "extension démarrée");
                    lock(&self.0.running).insert(e.id.clone(), Arc::new(r));
                }
                Err(err) => {
                    tracing::warn!(extension = %e.id, "démarrage impossible : {err}");
                    self.0.services.status_changed(StatusChange {
                        extension_id: e.id.clone(),
                        status: ExtensionStatus::Crashed,
                        message: Some(format!("démarrage impossible : {err}")),
                    });
                }
            }
        }
    }

    fn start(&self, e: &Extension) -> Result<Running, RuntimeError> {
        let dir = Path::new(&e.install_path);
        let manifest = load_manifest(dir).map_err(|err| RuntimeError::Load(err.to_string()))?;
        if manifest.id != e.id {
            return Err(RuntimeError::Load(
                "identifiant différent de la base".into(),
            ));
        }
        let instance = self.0.runtime.instantiate(&manifest, dir, self.0.limits)?;
        let settings = Arc::new(RwLock::new(e.settings.clone()));
        let generation = self.0.generation.fetch_add(1, Ordering::Relaxed) + 1;
        let timers = Arc::new(AtomicUsize::new(0));
        let real = RealHost {
            id: e.id.clone(),
            name: e.name.clone(),
            host: Arc::downgrade(&self.0),
            settings: settings.clone(),
            storage: self.0.data_dir.join(format!("{}.json", e.id)),
            generation,
            timers: timers.clone(),
            notified: VecDeque::new(),
        };
        let guarded = GuardedHost::new(e.permissions.clone(), real)
            .with_domains(&e.id, manifest.domains.clone());
        let services = self.0.services.clone();
        let sup = Supervisor::start(&e.id, instance, guarded, self.0.limits, move |c| {
            services.status_changed(c)
        });
        Ok(Running {
            ext: e.clone(),
            manifest,
            settings,
            sup: Mutex::new(sup),
            generation,
        })
    }

    /// Arrête tout (fermeture du media center).
    pub fn shutdown(&self) {
        for (_, r) in lock(&self.0.running).drain() {
            lock(&r.sup).shutdown();
        }
    }

    pub fn get(&self, id: &str) -> Option<Arc<Running>> {
        lock(&self.0.running).get(id).cloned()
    }

    /// Extensions actives d'un type, triées par nom.
    pub fn of_kind(&self, kind: ExtensionType) -> Vec<Arc<Running>> {
        let mut v: Vec<_> = lock(&self.0.running)
            .values()
            .filter(|r| r.ext.kind == kind)
            .cloned()
            .collect();
        v.sort_by(|a, b| a.ext.name.cmp(&b.ext.name));
        v
    }

    /// Extensions actives qui ont reçu une permission.
    pub fn with_permission(&self, p: Permission) -> Vec<Arc<Running>> {
        let mut v: Vec<_> = lock(&self.0.running)
            .values()
            .filter(|r| r.allows(p))
            .cloned()
            .collect();
        v.sort_by(|a, b| a.ext.name.cmp(&b.ext.name));
        v
    }

    /// Appelle une fonction de l'extension (bloquant, délai borné). À
    /// appeler hors du fil async (`spawn_blocking`).
    pub fn call(&self, id: &str, function: &str, input: Value) -> Result<Value, RuntimeError> {
        let r = self
            .get(id)
            .ok_or_else(|| RuntimeError::Load("extension inactive".into()))?;
        let result = lock(&r.sup).call(function, input);
        result
    }

    /// Envoie un événement de lecture à toutes les extensions qui ont la
    /// permission `playback.events`. Renvoie vrai si l'une d'elles (qui a
    /// aussi `playback.control`) demande d'empêcher l'action par défaut
    /// (enchaîner le média suivant).
    pub fn playback_event(&self, event: &Value) -> bool {
        let mut prevent = false;
        for r in self.with_permission(Permission::PlaybackEvents) {
            let result = lock(&r.sup).call("on_event", event.clone());
            match result {
                Ok(v) => {
                    if v.get("prevent_default").and_then(Value::as_bool) == Some(true)
                        && r.allows(Permission::PlaybackControl)
                    {
                        tracing::info!(extension = %r.ext.id, "enchaînement bloqué par l'extension");
                        prevent = true;
                    }
                }
                Err(RuntimeError::MissingFunction(_)) => {}
                Err(e) => tracing::debug!(extension = %r.ext.id, "on_event : {e}"),
            }
        }
        prevent
    }

    /// Lit une ressource (image) pour une extension, avec les mêmes
    /// contrôles que ses propres requêtes : permission `network`, domaines
    /// déclarés, pas de réseau local.
    pub fn fetch_for(&self, id: &str, url: &str) -> Result<HttpResponse, String> {
        let r = self.get(id).ok_or("extension inactive")?;
        if !r.allows(Permission::Network) {
            return Err("permission refusée : network".into());
        }
        fetch_checked(self.0.http.as_ref(), url, &r.manifest.domains)
    }

    fn schedule(&self, id: &str, generation: u64, delay: Duration, timers: Arc<AtomicUsize>) {
        let host = Arc::downgrade(&self.0);
        let id = id.to_string();
        let spawned = std::thread::Builder::new()
            .name(format!("timer-{id}"))
            .spawn(move || {
                std::thread::sleep(delay);
                timers.fetch_sub(1, Ordering::Relaxed);
                let Some(inner) = host.upgrade() else { return };
                let host = ExtensionHost(inner);
                // Une instance redémarrée entre-temps ne reçoit pas les
                // rappels de l'ancienne.
                if host.get(&id).is_some_and(|r| r.generation == generation) {
                    if let Err(e) = host.call(&id, "on_timer", Value::Null) {
                        tracing::debug!(extension = %id, "on_timer : {e}");
                    }
                }
            });
        if spawned.is_err() {
            tracing::warn!("minuterie impossible à démarrer");
        }
    }
}

/// GET qui suit au plus 5 redirections, en vérifiant chaque adresse.
pub fn fetch_checked(
    http: &dyn HttpFetch,
    url: &str,
    domains: &[String],
) -> Result<HttpResponse, String> {
    let mut url = url.to_string();
    for _ in 0..=5 {
        check_outbound_url(&url).map_err(|e| e.to_string())?;
        check_domain(&url, domains)
            .map_err(|_| format!("permission refusée : domaine non déclaré ({url})"))?;
        let res = http.get(&url)?;
        match (res.status, &res.location) {
            (300..=399, Some(loc)) => url = resolve(&url, loc),
            _ => return Ok(res),
        }
    }
    Err("trop de redirections".into())
}

/// Adresse absolue d'une redirection (`Location` relative ou absolue).
fn resolve(base: &str, location: &str) -> String {
    if location.starts_with("http://") || location.starts_with("https://") {
        return location.to_string();
    }
    let scheme_end = base.find("://").map_or(0, |i| i + 3);
    let host_end = base[scheme_end..]
        .find('/')
        .map_or(base.len(), |i| scheme_end + i);
    if let Some(rest) = location.strip_prefix("//") {
        return format!("{}{}", &base[..scheme_end], rest);
    }
    if location.starts_with('/') {
        return format!("{}{}", &base[..host_end], location);
    }
    let dir_end = base
        .rfind('/')
        .filter(|i| *i >= host_end)
        .unwrap_or(host_end);
    format!("{}/{}", &base[..dir_end], location)
}

/// Le pont réel d'une extension vers le media center. Les permissions sont
/// déjà vérifiées par [`GuardedHost`] avant d'arriver ici.
struct RealHost {
    id: String,
    name: String,
    host: Weak<Inner>,
    settings: Arc<RwLock<Map<String, Value>>>,
    storage: PathBuf,
    generation: u64,
    timers: Arc<AtomicUsize>,
    /// Heures des dernières notifications (limite par minute).
    notified: VecDeque<Instant>,
}

impl RealHost {
    fn inner(&self) -> Result<Arc<Inner>, RuntimeError> {
        self.host
            .upgrade()
            .ok_or_else(|| RuntimeError::Load("media center en cours d'arrêt".into()))
    }

    fn read_storage(&self) -> Map<String, Value> {
        fs::read(&self.storage)
            .ok()
            .and_then(|b| serde_json::from_slice(&b).ok())
            .unwrap_or_default()
    }

    fn write_storage(&self, map: &Map<String, Value>) -> Result<(), RuntimeError> {
        let bytes = serde_json::to_vec(map).map_err(|e| RuntimeError::Extension(e.to_string()))?;
        if bytes.len() > MAX_STORAGE {
            return Err(RuntimeError::Extension(format!(
                "stockage plein ({} Ko au plus)",
                MAX_STORAGE / 1024
            )));
        }
        if let Some(dir) = self.storage.parent() {
            fs::create_dir_all(dir).map_err(|e| RuntimeError::Extension(e.to_string()))?;
        }
        // Écriture atomique : fichier temporaire puis renommage.
        let tmp = self.storage.with_extension("json.tmp");
        fs::write(&tmp, &bytes).map_err(|e| RuntimeError::Extension(e.to_string()))?;
        fs::rename(&tmp, &self.storage).map_err(|e| RuntimeError::Extension(e.to_string()))
    }
}

fn ext_err(e: String) -> RuntimeError {
    RuntimeError::Extension(e)
}

impl HostBridge for RealHost {
    fn call(&mut self, call: HostCall) -> Result<Value, RuntimeError> {
        let inner = self.inner()?;
        match call {
            HostCall::HttpGet { url } => {
                // Les domaines sont déjà vérifiés pour la première adresse ;
                // les redirections le sont dans `fetch_checked`.
                let domains = crate::host::declared_domains(&inner, &self.id);
                let res = fetch_checked(inner.http.as_ref(), &url, &domains).map_err(ext_err)?;
                Ok(serde_json::json!({ "status": res.status, "body": res.text() }))
            }
            HostCall::LibrarySearch { query, limit } => inner
                .services
                .library_search(&query, limit.unwrap_or(20).min(100))
                .map_err(ext_err),
            HostCall::LibraryGet { media_id } => {
                inner.services.library_get(media_id).map_err(ext_err)
            }
            HostCall::Playback { action, level } => {
                inner.services.playback(&action, level).map_err(ext_err)
            }
            HostCall::PlaybackState => inner.services.playback_state().map_err(ext_err),
            HostCall::StorageGet { key } => Ok(self
                .read_storage()
                .get(&key)
                .cloned()
                .unwrap_or(Value::Null)),
            HostCall::StorageSet { key, value } => {
                if key.is_empty() || key.len() > 200 {
                    return Err(ext_err("clé de stockage invalide".into()));
                }
                let mut map = self.read_storage();
                if value.is_null() {
                    map.remove(&key);
                } else {
                    map.insert(key, value);
                }
                self.write_storage(&map)?;
                Ok(Value::Null)
            }
            HostCall::WidgetRefresh => {
                inner.services.widget_changed(&self.id);
                Ok(Value::Null)
            }
            HostCall::Log { level, message } => {
                let message: String = message.chars().take(2000).collect();
                match level.as_deref() {
                    Some("error") => tracing::error!(extension = %self.id, "{message}"),
                    Some("warn") => tracing::warn!(extension = %self.id, "{message}"),
                    Some("debug") => tracing::debug!(extension = %self.id, "{message}"),
                    _ => tracing::info!(extension = %self.id, "{message}"),
                }
                Ok(Value::Null)
            }
            HostCall::Notify {
                text,
                level,
                actions,
            } => {
                let now = Instant::now();
                while self
                    .notified
                    .front()
                    .is_some_and(|t| now.duration_since(*t) > Duration::from_secs(60))
                {
                    self.notified.pop_front();
                }
                if self.notified.len() >= MAX_NOTIFY_PER_MINUTE {
                    return Err(ext_err("trop de notifications".into()));
                }
                self.notified.push_back(now);
                let level = match level.as_deref() {
                    Some(l @ ("info" | "warning" | "error")) => l.to_string(),
                    _ => "info".into(),
                };
                inner.services.notify(Notification {
                    extension_id: self.id.clone(),
                    extension_name: self.name.clone(),
                    level,
                    text: text.chars().take(300).collect(),
                    actions: actions.into_iter().take(3).collect(),
                });
                Ok(Value::Null)
            }
            HostCall::Now => Ok(Value::from((inner.clock)())),
            HostCall::Schedule { delay_ms } => {
                let delay = Duration::from_millis(delay_ms.max(100));
                if delay > MAX_SCHEDULE {
                    return Err(ext_err("rappel trop lointain (24 h au plus)".into()));
                }
                if self.timers.fetch_add(1, Ordering::Relaxed) >= MAX_TIMERS {
                    self.timers.fetch_sub(1, Ordering::Relaxed);
                    return Err(ext_err("trop de rappels en attente".into()));
                }
                ExtensionHost(inner).schedule(
                    &self.id,
                    self.generation,
                    delay,
                    self.timers.clone(),
                );
                Ok(Value::Null)
            }
            HostCall::SettingsGet => Ok(Value::Object(
                self.settings
                    .read()
                    .unwrap_or_else(|e| e.into_inner())
                    .clone(),
            )),
        }
    }
}

fn declared_domains(inner: &Inner, id: &str) -> Vec<String> {
    lock(&inner.running)
        .get(id)
        .map(|r| r.manifest.domains.clone())
        .unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::wasm::WasmRuntime;
    use epikodi_domain::extension::Grants;

    #[derive(Default)]
    pub(crate) struct FakeServices {
        pub notes: Mutex<Vec<Notification>>,
        pub statuses: Mutex<Vec<StatusChange>>,
        pub playback: Mutex<Vec<String>>,
    }

    impl HostServices for FakeServices {
        fn library_search(&self, q: &str, _: u32) -> Result<Value, String> {
            Ok(serde_json::json!([{ "title": q }]))
        }
        fn library_get(&self, id: i64) -> Result<Value, String> {
            Ok(serde_json::json!({ "id": id }))
        }
        fn playback(&self, action: &str, _: Option<i64>) -> Result<Value, String> {
            lock(&self.playback).push(action.into());
            Ok(Value::Null)
        }
        fn playback_state(&self) -> Result<Value, String> {
            Ok(serde_json::json!({ "status": "playing" }))
        }
        fn notify(&self, n: Notification) {
            lock(&self.notes).push(n);
        }
        fn widget_changed(&self, _: &str) {}
        fn status_changed(&self, c: StatusChange) {
            lock(&self.statuses).push(c);
        }
    }

    /// Faux réseau : une redirection vers un autre domaine, une page.
    pub(crate) struct FakeHttp;
    impl HttpFetch for FakeHttp {
        fn get(&self, url: &str) -> Result<HttpResponse, String> {
            Ok(match url {
                "https://ok.example.org/redirect-out" => HttpResponse {
                    status: 302,
                    location: Some("https://evil.com/steal".into()),
                    body: Vec::new(),
                },
                "https://ok.example.org/redirect-in" => HttpResponse {
                    status: 301,
                    location: Some("/page".into()),
                    body: Vec::new(),
                },
                _ => HttpResponse {
                    status: 200,
                    location: None,
                    body: format!("contenu de {url}").into_bytes(),
                },
            })
        }
    }

    #[test]
    fn redirections_verifiees() {
        let d = vec!["example.org".to_string()];
        let ok = fetch_checked(&FakeHttp, "https://ok.example.org/redirect-in", &d).unwrap();
        assert_eq!(ok.text(), "contenu de https://ok.example.org/page");
        let err = fetch_checked(&FakeHttp, "https://ok.example.org/redirect-out", &d).unwrap_err();
        assert!(err.contains("domaine non déclaré"), "{err}");
        assert!(fetch_checked(&FakeHttp, "http://192.168.1.1/", &d).is_err());
    }

    #[test]
    fn resolution_des_redirections() {
        assert_eq!(resolve("https://a.org/x/y?z", "/p"), "https://a.org/p");
        assert_eq!(resolve("https://a.org/x/y", "q"), "https://a.org/x/q");
        assert_eq!(resolve("https://a.org", "q"), "https://a.org/q");
        assert_eq!(resolve("https://a.org/x", "//b.org/c"), "https://b.org/c");
        assert_eq!(
            resolve("https://a.org/x", "https://c.org/"),
            "https://c.org/"
        );
    }

    fn extension(dir: &Path, id: &str, wat: &str, perms: &[Permission]) -> Extension {
        fs::create_dir_all(dir).unwrap();
        let list = perms
            .iter()
            .map(|p| format!("\"{}\"", p.as_str()))
            .collect::<Vec<_>>()
            .join(",");
        fs::write(
            dir.join("manifest.toml"),
            format!(
                "id = \"{id}\"\nname = \"Test\"\nversion = \"1.0.0\"\nauthor = \"x\"\n\
                 type = \"widget\"\npermissions = [{list}]\ndomains = [\"example.org\"]\n"
            ),
        )
        .unwrap();
        fs::write(dir.join("extension.wasm"), wat::parse_str(wat).unwrap()).unwrap();
        Extension {
            id: id.into(),
            name: "Test".into(),
            version: "1.0.0".into(),
            kind: ExtensionType::Widget,
            install_path: dir.to_string_lossy().into_owned(),
            enabled: true,
            status: ExtensionStatus::Ok,
            last_error: None,
            permissions: Grants::from_acceptance(perms, perms).unwrap(),
            settings: Map::new(),
        }
    }

    fn host(dir: &Path, services: Arc<FakeServices>) -> ExtensionHost {
        ExtensionHost::new(
            Arc::new(WasmRuntime::new(50_000_000)),
            services,
            Arc::new(FakeHttp),
            dir.join("data"),
            Limits {
                call_timeout: Duration::from_secs(5),
                memory_bytes: 8 * 1024 * 1024,
            },
        )
    }

    #[test]
    fn demarrer_appeler_arreter() {
        let d = tempfile::tempdir().unwrap();
        let services = Arc::new(FakeServices::default());
        let h = host(d.path(), services.clone());
        let e = extension(
            &d.path().join("a"),
            "test.echo",
            crate::wasm::tests::ECHO_WAT,
            &[],
        );
        h.sync(std::slice::from_ref(&e));
        assert_eq!(h.call("test.echo", "x", Value::Null).unwrap(), 42);
        assert_eq!(
            h.call("test.echo", "now", Value::Null)
                .unwrap()
                .as_i64()
                .map(|v| v > 0),
            Some(true)
        );

        // boucle infinie : arrêtée, signalée, le reste continue
        assert_eq!(
            h.call("test.echo", "loop", Value::Null),
            Err(RuntimeError::Timeout)
        );
        let st = lock(&services.statuses).clone();
        assert_eq!(st.last().unwrap().status, ExtensionStatus::Crashed);

        // désactivée : plus d'instance
        let mut off = e.clone();
        off.enabled = false;
        h.sync(&[off]);
        assert!(h.get("test.echo").is_none());
        assert!(h.call("test.echo", "x", Value::Null).is_err());
    }

    #[test]
    fn module_invalide_signale_sans_planter() {
        let d = tempfile::tempdir().unwrap();
        let services = Arc::new(FakeServices::default());
        let h = host(d.path(), services.clone());
        let e = extension(&d.path().join("b"), "test.bad", "(module)", &[]);
        h.sync(&[e]);
        assert!(h.get("test.bad").is_none());
        assert_eq!(lock(&services.statuses)[0].status, ExtensionStatus::Crashed);
    }

    #[test]
    fn stockage_isole_et_borne() {
        let d = tempfile::tempdir().unwrap();
        let inner_host = host(d.path(), Arc::new(FakeServices::default()));
        let mut real = RealHost {
            id: "a".into(),
            name: "A".into(),
            host: Arc::downgrade(&inner_host.0),
            settings: Arc::default(),
            storage: d.path().join("data/a.json"),
            generation: 0,
            timers: Arc::default(),
            notified: VecDeque::new(),
        };
        real.call(HostCall::StorageSet {
            key: "k".into(),
            value: Value::from("v"),
        })
        .unwrap();
        assert_eq!(
            real.call(HostCall::StorageGet { key: "k".into() }).unwrap(),
            "v"
        );
        let big = "x".repeat(MAX_STORAGE + 1);
        assert!(real
            .call(HostCall::StorageSet {
                key: "big".into(),
                value: Value::from(big)
            })
            .is_err());
        for _ in 0..MAX_NOTIFY_PER_MINUTE {
            real.call(HostCall::Notify {
                text: "x".into(),
                level: None,
                actions: vec![],
            })
            .unwrap();
        }
        assert!(real
            .call(HostCall::Notify {
                text: "spam".into(),
                level: None,
                actions: vec![]
            })
            .is_err());
    }
}
