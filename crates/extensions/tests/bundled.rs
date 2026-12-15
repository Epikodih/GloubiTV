//! Les extensions livrées (`extensions/`) et celles de test
//! (`extensions/tests/`), chargées par le vrai moteur WASM avec un faux
//! media center et un faux réseau.
//!
//! Les `.wasm` sont produits par `scripts/build-extensions.sh`.

use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use serde_json::{json, Value};

use epikodi_domain::extension::{Extension, ExtensionStatus, Grants};
use epikodi_domain::ports::ExtensionRepo;
use epikodi_extensions::host::{
    ExtensionHost, HostServices, HttpFetch, HttpResponse, Notification,
};
use epikodi_extensions::lifecycle::ExtensionManager;
use epikodi_extensions::runtime::{Limits, RuntimeError};
use epikodi_extensions::supervisor::StatusChange;
use epikodi_extensions::wasm::WasmRuntime;
use epikodi_storage::Store;

fn root() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../../extensions")
}

#[derive(Default)]
struct Services {
    statuses: Mutex<Vec<StatusChange>>,
    playback: Mutex<Vec<String>>,
    notes: Mutex<Vec<Notification>>,
}

impl HostServices for Services {
    fn library_search(&self, _: &str, _: u32) -> Result<Value, String> {
        Ok(json!([{ "title": "secret" }]))
    }
    fn library_get(&self, id: i64) -> Result<Value, String> {
        Ok(json!({ "id": id }))
    }
    fn playback(&self, action: &str, _: Option<i64>) -> Result<Value, String> {
        self.playback.lock().unwrap().push(action.into());
        Ok(Value::Null)
    }
    fn playback_state(&self) -> Result<Value, String> {
        Ok(json!({ "status": "playing", "volume": 80 }))
    }
    fn notify(&self, n: Notification) {
        self.notes.lock().unwrap().push(n);
    }
    fn widget_changed(&self, _: &str) {}
    fn status_changed(&self, c: StatusChange) {
        self.statuses.lock().unwrap().push(c);
    }
}

/// Faux réseau : répond comme archive.org, note chaque URL demandée.
#[derive(Default)]
struct Net(Mutex<Vec<String>>);

impl HttpFetch for Net {
    fn get(&self, url: &str) -> Result<HttpResponse, String> {
        self.0.lock().unwrap().push(url.into());
        let body = if url.contains("advancedsearch") {
            json!({"response": {"numFound": 1, "docs": [
                {"identifier": "nosferatu_1922", "title": "Nosferatu", "year": "1922"}]}})
        } else if url.contains("/metadata/") {
            json!({"metadata": {"title": "Nosferatu", "year": "1922"},
                   "files": [{"name": "nosferatu.mp4", "format": "h.264", "length": "5640"}]})
        } else {
            json!({})
        };
        Ok(HttpResponse {
            status: 200,
            location: None,
            body: body.to_string().into_bytes(),
        })
    }
}

fn setup() -> (tempfile::TempDir, ExtensionHost, Arc<Services>, Arc<Net>) {
    let d = tempfile::tempdir().unwrap();
    let services = Arc::new(Services::default());
    let net = Arc::new(Net::default());
    let host = ExtensionHost::new(
        Arc::new(WasmRuntime::new(200_000_000)),
        services.clone(),
        net.clone(),
        d.path().join("data"),
        Limits {
            call_timeout: Duration::from_secs(20),
            memory_bytes: 32 * 1024 * 1024,
        },
    );
    (d, host, services, net)
}

/// Installe tout depuis un dossier, en acceptant toutes les permissions.
fn install(store: &Store, d: &Path, dir: &Path) -> Extension {
    let mgr = ExtensionManager::new(store, d.join("installed"));
    let pkg = mgr.inspect(dir).unwrap();
    let all = pkg.manifest.permissions.clone();
    drop(pkg);
    mgr.install(dir, &all).unwrap()
}

#[test]
fn catalogue_local_des_trois_extensions() {
    let store = Store::in_memory();
    let d = tempfile::tempdir().unwrap();
    let mgr = ExtensionManager::new(&store, d.path().join("installed"));
    let ids: Vec<String> = mgr
        .catalog(&root())
        .into_iter()
        .map(|(_, m)| m.id)
        .collect();
    assert_eq!(
        ids,
        [
            "tv.gloubi.archive",
            "tv.gloubi.sleeptimer",
            "tv.gloubi.omdb"
        ],
        "triées par nom : Internet Archive, Minuteur de veille, OMDb"
    );
}

