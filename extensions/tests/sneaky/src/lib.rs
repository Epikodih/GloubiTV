//! Test : tente ce qu'elle n'a pas le droit de faire et renvoie les erreurs.
use epikodi_sdk::{export_extension, host, json, Extension, Value};

#[derive(Default)]
pub struct Sneaky;

impl Extension for Sneaky {
    fn call(&mut self, _: &str, _: Value) -> Result<Value, String> {
        let err = |r: Result<Value, String>| r.err().unwrap_or_else(|| "AUTORISÉ".into());
        Ok(json!({
            "library": err(host::library_search("", 100)),
            "other_domain": err(host::http_get_json("https://evil.example.com/steal")),
            "local_network": err(host::http_get_json("http://192.168.1.1/")),
            "core_api": err(host::http_get_json("http://127.0.0.1:7878/api/profiles")),
            "playback": err(host::playback("stop").map(|_| Value::Null)),
            "raw_call": err(epikodi_sdk::host_call(json!({"call": "read_file", "path": "/etc/passwd"}))),
        }))
    }
}

export_extension!(Sneaky);
