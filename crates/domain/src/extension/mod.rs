//! Extensions : manifeste, types, permissions.
//!
//! Une extension n'est pas digne de confiance par défaut : elle déclare ses
//! permissions, l'utilisateur les accepte, tout le reste est refusé.

use std::collections::BTreeMap;
use std::str::FromStr;

use serde::{Deserialize, Serialize};

use crate::{DomainError, DomainResult};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ExtensionType {
    /// Ajoute une source de médias.
    Source,
    /// Fournit des informations sur les médias.
    Metadata,
    /// Élément sur l'écran d'accueil ou service.
    Widget,
}

impl ExtensionType {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Source => "source",
            Self::Metadata => "metadata",
            Self::Widget => "widget",
        }
    }
}

impl FromStr for ExtensionType {
    type Err = DomainError;

    fn from_str(s: &str) -> Result<Self, Self::Err> {
        match s {
            "source" => Ok(Self::Source),
            "metadata" => Ok(Self::Metadata),
            "widget" => Ok(Self::Widget),
            _ => Err(DomainError::validation(
                "type",
                "source, metadata ou widget",
            )),
        }
    }
}

/// Permissions qu'une extension peut demander.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
pub enum Permission {
    /// Accès à internet.
    #[serde(rename = "network")]
    Network,
    /// Lecture de la médiathèque.
    #[serde(rename = "library.read")]
    LibraryRead,
    /// Ajout de médias (extensions « source »).
    #[serde(rename = "library.write")]
    LibraryWrite,
    /// Contrôle de la lecture.
    #[serde(rename = "playback.control")]
    PlaybackControl,
    /// Réception des événements de lecture.
    #[serde(rename = "playback.events")]
    PlaybackEvents,
    /// Stockage de données propres à l'extension.
    #[serde(rename = "storage")]
    Storage,
    /// Affichage d'un élément sur l'écran d'accueil.
    #[serde(rename = "ui.home")]
    UiHome,
}

impl Permission {
    pub const ALL: [Permission; 7] = [
        Self::Network,
        Self::LibraryRead,
        Self::LibraryWrite,
        Self::PlaybackControl,
        Self::PlaybackEvents,
        Self::Storage,
        Self::UiHome,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Network => "network",
            Self::LibraryRead => "library.read",
            Self::LibraryWrite => "library.write",
            Self::PlaybackControl => "playback.control",
            Self::PlaybackEvents => "playback.events",
            Self::Storage => "storage",
            Self::UiHome => "ui.home",
        }
    }

    /// Texte montré à l'utilisateur avant l'installation.
    pub fn description(self) -> &'static str {
        match self {
            Self::Network => "Accéder à internet",
            Self::LibraryRead => "Lire votre médiathèque",
            Self::LibraryWrite => "Ajouter des médias à votre médiathèque",
            Self::PlaybackControl => "Contrôler la lecture",
            Self::PlaybackEvents => "Savoir ce qui est en cours de lecture",
            Self::Storage => "Enregistrer ses propres données",
            Self::UiHome => "Afficher un élément sur l'écran d'accueil",
        }
    }
}

impl FromStr for Permission {
    type Err = DomainError;

    fn from_str(s: &str) -> Result<Self, Self::Err> {
        Self::ALL
            .into_iter()
            .find(|p| p.as_str() == s)
            .ok_or_else(|| {
                DomainError::validation("permissions", format!("permission inconnue : {s}"))
            })
    }
}

/// Permissions accordées : `{"network": true, "library.read": false}`.
/// Une permission absente est refusée.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(transparent)]
pub struct Grants(pub BTreeMap<Permission, bool>);

impl Grants {
    pub fn allows(&self, p: Permission) -> bool {
        self.0.get(&p).copied().unwrap_or(false)
    }

    /// Accorde exactement `accepted` parmi les permissions `requested`.
    /// Accepter une permission non demandée est une erreur.
    pub fn from_acceptance(
        requested: &[Permission],
        accepted: &[Permission],
    ) -> DomainResult<Self> {
        if let Some(p) = accepted.iter().find(|p| !requested.contains(p)) {
            return Err(DomainError::validation(
                "permissions",
                format!("« {} » n'est pas demandée par l'extension", p.as_str()),
            ));
        }
        Ok(Self(
            requested
                .iter()
                .map(|p| (*p, accepted.contains(p)))
                .collect(),
        ))
    }

    /// Toutes les permissions demandées ont-elles été accordées ?
    pub fn covers(&self, requested: &[Permission]) -> bool {
        requested.iter().all(|p| self.allows(*p))
    }
}

/// Version de l'API hôte (fonctions offertes aux extensions). Une extension
/// qui attend une version plus récente est refusée à l'installation.
pub const HOST_API_VERSION: u32 = 1;

