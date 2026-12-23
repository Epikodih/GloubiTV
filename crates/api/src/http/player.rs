//! Lecteur : la télécommande commande, le cœur décide, l'app TV exécute.
//!
//! - La télécommande envoie ses commandes (`/api/player/*`) ; le cœur met à
//!   jour la file, le volume, les modes, puis envoie une instruction à la TV
//!   (événement `player.command`).
//! - L'app TV lit avec son moteur (libmpv) et publie son état
//!   (`POST /api/player/state`) ; le cœur enregistre la progression du profil
//!   (au plus toutes les 10 s, et toujours à la pause / l'arrêt / la fin),
//!   diffuse l'état à tous (`player.state`) et enchaîne le média suivant.

use std::time::{Duration, Instant};

use axum::body::Body;
use axum::extract::State;
use axum::http::StatusCode;
use axum::Json;
use futures_util::StreamExt;
use rand::Rng;
use serde::Deserialize;
use tokio::io::AsyncWriteExt;

use epikodi_domain::app_state::check_volume;
use epikodi_domain::media::{Media, MediaKind};
use epikodi_domain::playback::{apply_position, resume_position, PlayerStatus, WatchProgress};
use epikodi_domain::ports::{
    AppStateRepo, MediaRepo, PlaylistRepo, ProfileRepo, ProgressRepo, QueueRepo,
};
use epikodi_domain::protocol::{
    CastRequest, Event, InputRequest, NowPlaying, PlayRequest, PlayerCommand, PlayerReport,
    PlayerState, RemoteShortcut, RemoteShortcutRequest, RemoteTextRequest, TextInputState,
    TvCommand,
};
use epikodi_domain::queue::{
    next_in_queue, previous_in_queue, shuffled, stable_shuffle, QueueMode, RepeatMode,
};
use epikodi_domain::source::media_extension;
use epikodi_domain::Id;

use crate::auth::{Auth, Ctx, LocalOnly};
use crate::error::{ApiError, ApiResult};
use crate::extract::{JsonBody, QueryParams};
use crate::http::media::next_of;
use crate::http::queue::{emit_changed, expand, view as queue_view};
use crate::state::{lock, AppState, Selection};
use crate::views;

/// Intervalle minimal entre deux sauvegardes de la progression.
pub const SAVE_EVERY: Duration = Duration::from_secs(10);
/// Taille maximale d'un fichier envoyé depuis le téléphone.
pub const MAX_CAST_UPLOAD: u64 = 500 * 1024 * 1024;
/// Les fichiers envoyés sont supprimés après ce délai.
pub const CAST_MAX_AGE: Duration = Duration::from_secs(24 * 3600);

/// Supprime les fichiers envoyés depuis le téléphone plus vieux que
/// `max_age` (le dossier ne grossit pas indéfiniment). Renvoie le nombre
/// de fichiers supprimés.
pub fn prune_cast_dir(dir: &std::path::Path, max_age: Duration) -> usize {
    let Ok(read) = std::fs::read_dir(dir) else {
        return 0;
    };
    let mut removed = 0;
    for e in read.flatten() {
        let old = e
            .metadata()
            .and_then(|m| m.modified())
            .ok()
            .and_then(|t| t.elapsed().ok())
            .is_some_and(|age| age >= max_age);
        if old && e.path().is_file() && std::fs::remove_file(e.path()).is_ok() {
            removed += 1;
        }
    }
    removed
}

pub struct PlayerRuntime {
    pub state: PlayerState,
    pub last_save: Option<Instant>,
    pub shuffle_seed: u64,
    /// Ordre aléatoire figé de la file (voir `stable_shuffle`) ; vidé à
    /// chaque nouveau mélange.
    pub shuffle_order: Vec<Id>,
}

impl Default for PlayerRuntime {
    fn default() -> Self {
        Self {
            state: PlayerState {
                status: PlayerStatus::Stopped,
                now_playing: None,
                position_s: 0.0,
                duration_s: None,
                volume: 80,
                muted: false,
                shuffle: false,
                repeat: RepeatMode::Off,
                audio_tracks: Vec::new(),
                subtitle_tracks: Vec::new(),
                audio_track: None,
                subtitle_track: None,
                updated_at: String::new(),
            },
            last_save: None,
            shuffle_seed: 1,
            shuffle_order: Vec::new(),
        }
    }
}

