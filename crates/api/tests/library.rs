//! Sources, scan réel d'un dossier, extensions.

mod common;

use std::fs;
use std::time::Duration;

use axum::http::StatusCode;
use serde_json::{json, Value};

use common::{TestApp, Who};

async fn admin(app: &TestApp) -> Who {
    let r = app.pair().await;
    app.create_profile(&r, "Marc", 35, false).await;
    r
}

async fn wait_scan(app: &TestApp, who: &Who) -> Value {
    for _ in 0..100 {
        let (_, s) = app.get("/api/library/scan", who).await;
        if s["running"] == false && s["finished_at"].is_string() {
            return s;
        }
        tokio::time::sleep(Duration::from_millis(50)).await;
    }
    panic!("scan trop long");
}

fn file_uri(p: &std::path::Path) -> String {
    format!("file://{}", p.to_string_lossy().replace('\\', "/"))
}

#[tokio::test]
async fn sources_au_format_des_fixtures() {
    let app = TestApp::new();
    let r = admin(&app).await;
    let dir = app.dir.path().join("Musique");
    fs::create_dir_all(&dir).unwrap();

    // nom et protocole facultatifs : déduits de l'URI
    let (s, src) = app
        .post("/api/sources", json!({"uri": file_uri(&dir)}), &r)
        .await;
    assert_eq!(s, StatusCode::CREATED, "{src}");
    common::assert_same_shape(&src, &common::fixture("sources/create_response.json"), "$");
    assert_eq!(src["name"], "Musique");
    assert_eq!(src["protocol"], "local");
    assert_eq!(src["media_count"], 0);
    wait_scan(&app, &r).await;

    let (s, b) = app
        .post("/api/sources", json!({"uri": file_uri(&dir)}), &r)
        .await;
    assert_eq!(s, StatusCode::CONFLICT);
    assert_eq!(b["error"]["code"], "source_exists");

    let (_, list) = app.get("/api/sources", &r).await;
    common::assert_same_shape(&list, &common::fixture("sources/list.json"), "$");

    // un dossier ciblé
    let (s, b) = app
        .post("/api/sources/scan", json!({"uris": [file_uri(&dir)]}), &r)
        .await;
    assert_eq!(s, StatusCode::ACCEPTED, "{b}");
    common::assert_same_shape(&b, &common::fixture("sources/scan_response.json"), "$");
    assert_eq!(b["scanning"][0]["id"], src["id"]);
    wait_scan(&app, &r).await;

    // sans corps : tous les dossiers
    let (s, b) = app.post("/api/sources/scan", json!(null), &r).await;
    assert_eq!(s, StatusCode::ACCEPTED);
    assert_eq!(b["scanning"].as_array().unwrap().len(), 1);
    wait_scan(&app, &r).await;

    // dossier inconnu : rien n'est lancé
    let (s, b) = app
        .post(
            "/api/sources/scan",
            json!({"uris": ["file:///nulle/part"]}),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::UNPROCESSABLE_ENTITY);
    assert_eq!(b["error"]["code"], "validation_failed");
}

