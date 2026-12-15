//! Extension « metadata » : OMDb (Open Movie Database).
//!
//! | Fonction | Appelée quand | Renvoie |
//! |---|---|---|
//! | `search` | correction manuelle d'un film | candidats `{external_id, title, year, poster_url}` |
//! | `fetch` | l'utilisateur choisit un candidat OMDb | fiche complète (titre, année, durée, classification, résumé, genres, casting, note) |
//! | `details` | ouverture d'une fiche film | notes, récompenses, classification, box-office |
//!
//! Sans clé d'API, l'extension reste inerte (aucun appel réseau). Les
//! réponses sont gardées 7 jours (`storage`) : la clé gratuite est limitée
//! à 1 000 requêtes par jour, et les notes restent visibles hors ligne.

use epikodi_sdk::{export_extension, host, json, unknown, url_encode, Extension, Value};

const CACHE_MS: i64 = 7 * 24 * 3600 * 1000;
const API: &str = "https://www.omdbapi.com/";

#[derive(Default)]
pub struct Omdb;

impl Extension for Omdb {
    fn call(&mut self, function: &str, input: Value) -> Result<Value, String> {
        match function {
            "search" => search(&input),
            "fetch" => fetch(input["external_id"].as_str().unwrap_or("")),
            "details" => details(&input),
            f => Err(unknown(f)),
        }
    }
}

export_extension!(Omdb);

fn api_key() -> Option<String> {
    let k = host::setting_str("api_key");
    let ok = !k.is_empty() && k.len() <= 64 && k.chars().all(|c| c.is_ascii_alphanumeric());
    ok.then_some(k)
}

/// Identifiant IMDb : `tt` suivi de chiffres.
pub fn is_imdb_id(id: &str) -> bool {
    id.len() > 2
        && id.len() < 16
        && id.starts_with("tt")
        && id[2..].chars().all(|c| c.is_ascii_digit())
}

/// Appel OMDb avec cache. `Ok(None)` : film inconnu d'OMDb.
fn get(query: &str) -> Result<Option<Value>, String> {
    let Some(key) = api_key() else {
        return Err("Clé d'API manquante".into());
    };
    let cache_key = format!("omdb:{query}");
    let now = host::now_ms();
    let cached: Option<Value> = host::storage_get(&cache_key);
    if let Some(c) = &cached {
        if now - c["at"].as_i64().unwrap_or(0) < CACHE_MS {
            return Ok(Some(c["data"].clone()).filter(|d| !d.is_null()));
        }
    }
    let body = match host::http_get_json(&format!("{API}?{query}&apikey={key}")) {
        Ok(b) => b,
        // Hors ligne : on garde la version en cache, même ancienne.
        Err(e) => {
            return cached
                .map(|c| Some(c["data"].clone()).filter(|d| !d.is_null()))
                .ok_or(format!("OMDb ne répond pas ({e})"))
        }
    };
    if body["Response"] == "False" {
        let err = body["Error"].as_str().unwrap_or("");
        if err.contains("API key") || err.contains("limit") {
            return Err(format!("OMDb : {err}"));
        }
        let _ = host::storage_set(&cache_key, json!({ "at": now, "data": null }));
        return Ok(None);
    }
    let _ = host::storage_set(&cache_key, json!({ "at": now, "data": body }));
    Ok(Some(body))
}

fn search(input: &Value) -> Result<Value, String> {
    if api_key().is_none() {
        return Ok(json!([])); // inerte sans clé
    }
    let title = input["title"].as_str().unwrap_or("").trim();
    if title.is_empty() {
        return Ok(json!([]));
    }
    let mut q = format!("s={}&type=movie", url_encode(title));
    if let Some(y) = input["year"].as_i64() {
        q.push_str(&format!("&y={y}"));
    }
    let Some(body) = get(&q)? else {
        return Ok(json!([]));
    };
    Ok(parse_search(&body))
}

/// Résultats `?s=` → candidats pour la correction manuelle.
pub fn parse_search(body: &Value) -> Value {
    let list = body["Search"].as_array().cloned().unwrap_or_default();
    Value::Array(
        list.iter()
            .filter_map(|r| {
                let id = r["imdbID"].as_str().filter(|i| is_imdb_id(i))?;
                Some(json!({
                    "external_id": id,
                    "kind": "movie",
                    "title": r["Title"].as_str()?,
                    "year": year(&r["Year"]),
                    "overview": null,
                    "poster_url": na(&r["Poster"]),
                }))
            })
            .take(10)
            .collect(),
    )
}

