//! Messages échangés entre le cœur et les apps (HTTP, WebSocket, SSE).
//!
//! C'est le contrat avec le client Dart : chaque structure correspondant à un
//! fichier de `fixtures/` est vérifiée par un test (décodage puis réencodage
//! à l'identique). Les dates sont en ISO 8601 UTC, les champs en snake_case.

use serde::{Deserialize, Serialize};
use serde_json::Value;

use crate::extension::{ExtensionStatus, ExtensionType, Permission};
use crate::media::{MatchStatus, MediaKind, MediaStatus};
use crate::playback::PlayerStatus;
use crate::queue::{QueueMode, RepeatMode};
use crate::source::{Credentials, Protocol, SourceStatus};
use crate::Id;

// ------------------------------------------------------------------ erreurs

/// `{"error": {"code", "message", "details"}}`
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ErrorResponse {
    pub error: ErrorBody,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ErrorBody {
    pub code: String,
    pub message: String,
    /// Facultatif : `null` quand il n'y a rien à préciser.
    #[serde(default)]
    pub details: Option<Value>,
}

// ------------------------------------------------------------------- santé

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct HealthResponse {
    pub status: String,
    pub version: String,
}

// --------------------------------------------------------------------- TV

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TvConnectRequest {
    pub model: String,
    pub platform: String,
    pub app_version: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TvConnectResponse {
    pub tv_session_id: String,
    pub lan_ip: String,
    pub pairing: PairingInfo,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PairingInfo {
    pub code: String,
    pub expires_at: String,
    pub expires_in_s: i64,
    pub attempts_left: u32,
    pub qr: QrInfo,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct QrInfo {
    pub payload: String,
    pub format: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TvRefreshRequest {
    pub tv_session_id: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TvRefreshResponse {
    pub pairing: PairingInfo,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TvPhase {
    /// Code affiché, aucun téléphone appairé.
    Pairing,
    /// Téléphone appairé, profil pas encore choisi.
    Paired,
    /// Profil actif.
    Ready,
}

/// `GET /api/tv/status` et chaque message du flux `GET /api/tv/events`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TvStatus {
    pub phase: TvPhase,
    pub pairing: Option<PairingInfo>,
    pub device: Option<DeviceSummary>,
    pub active_profile: Option<ProfileView>,
    pub guest: GuestInfo,
    pub can_create: bool,
    pub profiles: Vec<ProfileListItem>,
}

// -------------------------------------------------------------- appairage

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PairRequest {
    pub code: String,
    pub device: PairDevice,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PairDevice {
    pub name: String,
    #[serde(default)]
    pub install_id: Option<String>,
    #[serde(default)]
    pub platform: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PairResponse {
    pub token: String,
    pub token_type: String,
    pub expires_at: Option<String>,
    pub device: DeviceSummary,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct DeviceSummary {
    pub id: Id,
    pub name: String,
}

/// Appareil dans `GET /api/session` et `GET /api/devices`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SessionDevice {
    pub id: Id,
    pub name: String,
    pub paired_at: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct DeviceView {
    pub id: Id,
    pub name: String,
    pub platform: Option<String>,
    pub paired_at: String,
    pub expires_at: Option<String>,
    pub last_seen_at: Option<String>,
    /// L'appareil qui fait la requête.
    pub current: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct DeviceList {
    pub devices: Vec<DeviceView>,
}

// ----------------------------------------------------------------- profils

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ProfileKind {
    Account,
    Guest,
}

/// Profil dans les réponses (`profile`). Un invité a `id: null`,
/// `icon: null`, `age: 0` et `is_restricted: true`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ProfileView {
    pub kind: ProfileKind,
    pub id: Option<Id>,
    pub name: String,
    pub icon: Option<String>,
    pub language: String,
    pub age: u8,
    pub is_restricted: bool,
}

/// `GET /api/profiles/{id}` : le profil et s'il demande un PIN.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ProfileDetail {
    #[serde(flatten)]
    pub profile: ProfileView,
    pub requires_pin: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ProfileListItem {
    pub id: Id,
    pub name: String,
    pub icon: Option<String>,
    pub language: String,
    pub age: u8,
    pub is_restricted: bool,
    pub requires_pin: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct GuestInfo {
    pub available: bool,
    pub is_restricted: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ProfilesList {
    pub guest: GuestInfo,
    pub can_create: bool,
    pub profiles: Vec<ProfileListItem>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CreateProfileRequest {
    pub name: String,
    #[serde(default)]
    pub icon: Option<String>,
    #[serde(default)]
    pub language: Option<String>,
    pub age: i64,
    pub is_restricted: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pin: Option<String>,
    /// PIN d'un adulte existant : obligatoire pour créer un compte non
    /// restreint dès qu'un adulte existe (un enfant ne peut pas se créer
    /// un compte adulte avec son propre PIN).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub adult_pin: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CreateProfileResponse {
    pub profile: ProfileView,
    pub active: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct GetProfileResponse {
    pub profile: ProfileDetail,
}

/// Mêmes champs que la création, tous facultatifs. `pin` (PIN actuel) est
/// obligatoire quand on touche à la restriction d'âge. `new_pin` change le
/// PIN d'un compte non restreint.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct UpdateProfileRequest {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub name: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub icon: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub language: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub age: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub is_restricted: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pin: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub new_pin: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ProfileResponse {
    pub profile: ProfileView,
}

/// `DELETE /api/profiles/{id}` : PIN du compte s'il en a un.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct DeleteProfileRequest {
    #[serde(default)]
    pub pin: Option<String>,
}

// ----------------------------------------------------------------- session

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SessionCurrent {
    /// `null` pour l'app TV (accès local).
    pub device: Option<SessionDevice>,
    pub profile: Option<ProfileView>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SelectKind {
    Guest,
    Account,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SelectProfileRequest {
    #[serde(rename = "type")]
    pub kind: SelectKind,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub profile_id: Option<Id>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pin: Option<String>,
}

// ------------------------------------------------------------------ médias

/// Carte du catalogue (`fixtures/media/list.json`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MediaItem {
    pub id: Id,
    pub parent_id: Option<Id>,
    pub kind: MediaKind,
    pub title: String,
    pub year: Option<i32>,
    pub poster_url: Option<String>,
    pub duration_s: Option<i64>,
    pub sort_number: Option<i64>,
    pub age_rating: Option<u8>,
    #[serde(default)]
    pub genres: Vec<String>,
    pub match_status: MatchStatus,
    pub status: MediaStatus,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MediaList {
    pub items: Vec<MediaItem>,
    pub total: u64,
    pub limit: u32,
    pub offset: u32,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ProgressView {
    pub position_s: i64,
    pub is_watched: bool,
    pub last_played_at: Option<String>,
    /// Position à laquelle reprendre (0 = depuis le début).
    pub resume_at_s: i64,
}

/// `GET /api/media/{id}` (`fixtures/media/get_response.json`) : les champs
/// de la carte, le résumé, les listes du profil, la fiche et la progression.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MediaDetailResponse {
    #[serde(flatten)]
    pub media: MediaItem,
    pub overview: Option<String>,
    pub in_favorites: bool,
    pub in_watchlist: bool,
    pub details: Value,
    /// Chemin du parent jusqu'au premier niveau (fil d'Ariane).
    pub ancestors: Vec<MediaItem>,
    pub children_count: u64,
    pub progress: Option<ProgressView>,
    pub is_watched: bool,
    /// Ce que le lecteur ouvre (fichier ou URL). Seulement pour l'app TV.
    pub playback_uri: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MediaPatchRequest {
    #[serde(default)]
    pub title: Option<String>,
    #[serde(default, with = "double_option")]
    pub year: Option<Option<i32>>,
    #[serde(default, with = "double_option")]
    pub age_rating: Option<Option<u8>>,
    #[serde(default, with = "double_option")]
    pub sort_number: Option<Option<i64>>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MatchCandidates {
    pub candidates: Vec<crate::ports::MetadataCandidate>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ApplyMatchRequest {
    pub provider: String,
    pub external_id: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CountItem<T> {
    pub value: T,
    pub count: u64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct GenreList {
    pub genres: Vec<CountItem<String>>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct YearList {
    pub years: Vec<CountItem<i32>>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ProgressRequest {
    pub position_s: i64,
    #[serde(default)]
    pub duration_s: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct WatchedRequest {
    pub watched: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ContinueItem {
    pub media: MediaItem,
    pub progress: ProgressView,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct HomeResponse {
    pub continue_watching: Vec<ContinueItem>,
    pub recently_added: Vec<MediaItem>,
    pub favorites: Vec<MediaItem>,
    pub sections: Vec<HomeSection>,
    pub widgets: Vec<WidgetView>,
}

/// Accès aux rubriques (films, séries, musique, podcasts, extensions).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct HomeSection {
    pub id: String,
    pub kind: Option<MediaKind>,
    pub count: u64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct WidgetView {
    pub extension_id: String,
    pub name: String,
    /// Carte renvoyée par l'extension (`render_widget`) : `title`,
    /// `primary`, `secondary`, `progress`, `actions`… `null` si elle n'a
    /// pas répondu à temps.
    #[serde(default)]
    pub content: Option<Value>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MediaItems {
    pub items: Vec<MediaItem>,
}

// -------------------------------------------------------- listes de lecture

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PlaylistView {
    pub id: Id,
    pub name: String,
    pub item_count: i64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PlaylistList {
    pub playlists: Vec<PlaylistView>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PlaylistEntry {
    pub position: i64,
    pub media: MediaItem,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PlaylistDetail {
    pub playlist: PlaylistView,
    pub items: Vec<PlaylistEntry>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PlaylistNameRequest {
    pub name: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MediaIdsRequest {
    pub media_ids: Vec<Id>,
}

// --------------------------------------------------------- file d'attente

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct QueueEntry {
    pub id: Id,
    pub position: i64,
    /// Ajouté exprès par quelqu'un et pas encore lu : à ne pas jeter sans
    /// demander.
    pub manual: bool,
    pub media: MediaItem,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct QueueView {
    pub items: Vec<QueueEntry>,
    pub current_item_id: Option<Id>,
    pub shuffle: bool,
    pub repeat: RepeatMode,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct EnqueueRequest {
    pub media_ids: Vec<Id>,
    #[serde(default)]
    pub mode: QueueMode,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MoveQueueItemRequest {
    pub position: i64,
}

// ------------------------------------------------------------------ lecteur

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TrackInfo {
    pub id: i64,
    #[serde(default)]
    pub lang: Option<String>,
    #[serde(default)]
    pub title: Option<String>,
    #[serde(default)]
    pub codec: Option<String>,
    #[serde(default)]
    pub audio_description: bool,
}

/// Ce qui est en cours de lecture.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct NowPlaying {
    /// Média de la médiathèque (`null` pour un lien envoyé vers la télé).
    pub media: Option<MediaItem>,
    pub title: String,
    pub uri: String,
    pub queue_item_id: Option<Id>,
}

/// État du lecteur (`GET /api/player`, événement `player.state`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PlayerState {
    pub status: PlayerStatus,
    pub now_playing: Option<NowPlaying>,
    pub position_s: f64,
    pub duration_s: Option<f64>,
    pub volume: u8,
    pub muted: bool,
    pub shuffle: bool,
    pub repeat: RepeatMode,
    pub audio_tracks: Vec<TrackInfo>,
    pub subtitle_tracks: Vec<TrackInfo>,
    pub audio_track: Option<i64>,
    pub subtitle_track: Option<i64>,
    pub updated_at: String,
}

/// Ce que l'app TV publie (`POST /api/player/state`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PlayerReport {
    pub status: PlayerStatus,
    #[serde(default)]
    pub position_s: f64,
    #[serde(default)]
    pub duration_s: Option<f64>,
    #[serde(default)]
    pub audio_tracks: Vec<TrackInfo>,
    #[serde(default)]
    pub subtitle_tracks: Vec<TrackInfo>,
    #[serde(default)]
    pub audio_track: Option<i64>,
    #[serde(default)]
    pub subtitle_track: Option<i64>,
}

/// `POST /api/player/play` : un média (et ses feuilles), un élément de la
/// file, ou une liste de lecture. Un seul des trois.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct PlayRequest {
    #[serde(default)]
    pub media_id: Option<Id>,
    #[serde(default)]
    pub queue_item_id: Option<Id>,
    #[serde(default)]
    pub playlist_id: Option<Id>,
    /// Reprendre là où on s'était arrêté (vrai par défaut).
    #[serde(default)]
    pub resume: Option<bool>,
    /// Mode de lecture choisi avec le bouton : `false` (« Lire ») dans
    /// l'ordre, `true` (« Lecture aléatoire ») mélangé, en commençant par un
    /// élément tiré au sort. Absent : le mode en cours est gardé.
    #[serde(default)]
    pub shuffle: Option<bool>,
    /// « Lire maintenant » en vidant la suite de la file : ce qui attendait
    /// après le morceau en cours est retiré ; l'historique (déjà lu) reste.
    /// Faux par défaut : seuls les médias ajoutés exprès (`manual`) restent
    /// derrière ; la suite de l'album ou de la saison d'avant est retirée.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub replace_queue: bool,
    /// Le média en cours, au lieu de rester dans l'historique, revient juste
    /// après celui qu'on lance (après toutes ses feuilles pour une série ou
    /// un album).
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub current_next: bool,
}

/// Commandes de la télécommande (`POST /api/player/command`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "action", rename_all = "snake_case")]
pub enum PlayerCommand {
    Play,
    Pause,
    Toggle,
    Stop,
    Next,
    Previous,
    Seek {
        position_s: f64,
    },
    SeekRelative {
        delta_s: f64,
    },
    Volume {
        level: i64,
    },
    VolumeUp,
    VolumeDown,
    Mute,
    Unmute,
    AudioTrack {
        id: i64,
    },
    /// `id: null` désactive les sous-titres.
    SubtitleTrack {
        id: Option<i64>,
    },
    SubtitleDelay {
        delay_ms: i64,
    },
    Shuffle {
        enabled: bool,
    },
    Repeat {
        mode: RepeatMode,
    },
}

/// Instruction envoyée à l'app TV (événement `player.command`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "action", rename_all = "snake_case")]
pub enum TvCommand {
    /// Ouvre un média et le lit à partir de `start_s`.
    Load {
        now_playing: NowPlaying,
        start_s: f64,
    },
    Play,
    Pause,
    Toggle,
    Stop,
    Seek {
        position_s: f64,
    },
    SeekRelative {
        delta_s: f64,
    },
    Volume {
        level: u8,
        muted: bool,
    },
    AudioTrack {
        id: i64,
    },
    SubtitleTrack {
        id: Option<i64>,
    },
    SubtitleDelay {
        delay_ms: i64,
    },
}

/// Touches de la télécommande (pavé directionnel...).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RemoteKey {
    Up,
    Down,
    Left,
    Right,
    Ok,
    Back,
    Home,
    Menu,
    Info,
    PlayPause,
}

/// `POST /api/remote/text` : texte tapé sur le téléphone pour le champ qui a
/// le focus sur la TV. `done` : validé (comme Entrée).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct RemoteTextRequest {
    pub value: String,
    #[serde(default)]
    pub done: bool,
}

/// Raccourcis du menu de la télécommande.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RemoteShortcut {
    /// Ouvre la page du profil sur la TV.
    Profile,
    /// Ramène la TV à « Qui regarde ? » (le profil actif est oublié) : on
    /// choisit le nouveau compte sur la TV.
    SwitchProfile,
    /// Change la langue de la TV (`language` : `fr` ou `en`).
    Language,
    /// Musique : réduit le lecteur de la TV en barre flottante, ou
    /// l'agrandit s'il l'est déjà (sans effet sur une vidéo).
    PlayerToggle,
}

/// `POST /api/remote/shortcut`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct RemoteShortcutRequest {
    pub shortcut: RemoteShortcut,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub language: Option<String>,
}

/// `POST /api/tv/text-input` (app TV) : champ texte qui a le focus sur la TV,
/// pour que le téléphone ouvre son clavier. `{"active": false}` quand plus
/// aucun champ n'a le focus.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TextInputState {
    pub active: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub id: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub label: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub value: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub obscure: Option<bool>,
    /// `text` ou `number`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub keyboard: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub max_length: Option<u32>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct InputRequest {
    pub key: RemoteKey,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CastKind {
    Video,
    Audio,
}

/// « Envoyer vers la télé » : un lien vidéo ou audio.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CastRequest {
    pub url: String,
    #[serde(default)]
    pub title: Option<String>,
    pub kind: CastKind,
}

// ------------------------------------------------------------- préférences

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PreferencesResponse {
    pub preferences: crate::profile::Preferences,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ThemeList {
    pub themes: Vec<ThemeView>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ThemeView {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub description: String,
}

// ----------------------------------------------------------------- sources

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SourceView {
    pub id: Id,
    pub name: String,
    pub protocol: Protocol,
    pub uri: String,
    pub has_credentials: bool,
    pub status: SourceStatus,
    pub last_scan_at: Option<String>,
    pub media_count: u64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SourceList {
    pub sources: Vec<SourceView>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CreateSourceRequest {
    /// Facultatif : par défaut le nom du dossier.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub name: Option<String>,
    /// Facultatif : déduit de l'URI.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub protocol: Option<Protocol>,
    pub uri: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub credentials: Option<Credentials>,
}

/// `POST /api/sources/scan` : sans corps (ou `uris` vide), tous les dossiers.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct ScanSourcesRequest {
    #[serde(default)]
    pub uris: Vec<String>,
    /// Scan depuis zéro : la médiathèque est vidée, puis tous les dossiers
    /// sont rescannés (sans `uris`).
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub reset: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ScanningSource {
    pub id: Id,
    pub name: String,
    pub uri: String,
}

/// Réponse `202` de `POST /api/sources/scan`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ScanSourcesResponse {
    pub scanning: Vec<ScanningSource>,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct UpdateSourceRequest {
    #[serde(default)]
    pub name: Option<String>,
    /// `null` efface les identifiants ; absent = inchangés.
    #[serde(default, with = "double_option")]
    pub credentials: Option<Option<Credentials>>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct DiscoveredSourceView {
    pub name: String,
    pub protocol: Protocol,
    pub uri: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct DiscoveredSources {
    pub sources: Vec<DiscoveredSourceView>,
}

/// `GET /api/library/scan`, événements `library.scan_progress` (pendant) et
/// `library.updated` (à la fin).
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct ScanStatus {
    pub running: bool,
    /// Source scannée, quand il n'y en a qu'une.
    pub source_id: Option<Id>,
    pub started_at: Option<String>,
    pub finished_at: Option<String>,
    /// Pendant le scan : `listing` (parcours des dossiers), `processing`
    /// (reconnaissance), `enriching` (métadonnées en ligne).
    pub phase: Option<ScanPhaseView>,
    /// Nom de la source en cours.
    pub current_source: Option<String>,
    /// Fichiers de médias trouvés pendant le parcours.
    pub found: u64,
    /// Fichiers à traiter et déjà traités (barre de progression).
    pub total: u64,
    pub processed: u64,
    pub added: u64,
    pub updated: u64,
    pub moved: u64,
    pub missing: u64,
    pub unchanged: u64,
    /// Fichiers ignorés (sous-titres, bonus, extraits...).
    pub skipped: u64,
    /// Médias disparus depuis plus de 30 jours, supprimés.
    pub purged: u64,
    pub enriched: u64,
    /// Arrêté par `DELETE /api/library/scan`.
    pub cancelled: bool,
    /// Les 100 premières erreurs ; `error_count` les compte toutes.
    pub errors: Vec<String>,
    pub error_count: u64,
    pub duration_ms: Option<u64>,
}

/// Nombre maximal d'erreurs détaillées dans [`ScanStatus::errors`].
pub const SCAN_MAX_ERRORS: usize = 100;

impl ScanStatus {
    /// Ajoute une erreur (comptée toujours, détaillée jusqu'à la limite).
    pub fn push_error(&mut self, e: impl Into<String>) {
        self.error_count += 1;
        if self.errors.len() < SCAN_MAX_ERRORS {
            self.errors.push(e.into());
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ScanPhaseView {
    Listing,
    Processing,
    Enriching,
}

// -------------------------------------------------------------- extensions

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PermissionView {
    pub id: Permission,
    pub description: String,
    pub granted: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ExtensionView {
    pub id: String,
    pub name: String,
    pub version: String,
    #[serde(rename = "type")]
    pub kind: ExtensionType,
    pub enabled: bool,
    pub status: ExtensionStatus,
    pub last_error: Option<String>,
    pub permissions: Vec<PermissionView>,
    /// Valeurs des réglages. Un réglage `secret` est remplacé par `""`
    /// (ou `"••••"` s'il est rempli) : jamais renvoyé en clair.
    pub settings: serde_json::Map<String, Value>,
    #[serde(default)]
    pub author: String,
    #[serde(default)]
    pub description: String,
    /// Domaines joignables (permission `network`).
    #[serde(default)]
    pub domains: Vec<String>,
    /// Formulaire des réglages (libellé, type, options).
    #[serde(default)]
    pub settings_schema: Vec<crate::extension::SettingSpec>,
    /// Version plus récente disponible dans le catalogue local.
    #[serde(default)]
    pub update_available: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ExtensionList {
    pub extensions: Vec<ExtensionView>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CatalogEntry {
    pub id: String,
    pub name: String,
    pub version: String,
    pub author: String,
    pub description: String,
    #[serde(rename = "type")]
    pub kind: ExtensionType,
    pub permissions: Vec<PermissionView>,
    pub path: String,
    pub installed_version: Option<String>,
    #[serde(default)]
    pub domains: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ExtensionCatalog {
    pub extensions: Vec<CatalogEntry>,
}

/// Installer ou mettre à jour depuis un dossier ou un `.zip` (chemin sur la
/// machine du media center), en acceptant des permissions.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct InstallExtensionRequest {
    pub path: String,
    #[serde(default)]
    pub accept_permissions: Vec<Permission>,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct UpdateExtensionRequest {
    #[serde(default)]
    pub enabled: Option<bool>,
    #[serde(default)]
    pub settings: Option<serde_json::Map<String, Value>>,
}

// --------------------------------------------------------------- événements

/// Événements temps réel (`GET /api/ws`) : `{"type": "...", "data": {...}}`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "type", content = "data")]
pub enum Event {
    #[serde(rename = "tv.status")]
    TvStatus(Box<TvStatus>),
    #[serde(rename = "pairing.completed")]
    PairingCompleted(DeviceSummary),
    /// Jeton d'un appareil révoqué (désappairage) : son WebSocket reçoit
    /// `unauthorized` et se ferme tout de suite.
    #[serde(rename = "device.revoked")]
    DeviceRevoked { device_id: Id },
    #[serde(rename = "profile.changed")]
    ProfileChanged { profile: Option<ProfileView> },
    #[serde(rename = "preferences.changed")]
    PreferencesChanged { profile_id: Id },
    #[serde(rename = "player.state")]
    PlayerState(Box<PlayerState>),
    #[serde(rename = "player.command")]
    PlayerCommand(TvCommand),
    #[serde(rename = "queue.changed")]
    QueueChanged {
        current_item_id: Option<Id>,
        length: usize,
    },
    #[serde(rename = "input")]
    Input { key: RemoteKey },
    /// Texte tapé sur le téléphone (pour l'app TV).
    #[serde(rename = "remote.text")]
    RemoteText { text: String, done: bool },
    /// Raccourci du menu de la télécommande (pour l'app TV).
    #[serde(rename = "remote.shortcut")]
    RemoteShortcut {
        shortcut: RemoteShortcut,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        language: Option<String>,
    },
    /// Champ texte de la TV (pour la télécommande, qui ouvre son clavier).
    #[serde(rename = "text_input")]
    TextInput(TextInputState),
    #[serde(rename = "library.updated")]
    LibraryUpdated(ScanStatus),
    /// Pendant un scan, au plus une fois par seconde.
    #[serde(rename = "library.scan_progress")]
    LibraryScanProgress(ScanStatus),
    #[serde(rename = "source.status")]
    SourceStatus { source_id: Id, status: SourceStatus },
    #[serde(rename = "extension.status")]
    ExtensionStatus {
        extension_id: String,
        status: ExtensionStatus,
        message: Option<String>,
    },
    /// Le widget d'une extension a changé : la TV le redemande.
    #[serde(rename = "extension.widget")]
    ExtensionWidget { extension_id: String },
    /// Message pour l'utilisateur (extension, ou le media center à propos
    /// d'une extension arrêtée).
    #[serde(rename = "notification")]
    Notification(NotificationView),
}

/// Notification affichée par la TV.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct NotificationView {
    /// Extension à l'origine du message (ses boutons lui sont renvoyés).
    pub extension_id: Option<String>,
    pub title: String,
    /// `info`, `warning` ou `error`.
    pub level: String,
    pub text: String,
    #[serde(default)]
    pub actions: Vec<NotificationAction>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct NotificationAction {
    pub id: String,
    pub label: String,
}

/// `POST /api/extensions/{id}/action` : bouton d'un widget ou d'une notification.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ExtensionActionRequest {
    pub action: String,
}

/// Extension « source » active (rubrique Extensions de la TV).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SourceExtensionView {
    pub id: String,
    pub name: String,
    pub description: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SourceExtensionList {
    pub sources: Vec<SourceExtensionView>,
}

/// `POST /api/extensions/{id}/play`
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ExtensionPlayRequest {
    pub item_id: String,
}

/// Ce qu'un client peut envoyer sur le WebSocket.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum ClientMessage {
    Ping,
    Input { key: RemoteKey },
    Command { command: PlayerCommand },
}

/// Distingue « champ absent » (`None`) de « champ à null » (`Some(None)`).
mod double_option {
    use serde::{Deserialize, Deserializer, Serialize, Serializer};

    pub fn serialize<T: Serialize, S: Serializer>(
        v: &Option<Option<T>>,
        s: S,
    ) -> Result<S::Ok, S::Error> {
        match v {
            None | Some(None) => s.serialize_none(),
            Some(Some(x)) => x.serialize(s),
        }
    }

    pub fn deserialize<'de, T: Deserialize<'de>, D: Deserializer<'de>>(
        d: D,
    ) -> Result<Option<Option<T>>, D::Error> {
        Option::<T>::deserialize(d).map(Some)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn commande_avec_action() {
        let c: PlayerCommand =
            serde_json::from_str(r#"{"action":"seek","position_s":12.5}"#).unwrap();
        assert_eq!(c, PlayerCommand::Seek { position_s: 12.5 });
        let c: PlayerCommand =
            serde_json::from_str(r#"{"action":"subtitle_track","id":null}"#).unwrap();
        assert_eq!(c, PlayerCommand::SubtitleTrack { id: None });
        assert!(serde_json::from_str::<PlayerCommand>(r#"{"action":"explode"}"#).is_err());
    }

    #[test]
    fn evenement_type_et_data() {
        let e = Event::Input { key: RemoteKey::Up };
        assert_eq!(
            serde_json::to_value(&e).unwrap(),
            serde_json::json!({"type": "input", "data": {"key": "up"}})
        );
    }

    #[test]
    fn double_option_distingue_absent_et_null() {
        let r: UpdateSourceRequest = serde_json::from_str("{}").unwrap();
        assert_eq!(r.credentials, None);
        let r: UpdateSourceRequest = serde_json::from_str(r#"{"credentials":null}"#).unwrap();
        assert_eq!(r.credentials, Some(None));
    }
}
