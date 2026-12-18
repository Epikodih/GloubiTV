//! Enrichissement automatique : affiche, résumé, casting, genres, note...
//!
//! - Un média `manual` n'est jamais écrasé.
//! - Fournisseur injoignable (hors connexion, limite de requêtes) : il est
//!   mis de côté pour le reste du passage, les autres continuent (MusicBrainz
//!   saturé ne bloque pas les films). Les médias qu'il devait traiter restent
//!   `unmatched` et seront retentés au prochain scan. Tous injoignables : on
//!   s'arrête sans rien casser.
//! - Les images sont téléchargées dans le cache local (consultable hors ligne).

use std::collections::HashSet;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};

use epikodi_domain::media::{MatchStatus, Media, MediaKind, MediaPatch};
use epikodi_domain::ports::{
    ImageCache, LibraryRepo, MediaRepo, MetadataCandidate, MetadataError, MetadataProvider,
    MetadataQuery, MetadataRecord,
};
use epikodi_domain::{DomainError, DomainResult, Id};

/// Bilan d'un passage d'enrichissement.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct EnrichReport {
    pub enriched: u64,
    pub not_found: u64,
    /// Au moins un fournisseur indisponible pendant le passage.
    pub offline: bool,
}

pub struct Enricher<'a, R: MediaRepo + LibraryRepo + ?Sized> {
    repo: &'a R,
    providers: &'a [Arc<dyn MetadataProvider>],
    images: &'a dyn ImageCache,
    cancel: Option<&'a AtomicBool>,
    /// Fournisseurs injoignables, mis de côté jusqu'à la fin du passage.
    down: Mutex<HashSet<String>>,
}

impl<'a, R: MediaRepo + LibraryRepo + ?Sized> Enricher<'a, R> {
    pub fn new(
        repo: &'a R,
        providers: &'a [Arc<dyn MetadataProvider>],
        images: &'a dyn ImageCache,
    ) -> Self {
        Self {
            repo,
            providers,
            images,
            cancel: None,
            down: Mutex::new(HashSet::new()),
        }
    }

    /// Arrêt entre deux médias quand le drapeau passe à vrai (scan annulé).
    pub fn with_cancel(mut self, cancel: &'a AtomicBool) -> Self {
        self.cancel = Some(cancel);
        self
    }

    /// Enrichit les médias non reconnus (films, séries, artistes, albums).
    pub fn enrich_unmatched(&self, limit: u32) -> DomainResult<EnrichReport> {
        let mut report = EnrichReport::default();
        for media in self.repo.unmatched(limit)? {
            if self.cancel.is_some_and(|c| c.load(Ordering::Relaxed)) {
                break;
            }
            match self.enrich(&media) {
                Ok(true) => report.enriched += 1,
                Ok(false) => report.not_found += 1,
                // Ses fournisseurs sont injoignables : il attendra le
                // prochain scan ; les autres médias continuent.
                Err(EnrichError::Offline(_)) => {
                    report.offline = true;
                    report.not_found += 1;
                    if self.all_down() {
                        tracing::info!("enrichissement interrompu : aucun fournisseur joignable");
                        break;
                    }
                }
                Err(EnrichError::Domain(e)) => return Err(e),
            }
        }
        Ok(report)
    }

    /// Enrichit un média ; `Ok(false)` si aucun résultat.
    pub fn enrich(&self, media: &Media) -> Result<bool, EnrichError> {
        if !media.match_status.allows_auto_enrichment() {
            return Ok(false);
        }
        let query = query_for(self.repo, media)?;
        // Dernière panne vue, si aucun fournisseur n'a pu répondre.
        let mut offline: Option<String> = None;
        let mut asked = false;
        for provider in self.providers.iter().filter(|p| p.supports(media.kind)) {
            if self.is_down(provider.name()) {
                offline.get_or_insert_with(|| format!("{} injoignable", provider.name()));
                continue;
            }
            let candidates = match provider.search(&query) {
                Ok(c) => c,
                Err(MetadataError::Unavailable(e)) => {
                    offline = Some(self.set_down(provider.name(), e));
                    continue;
                }
                Err(e) => {
                    tracing::debug!(provider = provider.name(), "recherche : {e}");
                    asked = true;
                    continue;
                }
            };
            asked = true;
            let Some(best) = best_candidate(&candidates, &query) else {
                continue;
            };
            let record = match provider.fetch(best.kind, &best.external_id) {
                Ok(r) => r,
                Err(MetadataError::Unavailable(e)) => {
                    offline = Some(self.set_down(provider.name(), e));
                    continue;
                }
                Err(_) => continue,
            };
            apply_record(
                self.repo,
                provider.as_ref(),
                self.images,
                media.id,
                record,
                MatchStatus::Auto,
            )?;
            return Ok(true);
        }
        match offline {
            // Personne n'a pu chercher : à retenter, pas « introuvable ».
            Some(e) if !asked => Err(EnrichError::Offline(e)),
            _ => Ok(false),
        }
    }

