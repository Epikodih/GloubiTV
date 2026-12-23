//! File d'attente, lecteur, télécommande, temps réel.

mod common;

use axum::http::StatusCode;
use serde_json::json;

use common::{assert_same_shape, fixture, TestApp, Who};
use epikodi_domain::media::MediaKind::*;
use epikodi_domain::protocol::Event;

async fn setup() -> (TestApp, Who, Vec<i64>) {
    let app = TestApp::new();
    let a = app.media(None, Movie, "A", Some(0)).await;
    let b = app.media(None, Movie, "B", Some(0)).await;
    let c = app.media(None, Movie, "C", Some(0)).await;
    for id in [a, b, c] {
        app.state
            .db(move |s| {
                s.conn()
                    .execute("UPDATE media SET duration_s = 1000 WHERE id = ?1", [id])
                    .unwrap();
                Ok(())
            })
            .await
            .unwrap();
    }
    let r = app.pair().await;
    app.create_profile(&r, "Marc", 35, false).await;
    (app, r, vec![a, b, c])
}

#[tokio::test]
async fn file_d_attente() {
    let (app, r, m) = setup().await;
    let (s, q) = app
        .post(
            "/api/queue",
            fixture("queue/add_request.json")
                .as_object()
                .map(|_| json!({"media_ids": [m[0], m[1]]}))
                .unwrap(),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::OK, "{q}");
    assert_same_shape(&q, &fixture("queue/list.json"), "$");
    assert_eq!(q["items"].as_array().unwrap().len(), 2);
    let (_, q) = app
        .post(
            "/api/queue",
            json!({"media_ids": [m[2]], "mode": "next"}),
            &r,
        )
        .await;
    let order: Vec<_> = q["items"]
        .as_array()
        .unwrap()
        .iter()
        .map(|i| i["media"]["id"].as_i64().unwrap())
        .collect();
    assert_eq!(
        order,
        [m[2], m[0], m[1]],
        "« lire ensuite » sans média en cours : en tête"
    );
    let last = q["items"][2]["id"].as_i64().unwrap();
    let (_, q) = app
        .patch(&format!("/api/queue/{last}"), json!({"position": 0}), &r)
        .await;
    assert_eq!(q["items"][0]["media"]["id"], m[1]);
    assert_eq!(
        app.delete(&format!("/api/queue/{last}"), &r).await.0,
        StatusCode::NO_CONTENT
    );
    assert_eq!(
        app.delete("/api/queue/9999", &r).await.0,
        StatusCode::NOT_FOUND
    );
    assert_eq!(app.delete("/api/queue", &r).await.0, StatusCode::NO_CONTENT);
    let (_, q) = app.get("/api/queue", &r).await;
    assert_eq!(q["items"], json!([]));
}

#[tokio::test]
async fn lecture_commandes_et_etat() {
    let (app, r, m) = setup().await;
    let mut events = app.state.events.subscribe();

    let (s, st) = app
        .post("/api/player/play", json!({"media_id": m[1]}), &r)
        .await;
    assert_eq!(s, StatusCode::OK, "{st}");
    assert_same_shape(&st, &fixture("player/state.json"), "$");
    assert_eq!(st["status"], "loading");
    assert_eq!(st["now_playing"]["media"]["id"], m[1]);

    // la TV a reçu l'ordre de charger le média
    let mut got_load = false;
    while let Ok(e) = events.try_recv() {
        if let Event::PlayerCommand(epikodi_domain::protocol::TvCommand::Load {
            now_playing, ..
        }) = e
        {
            assert_eq!(now_playing.media.unwrap().id, m[1]);
            got_load = true;
        }
    }
    assert!(got_load);

    // la TV publie son état réel
    let (s, st) = app
        .post(
            "/api/player/state",
            json!({"status": "playing", "position_s": 42.0, "duration_s": 1000.0}),
            &Who::Tv,
        )
        .await;
    assert_eq!(s, StatusCode::OK, "{st}");
    assert_eq!(st["position_s"], 42.0);
    // … mais pas une télécommande
    let (s, _) = app
        .post("/api/player/state", json!({"status": "playing"}), &r)
        .await;
    assert_eq!(s, StatusCode::FORBIDDEN);

    let (_, st) = app
        .post("/api/player/command", json!({"action": "pause"}), &r)
        .await;
    assert_eq!(st["status"], "paused");
    let (_, st) = app
        .post(
            "/api/player/command",
            fixture("player/command_request.json"),
            &r,
        )
        .await;
    assert_eq!(st["position_s"], 120.0);
    let (_, st) = app
        .post(
            "/api/player/command",
            json!({"action": "volume", "level": 30}),
            &r,
        )
        .await;
    assert_eq!(st["volume"], 30);
    let (_, st) = app
        .post("/api/player/command", json!({"action": "volume_up"}), &r)
        .await;
    assert_eq!(st["volume"], 35);
    let (_, st) = app
        .post("/api/player/command", json!({"action": "mute"}), &r)
        .await;
    assert_eq!(st["muted"], true);
    let (_, st) = app
        .post(
            "/api/player/command",
            json!({"action": "subtitle_track", "id": 2}),
            &r,
        )
        .await;
    assert_eq!(st["subtitle_track"], 2);
    let (_, st) = app
        .post(
            "/api/player/command",
            json!({"action": "repeat", "mode": "all"}),
            &r,
        )
        .await;
    assert_eq!(st["repeat"], "all");
    let (s, b) = app
        .post(
            "/api/player/command",
            json!({"action": "volume", "level": 300}),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::UNPROCESSABLE_ENTITY);
    assert_eq!(b["error"]["code"], "validation_failed");
    let (s, _) = app
        .post(
            "/api/player/command",
            json!({"action": "autodestruction"}),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::UNPROCESSABLE_ENTITY);

    let (_, st) = app.get("/api/player", &r).await;
    assert_eq!(st["volume"], 35);
}

