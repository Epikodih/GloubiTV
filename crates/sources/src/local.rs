//! Dossier local de la machine (`file:///...`).

use std::fs;
use std::io::Read;
use std::path::{Path, PathBuf};

use sha2::{Digest, Sha256};

use std::sync::atomic::Ordering;

use epikodi_domain::ports::{FileSource, ListControl, Listing, SourceError};
use epikodi_domain::source::{media_extension, AudioTags, FileEntry};

use crate::degraded::classify_io;

/// Profondeur maximale parcourue (évite les boucles de liens).
const MAX_DEPTH: usize = 12;
/// Octets lus pour l'empreinte d'un fichier.
const FINGERPRINT_BYTES: usize = 64 * 1024;

/// Parcourt un dossier. `root_uri` est le préfixe des URI produites : il
/// permet de réutiliser ce code pour un partage monté (SMB).
pub struct LocalSource {
    root: PathBuf,
    root_uri: String,
}

/// Décode les `%XX` d'une URI `file://` (`Mes%20films` → `Mes films`).
/// Les apps construisent parfois l'adresse d'un dossier en l'encodant
/// (`Uri.file` en Dart) : sans ce décodage, un dossier avec des espaces ou
/// des accents restait introuvable. Les autres URI sont rendues telles
/// quelles.
pub fn normalize_file_uri(uri: &str) -> String {
    if !uri
        .get(..7)
        .is_some_and(|p| p.eq_ignore_ascii_case("file://"))
        || !uri.contains('%')
    {
        return uri.to_string();
    }
    let bytes = uri.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        let hex = |b: u8| (b as char).to_digit(16);
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let (Some(h), Some(l)) = (hex(bytes[i + 1]), hex(bytes[i + 2])) {
                out.push((h * 16 + l) as u8);
                i += 3;
                continue;
            }
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8(out).unwrap_or_else(|_| uri.to_string())
}

/// `file:///home/x` → `/home/x` ; `file:///C:/x` → `C:/x` (`%20` décodés).
pub fn path_from_file_uri(uri: &str) -> Option<PathBuf> {
    let uri = &normalize_file_uri(uri);
    let rest = uri
        .get(7..)
        .filter(|_| uri[..7].eq_ignore_ascii_case("file://"))?;
    let rest = rest.strip_prefix("localhost").unwrap_or(rest);
    let bytes = rest.as_bytes();
    // « /C:/... » sous Windows
    if bytes.len() >= 3 && bytes[0] == b'/' && bytes[2] == b':' {
        return Some(PathBuf::from(&rest[1..]));
    }
    (!rest.is_empty()).then(|| PathBuf::from(rest))
}

/// Chemin → `file:///...` (séparateurs `/`).
pub fn file_uri(path: &Path) -> String {
    let s = path.to_string_lossy().replace('\\', "/");
    if s.starts_with('/') {
        format!("file://{s}")
    } else {
        format!("file:///{s}")
    }
}

impl LocalSource {
    pub fn from_uri(uri: &str) -> Result<Self, SourceError> {
        let uri = normalize_file_uri(uri);
        let root =
            path_from_file_uri(&uri).ok_or_else(|| SourceError::NotFound(uri.to_string()))?;
        Ok(Self::new(root, uri.trim_end_matches('/').to_string()))
    }

    pub fn new(root: PathBuf, root_uri: String) -> Self {
        Self {
            root,
            root_uri: root_uri.trim_end_matches('/').to_string(),
        }
    }

    fn uri_for(&self, rel: &str) -> String {
        if rel.is_empty() {
            self.root_uri.clone()
        } else {
            format!("{}/{rel}", self.root_uri)
        }
    }

    /// Chemin réel d'une entrée (refuse de sortir de la racine).
    fn path_of(&self, entry: &FileEntry) -> Option<PathBuf> {
        let rel = Path::new(&entry.relative_path);
        rel.components()
            .all(|c| matches!(c, std::path::Component::Normal(_)))
            .then(|| self.root.join(rel))
    }