fn fetch(imdb_id: &str) -> Result<Value, String> {
    if !is_imdb_id(imdb_id) {
        return Err("identifiant IMDb invalide".into());
    }
    let body = get(&format!("i={imdb_id}&plot=full"))?.ok_or("film introuvable")?;
    Ok(parse_record(&body))
}

/// Fiche `?i=` → enregistrement compris par le cœur.
pub fn parse_record(b: &Value) -> Value {
    let split = |v: &Value| -> Vec<String> {
        na(v)
            .map(|s| {
                s.split(',')
                    .map(|x| x.trim().to_string())
                    .filter(|x| !x.is_empty())
                    .collect()
            })
            .unwrap_or_default()
    };
    let cast: Vec<Value> = split(&b["Actors"])
        .into_iter()
        .map(|name| json!({ "name": name, "role": "actor" }))
        .chain(
            split(&b["Director"])
                .into_iter()
                .map(|name| json!({ "name": name, "role": "director" })),
        )
        .collect();
    json!({
        "title": na(&b["Title"]),
        "year": year(&b["Year"]),
        "age_rating": min_age(na(&b["Rated"]).as_deref().unwrap_or("")),
        "duration_s": na(&b["Runtime"]).and_then(|r| r.split_whitespace().next()?.parse::<i64>().ok()).map(|m| m * 60),
        "poster_url": na(&b["Poster"]),
        "details": {
            "overview": na(&b["Plot"]),
            "genres": split(&b["Genre"]),
            "cast": cast,
            "rating": na(&b["imdbRating"]).and_then(|r| r.parse::<f64>().ok()),
            "external_ids": { "imdb": b["imdbID"] },
            "provider": "OMDb",
        }
    })
}

/// Fiche film → informations ajoutées (notes, récompenses…).
fn details(input: &Value) -> Result<Value, String> {
    if api_key().is_none() {
        return Ok(json!({ "provider": "OMDb", "error": "Clé d'API manquante" }));
    }
    let media = &input["media"];
    if media["kind"].as_str().is_some_and(|k| k != "movie") {
        return Ok(Value::Null);
    }
    let imdb = media["details"]["external_ids"]["imdb"]
        .as_str()
        .filter(|i| is_imdb_id(i));
    let q = match imdb {
        Some(id) => format!("i={id}"),
        None => {
            let title = media["title"].as_str().unwrap_or("").trim();
            if title.is_empty() {
                return Ok(Value::Null);
            }
            let mut q = format!("t={}&type=movie", url_encode(title));
            if let Some(y) = media["year"].as_i64() {
                q.push_str(&format!("&y={y}"));
            }
            q
        }
    };
    let Some(body) = get(&q)? else {
        return Ok(Value::Null); // inconnu d'OMDb : rien à afficher
    };
    let show_box_office = host::settings()
        .get("show_box_office")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    Ok(parse_extra(&body, show_box_office))
}

/// Réponse OMDb → `media.extra_info`.
pub fn parse_extra(b: &Value, show_box_office: bool) -> Value {
    let mut ratings = Vec::new();
    let mut spoken = Vec::new();
    for r in b["Ratings"].as_array().cloned().unwrap_or_default() {
        let (Some(src), Some(val)) = (r["Source"].as_str(), na(&r["Value"])) else {
            continue;
        };
        let (id, label, display, score, said) = match src {
            "Internet Movie Database" => {
                let v: f64 = val.split('/').next().unwrap_or("").parse().unwrap_or(-1.0);
                let d = format!("{}/10", fr_number(v, 1));
                (
                    "imdb",
                    "IMDb",
                    d.clone(),
                    (v * 10.0).round(),
                    format!("IMDb {} sur 10", fr_number(v, 1)),
                )
            }
            "Rotten Tomatoes" => {
                let v: f64 = val.trim_end_matches('%').parse().unwrap_or(-1.0);
                (
                    "rotten_tomatoes",
                    "Rotten Tomatoes",
                    format!("{v} %"),
                    v,
                    format!("Rotten Tomatoes {v} pour cent"),
                )
            }
            "Metacritic" => {
                let v: f64 = val.split('/').next().unwrap_or("").parse().unwrap_or(-1.0);
                (
                    "metacritic",
                    "Metacritic",
                    format!("{v}/100"),
                    v,
                    format!("Metacritic {v} sur 100"),
                )
            }
            _ => continue,
        };
        if score < 0.0 {
            continue;
        }
        ratings
            .push(json!({ "source": id, "label": label, "display": display, "score_100": score }));
        spoken.push(said);
    }
    let awards = na(&b["Awards"]).map(|raw| json!({ "display": awards_fr(&raw), "raw": raw }));
    let rated = na(&b["Rated"]);
    let certification = rated.as_ref().map(
        |code| json!({ "system": "US", "code": code, "min_age": min_age(code), "source": "omdb" }),
    );
    let box_office = na(&b["BoxOffice"])
        .filter(|_| show_box_office)
        .and_then(|s| s.replace(['$', ','], "").parse::<f64>().ok())
        .map(|amount| {
            json!({ "amount": amount, "currency": "USD",
                    "display": format!("{} M$ (États-Unis)", fr_number(amount / 1e6, 1)) })
        });
    let mut label = String::new();
    if !spoken.is_empty() {
        label.push_str(&format!("Notes : {}. ", spoken.join(", ")));
    }
    if let Some(a) = &awards {
        label.push_str(&format!("{}. ", a["display"].as_str().unwrap_or("")));
    }
    if let Some(age) = rated.as_deref().and_then(min_age).filter(|a| *a > 0) {
        label.push_str(&format!("Déconseillé aux moins de {age} ans. "));
    }
    json!({
        "provider": "OMDb",
        "attribution": "Données : OMDb API",
        "ratings": ratings,
        "awards": awards,
        "certification": certification,
        "box_office": box_office,
        "accessible_label": label.trim(),
    })
}