#[tokio::test]
async fn ajouter_une_source_et_scanner() {
    let app = TestApp::new();
    let r = admin(&app).await;
    let media = app.dir.path().join("media");
    fs::create_dir_all(media.join("Films")).unwrap();
    fs::create_dir_all(media.join("Séries/Série Démo/Saison 1")).unwrap();
    fs::write(media.join("Films/Sintel (2010).mkv"), b"sintel").unwrap();
    fs::write(media.join("Films/big_buck_bunny_1080p.mp4"), b"bunny").unwrap();
    fs::write(
        media.join("Séries/Série Démo/Saison 1/Série Démo - S01E01.mkv"),
        b"ep1",
    )
    .unwrap();
    fs::write(media.join("Films/notes.txt"), b"x").unwrap();

    let (s, src) = app
        .post(
            "/api/sources",
            json!({"name": "Démo", "protocol": "local", "uri": file_uri(&media)}),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::CREATED, "{src}");
    let sid = src["id"].as_i64().unwrap();
    assert_eq!(src["has_credentials"], false);

    let scan = wait_scan(&app, &r).await;
    assert_eq!(scan["added"], 3, "{scan}");
    assert!(
        scan["enriched"].as_u64().unwrap() >= 2,
        "catalogue démo : {scan}"
    );

    let (_, list) = app.get("/api/media?kind=movie", &r).await;
    let titles: Vec<_> = list["items"]
        .as_array()
        .unwrap()
        .iter()
        .map(|i| i["title"].as_str().unwrap())
        .collect();
    assert_eq!(titles, ["Big Buck Bunny", "Sintel"]);
    let sintel_id = list["items"][1]["id"].as_i64().unwrap();
    assert!(list["items"]
        .as_array()
        .unwrap()
        .iter()
        .all(|i| i["match_status"] == "auto"));
    let (_, series) = app.get("/api/media?kind=series", &r).await;
    assert_eq!(series["items"][0]["title"], "Série Démo");

    let (_, srcs) = app.get("/api/sources", &r).await;
    assert_eq!(srcs["sources"][0]["status"], "online");

    // fichier supprimé : gardé, marqué disparu, plus listé
    fs::remove_file(media.join("Films/Sintel (2010).mkv")).unwrap();
    let (s, _) = app
        .post(&format!("/api/sources/{sid}/scan"), json!(null), &r)
        .await;
    assert_eq!(s, StatusCode::ACCEPTED);
    let scan = wait_scan(&app, &r).await;
    assert_eq!(scan["missing"], 1, "{scan}");
    assert_eq!(scan["phase"], Value::Null, "plus d'étape une fois fini");
    assert_eq!(scan["processed"], scan["total"]);
    let (_, list) = app.get("/api/media?kind=movie", &r).await;
    assert!(list["items"]
        .as_array()
        .unwrap()
        .iter()
        .all(|i| i["title"] != "Sintel"));
    let (_, sintel) = app.get(&format!("/api/media/{sintel_id}"), &r).await;
    assert_eq!(sintel["status"], "missing", "{sintel}");

    // dossier racine supprimé : rien n'est marqué disparu de plus
    fs::remove_dir_all(&media).unwrap();
    app.post("/api/library/scan", json!(null), &r).await;
    let scan = wait_scan(&app, &r).await;
    assert_eq!(scan["missing"], 0);
    assert!(!scan["errors"].as_array().unwrap().is_empty());

    // suppression de la source
    assert_eq!(
        app.delete(&format!("/api/sources/{sid}"), &r).await.0,
        StatusCode::NO_CONTENT
    );
    let (_, list) = app.get("/api/media", &r).await;
    assert_eq!(list["total"], 0);
}

#[tokio::test]
async fn sources_reservees_aux_adultes_et_identifiants_caches() {
    let app = TestApp::new();
    let r = app.pair().await;
    app.create_profile(&r, "Léa", 10, true).await;
    let (s, b) = app
        .post(
            "/api/sources",
            json!({"name": "NAS", "protocol": "smb", "uri": "smb://nas/films"}),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::FORBIDDEN);
    assert_eq!(b["error"]["code"], "settings_forbidden");
    // même la liste est réservée aux adultes (contrat fixtures/README.md)
    for path in ["/api/sources", "/api/sources/1"] {
        let (s, b) = app.get(path, &r).await;
        assert_eq!(s, StatusCode::FORBIDDEN, "{path}");
        assert_eq!(b["error"]["code"], "settings_forbidden", "{path}");
    }
    // l'invité, lui, peut régler les dossiers (sans compte, personne ne
    // pourrait en ajouter)
    app.post("/api/session/profile", json!({"type": "guest"}), &r)
        .await;
    let (s, b) = app.get("/api/sources", &r).await;
    assert_eq!(s, StatusCode::OK, "{b}");
    let (s, b) = app.post("/api/sources/scan", json!(null), &r).await;
    assert_eq!(s, StatusCode::ACCEPTED, "{b}");
    // sans profil choisi : on demande d'abord un profil
    app.delete("/api/session/profile", &r).await;
    let (_, b) = app.get("/api/sources", &r).await;
    assert_eq!(b["error"]["code"], "profile_required");

    let r = admin(&app).await;
    let (s, b) = app
        .post(
            "/api/sources",
            json!({"name": "NAS", "protocol": "smb", "uri": "smb://nas/films",
                   "credentials": {"username": "marc", "password": "TresSecret"}}),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::CREATED, "{b}");
    assert_eq!(b["has_credentials"], true);
    assert!(!b.to_string().contains("TresSecret"), "jamais renvoyé");
    let id = b["id"].as_i64().unwrap();
    wait_scan(&app, &r).await; // partage non monté : statut offline, sans planter
    let (_, src) = app.get(&format!("/api/sources/{id}"), &r).await;
    assert_eq!(src["status"], "offline");
    let (_, b) = app
        .patch(
            &format!("/api/sources/{id}"),
            json!({"credentials": null}),
            &r,
        )
        .await;
    assert_eq!(b["has_credentials"], false);

    let (s, b) = app
        .post(
            "/api/sources",
            json!({"name": "X", "protocol": "smb", "uri": "file:///x"}),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::UNPROCESSABLE_ENTITY);
    assert!(b["error"]["details"]["fields"]["uri"].is_string());
    let (s, b) = app
        .post(
            "/api/sources",
            json!({"name": "NAS2", "protocol": "smb", "uri": "smb://nas/films"}),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::CONFLICT);
    assert_eq!(b["error"]["code"], "source_exists");
}