fn snapshot(state: &AppState) -> PlayerState {
    let mut p = lock(&state.player);
    p.state.updated_at = state.now_iso();
    p.state.clone()
}

fn publish(state: &AppState) -> PlayerState {
    let s = snapshot(state);
    state.emit(Event::PlayerState(Box::new(s.clone())));
    s
}

fn send_tv(state: &AppState, cmd: TvCommand) {
    state.emit(Event::PlayerCommand(cmd));
}

fn nothing_to_play() -> ApiError {
    ApiError::conflict("nothing_to_play", "Rien à lire.")
}

/// Ce que le lecteur de la TV doit ouvrir.
fn playback_uri(m: &Media) -> String {
    let uri = m.uri.clone().unwrap_or_default();
    epikodi_sources::playback_path(&uri)
        .map(|p| p.to_string_lossy().into_owned())
        .unwrap_or(uri)
}

/// Ordre de lecture (mélangé si `shuffle`).
pub(crate) fn play_order(state: &AppState, ids: &[Id], current: Option<Id>) -> Vec<Id> {
    let mut p = lock(&state.player);
    if !p.state.shuffle {
        return ids.to_vec();
    }
    // Tiré une fois puis gardé : sinon chaque « suivant » remélangeait
    // autour de l'élément en cours et la lecture tournait sur deux médias.
    let order = stable_shuffle(&p.shuffle_order, ids, current, p.shuffle_seed);
    p.shuffle_order = order.clone();
    order
}

/// Charge un élément de la file sur la TV.
async fn load_item(
    state: &AppState,
    user: Option<Id>,
    item_id: Id,
    resume: bool,
) -> ApiResult<PlayerState> {
    let (media, start) = state
        .db(move |s| {
            let item = s
                .queue()?
                .into_iter()
                .find(|i| i.id == item_id)
                .ok_or_else(|| {
                    ApiError::not_found("queue_item_not_found", "Élément de la file introuvable.")
                })?;
            let m = s
                .get_media(item.media_id)?
                .filter(|m| m.kind.is_leaf())
                .ok_or_else(nothing_to_play)?;
            // La musique repart toujours du début (pas de reprise).
            let start = match (user, resume && m.kind != MediaKind::Track) {
                (Some(u), true) => resume_position(s.get_progress(u, m.id)?.as_ref(), m.duration_s),
                _ => 0,
            };
            s.set_current_queue_item(Some(item_id))?;
            // Lu : plus rien à protéger.
            s.set_queue_manual(&[item_id], false)?;
            Ok((m, start))
        })
        .await?;
    let now_playing = NowPlaying {
        media: Some(views::media_item(&media)),
        title: media.title.clone(),
        uri: playback_uri(&media),
        queue_item_id: Some(item_id),
    };
    {
        let mut p = lock(&state.player);
        p.state.status = PlayerStatus::Loading;
        p.state.now_playing = Some(now_playing.clone());
        p.state.position_s = start as f64;
        p.state.duration_s = media.duration_s.map(|d| d as f64);
        p.state.audio_tracks.clear();
        p.state.subtitle_tracks.clear();
        p.state.audio_track = None;
        p.state.subtitle_track = None;
        p.last_save = None;
    }
    send_tv(
        state,
        TvCommand::Load {
            now_playing,
            start_s: start as f64,
        },
    );
    state.emit(Event::QueueChanged {
        current_item_id: Some(item_id),
        length: state.db(|s| Ok(s.queue()?.len())).await?,
    });
    Ok(publish(state))
}

fn stop_playback(state: &AppState) -> PlayerState {
    {
        let mut p = lock(&state.player);
        p.state.status = PlayerStatus::Stopped;
        p.state.now_playing = None;
        p.state.position_s = 0.0;
    }
    send_tv(state, TvCommand::Stop);
    publish(state)
}

