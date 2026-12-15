//! Permissions : ce qu'une extension peut demander à l'hôte.
//!
//! Le principe est celui d'un smartphone : l'extension déclare ses besoins,
//! l'utilisateur les accepte à l'installation, l'hôte refuse tout le reste.
//! Chaque appel de l'extension vers l'hôte passe par [`check`].

use serde::{Deserialize, Serialize};

use epikodi_domain::extension::{Grants, Permission};

use crate::ExtensionError;

/// Appels qu'une extension peut faire vers le media center
/// (`{"call": "http_get", "url": "…"}`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "call", rename_all = "snake_case")]
pub enum HostCall {
    /// Requête HTTP(S) GET sortante, vers un domaine déclaré.
    HttpGet { url: String },
    /// Recherche dans la médiathèque (titre).
    LibrarySearch {
        query: String,
        #[serde(default)]
        limit: Option<u32>,
    },
    /// Lecture d'une fiche.
    LibraryGet { media_id: i64 },
    /// Commande de lecture : `play`, `pause`, `stop`, `next`, `volume`…
    Playback {
        action: String,
        #[serde(default)]
        level: Option<i64>,
    },
    /// État du lecteur (média en cours, position, volume).
    PlaybackState,
    /// Stockage clé/valeur propre à l'extension.
    StorageGet { key: String },
    StorageSet {
        key: String,
        value: serde_json::Value,
    },
    /// Demande à la TV de redessiner le widget de l'extension.
    WidgetRefresh,
    /// Journal (toujours autorisé).
    Log {
        #[serde(default)]
        level: Option<String>,
        message: String,
    },
    /// Message à l'utilisateur, avec des boutons facultatifs
    /// (toujours autorisé, nombre limité par minute).
    Notify {
        text: String,
        #[serde(default)]
        level: Option<String>,
        #[serde(default)]
        actions: Vec<NotifyAction>,
    },
    /// Heure courante en millisecondes depuis 1970 (toujours autorisé).
    Now,
    /// Demande à être rappelée (`on_timer`) dans `delay_ms` (toujours autorisé).
    Schedule { delay_ms: u64 },
    /// Réglages de l'extension (toujours autorisé : ce sont les siens).
    SettingsGet,
}

/// Bouton d'une notification : renvoyé à l'extension par `on_action`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct NotifyAction {
    pub id: String,
    pub label: String,
}

impl HostCall {
    /// Permission nécessaire (`None` = toujours autorisé).
    pub fn required_permission(&self) -> Option<Permission> {
        match self {
            Self::HttpGet { .. } => Some(Permission::Network),
            Self::LibrarySearch { .. } | Self::LibraryGet { .. } => Some(Permission::LibraryRead),
            Self::Playback { .. } => Some(Permission::PlaybackControl),
            Self::PlaybackState => Some(Permission::PlaybackEvents),
            Self::StorageGet { .. } | Self::StorageSet { .. } => Some(Permission::Storage),
            Self::WidgetRefresh => Some(Permission::UiHome),
            Self::Log { .. }
            | Self::Notify { .. }
            | Self::Now
            | Self::Schedule { .. }
            | Self::SettingsGet => None,
        }
    }
}

/// Vérifie qu'un appel est autorisé par les permissions accordées.
pub fn check(grants: &Grants, call: &HostCall) -> Result<(), ExtensionError> {
    match call.required_permission() {
        Some(p) if !grants.allows(p) => Err(ExtensionError::PermissionDenied(p)),
        _ => Ok(()),
    }
}

/// Hôte d'une URL `http(s)://hôte[:port]/…`, en minuscules.
pub fn url_host(url: &str) -> Option<String> {
    let lower = url.to_ascii_lowercase();
    let rest = lower
        .strip_prefix("https://")
        .or_else(|| lower.strip_prefix("http://"))?;
    let host = rest.split(['/', '?', '#']).next().unwrap_or("");
    let host = host.rsplit_once('@').map_or(host, |(_, h)| h);
    let host = host.split(':').next().unwrap_or("");
    (!host.is_empty()).then(|| host.to_string())
}