fn write_extension(dir: &std::path::Path, version: &str) {
    fs::create_dir_all(dir).unwrap();
    fs::write(
        dir.join("manifest.toml"),
        format!(
            "id = \"weather.widget\"\nname = \"Météo\"\nversion = \"{version}\"\nauthor = \"Équipe\"\n\
             type = \"widget\"\npermissions = [\"network\", \"ui.home\"]\ndomains = [\"open-meteo.com\"]\n\n[settings]\ncity = \"Paris\"\n"
        ),
    )
    .unwrap();
    fs::write(dir.join("extension.wasm"), b"\0asm\x01\0\0\0").unwrap();
}

#[tokio::test]
async fn cycle_de_vie_d_une_extension() {
    let app = TestApp::new();
    let r = admin(&app).await;
    let catalog = app.dir.path().join("catalog");
    write_extension(&catalog.join("weather"), "1.0.0");

    let (s, cat) = app.get("/api/extensions/catalog", &r).await;
    assert_eq!(s, StatusCode::OK);
    let entry = &cat["extensions"][0];
    assert_eq!(entry["id"], "weather.widget");
    assert_eq!(entry["permissions"][0]["description"], "Accéder à internet");
    let path = entry["path"].as_str().unwrap().to_string();

    let (s, e) = app
        .post(
            "/api/extensions",
            json!({"path": path, "accept_permissions": ["network", "ui.home"]}),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::CREATED, "{e}");
    assert_eq!(e["enabled"], true);
    assert_eq!(e["status"], "ok");

    // widget sur l'accueil
    let (_, home) = app.get("/api/home", &r).await;
    assert_eq!(home["widgets"][0]["extension_id"], "weather.widget");

    // réglages, désactivation
    let (_, e) = app
        .patch(
            "/api/extensions/weather.widget",
            json!({"settings": {"city": "Lyon"}, "enabled": false}),
            &r,
        )
        .await;
    assert_eq!(e["settings"]["city"], "Lyon");
    assert_eq!(e["enabled"], false);
    let (_, home) = app.get("/api/home", &r).await;
    assert_eq!(home["widgets"], json!([]));
    let (s, _) = app
        .patch(
            "/api/extensions/weather.widget",
            json!({"settings": {"inconnu": 1}}),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::UNPROCESSABLE_ENTITY);

    // mise à jour sans redémarrer, réglages gardés
    let v2 = app.dir.path().join("v2");
    write_extension(&v2, "1.1.0");
    let (s, e) = app
        .post(
            "/api/extensions/weather.widget/update",
            json!({"path": v2.to_string_lossy(), "accept_permissions": ["network"]}),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::OK, "{e}");
    assert_eq!(e["version"], "1.1.0");
    assert_eq!(e["settings"]["city"], "Lyon");
    let ui = e["permissions"]
        .as_array()
        .unwrap()
        .iter()
        .find(|p| p["id"] == "ui.home")
        .unwrap()
        .clone();
    assert_eq!(ui["granted"], false);

    // déjà installée
    let (s, b) = app.post("/api/extensions", json!({"path": path}), &r).await;
    assert_eq!(s, StatusCode::CONFLICT);
    assert_eq!(b["error"]["code"], "extension_already_installed");

    // désinstallation
    assert_eq!(
        app.delete("/api/extensions/weather.widget", &r).await.0,
        StatusCode::NO_CONTENT
    );
    let (_, list) = app.get("/api/extensions", &r).await;
    assert_eq!(list["extensions"], json!([]));
    assert_eq!(
        app.get("/api/extensions/weather.widget", &r).await.0,
        StatusCode::NOT_FOUND
    );
}

