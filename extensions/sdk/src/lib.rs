//! SDK des extensions du media center.
//!
//! Une extension est une bibliothèque Rust compilée en WebAssembly
//! (`wasm32-unknown-unknown`). Elle implémente [`Extension`] et s'enregistre
//! avec [`export_extension!`] :
//!
//! ```ignore
//! use epikodi_sdk::{export_extension, host, json, Extension, Value};
//!
//! #[derive(Default)]
//! struct Hello;
//!
//! impl Extension for Hello {
//!     fn call(&mut self, function: &str, input: Value) -> Result<Value, String> {
//!         match function {
//!             "render_widget" => Ok(json!({ "title": "Bonjour", "primary": "👋" })),
//!             f => Err(epikodi_sdk::unknown(f)),
//!         }
//!     }
//! }
//!
//! export_extension!(Hello);
//! ```
//!
//! Le cœur appelle `call` avec le nom d'une fonction (`list_items`,
//! `render_widget`, `on_event`…) et une entrée JSON. L'extension n'a accès
//! à rien d'autre qu'aux fonctions de [`host`], filtrées par les permissions
//! acceptées par l'utilisateur.
//!
//! Hors WebAssembly (tests `cargo test`), les appels à l'hôte passent par
//! un faux hôte réglé avec [`mock::set_host`].

pub use serde_json::{self, json, Map, Value};

/// Ce que doit faire une extension : répondre aux appels du cœur.
pub trait Extension: Default + 'static {
    fn call(&mut self, function: &str, input: Value) -> Result<Value, String>;
}

/// Erreur à renvoyer pour une fonction non prise en charge : le cœur la
/// traite comme « fonction absente » (pas comme une panne).
pub fn unknown(function: &str) -> String {
    format!("unknown_function: {function}")
}

/// Enregistre le type qui implémente [`Extension`] et exporte l'ABI
/// (`ek_alloc`, `ek_call`).
#[macro_export]
macro_rules! export_extension {
    ($t:ty) => {
        #[no_mangle]
        pub extern "C" fn ek_alloc(len: i32) -> i32 {
            $crate::abi::alloc(len)
        }

        #[no_mangle]
        pub extern "C" fn ek_call(np: i32, nl: i32, ip: i32, il: i32) -> i64 {
            $crate::abi::call::<$t>(np, nl, ip, il)
        }
    };
}

/// ABI bas niveau (utilisée par [`export_extension!`]).
#[doc(hidden)]
pub mod abi {
    use std::any::Any;
    use std::cell::RefCell;

    use super::{json, Extension, Value};

    thread_local! {
        static STATE: RefCell<Option<Box<dyn Any>>> = const { RefCell::new(None) };
        static OUT: RefCell<Vec<u8>> = const { RefCell::new(Vec::new()) };
    }

    fn layout(len: usize) -> std::alloc::Layout {
        std::alloc::Layout::from_size_align(len.max(1), 1).expect("taille")
    }

    pub fn alloc(len: i32) -> i32 {
        // SAFETY : taille non nulle ; libéré par `take` avec la même taille.
        unsafe { std::alloc::alloc(layout(len as usize)) as i32 }
    }

    /// Récupère (et libère) un tampon écrit par l'hôte.
    unsafe fn take(ptr: i32, len: i32) -> Vec<u8> {
        let p = ptr as usize as *mut u8;
        let out = std::slice::from_raw_parts(p, len as usize).to_vec();
        std::alloc::dealloc(p, layout(len as usize));
        out
    }

    pub fn call<T: Extension>(np: i32, nl: i32, ip: i32, il: i32) -> i64 {
        // SAFETY : l'hôte a réservé ces tampons avec `ek_alloc`.
        let (name, input) = unsafe { (take(np, nl), take(ip, il)) };
        let name = String::from_utf8_lossy(&name).into_owned();
        let reply = match serde_json::from_slice::<Value>(&input) {
            Ok(input) => STATE.with(|s| {
                let mut s = s.borrow_mut();
                let state = s.get_or_insert_with(|| Box::new(T::default()));
                let ext = state.downcast_mut::<T>().expect("type de l'extension");
                ext.call(&name, input)
            }),
            Err(e) => Err(format!("entrée illisible : {e}")),
        };
        let json = match reply {
            Ok(v) => json!({ "ok": v }),
            Err(e) => json!({ "err": e }),
        };
        OUT.with(|o| {
            let mut o = o.borrow_mut();
            *o = serde_json::to_vec(&json).unwrap_or_else(|_| b"{\"err\":\"json\"}".to_vec());
            ((o.as_ptr() as usize as i64) << 32) | o.len() as i64
        })
    }
}

