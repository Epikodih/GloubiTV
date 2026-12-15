//! Scan des sources : complet ou ciblé (un dossier), toujours incrémental.
//!
//! - Identité d'un fichier = `media.uri` : un re-scan met à jour, ne duplique pas.
//! - Fichier inchangé (même taille, même date) : rien n'est écrit.
//! - Fichier modifié : infos de fichier et tags relus, reconnu à nouveau.
//! - Fichier disparu : `status = missing`, la ligne est gardée (favoris,
//!   playlists et progression survivent à un NAS débranché) puis supprimée
//!   après [`PURGE_AFTER_DAYS`] jours d'absence (scan complet seulement).
//! - Fichier déplacé ou renommé : retrouvé par son empreinte, il garde son
//!   identifiant ; reconnu à nouveau, il change de série, de saison ou
//!   d'album si son nouveau chemin le dit (sauf correction manuelle).
//! - Sous-dossier illisible : son contenu n'est PAS marqué disparu.
//! - Source injoignable : on ne marque RIEN comme disparu, la médiathèque
//!   reste consultable et la source passe `offline`.
//! - Fin de scan : conteneurs vides supprimés, conteneurs dont tout a
//!   disparu cachés.
//! - Une transaction par fichier : un crash ne laisse pas une série à moitié écrite.
//! - Progression et annulation via [`ScanControl`] (partagé avec l'API).

use std::collections::{HashMap, HashSet};
use std::sync::atomic::{AtomicU64, AtomicU8, Ordering};
use std::time::Instant;

use epikodi_domain::media::{MatchStatus, Media, MediaKind, MediaStatus, NewMedia};
use epikodi_domain::ports::{FileSource, LibraryRepo, ListControl, SourceError};
use epikodi_domain::source::{AudioTags, FileEntry, SourceStatus};
use epikodi_domain::{DomainError, DomainResult, Id};

use crate::recognition::{
    album_group_dir, album_groups, album_key, dir_contexts, dir_of, file_kind, recognize,
    DirContext, FileKind, Recognized, UNKNOWN_ARTIST,
};

/// Un média disparu depuis plus longtemps est supprimé de la base.
pub const PURGE_AFTER_DAYS: i64 = 30;

/// Bilan d'un scan.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct ScanReport {
    pub added: u64,
    pub updated: u64,
    pub moved: u64,
    pub missing: u64,
    pub unchanged: u64,
    pub skipped: u64,
    /// Médias disparus depuis trop longtemps, supprimés.
    pub purged: u64,
    /// Arrêté à la demande de l'utilisateur.
    pub cancelled: bool,
    pub errors: Vec<String>,
    /// Source injoignable (rien n'a été marqué disparu).
    pub source_error: Option<String>,
    pub duration_ms: u64,
}

/// Étape en cours d'un scan.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum ScanPhase {
    #[default]
    Listing,
    Processing,
    Enriching,
}

impl ScanPhase {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Listing => "listing",
            Self::Processing => "processing",
            Self::Enriching => "enriching",
        }
    }
}

/// Suivi d'un scan, lisible depuis un autre thread : étape, fichiers
/// trouvés, traités, et demande d'annulation (prise en compte entre deux
/// fichiers, ou entre deux dossiers pendant le listage).
#[derive(Debug, Default)]
pub struct ScanControl {
    /// Listage : fichiers et dossiers vus, annulation.
    pub list: ListControl,
    /// Fichiers à traiter (somme des sources déjà listées).
    pub total: AtomicU64,
    pub processed: AtomicU64,
    phase: AtomicU8,
}

impl ScanControl {
    pub fn cancel(&self) {
        self.list.cancel.store(true, Ordering::Relaxed);
    }

    pub fn cancelled(&self) -> bool {
        self.list.cancelled()
    }

    pub fn phase(&self) -> ScanPhase {
        match self.phase.load(Ordering::Relaxed) {
            1 => ScanPhase::Processing,
            2 => ScanPhase::Enriching,
            _ => ScanPhase::Listing,
        }
    }

    pub fn set_phase(&self, p: ScanPhase) {
        self.phase.store(p as u8, Ordering::Relaxed);
    }
}

pub struct Scanner<'a, R: LibraryRepo + ?Sized> {
    repo: &'a R,
    source: &'a dyn FileSource,
    source_id: Id,
    control: Option<&'a ScanControl>,
    purge_after: chrono::Duration,
}