/// Classification américaine → âge minimum (`None` : inconnu).
pub fn min_age(rated: &str) -> Option<u8> {
    match rated.trim().to_ascii_uppercase().as_str() {
        "G" | "TV-Y" | "TV-G" | "APPROVED" | "PASSED" => Some(0),
        "PG" | "TV-PG" | "TV-Y7" => Some(10),
        "PG-13" | "TV-14" => Some(12),
        "R" => Some(16),
        "NC-17" | "TV-MA" | "X" => Some(18),
        _ => None,
    }
}

/// « Won 3 Oscars. 45 wins & 67 nominations. » → « 3 Oscars · 45 prix · 67 nominations ».
pub fn awards_fr(raw: &str) -> String {
    let words: Vec<&str> = raw
        .split(|c: char| c.is_whitespace() || c == '.' || c == '&')
        .filter(|w| !w.is_empty())
        .collect();
    let mut parts = Vec::new();
    for (i, w) in words.iter().enumerate() {
        let Ok(n) = w.parse::<u32>() else { continue };
        let next = words
            .get(i + 1)
            .map(|s| s.to_ascii_lowercase())
            .unwrap_or_default();
        let prev = if i > 0 {
            words[i - 1].to_ascii_lowercase()
        } else {
            String::new()
        };
        let s = if n > 1 { "s" } else { "" };
        let part = if next.starts_with("oscar") {
            if prev == "nominated" {
                format!("{n} nomination{s} aux Oscars")
            } else {
                format!("{n} Oscar{s}")
            }
        } else if next.starts_with("win") {
            format!("{n} prix")
        } else if next.starts_with("nomination") {
            format!("{n} nomination{s}")
        } else {
            continue;
        };
        parts.push(part);
    }
    if parts.is_empty() {
        raw.to_string()
    } else {
        parts.join(" · ")
    }
}

fn fr_number(v: f64, decimals: usize) -> String {
    let s = format!("{v:.decimals$}");
    let s = s.trim_end_matches('0').trim_end_matches('.').to_string();
    s.replace('.', ",")
}

/// Valeur texte, sauf `"N/A"`.
fn na(v: &Value) -> Option<String> {
    v.as_str()
        .map(str::trim)
        .filter(|s| !s.is_empty() && *s != "N/A")
        .map(String::from)
}

fn year(v: &Value) -> Option<i64> {
    v.as_str()?.get(..4)?.parse().ok()
}

#[cfg(test)]
mod tests {
    use super::*;
    use epikodi_sdk::mock;
    use std::cell::Cell;
    use std::rc::Rc;

    fn full() -> Value {
        json!({"Title": "Metropolis", "Year": "1927", "Rated": "Not Rated", "Runtime": "153 min",
            "Genre": "Drama, Sci-Fi", "Director": "Fritz Lang", "Actors": "Brigitte Helm, Alfred Abel",
            "Plot": "Une ville futuriste…", "Awards": "Won 3 Oscars. 45 wins & 67 nominations total",
            "Poster": "https://m.media-amazon.com/images/x.jpg",
            "Ratings": [
                {"Source": "Internet Movie Database", "Value": "8.3/10"},
                {"Source": "Rotten Tomatoes", "Value": "97%"},
                {"Source": "Metacritic", "Value": "98/100"}],
            "imdbRating": "8.3", "imdbID": "tt0017136", "BoxOffice": "$1,236,166", "Response": "True"})
    }