#[tokio::test]
async fn suivant_precedent_et_enchainement() {
    let (app, r, m) = setup().await;
    app.post("/api/queue", json!({"media_ids": m, "mode": "replace"}), &r)
        .await;
    let (_, q) = app.get("/api/queue", &r).await;
    let first = q["items"][0]["id"].as_i64().unwrap();
    app.post("/api/player/play", json!({"queue_item_id": first}), &r)
        .await;
    let (_, st) = app
        .post("/api/player/command", json!({"action": "next"}), &r)
        .await;
    assert_eq!(st["now_playing"]["media"]["id"], m[1]);
    let (_, st) = app
        .post("/api/player/command", json!({"action": "previous"}), &r)
        .await;
    assert_eq!(st["now_playing"]["media"]["id"], m[0]);

    // fin du média : progression enregistrée (vu) et média suivant
    let (_, st) = app
        .post(
            "/api/player/state",
            json!({"status": "ended", "position_s": 1000.0, "duration_s": 1000.0}),
            &Who::Tv,
        )
        .await;
    assert_eq!(st["now_playing"]["media"]["id"], m[1]);
    let (_, d) = app.get(&format!("/api/media/{}", m[0]), &r).await;
    assert_eq!(d["is_watched"], true);

    // pause : la position est sauvegardée pour la reprise
    app.post(
        "/api/player/state",
        json!({"status": "paused", "position_s": 300.0}),
        &Who::Tv,
    )
    .await;
    let (_, d) = app.get(&format!("/api/media/{}", m[1]), &r).await;
    assert_eq!(d["progress"]["resume_at_s"], 300);

    // fin de la file : arrêt
    app.post("/api/player/command", json!({"action": "next"}), &r)
        .await;
    let (_, st) = app
        .post(
            "/api/player/state",
            json!({"status": "ended", "position_s": 1000.0}),
            &Who::Tv,
        )
        .await;
    assert_eq!(st["status"], "stopped");
}

#[tokio::test]
async fn reprise_a_la_position_sauvegardee() {
    let (app, r, m) = setup().await;
    app.put(
        &format!("/api/media/{}/progress", m[0]),
        json!({"position_s": 400}),
        &r,
    )
    .await;
    let (_, st) = app
        .post("/api/player/play", json!({"media_id": m[0]}), &r)
        .await;
    assert_eq!(st["position_s"], 400.0);
    let (_, st) = app
        .post(
            "/api/player/play",
            json!({"media_id": m[0], "resume": false}),
            &r,
        )
        .await;
    assert_eq!(st["position_s"], 0.0);
}

#[tokio::test]
async fn la_musique_repart_du_debut() {
    let (app, r, _) = setup().await;
    let track = app.media(None, Track, "Chanson", Some(0)).await;
    app.state
        .db(move |s| {
            s.conn()
                .execute("UPDATE media SET duration_s = 1000 WHERE id = ?1", [track])
                .unwrap();
            Ok(())
        })
        .await
        .unwrap();
    app.put(
        &format!("/api/media/{track}/progress"),
        json!({"position_s": 400}),
        &r,
    )
    .await;
    let (_, st) = app
        .post("/api/player/play", json!({"media_id": track}), &r)
        .await;
    assert_eq!(st["position_s"], 0.0, "{st}");
    // Ni bouton « Reprendre » (fiche), ni ligne « Reprendre » (accueil).
    let (_, d) = app.get(&format!("/api/media/{track}"), &r).await;
    assert_eq!(d["progress"]["resume_at_s"], 0, "{d}");
    let (_, c) = app.get("/api/media/continue", &r).await;
    assert!(
        c["items"]
            .as_array()
            .unwrap()
            .iter()
            .all(|i| i["media"]["id"] != track),
        "{c}"
    );
}