    fn walk(
        &self,
        dir: &Path,
        rel: &str,
        depth: usize,
        ctl: &ListControl,
        out: &mut Listing,
    ) -> Result<(), SourceError> {
        if ctl.cancelled() {
            return Err(SourceError::Cancelled);
        }
        let read = match fs::read_dir(dir) {
            Ok(r) => r,
            // Un sous-dossier illisible n'arrête pas le scan, mais ses
            // fichiers ne doivent pas passer pour disparus.
            Err(e) if depth > 0 => {
                tracing::warn!(dir = %dir.display(), "dossier illisible : {e}");
                out.unreadable.push(self.uri_for(rel));
                return Ok(());
            }
            Err(e) => return Err(classify_io(&e, dir)),
        };
        ctl.dirs.fetch_add(1, Ordering::Relaxed);
        for item in read {
            let Ok(item) = item else {
                // entrée illisible : on ne sait pas laquelle, tout le dossier
                // est protégé
                out.unreadable.push(self.uri_for(rel));
                continue;
            };
            let name = item.file_name().to_string_lossy().into_owned();
            if name.starts_with('.') {
                continue;
            }
            let child_rel = if rel.is_empty() {
                name.clone()
            } else {
                format!("{rel}/{name}")
            };
            let Ok(meta) = item.metadata() else {
                out.unreadable.push(self.uri_for(&child_rel));
                continue;
            };
            if meta.is_dir() {
                if depth < MAX_DEPTH {
                    self.walk(&item.path(), &child_rel, depth + 1, ctl, out)?;
                }
            } else if meta.is_file() && media_extension(&name).is_some() {
                ctl.files.fetch_add(1, Ordering::Relaxed);
                out.files.push(FileEntry {
                    uri: self.uri_for(&child_rel),
                    relative_path: child_rel,
                    parent_dir: self.uri_for(rel),
                    size_bytes: meta.len(),
                    modified_at: meta.modified().ok().map(|t| {
                        chrono::DateTime::<chrono::Utc>::from(t)
                            .format("%Y-%m-%dT%H:%M:%SZ")
                            .to_string()
                    }),
                });
            }
        }
        Ok(())
    }
}

impl FileSource for LocalSource {
    fn list(&self, ctl: &ListControl) -> Result<Listing, SourceError> {
        if !self.root.is_dir() {
            return Err(SourceError::NotFound(self.root.display().to_string()));
        }
        let mut out = Listing::default();
        self.walk(&self.root, "", 0, ctl, &mut out)?;
        out.files
            .sort_by(|a, b| a.relative_path.cmp(&b.relative_path));
        Ok(out)
    }

    fn list_dir(&self, dir_uri: &str, ctl: &ListControl) -> Result<Listing, SourceError> {
        let rel = dir_uri
            .strip_prefix(&self.root_uri)
            .map(|r| r.trim_start_matches('/').to_string())
            .ok_or_else(|| SourceError::NotFound(dir_uri.to_string()))?;
        let mut out = Listing::default();
        let dir = self.root.join(&rel);
        if !dir.is_dir() {
            return Ok(out); // dossier supprimé : ses fichiers seront « missing »
        }
        self.walk(&dir, &rel, MAX_DEPTH, ctl, &mut out)?; // pas de sous-dossiers
        Ok(out)
    }

    fn audio_tags(&self, entry: &FileEntry) -> Option<AudioTags> {
        use lofty::file::{AudioFile, TaggedFileExt};
        use lofty::tag::Accessor;

        let ext = media_extension(&entry.relative_path)?;
        if !epikodi_domain::source::AUDIO_EXTENSIONS.contains(&ext.as_str()) {
            return None;
        }
        let path = self.path_of(entry)?;
        let tagged = match lofty::read_from_path(&path) {
            Ok(t) => t,
            // lofty refuse tout le fichier pour un tag mal formé (ex. date
            // « 20200409 ») : durée sans les tags, et tags ID3v2 lus à la
            // main, en tolérant ce qui ne se lit pas.
            Err(_) => return fallback_tags(&path),
        };
        let duration = tagged.properties().duration().as_secs();
        let tag = tagged.primary_tag().or_else(|| tagged.first_tag());
        Some(AudioTags {
            title: tag.and_then(|t| t.title().map(|s| s.into_owned())),
            artist: tag.and_then(|t| t.artist().map(|s| s.into_owned())),
            album_artist: tag
                .and_then(|t| t.get_string(&lofty::tag::ItemKey::AlbumArtist))
                .map(str::to_string),
            album: tag.and_then(|t| t.album().map(|s| s.into_owned())),
            track_number: tag.and_then(|t| t.track()),
            disc_number: tag.and_then(|t| t.disk()),
            year: tag.and_then(|t| t.year()).map(|y| y as i32),
            duration_s: (duration > 0).then_some(duration as i64),
        })
    }