#[tokio::test]
async fn paquet_invalide() {
    let app = TestApp::new();
    let r = admin(&app).await;
    let bad = app.dir.path().join("bad");
    fs::create_dir_all(&bad).unwrap();
    let (s, b) = app
        .post(
            "/api/extensions",
            json!({"path": bad.to_string_lossy()}),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::UNPROCESSABLE_ENTITY);
    assert_eq!(b["error"]["code"], "extension_invalid");
    let (s, _) = app
        .post("/api/extensions", json!({"path": "/n/existe/pas"}), &r)
        .await;
    assert_eq!(s, StatusCode::UNPROCESSABLE_ENTITY);
}

#[tokio::test]
async fn scan_des_seuls_dossiers_demandes_et_annulation() {
    let app = TestApp::new();
    let r = admin(&app).await;
    let mut uris = Vec::new();
    for name in ["Films", "Séries", "Musique"] {
        let dir = app.dir.path().join(name);
        fs::create_dir_all(&dir).unwrap();
        let (s, _) = app
            .post("/api/sources", json!({"uri": file_uri(&dir)}), &r)
            .await;
        assert_eq!(s, StatusCode::CREATED);
        wait_scan(&app, &r).await;
        uris.push(file_uri(&dir));
    }
    let scanned_at = |list: &Value, uri: &str| {
        list["sources"]
            .as_array()
            .unwrap()
            .iter()
            .find(|s| s["uri"] == uri)
            .unwrap()["last_scan_at"]
            .clone()
    };
    let (_, before) = app.get("/api/sources", &r).await;
    tokio::time::sleep(Duration::from_millis(1100)).await; // dates à la seconde

    // deux dossiers sur trois : le troisième n'est pas rescanné
    let (s, b) = app
        .post("/api/sources/scan", json!({"uris": [uris[0], uris[2]]}), &r)
        .await;
    assert_eq!(s, StatusCode::ACCEPTED);
    assert_eq!(b["scanning"].as_array().unwrap().len(), 2);
    let scan = wait_scan(&app, &r).await;
    common::assert_same_shape(&scan, &common::fixture("library/scan_status.json"), "$");
    let (_, after) = app.get("/api/sources", &r).await;
    assert_ne!(scanned_at(&after, &uris[0]), scanned_at(&before, &uris[0]));
    assert_eq!(scanned_at(&after, &uris[1]), scanned_at(&before, &uris[1]));
    assert_ne!(scanned_at(&after, &uris[2]), scanned_at(&before, &uris[2]));

    // annuler sans scan en cours : rien à faire
    assert_eq!(
        app.delete("/api/library/scan", &r).await.0,
        StatusCode::NO_CONTENT
    );
}

/// Comme `Uri.file(...).toString()` côté Dart : espaces, parenthèses et
/// accents encodés en `%XX`.
fn encoded_file_uri(p: &std::path::Path) -> String {
    let mut out = String::new();
    for b in file_uri(p).bytes() {
        if b.is_ascii_alphanumeric() || b"/:._-".contains(&b) {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{b:02X}"));
        }
    }
    out
}