#[test]
fn trois_extensions_de_types_differents() {
    let (d, host, services, net) = setup();
    let store = Store::in_memory();
    for n in ["archive", "omdb", "sleeptimer"] {
        install(&store, d.path(), &root().join(n));
    }
    host.sync(&store.list_extensions().unwrap());

    // source : collections sans réseau, puis une page et le flux
    let root_page = host
        .call("tv.gloubi.archive", "list_items", json!({"path": "/"}))
        .unwrap();
    assert_eq!(root_page["items"].as_array().unwrap().len(), 4);
    let page = host
        .call(
            "tv.gloubi.archive",
            "list_items",
            json!({"path": "/feature_films", "page": 1}),
        )
        .unwrap();
    assert_eq!(page["items"][0]["title"], "Nosferatu");
    let stream = host
        .call(
            "tv.gloubi.archive",
            "resolve_stream",
            json!({"id": "nosferatu_1922"}),
        )
        .unwrap();
    assert_eq!(
        stream["url"],
        "https://archive.org/download/nosferatu_1922/nosferatu.mp4"
    );

    // métadonnées : sans clé, inerte et sans réseau
    let before = net.0.lock().unwrap().len();
    let extra = host
        .call(
            "tv.gloubi.omdb",
            "details",
            json!({"media": {"kind": "movie", "title": "Nosferatu"}}),
        )
        .unwrap();
    assert_eq!(extra["error"], "Clé d'API manquante");
    assert_eq!(net.0.lock().unwrap().len(), before);

    // widget / service
    let card = host
        .call("tv.gloubi.sleeptimer", "render_widget", Value::Null)
        .unwrap();
    assert_eq!(card["primary"], "Inactif");
    let card = host
        .call(
            "tv.gloubi.sleeptimer",
            "on_action",
            json!({"action": "episodes_2"}),
        )
        .unwrap();
    assert_eq!(card["primary"], "2 médias");
    let ended = json!({"type": "playback.ended", "media": {"kind": "episode"}});
    assert!(!host.playback_event(&ended));
    assert!(
        host.playback_event(&ended),
        "2e épisode : enchaînement bloqué"
    );
    assert!(services.statuses.lock().unwrap().is_empty(), "aucune panne");
}

fn run_test_extension(
    name: &str,
    function: &str,
) -> (Result<Value, RuntimeError>, Arc<Services>, ExtensionHost) {
    let (d, host, services, _) = setup();
    let store = Store::in_memory();
    let e = install(&store, d.path(), &root().join("tests").join(name));
    host.sync(std::slice::from_ref(&e));
    let r = host.call(&e.id, function, Value::Null);
    (r, services, host)
}

#[test]
fn plantage_rattrape() {
    let (r, services, host) = run_test_extension("crash", "render_widget");
    assert!(matches!(r, Err(RuntimeError::Trap(_))), "{r:?}");
    assert_eq!(
        services.statuses.lock().unwrap()[0].status,
        ExtensionStatus::Crashed
    );
    assert!(host
        .call("test.crash", "render_widget", Value::Null)
        .is_err());
}

#[test]
fn boucle_infinie_arretee() {
    let t = std::time::Instant::now();
    let (r, services, _) = run_test_extension("loop", "render_widget");
    assert_eq!(r, Err(RuntimeError::Timeout));
    assert!(t.elapsed() < Duration::from_secs(20));
    assert_eq!(
        services.statuses.lock().unwrap()[0].status,
        ExtensionStatus::Crashed
    );
}

#[test]
fn memoire_plafonnee() {
    let (r, services, _) = run_test_extension("memory", "render_widget");
    assert_eq!(r, Err(RuntimeError::OutOfMemory));
    assert_eq!(
        services.statuses.lock().unwrap()[0].status,
        ExtensionStatus::Crashed
    );
}

#[test]
fn acces_non_declares_refuses() {
    let (r, services, _) = run_test_extension("sneaky", "render_widget");
    let r = r.unwrap();
    for key in [
        "library",
        "other_domain",
        "local_network",
        "core_api",
        "playback",
        "raw_call",
    ] {
        let msg = r[key].as_str().unwrap();
        assert_ne!(msg, "AUTORISÉ", "{key}");
    }
    assert!(r["library"]
        .as_str()
        .unwrap()
        .contains("permission refusée"));
    assert!(r["raw_call"].as_str().unwrap().contains("appel invalide"));
    assert!(services.playback.lock().unwrap().is_empty());
    assert!(
        services.statuses.lock().unwrap().is_empty(),
        "un refus n'arrête pas l'extension"
    );
}

#[test]
fn reglages_et_permissions_refusees() {
    let (d, host, _, net) = setup();
    let store = Store::in_memory();
    let mgr = ExtensionManager::new(&store, d.path().join("installed"));
    // L'utilisateur refuse le réseau à Internet Archive.
    let e = mgr
        .install(
            &root().join("archive"),
            &[epikodi_domain::extension::Permission::Storage],
        )
        .unwrap();
    assert_eq!(
        e.permissions,
        Grants::from_acceptance(
            &[
                epikodi_domain::extension::Permission::Network,
                epikodi_domain::extension::Permission::Storage
            ],
            &[epikodi_domain::extension::Permission::Storage]
        )
        .unwrap()
    );
    host.sync(&[e]);
    let err = host
        .call(
            "tv.gloubi.archive",
            "list_items",
            json!({"path": "/feature_films"}),
        )
        .unwrap_err();
    assert!(err.to_string().contains("ne répond pas"), "{err}");
    assert!(net.0.lock().unwrap().is_empty(), "aucune requête sortie");
}