#[cfg(target_arch = "wasm32")]
mod ffi {
    #[link(wasm_import_module = "epikodi")]
    extern "C" {
        pub fn host_call(ptr: i32, len: i32) -> i32;
        pub fn host_result(ptr: i32);
    }
}

/// Faux hôte pour tester une extension avec `cargo test` (hors WASM).
#[cfg(not(target_arch = "wasm32"))]
pub mod mock {
    use std::cell::RefCell;

    use super::Value;

    type Handler = Box<dyn FnMut(&Value) -> Result<Value, String>>;

    thread_local! {
        static HOST: RefCell<Option<Handler>> = RefCell::new(None);
    }

    /// Répond aux appels de l'extension (`{"call": "http_get", …}`).
    pub fn set_host(f: impl FnMut(&Value) -> Result<Value, String> + 'static) {
        HOST.with(|h| *h.borrow_mut() = Some(Box::new(f)));
    }

    pub(crate) fn call(v: &Value) -> Result<Value, String> {
        HOST.with(|h| match h.borrow_mut().as_mut() {
            Some(f) => f(v),
            None => Err("aucun hôte (mock::set_host)".into()),
        })
    }
}

/// Appel brut à l'hôte : `{"call": "…", …}` → valeur ou message d'erreur.
pub fn host_call(call: Value) -> Result<Value, String> {
    #[cfg(target_arch = "wasm32")]
    {
        let bytes = serde_json::to_vec(&call).map_err(|e| e.to_string())?;
        // SAFETY : l'hôte lit `bytes` puis écrit au plus `n` octets dans `buf`.
        let n = unsafe { ffi::host_call(bytes.as_ptr() as i32, bytes.len() as i32) };
        let mut buf = vec![0u8; n.max(0) as usize];
        unsafe { ffi::host_result(buf.as_mut_ptr() as i32) };
        let reply: Value = serde_json::from_slice(&buf).map_err(|e| e.to_string())?;
        match reply {
            Value::Object(mut m) if m.contains_key("ok") => {
                Ok(m.remove("ok").unwrap_or(Value::Null))
            }
            Value::Object(m) => Err(m
                .get("err")
                .and_then(Value::as_str)
                .unwrap_or("erreur de l'hôte")
                .to_string()),
            _ => Err("réponse de l'hôte illisible".into()),
        }
    }
    #[cfg(not(target_arch = "wasm32"))]
    {
        mock::call(&call)
    }
}

/// Fonctions de l'hôte. Chacune demande une permission (voir le guide) ;
/// sans elle, l'appel échoue avec « permission refusée ».
pub mod host {
    use serde::de::DeserializeOwned;

    use super::{host_call, json, Map, Value};

    /// Réponse d'un GET.
    pub struct Response {
        pub status: u16,
        pub body: String,
    }

    /// GET HTTP(S) vers un domaine déclaré (`network`).
    pub fn http_get(url: &str) -> Result<Response, String> {
        let v = host_call(json!({ "call": "http_get", "url": url }))?;
        Ok(Response {
            status: v["status"].as_u64().unwrap_or(0) as u16,
            body: v["body"].as_str().unwrap_or("").to_string(),
        })
    }

    /// GET qui attend du JSON et un code 2xx (`network`).
    pub fn http_get_json(url: &str) -> Result<Value, String> {
        let r = http_get(url)?;
        if !(200..300).contains(&r.status) {
            return Err(format!("HTTP {}", r.status));
        }
        serde_json::from_str(&r.body).map_err(|e| format!("JSON invalide : {e}"))
    }

    /// Valeur enregistrée (`storage`), `None` si absente ou d'un autre type.
    pub fn storage_get<T: DeserializeOwned>(key: &str) -> Option<T> {
        let v = host_call(json!({ "call": "storage_get", "key": key })).ok()?;
        if v.is_null() {
            return None;
        }
        serde_json::from_value(v).ok()
    }

