//! Extension « source » : le catalogue du domaine public d'Internet Archive.
//!
//! Fonctions appelées par le cœur :
//!
//! | Fonction | Entrée | Sortie |
//! |---|---|---|
//! | `list_items` | `{path, page}` | dossiers (collections) ou films, 40 par page |
//! | `search` | `{query, page}` | films |
//! | `get_item` | `{id}` | fiche : titre, année, résumé, durée, licence |
//! | `resolve_stream` | `{id}` | `{url, title}` du meilleur fichier vidéo |
//!
//! Chaque page est gardée en cache (`storage`) : sans connexion, la dernière
//! version est renvoyée avec `offline: true`.

use epikodi_sdk::{export_extension, host, json, unknown, url_encode, Extension, Value};

const PAGE_SIZE: u32 = 40;
const CACHE_KEYS: usize = 40;

/// Collections proposées : domaine public connu.
pub const COLLECTIONS: [(&str, &str); 4] = [
    ("feature_films", "Longs métrages"),
    ("film_noir", "Films noirs"),
    ("classic_cartoons", "Dessins animés classiques"),
    ("prelinger", "Archives Prelinger"),
];

#[derive(Default)]
pub struct Archive;

impl Extension for Archive {
    fn call(&mut self, function: &str, input: Value) -> Result<Value, String> {
        let page = input["page"].as_u64().unwrap_or(1).clamp(1, 500) as u32;
        match function {
            "list_items" => list_items(input["path"].as_str().unwrap_or("/"), page),
            "search" => search(input["query"].as_str().unwrap_or(""), page),
            "get_item" => get_item(identifier(&input)?),
            "resolve_stream" => resolve_stream(identifier(&input)?),
            f => Err(unknown(f)),
        }
    }
}

export_extension!(Archive);

/// Identifiant Internet Archive : lettres, chiffres, `.`, `-`, `_`.
fn identifier(input: &Value) -> Result<&str, String> {
    let id = input["id"].as_str().unwrap_or("");
    let ok = !id.is_empty()
        && id.len() <= 100
        && id
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '-' | '_'));
    ok.then_some(id)
        .ok_or_else(|| "identifiant invalide".to_string())
}

fn list_items(path: &str, page: u32) -> Result<Value, String> {
    let path = path.trim_matches('/');
    if path.is_empty() {
        let items: Vec<Value> = COLLECTIONS
            .iter()
            .map(|(id, label)| {
                json!({
                    "id": id, "kind": "folder", "title": label,
                    "path": format!("/{id}"),
                    "thumbnail": format!("https://archive.org/services/img/{id}"),
                })
            })
            .collect();
        return Ok(json!({ "path": "/", "page": 1, "has_more": false, "items": items }));
    }
    let Some((collection, label)) = COLLECTIONS.iter().find(|(id, _)| *id == path) else {
        return Err("collection inconnue".into());
    };
    let q = format!("collection:{collection} AND mediatype:movies");
    let mut out = query(&q, page)?;
    out["path"] = json!(format!("/{collection}"));
    out["title"] = json!(label);
    Ok(out)
}

/// Ne garde que les lettres, chiffres et espaces : pas d'injection dans la
/// syntaxe de recherche d'Internet Archive.
pub fn clean_query(q: &str) -> String {
    q.chars()
        .map(|c| if c.is_alphanumeric() { c } else { ' ' })
        .collect::<String>()
        .split_whitespace()
        .take(8)
        .collect::<Vec<_>>()
        .join(" ")
}

fn search(text: &str, page: u32) -> Result<Value, String> {
    let words = clean_query(text);
    if words.is_empty() {
        return Ok(json!({ "page": 1, "has_more": false, "items": [] }));
    }
    let collections = COLLECTIONS
        .iter()
        .map(|(id, _)| *id)
        .collect::<Vec<_>>()
        .join(" OR ");
    let q = format!("title:({words}) AND collection:({collections}) AND mediatype:movies");
    query(&q, page)
}

fn query(q: &str, page: u32) -> Result<Value, String> {
    let url = format!(
        "https://archive.org/advancedsearch.php?q={}&fl[]=identifier&fl[]=title&fl[]=year&fl[]=licenseurl\
         &sort[]=downloads+desc&rows={PAGE_SIZE}&page={page}&output=json",
        url_encode(q)
    );
    let only_known = host::settings()
        .get("only_known_license")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let (body, offline) = cached_get(&url)?;
    let mut out = parse_search(&body, page, only_known)?;
    out["offline"] = json!(offline);
    Ok(out)
}