/// Passe à l'élément suivant / précédent. `auto` : fin de lecture (respecte
/// « répéter un » et enchaîne l'épisode suivant d'une série).
async fn advance(state: &AppState, forward: bool, auto: bool) -> ApiResult<PlayerState> {
    let (ids, current) = state
        .db(|s| {
            Ok((
                s.queue()?.iter().map(|i| i.id).collect::<Vec<_>>(),
                s.app_state()?.current_queue_item_id,
            ))
        })
        .await?;
    let repeat = lock(&state.player).state.repeat;
    let order = play_order(state, &ids, current);
    let effective = if !auto && repeat == RepeatMode::One {
        RepeatMode::Off
    } else {
        repeat
    };
    let target = if forward {
        next_in_queue(&order, current, effective)
    } else {
        previous_in_queue(&order, current, effective)
    };
    let user = match state.selection() {
        Selection::Account(id) => Some(id),
        _ => None,
    };
    if let Some(item) = target {
        return load_item(state, user, item, !auto).await;
    }
    // Suivant demandé à la main en fin de file : la lecture continue, on
    // prévient simplement qu'il n'y a rien après.
    if !auto {
        return Err(ApiError::conflict(
            if forward {
                "end_of_queue"
            } else {
                "start_of_queue"
            },
            if forward {
                "Rien après dans la file."
            } else {
                "Rien avant dans la file."
            },
        ));
    }
    if auto {
        // Fin de la file : épisode suivant, si le profil le veut.
        if let Some(next) = next_episode_for_current(state).await? {
            let item = state
                .db(move |s| {
                    Ok(s.enqueue(&[next], QueueMode::Append, None)?
                        .first()
                        .map(|i| i.id))
                })
                .await?;
            if let Some(item) = item {
                return load_item(state, user, item, true).await;
            }
        }
    }
    Ok(stop_playback(state))
}

async fn next_episode_for_current(state: &AppState) -> ApiResult<Option<Id>> {
    let current = lock(&state.player)
        .state
        .now_playing
        .as_ref()
        .and_then(|n| n.media.as_ref().map(|m| m.id));
    let Some(media_id) = current else {
        return Ok(None);
    };
    let profile = state.active_profile().await?;
    let Some(profile) = profile else {
        return Ok(None);
    };
    let autoplay = profile
        .account()
        .is_none_or(|p| p.preferences.autoplay_next);
    if !autoplay {
        return Ok(None);
    }
    let vis = profile.visibility();
    state
        .db(move |s| {
            let Some(m) = s.get_media(media_id)? else {
                return Ok(None);
            };
            Ok(next_of(s, &m, vis)?.map(|n| n.id))
        })
        .await
}

/// `GET /api/player`
pub async fn get(_: Auth, State(state): State<AppState>) -> Json<PlayerState> {
    Json(snapshot(&state))
}

