//! Extension « widget » : minuteur de veille.
//!
//! Trois modes : après une durée, après N épisodes, à la fin du média en
//! cours. L'extension ne fait jamais de boucle d'attente : elle demande à
//! l'hôte de la rappeler (`schedule` → `on_timer`).
//!
//! | Fonction | Rôle |
//! |---|---|
//! | `render_widget` | carte de l'accueil (temps restant, boutons) |
//! | `on_action` | bouton du widget ou d'une notification (`start_30`, `extend`, `cancel`…) |
//! | `on_timer` | réveil : préavis à −1 min, fondu du volume, pause |
//! | `on_event` | événement de lecture : suspend le décompte, compte les épisodes, bloque l'enchaînement |

use epikodi_sdk::{export_extension, host, json, unknown, Extension, Value};
use serde::{Deserialize, Serialize};

const WARN_MS: i64 = 60_000;
const FADE_MS: i64 = 30_000;
const EXTEND_MS: i64 = 15 * 60_000;

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(tag = "mode", rename_all = "snake_case")]
pub enum Timer {
    #[default]
    Off,
    /// Pause à l'échéance. En pause, `left_ms` garde le temps restant.
    Duration {
        deadline_ms: i64,
        total_ms: i64,
        paused_left_ms: Option<i64>,
        warned: bool,
        /// Volume d'origine pendant le fondu.
        fade_from: Option<i64>,
    },
    /// Pause à la fin du N-ième média (épisode ou film).
    Media { remaining: u32 },
}

#[derive(Default)]
pub struct SleepTimer {
    state: Option<Timer>,
}

impl SleepTimer {
    fn timer(&mut self) -> &mut Timer {
        // Après un redémarrage du media center, l'état est relu.
        self.state
            .get_or_insert_with(|| host::storage_get("timer").unwrap_or_default())
    }

    fn save(&mut self) {
        let t = self.timer().clone();
        let _ = host::storage_set("timer", &t);
        host::widget_refresh();
    }

    fn set(&mut self, t: Timer) {
        self.state = Some(t);
        self.save();
    }
}

impl Extension for SleepTimer {
    fn call(&mut self, function: &str, input: Value) -> Result<Value, String> {
        match function {
            "render_widget" => {
                let now = host::now_ms();
                // Échéance dépassée pendant un arrêt du media center.
                if let Timer::Duration {
                    deadline_ms,
                    paused_left_ms: None,
                    ..
                } = self.timer()
                {
                    if *deadline_ms + 5 * 60_000 < now {
                        self.set(Timer::Off);
                    }
                }
                Ok(render(self.timer(), now))
            }
            "on_action" => {
                self.action(input["action"].as_str().unwrap_or(""))?;
                Ok(render(self.timer(), host::now_ms()))
            }
            "on_timer" => {
                self.tick(host::now_ms());
                Ok(Value::Null)
            }
            "on_event" => Ok(self.event(&input)),
            f => Err(unknown(f)),
        }
    }
}

export_extension!(SleepTimer);

impl SleepTimer {
    fn action(&mut self, action: &str) -> Result<(), String> {
        let now = host::now_ms();
        if let Some(min) = action
            .strip_prefix("start_")
            .and_then(|m| m.parse::<i64>().ok())
        {
            if !(1..=240).contains(&min) {
                return Err("durée invalide".into());
            }
            self.restore_volume();
            let total = min * 60_000;
            self.set(Timer::Duration {
                deadline_ms: now + total,
                total_ms: total,
                paused_left_ms: None,
                warned: false,
                fade_from: None,
            });
            self.wake(now);
            return Ok(());
        }
        if let Some(n) = action
            .strip_prefix("episodes_")
            .and_then(|n| n.parse::<u32>().ok())
        {
            if !(1..=10).contains(&n) {
                return Err("nombre d'épisodes invalide".into());
            }
            self.restore_volume();
            self.set(Timer::Media { remaining: n });
            return Ok(());
        }
        match action {
            "end_of_media" => {
                self.restore_volume();
                self.set(Timer::Media { remaining: 1 });
            }
            "extend" => {
                match self.timer() {
                    Timer::Duration {
                        deadline_ms,
                        total_ms,
                        paused_left_ms,
                        warned,
                        ..
                    } => {
                        *total_ms += EXTEND_MS;
                        match paused_left_ms {
                            Some(left) => *left += EXTEND_MS,
                            None => *deadline_ms += EXTEND_MS,
                        }
                        *warned = false;
                    }
                    Timer::Media { remaining } => *remaining += 1,
                    Timer::Off => return Ok(()),
                }
                self.restore_volume();
                self.save();
                self.wake(now);
            }
            "cancel" => {
                self.restore_volume();
                self.set(Timer::Off);
            }
            _ => return Err("action inconnue".into()),
        }
        Ok(())
    }