/// Réponse de `advancedsearch.php` → page d'éléments.
pub fn parse_search(body: &Value, page: u32, only_known_license: bool) -> Result<Value, String> {
    let res = &body["response"];
    let docs = res["docs"].as_array().ok_or("réponse inattendue")?;
    let total = res["numFound"].as_u64().unwrap_or(0);
    let items: Vec<Value> = docs
        .iter()
        .filter(|d| !only_known_license || d["licenseurl"].is_string())
        .filter_map(|d| {
            let id = d["identifier"].as_str()?;
            let title = text(&d["title"]).unwrap_or_else(|| id.to_string());
            let year = year_of(&d["year"]);
            Some(json!({
                "id": id,
                "kind": "movie",
                "title": title,
                "year": year,
                "thumbnail": format!("https://archive.org/services/img/{id}"),
                "accessible_label": match year {
                    Some(y) => format!("{title}, film de {y}"),
                    None => title.clone(),
                },
            }))
        })
        .collect();
    Ok(json!({
        "page": page,
        "has_more": (page as u64) * (PAGE_SIZE as u64) < total,
        "total": total,
        "items": items,
    }))
}

fn get_item(id: &str) -> Result<Value, String> {
    let (body, offline) = cached_get(&format!("https://archive.org/metadata/{id}"))?;
    let mut item = parse_item(id, &body)?;
    item["offline"] = json!(offline);
    Ok(item)
}

/// Réponse de `/metadata/{id}` → fiche.
pub fn parse_item(id: &str, body: &Value) -> Result<Value, String> {
    let meta = &body["metadata"];
    if !meta.is_object() {
        return Err("élément introuvable".into());
    }
    let files = body["files"].as_array().cloned().unwrap_or_default();
    let title = text(&meta["title"]).unwrap_or_else(|| id.to_string());
    let duration = files
        .iter()
        .filter(|f| pick_rank(f, "auto").is_some())
        .find_map(|f| parse_length(f["length"].as_str()?));
    let license = meta["licenseurl"].as_str().map(license_label);
    Ok(json!({
        "id": id,
        "kind": "movie",
        "title": title,
        "year": year_of(&meta["year"]).or_else(|| year_of(&meta["date"])),
        "overview": text(&meta["description"]).map(|d| strip_html(&d)),
        "duration_s": duration,
        "license": license.unwrap_or_else(|| "Licence non précisée".into()),
        "provider": "Internet Archive",
        "thumbnail": format!("https://archive.org/services/img/{id}"),
        "playable": pick_file(&files, "auto").is_some(),
    }))
}

fn resolve_stream(id: &str) -> Result<Value, String> {
    let quality = host::setting_str("quality");
    let (body, _) = cached_get(&format!("https://archive.org/metadata/{id}"))?;
    let files = body["files"].as_array().cloned().unwrap_or_default();
    let name = pick_file(&files, &quality).ok_or("Format non disponible")?;
    let title = text(&body["metadata"]["title"]).unwrap_or_else(|| id.to_string());
    let path: Vec<String> = name.split('/').map(url_encode).collect();
    Ok(json!({
        "url": format!("https://archive.org/download/{id}/{}", path.join("/")),
        "title": title,
    }))
}

/// Rang d'un fichier vidéo (plus petit = préféré), `None` s'il n'est pas lisible.
fn pick_rank(f: &Value, quality: &str) -> Option<u32> {
    let name = f["name"].as_str()?.to_ascii_lowercase();
    let format = f["format"].as_str().unwrap_or("").to_ascii_lowercase();
    let base = if name.ends_with(".mp4") {
        // « 512Kb MPEG4 » : léger ; « h.264 » : meilleure qualité.
        let light = format.contains("512kb") || name.contains("512kb");
        match (quality, light) {
            ("basse", true) | ("haute" | "auto", false) => 0,
            _ => 1,
        }
    } else if name.ends_with(".webm") {
        2
    } else if name.ends_with(".ogv") {
        3
    } else {
        return None;
    };
    Some(base)
}