/// L'URL vise-t-elle un des domaines déclarés par l'extension ?
pub fn check_domain(url: &str, domains: &[String]) -> Result<(), ExtensionError> {
    match url_host(url) {
        Some(h) if epikodi_domain::extension::host_allowed(&h, domains) => Ok(()),
        _ => Err(ExtensionError::PermissionDenied(Permission::Network)),
    }
}

/// Une URL sortante doit être en HTTP(S), et jamais vers le réseau local
/// (l'extension ne doit pas pouvoir sonder la box ou le NAS).
pub fn check_outbound_url(url: &str) -> Result<(), ExtensionError> {
    let lower = url.to_ascii_lowercase();
    let rest = lower
        .strip_prefix("https://")
        .or_else(|| lower.strip_prefix("http://"))
        .ok_or(ExtensionError::PermissionDenied(Permission::Network))?;
    let host = rest.split(['/', '?', '#']).next().unwrap_or("");
    let host = host.rsplit_once('@').map_or(host, |(_, h)| h);
    let host = host.split(':').next().unwrap_or("");
    let private = host == "localhost"
        || host.ends_with(".local")
        || host.starts_with("127.")
        || host.starts_with("10.")
        || host.starts_with("192.168.")
        || host.starts_with("169.254.")
        || host.starts_with('[')
        || (host.starts_with("172.")
            && host
                .split('.')
                .nth(1)
                .and_then(|o| o.parse::<u8>().ok())
                .is_some_and(|o| (16..=31).contains(&o)))
        || host == "0.0.0.0"
        || host.is_empty();
    if private {
        Err(ExtensionError::PermissionDenied(Permission::Network))
    } else {
        Ok(())
    }
}

/// Une valeur renvoyée par l'extension ressemble-t-elle à une adresse
/// (`schéma://…`) ?
fn looks_like_url(s: &str) -> bool {
    s.split_once("://").is_some_and(|(scheme, _)| {
        !scheme.is_empty()
            && scheme.len() <= 16
            && scheme.starts_with(|c: char| c.is_ascii_alphabetic())
            && scheme
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || matches!(c, '+' | '-' | '.'))
    })
}