    /// Taille + SHA-256 des 64 premiers Kio : retrouve un fichier déplacé ou
    /// renommé sans tout relire.
    fn fingerprint(&self, entry: &FileEntry) -> Option<String> {
        let mut f = fs::File::open(self.path_of(entry)?).ok()?;
        let mut buf = vec![0u8; FINGERPRINT_BYTES];
        let mut n = 0;
        while n < buf.len() {
            match f.read(&mut buf[n..]) {
                Ok(0) => break,
                Ok(k) => n += k,
                Err(_) => return None,
            }
        }
        let hash = Sha256::digest(&buf[..n]);
        let hex: String = hash.iter().take(12).map(|b| format!("{b:02x}")).collect();
        Some(format!("{}-{hex}", entry.size_bytes))
    }
}

/// Tags d'un fichier que lofty refuse : durée lue sans les tags, et
/// cadres texte ID3v2 lus par [`read_id3v2_text`].
fn fallback_tags(path: &Path) -> Option<AudioTags> {
    use lofty::config::ParseOptions;
    use lofty::file::AudioFile;

    let duration = lofty::probe::Probe::open(path)
        .ok()
        .map(|p| p.options(ParseOptions::new().read_tags(false)))
        .and_then(|p| p.read().ok())
        .map(|t| t.properties().duration().as_secs())
        .filter(|d| *d > 0);
    let mut head = vec![0u8; 10];
    let mut f = fs::File::open(path).ok()?;
    f.read_exact(&mut head).ok()?;
    let frames = if &head[..3] == b"ID3" {
        let size = synchsafe(&head[6..10]) as usize;
        let mut body = vec![0u8; size.min(4 << 20)];
        let n = f.read(&mut body).ok()?;
        body.truncate(n);
        head.extend_from_slice(&body);
        read_id3v2_text(&head)
    } else {
        Default::default()
    };
    let get = |id: &str| frames.get(id).cloned().filter(|s| !s.is_empty());
    let number = |id: &str| -> Option<u32> { get(id)?.split('/').next()?.trim().parse().ok() };
    Some(AudioTags {
        title: get("TIT2"),
        artist: get("TPE1"),
        album_artist: get("TPE2"),
        album: get("TALB"),
        track_number: number("TRCK"),
        disc_number: number("TPOS"),
        year: get("TDRC")
            .or_else(|| get("TYER"))
            .and_then(|y| y.get(..4).and_then(|y| y.parse().ok())),
        duration_s: duration.map(|d| d as i64),
    })
}

fn synchsafe(b: &[u8]) -> u32 {
    b.iter().fold(0, |acc, x| (acc << 7) | u32::from(x & 0x7f))
}

/// Cadres texte (`T...`) d'un tag ID3v2.3 / 2.4 : identifiant → texte.
/// `data` commence par l'en-tête `ID3`. Ce qui est mal formé est ignoré.
pub fn read_id3v2_text(data: &[u8]) -> std::collections::HashMap<String, String> {
    let mut out = std::collections::HashMap::new();
    if data.len() < 10 || &data[..3] != b"ID3" {
        return out;
    }
    let version = data[3];
    if version != 3 && version != 4 {
        return out;
    }
    let flags = data[5];
    let end = (10 + synchsafe(&data[6..10]) as usize).min(data.len());
    let mut pos = 10;
    // En-tête étendu : sauté.
    if flags & 0x40 != 0 && pos + 4 <= end {
        let ext = if version == 4 {
            synchsafe(&data[pos..pos + 4]) as usize
        } else {
            u32::from_be_bytes([data[pos], data[pos + 1], data[pos + 2], data[pos + 3]]) as usize
                + 4
        };
        pos += ext;
    }
    while pos + 10 <= end {
        let id = &data[pos..pos + 4];
        if id[0] == 0 {
            break; // remplissage
        }
        let raw = &data[pos + 4..pos + 8];
        let size = if version == 4 {
            synchsafe(raw) as usize
        } else {
            u32::from_be_bytes([raw[0], raw[1], raw[2], raw[3]]) as usize
        };
        let start = pos + 10;
        let stop = start.saturating_add(size);
        if stop > end {
            break;
        }
        if id[0] == b'T' && id != b"TXXX" && size > 1 {
            if let (Ok(name), Some(text)) = (
                std::str::from_utf8(id),
                decode_text(data[start], &data[start + 1..stop]),
            ) {
                out.insert(name.to_string(), text);
            }
        }
        pos = stop;
    }
    out
}