impl<'a, R: LibraryRepo + ?Sized> Scanner<'a, R> {
    pub fn new(repo: &'a R, source: &'a dyn FileSource, source_id: Id) -> Self {
        Self {
            repo,
            source,
            source_id,
            control: None,
            purge_after: chrono::Duration::days(PURGE_AFTER_DAYS),
        }
    }

    /// Progression et annulation.
    pub fn with_control(mut self, control: &'a ScanControl) -> Self {
        self.control = Some(control);
        self
    }

    /// Délai avant suppression d'un média disparu (tests).
    pub fn purge_after(mut self, d: chrono::Duration) -> Self {
        self.purge_after = d;
        self
    }

    /// Scan complet de la source.
    pub fn scan(&self) -> DomainResult<ScanReport> {
        self.run(None)
    }

    /// Scan ciblé d'un dossier (URI du dossier, comme `media.parent_dir`).
    pub fn scan_dir(&self, dir_uri: &str) -> DomainResult<ScanReport> {
        self.run(Some(dir_uri))
    }

    fn cancelled(&self) -> bool {
        self.control.is_some_and(ScanControl::cancelled)
    }

    fn run(&self, dir: Option<&str>) -> DomainResult<ScanReport> {
        let started = Instant::now();
        let mut report = ScanReport::default();
        let now = now_iso();
        let local_ctl = ListControl::default();
        let list_ctl = self.control.map_or(&local_ctl, |c| &c.list);
        if let Some(c) = self.control {
            c.set_phase(ScanPhase::Listing);
        }

        let listing = match dir {
            Some(d) => self.source.list_dir(d, list_ctl),
            None => self.source.list(list_ctl),
        };
        let listing = match listing {
            Ok(l) => l,
            Err(SourceError::Cancelled) => {
                report.cancelled = true;
                report.duration_ms = started.elapsed().as_millis() as u64;
                return Ok(report);
            }
            Err(e) => {
                let status = match e {
                    SourceError::Unreachable(_) | SourceError::Timeout => SourceStatus::Offline,
                    _ => SourceStatus::Error,
                };
                tracing::warn!(source_id = self.source_id, "scan impossible : {e}");
                self.repo.set_source_scanned(self.source_id, status, &now)?;
                report.source_error = Some(e.to_string());
                report.duration_ms = started.elapsed().as_millis() as u64;
                return Ok(report);
            }
        };
        if self.cancelled() {
            report.cancelled = true;
            report.duration_ms = started.elapsed().as_millis() as u64;
            return Ok(report);
        }
        let entries = listing.files;
        for u in &listing.unreadable {
            report.errors.push(format!("{u} : illisible, ignoré"));
        }
        let protected = |uri: &str| {
            listing.unreadable.iter().any(|u| {
                uri == u
                    || uri
                        .strip_prefix(u.as_str())
                        .is_some_and(|r| r.starts_with('/'))
            })
        };

        let known: HashMap<String, Media> = self
            .repo
            .known_files(self.source_id)?
            .into_iter()
            .filter(|m| dir.is_none_or(|d| m.parent_dir.as_deref() == Some(d)))
            .filter_map(|m| m.uri.clone().map(|u| (u, m)))
            .collect();
        let seen: HashSet<&str> = entries.iter().map(|e| e.uri.as_str()).collect();
        let contexts = dir_contexts(entries.iter().map(|e| e.relative_path.as_str()));
        let prep = self.prepare_albums(&entries, &known);

        if let Some(c) = self.control {
            c.set_phase(ScanPhase::Processing);
            c.total.fetch_add(entries.len() as u64, Ordering::Relaxed);
        }

        // D'abord les disparus : ils restent en base, marqués `missing`. Les
        // marquer avant permet de retrouver un fichier déplacé dès ce scan.
        let mut vanished: HashSet<Id> = HashSet::new();
        for (uri, m) in &known {
            if !seen.contains(uri.as_str()) && m.status == MediaStatus::Available && !protected(uri)
            {
                self.repo.set_media_status(m.id, MediaStatus::Missing)?;
                vanished.insert(m.id);
            }
        }

        let mut moved_from: HashSet<Id> = HashSet::new();
        for entry in &entries {
            if self.cancelled() {
                report.cancelled = true;
                break;
            }
            let ctx = contexts
                .get(dir_of(&entry.relative_path))
                .copied()
                .unwrap_or_default();
            let mut outcome = Outcome::Skipped;
            let res = self.repo.atomically(&mut || {
                outcome = self.process(entry, known.get(&entry.uri), ctx, &prep)?;
                Ok(())
            });
            match res {
                Ok(()) => match outcome {
                    Outcome::Added => report.added += 1,
                    Outcome::Updated => report.updated += 1,
                    Outcome::Moved(id) => {
                        report.moved += 1;
                        moved_from.insert(id);
                    }
                    Outcome::Unchanged => report.unchanged += 1,
                    Outcome::Skipped => report.skipped += 1,
                },
                Err(e) => {
                    tracing::warn!(uri = %entry.uri, "fichier ignoré : {e}");
                    report.errors.push(format!("{} : {e}", entry.relative_path));
                }
            }
            if let Some(c) = self.control {
                c.processed.fetch_add(1, Ordering::Relaxed);
            }
        }
        report.missing = vanished.difference(&moved_from).count() as u64;

        // Purge : seulement après un scan complet et mené jusqu'au bout (un
        // scan ciblé ne voit pas le reste de la source).
        if dir.is_none() && !report.cancelled {
            let before = (chrono::Utc::now() - self.purge_after)
                .format("%Y-%m-%dT%H:%M:%SZ")
                .to_string();
            report.purged = self.repo.purge_missing(self.source_id, &before)?;
        }
        self.repo.refresh_containers()?;

        self.repo
            .set_source_scanned(self.source_id, SourceStatus::Online, &now)?;
        report.duration_ms = started.elapsed().as_millis() as u64;
        tracing::info!(source_id = self.source_id, ?report, "scan terminé");
        Ok(report)
    }

