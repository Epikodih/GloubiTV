//! File d'attente (une seule, globale) et modes de lecture.

use std::str::FromStr;

use serde::{Deserialize, Serialize};

use crate::{DomainError, Id};

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct QueueItem {
    pub id: Id,
    pub media_id: Id,
    pub position: i64,
    /// Ajouté exprès (« Lire ensuite », « Ajouter à la file »), pas entré
    /// tout seul avec son album ou sa saison.
    #[serde(default)]
    pub manual: bool,
}

/// Où insérer des médias dans la file.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum QueueMode {
    /// À la fin.
    #[default]
    Append,
    /// Juste après le média en cours.
    Next,
    /// Vide la file puis ajoute.
    Replace,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RepeatMode {
    #[default]
    Off,
    One,
    All,
}

impl RepeatMode {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Off => "off",
            Self::One => "one",
            Self::All => "all",
        }
    }
}

impl FromStr for RepeatMode {
    type Err = DomainError;

    fn from_str(s: &str) -> Result<Self, Self::Err> {
        match s {
            "off" => Ok(Self::Off),
            "one" => Ok(Self::One),
            "all" => Ok(Self::All),
            _ => Err(DomainError::validation("repeat", "off, one ou all")),
        }
    }
}

/// Élément suivant de la file, selon le mode de répétition.
/// `order` : identifiants des éléments dans l'ordre de lecture.
pub fn next_in_queue(order: &[Id], current: Option<Id>, repeat: RepeatMode) -> Option<Id> {
    if order.is_empty() {
        return None;
    }
    let Some(cur) = current else {
        return order.first().copied();
    };
    if repeat == RepeatMode::One {
        return Some(cur);
    }
    match order.iter().position(|id| *id == cur) {
        Some(i) if i + 1 < order.len() => Some(order[i + 1]),
        Some(_) if repeat == RepeatMode::All => order.first().copied(),
        Some(_) => None,
        None => order.first().copied(),
    }
}

/// Élément précédent (reste sur le premier en début de file, sauf `All`).
pub fn previous_in_queue(order: &[Id], current: Option<Id>, repeat: RepeatMode) -> Option<Id> {
    let cur = current?;
    match order.iter().position(|id| *id == cur) {
        Some(0) if repeat == RepeatMode::All => order.last().copied(),
        Some(0) => Some(cur),
        Some(i) => Some(order[i - 1]),
        None => order.first().copied(),
    }
}

/// Ordre aléatoire déterministe à partir d'une graine (testable) :
/// l'élément en cours reste en tête.
pub fn shuffled(order: &[Id], current: Option<Id>, seed: u64) -> Vec<Id> {
    let mut rest: Vec<Id> = order
        .iter()
        .copied()
        .filter(|id| Some(*id) != current)
        .collect();
    // xorshift : suffisant pour mélanger une file de lecture
    let mut state = seed | 1;
    for i in (1..rest.len()).rev() {
        state ^= state << 13;
        state ^= state >> 7;
        state ^= state << 17;
        let j = (state % (i as u64 + 1)) as usize;
        rest.swap(i, j);
    }
    current.into_iter().chain(rest).collect()
}

/// Ordre aléatoire figé de la file : tiré une seule fois (élément en cours
/// en tête), puis gardé d'un « suivant » à l'autre pour passer par tous les
/// éléments. [previous] : ordre gardé jusqu'ici (vide : on tire). Les
/// éléments retirés de la file disparaissent ; ceux ajoutés depuis sont
/// mélangés à la fin.
pub fn stable_shuffle(previous: &[Id], ids: &[Id], current: Option<Id>, seed: u64) -> Vec<Id> {
    let mut order: Vec<Id> = previous
        .iter()
        .copied()
        .filter(|id| ids.contains(id))
        .collect();
    if order.is_empty() {
        return shuffled(ids, current.filter(|c| ids.contains(c)), seed);
    }
    let fresh: Vec<Id> = ids
        .iter()
        .copied()
        .filter(|id| !order.contains(id))
        .collect();
    order.extend(shuffled(&fresh, None, seed));
    order
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn aleatoire_fige_passe_par_tous_les_elements() {
        let ids: Vec<Id> = (1..=8).collect();
        let first = stable_shuffle(&[], &ids, Some(1), 7);
        assert_eq!(first[0], 1, "élément en cours en tête");
        // Suivant après suivant : l'ordre ne bouge pas, tout est lu une fois.
        let mut cur = Some(1);
        let mut seen = vec![1];
        let mut order = first.clone();
        for _ in 1..ids.len() {
            order = stable_shuffle(&order, &ids, cur, 7);
            assert_eq!(order, first);
            cur = next_in_queue(&order, cur, RepeatMode::Off);
            seen.push(cur.unwrap());
        }
        seen.sort();
        assert_eq!(seen, ids);
        assert_eq!(next_in_queue(&order, cur, RepeatMode::Off), None);

        // Élément retiré : disparaît ; ajouté : à la fin.
        let fewer: Vec<Id> = ids
            .iter()
            .copied()
            .filter(|i| *i != first[3])
            .chain([42])
            .collect();
        let next = stable_shuffle(&first, &fewer, cur, 7);
        assert!(!next.contains(&first[3]));
        assert_eq!(*next.last().unwrap(), 42);
        assert_eq!(&next[..3], &first[..3]);
    }

    #[test]
    fn suivant() {
        let o = [1, 2, 3];
        assert_eq!(next_in_queue(&o, None, RepeatMode::Off), Some(1));
        assert_eq!(next_in_queue(&o, Some(1), RepeatMode::Off), Some(2));
        assert_eq!(next_in_queue(&o, Some(3), RepeatMode::Off), None);
        assert_eq!(next_in_queue(&o, Some(3), RepeatMode::All), Some(1));
        assert_eq!(next_in_queue(&o, Some(2), RepeatMode::One), Some(2));
        assert_eq!(next_in_queue(&[], None, RepeatMode::All), None);
    }

    #[test]
    fn precedent() {
        let o = [1, 2, 3];
        assert_eq!(previous_in_queue(&o, Some(2), RepeatMode::Off), Some(1));
        assert_eq!(previous_in_queue(&o, Some(1), RepeatMode::Off), Some(1));
        assert_eq!(previous_in_queue(&o, Some(1), RepeatMode::All), Some(3));
        assert_eq!(previous_in_queue(&o, None, RepeatMode::Off), None);
    }

    #[test]
    fn melange_garde_tous_les_elements_et_le_courant_en_tete() {
        let o: Vec<Id> = (1..=20).collect();
        let s = shuffled(&o, Some(5), 42);
        assert_eq!(s[0], 5);
        let mut sorted = s.clone();
        sorted.sort();
        assert_eq!(sorted, o);
        assert_ne!(s, o);
        assert_eq!(s, shuffled(&o, Some(5), 42), "déterministe");
    }

    #[test]
    fn repeat_texte() {
        assert_eq!("all".parse::<RepeatMode>().unwrap(), RepeatMode::All);
        assert!("toujours".parse::<RepeatMode>().is_err());
    }
}