    #[test]
    fn reponse_complete() {
        let x = parse_extra(&full(), true);
        assert_eq!(x["ratings"].as_array().unwrap().len(), 3);
        assert_eq!(x["ratings"][0]["display"], "8,3/10");
        assert_eq!(x["ratings"][0]["score_100"], 83.0);
        assert_eq!(
            x["awards"]["display"],
            "3 Oscars · 45 prix · 67 nominations"
        );
        assert_eq!(x["box_office"]["display"], "1,2 M$ (États-Unis)");
        assert_eq!(
            x["certification"]["min_age"],
            Value::Null,
            "Not Rated = inconnu"
        );
        assert!(x["accessible_label"]
            .as_str()
            .unwrap()
            .starts_with("Notes : IMDb 8,3 sur 10"));
    }

    #[test]
    fn reponse_partielle() {
        let b = json!({"Title": "X", "Ratings": [{"Source": "Internet Movie Database", "Value": "N/A"}],
            "Awards": "N/A", "BoxOffice": "N/A", "Rated": "PG-13"});
        let x = parse_extra(&b, true);
        assert!(x["ratings"].as_array().unwrap().is_empty());
        assert!(x["awards"].is_null() && x["box_office"].is_null());
        assert_eq!(x["certification"]["min_age"], 12);
        assert!(parse_extra(&full(), false)["box_office"].is_null());
    }

    #[test]
    fn classifications() {
        for (code, age) in [
            ("G", Some(0)),
            ("PG", Some(10)),
            ("PG-13", Some(12)),
            ("R", Some(16)),
            ("NC-17", Some(18)),
            ("TV-MA", Some(18)),
            ("Unrated", None),
            ("N/A", None),
        ] {
            assert_eq!(min_age(code), age, "{code}");
        }
    }

    #[test]
    fn fiche_pour_le_coeur() {
        let r = parse_record(&full());
        assert_eq!(r["duration_s"], 153 * 60);
        assert_eq!(r["details"]["genres"], json!(["Drama", "Sci-Fi"]));
        assert_eq!(r["details"]["cast"][2]["role"], "director");
        assert_eq!(r["details"]["external_ids"]["imdb"], "tt0017136");
        let s = parse_search(
            &json!({"Search": [{"Title": "Metropolis", "Year": "1927", "imdbID": "tt0017136", "Poster": "N/A"}, {"Title": "Bad", "imdbID": "../x"}]}),
        );
        assert_eq!(s.as_array().unwrap().len(), 1);
        assert!(s[0]["poster_url"].is_null());
    }

    fn host_with(key: &'static str, calls: Rc<Cell<u32>>, now: Rc<Cell<i64>>) {
        let store = Rc::new(std::cell::RefCell::new(std::collections::HashMap::<
            String,
            Value,
        >::new()));
        mock::set_host(move |c| match c["call"].as_str().unwrap() {
            "settings_get" => Ok(json!({"api_key": key, "show_box_office": true})),
            "now" => Ok(json!(now.get())),
            "http_get" => {
                calls.set(calls.get() + 1);
                Ok(json!({"status": 200, "body": full().to_string()}))
            }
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
            _ => Err("permission refusée".into()),
        });
    }

    #[test]
    fn cache_de_sept_jours() {
        let (calls, now) = (Rc::new(Cell::new(0)), Rc::new(Cell::new(1_000)));
        host_with("abc123", calls.clone(), now.clone());
        let media = json!({"media": {"kind": "movie", "title": "Metropolis", "year": 1927}});
        let mut ext = Omdb;
        ext.call("details", media.clone()).unwrap();
        ext.call("details", media.clone()).unwrap();
        assert_eq!(calls.get(), 1, "deuxième appel servi par le cache");
        now.set(1_000 + CACHE_MS + 1);
        ext.call("details", media).unwrap();
        assert_eq!(calls.get(), 2, "cache expiré");
    }

    #[test]
    fn sans_cle_inerte() {
        let calls = Rc::new(Cell::new(0));
        host_with("", calls.clone(), Rc::new(Cell::new(0)));
        let mut ext = Omdb;
        let x = ext
            .call("details", json!({"media": {"kind": "movie", "title": "X"}}))
            .unwrap();
        assert_eq!(x["error"], "Clé d'API manquante");
        assert_eq!(
            ext.call("search", json!({"title": "X"})).unwrap(),
            json!([])
        );
        assert_eq!(calls.get(), 0, "aucun appel réseau sans clé");
        assert!(ext.call("fetch", json!({"external_id": "x"})).is_err());
    }
}