    /// Remet le volume d'origine si un fondu était en cours.
    fn restore_volume(&mut self) {
        if let Timer::Duration { fade_from, .. } = self.timer() {
            if let Some(v) = fade_from.take() {
                let _ = host::set_volume(v);
            }
        }
    }

    /// Demande le prochain réveil utile.
    fn wake(&mut self, now: i64) {
        let fade = fade_enabled();
        if let Timer::Duration {
            deadline_ms,
            paused_left_ms: None,
            warned,
            fade_from,
            ..
        } = self.timer()
        {
            let left = *deadline_ms - now;
            let next = if fade_from.is_some() {
                left.min(2_000)
            } else if !*warned && left > WARN_MS {
                left - WARN_MS
            } else if fade && left > FADE_MS {
                left - FADE_MS
            } else {
                left
            };
            let _ = host::schedule(next.max(100) as u64);
        }
    }

    fn tick(&mut self, now: i64) {
        let fade = fade_enabled();
        let Timer::Duration {
            deadline_ms,
            paused_left_ms: None,
            warned,
            fade_from,
            ..
        } = self.timer().clone()
        else {
            return;
        };
        let left = deadline_ms - now;
        if left <= 0 {
            let _ = host::playback("pause");
            self.restore_volume();
            self.set(Timer::Off);
            let _ = host::notify("info", "Minuteur : lecture mise en pause.", &[]);
            return;
        }
        if !warned && left <= WARN_MS {
            let _ = host::notify(
                "warning",
                "Pause dans 1 minute",
                &[("extend", "+15 min"), ("cancel", "Annuler")],
            );
            if let Timer::Duration { warned, .. } = self.timer() {
                *warned = true;
            }
            self.save();
        }
        if fade && left <= FADE_MS {
            let from = match fade_from {
                Some(v) => v,
                None => {
                    let v = host::playback_state()
                        .ok()
                        .and_then(|s| s["volume"].as_i64())
                        .unwrap_or(80);
                    if let Timer::Duration { fade_from, .. } = self.timer() {
                        *fade_from = Some(v);
                    }
                    self.save();
                    v
                }
            };
            let _ = host::set_volume(from * left / FADE_MS);
        }
        self.wake(now);
    }

    fn event(&mut self, evt: &Value) -> Value {
        let now = host::now_ms();
        let kind = evt["media"]["kind"].as_str().unwrap_or("");
        match evt["type"].as_str().unwrap_or("") {
            "playback.paused" => {
                if let Timer::Duration {
                    deadline_ms,
                    paused_left_ms,
                    ..
                } = self.timer()
                {
                    if paused_left_ms.is_none() {
                        *paused_left_ms = Some((*deadline_ms - now).max(0));
                        self.restore_volume();
                        self.save();
                    }
                }
            }
            "playback.started" => {
                if let Timer::Duration {
                    deadline_ms,
                    paused_left_ms,
                    ..
                } = self.timer()
                {
                    if let Some(left) = paused_left_ms.take() {
                        *deadline_ms = now + left;
                        self.save();
                        self.wake(now);
                    }
                }
            }
            // `stream` : vidéo d'une source en ligne (hors médiathèque).
            "playback.ended"
                if matches!(kind, "episode" | "movie" | "podcast_episode" | "stream") =>
            {
                if let Timer::Media { remaining } = self.timer() {
                    *remaining = remaining.saturating_sub(1);
                    if *remaining == 0 {
                        self.set(Timer::Off);
                        let _ = host::notify(
                            "info",
                            "Minuteur : lecture arrêtée à la fin du média.",
                            &[],
                        );
                        // Le cœur n'enchaîne pas le média suivant.
                        return json!({ "prevent_default": true });
                    }
                    self.save();
                }
            }
            _ => {}
        }
        Value::Null
    }
}