/// Texte d'un cadre ID3 selon son encodage (0 latin-1, 1 UTF-16 avec BOM,
/// 2 UTF-16 BE, 3 UTF-8). Plusieurs valeurs : la première.
fn decode_text(encoding: u8, bytes: &[u8]) -> Option<String> {
    let text = match encoding {
        0 => bytes.iter().map(|&b| char::from(b)).collect(),
        3 => String::from_utf8_lossy(bytes).into_owned(),
        1 | 2 => {
            let (be, body) = match bytes {
                [0xFE, 0xFF, rest @ ..] => (true, rest),
                [0xFF, 0xFE, rest @ ..] => (false, rest),
                _ => (encoding == 2, bytes),
            };
            let units: Vec<u16> = body
                .as_chunks::<2>()
                .0
                .iter()
                .map(|&c| {
                    if be {
                        u16::from_be_bytes(c)
                    } else {
                        u16::from_le_bytes(c)
                    }
                })
                .collect();
            String::from_utf16_lossy(&units)
        }
        _ => return None,
    };
    let first = text.split('\0').next().unwrap_or("").trim().to_string();
    Some(first)
}

#[cfg(test)]
mod tests {

    /// Tag ID3v2.4 comme celui de « 56 Nights » : date « 20200409 » que
    /// lofty refuse ; le reste doit se lire.
    fn id3_tag(frames: &[(&str, &str)]) -> Vec<u8> {
        let mut body = Vec::new();
        for (id, text) in frames {
            let size = text.len() + 1;
            body.extend_from_slice(id.as_bytes());
            body.extend_from_slice(&[0, 0, (size >> 7) as u8, (size & 0x7f) as u8]);
            body.extend_from_slice(&[0, 0, 3]); // drapeaux, UTF-8
            body.extend_from_slice(text.as_bytes());
        }
        body.extend_from_slice(&[0; 16]); // remplissage
        let n = body.len();
        let mut out = b"ID3\x04\x00\x00".to_vec();
        out.extend_from_slice(&[0, 0, (n >> 7) as u8, (n & 0x7f) as u8]);
        out.extend(body);
        out
    }

    #[test]
    fn tags_id3_lus_malgre_une_date_mal_formee() {
        let tag = id3_tag(&[
            ("TIT2", "56 Nights"),
            ("TALB", "56 Nights"),
            ("TPE1", "Future"),
            ("TDRC", "20200409"),
            ("TRCK", "3/7"),
        ]);
        let d = tempfile::tempdir().unwrap();
        let file = d.path().join("56 Nights.mp3");
        let mut bytes = tag.clone();
        bytes.extend_from_slice(&[0xFF; 64]); // pas d'audio valide
        fs::write(&file, bytes).unwrap();

        let frames = read_id3v2_text(&tag);
        assert_eq!(frames["TPE1"], "Future");
        let tags = fallback_tags(&file).unwrap();
        assert_eq!(tags.album.as_deref(), Some("56 Nights"));
        assert_eq!(tags.artist.as_deref(), Some("Future"));
        assert_eq!(tags.title.as_deref(), Some("56 Nights"));
        assert_eq!(tags.track_number, Some(3));
        assert_eq!(tags.year, Some(2020));

        // Et par la source, comme au scan : lofty échoue, les tags restent.
        let src = LocalSource::new(d.path().to_path_buf(), "file:///tags".into());
        let entry = src
            .list(&ListControl::default())
            .unwrap()
            .files
            .into_iter()
            .find(|e| e.relative_path.ends_with(".mp3"))
            .unwrap();
        let tags = src.audio_tags(&entry).unwrap();
        assert_eq!(tags.artist.as_deref(), Some("Future"));
    }

    use super::*;

    fn tree() -> tempfile::TempDir {
        let d = tempfile::tempdir().unwrap();
        let p = d.path();
        fs::create_dir_all(p.join("Films")).unwrap();
        fs::create_dir_all(p.join("Séries/Série Démo/Saison 1")).unwrap();
        fs::create_dir_all(p.join(".cache")).unwrap();
        fs::write(p.join("Films/Sintel (2010).mkv"), b"video-sintel").unwrap();
        fs::write(p.join("Films/Sintel (2010).srt"), b"1").unwrap();
        fs::write(p.join("Séries/Série Démo/Saison 1/S01E01.mkv"), b"ep1").unwrap();
        fs::write(p.join(".cache/x.mkv"), b"cache").unwrap();
        d
    }