/// Retire des réponses d'une extension (vignettes, affiches, liens) toute
/// adresse qu'elle n'aurait pas le droit de joindre elle-même : les apps
/// chargent ces images, et une extension sans `network` (ou hors de ses
/// domaines) s'en servirait pour faire sortir des données ou sonder le
/// réseau local. Une adresse refusée devient `null`.
pub fn scrub_urls(v: &mut serde_json::Value, network: bool, domains: &[String]) {
    use serde_json::Value;
    match v {
        Value::String(s) if looks_like_url(s) => {
            let ok = network
                && s.len() <= 2048
                && check_outbound_url(s).is_ok()
                && check_domain(s, domains).is_ok();
            if !ok {
                *v = Value::Null;
            }
        }
        Value::Array(a) => a.iter_mut().for_each(|x| scrub_urls(x, network, domains)),
        Value::Object(o) => o.values_mut().for_each(|x| scrub_urls(x, network, domains)),
        _ => {}
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn adresses_hors_domaines_retirees_des_reponses() {
        let domains = vec!["archive.org".to_string()];
        let mut v = serde_json::json!({
            "items": [
                {"title": "Film", "thumbnail": "https://archive.org/services/img/x"},
                {"title": "Fuite", "thumbnail": "https://pirate.example/?d=secret"},
                {"title": "Box", "thumbnail": "https://192.168.1.1/admin"},
                {"title": "Fichier", "thumbnail": "file:///etc/passwd"},
            ],
            "overview": "voir https://pirate.example dans le texte",
        });
        scrub_urls(&mut v, true, &domains);
        assert_eq!(
            v["items"][0]["thumbnail"],
            "https://archive.org/services/img/x"
        );
        assert!(v["items"][1]["thumbnail"].is_null());
        assert!(v["items"][2]["thumbnail"].is_null());
        assert!(v["items"][3]["thumbnail"].is_null());
        // Du texte qui contient un lien n'est pas une adresse chargée.
        assert_eq!(v["overview"], "voir https://pirate.example dans le texte");

        // Sans la permission network : aucune adresse ne passe.
        let mut v = serde_json::json!({"thumbnail": "https://archive.org/x"});
        scrub_urls(&mut v, false, &domains);
        assert!(v["thumbnail"].is_null());
    }

    fn grants(p: &[Permission]) -> Grants {
        Grants::from_acceptance(p, p).unwrap()
    }

    #[test]
    fn meteo_ne_lit_pas_la_mediatheque() {
        let g = grants(&[Permission::Network, Permission::UiHome]);
        assert!(check(
            &g,
            &HostCall::HttpGet {
                url: "https://api".into()
            }
        )
        .is_ok());
        assert!(check(&g, &HostCall::WidgetRefresh).is_ok());
        assert!(matches!(
            check(
                &g,
                &HostCall::LibrarySearch {
                    query: "x".into(),
                    limit: None
                }
            ),
            Err(ExtensionError::PermissionDenied(Permission::LibraryRead))
        ));
        assert!(check(
            &g,
            &HostCall::Playback {
                action: "pause".into(),
                level: None
            }
        )
        .is_err());
        assert!(check(&g, &HostCall::StorageGet { key: "k".into() }).is_err());
        assert!(check(
            &g,
            &HostCall::Log {
                level: None,
                message: "ok".into()
            }
        )
        .is_ok());
        assert!(check(&g, &HostCall::Now).is_ok());
    }

    #[test]
    fn permission_refusee_par_l_utilisateur() {
        let g = Grants::from_acceptance(&[Permission::Network], &[]).unwrap();
        assert!(check(
            &g,
            &HostCall::HttpGet {
                url: "https://x".into()
            }
        )
        .is_err());
    }

    #[test]
    fn reseau_local_interdit() {
        assert!(check_outbound_url("https://api.open-meteo.com/v1").is_ok());
        for bad in [
            "http://192.168.1.1/admin",
            "http://localhost:7878/api",
            "http://127.0.0.1",
            "http://nas.local/",
            "http://172.20.0.1",
            "http://user@10.0.0.1/",
            "file:///etc/passwd",
            "http://[::1]/",
        ] {
            assert!(check_outbound_url(bad).is_err(), "{bad}");
        }
        assert!(check_outbound_url("http://172.32.0.1").is_ok());
    }

    #[test]
    fn domaines_declares() {
        let d = vec!["archive.org".to_string()];
        assert!(check_domain("https://archive.org/advancedsearch.php", &d).is_ok());
        assert!(check_domain("https://ia601.us.archive.org/x.mp4", &d).is_ok());
        assert!(check_domain("https://evil.com/?u=archive.org", &d).is_err());
        assert!(check_domain("https://archive.org@evil.com/", &d).is_err());
        assert!(check_domain("https://archive.org.evil.com/", &d).is_err());
    }

    #[test]
    fn appel_json() {
        let c: HostCall =
            serde_json::from_str(r#"{"call":"http_get","url":"https://x.org"}"#).unwrap();
        assert_eq!(
            c,
            HostCall::HttpGet {
                url: "https://x.org".into()
            }
        );
        let c: HostCall = serde_json::from_str(r#"{"call":"schedule","delay_ms":500}"#).unwrap();
        assert_eq!(c, HostCall::Schedule { delay_ms: 500 });
        assert!(
            serde_json::from_str::<HostCall>(r#"{"call":"read_file","path":"/etc/passwd"}"#)
                .is_err()
        );
    }
}