#[tokio::test]
async fn regles_de_lecture() {
    let (app, r, m) = setup().await;
    let (s, _) = app.post("/api/player/play", json!({}), &r).await;
    assert_eq!(s, StatusCode::UNPROCESSABLE_ENTITY);
    let (s, _) = app
        .post(
            "/api/player/play",
            json!({"media_id": m[0], "queue_item_id": 1}),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::UNPROCESSABLE_ENTITY);
    let film18 = app.media(None, Movie, "Interdit", Some(18)).await;
    app.post("/api/session/profile", json!({"type": "guest"}), &r)
        .await;
    let (s, b) = app
        .post("/api/player/play", json!({"media_id": film18}), &r)
        .await;
    assert_eq!(s, StatusCode::NOT_FOUND, "{b}");
    let series = app.media(None, Series, "Vide", Some(0)).await;
    let (s, b) = app
        .post("/api/player/play", json!({"media_id": series}), &r)
        .await;
    assert_eq!(s, StatusCode::CONFLICT);
    assert_eq!(b["error"]["code"], "nothing_to_play");
}

#[tokio::test]
async fn envoyer_vers_la_tele_et_touches() {
    let (app, r, _) = setup().await;
    let mut events = app.state.events.subscribe();
    let (s, st) = app
        .post(
            "/api/player/cast",
            json!({"url": "https://example.org/video.webm", "kind": "video"}),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::OK);
    assert_eq!(st["now_playing"]["title"], "video.webm");
    assert!(st["now_playing"]["media"].is_null());
    let (s, _) = app
        .post(
            "/api/player/cast",
            json!({"url": "file:///etc/passwd", "kind": "video"}),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::UNPROCESSABLE_ENTITY);

    let (s, _) = app
        .post("/api/remote/input", json!({"key": "up"}), &r)
        .await;
    assert_eq!(s, StatusCode::NO_CONTENT);
    let mut keys = vec![];
    while let Ok(e) = events.try_recv() {
        if let Event::Input { key } = e {
            keys.push(key);
        }
    }
    assert_eq!(keys, [epikodi_domain::protocol::RemoteKey::Up]);
    let (s, _) = app
        .post("/api/remote/input", json!({"key": "up"}), &Who::Stranger)
        .await;
    assert_eq!(s, StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn clavier_et_raccourcis_de_la_telecommande() {
    use epikodi_domain::protocol::RemoteShortcut;
    let app = TestApp::new();
    let r = app.pair().await;
    let mut events = app.state.events.subscribe();

    let (s, _) = app
        .post("/api/remote/text", fixture("remote/text_request.json"), &r)
        .await;
    assert_eq!(s, StatusCode::NO_CONTENT);
    let (s, _) = app
        .post(
            "/api/remote/shortcut",
            fixture("remote/shortcut_request.json"),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::NO_CONTENT);
    let (s, _) = app
        .post("/api/remote/shortcut", json!({"shortcut": "profile"}), &r)
        .await;
    assert_eq!(s, StatusCode::NO_CONTENT);
    let (s, _) = app
        .post(
            "/api/remote/shortcut",
            json!({"shortcut": "switch_profile"}),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::NO_CONTENT);
    let (s, _) = app
        .post(
            "/api/remote/shortcut",
            json!({"shortcut": "player_toggle"}),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::NO_CONTENT);

    let mut got = vec![];
    while let Ok(e) = events.try_recv() {
        match e {
            Event::RemoteText { .. } | Event::RemoteShortcut { .. } => got.push(e),
            _ => {}
        }
    }
    assert_eq!(
        got,
        [
            Event::RemoteText {
                text: "Léa".into(),
                done: false
            },
            Event::RemoteShortcut {
                shortcut: RemoteShortcut::Language,
                language: Some("en".into())
            },
            Event::RemoteShortcut {
                shortcut: RemoteShortcut::Profile,
                language: None
            },
            Event::RemoteShortcut {
                shortcut: RemoteShortcut::SwitchProfile,
                language: None
            },
            // Réduire / agrandir le lecteur de la TV : relayé tel quel.
            Event::RemoteShortcut {
                shortcut: RemoteShortcut::PlayerToggle,
                language: None
            },
        ]
    );
    // Format sur le WebSocket : ce que l'app TV lit.
    assert_eq!(
        serde_json::to_value(&got[0]).unwrap(),
        json!({"type": "remote.text", "data": {"text": "Léa", "done": false}})
    );
    assert_eq!(
        serde_json::to_value(&got[1]).unwrap(),
        json!({"type": "remote.shortcut", "data": {"shortcut": "language", "language": "en"}})
    );

    // Langue inconnue, texte trop long, sans jeton : refusés.
    let (s, b) = app
        .post(
            "/api/remote/shortcut",
            json!({"shortcut": "language", "language": "de"}),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::UNPROCESSABLE_ENTITY);
    assert_eq!(b["error"]["code"], "validation_failed");
    let (s, _) = app
        .post("/api/remote/text", json!({"value": "x".repeat(1001)}), &r)
        .await;
    assert_eq!(s, StatusCode::UNPROCESSABLE_ENTITY);
    let (s, _) = app
        .post("/api/remote/text", json!({"value": "a"}), &Who::Stranger)
        .await;
    assert_eq!(s, StatusCode::UNAUTHORIZED);

    // Champ texte de la TV : relayé aux téléphones, gardé tant qu'il est actif.
    let (s, _) = app
        .post(
            "/api/tv/text-input",
            fixture("tv/text_input_request.json"),
            &Who::Tv,
        )
        .await;
    assert_eq!(s, StatusCode::NO_CONTENT);
    let field = loop {
        if let Event::TextInput(f) = events.try_recv().unwrap() {
            break f;
        }
    };
    assert!(field.active);
    assert_eq!(field.label.as_deref(), Some("Nom"));
    assert_eq!(
        serde_json::to_value(Event::TextInput(field.clone())).unwrap()["type"],
        "text_input"
    );
    assert!(app.state.text_input.lock().unwrap().is_some());
    let (s, _) = app
        .post("/api/tv/text-input", json!({"active": false}), &Who::Tv)
        .await;
    assert_eq!(s, StatusCode::NO_CONTENT);
    assert!(app.state.text_input.lock().unwrap().is_none());
    // Réservé à la TV.
    let (s, _) = app
        .post("/api/tv/text-input", json!({"active": false}), &r)
        .await;
    assert_eq!(s, StatusCode::FORBIDDEN);
}

#[tokio::test]
async fn flux_sse_de_la_tv() {
    use http_body_util::BodyExt;
    use tower::ServiceExt;

    let app = TestApp::new();
    let (sid, _) = app.tv_connect().await;
    let mut req = axum::http::Request::get(format!("/api/tv/events?tv_session_id={sid}"))
        .body(axum::body::Body::empty())
        .unwrap();
    req.extensions_mut()
        .insert(axum::extract::ConnectInfo::<std::net::SocketAddr>(
            "127.0.0.1:1".parse().unwrap(),
        ));
    let res = app.router.clone().oneshot(req).await.unwrap();
    assert_eq!(res.status(), StatusCode::OK);
    assert_eq!(res.headers()["content-type"], "text/event-stream");
    let mut body = res.into_body();
    let first = body.frame().await.unwrap().unwrap().into_data().unwrap();
    let text = String::from_utf8_lossy(&first);
    assert!(text.contains("\"phase\":\"pairing\""), "{text}");

    // l'appairage pousse un nouvel état
    app.pair().await;
    let mut seen_paired = false;
    for _ in 0..10 {
        let frame = tokio::time::timeout(std::time::Duration::from_secs(2), body.frame()).await;
        let Ok(Some(Ok(f))) = frame else { break };
        if let Ok(d) = f.into_data() {
            if String::from_utf8_lossy(&d).contains("\"phase\":\"paired\"") {
                seen_paired = true;
                break;
            }
        }
    }
    assert!(seen_paired);

    let (s, _) = app
        .get("/api/tv/events?tv_session_id=inconnue", &Who::Tv)
        .await;
    assert_eq!(s, StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn episode_choisi_seul_toute_la_saison_dans_la_file() {
    let app = TestApp::new();
    let show = app.media(None, Series, "Série", Some(0)).await;
    let season = app.media(Some(show), Season, "Saison 1", Some(0)).await;
    let e1 = app.media(Some(season), Episode, "É1", Some(0)).await;
    let e2 = app.media(Some(season), Episode, "É2", Some(0)).await;
    let e3 = app.media(Some(season), Episode, "É3", Some(0)).await;
    let album = app.media(None, Album, "Album", Some(0)).await;
    let t1 = app.media(Some(album), Track, "M1", Some(0)).await;
    let t2 = app.media(Some(album), Track, "M2", Some(0)).await;
    let single = app.media(None, Track, "Seul", Some(0)).await;
    let r = app.pair().await;
    app.create_profile(&r, "Marc", 35, false).await;

    // Épisode 2 : la saison entière dans la file, lecture sur l'épisode 2.
    let (s, st) = app
        .post("/api/player/play", json!({"media_id": e2}), &r)
        .await;
    assert_eq!(s, StatusCode::OK, "{st}");
    assert_eq!(st["now_playing"]["media"]["id"], e2);
    let (_, q) = app.get("/api/queue", &r).await;
    let ids: Vec<_> = q["items"]
        .as_array()
        .unwrap()
        .iter()
        .map(|i| i["media"]["id"].as_i64().unwrap())
        .collect();
    assert_eq!(ids, vec![e1, e2, e3]);

    // Revenir en arrière dans la file, puis avancer.
    let (_, st) = app
        .post("/api/player/command", json!({"action": "previous"}), &r)
        .await;
    assert_eq!(st["now_playing"]["media"]["id"], e1);
    let (_, st) = app
        .post("/api/player/command", json!({"action": "next"}), &r)
        .await;
    assert_eq!(st["now_playing"]["media"]["id"], e2);

    // Morceau d'un album choisi seul : il entre seul dans la file (juste
    // après l'épisode en cours), pas tout l'album.
    let queue_ids = |q: &serde_json::Value| -> Vec<i64> {
        q["items"]
            .as_array()
            .unwrap()
            .iter()
            .map(|i| i["media"]["id"].as_i64().unwrap())
            .collect()
    };
    let (_, st) = app
        .post("/api/player/play", json!({"media_id": t2}), &r)
        .await;
    assert_eq!(st["now_playing"]["media"]["id"], t2);
    let (_, q) = app.get("/api/queue", &r).await;
    assert_eq!(queue_ids(&q), vec![e1, e2, t1, t2]);

    // L'album lancé : tous ses morceaux, sans doublon de t2.
    let (_, st) = app
        .post("/api/player/play", json!({"media_id": album}), &r)
        .await;
    assert_eq!(st["now_playing"]["media"]["id"], t1);
    let (_, q) = app.get("/api/queue", &r).await;
    assert_eq!(queue_ids(&q), vec![e1, e2, t1, t2]);

    // Morceau seul (sans album) : lu seul, juste après le morceau en
    // cours (t1, après Précédent). La suite de l'album, entrée toute
    // seule, est partie (comme l'épisode 3 avant elle).
    let (_, st) = app
        .post("/api/player/play", json!({"media_id": single}), &r)
        .await;
    assert_eq!(st["now_playing"]["media"]["id"], single);
    let (_, q) = app.get("/api/queue", &r).await;
    let ids: Vec<i64> = q["items"]
        .as_array()
        .unwrap()
        .iter()
        .map(|i| i["media"]["id"].as_i64().unwrap())
        .collect();
    assert_eq!(ids, vec![e1, e2, t1, single]);

    // Relancer l'album : pas de doublon, il repasse devant.
    app.post("/api/player/play", json!({"media_id": t1}), &r)
        .await;
    let (_, q) = app.get("/api/queue", &r).await;
    let ids: Vec<i64> = q["items"]
        .as_array()
        .unwrap()
        .iter()
        .map(|i| i["media"]["id"].as_i64().unwrap())
        .collect();
    assert_eq!(ids, vec![e1, e2, single, t1, t2]);
}

#[tokio::test]
async fn aleatoire_passe_par_toute_la_file() {
    let app = TestApp::new();
    let show = app.media(None, Series, "Série", Some(0)).await;
    let season = app.media(Some(show), Season, "Saison 1", Some(0)).await;
    let mut eps = Vec::new();
    for i in 1..=6 {
        eps.push(
            app.media(Some(season), Episode, &format!("É{i}"), Some(0))
                .await,
        );
    }
    let r = app.pair().await;
    app.create_profile(&r, "Marc", 35, false).await;

    app.post("/api/player/play", json!({"media_id": eps[0]}), &r)
        .await;
    app.post(
        "/api/player/command",
        json!({"action": "shuffle", "enabled": true}),
        &r,
    )
    .await;
    let mut seen = vec![eps[0]];
    for _ in 1..eps.len() {
        let (_, st) = app
            .post("/api/player/command", json!({"action": "next"}), &r)
            .await;
        seen.push(st["now_playing"]["media"]["id"].as_i64().unwrap());
    }
    let mut sorted = seen.clone();
    sorted.sort();
    assert_eq!(sorted, eps, "chaque épisode une fois : {seen:?}");

    // Précédent revient sur le précédent tiré, pas sur un autre.
    let (_, st) = app
        .post("/api/player/command", json!({"action": "previous"}), &r)
        .await;
    assert_eq!(st["now_playing"]["media"]["id"], seen[seen.len() - 2]);
}

#[tokio::test]
async fn fin_de_file_et_file_dans_l_ordre_de_lecture() {
    let (app, r, m) = setup().await;
    app.post("/api/queue", json!({"media_ids": m, "mode": "replace"}), &r)
        .await;
    let (_, q) = app.get("/api/queue", &r).await;
    let last = q["items"][2]["id"].as_i64().unwrap();
    app.post("/api/player/play", json!({"queue_item_id": last}), &r)
        .await;

    // Suivant à la main sur le dernier : refusé, la lecture continue.
    let (s, e) = app
        .post("/api/player/command", json!({"action": "next"}), &r)
        .await;
    assert_eq!(s, StatusCode::CONFLICT, "{e}");
    assert_eq!(e["error"]["code"], "end_of_queue", "{e}");
    let (_, st) = app.get("/api/player", &r).await;
    assert_eq!(st["now_playing"]["media"]["id"], m[2]);
    assert_ne!(st["status"], "stopped");

    // Aléatoire : la file s'affiche dans l'ordre que suit « suivant ».
    let first = q["items"][0]["id"].as_i64().unwrap();
    app.post("/api/player/play", json!({"queue_item_id": first}), &r)
        .await;
    app.post(
        "/api/player/command",
        json!({"action": "shuffle", "enabled": true}),
        &r,
    )
    .await;
    let (_, q) = app.get("/api/queue", &r).await;
    let shown: Vec<i64> = q["items"]
        .as_array()
        .unwrap()
        .iter()
        .map(|i| i["media"]["id"].as_i64().unwrap())
        .collect();
    assert_eq!(shown[0], m[0], "élément en cours en tête");
    let mut played = vec![m[0]];
    for _ in 1..m.len() {
        let (_, st) = app
            .post("/api/player/command", json!({"action": "next"}), &r)
            .await;
        played.push(st["now_playing"]["media"]["id"].as_i64().unwrap());
    }
    assert_eq!(played, shown, "suivant suit la file affichée");
}

#[tokio::test]
async fn bouton_aleatoire_et_bouton_lire() {
    let app = TestApp::new();
    let show = app.media(None, Series, "Série", Some(0)).await;
    let season = app.media(Some(show), Season, "Saison 1", Some(0)).await;
    let mut eps = Vec::new();
    for i in 1..=12 {
        eps.push(
            app.media(Some(season), Episode, &format!("É{i}"), Some(0))
                .await,
        );
    }
    let r = app.pair().await;
    app.create_profile(&r, "Marc", 35, false).await;

    // « Lecture aléatoire » : mélange actif dès le départ, premier épisode
    // tiré au sort (sur plusieurs essais, pas toujours le premier).
    let mut starts = Vec::new();
    for _ in 0..6 {
        let (s, st) = app
            .post(
                "/api/player/play",
                json!({"media_id": show, "shuffle": true}),
                &r,
            )
            .await;
        assert_eq!(s, StatusCode::OK, "{st}");
        assert_eq!(st["shuffle"], true);
        starts.push(st["now_playing"]["media"]["id"].as_i64().unwrap());
    }
    assert!(starts.iter().any(|id| *id != eps[0]), "{starts:?}");

    // Toute la file passe, sans répétition.
    let mut seen = vec![*starts.last().unwrap()];
    for _ in 1..eps.len() {
        let (_, st) = app
            .post("/api/player/command", json!({"action": "next"}), &r)
            .await;
        seen.push(st["now_playing"]["media"]["id"].as_i64().unwrap());
    }
    seen.sort();
    assert_eq!(seen, eps);

    // « Lire » : retour à l'ordre (la série reprend au premier épisode non
    // vu), puis l'épisode qui suit vraiment.
    let (_, st) = app
        .post(
            "/api/player/play",
            json!({"media_id": eps[2], "resume": false, "shuffle": false}),
            &r,
        )
        .await;
    assert_eq!(st["shuffle"], false);
    assert_eq!(st["now_playing"]["media"]["id"], eps[2]);
    for want in &eps[3..6] {
        let (_, st) = app
            .post("/api/player/command", json!({"action": "next"}), &r)
            .await;
        assert_eq!(st["now_playing"]["media"]["id"], *want);
    }
    let (_, q) = app.get("/api/queue", &r).await;
    assert_eq!(q["shuffle"], false);
}

#[tokio::test]
async fn lire_maintenant_en_vidant_la_suite_garde_l_historique() {
    let (app, r, ids) = setup().await;
    let (a, b, c) = (ids[0], ids[1], ids[2]);
    let queue_ids = |q: &serde_json::Value| -> Vec<i64> {
        q["items"]
            .as_array()
            .unwrap()
            .iter()
            .map(|i| i["media"]["id"].as_i64().unwrap())
            .collect()
    };
    // A en cours, B et C attendent derrière.
    app.post(
        "/api/queue",
        json!({"media_ids": [a, b, c], "mode": "append"}),
        &r,
    )
    .await;
    let (_, q) = app.get("/api/queue", &r).await;
    let first = q["items"][0]["id"].clone();
    app.post("/api/player/play", json!({"queue_item_id": first}), &r)
        .await;

    // Lire C en vidant la suite : B part ; A (en cours, donc déjà
    // entamé) reste dans l'historique, C devient le morceau en cours.
    let (s, st) = app
        .post(
            "/api/player/play",
            json!({"media_id": c, "replace_queue": true}),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::OK, "{st}");
    assert_eq!(st["now_playing"]["media"]["id"], c);
    let (_, q) = app.get("/api/queue", &r).await;
    assert_eq!(queue_ids(&q), vec![a, c]);
    assert_eq!(q["current_item_id"], q["items"][1]["id"]);

    // Sans l'option, rien n'est retiré (comportement d'avant).
    let (_, _) = app
        .post("/api/player/play", json!({"media_id": b}), &r)
        .await;
    let (_, q) = app.get("/api/queue", &r).await;
    assert_eq!(queue_ids(&q), vec![a, c, b]);
}

#[tokio::test]
async fn lire_maintenant_le_media_en_cours_revient_juste_apres() {
    let (app, r, ids) = setup().await;
    let (a, b, c) = (ids[0], ids[1], ids[2]);
    let queue_ids = |q: &serde_json::Value| -> Vec<i64> {
        q["items"]
            .as_array()
            .unwrap()
            .iter()
            .map(|i| i["media"]["id"].as_i64().unwrap())
            .collect()
    };
    let d = app.media(None, Movie, "D", Some(0)).await;
    // Rien en lecture : l'option est sans effet.
    let (s, _) = app
        .post(
            "/api/player/play",
            json!({"media_id": a, "current_next": true}),
            &r,
        )
        .await;
    assert_eq!(s, StatusCode::OK);
    app.post(
        "/api/queue",
        json!({"media_ids": [b, c], "mode": "append"}),
        &r,
    )
    .await;

    // D passe devant, A (interrompu) juste après, puis la suite.
    let (_, st) = app
        .post(
            "/api/player/play",
            json!({"media_id": d, "current_next": true}),
            &r,
        )
        .await;
    assert_eq!(st["now_playing"]["media"]["id"], d);
    let (_, q) = app.get("/api/queue", &r).await;
    assert_eq!(queue_ids(&q), vec![d, a, b, c]);
    assert_eq!(q["current_item_id"], q["items"][0]["id"]);
    let (_, st) = app
        .post("/api/player/command", json!({"action": "next"}), &r)
        .await;
    assert_eq!(st["now_playing"]["media"]["id"], a);

    // Le média en cours relancé : ni doublon, ni déplacement.
    app.post(
        "/api/player/play",
        json!({"media_id": a, "current_next": true}),
        &r,
    )
    .await;
    let (_, q) = app.get("/api/queue", &r).await;
    assert_eq!(queue_ids(&q), vec![d, a, b, c]);

    // Un album : le média interrompu revient après tous ses morceaux.
    let album = app.media(None, Album, "Album", Some(0)).await;
    let t1 = app.media(Some(album), Track, "T1", Some(0)).await;
    let t2 = app.media(Some(album), Track, "T2", Some(0)).await;
    app.post(
        "/api/player/play",
        json!({"media_id": album, "current_next": true}),
        &r,
    )
    .await;
    let (_, q) = app.get("/api/queue", &r).await;
    assert_eq!(queue_ids(&q), vec![d, t1, t2, a, b, c]);
}

#[tokio::test]
async fn morceau_choisi_seul_lance_son_album_a_partir_de_lui() {
    let (app, r, ids) = setup().await;
    let artist = app.media(None, Artist, "Artiste", Some(0)).await;
    let album = app.media(Some(artist), Album, "Album", Some(0)).await;
    let mut t = Vec::new();
    for i in 1..=3 {
        t.push(
            app.media(Some(album), Track, &format!("T{i}"), Some(0))
                .await,
        );
    }
    let alone = app.media(Some(artist), Track, "Sans album", Some(0)).await;
    let queue_ids = |q: &serde_json::Value| -> Vec<i64> {
        q["items"]
            .as_array()
            .unwrap()
            .iter()
            .map(|i| i["media"]["id"].as_i64().unwrap())
            .collect()
    };
    // A en cours, B et C attendent.
    app.post("/api/player/play", json!({"media_id": ids[0]}), &r)
        .await;
    app.post(
        "/api/queue",
        json!({"media_ids": [ids[1], ids[2]], "mode": "append"}),
        &r,
    )
    .await;

    // T2 en vidant la file : tout l'album, lu à partir de T2.
    let (_, st) = app
        .post(
            "/api/player/play",
            json!({"media_id": t[1], "replace_queue": true, "shuffle": false}),
            &r,
        )
        .await;
    assert_eq!(st["now_playing"]["media"]["id"], t[1]);
    let (_, q) = app.get("/api/queue", &r).await;
    assert_eq!(queue_ids(&q), vec![ids[0], t[0], t[1], t[2]]);
    let (_, st) = app
        .post("/api/player/command", json!({"action": "next"}), &r)
        .await;
    assert_eq!(st["now_playing"]["media"]["id"], t[2]);

    // Un autre morceau du même album : pas de doublon.
    app.post("/api/player/play", json!({"media_id": t[0]}), &r)
        .await;
    let (_, q) = app.get("/api/queue", &r).await;
    assert_eq!(queue_ids(&q), vec![ids[0], t[0], t[1], t[2]]);
    assert_eq!(q["current_item_id"], q["items"][1]["id"]);

    // Morceau rangé sous l'artiste, sans album : lui seul.
    app.post(
        "/api/player/play",
        json!({"media_id": alone, "replace_queue": true}),
        &r,
    )
    .await;
    let (_, q) = app.get("/api/queue", &r).await;
    assert_eq!(queue_ids(&q), vec![ids[0], t[0], alone]);
}

#[tokio::test]
async fn seuls_les_ajouts_expres_survivent_au_lancement_d_autre_chose() {
    let (app, r, ids) = setup().await;
    let (film, wanted) = (ids[0], ids[1]);
    let mut albums = Vec::new();
    for a in 0..2 {
        let album = app.media(None, Album, &format!("Album {a}"), Some(0)).await;
        let mut t = Vec::new();
        for i in 1..=5 {
            t.push(
                app.media(Some(album), Track, &format!("A{a}T{i}"), Some(0))
                    .await,
            );
        }
        albums.push(t);
    }
    let (x, y) = (&albums[0], &albums[1]);
    let queue_ids = |q: &serde_json::Value| -> Vec<i64> {
        q["items"]
            .as_array()
            .unwrap()
            .iter()
            .map(|i| i["media"]["id"].as_i64().unwrap())
            .collect()
    };
    let manual = |q: &serde_json::Value| -> Vec<i64> {
        q["items"]
            .as_array()
            .unwrap()
            .iter()
            .filter(|i| i["manual"] == true)
            .map(|i| i["media"]["id"].as_i64().unwrap())
            .collect()
    };

    // L'album X, puis Y : la suite de X, entrée toute seule, part.
    app.post("/api/player/play", json!({"media_id": x[1]}), &r)
        .await;
    let (_, q) = app.get("/api/queue", &r).await;
    assert!(manual(&q).is_empty(), "{q}");
    app.post("/api/player/play", json!({"media_id": y[0]}), &r)
        .await;
    let (_, q) = app.get("/api/queue", &r).await;
    let mut want = vec![x[0], x[1]];
    want.extend(y);
    assert_eq!(queue_ids(&q), want);

    // Ajouté exprès : il reste derrière, jusqu'à ce qu'il soit lu.
    app.post(
        "/api/queue",
        json!({"media_ids": [wanted], "mode": "next"}),
        &r,
    )
    .await;
    app.post("/api/player/play", json!({"media_id": film}), &r)
        .await;
    let (_, q) = app.get("/api/queue", &r).await;
    assert_eq!(queue_ids(&q), vec![x[0], x[1], y[0], film, wanted]);
    assert_eq!(manual(&q), vec![wanted]);
    app.post("/api/player/command", json!({"action": "next"}), &r)
        .await;
    let (_, q) = app.get("/api/queue", &r).await;
    assert!(manual(&q).is_empty(), "lu : plus rien à protéger");

    // Lecture arrêtée : l'historique ne revient pas dans la suite.
    app.post("/api/player/command", json!({"action": "stop"}), &r)
        .await;
    app.post("/api/player/play", json!({"media_id": x[4]}), &r)
        .await;
    let (_, q) = app.get("/api/queue", &r).await;
    let mut want = vec![y[0], film, wanted];
    want.extend(x);
    assert_eq!(queue_ids(&q), want);
}

#[tokio::test]
async fn album_lance_en_aleatoire_garde_le_mode_et_l_historique() {
    let (app, r, ids) = setup().await;
    let album = app.media(None, Album, "Album", Some(0)).await;
    let mut t = Vec::new();
    for i in 1..=8 {
        t.push(
            app.media(Some(album), Track, &format!("T{i}"), Some(0))
                .await,
        );
    }
    app.post("/api/player/play", json!({"media_id": ids[0]}), &r)
        .await;
    app.post(
        "/api/player/command",
        json!({"action": "shuffle", "enabled": true}),
        &r,
    )
    .await;
    app.post(
        "/api/queue",
        json!({"media_ids": [ids[1]], "mode": "append"}),
        &r,
    )
    .await;

    // Sans `shuffle` : le mode en cours est gardé.
    let (_, st) = app
        .post("/api/player/play", json!({"media_id": t[3]}), &r)
        .await;
    assert_eq!(st["shuffle"], true);
    assert_eq!(st["now_playing"]["media"]["id"], t[3]);
    let (_, q) = app.get("/api/queue", &r).await;
    let shown: Vec<i64> = q["items"]
        .as_array()
        .unwrap()
        .iter()
        .map(|i| i["media"]["id"].as_i64().unwrap())
        .collect();
    // Historique, morceau choisi, le reste de l'album mélangé, puis l'ajout.
    assert_eq!(shown[0], ids[0]);
    assert_eq!(shown[1], t[3]);
    assert_eq!(*shown.last().unwrap(), ids[1]);
    let mut rest = shown[1..9].to_vec();
    rest.sort();
    assert_eq!(rest, t);
}