fn fade_enabled() -> bool {
    host::settings()
        .get("fade_out")
        .and_then(Value::as_bool)
        .unwrap_or(true)
}

fn clock(ms: i64) -> String {
    let s = (ms.max(0) + 999) / 1000;
    if s >= 3600 {
        format!("{}:{:02}:{:02}", s / 3600, s / 60 % 60, s % 60)
    } else {
        format!("{}:{:02}", s / 60, s % 60)
    }
}

/// Carte du widget (`home.widget`).
pub fn render(t: &Timer, now: i64) -> Value {
    let action = |id: &str, label: &str| json!({ "id": id, "label": label });
    match t {
        Timer::Off => json!({
            "kind": "card", "size": "small", "icon": "timer",
            "title": "Minuteur de veille",
            "primary": "Inactif",
            "secondary": "Mettre en pause dans…",
            "accessible_label": "Minuteur de veille inactif",
            "actions": [
                action("start_15", "15 min"), action("start_30", "30 min"),
                action("start_60", "1 h"), action("end_of_media", "Fin du média"),
                action("episodes_2", "2 épisodes"),
            ],
        }),
        Timer::Duration {
            deadline_ms,
            total_ms,
            paused_left_ms,
            ..
        } => {
            let left = paused_left_ms.unwrap_or(deadline_ms - now).max(0);
            let minutes = (left + 59_999) / 60_000;
            json!({
                "kind": "card", "size": "small", "icon": "timer",
                "title": "Minuteur de veille",
                "primary": clock(left),
                "secondary": if paused_left_ms.is_some() { "En pause avec la lecture" } else { "Pause à la fin du décompte" },
                "progress": if *total_ms > 0 { 1.0 - left as f64 / *total_ms as f64 } else { 0.0 },
                "accessible_label": format!("Minuteur de veille : {minutes} minute{} restante{}",
                    if minutes > 1 { "s" } else { "" }, if minutes > 1 { "s" } else { "" }),
                "actions": [action("extend", "+15 min"), action("cancel", "Annuler")],
            })
        }
        Timer::Media { remaining } => {
            let text = if *remaining <= 1 {
                "Fin du média".to_string()
            } else {
                format!("{remaining} médias")
            };
            json!({
                "kind": "card", "size": "small", "icon": "timer",
                "title": "Minuteur de veille",
                "primary": text,
                "secondary": "Pause à la fin, sans enchaîner la suite",
                "accessible_label": format!("Minuteur de veille : pause après {remaining} média{}", if *remaining > 1 { "s" } else { "" }),
                "actions": [action("extend", "+1"), action("cancel", "Annuler")],
            })
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use epikodi_sdk::mock;
    use std::cell::{Cell, RefCell};
    use std::rc::Rc;

    #[derive(Default)]
    struct World {
        now: Cell<i64>,
        volume: Cell<i64>,
        paused: Cell<bool>,
        notes: RefCell<Vec<String>>,
        store: RefCell<std::collections::HashMap<String, Value>>,
        fade: Cell<bool>,
    }

    fn world() -> Rc<World> {
        let w = Rc::new(World::default());
        w.volume.set(80);
        w.fade.set(true);
        let h = w.clone();
        mock::set_host(move |c| {
            Ok(match c["call"].as_str().unwrap() {
                "now" => json!(h.now.get()),
                "settings_get" => json!({ "fade_out": h.fade.get() }),
                "schedule" | "widget_refresh" | "log" => Value::Null,
                "playback_state" => json!({ "volume": h.volume.get() }),
                "playback" => {
                    match c["action"].as_str().unwrap() {
                        "pause" => h.paused.set(true),
                        "volume" => h.volume.set(c["level"].as_i64().unwrap()),
                        _ => {}
                    }
                    Value::Null
                }
                "notify" => {
                    h.notes
                        .borrow_mut()
                        .push(c["text"].as_str().unwrap().into());
                    Value::Null
                }
                "storage_get" => h
                    .store
                    .borrow()
                    .get(c["key"].as_str().unwrap())
                    .cloned()
                    .unwrap_or(Value::Null),
                "storage_set" => {
                    h.store
                        .borrow_mut()
                        .insert(c["key"].as_str().unwrap().into(), c["value"].clone());
                    Value::Null
                }
                // ni réseau ni médiathèque
                other => return Err(format!("permission refusée : {other}")),
            })
        });
        w
    }

    fn act(t: &mut SleepTimer, a: &str) -> Value {
        t.call("on_action", json!({ "action": a })).unwrap()
    }

    #[test]
    fn duree_preavis_fondu_pause() {
        let w = world();
        let mut t = SleepTimer::default();
        assert_eq!(
            t.call("render_widget", Value::Null).unwrap()["primary"],
            "Inactif"
        );
        let card = act(&mut t, "start_15");
        assert_eq!(card["primary"], "15:00");

        w.now.set(14 * 60_000); // −1 min
        t.call("on_timer", Value::Null).unwrap();
        assert_eq!(w.notes.borrow().as_slice(), ["Pause dans 1 minute"]);

        w.now.set(15 * 60_000 - 15_000); // −15 s : fondu à mi-volume
        t.call("on_timer", Value::Null).unwrap();
        assert_eq!(w.volume.get(), 40);
        assert!(!w.paused.get());

        w.now.set(15 * 60_000);
        t.call("on_timer", Value::Null).unwrap();
        assert!(w.paused.get());
        assert_eq!(w.volume.get(), 80, "volume d'origine rendu");
        assert_eq!(
            t.call("render_widget", Value::Null).unwrap()["primary"],
            "Inactif"
        );
    }

    #[test]
    fn suspendu_pendant_une_pause() {
        let w = world();
        w.fade.set(false);
        let mut t = SleepTimer::default();
        act(&mut t, "start_30");
        w.now.set(10 * 60_000);
        t.call("on_event", json!({"type": "playback.paused"}))
            .unwrap();
        w.now.set(50 * 60_000); // longue pause
        assert_eq!(
            t.call("render_widget", Value::Null).unwrap()["primary"],
            "20:00"
        );
        t.call("on_timer", Value::Null).unwrap();
        assert!(!w.paused.get(), "pas de pause pendant la pause");
        t.call("on_event", json!({"type": "playback.started"}))
            .unwrap();
        w.now.set(70 * 60_000);
        t.call("on_timer", Value::Null).unwrap();
        assert!(w.paused.get());
    }

    #[test]
    fn episodes_puis_blocage_de_la_suite() {
        let w = world();
        let mut t = SleepTimer::default();
        act(&mut t, "episodes_2");
        let ended = json!({"type": "playback.ended", "media": {"kind": "episode"}});
        assert_eq!(t.call("on_event", ended.clone()).unwrap(), Value::Null);
        assert_eq!(
            t.call("on_event", ended).unwrap(),
            json!({"prevent_default": true})
        );
        assert_eq!(w.notes.borrow().len(), 1);
        // un morceau de musique ne compte pas
        act(&mut t, "end_of_media");
        let track = json!({"type": "playback.ended", "media": {"kind": "track"}});
        assert_eq!(t.call("on_event", track).unwrap(), Value::Null);
    }

    #[test]
    fn video_en_ligne_compte_comme_un_media() {
        let _w = world();
        let mut t = SleepTimer::default();
        act(&mut t, "end_of_media");
        let stream = json!({"type": "playback.ended", "media": {"kind": "stream", "title": "His Girl Friday"}});
        assert_eq!(
            t.call("on_event", stream).unwrap(),
            json!({"prevent_default": true})
        );
    }

    #[test]
    fn prolonger_annuler_et_reprise_apres_redemarrage() {
        let _w = world();
        let mut t = SleepTimer::default();
        act(&mut t, "start_15");
        assert_eq!(act(&mut t, "extend")["primary"], "30:00");
        // nouvelle instance (redémarrage) : l'état est relu
        let mut t2 = SleepTimer::default();
        assert_eq!(
            t2.call("render_widget", Value::Null).unwrap()["primary"],
            "30:00"
        );
        assert_eq!(act(&mut t2, "cancel")["primary"], "Inactif");
        assert!(t2
            .call("on_action", json!({"action": "start_9999"}))
            .is_err());
    }
}
