//! Extensions livrées (vrais modules WASM du dépôt) et thèmes, vus par l'API.

mod common;

use axum::http::StatusCode;
use serde_json::{json, Value};

use common::{TestApp, Who};

fn repo(rel: &str) -> String {
    std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../")
        .join(rel)
        .to_string_lossy()
        .into_owned()
}

async fn admin(app: &TestApp) -> Who {
    let r = app.pair().await;
    app.create_profile(&r, "Marc", 35, false).await;
    r
}

async fn install(app: &TestApp, r: &Who, rel: &str, perms: Value) -> Value {
    let (s, e) = app
        .post(
            "/api/extensions",
            json!({"path": repo(rel), "accept_permissions": perms}),
            r,
        )
        .await;
    assert_eq!(s, StatusCode::CREATED, "{e}");
    e
}

#[tokio::test(flavor = "multi_thread")]
async fn minuteur_sur_l_accueil() {
    let app = TestApp::new();
    let r = admin(&app).await;
    let (_, inspect) = app
        .post(
            "/api/extensions/inspect",
            json!({"path": repo("extensions/sleeptimer")}),
            &r,
        )
        .await;
    let perms: Vec<&str> = inspect["permissions"]
        .as_array()
        .unwrap()
        .iter()
        .map(|p| p["id"].as_str().unwrap())
        .collect();
    assert!(
        !perms.contains(&"network"),
        "le minuteur n'a pas besoin d'internet"
    );
    install(&app, &r, "extensions/sleeptimer", json!(perms)).await;

    let (_, home) = app.get("/api/home", &r).await;
    let w = &home["widgets"][0];
    assert_eq!(w["extension_id"], "tv.gloubi.sleeptimer");
    assert_eq!(w["content"]["primary"], "Inactif");

    let (s, card) = app
        .post(
            "/api/extensions/tv.gloubi.sleeptimer/action",
            json!({"action": "start_15"}),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::OK, "{card}");
    assert_eq!(card["primary"], "15:00");

    // désactivée : plus de widget, appels refusés
    let (_, _) = app
        .patch(
            "/api/extensions/tv.gloubi.sleeptimer",
            json!({"enabled": false}),
            &r,
        )
        .await;
    let (_, home) = app.get("/api/home", &r).await;
    assert_eq!(home["widgets"], json!([]));
    let (s, _) = app
        .post(
            "/api/extensions/tv.gloubi.sleeptimer/action",
            json!({"action": "cancel"}),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::NOT_FOUND);
}

#[tokio::test(flavor = "multi_thread")]
async fn source_reservee_aux_profils_sans_restriction() {
    let app = TestApp::new();
    let r = admin(&app).await;
    install(
        &app,
        &r,
        "extensions/archive",
        json!(["network", "storage"]),
    )
    .await;
    let (_, list) = app.get("/api/extensions/sources", &r).await;
    assert_eq!(list["sources"][0]["id"], "tv.gloubi.archive");
    // Racine : les collections, sans réseau.
    let (s, page) = app
        .get("/api/extensions/tv.gloubi.archive/browse?path=/", &r)
        .await;
    assert_eq!(s, StatusCode::OK, "{page}");
    assert_eq!(page["items"].as_array().unwrap().len(), 4);

    // un enfant ne voit ni la source ni son catalogue
    app.create_profile(&r, "Léa", 8, true).await;
    let (_, list) = app.get("/api/extensions/sources", &r).await;
    assert_eq!(list["sources"], json!([]));
    let (s, b) = app
        .get("/api/extensions/tv.gloubi.archive/browse?path=/", &r)
        .await;
    assert_eq!(s, StatusCode::FORBIDDEN);
    assert_eq!(b["error"]["code"], "content_restricted");
}