#[tokio::test]
async fn dossier_avec_espaces_et_accents_adresse_encodee() {
    let app = TestApp::new();
    let r = admin(&app).await;
    let media = app.dir.path().join("Mes séries (2013) S01");
    fs::create_dir_all(&media).unwrap();
    fs::write(media.join("Nathan for You - S01E01.mkv"), b"ep1").unwrap();
    fs::write(media.join("Nathan for You - S01E02.mkv"), b"ep2").unwrap();
    let uri = encoded_file_uri(&media);
    assert!(uri.contains("%20"), "{uri}");

    let (s, src) = app.post("/api/sources", json!({"uri": uri}), &r).await;
    assert_eq!(s, StatusCode::CREATED, "{src}");
    let scan = wait_scan(&app, &r).await;
    assert_eq!(scan["added"], 2, "{scan}");
    let (_, list) = app.get("/api/sources", &r).await;
    let source = &list["sources"][0];
    assert_eq!(source["status"], "online", "{list}");
    assert!(!source["uri"].as_str().unwrap().contains('%'), "{list}");

    // Relancer le scan avec l'adresse encodée : le dossier est reconnu.
    let (s, body) = app
        .post("/api/sources/scan", json!({"uris": [uri]}), &r)
        .await;
    assert_eq!(s, StatusCode::ACCEPTED, "{body}");
    let scan = wait_scan(&app, &r).await;
    assert_eq!(scan["unchanged"], 2, "{scan}");
}

#[tokio::test]
async fn scan_depuis_zero_vide_la_mediatheque_puis_rescanne() {
    let app = TestApp::new();
    let r = admin(&app).await;
    let media = app.dir.path().join("zero");
    fs::create_dir_all(&media).unwrap();
    fs::write(media.join("Sintel (2010).mkv"), b"sintel").unwrap();
    fs::write(media.join("big_buck_bunny_1080p.mp4"), b"bunny").unwrap();
    app.post("/api/sources", json!({"uri": file_uri(&media)}), &r)
        .await;
    wait_scan(&app, &r).await;
    let (_, list) = app.get("/api/media?kind=movie", &r).await;
    let ids: Vec<i64> = list["items"]
        .as_array()
        .unwrap()
        .iter()
        .map(|i| i["id"].as_i64().unwrap())
        .collect();
    assert_eq!(ids.len(), 2, "{list}");
    let (s, _) = app
        .put(
            &format!("/api/media/{}/progress", ids[1]),
            json!({"position_s": 100}),
            &r,
        )
        .await;
    assert!(s.is_success());
    // Fichier disparu : un scan normal le garde (marqué disparu) en base.
    fs::remove_file(media.join("Sintel (2010).mkv")).unwrap();

    // Un dossier précis : refusé, le reset porte sur tout.
    let (s, b) = app
        .post(
            "/api/sources/scan",
            json!({"reset": true, "uris": [file_uri(&media)]}),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::UNPROCESSABLE_ENTITY, "{b}");

    let (s, b) = app
        .post("/api/sources/scan", json!({"reset": true}), &r)
        .await;
    assert_eq!(s, StatusCode::ACCEPTED, "{b}");
    assert_eq!(b["scanning"].as_array().unwrap().len(), 1);
    let scan = wait_scan(&app, &r).await;
    assert_eq!(scan["added"], 1, "tout est rajouté depuis zéro : {scan}");
    assert_eq!(scan["missing"], 0, "{scan}");

    let (_, list) = app.get("/api/media?kind=movie", &r).await;
    let titles: Vec<_> = list["items"]
        .as_array()
        .unwrap()
        .iter()
        .map(|i| i["title"].as_str().unwrap())
        .collect();
    assert_eq!(titles, ["Big Buck Bunny"]);
    // Les anciennes lignes sont parties, la source reste.
    for id in ids {
        let (s, _) = app.get(&format!("/api/media/{id}"), &r).await;
        assert_eq!(s, StatusCode::NOT_FOUND);
    }
    let (_, cont) = app.get("/api/media/continue", &r).await;
    assert!(!cont.to_string().contains("Sintel"), "{cont}");
    let (_, srcs) = app.get("/api/sources", &r).await;
    assert_eq!(srcs["sources"].as_array().unwrap().len(), 1);
}