/// Meilleur fichier vidéo : MP4 selon la qualité voulue, puis WebM, puis Ogg.
pub fn pick_file(files: &[Value], quality: &str) -> Option<String> {
    files
        .iter()
        .filter_map(|f| Some((pick_rank(f, quality)?, f["name"].as_str()?)))
        .min_by_key(|(rank, _)| *rank)
        .map(|(_, n)| n.to_string())
}

/// `"5640.12"` ou `"01:34:00"` → secondes.
pub fn parse_length(s: &str) -> Option<i64> {
    if let Ok(v) = s.parse::<f64>() {
        return Some(v as i64);
    }
    let parts: Vec<i64> = s
        .split(':')
        .map(|p| p.parse().ok())
        .collect::<Option<_>>()?;
    Some(parts.iter().fold(0, |acc, p| acc * 60 + p))
}

fn license_label(url: &str) -> String {
    let u = url.to_ascii_lowercase();
    if u.contains("publicdomain") {
        "Domaine public".into()
    } else if u.contains("creativecommons.org/licenses/") {
        let kind = u
            .split("/licenses/")
            .nth(1)
            .and_then(|r| r.split('/').next())
            .unwrap_or("")
            .to_ascii_uppercase();
        format!("Creative Commons {kind}")
    } else {
        url.to_string()
    }
}

/// Champ texte ou premier élément d'une liste.
fn text(v: &Value) -> Option<String> {
    match v {
        Value::String(s) if !s.trim().is_empty() => Some(s.trim().to_string()),
        Value::Array(a) => a.iter().find_map(text),
        _ => None,
    }
}

fn year_of(v: &Value) -> Option<i64> {
    match v {
        Value::Number(n) => n.as_i64(),
        Value::String(s) => s.get(..4)?.parse().ok(),
        Value::Array(a) => a.iter().find_map(year_of),
        _ => None,
    }
    .filter(|y| (1850..=2100).contains(y))
}

/// Retire les balises HTML d'une description.
pub fn strip_html(s: &str) -> String {
    let mut out = String::new();
    let mut in_tag = false;
    for c in s.chars() {
        match c {
            '<' => in_tag = true,
            '>' if in_tag => {
                in_tag = false;
                out.push(' ');
            }
            _ if !in_tag => out.push(c),
            _ => {}
        }
    }
    out.replace("&amp;", "&")
        .replace("&quot;", "\"")
        .replace("&#39;", "'")
        .replace("&nbsp;", " ")
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
}