#[tokio::test(flavor = "multi_thread")]
async fn vignettes_relayees_seulement_vers_les_domaines_de_la_source() {
    let app = TestApp::new();
    let r = admin(&app).await;
    install(
        &app,
        &r,
        "extensions/archive",
        json!(["network", "storage"]),
    )
    .await;
    let img = |url: &str| {
        format!(
            "/api/extensions/tv.gloubi.archive/image?url={}",
            url.replace(':', "%3A").replace('/', "%2F")
        )
    };
    // Un autre site que ceux déclarés : refusé, sans requête.
    let (s, b) = app.get(&img("https://exemple.com/a.jpg"), &r).await;
    assert_eq!(s, StatusCode::NOT_FOUND, "{b}");
    assert_eq!(b["error"]["code"], "image_unavailable");
    // Ni http en clair, ni fichier local.
    let (s, _) = app.get(&img("http://archive.org/a.jpg"), &r).await;
    assert_eq!(s, StatusCode::UNPROCESSABLE_ENTITY);
    let (s, _) = app.get(&img("file:///etc/passwd"), &r).await;
    assert_eq!(s, StatusCode::UNPROCESSABLE_ENTITY);
    // Une extension inconnue ou qui n'est pas une source : rien.
    let (s, _) = app
        .get(
            "/api/extensions/tv.gloubi.omdb/image?url=https%3A%2F%2Farchive.org%2Fa",
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::NOT_FOUND);
    // Un enfant : non.
    app.create_profile(&r, "Léa", 8, true).await;
    let (s, _) = app
        .get(&img("https://archive.org/services/img/x"), &r)
        .await;
    assert_eq!(s, StatusCode::FORBIDDEN);
}

#[tokio::test(flavor = "multi_thread")]
async fn secret_jamais_renvoye_et_reglage_type() {
    let app = TestApp::new();
    let r = admin(&app).await;
    let e = install(&app, &r, "extensions/omdb", json!(["network", "storage"])).await;
    assert_eq!(e["settings"]["api_key"], "");
    assert_eq!(e["settings_schema"][0]["type"], "secret");
    // Où obtenir la clé : un lien que les apps proposent.
    assert_eq!(
        e["settings_schema"][0]["help_url"],
        "https://www.omdbapi.com/apikey.aspx"
    );
    assert_eq!(e["domains"], json!(["omdbapi.com", "media-amazon.com"]));
    let (_, e) = app
        .patch(
            "/api/extensions/tv.gloubi.omdb",
            json!({"settings": {"api_key": "abc123"}}),
            &r,
        )
        .await;
    assert_eq!(e["settings"]["api_key"], "••••••••");
    // renvoyer le masque ne change pas la clé
    let (_, e) = app
        .patch(
            "/api/extensions/tv.gloubi.omdb",
            json!({"settings": {"api_key": "••••••••", "show_box_office": false}}),
            &r,
        )
        .await;
    assert_eq!(e["settings"]["show_box_office"], false);
    let (s, _) = app
        .patch(
            "/api/extensions/tv.gloubi.omdb",
            json!({"settings": {"show_box_office": "oui"}}),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::UNPROCESSABLE_ENTITY);
}

#[tokio::test(flavor = "multi_thread")]
async fn extension_en_boucle_arretee_sans_bloquer_le_reste() {
    let app = TestApp::new();
    let r = admin(&app).await;
    install(&app, &r, "extensions/tests/loop", json!(["ui.home"])).await;
    let t = std::time::Instant::now();
    let (s, home) = app.get("/api/home", &r).await;
    assert_eq!(s, StatusCode::OK);
    assert!(home["widgets"][0]["content"].is_null());
    assert!(t.elapsed() < std::time::Duration::from_secs(15));
    let (_, e) = app.get("/api/extensions/test.loop", &r).await;
    assert_eq!(e["status"], "crashed");
    assert!(e["last_error"].as_str().unwrap().contains("bloquée"));
    // le reste de l'API répond
    let (s, _) = app.get("/api/media", &r).await;
    assert_eq!(s, StatusCode::OK);
    // réactiver la relance
    let (_, e) = app
        .patch("/api/extensions/test.loop", json!({"enabled": true}), &r)
        .await;
    assert_eq!(e["status"], "ok");
}