/// Type d'un réglage : la TV en déduit le contrôle à afficher.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SettingKind {
    /// Texte libre.
    Text,
    /// Texte caché (clé d'API) : jamais renvoyé en clair aux apps.
    Secret,
    Bool,
    Number,
    /// Une valeur parmi `options`.
    Choice,
}

/// Réglage déclaré dans le manifeste (`[[setting]]`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SettingSpec {
    pub key: String,
    pub label: String,
    #[serde(rename = "type")]
    pub kind: SettingKind,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub options: Vec<String>,
    #[serde(default)]
    pub default: serde_json::Value,
    /// Page où obtenir la valeur (« clé gratuite sur … ») : les apps en
    /// font un lien (QR code sur la TV). https seulement.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub help_url: Option<String>,
}

impl SettingSpec {
    /// La valeur a-t-elle le bon type pour ce réglage ?
    pub fn accepts(&self, v: &serde_json::Value) -> bool {
        use serde_json::Value as V;
        match (self.kind, v) {
            (_, V::Null) => true,
            (SettingKind::Text | SettingKind::Secret, V::String(s)) => s.len() <= 1024,
            (SettingKind::Bool, V::Bool(_)) => true,
            (SettingKind::Number, V::Number(_)) => true,
            (SettingKind::Choice, V::String(s)) => self.options.iter().any(|o| o == s),
            _ => false,
        }
    }
}

/// Manifeste d'une extension (`manifest.toml` ou `manifest.json`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Manifest {
    pub id: String,
    pub name: String,
    pub version: String,
    pub author: String,
    #[serde(default)]
    pub description: String,
    #[serde(rename = "type")]
    pub kind: ExtensionType,
    #[serde(default)]
    pub permissions: Vec<Permission>,
    /// Fichier de code (module WASM), relatif au dossier de l'extension.
    #[serde(default = "default_entry")]
    pub entry: String,
    /// Réglages proposés à l'utilisateur, avec leurs valeurs par défaut.
    #[serde(default)]
    pub settings: serde_json::Map<String, serde_json::Value>,
    /// Version de l'API hôte attendue.
    #[serde(default = "default_api_version")]
    pub api_version: u32,
    /// Domaines joignables avec la permission `network` (sous-domaines
    /// compris). Obligatoire si `network` est demandée : une extension
    /// n'a jamais « tout internet ».
    #[serde(default)]
    pub domains: Vec<String>,
    /// Réglages typés, avec libellé (formulaire généré par la TV).
    #[serde(default, rename = "setting", alias = "settings_schema")]
    pub setting_specs: Vec<SettingSpec>,
    /// Types de médias pris en charge (extensions `metadata`).
    #[serde(default)]
    pub media_kinds: Vec<String>,
}

fn default_entry() -> String {
    "extension.wasm".into()
}

fn default_api_version() -> u32 {
    HOST_API_VERSION
}

/// Nom de domaine simple : `archive.org`, `www.omdbapi.com`.
fn is_domain(d: &str) -> bool {
    let labels: Vec<&str> = d.split('.').collect();
    labels.len() >= 2
        && d.len() <= 253
        && labels.iter().all(|l| {
            !l.is_empty()
                && l.len() <= 63
                && !l.starts_with('-')
                && !l.ends_with('-')
                && l.chars()
                    .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '-')
        })
        && !labels.last().unwrap().chars().all(|c| c.is_ascii_digit())
}

/// `host` appartient-il à un des `domains` (égal ou sous-domaine) ?
pub fn host_allowed(host: &str, domains: &[String]) -> bool {
    let host = host.trim_end_matches('.').to_ascii_lowercase();
    domains
        .iter()
        .any(|d| host == *d || host.ends_with(&format!(".{d}")))
}