/// `POST /api/player/play` : lance un média (toutes ses feuilles), un
/// élément de la file ou une liste de lecture sur la TV.
pub async fn play(
    ctx: Ctx,
    State(state): State<AppState>,
    JsonBody(req): JsonBody<PlayRequest>,
) -> ApiResult<Json<PlayerState>> {
    let vis = ctx.visibility()?;
    let user = ctx.profile()?.user_id();
    let given = [req.media_id, req.queue_item_id, req.playlist_id]
        .iter()
        .filter(|x| x.is_some())
        .count();
    if given != 1 {
        return Err(ApiError::validation(
            "media_id",
            "un seul parmi media_id, queue_item_id, playlist_id",
        ));
    }
    let shuffle = req.shuffle;
    // Aléatoire : on part d'un élément tiré au sort, depuis son début.
    let resume = req.resume.unwrap_or(true) && shuffle != Some(true);
    if req.playlist_id.is_some() && user.is_none() {
        return Err(ApiError::guest_forbidden());
    }
    let st = state.clone();
    let item_id = state
        .db(move |s| -> ApiResult<Id> {
            if let Some(qid) = req.queue_item_id {
                return s
                    .queue()?
                    .iter()
                    .find(|i| i.id == qid)
                    .map(|i| i.id)
                    .ok_or_else(|| {
                        ApiError::not_found(
                            "queue_item_not_found",
                            "Élément de la file introuvable.",
                        )
                    });
            }
            // Épisode ou morceau d'album choisi seul : toute sa saison, tout
            // son album entre dans la file, la lecture part de lui
            // (Précédent / Suivant passent aux voisins). Un morceau sans
            // album entre seul.
            let mut chosen: Option<Id> = None;
            let media_ids: Vec<Id> = match (req.media_id, req.playlist_id, user) {
                (Some(id), _, _) => match s.get_media(id)? {
                    Some(m) => {
                        let group = match (m.kind, m.parent_id) {
                            (MediaKind::Episode, parent) => parent,
                            (MediaKind::Track, Some(parent)) => s
                                .get_media(parent)?
                                .filter(|p| p.kind == MediaKind::Album)
                                .map(|p| p.id),
                            _ => None,
                        };
                        chosen = group.map(|_| id);
                        vec![group.unwrap_or(id)]
                    }
                    None => vec![id],
                },
                (None, Some(pid), Some(u)) => {
                    s.get_playlist(u, pid)?.ok_or_else(|| {
                        ApiError::not_found("playlist_not_found", "Liste de lecture introuvable.")
                    })?;
                    s.playlist_items(pid)?.iter().map(|i| i.media_id).collect()
                }
                _ => Vec::new(),
            };
            let mut leaves = expand(s, &media_ids, vis)?;
            if let Some(id) = chosen {
                // Média hors de la liste de son parent (indisponible…) :
                // lu seul, comme avant.
                if !leaves.contains(&id) {
                    leaves = expand(s, &[id], vis)?;
                }
            }
            if leaves.is_empty() {
                return Err(nothing_to_play());
            }
            // Une série reprend au premier épisode non vu.
            let start = match (user, req.media_id) {
                _ if shuffle == Some(true) && chosen.is_none() => {
                    rand::thread_rng().gen_range(0..leaves.len())
                }
                _ if chosen.is_some() => {
                    leaves.iter().position(|l| Some(*l) == chosen).unwrap_or(0)
                }
                (Some(u), Some(_)) if leaves.len() > 1 => {
                    let rows = s.progress_for(u, &leaves)?;
                    leaves
                        .iter()
                        .position(|id| !rows.iter().any(|r| r.media_id == *id && r.is_watched))
                        .unwrap_or(0)
                }
                _ => 0,
            };
            // Le média passe devant, juste après celui en cours (gardé pour
            // Précédent). Derrière, seuls restent les médias ajoutés exprès :
            // la suite de l'album ou de la saison d'avant, entrée toute
            // seule, part (tout part avec `replace_queue`). L'historique ne
            // bouge pas. Les mêmes médias déjà dans la file sont retirés
            // (pas de doublon), y compris celui en cours s'il est relancé.
            let current = lock(&st.player)
                .state
                .now_playing
                .as_ref()
                .and_then(|n| n.queue_item_id);
            // Lecture arrêtée : là où la file en était.
            let last = current.or(s.app_state()?.current_queue_item_id);
            let queue = s.queue()?;
            let ids: Vec<Id> = queue.iter().map(|i| i.id).collect();
            let mut history = play_order(&st, &ids, last);
            let played = last
                .and_then(|l| history.iter().position(|i| *i == l))
                .map_or(0, |p| p + 1);
            let waiting = history.split_off(played);
            for old in queue.iter().filter(|i| waiting.contains(&i.id)) {
                if req.replace_queue || !old.manual {
                    s.remove_queue_item(old.id)?;
                }
            }
            let queue = s.queue()?;
            let mut anchor = last.filter(|l| queue.iter().any(|i| i.id == *l));
            if let Some(pos) = queue.iter().position(|i| Some(i.id) == anchor) {
                if leaves.contains(&queue[pos].media_id) {
                    anchor = queue[..pos]
                        .iter()
                        .rev()
                        .find(|i| !leaves.contains(&i.media_id))
                        .map(|i| i.id);
                }
            }
            for old in queue.iter().filter(|i| leaves.contains(&i.media_id)) {
                s.remove_queue_item(old.id)?;
            }
            let items = s.enqueue(&leaves, QueueMode::Next, anchor)?;
            // Le média interrompu revient juste après (sauf s'il est
            // lui-même relancé : il n'est alors plus dans la file).
            if req.current_next {
                let after = if chosen.is_some() {
                    items.get(start)
                } else {
                    items.last()
                };
                let queue = s.queue()?;
                let rank = |id: Id| queue.iter().position(|i| i.id == id);
                if let (Some(cur), Some(to)) = (
                    current.filter(|c| rank(*c).is_some()),
                    after.and_then(|a| rank(a.id)),
                ) {
                    // Retiré d'abord, puis inséré : tout recule d'un rang.
                    s.move_queue_item(cur, to as i64)?;
                    s.set_queue_manual(&[cur], true)?;
                    history.retain(|i| *i != cur);
                }
            }
            if let Some(on) = shuffle {
                s.set_shuffle(on)?;
            }
            {
                // Nouvelle file, nouveau mélange : l'historique, le média
                // lancé, le reste de son album tiré au sort, puis ce qui
                // avait été ajouté exprès.
                let ids: Vec<Id> = s.queue()?.iter().map(|i| i.id).collect();
                let group: Vec<Id> = items.iter().map(|i| i.id).collect();
                history.retain(|i| ids.contains(i));
                let mut p = lock(&st.player);
                if let Some(on) = shuffle {
                    p.state.shuffle = on;
                }
                p.shuffle_seed = rand::thread_rng().gen();
                p.shuffle_order.clear();
                if p.state.shuffle {
                    let mut order = history;
                    order.extend(shuffled(&group, Some(items[start].id), p.shuffle_seed));
                    let rest: Vec<Id> = ids.into_iter().filter(|i| !order.contains(i)).collect();
                    order.extend(rest);
                    p.shuffle_order = order;
                }
            }
            Ok(items[start].id)
        })
        .await?;
    let res = load_item(&state, user, item_id, resume).await?;
    if let Ok(q) = queue_view(&state, vis).await {
        emit_changed(&state, &q);
    }
    Ok(Json(res))
}