#[tokio::test]
async fn themes_valides_et_fichiers_proteges() {
    let app = TestApp::new();
    let r = admin(&app).await;
    let (_, list) = app.get("/api/themes", &r).await;
    let names: Vec<&str> = list["themes"]
        .as_array()
        .unwrap()
        .iter()
        .map(|t| t["name"].as_str().unwrap())
        .collect();
    assert_eq!(names, ["Gloubi Pop", "Nuit"]);
    let (s, t) = app.get("/api/themes/alternative", &r).await;
    assert_eq!(s, StatusCode::OK, "{t}");
    assert_eq!(t["typography"]["font_family"], "Fredoka");
    assert_eq!(t["home"]["layout"], "hero");

    let (s, font) = app
        .get("/api/themes/alternative/files/fonts/Fredoka.ttf", &Who::Tv)
        .await;
    assert_eq!(s, StatusCode::OK);
    assert!(font.is_string(), "binaire");
    for bad in [
        "/api/themes/alternative/files/theme.json",
        "/api/themes/alternative/files/fonts/../theme.json",
        "/api/themes/alternative/files/fonts/OFL.txt",
        "/api/themes/..%2F..%2Fcrates/files/fonts/x.ttf",
        "/api/themes/nope",
    ] {
        let (s, _) = app.get(bad, &r).await;
        assert_eq!(s, StatusCode::NOT_FOUND, "{bad}");
    }
    let (s, _) = app
        .patch("/api/me/preferences", json!({"theme": "inconnu"}), &r)
        .await;
    assert_eq!(s, StatusCode::UNPROCESSABLE_ENTITY);
    let (s, b) = app
        .patch("/api/me/preferences", json!({"theme": "alternative"}), &r)
        .await;
    assert_eq!(s, StatusCode::OK, "{b}");
}

#[tokio::test(flavor = "multi_thread")]
async fn cle_d_api_donnee_les_films_sont_recherches_de_nouveau() {
    let app = TestApp::new();
    let r = admin(&app).await;
    // Une source (Archive) réglée : pas de scan.
    install(
        &app,
        &r,
        "extensions/archive",
        json!(["network", "storage"]),
    )
    .await;
    let (_, scan) = app.get("/api/library/scan", &r).await;
    assert!(scan["started_at"].is_null(), "{scan}");

    // OMDb installée, puis sa clé : les médias non identifiés sont
    // cherchés de nouveau (scan, puis enrichissement) sans attendre.
    install(&app, &r, "extensions/omdb", json!(["network", "storage"])).await;
    let (_, first) = app.get("/api/library/scan", &r).await;
    assert!(!first["started_at"].is_null(), "{first}");
    wait_scan(&app, &r).await;
    app.advance(60);
    let (s, _) = app
        .patch(
            "/api/extensions/tv.gloubi.omdb",
            json!({"settings": {"api_key": "abc123"}}),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::OK);
    let (_, again) = app.get("/api/library/scan", &r).await;
    assert_ne!(again["started_at"], first["started_at"], "{again}");
    wait_scan(&app, &r).await;

    // Désactiver ne relance rien.
    let (_, before) = app.get("/api/library/scan", &r).await;
    app.advance(60);
    app.patch(
        "/api/extensions/tv.gloubi.omdb",
        json!({"enabled": false}),
        &r,
    )
    .await;
    let (_, after) = app.get("/api/library/scan", &r).await;
    assert_eq!(after["started_at"], before["started_at"]);
}

async fn wait_scan(app: &TestApp, r: &Who) {
    for _ in 0..200 {
        let (_, s) = app.get("/api/library/scan", r).await;
        if s["running"] == false {
            return;
        }
        tokio::time::sleep(std::time::Duration::from_millis(10)).await;
    }
    panic!("le scan ne finit pas");
}