    /// Albums tagués : pour chaque dossier où un morceau est nouveau ou
    /// modifié, relit les tags de TOUS ses morceaux et calcule l'artiste de
    /// chaque album (voir [`album_groups`]). Les dossiers inchangés ne sont
    /// pas relus.
    fn prepare_albums(&self, entries: &[FileEntry], known: &HashMap<String, Media>) -> Prepared {
        let audio = |e: &FileEntry| file_kind(&e.relative_path) == FileKind::Audio;
        let regroup: HashSet<String> = entries
            .iter()
            .filter(|e| audio(e) && !known.get(&e.uri).is_some_and(|m| unchanged(m, e)))
            .map(|e| album_group_dir(&e.relative_path).to_string())
            .collect();
        let tags: HashMap<String, AudioTags> = entries
            .iter()
            .filter(|e| audio(e) && regroup.contains(album_group_dir(&e.relative_path)))
            .filter_map(|e| self.source.audio_tags(e).map(|t| (e.uri.clone(), t)))
            .collect();
        let groups = album_groups(
            entries
                .iter()
                .filter_map(|e| tags.get(&e.uri).map(|t| (e.relative_path.as_str(), t))),
        );
        Prepared {
            tags,
            groups,
            regroup,
        }
    }

    fn process(
        &self,
        entry: &FileEntry,
        known: Option<&Media>,
        ctx: DirContext,
        prep: &Prepared,
    ) -> DomainResult<Outcome> {
        if let Some(m) = known {
            if unchanged(m, entry) {
                // Un voisin a changé : l'album peut changer d'artiste (un
                // « feat. » ajouté en fait une compilation...).
                // Morceau resté sans album ni artiste (tags illisibles lors
                // d'un scan précédent) : on retente, c'est peu coûteux.
                let orphan = m.kind == MediaKind::Track && m.parent_id.is_none();
                if orphan || prep.regroup.contains(album_group_dir(&entry.relative_path)) {
                    if let Some(rec) = self.recognize(entry, ctx, prep) {
                        self.relink(m, rec)?;
                    }
                }
                return Ok(Outcome::Unchanged);
            }
            // Modifié (ou revenu) : infos de fichier, puis tags et rangement.
            let placed = self.recognize(entry, ctx, prep);
            let mut fields = self.file_fields(entry, None);
            fields.duration_s = placed.as_ref().and_then(|r| r.duration());
            self.repo.update_file(m.id, &fields)?;
            if let Some(rec) = placed {
                self.relink(m, rec)?;
            }
            return Ok(Outcome::Updated);
        }

        let fingerprint = self.source.fingerprint(entry);
        if let Some(fp) = &fingerprint {
            if let Some(old) = self.repo.find_missing_by_fingerprint(fp)? {
                self.repo
                    .update_file(old.id, &self.file_fields(entry, fingerprint.clone()))?;
                if let Some(rec) = self.recognize(entry, ctx, prep) {
                    self.relink(&old, rec)?;
                }
                return Ok(Outcome::Moved(old.id));
            }
        }

        let Some(rec) = self.recognize(entry, ctx, prep) else {
            return Ok(Outcome::Skipped);
        };
        let placement = self.place(rec)?;
        let mut new = self.file_fields(entry, fingerprint);
        placement.apply(&mut new);
        self.repo.insert_media(&new)?;
        Ok(Outcome::Added)
    }

