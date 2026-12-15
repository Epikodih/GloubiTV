use super::*;
use epikodi_domain::source::AudioTags;
use std::sync::Mutex;

use epikodi_domain::media::MediaQuery;
use epikodi_domain::parental::Visibility;
use epikodi_domain::ports::{Listing, MediaRepo, NewSource, SourceRepo};
use epikodi_domain::source::Protocol;
use epikodi_storage::Store;

/// Fausse source : une liste de fichiers modifiable entre deux scans.
struct FakeSource {
    files: Mutex<Result<Listing, SourceError>>,
    /// Empreinte imposée (contenu identique sous un autre nom).
    fingerprints: Mutex<HashMap<String, String>>,
    /// Tags audio, par chemin.
    tags: Mutex<HashMap<String, AudioTags>>,
}

impl FakeSource {
    fn new(paths: &[&str]) -> Self {
        let s = Self {
            files: Mutex::new(Ok(Listing::default())),
            fingerprints: Mutex::new(HashMap::new()),
            tags: Mutex::new(HashMap::new()),
        };
        s.set(paths);
        s
    }

    fn set(&self, paths: &[&str]) {
        self.set_entries(
            paths
                .iter()
                .map(|p| entry(p, 1000, "2026-01-01T00:00:00Z"))
                .collect(),
        );
    }

    fn set_entries(&self, e: Vec<FileEntry>) {
        *self.files.lock().unwrap() = Ok(e.into());
    }

    fn set_unreadable(&self, dirs: &[&str]) {
        if let Ok(l) = self.files.lock().unwrap().as_mut() {
            l.unreadable = dirs.iter().map(|d| format!("file:///media/{d}")).collect();
        }
    }

    fn same_content(&self, path: &str, fp: &str) {
        self.fingerprints
            .lock()
            .unwrap()
            .insert(format!("file:///media/{path}"), fp.into());
    }

    fn tag(&self, path: &str, artist: &str, album: &str) {
        self.tags.lock().unwrap().insert(
            format!("file:///media/{path}"),
            AudioTags {
                title: Some(path.rsplit('/').next().unwrap().into()),
                artist: Some(artist.into()),
                album: Some(album.into()),
                ..Default::default()
            },
        );
    }

    fn fail(&self, e: SourceError) {
        *self.files.lock().unwrap() = Err(e);
    }
}

fn entry(path: &str, size: u64, modified: &str) -> FileEntry {
    let parent = path.rsplit_once('/').map_or("", |(d, _)| d);
    FileEntry {
        uri: format!("file:///media/{path}"),
        relative_path: path.into(),
        parent_dir: format!("file:///media/{parent}"),
        size_bytes: size,
        modified_at: Some(modified.into()),
    }
}

impl FileSource for FakeSource {
    fn list(&self, _: &ListControl) -> Result<Listing, SourceError> {
        self.files.lock().unwrap().clone()
    }

    fn audio_tags(&self, entry: &FileEntry) -> Option<AudioTags> {
        self.tags.lock().unwrap().get(&entry.uri).cloned()
    }

    fn fingerprint(&self, entry: &FileEntry) -> Option<String> {
        self.fingerprints
            .lock()
            .unwrap()
            .get(&entry.uri)
            .cloned()
            .or_else(|| Some(format!("{}:{}", entry.size_bytes, entry.relative_path)))
    }
}

fn setup() -> (Store, Id) {
    let store = Store::in_memory();
    let src = store
        .create_source(&NewSource {
            name: "Démo".into(),
            protocol: Protocol::Local,
            uri: "file:///media".into(),
            credentials: None,
        })
        .unwrap();
    (store, src.id)
}

fn list(store: &Store, q: MediaQuery) -> Vec<Media> {
    store
        .list_media(&MediaQuery { limit: 500, ..q }, Visibility::All)
        .unwrap()
        .items
}

fn of_kind(store: &Store, kind: MediaKind) -> Vec<Media> {
    list(
        store,
        MediaQuery {
            kind: Some(kind),
            ..Default::default()
        },
    )
}

fn count(store: &Store, kind: MediaKind) -> u64 {
    of_kind(store, kind).len() as u64
}

fn by_uri(store: &Store, path: &str) -> Option<Media> {
    store.find_by_uri(&format!("file:///media/{path}")).unwrap()
}

