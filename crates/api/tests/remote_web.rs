//! Télécommande web servie par le cœur sur `/remote/`.

mod common;

use axum::body::Body;
use axum::extract::ConnectInfo;
use axum::http::{header, Request, StatusCode};
use common::*;
use http_body_util::BodyExt;
use std::net::SocketAddr;
use tower::ServiceExt;

/// Requête brute (en-têtes et corps tels quels, pas du JSON).
async fn raw(app: &TestApp, path: &str) -> (StatusCode, String, String, String) {
    let mut req = Request::get(path).body(Body::empty()).unwrap();
    let ip: SocketAddr = "192.168.1.50:50000".parse().unwrap();
    req.extensions_mut().insert(ConnectInfo(ip));
    let res = app.router.clone().oneshot(req).await.unwrap();
    let status = res.status();
    let h = |n| {
        res.headers()
            .get(n)
            .and_then(|v| v.to_str().ok())
            .unwrap_or("")
            .to_string()
    };
    let (ctype, location) = (h(header::CONTENT_TYPE), h(header::LOCATION));
    let body = res.into_body().collect().await.unwrap().to_bytes();
    (
        status,
        ctype,
        location,
        String::from_utf8_lossy(&body).into(),
    )
}

fn install_build(app: &TestApp) {
    let web = app.dir.path().join("remote-web");
    std::fs::create_dir_all(web.join("assets")).unwrap();
    std::fs::write(web.join("index.html"), "<html>gloubi</html>").unwrap();
    std::fs::write(web.join("main.dart.js"), "js();").unwrap();
    std::fs::write(web.join("assets/a.wasm"), [0u8, 97, 115, 109]).unwrap();
    std::fs::write(app.dir.path().join("secret.txt"), "non").unwrap();
}

#[tokio::test]
async fn page_et_fichiers_de_la_telecommande() {
    let app = TestApp::new();
    install_build(&app);

    // L'adresse du serveur seule mène à la télécommande.
    let (s, _, loc, _) = raw(&app, "/").await;
    assert_eq!(s, StatusCode::TEMPORARY_REDIRECT);
    assert_eq!(loc, "/remote/");

    let (s, ct, _, body) = raw(&app, "/remote/").await;
    assert_eq!(s, StatusCode::OK);
    assert_eq!(ct, "text/html; charset=utf-8");
    assert_eq!(body, "<html>gloubi</html>");

    // Le lien du QR (avec le code) donne la page.
    let (s, _, _, body) = raw(&app, "/remote/?sid=a3f9&code=482916").await;
    assert_eq!(s, StatusCode::OK);
    assert_eq!(body, "<html>gloubi</html>");

    let (s, ct, _, _) = raw(&app, "/remote/main.dart.js").await;
    assert_eq!(s, StatusCode::OK);
    assert!(ct.starts_with("text/javascript"));
    let (s, ct, _, _) = raw(&app, "/remote/assets/a.wasm").await;
    assert_eq!(s, StatusCode::OK);
    assert_eq!(ct, "application/wasm");

    let (s, _, _, _) = raw(&app, "/remote/absent.js").await;
    assert_eq!(s, StatusCode::NOT_FOUND);
    // Jamais en dehors du dossier du build.
    let (s, _, _, body) = raw(&app, "/remote/../secret.txt").await;
    assert_ne!(body, "non");
    assert_ne!(s, StatusCode::OK);
    let (_, _, _, body) = raw(&app, "/remote/%2e%2e/secret.txt").await;
    assert_ne!(body, "non");
}

/// `GET` avec un `If-None-Match` : statut, `ETag`, `Cache-Control`, corps.
async fn conditional(
    app: &TestApp,
    path: &str,
    etag: Option<&str>,
) -> (StatusCode, String, String, usize) {
    let mut req = Request::get(path);
    if let Some(e) = etag {
        req = req.header(header::IF_NONE_MATCH, e);
    }
    let mut req = req.body(Body::empty()).unwrap();
    let ip: SocketAddr = "192.168.1.50:50000".parse().unwrap();
    req.extensions_mut().insert(ConnectInfo(ip));
    let res = app.router.clone().oneshot(req).await.unwrap();
    let status = res.status();
    let h = |n| {
        res.headers()
            .get(n)
            .and_then(|v| v.to_str().ok())
            .unwrap_or("")
            .to_string()
    };
    let (tag, cache) = (h(header::ETAG), h(header::CACHE_CONTROL));
    let body = res.into_body().collect().await.unwrap().to_bytes();
    (status, tag, cache, body.len())
}

#[tokio::test]
async fn un_nouveau_build_est_pris_tout_de_suite() {
    let app = TestApp::new();
    install_build(&app);

    // Toujours revalidé : jamais l'ancien `main.dart.js` après une mise à jour.
    let (s, tag, cache, len) = conditional(&app, "/remote/main.dart.js", None).await;
    assert_eq!(s, StatusCode::OK);
    assert_eq!(cache, "no-cache");
    assert!(!tag.is_empty());
    assert_eq!(len, "js();".len());

    // Inchangé : 304, sans le contenu.
    let (s, tag2, _, len) = conditional(&app, "/remote/main.dart.js", Some(&tag)).await;
    assert_eq!(s, StatusCode::NOT_MODIFIED);
    assert_eq!(tag2, tag);
    assert_eq!(len, 0);

    // Nouveau build : nouvel ETag, le fichier est renvoyé.
    let file = app.dir.path().join("remote-web/main.dart.js");
    std::fs::write(&file, "js(2);").unwrap();
    let (s, tag3, _, len) = conditional(&app, "/remote/main.dart.js", Some(&tag)).await;
    assert_eq!(s, StatusCode::OK);
    assert_ne!(tag3, tag);
    assert_eq!(len, "js(2);".len());
}

#[tokio::test]
async fn sans_build_la_page_le_dit() {
    let app = TestApp::new();
    let (s, ct, _, body) = raw(&app, "/remote/").await;
    assert_eq!(s, StatusCode::NOT_FOUND);
    assert!(ct.starts_with("text/html"));
    assert!(body.contains("télécommande web"), "{body}");
}