    fn is_down(&self, name: &str) -> bool {
        self.down.lock().is_ok_and(|d| d.contains(name))
    }

    /// Met [name] de côté jusqu'à la fin du passage ; renvoie la panne.
    fn set_down(&self, name: &str, e: String) -> String {
        tracing::info!(
            provider = name,
            "fournisseur injoignable, mis de côté : {e}"
        );
        if let Ok(mut d) = self.down.lock() {
            d.insert(name.to_string());
        }
        e
    }

    fn all_down(&self) -> bool {
        self.down
            .lock()
            .is_ok_and(|d| self.providers.iter().all(|p| d.contains(p.name())))
    }
}

#[derive(Debug)]
pub enum EnrichError {
    Offline(String),
    Domain(DomainError),
}

impl From<DomainError> for EnrichError {
    fn from(e: DomainError) -> Self {
        Self::Domain(e)
    }
}

/// Requête de recherche pour un média (l'artiste d'un album vient du parent).
pub fn query_for<R: MediaRepo + ?Sized>(repo: &R, media: &Media) -> DomainResult<MetadataQuery> {
    let artist = match (media.kind, media.parent_id) {
        (MediaKind::Album, Some(pid)) => repo.get_media(pid)?.map(|a| a.title),
        _ => None,
    };
    Ok(MetadataQuery {
        kind: Some(media.kind),
        title: media.title.clone(),
        year: media.year,
        artist,
        season: None,
        episode: None,
    })
}

/// Le premier résultat du bon type, en préférant la même année.
pub fn best_candidate<'c>(
    candidates: &'c [MetadataCandidate],
    q: &MetadataQuery,
) -> Option<&'c MetadataCandidate> {
    let same_kind = |c: &&MetadataCandidate| q.kind.is_none_or(|k| c.kind == k);
    candidates
        .iter()
        .filter(same_kind)
        .find(|c| q.year.is_some() && c.year == q.year)
        .or_else(|| candidates.iter().find(same_kind))
}