const FILES: &[&str] = &[
    "Films/Sintel (2010).mkv",
    "Films/Big_Buck_Bunny_1080p.mp4",
    "Séries/Série Démo/Saison 1/Série Démo - S01E01.mkv",
    "Séries/Série Démo/Saison 1/Série Démo - S01E02.mkv",
    "Séries/Série Démo/Saison 2/Série Démo - S02E01.mkv",
    "Musique/Artiste/Album/01 - Un.mp3",
    "Musique/Artiste/Album/02 - Deux.mp3",
    "Films/Sintel (2010).srt",
];

#[test]
fn premier_scan_cree_la_hierarchie() {
    let (store, sid) = setup();
    let src = FakeSource::new(FILES);
    let r = Scanner::new(&store, &src, sid).scan().unwrap();
    assert_eq!(r.added, 7);
    assert_eq!(r.skipped, 1, "le .srt n'est pas un média");
    assert_eq!(count(&store, MediaKind::Movie), 2);
    assert_eq!(
        count(&store, MediaKind::Series),
        1,
        "série créée une seule fois"
    );
    assert_eq!(count(&store, MediaKind::Season), 2);
    assert_eq!(count(&store, MediaKind::Episode), 3);
    assert_eq!(count(&store, MediaKind::Artist), 1);
    assert_eq!(count(&store, MediaKind::Album), 1);
    assert_eq!(count(&store, MediaKind::Track), 2);
    let source = store.get_source(sid).unwrap().unwrap();
    assert_eq!(source.status, SourceStatus::Online);
    assert!(source.last_scan_at.is_some());
}

#[test]
fn rescan_idempotent() {
    let (store, sid) = setup();
    let src = FakeSource::new(FILES);
    Scanner::new(&store, &src, sid).scan().unwrap();
    let r = Scanner::new(&store, &src, sid).scan().unwrap();
    assert_eq!((r.added, r.updated, r.unchanged), (0, 0, 7));
    assert_eq!(count(&store, MediaKind::Episode), 3, "pas de doublon");
}

#[test]
fn scan_incremental_ajout_modification_suppression() {
    let (store, sid) = setup();
    let src = FakeSource::new(FILES);
    Scanner::new(&store, &src, sid).scan().unwrap();

    let mut e: Vec<FileEntry> = FILES[..6]
        .iter()
        .map(|p| entry(p, 1000, "2026-01-01T00:00:00Z"))
        .collect();
    e[0] = entry(FILES[0], 2000, "2026-02-01T00:00:00Z"); // modifié
    e.push(entry("Films/Spring (2019).mp4", 5, "2026-02-01T00:00:00Z")); // ajouté
    src.set_entries(e); // le 2e morceau a disparu
    let r = Scanner::new(&store, &src, sid).scan().unwrap();
    assert_eq!((r.added, r.updated, r.missing, r.unchanged), (1, 1, 1, 5));

    let deux = by_uri(&store, FILES[6]).unwrap();
    assert_eq!(deux.status, MediaStatus::Missing, "gardé, marqué disparu");
    assert!(
        of_kind(&store, MediaKind::Track)
            .iter()
            .all(|t| t.title != "Deux"),
        "un disparu n'est plus listé"
    );
}

#[test]
fn fichier_deplace_garde_son_identifiant() {
    let (store, sid) = setup();
    let src = FakeSource::new(&["Films/Sintel (2010).mkv"]);
    src.same_content("Films/Sintel (2010).mkv", "sintel");
    Scanner::new(&store, &src, sid).scan().unwrap();
    let before = by_uri(&store, "Films/Sintel (2010).mkv").unwrap();

    // Déplacé : retrouvé par son empreinte dès le premier scan.
    src.set(&["Archives/Sintel (2010).mkv"]);
    src.same_content("Archives/Sintel (2010).mkv", "sintel");
    let r = Scanner::new(&store, &src, sid).scan().unwrap();
    assert_eq!((r.added, r.moved, r.missing), (0, 1, 0));
    let after = by_uri(&store, "Archives/Sintel (2010).mkv").unwrap();
    assert_eq!(
        after.id, before.id,
        "même ligne : favoris et progression gardés"
    );
    assert_eq!(after.status, MediaStatus::Available);
    assert_eq!(count(&store, MediaKind::Movie), 1);
}