    fn recognize(&self, entry: &FileEntry, ctx: DirContext, prep: &Prepared) -> Option<Recognized> {
        let tags = prep
            .tags
            .get(&entry.uri)
            .cloned()
            .or_else(|| self.source.audio_tags(entry));
        let mut rec = recognize(&entry.relative_path, tags.as_ref(), ctx)?;
        // Morceau d'un album regroupé : l'artiste du groupe, pour que tout
        // l'album reste ensemble.
        if let Recognized::Track {
            album: Some(album),
            artist,
            ..
        } = &mut rec
        {
            let key = (
                album_group_dir(&entry.relative_path).to_string(),
                album_key(album),
            );
            if let Some(a) = prep.groups.get(&key) {
                *artist = Some(a.clone());
            }
        }
        Some(rec)
    }

    /// Range à nouveau un média existant si sa reconnaissance a changé :
    /// place (type, parent, numéro) ou ce que le fichier dit (titre, année,
    /// après un renommage ou de nouveaux tags). Un titre venu d'un
    /// fournisseur d'infos reste tant que le fichier dit la même chose. Une
    /// correction manuelle est respectée.
    fn relink(&self, old: &Media, rec: Recognized) -> DomainResult<()> {
        if old.match_status == MatchStatus::Manual {
            return Ok(());
        }
        let p = self.place(rec)?;
        let moved =
            p.kind != old.kind || p.parent_id != old.parent_id || p.sort_number != old.sort_number;
        let renamed = match self.repo.file_title(old.id)? {
            Some((title, year)) => p.title != title || p.year != year,
            // Base d'avant 0004 : seul un non reconnu affiche le titre du
            // fichier ; un titre de fournisseur est gardé.
            None => {
                old.match_status == MatchStatus::Unmatched
                    && (p.title != old.title || p.year != old.year)
            }
        };
        if !moved && !renamed {
            return Ok(());
        }
        let mut m = NewMedia {
            match_status: Some(MatchStatus::Unmatched),
            ..Default::default()
        };
        p.apply(&mut m);
        self.repo.relink_media(old.id, &m)
    }

    /// Où ranger un média reconnu (crée série, saison, artiste, album au besoin).
    fn place(&self, rec: Recognized) -> DomainResult<Placement> {
        Ok(match rec {
            Recognized::Movie { title, year } => Placement {
                kind: MediaKind::Movie,
                title,
                year,
                ..Default::default()
            },
            Recognized::Episode {
                series,
                series_year,
                season,
                episode,
                title,
            } => {
                let series_id =
                    self.container(MediaKind::Series, None, &series, None, series_year)?;
                let season_title = if season == 0 {
                    "Épisodes spéciaux".to_string()
                } else {
                    format!("Saison {season}")
                };
                let season_id = self.container(
                    MediaKind::Season,
                    Some(series_id),
                    &season_title,
                    Some(season),
                    None,
                )?;
                Placement {
                    kind: MediaKind::Episode,
                    parent_id: Some(season_id),
                    sort_number: Some(episode),
                    title: title.unwrap_or_else(|| format!("Épisode {episode}")),
                    ..Default::default()
                }
            }
            Recognized::Track {
                artist,
                album,
                title,
                track,
                disc,
                year,
                duration_s,
            } => {
                let parent_id = match (album, artist) {
                    (Some(album), artist) => {
                        let artist = artist.unwrap_or_else(|| UNKNOWN_ARTIST.to_string());
                        let artist_id =
                            self.container(MediaKind::Artist, None, &artist, None, None)?;
                        Some(self.container(
                            MediaKind::Album,
                            Some(artist_id),
                            &album,
                            None,
                            year,
                        )?)
                    }
                    // morceau seul : sous son artiste, ou au premier niveau
                    (None, Some(artist)) => {
                        Some(self.container(MediaKind::Artist, None, &artist, None, None)?)
                    }
                    (None, None) => None,
                };
                let sort_number = track.map(|t| match disc {
                    // disque 2 et suivants : 201, 202... (le disque 1 garde 1, 2...)
                    Some(d) if d > 1 => i64::from(d) * 100 + i64::from(t),
                    _ => i64::from(t),
                });
                Placement {
                    kind: MediaKind::Track,
                    parent_id,
                    sort_number,
                    title,
                    year,
                    duration_s,
                }
            }
        })
    }