/// Applique une commande de la télécommande (HTTP ou WebSocket).
pub async fn apply_command(state: &AppState, cmd: PlayerCommand) -> ApiResult<PlayerState> {
    use PlayerCommand as C;
    let set_volume = |level: i64| -> ApiResult<TvCommand> {
        let v = check_volume(level)?;
        let mut p = lock(&state.player);
        p.state.volume = v;
        p.state.muted = false;
        Ok(TvCommand::Volume {
            level: v,
            muted: false,
        })
    };
    match cmd {
        C::Play | C::Pause | C::Toggle => {
            let tv = {
                let mut p = lock(&state.player);
                let playing = match cmd {
                    C::Play => true,
                    C::Pause => false,
                    _ => p.state.status != PlayerStatus::Playing,
                };
                if p.state.now_playing.is_some() {
                    p.state.status = if playing {
                        PlayerStatus::Playing
                    } else {
                        PlayerStatus::Paused
                    };
                }
                if playing {
                    TvCommand::Play
                } else {
                    TvCommand::Pause
                }
            };
            send_tv(state, tv);
        }
        C::Stop => return Ok(stop_playback(state)),
        C::Next => return advance(state, true, false).await,
        C::Previous => return advance(state, false, false).await,
        C::Seek { position_s } => {
            if !position_s.is_finite() || position_s < 0.0 {
                return Err(ApiError::validation("position_s", "positive"));
            }
            lock(&state.player).state.position_s = position_s;
            send_tv(state, TvCommand::Seek { position_s });
        }
        C::SeekRelative { delta_s } => {
            if !delta_s.is_finite() {
                return Err(ApiError::validation("delta_s", "nombre attendu"));
            }
            {
                let mut p = lock(&state.player);
                p.state.position_s = (p.state.position_s + delta_s).max(0.0);
            }
            send_tv(state, TvCommand::SeekRelative { delta_s });
        }
        C::Volume { level } => {
            let tv = set_volume(level)?;
            send_tv(state, tv);
        }
        C::VolumeUp | C::VolumeDown => {
            let cur = lock(&state.player).state.volume as i64;
            let step = if matches!(cmd, C::VolumeUp) { 5 } else { -5 };
            let tv = set_volume((cur + step).clamp(0, 100))?;
            send_tv(state, tv);
        }
        C::Mute | C::Unmute => {
            let tv = {
                let mut p = lock(&state.player);
                p.state.muted = matches!(cmd, C::Mute);
                TvCommand::Volume {
                    level: p.state.volume,
                    muted: p.state.muted,
                }
            };
            send_tv(state, tv);
        }
        C::AudioTrack { id } => {
            lock(&state.player).state.audio_track = Some(id);
            send_tv(state, TvCommand::AudioTrack { id });
        }
        C::SubtitleTrack { id } => {
            lock(&state.player).state.subtitle_track = id;
            send_tv(state, TvCommand::SubtitleTrack { id });
        }
        C::SubtitleDelay { delay_ms } => {
            if delay_ms.abs() > 60_000 {
                return Err(ApiError::validation("delay_ms", "entre -60000 et 60000"));
            }
            send_tv(state, TvCommand::SubtitleDelay { delay_ms });
        }
        // Enregistré d'abord : si la base échoue, l'état ne change pas.
        C::Shuffle { enabled } => {
            state.db(move |s| Ok(s.set_shuffle(enabled)?)).await?;
            let mut p = lock(&state.player);
            p.state.shuffle = enabled;
            p.shuffle_seed = rand::thread_rng().gen();
            p.shuffle_order.clear();
        }
        C::Repeat { mode } => {
            state.db(move |s| Ok(s.set_repeat(mode)?)).await?;
            lock(&state.player).state.repeat = mode;
        }
    }
    // Volume : gardé pour le prochain démarrage.
    if let C::Volume { .. } | C::VolumeUp | C::VolumeDown = cmd {
        let v = lock(&state.player).state.volume;
        state.db(move |s| Ok(s.set_volume(v)?)).await?;
    }
    Ok(publish(state))
}