#[test]
fn episode_deplace_change_de_serie_et_de_numero() {
    let (store, sid) = setup();
    let old = "Séries/Série A/Saison 1/Série A - S01E01.mkv";
    let src = FakeSource::new(&[old]);
    src.same_content(old, "ep");
    Scanner::new(&store, &src, sid).scan().unwrap();
    let before = by_uri(&store, old).unwrap();

    let new = "Séries/Série B/Saison 2/Série B - S02E05.mkv";
    src.set(&[new]);
    src.same_content(new, "ep");
    let r = Scanner::new(&store, &src, sid).scan().unwrap();
    assert_eq!(r.moved, 1);
    let after = by_uri(&store, new).unwrap();
    assert_eq!(after.id, before.id, "même identifiant");
    assert_eq!(after.sort_number, Some(5));
    let season = store.get_media(after.parent_id.unwrap()).unwrap().unwrap();
    assert_eq!(season.sort_number, Some(2));
    let series = store.get_media(season.parent_id.unwrap()).unwrap().unwrap();
    assert_eq!(series.title, "Série B");
    let all_series = of_kind(&store, MediaKind::Series);
    assert_eq!(all_series.len(), 1, "l'ancienne série, vide, est supprimée");
}

#[test]
fn film_renomme_prend_le_nouveau_titre_et_la_nouvelle_annee() {
    let (store, sid) = setup();
    let src = FakeSource::new(&["Films/Inception (2009).mkv"]);
    src.same_content("Films/Inception (2009).mkv", "inc");
    Scanner::new(&store, &src, sid).scan().unwrap();
    let before = by_uri(&store, "Films/Inception (2009).mkv").unwrap();
    assert_eq!(before.year, Some(2009));

    // Même place (un film, sans parent) : seuls le titre et l'année changent.
    src.set(&["Films/Inception Director's Cut (2010).mkv"]);
    src.same_content("Films/Inception Director's Cut (2010).mkv", "inc");
    Scanner::new(&store, &src, sid).scan().unwrap();
    let after = by_uri(&store, "Films/Inception Director's Cut (2010).mkv").unwrap();
    assert_eq!(after.id, before.id);
    assert_eq!(
        (after.title.as_str(), after.year),
        ("Inception Director's Cut", Some(2010))
    );
}

#[test]
fn morceau_retague_prend_le_nouveau_titre() {
    let (store, sid) = setup();
    let path = "Musique/Album/01.mp3";
    let tags = |title: &str, year| AudioTags {
        title: Some(title.into()),
        artist: Some("Artiste".into()),
        album: Some("Album".into()),
        track_number: Some(1),
        year: Some(year),
        ..Default::default()
    };
    let src = FakeSource::new(&[path]);
    src.tags
        .lock()
        .unwrap()
        .insert(format!("file:///media/{path}"), tags("Intro", 2020));
    Scanner::new(&store, &src, sid).scan().unwrap();
    let before = by_uri(&store, path).unwrap();
    assert_eq!(before.title, "Intro");

    // Tags corrigés : le fichier est réécrit (nouvelle date).
    src.tags
        .lock()
        .unwrap()
        .insert(format!("file:///media/{path}"), tags("Ouverture", 2020));
    src.set_entries(vec![entry(path, 1000, "2026-02-01T00:00:00Z")]);
    Scanner::new(&store, &src, sid).scan().unwrap();
    let after = by_uri(&store, path).unwrap();
    assert_eq!(after.id, before.id);
    assert_eq!(after.parent_id, before.parent_id, "même album");
    assert_eq!(after.title, "Ouverture");
}

#[test]
fn titre_du_fournisseur_garde_tant_que_le_fichier_dit_pareil() {
    let (store, sid) = setup();
    let path = "Films/sintel (2010).mkv";
    let src = FakeSource::new(&[path]);
    src.same_content(path, "sintel");
    Scanner::new(&store, &src, sid).scan().unwrap();
    let id = by_uri(&store, path).unwrap().id;
    // Enrichi par un fournisseur d'infos.
    store
        .patch_media(
            id,
            &epikodi_domain::media::MediaPatch {
                title: Some("Sintel".into()),
                year: Some(Some(2010)),
                match_status: Some(MatchStatus::Auto),
                ..Default::default()
            },
        )
        .unwrap();

    // Fichier réécrit au même nom : le titre du fournisseur reste.
    src.set_entries(vec![entry(path, 2000, "2026-02-01T00:00:00Z")]);
    src.same_content(path, "sintel");
    Scanner::new(&store, &src, sid).scan().unwrap();
    let kept = by_uri(&store, path).unwrap();
    assert_eq!(
        (kept.title.as_str(), kept.match_status),
        ("Sintel", MatchStatus::Auto)
    );

    // Renommé : le fichier dit autre chose, il l'emporte (à ré-enrichir).
    let renamed = "Films/Sintel Le Retour (2012).mkv";
    src.set(&[renamed]);
    src.same_content(renamed, "sintel");
    Scanner::new(&store, &src, sid).scan().unwrap();
    let after = by_uri(&store, renamed).unwrap();
    assert_eq!(after.id, id);
    assert_eq!(
        (after.title.as_str(), after.year, after.match_status),
        ("Sintel Le Retour", Some(2012), MatchStatus::Unmatched)
    );
}