    #[test]
    fn liste_les_medias_seulement() {
        let d = tree();
        let src = LocalSource::from_uri(&file_uri(d.path())).unwrap();
        let files = src.list(&ListControl::default()).unwrap().files;
        let rel: Vec<_> = files.iter().map(|f| f.relative_path.as_str()).collect();
        assert_eq!(
            rel,
            [
                "Films/Sintel (2010).mkv",
                "Séries/Série Démo/Saison 1/S01E01.mkv"
            ]
        );
        let f = &files[0];
        assert!(f.uri.starts_with("file://") && f.uri.ends_with("Films/Sintel (2010).mkv"));
        assert!(f.parent_dir.ends_with("/Films"));
        assert_eq!(f.size_bytes, 12);
        assert!(f.modified_at.as_deref().unwrap().ends_with('Z'));
    }

    #[test]
    fn scan_cible_d_un_dossier() {
        let d = tree();
        let src = LocalSource::from_uri(&file_uri(d.path())).unwrap();
        let films = format!("{}/Films", file_uri(d.path()));
        assert_eq!(
            src.list_dir(&films, &ListControl::default())
                .unwrap()
                .files
                .len(),
            1
        );
        let gone = format!("{}/Supprimé", file_uri(d.path()));
        assert!(src
            .list_dir(&gone, &ListControl::default())
            .unwrap()
            .files
            .is_empty());
    }

    #[test]
    fn dossier_racine_absent() {
        let src = LocalSource::from_uri("file:///n/existe/pas").unwrap();
        assert!(matches!(
            src.list(&ListControl::default()),
            Err(SourceError::NotFound(_))
        ));
    }

    #[test]
    fn empreinte_suit_le_contenu_pas_le_nom() {
        let d = tree();
        let src = LocalSource::from_uri(&file_uri(d.path())).unwrap();
        let files = src.list(&ListControl::default()).unwrap().files;
        let fp = src.fingerprint(&files[0]).unwrap();
        fs::rename(
            d.path().join("Films/Sintel (2010).mkv"),
            d.path().join("Films/renomme.mkv"),
        )
        .unwrap();
        let moved = src
            .list(&ListControl::default())
            .unwrap()
            .files
            .into_iter()
            .find(|f| f.relative_path.ends_with("renomme.mkv"))
            .unwrap();
        assert_eq!(src.fingerprint(&moved).unwrap(), fp);
        assert_ne!(src.fingerprint(&files[1]), Some(fp));
    }

    #[test]
    fn listage_compte_et_s_annule() {
        let d = tree();
        let src = LocalSource::from_uri(&file_uri(d.path())).unwrap();
        let ctl = ListControl::default();
        src.list(&ctl).unwrap();
        assert_eq!(ctl.files.load(Ordering::Relaxed), 2);
        assert!(ctl.dirs.load(Ordering::Relaxed) >= 4);
        ctl.cancel.store(true, Ordering::Relaxed);
        assert_eq!(src.list(&ctl), Err(SourceError::Cancelled));
    }

    #[test]
    fn uri_fichier() {
        assert_eq!(
            path_from_file_uri("file:///home/x").unwrap(),
            PathBuf::from("/home/x")
        );
        assert_eq!(
            path_from_file_uri("file:///C:/Films").unwrap(),
            PathBuf::from("C:/Films")
        );
        assert_eq!(
            path_from_file_uri("file:///C:/Mes%20films%20(2013)/%C3%89t%C3%A9").unwrap(),
            PathBuf::from("C:/Mes films (2013)/Été")
        );
        assert_eq!(
            normalize_file_uri("file:///C:/Mes%20films"),
            "file:///C:/Mes films"
        );
        assert_eq!(normalize_file_uri("smb://nas/a%20b"), "smb://nas/a%20b");
        assert_eq!(normalize_file_uri("file:///C:/100%"), "file:///C:/100%");
        assert_eq!(
            path_from_file_uri("file:///C:/Films").unwrap(),
            PathBuf::from("C:/Films")
        );
        assert!(path_from_file_uri("smb://nas/x").is_none());
        assert_eq!(file_uri(Path::new("/a/b")), "file:///a/b");
    }
}