/// `POST /api/player/command` : `{"action": "pause"}`, `{"action": "seek", "position_s": 42}`...
pub async fn command(
    _: Auth,
    State(state): State<AppState>,
    JsonBody(cmd): JsonBody<PlayerCommand>,
) -> ApiResult<Json<PlayerState>> {
    Ok(Json(apply_command(&state, cmd).await?))
}

/// Enregistre la progression du compte actif sur le média en cours.
async fn save_progress(
    state: &AppState,
    media_id: Id,
    position: f64,
    duration: Option<f64>,
    finished: bool,
) -> ApiResult<()> {
    let Selection::Account(user) = state.selection() else {
        return Ok(()); // l'invité n'a pas d'historique
    };
    let at = state.now_iso();
    state
        .db(move |s| {
            if s.get_profile(user)?.is_none() {
                return Ok(());
            }
            let Some(m) = s.get_media(media_id)? else {
                return Ok(());
            };
            let duration = duration.map(|d| d as i64).or(m.duration_s);
            let position = if finished {
                duration.unwrap_or(position as i64)
            } else {
                position as i64
            };
            let before = s.get_progress(user, media_id)?;
            let (position_s, is_watched) = apply_position(
                position,
                duration,
                before.as_ref().is_some_and(|p| p.is_watched),
            );
            Ok(s.save_progress(
                user,
                &WatchProgress {
                    media_id,
                    position_s,
                    is_watched,
                    last_played_at: Some(at),
                },
            )?)
        })
        .await
}

/// `POST /api/player/state` (app TV, local) : état réel du lecteur.
pub async fn report(
    _: LocalOnly,
    State(state): State<AppState>,
    JsonBody(r): JsonBody<PlayerReport>,
) -> ApiResult<Json<PlayerState>> {
    if !r.position_s.is_finite() || r.position_s < 0.0 {
        return Err(ApiError::validation("position_s", "positive"));
    }
    let (media_id, must_save, previous, media) = {
        let mut p = lock(&state.player);
        let previous = p.state.status;
        p.state.status = r.status;
        p.state.position_s = r.position_s;
        if r.duration_s.is_some() {
            p.state.duration_s = r.duration_s;
        }
        p.state.audio_tracks = r.audio_tracks.clone();
        p.state.subtitle_tracks = r.subtitle_tracks.clone();
        p.state.audio_track = r.audio_track;
        p.state.subtitle_track = r.subtitle_track;
        let media_id = p
            .state
            .now_playing
            .as_ref()
            .and_then(|n| n.media.as_ref())
            .map(|m| m.id);
        let important = matches!(
            r.status,
            PlayerStatus::Paused | PlayerStatus::Stopped | PlayerStatus::Ended
        );
        let due = p.last_save.is_none_or(|t| t.elapsed() >= SAVE_EVERY);
        let must_save =
            media_id.is_some() && (important || (r.status == PlayerStatus::Playing && due));
        if must_save {
            p.last_save = Some(Instant::now());
        }
        // Hors médiathèque (source en ligne, lien envoyé à la télé) : genre
        // `stream`, pour que les extensions comptent aussi ces vidéos.
        let media = p.state.now_playing.as_ref().map(|n| match &n.media {
            Some(m) => serde_json::json!({ "id": m.id, "kind": m.kind, "title": m.title }),
            None => serde_json::json!({ "id": null, "kind": "stream", "title": n.title }),
        });
        (media_id, must_save, previous, media)
    };
    if let (Some(id), true) = (media_id, must_save) {
        let duration = lock(&state.player).state.duration_s;
        save_progress(
            &state,
            id,
            r.position_s,
            duration,
            r.status == PlayerStatus::Ended,
        )
        .await?;
    }
    // Extensions (permission playback.events) : un événement par
    // changement de statut. « Fin » attend leur réponse : l'une d'elles
    // (avec playback.control) peut empêcher d'enchaîner la suite.
    if let Some(kind) = playback_event_kind(previous, r.status) {
        let event = serde_json::json!({
            "type": kind,
            "media": media,
            "position_s": r.position_s,
            "duration_s": r.duration_s,
        });
        let host = state.extensions.clone();
        if r.status == PlayerStatus::Ended {
            let prevent = tokio::task::spawn_blocking(move || host.playback_event(&event))
                .await
                .unwrap_or(false);
            if prevent {
                return Ok(Json(stop_playback(&state)));
            }
        } else {
            tokio::task::spawn_blocking(move || host.playback_event(&event));
        }
    }
    if r.status == PlayerStatus::Ended {
        return Ok(Json(advance(&state, true, true).await?));
    }
    Ok(Json(publish(&state)))
}