#[test]
fn correction_manuelle_jamais_deplacee() {
    let (store, sid) = setup();
    let old = "Série A - S01E01.mkv";
    let src = FakeSource::new(&[old]);
    src.same_content(old, "ep");
    Scanner::new(&store, &src, sid).scan().unwrap();
    let before = by_uri(&store, old).unwrap();
    crate::manual_fix::edit(
        &store,
        before.id,
        epikodi_domain::media::MediaPatch {
            title: Some("Pilote".into()),
            ..Default::default()
        },
    )
    .unwrap();

    src.set(&["Série B - S03E09.mkv"]);
    src.same_content("Série B - S03E09.mkv", "ep");
    Scanner::new(&store, &src, sid).scan().unwrap();
    let after = by_uri(&store, "Série B - S03E09.mkv").unwrap();
    assert_eq!(
        (after.parent_id, after.sort_number, after.title.as_str()),
        (before.parent_id, before.sort_number, "Pilote")
    );
}

#[test]
fn albums_et_morceaux_seuls() {
    let (store, sid) = setup();
    let src = FakeSource::new(&[
        "Musique/Artiste/Album/01 - Un.mp3",
        "Musique/Artiste/Album/02 - Deux.mp3",
        "Musique/En vrac/Chanson.mp3",
        "Musique/En vrac/Artiste - Single.mp3",
    ]);
    Scanner::new(&store, &src, sid).scan().unwrap();
    assert_eq!(count(&store, MediaKind::Album), 1);
    assert_eq!(count(&store, MediaKind::Artist), 1, "artiste partagé");
    assert_eq!(count(&store, MediaKind::Track), 4);

    let single = by_uri(&store, "Musique/En vrac/Artiste - Single.mp3").unwrap();
    let artist = store.get_media(single.parent_id.unwrap()).unwrap().unwrap();
    assert_eq!(
        (artist.kind, artist.title.as_str()),
        (MediaKind::Artist, "Artiste")
    );
    let loose = by_uri(&store, "Musique/En vrac/Chanson.mp3").unwrap();
    assert_eq!(
        loose.parent_id, None,
        "ni album ni artiste : premier niveau"
    );
    let roots = list(&store, MediaQuery::default());
    assert!(roots.iter().any(|m| m.id == loose.id));

    // Onglet Musique (téléphone) : artistes, albums et morceaux, mais du
    // niveau du haut seulement : l'artiste et le morceau sans artiste, pas
    // le contenu des albums.
    let music = list(
        &store,
        MediaQuery {
            kind: Some(MediaKind::Artist),
            extra_kinds: vec![MediaKind::Album, MediaKind::Track],
            top_level: true,
            ..Default::default()
        },
    );
    let mut got: Vec<_> = music.iter().map(|m| (m.kind, m.title.clone())).collect();
    got.sort_by(|a, b| a.1.cmp(&b.1));
    assert_eq!(
        got,
        vec![
            (MediaKind::Artist, "Artiste".to_string()),
            (MediaKind::Track, "Chanson".to_string()),
        ]
    );
}

#[test]
fn source_injoignable_ne_marque_rien_disparu() {
    let (store, sid) = setup();
    let src = FakeSource::new(FILES);
    Scanner::new(&store, &src, sid).scan().unwrap();
    src.fail(SourceError::Unreachable("NAS éteint".into()));
    let r = Scanner::new(&store, &src, sid).scan().unwrap();
    assert!(r.source_error.is_some());
    assert_eq!(r.missing, 0);
    assert_eq!(
        store.get_source(sid).unwrap().unwrap().status,
        SourceStatus::Offline
    );
    assert!(of_kind(&store, MediaKind::Movie)
        .iter()
        .all(|m| m.status == MediaStatus::Available));
}