/// GET JSON avec cache : en cas d'échec réseau, la dernière réponse
/// enregistrée est renvoyée (`offline = true`).
fn cached_get(url: &str) -> Result<(Value, bool), String> {
    match host::http_get_json(url) {
        Ok(v) => {
            let mut keys: Vec<String> = host::storage_get("cache_keys").unwrap_or_default();
            keys.retain(|k| k != url);
            keys.push(url.to_string());
            while keys.len() > CACHE_KEYS {
                let old = keys.remove(0);
                let _ = host::storage_set(&old, Value::Null);
            }
            let _ = host::storage_set(url, &v);
            let _ = host::storage_set("cache_keys", &keys);
            Ok((v, false))
        }
        Err(e) => match host::storage_get::<Value>(url) {
            Some(v) => Ok((v, true)),
            None => Err(format!("Internet Archive ne répond pas ({e})")),
        },
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use epikodi_sdk::mock;
    use std::cell::RefCell;
    use std::collections::HashMap;
    use std::rc::Rc;

    fn files() -> Vec<Value> {
        serde_json::from_value(json!([
            {"name": "nosferatu.ogv", "format": "Ogg Video"},
            {"name": "nosferatu_512kb.mp4", "format": "512Kb MPEG4", "length": "5640.2"},
            {"name": "nosferatu.mp4", "format": "h.264", "length": "01:34:00"},
            {"name": "nosferatu.jpg", "format": "JPEG"}
        ]))
        .unwrap()
    }

    #[test]
    fn choix_du_fichier() {
        assert_eq!(
            pick_file(&files(), "auto").as_deref(),
            Some("nosferatu.mp4")
        );
        assert_eq!(
            pick_file(&files(), "basse").as_deref(),
            Some("nosferatu_512kb.mp4")
        );
        let only_ogv = vec![files()[0].clone()];
        assert_eq!(
            pick_file(&only_ogv, "auto").as_deref(),
            Some("nosferatu.ogv")
        );
        assert_eq!(pick_file(&[files()[3].clone()], "auto"), None);
    }

    #[test]
    fn duree_et_licence() {
        assert_eq!(parse_length("5640.2"), Some(5640));
        assert_eq!(parse_length("01:34:00"), Some(5640));
        assert_eq!(parse_length("abc"), None);
        assert_eq!(
            license_label("http://creativecommons.org/publicdomain/mark/1.0/"),
            "Domaine public"
        );
        assert_eq!(
            license_label("https://creativecommons.org/licenses/by-sa/4.0/"),
            "Creative Commons BY-SA"
        );
    }

    #[test]
    fn recherche_nettoyee() {
        assert_eq!(clean_query("nosferatu) OR (x:*"), "nosferatu OR x");
        assert_eq!(clean_query("  "), "");
    }

    #[test]
    fn analyse_de_la_recherche() {
        let body = json!({"response": {"numFound": 100, "docs": [
            {"identifier": "nosferatu_1922", "title": "Nosferatu", "year": "1922"},
            {"identifier": "sans_titre", "licenseurl": "http://creativecommons.org/publicdomain/mark/1.0/"}
        ]}});
        let page = parse_search(&body, 1, false).unwrap();
        assert_eq!(page["has_more"], true);
        assert_eq!(page["items"][0]["year"], 1922);
        assert_eq!(
            page["items"][0]["accessible_label"],
            "Nosferatu, film de 1922"
        );
        assert_eq!(page["items"][1]["title"], "sans_titre");
        let known = parse_search(&body, 1, true).unwrap();
        assert_eq!(known["items"].as_array().unwrap().len(), 1);
    }

    #[test]
    fn fiche() {
        let body = json!({"metadata": {"title": "Nosferatu", "date": "1922-03-04",
            "description": "<p>Un <b>vampire</b> &amp; un agent</p>",
            "licenseurl": "http://creativecommons.org/publicdomain/mark/1.0/"},
            "files": files()});
        let item = parse_item("nosferatu_1922", &body).unwrap();
        assert_eq!(item["year"], 1922);
        assert_eq!(item["overview"], "Un vampire & un agent");
        assert_eq!(item["license"], "Domaine public");
        assert_eq!(item["duration_s"], 5640);
        assert_eq!(item["playable"], true);
        assert!(parse_item("x", &json!({})).is_err());
    }

    /// Faux hôte : réseau réglable, stockage en mémoire.
    fn fake_host(online: Rc<RefCell<bool>>) {
        let store: Rc<RefCell<HashMap<String, Value>>> = Rc::default();
        mock::set_host(move |c| match c["call"].as_str().unwrap() {
            "http_get" if *online.borrow() => Ok(json!({"status": 200, "body":
                json!({"response": {"numFound": 1, "docs": [{"identifier": "a", "title": "A"}]}}).to_string()})),
            "http_get" => Err("réseau : hors ligne".into()),
            "storage_get" => Ok(store
                .borrow()
                .get(c["key"].as_str().unwrap())
                .cloned()
                .unwrap_or(Value::Null)),
            "storage_set" => {
                store
                    .borrow_mut()
                    .insert(c["key"].as_str().unwrap().into(), c["value"].clone());
                Ok(Value::Null)
            }
            "settings_get" => Ok(json!({"quality": "auto"})),
            other => Err(format!("permission refusée : {other}")),
        });
    }

    #[test]
    fn hors_ligne_sert_le_cache() {
        let online = Rc::new(RefCell::new(true));
        fake_host(online.clone());
        let mut ext = Archive;
        let first = ext
            .call("list_items", json!({"path": "/feature_films", "page": 1}))
            .unwrap();
        assert_eq!(first["offline"], false);
        *online.borrow_mut() = false;
        let cached = ext
            .call("list_items", json!({"path": "/feature_films", "page": 1}))
            .unwrap();
        assert_eq!(cached["offline"], true);
        assert_eq!(cached["items"][0]["id"], "a");
        let err = ext
            .call("list_items", json!({"path": "/film_noir", "page": 1}))
            .unwrap_err();
        assert!(err.contains("ne répond pas"));
    }

    #[test]
    fn entrees_refusees() {
        let mut ext = Archive;
        assert!(ext.call("get_item", json!({"id": "../../etc"})).is_err());
        assert!(ext
            .call("list_items", json!({"path": "/inconnue"}))
            .is_err());
        assert!(ext
            .call("delete_everything", json!({}))
            .unwrap_err()
            .starts_with("unknown_function"));
    }
}
