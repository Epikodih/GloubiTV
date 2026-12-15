//! Mode dégradé : partage lent, temporairement inaccessible ou supprimé.
//!
//! La médiathèque reste consultable : un listage qui échoue ou qui dépasse
//! le délai renvoie une erreur typée, le scan ne marque alors rien comme
//! disparu et la source passe `offline`.

use std::io;
use std::path::Path;
use std::sync::atomic::Ordering;
use std::sync::{mpsc, Arc};
use std::time::{Duration, Instant};

use epikodi_domain::ports::{FileSource, ListControl, Listing, SourceError};
use epikodi_domain::source::{AudioTags, FileEntry};

/// Erreur d'entrée/sortie → erreur de source compréhensible.
pub fn classify_io(e: &io::Error, path: &Path) -> SourceError {
    let p = path.display().to_string();
    match e.kind() {
        io::ErrorKind::NotFound => SourceError::NotFound(p),
        io::ErrorKind::PermissionDenied => SourceError::PermissionDenied(p),
        io::ErrorKind::TimedOut => SourceError::Timeout,
        _ => SourceError::Unreachable(format!("{p} : {e}")),
    }
}

/// Coupe un listage quand le partage ne répond plus : tant qu'il trouve de
/// nouveaux fichiers ou dossiers il continue (un gros NAS peut lister
/// pendant plusieurs minutes) ; sans aucune activité pendant `idle_timeout`,
/// le listage échoue en `Timeout` et le scan n'attend pas indéfiniment un NAS
/// figé (le travail continue en arrière-plan puis s'arrête de lui-même).
pub struct TimeoutSource {
    inner: Arc<dyn FileSource>,
    idle_timeout: Duration,
}

impl TimeoutSource {
    pub fn new(inner: Box<dyn FileSource>, idle_timeout: Duration) -> Self {
        Self {
            inner: Arc::from(inner),
            idle_timeout,
        }
    }

    fn watched(
        &self,
        ctl: &ListControl,
        f: impl FnOnce(&dyn FileSource, &ListControl) -> Result<Listing, SourceError> + Send + 'static,
    ) -> Result<Listing, SourceError> {
        let shared = Arc::new(ListControl::default());
        let (tx, rx) = mpsc::channel();
        let inner = Arc::clone(&self.inner);
        let worker = Arc::clone(&shared);
        std::thread::spawn(move || {
            let _ = tx.send(f(inner.as_ref(), &worker));
        });
        let tick =
            (self.idle_timeout / 10).clamp(Duration::from_millis(5), Duration::from_millis(250));
        let (mut files, mut dirs) = (0u64, 0u64);
        let mut sync = |ctl: &ListControl| {
            let f = shared.files.load(Ordering::Relaxed);
            let d = shared.dirs.load(Ordering::Relaxed);
            ctl.files.fetch_add(f - files, Ordering::Relaxed);
            ctl.dirs.fetch_add(d - dirs, Ordering::Relaxed);
            let moved = (f, d) != (files, dirs);
            (files, dirs) = (f, d);
            moved
        };
        let mut idle_since = Instant::now();
        loop {
            match rx.recv_timeout(tick) {
                Ok(result) => {
                    sync(ctl);
                    return result;
                }
                Err(mpsc::RecvTimeoutError::Disconnected) => {
                    return Err(SourceError::Unreachable("listage interrompu".into()))
                }
                Err(mpsc::RecvTimeoutError::Timeout) => {}
            }
            if ctl.cancelled() {
                shared.cancel.store(true, Ordering::Relaxed);
                return Err(SourceError::Cancelled);
            }
            if sync(ctl) {
                idle_since = Instant::now();
            } else if idle_since.elapsed() >= self.idle_timeout {
                shared.cancel.store(true, Ordering::Relaxed);
                return Err(SourceError::Timeout);
            }
        }
    }
}

impl FileSource for TimeoutSource {
    fn list(&self, ctl: &ListControl) -> Result<Listing, SourceError> {
        self.watched(ctl, |s, c| s.list(c))
    }

    fn list_dir(&self, dir_uri: &str, ctl: &ListControl) -> Result<Listing, SourceError> {
        let dir = dir_uri.to_string();
        self.watched(ctl, move |s, c| s.list_dir(&dir, c))
    }

    fn audio_tags(&self, entry: &FileEntry) -> Option<AudioTags> {
        self.inner.audio_tags(entry)
    }

    fn fingerprint(&self, entry: &FileEntry) -> Option<String> {
        self.inner.fingerprint(entry)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    struct Slow;
    impl FileSource for Slow {
        fn list(&self, _: &ListControl) -> Result<Listing, SourceError> {
            std::thread::sleep(Duration::from_millis(500));
            Ok(Listing::default())
        }
    }

    struct Fast;
    impl FileSource for Fast {
        fn list(&self, _: &ListControl) -> Result<Listing, SourceError> {
            Ok(vec![FileEntry::default()].into())
        }
    }

    /// Partage lent mais qui avance : un dossier toutes les 20 ms.
    struct Busy;
    impl FileSource for Busy {
        fn list(&self, ctl: &ListControl) -> Result<Listing, SourceError> {
            for _ in 0..15 {
                if ctl.cancelled() {
                    return Err(SourceError::Cancelled);
                }
                std::thread::sleep(Duration::from_millis(20));
                ctl.dirs.fetch_add(1, Ordering::Relaxed);
                ctl.files.fetch_add(2, Ordering::Relaxed);
            }
            Ok(Listing::default())
        }
    }

    #[test]
    fn partage_fige_coupe_au_delai() {
        let s = TimeoutSource::new(Box::new(Slow), Duration::from_millis(50));
        assert_eq!(s.list(&ListControl::default()), Err(SourceError::Timeout));
    }

    #[test]
    fn partage_lent_mais_actif_n_est_pas_coupe() {
        let s = TimeoutSource::new(Box::new(Busy), Duration::from_millis(100));
        let ctl = ListControl::default();
        assert!(
            s.list(&ctl).is_ok(),
            "300 ms au total, jamais 100 ms sans activité"
        );
        assert_eq!(
            ctl.files.load(Ordering::Relaxed),
            30,
            "progression remontée"
        );
    }

    #[test]
    fn annulation_pendant_le_listage() {
        let s = TimeoutSource::new(Box::new(Slow), Duration::from_secs(5));
        let ctl = ListControl::default();
        ctl.cancel.store(true, Ordering::Relaxed);
        assert_eq!(s.list(&ctl), Err(SourceError::Cancelled));
    }

    #[test]
    fn partage_rapide_inchange() {
        let s = TimeoutSource::new(Box::new(Fast), Duration::from_secs(5));
        assert_eq!(s.list(&ListControl::default()).unwrap().files.len(), 1);
    }

    #[test]
    fn erreurs_classees() {
        let p = Path::new("/x");
        assert!(matches!(
            classify_io(&io::Error::from(io::ErrorKind::NotFound), p),
            SourceError::NotFound(_)
        ));
        assert!(matches!(
            classify_io(&io::Error::from(io::ErrorKind::PermissionDenied), p),
            SourceError::PermissionDenied(_)
        ));
        assert!(matches!(
            classify_io(&io::Error::from(io::ErrorKind::ConnectionRefused), p),
            SourceError::Unreachable(_)
        ));
    }
}