#[test]
fn dossier_illisible_ne_marque_rien_disparu() {
    let (store, sid) = setup();
    let src = FakeSource::new(FILES);
    Scanner::new(&store, &src, sid).scan().unwrap();
    // les séries ne sont plus listées : leur dossier est illisible
    src.set(&[FILES[0], FILES[1], FILES[5], FILES[6]]);
    src.set_unreadable(&["Séries"]);
    let r = Scanner::new(&store, &src, sid).scan().unwrap();
    assert_eq!(r.missing, 0);
    assert_eq!(r.errors.len(), 1, "signalé : {:?}", r.errors);
    assert_eq!(count(&store, MediaKind::Episode), 3);
}

#[test]
fn conteneur_vide_cache_puis_revient() {
    let (store, sid) = setup();
    let src = FakeSource::new(FILES);
    Scanner::new(&store, &src, sid).scan().unwrap();
    let series = of_kind(&store, MediaKind::Series)[0].clone();

    // la saison 2 disparaît : cachée, la série reste
    src.set(&[FILES[0], FILES[1], FILES[2], FILES[3], FILES[5], FILES[6]]);
    Scanner::new(&store, &src, sid).scan().unwrap();
    let seasons = list(
        &store,
        MediaQuery {
            parent_id: Some(series.id),
            ..Default::default()
        },
    );
    assert_eq!(seasons.len(), 1);

    // toute la série disparaît : elle n'est plus à l'accueil
    src.set(&[FILES[0], FILES[1], FILES[5], FILES[6]]);
    Scanner::new(&store, &src, sid).scan().unwrap();
    assert!(list(&store, MediaQuery::default())
        .iter()
        .all(|m| m.id != series.id));
    assert_eq!(
        store.get_media(series.id).unwrap().unwrap().status,
        MediaStatus::Missing
    );

    // le NAS revient : tout réapparaît, même identifiant
    src.set(FILES);
    Scanner::new(&store, &src, sid).scan().unwrap();
    assert_eq!(of_kind(&store, MediaKind::Series)[0].id, series.id);
    assert_eq!(count(&store, MediaKind::Season), 2);
}

#[test]
fn disparu_depuis_longtemps_supprime() {
    let (store, sid) = setup();
    let src = FakeSource::new(FILES);
    Scanner::new(&store, &src, sid).scan().unwrap();
    // la série entière disparaît ; délai de purge dépassé (négatif ici)
    src.set(&[FILES[0], FILES[1], FILES[5], FILES[6]]);
    let r = Scanner::new(&store, &src, sid)
        .purge_after(chrono::Duration::days(-1))
        .scan()
        .unwrap();
    assert_eq!((r.missing, r.purged), (3, 3));
    assert!(by_uri(&store, FILES[2]).is_none());
    assert!(
        store
            .list_media(
                &MediaQuery {
                    kind: Some(MediaKind::Series),
                    limit: 10,
                    ..Default::default()
                },
                Visibility::All
            )
            .unwrap()
            .total
            == 0
    );

    // délai normal : un disparu récent est gardé
    src.set(&[FILES[0]]);
    let r = Scanner::new(&store, &src, sid).scan().unwrap();
    assert_eq!((r.missing, r.purged), (3, 0));
    assert!(by_uri(&store, FILES[1]).is_some());
}

#[test]
fn scan_annule_ne_touche_a_rien() {
    let (store, sid) = setup();
    let src = FakeSource::new(FILES);
    Scanner::new(&store, &src, sid).scan().unwrap();
    src.set(&FILES[..2]);
    let ctl = ScanControl::default();
    ctl.cancel();
    let r = Scanner::new(&store, &src, sid)
        .with_control(&ctl)
        .scan()
        .unwrap();
    assert!(r.cancelled);
    assert_eq!((r.missing, r.added), (0, 0));
    assert_eq!(count(&store, MediaKind::Episode), 3);
}

#[test]
fn progression_suivie() {
    let (store, sid) = setup();
    let src = FakeSource::new(FILES);
    let ctl = ScanControl::default();
    Scanner::new(&store, &src, sid)
        .with_control(&ctl)
        .scan()
        .unwrap();
    assert_eq!(ctl.phase(), ScanPhase::Processing);
    assert_eq!(ctl.total.load(Ordering::Relaxed), FILES.len() as u64);
    assert_eq!(ctl.processed.load(Ordering::Relaxed), FILES.len() as u64);
}