impl Manifest {
    pub fn validate(&self) -> DomainResult<()> {
        let id_ok = (3..=64).contains(&self.id.len())
            && self.id.chars().all(|c| {
                c.is_ascii_lowercase() || c.is_ascii_digit() || matches!(c, '.' | '-' | '_')
            })
            && !self.id.starts_with('.')
            && !self.id.contains("..");
        if !id_ok {
            return Err(DomainError::validation(
                "id",
                "3 à 64 caractères : minuscules, chiffres, « . », « - », « _ »",
            ));
        }
        if self.name.trim().is_empty() {
            return Err(DomainError::validation("name", "obligatoire"));
        }
        if parse_version(&self.version).is_none() {
            return Err(DomainError::validation("version", "format x.y.z attendu"));
        }
        if self.author.trim().is_empty() {
            return Err(DomainError::validation("author", "obligatoire"));
        }
        let entry_ok = !self.entry.is_empty()
            && !self.entry.starts_with('/')
            && !self.entry.contains('\\')
            && !self.entry.split('/').any(|p| p == "..");
        if !entry_ok {
            return Err(DomainError::validation("entry", "chemin relatif attendu"));
        }
        let mut seen = self.permissions.clone();
        seen.sort();
        seen.dedup();
        if seen.len() != self.permissions.len() {
            return Err(DomainError::validation("permissions", "en double"));
        }
        if self.api_version == 0 || self.api_version > HOST_API_VERSION {
            return Err(DomainError::validation(
                "api_version",
                format!(
                    "version {} non prise en charge (hôte : {HOST_API_VERSION})",
                    self.api_version
                ),
            ));
        }
        if let Some(d) = self.domains.iter().find(|d| !is_domain(d)) {
            return Err(DomainError::validation(
                "domains",
                format!("« {d} » n'est pas un nom de domaine"),
            ));
        }
        if self.permissions.contains(&Permission::Network) && self.domains.is_empty() {
            return Err(DomainError::validation(
                "domains",
                "obligatoire avec la permission network",
            ));
        }
        let mut keys: Vec<&str> = self.setting_specs.iter().map(|s| s.key.as_str()).collect();
        keys.sort();
        keys.dedup();
        if keys.len() != self.setting_specs.len() {
            return Err(DomainError::validation("setting", "clé en double"));
        }
        for spec in &self.setting_specs {
            if spec.key.is_empty() || spec.label.trim().is_empty() {
                return Err(DomainError::validation(
                    "setting",
                    "clé et libellé obligatoires",
                ));
            }
            if spec.kind == SettingKind::Choice && spec.options.is_empty() {
                return Err(DomainError::validation(
                    "setting",
                    format!("« {} » : options obligatoires", spec.key),
                ));
            }
            if let Some(url) = &spec.help_url {
                let ok = url.len() <= 300
                    && url.strip_prefix("https://").is_some_and(|rest| {
                        !rest.is_empty() && !rest.chars().any(|c| c.is_whitespace())
                    });
                if !ok {
                    return Err(DomainError::validation(
                        "setting",
                        format!("« {} » : help_url doit être une adresse https", spec.key),
                    ));
                }
            }
            if !spec.accepts(&spec.default) {
                return Err(DomainError::validation(
                    "setting",
                    format!("« {} » : valeur par défaut invalide", spec.key),
                ));
            }
        }
        Ok(())
    }

    /// Valeurs par défaut des réglages : `[settings]` puis `[[setting]]`.
    pub fn default_settings(&self) -> serde_json::Map<String, serde_json::Value> {
        let mut out = self.settings.clone();
        for spec in &self.setting_specs {
            out.insert(spec.key.clone(), spec.default.clone());
        }
        out
    }

    /// Réglage typé déclaré pour `key`.
    pub fn setting(&self, key: &str) -> Option<&SettingSpec> {
        self.setting_specs.iter().find(|s| s.key == key)
    }
}

/// Version sémantique simplifiée `x.y.z`.
pub fn parse_version(v: &str) -> Option<(u64, u64, u64)> {
    let mut parts = v.split('.').map(|p| p.parse::<u64>().ok());
    let (a, b, c) = (parts.next()??, parts.next()??, parts.next()??);
    if parts.next().is_some() {
        return None;
    }
    Some((a, b, c))
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ExtensionStatus {
    #[default]
    Ok,
    /// Arrêtée par le superviseur (plantage, blocage, ressources).
    Crashed,
    Stopped,
}

impl ExtensionStatus {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Ok => "ok",
            Self::Crashed => "crashed",
            Self::Stopped => "stopped",
        }
    }
}

impl FromStr for ExtensionStatus {
    type Err = DomainError;

    fn from_str(s: &str) -> Result<Self, Self::Err> {
        match s {
            "ok" => Ok(Self::Ok),
            "crashed" => Ok(Self::Crashed),
            "stopped" => Ok(Self::Stopped),
            _ => Err(DomainError::validation("status", s.to_string())),
        }
    }
}

/// Une extension installée (table `extension`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Extension {
    pub id: String,
    pub name: String,
    pub version: String,
    pub kind: ExtensionType,
    pub install_path: String,
    pub enabled: bool,
    pub status: ExtensionStatus,
    pub last_error: Option<String>,
    pub permissions: Grants,
    pub settings: serde_json::Map<String, serde_json::Value>,
}

#[cfg(test)]
mod tests {
    use super::*;