    /// Enregistre une valeur (`storage`) ; `null` l'efface.
    pub fn storage_set(key: &str, value: impl serde::Serialize) -> Result<(), String> {
        let value = serde_json::to_value(value).map_err(|e| e.to_string())?;
        host_call(json!({ "call": "storage_set", "key": key, "value": value })).map(|_| ())
    }

    /// Réglages de l'extension (valeurs choisies par l'utilisateur).
    pub fn settings() -> Map<String, Value> {
        match host_call(json!({ "call": "settings_get" })) {
            Ok(Value::Object(m)) => m,
            _ => Map::new(),
        }
    }

    /// Un réglage texte (vide si absent).
    pub fn setting_str(key: &str) -> String {
        settings()
            .get(key)
            .and_then(Value::as_str)
            .unwrap_or("")
            .to_string()
    }

    /// Heure courante, en millisecondes depuis 1970.
    pub fn now_ms() -> i64 {
        host_call(json!({ "call": "now" }))
            .ok()
            .and_then(|v| v.as_i64())
            .unwrap_or(0)
    }

    /// Demande à être rappelée (`on_timer`) dans `delay_ms`.
    pub fn schedule(delay_ms: u64) -> Result<(), String> {
        host_call(json!({ "call": "schedule", "delay_ms": delay_ms })).map(|_| ())
    }

    /// Journal du media center.
    pub fn log(level: &str, message: &str) {
        let _ = host_call(json!({ "call": "log", "level": level, "message": message }));
    }

    /// Message à l'utilisateur. `actions` : `(id, libellé)`, renvoyés à
    /// `on_action` quand l'utilisateur choisit un bouton.
    pub fn notify(level: &str, text: &str, actions: &[(&str, &str)]) -> Result<(), String> {
        let actions: Vec<Value> = actions
            .iter()
            .map(|(id, label)| json!({ "id": id, "label": label }))
            .collect();
        host_call(json!({ "call": "notify", "level": level, "text": text, "actions": actions }))
            .map(|_| ())
    }

    /// Redessine le widget de l'extension sur l'accueil (`ui.home`).
    pub fn widget_refresh() {
        let _ = host_call(json!({ "call": "widget_refresh" }));
    }

    /// Recherche dans la médiathèque (`library.read`).
    pub fn library_search(query: &str, limit: u32) -> Result<Value, String> {
        host_call(json!({ "call": "library_search", "query": query, "limit": limit }))
    }

    /// Fiche d'un média (`library.read`).
    pub fn library_get(media_id: i64) -> Result<Value, String> {
        host_call(json!({ "call": "library_get", "media_id": media_id }))
    }

    /// Commande de lecture : `play`, `pause`, `stop`, `next`…
    /// (`playback.control`).
    pub fn playback(action: &str) -> Result<(), String> {
        host_call(json!({ "call": "playback", "action": action })).map(|_| ())
    }

    /// Règle le volume, de 0 à 100 (`playback.control`).
    pub fn set_volume(level: i64) -> Result<(), String> {
        host_call(json!({ "call": "playback", "action": "volume", "level": level })).map(|_| ())
    }

    /// État du lecteur : `status`, `position_s`, `duration_s`, `volume`,
    /// `now_playing` (`playback.events`).
    pub fn playback_state() -> Result<Value, String> {
        host_call(json!({ "call": "playback_state" }))
    }
}

/// Encode une valeur pour une URL (`a b&c` → `a%20b%26c`).
pub fn url_encode(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for b in s.bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                out.push(b as char)
            }
            _ => out.push_str(&format!("%{b:02X}")),
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn encodage_url() {
        assert_eq!(
            url_encode("Le Voyage dans la Lune"),
            "Le%20Voyage%20dans%20la%20Lune"
        );
        assert_eq!(url_encode("été&x=1"), "%C3%A9t%C3%A9%26x%3D1");
    }

    #[test]
    fn hote_simule() {
        mock::set_host(|c| match c["call"].as_str() {
            Some("now") => Ok(json!(42)),
            _ => Err("permission refusée".into()),
        });
        assert_eq!(host::now_ms(), 42);
        assert!(host::http_get("https://x.org").is_err());
    }
}