#[test]
fn scan_cible_d_un_dossier() {
    let (store, sid) = setup();
    let src = FakeSource::new(FILES);
    Scanner::new(&store, &src, sid).scan().unwrap();
    // On retire un fichier hors du dossier ciblé : il n'est pas touché.
    src.set(&FILES[1..]);
    let r = Scanner::new(&store, &src, sid)
        .scan_dir("file:///media/Séries/Série Démo/Saison 1")
        .unwrap();
    assert_eq!((r.added, r.missing, r.unchanged), (0, 0, 2));
    let sintel = by_uri(&store, "Films/Sintel (2010).mkv").unwrap();
    assert_eq!(sintel.status, MediaStatus::Available);
}

fn album_artist_of(store: &Store, path: &str) -> (String, String) {
    let t = by_uri(store, path).unwrap();
    let album = store.get_media(t.parent_id.unwrap()).unwrap().unwrap();
    assert_eq!(album.kind, MediaKind::Album);
    let artist = store.get_media(album.parent_id.unwrap()).unwrap().unwrap();
    (artist.title, album.title)
}

#[test]
fn meme_album_dans_les_tags_un_seul_groupe() {
    let (store, sid) = setup();
    let files = [
        "Musique/Vrac/Morceau un.mp3",
        "Musique/Vrac/Morceau deux.mp3",
        "Musique/Vrac/Morceau trois.mp3",
    ];
    let src = FakeSource::new(&files);
    src.tag(files[0], "Orelsan", "Civilisation");
    src.tag(files[1], "Orelsan feat. Damso", "Civilisation");
    src.tag(files[2], "Orelsan ft. Stromae", "Civilisation");
    Scanner::new(&store, &src, sid).scan().unwrap();
    assert_eq!(
        count(&store, MediaKind::Album),
        1,
        "pas éclaté par les « feat. »"
    );
    assert_eq!(count(&store, MediaKind::Artist), 1);
    assert_eq!(
        album_artist_of(&store, files[1]),
        ("Orelsan".into(), "Civilisation".into())
    );

    // un morceau d'un autre artiste arrive : c'est une compilation, tout
    // l'album passe sous « Artistes variés », sans doublon
    let mut more = files.to_vec();
    more.push("Musique/Vrac/Morceau quatre.mp3");
    src.set(&more);
    src.tag(more[3], "Autre", "Civilisation");
    let r = Scanner::new(&store, &src, sid).scan().unwrap();
    assert_eq!((r.added, r.unchanged), (1, 3));
    assert_eq!(count(&store, MediaKind::Album), 1);
    for f in &more {
        assert_eq!(
            album_artist_of(&store, f),
            (
                crate::recognition::VARIOUS_ARTISTS.into(),
                "Civilisation".into()
            )
        );
    }
    assert_eq!(
        count(&store, MediaKind::Artist),
        1,
        "l'ancien artiste vide est supprimé"
    );
}

/// Source = le dossier de l'album (fichiers à la racine), tags illisibles au
/// premier scan (lofty refusait le fichier) : le morceau
/// reste seul. Au scan suivant, fichier inchangé mais tags lisibles : il
/// rejoint son album et son artiste.
#[test]
fn morceau_sans_album_retente_ses_tags() {
    let (store, sid) = setup();
    let src = FakeSource::new(&["56 Nights.mp3"]);
    Scanner::new(&store, &src, sid).scan().unwrap();
    let t = by_uri(&store, "56 Nights.mp3").unwrap();
    assert_eq!(t.parent_id, None);

    src.tag("56 Nights.mp3", "Future", "56 Nights");
    let r = Scanner::new(&store, &src, sid).scan().unwrap();
    assert_eq!(r.unchanged, 1, "fichier inchangé");
    let t = by_uri(&store, "56 Nights.mp3").unwrap();
    let album = store.get_media(t.parent_id.unwrap()).unwrap().unwrap();
    assert_eq!(
        (album.kind, album.title.as_str()),
        (MediaKind::Album, "56 Nights")
    );
    let artist = store.get_media(album.parent_id.unwrap()).unwrap().unwrap();
    assert_eq!(artist.title, "Future");
    assert_eq!(t.id, by_uri(&store, "56 Nights.mp3").unwrap().id);
}