    /// Série, saison, artiste ou album : créé à la demande puis réutilisé.
    fn container(
        &self,
        kind: MediaKind,
        parent_id: Option<Id>,
        title: &str,
        sort_number: Option<i64>,
        year: Option<i32>,
    ) -> DomainResult<Id> {
        if let Some(id) = self
            .repo
            .find_container(kind, parent_id, title, sort_number)?
        {
            return Ok(id);
        }
        self.repo.insert_media(&NewMedia {
            kind: Some(kind),
            parent_id,
            title: title.to_string(),
            sort_number,
            year,
            match_status: Some(MatchStatus::Unmatched),
            ..Default::default()
        })
    }

    fn file_fields(&self, entry: &FileEntry, fingerprint: Option<String>) -> NewMedia {
        NewMedia {
            source_id: Some(self.source_id),
            uri: Some(entry.uri.clone()),
            parent_dir: Some(entry.parent_dir.clone()),
            size_bytes: Some(entry.size_bytes as i64),
            modified_at: entry.modified_at.clone(),
            fingerprint: fingerprint.or_else(|| self.source.fingerprint(entry)),
            match_status: Some(MatchStatus::Unmatched),
            ..Default::default()
        }
    }
}

impl Recognized {
    fn duration(&self) -> Option<i64> {
        match self {
            Recognized::Track { duration_s, .. } => *duration_s,
            _ => None,
        }
    }
}

/// Rangement d'un média reconnu.
#[derive(Debug, Clone, PartialEq)]
struct Placement {
    kind: MediaKind,
    parent_id: Option<Id>,
    sort_number: Option<i64>,
    title: String,
    year: Option<i32>,
    duration_s: Option<i64>,
}

impl Default for Placement {
    fn default() -> Self {
        Self {
            kind: MediaKind::Movie,
            parent_id: None,
            sort_number: None,
            title: String::new(),
            year: None,
            duration_s: None,
        }
    }
}

impl Placement {
    fn apply(self, m: &mut NewMedia) {
        m.kind = Some(self.kind);
        m.parent_id = self.parent_id;
        m.sort_number = self.sort_number;
        m.title = self.title;
        m.year = self.year;
        m.duration_s = self.duration_s.or(m.duration_s);
    }
}

/// Ce que le scan sait des albums tagués avant de traiter les fichiers.
struct Prepared {
    /// Tags déjà lus (dossiers à regrouper), par URI.
    tags: HashMap<String, AudioTags>,
    /// Artiste de chaque album : (dossier, album replié) → artiste.
    groups: HashMap<(String, String), String>,
    /// Dossiers d'album où au moins un morceau est nouveau ou modifié.
    regroup: HashSet<String>,
}

/// Même taille, même date, toujours disponible : rien à réécrire.
fn unchanged(m: &Media, e: &FileEntry) -> bool {
    m.size_bytes == Some(e.size_bytes as i64)
        && m.modified_at == e.modified_at
        && m.status == MediaStatus::Available
}

enum Outcome {
    Added,
    Updated,
    Moved(Id),
    Unchanged,
    Skipped,
}

fn now_iso() -> String {
    chrono::Utc::now().format("%Y-%m-%dT%H:%M:%SZ").to_string()
}

/// Erreur « source introuvable » pour l'appelant.
pub fn source_not_found() -> DomainError {
    DomainError::NotFound { entity: "source" }
}

#[cfg(test)]
mod tests;