/// Événement de lecture envoyé aux extensions, s'il y en a un.
fn playback_event_kind(previous: PlayerStatus, now: PlayerStatus) -> Option<&'static str> {
    if previous == now {
        return None;
    }
    match now {
        PlayerStatus::Playing => Some("playback.started"),
        PlayerStatus::Paused => Some("playback.paused"),
        PlayerStatus::Ended => Some("playback.ended"),
        PlayerStatus::Stopped => Some("playback.stopped"),
        _ => None,
    }
}

/// `POST /api/remote/input` : touche du pavé directionnel (relayée à la TV).
pub async fn input(
    _: Auth,
    State(state): State<AppState>,
    JsonBody(req): JsonBody<InputRequest>,
) -> StatusCode {
    state.emit(Event::Input { key: req.key });
    StatusCode::NO_CONTENT
}

/// Texte d'un champ de la TV : au plus 1000 caractères.
const MAX_TEXT: usize = 1000;

/// `POST /api/remote/text` (204) : texte tapé sur le téléphone, relayé à la
/// TV (`remote.text`) qui l'écrit dans le champ qui a le focus.
pub async fn text(
    _: Auth,
    State(state): State<AppState>,
    JsonBody(req): JsonBody<RemoteTextRequest>,
) -> ApiResult<StatusCode> {
    if req.value.chars().count() > MAX_TEXT {
        return Err(ApiError::validation(
            "value",
            format!("{MAX_TEXT} caractères au plus"),
        ));
    }
    state.emit(Event::RemoteText {
        text: req.value,
        done: req.done,
    });
    Ok(StatusCode::NO_CONTENT)
}

/// `POST /api/remote/shortcut` (204) : raccourci du menu de la télécommande,
/// relayé à la TV (`remote.shortcut`). `language` : `fr` ou `en`.
pub async fn shortcut(
    _: Auth,
    State(state): State<AppState>,
    JsonBody(req): JsonBody<RemoteShortcutRequest>,
) -> ApiResult<StatusCode> {
    let language = match req.shortcut {
        RemoteShortcut::Language => match req.language.as_deref() {
            Some(l @ ("fr" | "en")) => Some(l.to_string()),
            _ => return Err(ApiError::validation("language", "fr ou en")),
        },
        RemoteShortcut::Profile | RemoteShortcut::SwitchProfile | RemoteShortcut::PlayerToggle => {
            None
        }
    };
    state.emit(Event::RemoteShortcut {
        shortcut: req.shortcut,
        language,
    });
    Ok(StatusCode::NO_CONTENT)
}

/// `POST /api/tv/text-input` (204, app TV) : champ texte qui a le focus,
/// relayé aux téléphones (`text_input`) pour qu'ils ouvrent leur clavier.
pub async fn text_input(
    _: LocalOnly,
    State(state): State<AppState>,
    JsonBody(req): JsonBody<TextInputState>,
) -> ApiResult<StatusCode> {
    if req
        .value
        .as_deref()
        .is_some_and(|v| v.chars().count() > MAX_TEXT)
    {
        return Err(ApiError::validation(
            "value",
            format!("{MAX_TEXT} caractères au plus"),
        ));
    }
    *lock(&state.text_input) = req.active.then(|| req.clone());
    state.emit(Event::TextInput(req));
    Ok(StatusCode::NO_CONTENT)
}