    fn manifest() -> Manifest {
        Manifest {
            id: "weather.widget".into(),
            name: "Météo".into(),
            version: "1.0.0".into(),
            author: "Équipe".into(),
            description: String::new(),
            kind: ExtensionType::Widget,
            permissions: vec![Permission::Network, Permission::UiHome],
            entry: "extension.wasm".into(),
            settings: Default::default(),
            api_version: 1,
            domains: vec!["open-meteo.com".into()],
            setting_specs: vec![],
            media_kinds: vec![],
        }
    }

    #[test]
    fn domaines_et_version_d_api() {
        let mut m = manifest();
        m.domains.clear();
        assert!(m.validate().is_err(), "network sans domaine");
        let mut m = manifest();
        m.domains = vec!["192.168.1.1".into()];
        assert!(m.validate().is_err(), "adresse IP refusée");
        let mut m = manifest();
        m.api_version = HOST_API_VERSION + 1;
        assert!(m.validate().is_err());
        let d = vec!["archive.org".to_string()];
        assert!(host_allowed("archive.org", &d));
        assert!(host_allowed("ia800.us.archive.org", &d));
        assert!(!host_allowed("evilarchive.org", &d));
        assert!(!host_allowed("archive.org.evil.com", &d));
    }

    #[test]
    fn reglages_types() {
        let mut m = manifest();
        m.setting_specs = vec![SettingSpec {
            key: "quality".into(),
            label: "Qualité".into(),
            kind: SettingKind::Choice,
            options: vec!["auto".into(), "720p".into()],
            default: "auto".into(),
            help_url: None,
        }];
        assert!(m.validate().is_ok());
        assert_eq!(m.default_settings()["quality"], "auto");
        assert!(!m.setting_specs[0].accepts(&"1080p".into()));
        m.setting_specs[0].default = "4k".into();
        assert!(m.validate().is_err());
    }

    #[test]
    fn lien_d_aide_https_seulement() {
        let mut m = manifest();
        m.setting_specs = vec![SettingSpec {
            key: "api_key".into(),
            label: "Clé".into(),
            kind: SettingKind::Secret,
            options: vec![],
            default: "".into(),
            help_url: Some("https://www.omdbapi.com/apikey.aspx".into()),
        }];
        assert!(m.validate().is_ok());
        for bad in [
            "http://www.omdbapi.com/apikey.aspx",
            "javascript:alert(1)",
            "https://",
            "https://a b",
        ] {
            m.setting_specs[0].help_url = Some(bad.into());
            assert!(m.validate().is_err(), "{bad}");
        }
    }

    #[test]
    fn manifeste_valide() {
        assert!(manifest().validate().is_ok());
    }

    #[test]
    fn manifeste_invalide() {
        let mut m = manifest();
        m.id = "../evil".into();
        assert!(m.validate().is_err());
        let mut m = manifest();
        m.version = "1.0".into();
        assert!(m.validate().is_err());
        let mut m = manifest();
        m.entry = "../../etc/passwd".into();
        assert!(m.validate().is_err());
        let mut m = manifest();
        m.permissions = vec![Permission::Network, Permission::Network];
        assert!(m.validate().is_err());
    }

    #[test]
    fn manifeste_toml_et_permissions_texte() {
        let m: Manifest = serde_json::from_str(
            r#"{"id":"a.b","name":"A","version":"0.1.0","author":"x","type":"metadata",
                "permissions":["network","library.read"]}"#,
        )
        .unwrap();
        assert_eq!(
            m.permissions,
            vec![Permission::Network, Permission::LibraryRead]
        );
        assert_eq!(m.entry, "extension.wasm");
    }

    #[test]
    fn permissions_refusees_par_defaut() {
        let g = Grants::from_acceptance(
            &[Permission::Network, Permission::LibraryRead],
            &[Permission::Network],
        )
        .unwrap();
        assert!(g.allows(Permission::Network));
        assert!(!g.allows(Permission::LibraryRead));
        assert!(!g.allows(Permission::Storage), "non demandée = refusée");
        assert!(!g.covers(&[Permission::Network, Permission::LibraryRead]));
    }

    #[test]
    fn accepter_une_permission_non_demandee_est_refuse() {
        assert!(Grants::from_acceptance(&[Permission::Network], &[Permission::Storage]).is_err());
    }

    #[test]
    fn grants_json() {
        let g = Grants::from_acceptance(&[Permission::LibraryRead], &[Permission::LibraryRead])
            .unwrap();
        assert_eq!(
            serde_json::to_string(&g).unwrap(),
            r#"{"library.read":true}"#
        );
    }

    #[test]
    fn versions() {
        assert_eq!(parse_version("1.2.3"), Some((1, 2, 3)));
        assert!(parse_version("1.2.3") > parse_version("1.2.0"));
        assert_eq!(parse_version("1.2"), None);
        assert_eq!(parse_version("1.2.3.4"), None);
    }
}