/// Écrit une fiche dans la base (et l'affiche dans le cache).
pub fn apply_record<R: MediaRepo + LibraryRepo + ?Sized>(
    repo: &R,
    provider: &dyn MetadataProvider,
    images: &dyn ImageCache,
    media_id: Id,
    record: MetadataRecord,
    status: MatchStatus,
) -> DomainResult<()> {
    let poster_path =
        record
            .poster_url
            .as_deref()
            .and_then(|url| match provider.fetch_image(url) {
                Ok(bytes) => images
                    .store(&format!("{}-{media_id}-poster", provider.name()), &bytes)
                    .map_err(|e| tracing::warn!("image non enregistrée : {e}"))
                    .ok(),
                Err(e) => {
                    tracing::debug!("image non téléchargée : {e}");
                    None
                }
            });
    let patch = MediaPatch {
        title: record.title.filter(|t| !t.trim().is_empty()),
        year: record.year.map(Some),
        age_rating: record.age_rating.map(Some),
        duration_s: record.duration_s.map(Some),
        poster_path: poster_path.map(Some),
        match_status: Some(status),
        ..Default::default()
    };
    let mut details = record.details;
    details.provider = Some(provider.name().to_string());
    // Champs et fiche écrits ensemble (jamais l'un sans l'autre).
    repo.atomically(&mut || {
        repo.patch_media(media_id, &patch)?;
        repo.set_details(media_id, &details)
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use epikodi_domain::media::MediaDetails;
    use epikodi_storage::{cache::FsImageCache, insert_test_media, Store};
    use std::sync::atomic::{AtomicBool, Ordering};

    struct Fake {
        offline: AtomicBool,
    }

    impl MetadataProvider for Fake {
        fn name(&self) -> &str {
            "fake"
        }
        fn supports(&self, kind: MediaKind) -> bool {
            kind == MediaKind::Movie
        }
        fn search(&self, q: &MetadataQuery) -> Result<Vec<MetadataCandidate>, MetadataError> {
            if self.offline.load(Ordering::SeqCst) {
                return Err(MetadataError::Unavailable("pas de réseau".into()));
            }
            if q.title.to_lowercase().contains("sintel") {
                Ok(vec![
                    MetadataCandidate {
                        provider: "fake".into(),
                        external_id: "1".into(),
                        kind: MediaKind::Movie,
                        title: "Sintel (remake)".into(),
                        year: Some(2030),
                        overview: None,
                        poster_url: None,
                    },
                    MetadataCandidate {
                        provider: "fake".into(),
                        external_id: "2".into(),
                        kind: MediaKind::Movie,
                        title: "Sintel".into(),
                        year: Some(2010),
                        overview: None,
                        poster_url: None,
                    },
                ])
            } else {
                Ok(vec![])
            }
        }
        fn fetch(&self, _: MediaKind, id: &str) -> Result<MetadataRecord, MetadataError> {
            Ok(MetadataRecord {
                title: Some(
                    if id == "2" {
                        "Sintel"
                    } else {
                        "Sintel (remake)"
                    }
                    .into(),
                ),
                year: Some(if id == "2" { 2010 } else { 2030 }),
                age_rating: Some(10),
                duration_s: Some(888),
                poster_url: Some("http://img/sintel.jpg".into()),
                details: MediaDetails {
                    overview: Some("Une jeune fille et un dragon.".into()),
                    genres: vec!["Animation".into()],
                    ..Default::default()
                },
            })
        }
        fn fetch_image(&self, _: &str) -> Result<Vec<u8>, MetadataError> {
            Ok(vec![0xFF, 0xD8, 0xFF])
        }
    }

    fn setup() -> (Store, tempfile::TempDir, Vec<Arc<dyn MetadataProvider>>) {
        let store = Store::in_memory();
        let providers: Vec<Arc<dyn MetadataProvider>> = vec![Arc::new(Fake {
            offline: AtomicBool::new(false),
        })];
        (store, tempfile::tempdir().unwrap(), providers)
    }

    #[test]
    fn enrichit_avec_le_resultat_de_la_bonne_annee() {
        let (store, dir, providers) = setup();
        let cache = FsImageCache::new(dir.path());
        let id = insert_test_media(&store, None, MediaKind::Movie, "sintel", None);
        store
            .patch_media(
                id,
                &MediaPatch {
                    year: Some(Some(2010)),
                    match_status: Some(MatchStatus::Unmatched),
                    ..Default::default()
                },
            )
            .unwrap();
        let r = Enricher::new(&store, &providers, &cache)
            .enrich_unmatched(10)
            .unwrap();
        assert_eq!(r.enriched, 1);
        let m = store.get_media(id).unwrap().unwrap();
        assert_eq!(m.title, "Sintel");
        assert_eq!(m.year, Some(2010));
        assert_eq!(m.age_rating, Some(10));
        assert_eq!(m.match_status, MatchStatus::Auto);
        assert!(m.poster_path.is_some(), "affiche dans le cache");
        let d = store.get_details(id).unwrap().unwrap();
        assert_eq!(d.provider.as_deref(), Some("fake"));
        assert_eq!(d.genres, ["Animation"]);
    }

    #[test]
    fn manuel_jamais_ecrase() {
        let (store, dir, providers) = setup();
        let cache = FsImageCache::new(dir.path());
        let id = insert_test_media(&store, None, MediaKind::Movie, "Sintel ma version", None);
        store
            .patch_media(
                id,
                &MediaPatch {
                    match_status: Some(MatchStatus::Manual),
                    ..Default::default()
                },
            )
            .unwrap();
        let m = store.get_media(id).unwrap().unwrap();
        assert!(!Enricher::new(&store, &providers, &cache)
            .enrich(&m)
            .unwrap());
        assert_eq!(
            store.get_media(id).unwrap().unwrap().title,
            "Sintel ma version"
        );
    }

    /// Fournisseur toujours injoignable (MusicBrainz saturé : HTTP 503).
    struct Down {
        kind: MediaKind,
        calls: std::sync::atomic::AtomicU32,
    }

    impl MetadataProvider for Down {
        fn name(&self) -> &str {
            "down"
        }
        fn supports(&self, kind: MediaKind) -> bool {
            kind == self.kind
        }
        fn search(&self, _: &MetadataQuery) -> Result<Vec<MetadataCandidate>, MetadataError> {
            self.calls.fetch_add(1, Ordering::SeqCst);
            Err(MetadataError::Unavailable("HTTP 503".into()))
        }
        fn fetch(&self, _: MediaKind, _: &str) -> Result<MetadataRecord, MetadataError> {
            Err(MetadataError::Unavailable("HTTP 503".into()))
        }
        fn fetch_image(&self, _: &str) -> Result<Vec<u8>, MetadataError> {
            Err(MetadataError::Unavailable("HTTP 503".into()))
        }
    }

    fn unmatched(store: &Store, kind: MediaKind, title: &str) -> Id {
        let id = insert_test_media(store, None, kind, title, None);
        store
            .patch_media(
                id,
                &MediaPatch {
                    match_status: Some(MatchStatus::Unmatched),
                    ..Default::default()
                },
            )
            .unwrap();
        id
    }

    #[test]
    fn un_fournisseur_sature_ne_bloque_pas_les_autres() {
        let store = Store::in_memory();
        let dir = tempfile::tempdir().unwrap();
        let cache = FsImageCache::new(dir.path());
        let down = Arc::new(Down {
            kind: MediaKind::Artist,
            calls: Default::default(),
        });
        let providers: Vec<Arc<dyn MetadataProvider>> = vec![
            down.clone(),
            Arc::new(Fake {
                offline: AtomicBool::new(false),
            }),
        ];
        // Les artistes passent en premier : avant, le 503 arrêtait tout.
        let a1 = unmatched(&store, MediaKind::Artist, "Artiste 1");
        unmatched(&store, MediaKind::Artist, "Artiste 2");
        let film = unmatched(&store, MediaKind::Movie, "sintel");
        let r = Enricher::new(&store, &providers, &cache)
            .enrich_unmatched(10)
            .unwrap();
        assert_eq!(r.enriched, 1, "le film est reconnu quand même");
        assert!(r.offline);
        assert_eq!(
            store.get_media(film).unwrap().unwrap().match_status,
            MatchStatus::Auto
        );
        assert_eq!(
            down.calls.load(Ordering::SeqCst),
            1,
            "injoignable : plus sollicité pendant ce passage"
        );
        assert_eq!(
            store.get_media(a1).unwrap().unwrap().match_status,
            MatchStatus::Unmatched,
            "retenté au prochain scan"
        );
    }

    #[test]
    fn le_suivant_prend_le_relais_pour_le_meme_media() {
        let store = Store::in_memory();
        let dir = tempfile::tempdir().unwrap();
        let cache = FsImageCache::new(dir.path());
        // TMDB injoignable, OMDb (extension) répond.
        let providers: Vec<Arc<dyn MetadataProvider>> = vec![
            Arc::new(Down {
                kind: MediaKind::Movie,
                calls: Default::default(),
            }),
            Arc::new(Fake {
                offline: AtomicBool::new(false),
            }),
        ];
        let film = unmatched(&store, MediaKind::Movie, "sintel");
        let r = Enricher::new(&store, &providers, &cache)
            .enrich_unmatched(10)
            .unwrap();
        assert_eq!(r.enriched, 1);
        assert_eq!(
            store.get_media(film).unwrap().unwrap().match_status,
            MatchStatus::Auto
        );
    }

    #[test]
    fn hors_connexion_rien_ne_casse() {
        let store = Store::in_memory();
        let dir = tempfile::tempdir().unwrap();
        let cache = FsImageCache::new(dir.path());
        let providers: Vec<Arc<dyn MetadataProvider>> = vec![Arc::new(Fake {
            offline: AtomicBool::new(true),
        })];
        let id = insert_test_media(&store, None, MediaKind::Movie, "Sintel", None);
        store
            .patch_media(
                id,
                &MediaPatch {
                    match_status: Some(MatchStatus::Unmatched),
                    ..Default::default()
                },
            )
            .unwrap();
        let r = Enricher::new(&store, &providers, &cache)
            .enrich_unmatched(10)
            .unwrap();
        assert!(r.offline);
        assert_eq!(r.enriched, 0);
        assert_eq!(
            store.get_media(id).unwrap().unwrap().match_status,
            MatchStatus::Unmatched
        );
    }
}