pub(crate) fn start_cast(state: &AppState, title: String, uri: String) -> PlayerState {
    let now_playing = NowPlaying {
        media: None,
        title,
        uri,
        queue_item_id: None,
    };
    {
        let mut p = lock(&state.player);
        p.state.status = PlayerStatus::Loading;
        p.state.now_playing = Some(now_playing.clone());
        p.state.position_s = 0.0;
        p.state.duration_s = None;
        p.last_save = None;
    }
    send_tv(
        state,
        TvCommand::Load {
            now_playing,
            start_s: 0.0,
        },
    );
    publish(state)
}

/// `POST /api/player/cast` : « Envoyer vers la télé » un lien vidéo ou audio.
pub async fn cast(
    _: Auth,
    State(state): State<AppState>,
    JsonBody(req): JsonBody<CastRequest>,
) -> ApiResult<Json<PlayerState>> {
    let url = req.url.trim();
    let lower = url.to_ascii_lowercase();
    if !(lower.starts_with("http://") || lower.starts_with("https://"))
        || url.len() > 2048
        || url.contains(char::is_whitespace)
    {
        return Err(ApiError::validation("url", "lien http(s) attendu"));
    }
    let title = req
        .title
        .clone()
        .filter(|t| !t.trim().is_empty())
        .unwrap_or_else(|| {
            url.rsplit('/')
                .find(|s| !s.is_empty())
                .unwrap_or(url)
                .to_string()
        });
    Ok(Json(start_cast(&state, title, url.to_string())))
}

#[derive(Debug, Deserialize)]
pub struct UploadQuery {
    pub name: String,
}

/// `POST /api/player/cast/upload?name=morceau.mp3` : envoie un fichier du
/// téléphone (corps brut) et le lit sur la TV.
pub async fn cast_upload(
    _: Auth,
    State(state): State<AppState>,
    QueryParams(q): QueryParams<UploadQuery>,
    body: Body,
) -> ApiResult<Json<PlayerState>> {
    let name: String = q
        .name
        .rsplit(['/', '\\'])
        .next()
        .unwrap_or("")
        .chars()
        .filter(|c| c.is_alphanumeric() || matches!(c, '.' | '-' | '_' | ' '))
        .take(120)
        .collect();
    if media_extension(&name).is_none() {
        return Err(ApiError::validation(
            "name",
            "fichier audio ou vidéo attendu",
        ));
    }
    let dir = state.config.cast_dir();
    tokio::fs::create_dir_all(&dir)
        .await
        .map_err(ApiError::internal)?;
    let prune_dir = dir.clone();
    let _ = tokio::task::spawn_blocking(move || prune_cast_dir(&prune_dir, CAST_MAX_AGE)).await;
    let path = dir.join(format!("{}-{name}", rand::thread_rng().gen::<u32>()));
    let mut file = tokio::fs::File::create(&path)
        .await
        .map_err(ApiError::internal)?;
    let mut stream = body.into_data_stream();
    let mut total: u64 = 0;
    while let Some(chunk) = stream.next().await {
        let chunk = chunk.map_err(|_| ApiError::validation("body", "envoi interrompu"))?;
        total += chunk.len() as u64;
        if total > MAX_CAST_UPLOAD {
            drop(file);
            let _ = tokio::fs::remove_file(&path).await;
            return Err(ApiError::new(
                StatusCode::PAYLOAD_TOO_LARGE,
                "payload_too_large",
                "Fichier trop volumineux.",
            ));
        }
        file.write_all(&chunk).await.map_err(ApiError::internal)?;
    }
    file.flush().await.map_err(ApiError::internal)?;
    if total == 0 {
        let _ = tokio::fs::remove_file(&path).await;
        return Err(ApiError::validation("body", "fichier vide"));
    }
    Ok(Json(start_cast(
        &state,
        name,
        path.to_string_lossy().into_owned(),
    )))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn anciens_fichiers_envoyes_supprimes() {
        let d = tempfile::tempdir().unwrap();
        std::fs::write(d.path().join("a.mp3"), b"x").unwrap();
        assert_eq!(
            prune_cast_dir(d.path(), Duration::from_secs(3600)),
            0,
            "récent : gardé"
        );
        assert_eq!(prune_cast_dir(d.path(), Duration::ZERO), 1);
        assert!(!d.path().join("a.mp3").exists());
        assert_eq!(prune_cast_dir(&d.path().join("absent"), Duration::ZERO), 0);
    }
}
