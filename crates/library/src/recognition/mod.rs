//! Reconnaissance des noms de fichiers.
//!
//! - Séries : `Serie.S01E02.mkv`, `Serie S01 E02`, `serie 1x02.avi`,
//!   `Saison 1 Episode 2`, `Serie/Saison 1/Episode 2.mkv`, `[Grp] Serie - 12`...
//! - Films : titre et année (`Titre (2019)`, `Titre.2019.1080p.BluRay.x264-GRP`),
//!   ou ceux du dossier `Titre (2019)/` si le fichier n'en dit pas assez.
//! - Bonus, extraits et bandes-annonces vidéo : ignorés.
//! - Musique : un dossier dont les morceaux sont numérotés (`01 - Titre`)
//!   est un album ; un morceau non numéroté reste un morceau seul (rangé
//!   sous son artiste s'il est connu). Les tags audio priment sur le chemin.
//!
//! Ajouter une règle : écrire d'abord le cas dans les tests (`CAS_DIFFICILES`),
//! puis adapter la fonction concernée (`detect_episode`, `split_title_year`...).

use std::collections::HashMap;
use std::sync::OnceLock;

use regex::Regex;

use epikodi_domain::source::AudioTags;
pub use epikodi_domain::source::{AUDIO_EXTENSIONS, VIDEO_EXTENSIONS};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FileKind {
    Video,
    Audio,
    Other,
}

/// Type d'un fichier d'après son extension.
pub fn file_kind(path: &str) -> FileKind {
    let name = file_name(path);
    if name.starts_with('.') {
        return FileKind::Other; // fichiers cachés (._xxx de macOS...)
    }
    let ext = name.rsplit_once('.').map(|(_, e)| e.to_ascii_lowercase());
    match ext.as_deref() {
        Some(e) if VIDEO_EXTENSIONS.contains(&e) => FileKind::Video,
        Some(e) if AUDIO_EXTENSIONS.contains(&e) => FileKind::Audio,
        _ => FileKind::Other,
    }
}

#[derive(Debug, Clone, PartialEq)]
pub enum Recognized {
    Movie {
        title: String,
        year: Option<i32>,
    },
    Episode {
        series: String,
        series_year: Option<i32>,
        season: i64,
        episode: i64,
        title: Option<String>,
    },
    Track {
        /// `None` : artiste inconnu (un album est alors rangé sous
        /// « Artiste inconnu », un morceau seul au premier niveau).
        artist: Option<String>,
        /// `None` : morceau seul, rattaché à aucun album.
        album: Option<String>,
        title: String,
        track: Option<u32>,
        disc: Option<u32>,
        year: Option<i32>,
        duration_s: Option<i64>,
    },
}

pub const UNKNOWN_ARTIST: &str = "Artiste inconnu";
/// Album dont les morceaux ont des artistes différents (compilation).
pub const VARIOUS_ARTISTS: &str = "Artistes variés";

/// Ce que les fichiers voisins disent d'un dossier.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct DirContext {
    /// Les morceaux du dossier sont numérotés (`01 - ...`) : le numéro est
    /// une piste, pas une partie du titre.
    pub numbered: bool,
    /// Dossier numéroté, hors racine de la source : c'est un album.
    pub is_album: bool,
}

/// Contexte de chaque dossier (chemin relatif, sans `/` final), d'après la
/// liste complète de ses fichiers.
///
/// Un dossier est un album s'il contient au moins deux morceaux numérotés,
/// ou si tous ses morceaux le sont. La racine de la source n'en est jamais
/// un (elle n'a pas de nom qui puisse servir de titre).
pub fn dir_contexts<'a>(paths: impl IntoIterator<Item = &'a str>) -> HashMap<String, DirContext> {
    let mut counts: HashMap<String, (u32, u32)> = HashMap::new();
    for path in paths {
        if file_kind(path) != FileKind::Audio {
            continue;
        }
        let c = counts.entry(dir_of(path).to_string()).or_default();
        c.0 += 1;
        if parse_numbered(stem(path)).is_some() {
            c.1 += 1;
        }
    }
    counts
        .into_iter()
        .map(|(dir, (audio, numbered))| {
            let numbered = numbered >= 2 || (numbered > 0 && numbered == audio);
            let is_album = numbered && !dir.is_empty();
            (dir, DirContext { numbered, is_album })
        })
        .collect()
}

/// Dossier qui regroupe un album : celui du fichier, ou celui au-dessus pour
/// un sous-dossier de disque (`Album/CD2/01.flac` → `Album`).
pub fn album_group_dir(path: &str) -> &str {
    let dir = dir_of(path);
    let (parent, last) = dir.rsplit_once(['/', '\\']).unwrap_or(("", dir));
    if !parent.is_empty() && disc_dir().is_match(last) {
        parent
    } else {
        dir
    }
}

/// Artiste principal : sans les invités (« A feat. B », « A ft. B »,
/// « A (feat. B) »). « A & B » est gardé (duo).
pub fn primary_artist(artist: &str) -> String {
    let lower = artist.to_lowercase();
    let cut = [
        " feat.",
        " feat ",
        " ft.",
        " ft ",
        " featuring ",
        " (feat",
        " [feat",
        " (ft",
    ]
    .iter()
    .filter_map(|m| lower.find(m))
    .min();
    match cut {
        // indices de `lower` : valides pour `artist` tant que la casse ne
        // change pas la longueur, sinon on garde le nom entier
        Some(i) if lower.len() == artist.len() && artist.is_char_boundary(i) => {
            artist[..i].trim().to_string()
        }
        _ => artist.trim().to_string(),
    }
}

/// Artiste de chaque album tagué, par dossier : tous les fichiers d'un même
/// dossier (disques compris) qui portent le même album forment un seul
/// groupe, rangé sous un seul artiste :
/// - l'artiste de l'album (tag « Album Artist ») le plus fréquent ;
/// - sinon l'artiste principal commun à tous les morceaux ;
/// - sinon [`VARIOUS_ARTISTS`] (compilation).
///
/// Clé : (`album_group_dir`, album replié sans casse ni ponctuation).
pub fn album_groups<'a>(
    files: impl IntoIterator<Item = (&'a str, &'a AudioTags)>,
) -> HashMap<(String, String), String> {
    #[derive(Default)]
    struct Group {
        album_artists: Vec<String>,
        artists: Vec<String>,
    }
    let mut groups: HashMap<(String, String), Group> = HashMap::new();
    for (path, tags) in files {
        let Some(album) = non_empty(tags.album.as_ref()) else {
            continue;
        };
        let g = groups
            .entry((album_group_dir(path).to_string(), fold(&album)))
            .or_default();
        if let Some(a) = non_empty(tags.album_artist.as_ref()) {
            g.album_artists.push(a);
        }
        if let Some(a) = non_empty(tags.artist.as_ref()) {
            g.artists.push(primary_artist(&a));
        }
    }
    groups
        .into_iter()
        .filter_map(|(key, g)| {
            let pick = if !g.album_artists.is_empty() {
                most_frequent(&g.album_artists)
            } else if g.artists.is_empty() {
                return None;
            } else if g.artists.iter().all(|a| fold(a) == fold(&g.artists[0])) {
                g.artists[0].clone()
            } else {
                VARIOUS_ARTISTS.to_string()
            };
            Some((key, pick))
        })
        .collect()
}

fn most_frequent(names: &[String]) -> String {
    let mut counts: HashMap<String, (usize, &String)> = HashMap::new();
    for n in names {
        counts.entry(fold(n)).or_insert((0, n)).0 += 1;
    }
    let max = counts.values().map(|(c, _)| *c).max().unwrap_or(0);
    // à égalité, le premier rencontré
    names
        .iter()
        .find(|n| counts[&fold(n)].0 == max)
        .cloned()
        .unwrap_or_default()
}

/// Album replié (clé de regroupement) : sans casse ni ponctuation.
pub fn album_key(album: &str) -> String {
    fold(album)
}

/// Dossier d'un chemin relatif (`""` pour la racine).
pub fn dir_of(path: &str) -> &str {
    path.rsplit_once(['/', '\\']).map_or("", |(d, _)| d)
}

/// Reconnaît un fichier à partir de son chemin relatif à la source.
/// `None` si ce n'est pas un média à ranger (sous-titre, image, bonus...).
pub fn recognize(
    relative_path: &str,
    tags: Option<&AudioTags>,
    dir: DirContext,
) -> Option<Recognized> {
    match file_kind(relative_path) {
        FileKind::Video if is_extra(relative_path) => None,
        FileKind::Video => Some(recognize_video(relative_path)),
        FileKind::Audio => Some(recognize_audio(relative_path, tags, dir)),
        FileKind::Other => None,
    }
}

// ----------------------------------------------------------------- vidéo

fn re(cell: &'static OnceLock<Regex>, pattern: &str) -> &'static Regex {
    cell.get_or_init(|| Regex::new(pattern).expect("regex valide"))
}

/// `S01E02`, `S01 E02`, `S01.E02`, `S01 - E02`, `S01Ep02`, `S01E01E02`.
fn sxxeyy() -> &'static Regex {
    static R: OnceLock<Regex> = OnceLock::new();
    re(
        &R,
        r"(?i)(?:^|[\s._\-\[(])s(\d{1,2})[\s._\-]*e(?:p|pisode)?[\s._\-]*(\d{1,3})(?:[\s._\-]?e\d{1,3})*(?:$|[^\d])",
    )
}

/// `Saison 1 Episode 2`, `Season 01 Ep 02`, `Saison 1, épisode 2`.
fn long_episode() -> &'static Regex {
    static R: OnceLock<Regex> = OnceLock::new();
    re(
        &R,
        r"(?i)(?:^|[\s._\-\[(])(?:season|saison)[\s._\-]*(\d{1,2})[\s._,\-]*(?:episode|épisode|ep|e)[\s._\-]*(\d{1,3})(?:$|[^\d])",
    )
}

fn nxnn() -> &'static Regex {
    static R: OnceLock<Regex> = OnceLock::new();
    re(
        &R,
        r"(?i)(?:^|[\s._\-\[(])(\d{1,2})x(\d{2,3})(?:$|[\s._\-\])])",
    )
}

/// `Episode 3`, `Ep.03`, `Épisode 12` (sans saison).
fn episode_word() -> &'static Regex {
    static R: OnceLock<Regex> = OnceLock::new();
    re(
        &R,
        r"(?i)(?:^|[\s._\-\[(])(?:episode|épisode|ep)[\s._\-]*(\d{1,3})(?:$|[\s._\-\])])",
    )
}

/// Animés : `[Groupe] Titre - 12 [1080p]` (numérotation absolue).
fn absolute_episode() -> &'static Regex {
    static R: OnceLock<Regex> = OnceLock::new();
    re(
        &R,
        r"^\s*\[[^\]]+\]\s*(.+?)\s+-\s+(\d{1,3})(?:v\d)?(?:\s*[\[(].*)?\s*$",
    )
}

fn season_dir() -> &'static Regex {
    static R: OnceLock<Regex> = OnceLock::new();
    re(&R, r"(?i)^(?:season|saison|series|s)[\s._\-]*(\d{1,2})$")
}

fn specials_dir(d: &str) -> bool {
    matches!(
        d.to_lowercase().as_str(),
        "specials" | "special" | "spéciaux" | "speciaux" | "épisodes spéciaux"
    )
}

/// Numéro de saison d'un dossier (`Saison 2` → 2, `Specials` → 0).
fn season_of_dir(d: &str) -> Option<i64> {
    if specials_dir(d) {
        return Some(0);
    }
    season_dir().captures(d)?[1].parse().ok()
}

fn episode_in_season_dir() -> &'static Regex {
    static R: OnceLock<Regex> = OnceLock::new();
    re(
        &R,
        r"(?i)^(?:e|ep|episode|épisode)?[\s._\-]*(\d{1,3})(?:$|[\s._\-]+(.*)$)",
    )
}

fn leading_tag() -> &'static Regex {
    static R: OnceLock<Regex> = OnceLock::new();
    re(&R, r"^\s*\[[^\]]*\]\s*")
}

fn year_token() -> &'static Regex {
    static R: OnceLock<Regex> = OnceLock::new();
    re(&R, r"^[\(\[]?((?:19|20)\d\d)[\)\]]?$")
}

/// Mots qui marquent la fin du titre (qualité, codec, langue, groupe...).
const JUNK: &[&str] = &[
    "2160p",
    "1080p",
    "1080i",
    "720p",
    "576p",
    "480p",
    "4k",
    "uhd",
    "hdr",
    "hdr10",
    "dv",
    "x264",
    "x265",
    "h264",
    "h265",
    "hevc",
    "avc",
    "xvid",
    "divx",
    "av1",
    "10bit",
    "bluray",
    "blu-ray",
    "bdrip",
    "brrip",
    "webrip",
    "web-dl",
    "webdl",
    "web",
    "dvdrip",
    "dvd",
    "hdtv",
    "hdrip",
    "remux",
    "aac",
    "ac3",
    "eac3",
    "dts",
    "truehd",
    "atmos",
    "mp3",
    "flac",
    "multi",
    "vostfr",
    "vf",
    "vff",
    "vfq",
    "vof",
    "french",
    "truefrench",
    "subfrench",
    "english",
    "vo",
    "proper",
    "repack",
    "extended",
    "remastered",
    "unrated",
    "directors",
    "uncut",
    "final",
    "limited",
    "internal",
    "complete",
    "hd",
    "sd",
    "amzn",
    "nf",
    "dsnp",
    "hmax",
    "atvp",
];

fn is_junk(token: &str) -> bool {
    let t = token
        .trim_matches(|c: char| matches!(c, '[' | ']' | '(' | ')' | '{' | '}'))
        .to_ascii_lowercase();
    JUNK.contains(&t.as_str())
}

/// Dossiers de bonus : leur contenu n'est pas rangé dans la médiathèque.
const EXTRA_DIRS: &[&str] = &[
    "extras",
    "extra",
    "bonus",
    "bonuses",
    "featurettes",
    "featurette",
    "behind the scenes",
    "deleted scenes",
    "interviews",
    "trailers",
    "trailer",
    "sample",
    "samples",
];

/// Extrait, bande-annonce ou bonus (vidéo seulement).
fn is_extra(path: &str) -> bool {
    if parent_dirs(path)
        .iter()
        .any(|d| EXTRA_DIRS.contains(&d.to_lowercase().as_str()))
    {
        return true;
    }
    stem(path)
        .split(|c: char| c.is_whitespace() || matches!(c, '.' | '_' | '-' | '[' | ']' | '(' | ')'))
        .any(|t| t.eq_ignore_ascii_case("sample") || t.eq_ignore_ascii_case("trailer"))
}

fn file_name(path: &str) -> &str {
    path.rsplit(['/', '\\']).next().unwrap_or(path)
}

fn stem(path: &str) -> &str {
    let name = file_name(path);
    name.rsplit_once('.').map_or(name, |(s, _)| s)
}

/// Dossiers parents, du plus proche au plus lointain.
fn parent_dirs(path: &str) -> Vec<&str> {
    let mut parts: Vec<&str> = path.split(['/', '\\']).filter(|p| !p.is_empty()).collect();
    parts.pop();
    parts.reverse();
    parts
}

fn tokens(s: &str) -> Vec<&str> {
    s.split(|c: char| c.is_whitespace() || c == '.' || c == '_')
        .filter(|t| !t.is_empty() && *t != "-")
        .collect()
}

/// Titre lisible : séparateurs → espaces, coupé au premier mot « technique ».
/// Garde un groupe de sortie (`-GRP`) hors du titre.
fn clean_title(s: &str) -> String {
    let s = leading_tag().replace(s, "");
    let mut out: Vec<&str> = Vec::new();
    for t in tokens(&s) {
        if is_junk(t) || t.starts_with('[') {
            break;
        }
        // « x264-GROUP » ou « BluRay-GROUP » : fin du titre.
        if let Some((head, _)) = t.split_once('-') {
            if is_junk(head) {
                break;
            }
        }
        out.push(t);
    }
    finish_title(&out.join(" "))
}

fn finish_title(s: &str) -> String {
    let s = s
        .trim()
        .trim_matches(|c: char| c == '-' || c == '–' || c == ',' || c.is_whitespace())
        .to_string();
    // Tout en minuscules : on met une capitale à chaque mot.
    if !s.is_empty() && !s.chars().any(char::is_uppercase) {
        s.split(' ')
            .map(|w| {
                let mut c = w.chars();
                c.next()
                    .map(|f| f.to_uppercase().chain(c).collect::<String>())
                    .unwrap_or_default()
            })
            .collect::<Vec<_>>()
            .join(" ")
    } else {
        s
    }
}

/// Sépare titre et année : la DERNIÈRE année plausible qui n'est pas le
/// premier mot (`2001 A Space Odyssey 1968` → titre `2001 A Space Odyssey`).
fn split_title_year(s: &str) -> (String, Option<i32>) {
    let s = leading_tag().replace(s, "").into_owned();
    let toks = tokens(&s);
    let year_idx = toks
        .iter()
        .enumerate()
        .skip(1)
        .rev()
        .find(|(_, t)| year_token().is_match(t))
        .map(|(i, _)| i);
    match year_idx {
        Some(i) => {
            let year = year_token()
                .captures(toks[i])
                .and_then(|c| c[1].parse().ok());
            let title = clean_title(&toks[..i].join(" "));
            if title.is_empty() {
                (clean_title(&s), None)
            } else {
                (title, year)
            }
        }
        None => (clean_title(&s), None),
    }
}

fn is_generic_dir(d: &str) -> bool {
    matches!(
        d.to_lowercase().as_str(),
        "series"
            | "séries"
            | "serie"
            | "série"
            | "tv"
            | "tv shows"
            | "shows"
            | "videos"
            | "vidéos"
            | "films"
            | "movies"
            | "media"
            | "médias"
            | "anime"
            | "animes"
            | "downloads"
            | "téléchargements"
    )
}

fn series_from_dirs(dirs: &[&str]) -> Option<(String, Option<i32>)> {
    dirs.iter()
        .find(|d| season_of_dir(d).is_none() && !is_generic_dir(d))
        .map(|d| split_title_year(d))
        .filter(|(t, _)| !t.is_empty())
}

fn has_year(s: &str) -> bool {
    tokens(&leading_tag().replace(s, ""))
        .iter()
        .skip(1)
        .any(|t| year_token().is_match(t))
}

fn detect_episode(path: &str) -> Option<Recognized> {
    let stem = stem(path);
    let dirs = parent_dirs(path);
    let season_idx = dirs.iter().position(|d| season_of_dir(d).is_some());
    let dir_season = season_idx.and_then(|i| season_of_dir(dirs[i]));
    // dossiers où chercher le nom de la série
    let series_dirs = &dirs[season_idx.map_or(0, |i| i + 1)..];

    // 1. Saison et épisode dans le nom : S01E02, Saison 1 Episode 2, 1x02.
    let found = sxxeyy()
        .captures(stem)
        .or_else(|| long_episode().captures(stem))
        .or_else(|| nxnn().captures(stem))
        .map(|c| {
            let m = c.get(0).unwrap();
            (
                c[1].parse::<i64>().ok(),
                c[2].parse::<i64>().ok(),
                &stem[..m.start()],
                &stem[m.end()..],
            )
        });
    if let Some((Some(season), Some(episode), prefix, rest)) = found {
        let (series, series_year) = match split_title_year(prefix) {
            (t, y) if !t.is_empty() => (t, y),
            _ => series_from_dirs(&dirs)?,
        };
        return Some(Recognized::Episode {
            series,
            series_year,
            season,
            episode,
            title: Some(clean_title(rest)).filter(|t| !t.is_empty()),
        });
    }

    // 2. Animés : « [Groupe] Titre - 12 ».
    if let Some(c) = absolute_episode().captures(stem) {
        let (series, series_year) = split_title_year(&c[1]);
        if let (false, Ok(episode)) = (series.is_empty(), c[2].parse::<i64>()) {
            return Some(Recognized::Episode {
                series,
                series_year,
                season: dir_season.unwrap_or(1),
                episode,
                title: None,
            });
        }
    }

    // 3. Rangé dans un dossier « Saison N » : le numéro est dans le nom.
    if let Some(season) = dir_season {
        if let Some(caps) = episode_in_season_dir().captures(stem.trim()) {
            let episode: i64 = caps[1].parse().ok()?;
            let title = caps
                .get(2)
                .map(|t| clean_title(t.as_str()))
                .filter(|t| !t.is_empty());
            let (series, series_year) = series_from_dirs(series_dirs)?;
            return Some(Recognized::Episode {
                series,
                series_year,
                season,
                episode,
                title,
            });
        }
    }

    // 4. « Episode 3 » sans saison : saison du dossier, sinon 1. Un nom qui
    //    porte une année est un film (« Star Wars Episode 1 (1999) »).
    if let Some(c) = episode_word().captures(stem) {
        if dir_season.is_none() && has_year(stem) {
            return None;
        }
        let m = c.get(0).unwrap();
        let episode: i64 = c[1].parse().ok()?;
        let (series, series_year) = match split_title_year(&stem[..m.start()]) {
            (t, y) if !t.is_empty() => (t, y),
            _ => series_from_dirs(series_dirs)?,
        };
        return Some(Recognized::Episode {
            series,
            series_year,
            season: dir_season.unwrap_or(1),
            episode,
            title: Some(clean_title(&stem[m.end()..])).filter(|t| !t.is_empty()),
        });
    }
    None
}

fn recognize_video(path: &str) -> Recognized {
    if let Some(ep) = detect_episode(path) {
        return ep;
    }
    let (mut title, mut year) = split_title_year(stem(path));
    // « Titre (2019)/film.mkv » : le dossier en dit plus que le fichier.
    if year.is_none() {
        if let Some(dir) = parent_dirs(path)
            .first()
            .filter(|d| !is_generic_dir(d) && season_of_dir(d).is_none())
        {
            if let (t, Some(y)) = split_title_year(dir) {
                if !t.is_empty() {
                    (title, year) = (t, Some(y));
                }
            }
        }
    }
    if title.is_empty() {
        title = stem(path).to_string();
    }
    Recognized::Movie { title, year }
}

// ----------------------------------------------------------------- audio

/// Nom de morceau numéroté.
#[derive(Debug, Clone, PartialEq, Eq)]
struct Numbered {
    disc: Option<u32>,
    track: u32,
    title: String,
    artist: Option<String>,
}

fn disc_track_prefix() -> &'static Regex {
    static R: OnceLock<Regex> = OnceLock::new();
    // « 1-01 Titre », « 2.05 - Titre » (disque-piste)
    re(&R, r"^(\d)[-.](\d{2})(?:[\s._\-)\]]+(.*))?$")
}

fn track_prefix() -> &'static Regex {
    static R: OnceLock<Regex> = OnceLock::new();
    // « 01 - Titre », « 1. Titre », « 01_Titre », « 1) Titre », « Track 01 »,
    // « 101 Titre » (disque 1)
    re(
        &R,
        r"(?i)^(?:(?:track|piste|pista)[\s._\-]*)?(\d{1,3})(?:[\s._\-)\]]+(.*))?$",
    )
}

fn artist_track_title() -> &'static Regex {
    static R: OnceLock<Regex> = OnceLock::new();
    // « Artiste - 01 - Titre »
    re(&R, r"^(.+?)\s+-\s+(\d{1,3})\s*[-.]\s*(.+)$")
}

/// Le nom commence (ou contient, après l'artiste) un numéro de piste.
fn parse_numbered(stem: &str) -> Option<Numbered> {
    let stem = stem.trim();
    if let Some(c) = disc_track_prefix().captures(stem) {
        return Some(Numbered {
            disc: c[1].parse().ok(),
            track: c[2].parse().ok()?,
            title: c.get(3).map_or(String::new(), |t| clean_audio(t.as_str())),
            artist: None,
        });
    }
    if let Some(c) = track_prefix().captures(stem) {
        let n: u32 = c[1].parse().ok()?;
        let (disc, track) = if n >= 100 {
            (Some(n / 100), n % 100)
        } else {
            (None, n)
        };
        return Some(Numbered {
            disc,
            track,
            title: c.get(2).map_or(String::new(), |t| clean_audio(t.as_str())),
            artist: None,
        });
    }
    let c = artist_track_title().captures(stem)?;
    let artist = c[1].split(" - ").next().map(clean_audio);
    Some(Numbered {
        disc: None,
        track: c[2].parse().ok()?,
        title: clean_audio(&c[3]),
        artist: artist.filter(|a| !a.is_empty()),
    })
}

fn non_empty(s: Option<&String>) -> Option<String> {
    s.map(|s| s.trim().to_string()).filter(|s| !s.is_empty())
}

fn disc_dir() -> &'static Regex {
    static R: OnceLock<Regex> = OnceLock::new();
    re(&R, r"(?i)^(?:cd|disc|disk|disque)[\s._\-]*(\d{1,2})$")
}

/// Formats audio d'un nom de dossier d'album : la suite du nom est technique.
const AUDIO_JUNK: &[&str] = &[
    "flac", "mp3", "aac", "alac", "ogg", "opus", "wav", "m4a", "lossless", "hi-res", "hires",
    "cdrip", "vinylrip", "kbps", "khz", "24bit", "16bit", "dsd",
];

/// Mots qui peuvent faire partie d'un titre (« Charlotte's Web ») : retirés
/// seulement entre crochets ou en toute fin de nom.
const AUDIO_SOFT_JUNK: &[&str] = &["web", "cd", "vinyl", "320", "256", "192", "v0", "bit"];

fn audio_quality() -> &'static Regex {
    static R: OnceLock<Regex> = OnceLock::new();
    // « 320kbps », « 24bit », « 48kHz », « 24-96 », « 44.1 »
    re(
        &R,
        r"(?i)^(?:\d+(?:[.,]\d+)?\s*(?:kbps|bit|khz|k)|\d{2}[-/]\d{2,3}(?:[.,]\d)?|\d{2}\.\d)$",
    )
}

fn junk_word(t: &str, soft: bool) -> bool {
    AUDIO_JUNK.contains(&t) || (soft && AUDIO_SOFT_JUNK.contains(&t)) || audio_quality().is_match(t)
}

/// Mot technique (`FLAC`, `24bit`, `WEB-FLAC`...) ; `soft` accepte aussi
/// les mots ambigus (`WEB`, `CD`).
fn is_audio_junk(token: &str, soft: bool) -> bool {
    let t = token
        .trim_matches(|c: char| !c.is_alphanumeric())
        .to_lowercase();
    if t.is_empty() {
        return false;
    }
    junk_word(&t, soft)
        || (t.contains(['-', '.', '_'])
            && t.split(['-', '.', '_']).all(|p| junk_word(p, true))
            && t.split(['-', '.', '_']).any(|p| junk_word(p, false)))
}

fn bracket_group() -> &'static Regex {
    static R: OnceLock<Regex> = OnceLock::new();
    re(&R, r"[\[({]([^\])}]*)[\])}]")
}

/// Nom d'un dossier d'album : `Artiste - Album (2020) [FLAC 24bit]`
/// → (artiste, album, année). Les groupes entre crochets techniques et les
/// mots de format sont retirés ; `(Deluxe Edition)` est gardé.
pub fn clean_album_dir(name: &str) -> (Option<String>, String, Option<i32>) {
    let name = name.replace('_', " ");
    let mut year: Option<i32> = None;
    let stripped = bracket_group().replace_all(&name, |c: &regex::Captures| {
        let inner = c[1].trim();
        if let Some(y) = year_token().captures(inner) {
            year = year.or(y[1].parse().ok());
            return " ".to_string();
        }
        let technical = inner
            .split(|ch: char| ch.is_whitespace() || matches!(ch, ',' | ';' | '/' | '+'))
            .filter(|t| !t.is_empty())
            .any(|t| is_audio_junk(t, true));
        if technical || inner.is_empty() {
            " ".to_string()
        } else {
            c[0].to_string()
        }
    });

    let mut toks: Vec<&str> = stripped.split_whitespace().collect();
    // Un vrai marqueur de format (« FLAC ») coupe le nom ; les mots ambigus
    // (« WEB », « CD ») ne sont retirés de la fin qu'après un tel marqueur.
    let technical = toks.iter().position(|t| is_audio_junk(t, false));
    if let Some(i) = technical {
        toks.truncate(i);
    }
    while technical.is_some()
        && toks
            .last()
            .is_some_and(|t| *t == "-" || is_audio_junk(t, true))
    {
        toks.pop();
    }
    // année en tête (« 2020 - Album ») ou en fin (« Album 2020 »)
    if toks.len() > 2 && year_token().is_match(toks[0]) && toks[1] == "-" {
        year = year.or(year_token()
            .captures(toks[0])
            .and_then(|c| c[1].parse().ok()));
        toks.drain(..2);
    }
    if let Some(i) = toks
        .iter()
        .enumerate()
        .skip(1)
        .rev()
        .find(|(_, t)| year_token().is_match(t))
        .map(|(i, _)| i)
    {
        if i + 1 == toks.len() || toks[i + 1..].iter().all(|t| *t == "-") {
            year = year.or(year_token()
                .captures(toks[i])
                .and_then(|c| c[1].parse().ok()));
            toks.truncate(i);
        }
    }
    let joined = toks.join(" ");
    let joined = joined
        .trim_matches(|c: char| c == '-' || c == '–' || c.is_whitespace())
        .to_string();
    match joined.split_once(" - ") {
        Some((a, b)) if !a.trim().is_empty() && !b.trim().is_empty() => (
            Some(a.trim().to_string()),
            b.trim().trim_matches('-').trim().to_string(),
            year,
        ),
        _ => (None, joined, year),
    }
}

fn fold(s: &str) -> String {
    s.to_lowercase()
        .chars()
        .filter(|c| c.is_alphanumeric())
        .collect()
}

fn recognize_audio(path: &str, tags: Option<&AudioTags>, ctx: DirContext) -> Recognized {
    let dirs = parent_dirs(path);
    let stem = stem(path);
    let tags = tags.cloned().unwrap_or_default();
    let tag_artist = non_empty(tags.artist.as_ref());
    let tag_album = non_empty(tags.album.as_ref());

    // Depuis le nom : « 01 - Titre », « Artiste - 01 - Titre », « Artiste - Titre ».
    // Un numéro n'est une piste que si le dossier est numéroté (sinon
    // « 99 Luftballons » perdrait son titre) ou si les tags nomment l'album.
    let numbered = parse_numbered(stem).filter(|_| ctx.numbered || tag_album.is_some());
    let (path_title, name_artist) = match &numbered {
        Some(n) => (n.title.clone(), n.artist.clone()),
        None => match stem.split_once(" - ") {
            Some((a, t)) if !a.trim().is_empty() && !t.trim().is_empty() => {
                (clean_audio(t), Some(clean_audio(a)))
            }
            _ => (clean_audio(stem), None),
        },
    };
    let title = non_empty(tags.title.as_ref())
        .or(Some(path_title).filter(|t| !t.is_empty()))
        .unwrap_or_else(|| stem.to_string());

    // Dossier d'album : « Album/CD2/01.flac » → album = dossier au-dessus.
    let (album_dir_idx, dir_disc) = match dirs.first().and_then(|d| disc_dir().captures(d)) {
        Some(c) if dirs.len() > 1 => (1, c[1].parse::<u32>().ok()),
        _ => (0, None),
    };

    let mut year = tags.year;
    // Morceau d'un album tagué : l'artiste de l'album, sinon l'artiste
    // principal (« A feat. B » → « A »). Le scanner l'harmonise ensuite sur
    // tout le groupe (voir `album_groups`).
    let mut artist = if tag_album.is_some() {
        non_empty(tags.album_artist.as_ref()).or_else(|| tag_artist.as_deref().map(primary_artist))
    } else {
        tag_artist.clone()
    }
    .or(name_artist);
    let album = if tag_album.is_some() {
        tag_album
    } else if ctx.is_album {
        dirs.get(album_dir_idx).map(|d| {
            let (dir_artist, album, dir_year) = clean_album_dir(d);
            year = year.or(dir_year);
            match dir_artist {
                // « Artiste - Album » : la partie gauche est l'artiste, sauf si
                // les tags en nomment un autre (le tiret fait alors partie du titre).
                Some(a) if tag_artist.as_ref().is_none_or(|t| fold(t) == fold(&a)) => {
                    artist = artist.clone().or(Some(a));
                    album
                }
                Some(a) => format!("{a} - {album}"),
                None => album,
            }
        })
    } else {
        None
    };
    let album = album.filter(|a| !a.is_empty());

    // Album sans artiste : le dossier au-dessus de l'album (« Artiste/Album/ »).
    if album.is_some() && artist.is_none() {
        artist = dirs
            .get(album_dir_idx + 1)
            .filter(|d| !is_generic_audio_dir(d))
            .map(|d| clean_audio(d))
            .filter(|a| !a.is_empty());
    }

    Recognized::Track {
        artist,
        album,
        title,
        track: tags.track_number.or(numbered.as_ref().map(|n| n.track)),
        disc: tags
            .disc_number
            .or(numbered.as_ref().and_then(|n| n.disc))
            .or(dir_disc),
        year,
        duration_s: tags.duration_s,
    }
}

fn clean_audio(s: &str) -> String {
    s.replace('_', " ")
        .trim()
        .trim_matches(|c: char| c == '-' || c == '.' || c.is_whitespace())
        .to_string()
}

fn is_generic_audio_dir(d: &str) -> bool {
    matches!(
        d.to_lowercase().as_str(),
        "music"
            | "musique"
            | "musiques"
            | "audio"
            | "mp3"
            | "flac"
            | "albums"
            | "singles"
            | "downloads"
            | "téléchargements"
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    fn movie(t: &str, y: Option<i32>) -> Recognized {
        Recognized::Movie {
            title: t.into(),
            year: y,
        }
    }

    fn ep(series: &str, s: i64, e: i64, title: Option<&str>) -> Recognized {
        Recognized::Episode {
            series: series.into(),
            series_year: None,
            season: s,
            episode: e,
            title: title.map(Into::into),
        }
    }

    fn video(path: &str) -> Option<Recognized> {
        recognize(path, None, DirContext::default())
    }

    /// Reconnaît chaque chemin avec le contexte de son dossier, calculé sur
    /// toute la liste (comme le fait le scanner).
    fn audio_all(paths: &[&str]) -> Vec<Recognized> {
        let ctx = dir_contexts(paths.iter().copied());
        paths
            .iter()
            .filter_map(|p| recognize(p, None, ctx.get(dir_of(p)).copied().unwrap_or_default()))
            .collect()
    }

    /// Jeu de noms de fichiers difficiles (mal formatés, ambigus).
    #[test]
    fn cas_difficiles() {
        let cases: Vec<(&str, Recognized)> = vec![
            // films
            (
                "Sintel.2010.1080p.BluRay.x264-GRP.mkv",
                movie("Sintel", Some(2010)),
            ),
            ("Big_Buck_Bunny_1080p.mp4", movie("Big Buck Bunny", None)),
            (
                "Elephants Dream (2006).webm",
                movie("Elephants Dream", Some(2006)),
            ),
            ("tears_of_steel_720p.mkv", movie("Tears Of Steel", None)),
            ("mon_film_2019_final.mp4", movie("Mon Film", Some(2019))),
            (
                "2001.A.Space.Odyssey.1968.mkv",
                movie("2001 A Space Odyssey", Some(1968)),
            ),
            ("1917.mkv", movie("1917", None)),
            (
                "Blade Runner 2049 (2017).mkv",
                movie("Blade Runner 2049", Some(2017)),
            ),
            (
                "[Team] Cosmos Laundromat [2015] [720p].mp4",
                movie("Cosmos Laundromat", Some(2015)),
            ),
            (
                "The.Matrix.1999.REMASTERED.MULTI.2160p.mkv",
                movie("The Matrix", Some(1999)),
            ),
            ("Films/Spring - 2019.mp4", movie("Spring", Some(2019))),
            (
                "Caminandes 3 Llamigos.mov",
                movie("Caminandes 3 Llamigos", None),
            ),
            (
                "Little.Boy.2013.VOF.1080p.WEB.AAC.2.0.H264-GRP.mkv",
                movie("Little Boy", Some(2013)),
            ),
            (
                "Films/Agent 327 (2017)/agent327.mkv",
                movie("Agent 327", Some(2017)),
            ),
            (
                "Star Wars Episode 1 La Menace Fantôme (1999).mkv",
                movie("Star Wars Episode 1 La Menace Fantôme", Some(1999)),
            ),
            // séries
            ("Serie.S01E02.mkv", ep("Serie", 1, 2, None)),
            (
                "Série Démo - S01E03 - Le titre.mkv",
                ep("Série Démo", 1, 3, Some("Le titre")),
            ),
            ("serie.demo.1x04.hdtv.mkv", ep("Serie Demo", 1, 4, None)),
            ("série démo s2e5.mkv", ep("Série Démo", 2, 5, None)),
            (
                "Séries/Série Démo/Saison 2/Episode 06.mkv",
                ep("Série Démo", 2, 6, None),
            ),
            (
                "Série Démo/S02/E07 - Fin.mkv",
                ep("Série Démo", 2, 7, Some("Fin")),
            ),
            (
                "Série Démo/Season 1/s01e08.mkv",
                ep("Série Démo", 1, 8, None),
            ),
            (
                "Show.Name.S01E01E02.720p.WEB-DL.mkv",
                ep("Show Name", 1, 1, None),
            ),
            (
                "Serie_S03.E10_Titre_Fou.mp4",
                ep("Serie", 3, 10, Some("Titre Fou")),
            ),
            // S01 E06 séparés, titre puis qualité
            (
                "Drag Race All Stars S01 E06 Grand Finale 720p AMZN WEB-DL DDP5 1 H 264-RAWR[EZTVx.to].mkv",
                ep("Drag Race All Stars", 1, 6, Some("Grand Finale")),
            ),
            (
                "Drag Race All Stars S01E06 Grand Finale 720p AMZN WEB-DL DDP5 1 H 264-RAWR[EZTVx.to].mkv",
                ep("Drag Race All Stars", 1, 6, Some("Grand Finale")),
            ),
            ("Serie - S02 - E03.mkv", ep("Serie", 2, 3, None)),
            ("Serie.S01.Ep04.mkv", ep("Serie", 1, 4, None)),
            (
                "Série Démo Saison 2 Episode 3.mkv",
                ep("Série Démo", 2, 3, None),
            ),
            (
                "Série Démo - Season 01 Ep 09 - Le retour.mp4",
                ep("Série Démo", 1, 9, Some("Le retour")),
            ),
            (
                "Séries/Série Démo/S01E02.mkv",
                ep("Série Démo", 1, 2, None),
            ),
            (
                "Séries/Série Démo/Episode 4.mkv",
                ep("Série Démo", 1, 4, None),
            ),
            (
                "Série Démo/Specials/Episode 1.mkv",
                ep("Série Démo", 0, 1, None),
            ),
            (
                "[SubGroup] Mon Anime - 12 [1080p][ABCD1234].mkv",
                ep("Mon Anime", 1, 12, None),
            ),
        ];
        for (path, expected) in cases {
            assert_eq!(video(path).unwrap(), expected, "fichier : {path}");
        }
    }

    #[test]
    fn annee_de_la_serie_retiree_du_nom() {
        assert_eq!(
            video("Show.Name.2021.S01E01.1080p.mkv").unwrap(),
            Recognized::Episode {
                series: "Show Name".into(),
                series_year: Some(2021),
                season: 1,
                episode: 1,
                title: None,
            }
        );
    }

    #[test]
    fn resolution_n_est_pas_un_episode() {
        assert_eq!(
            video("Film.1920x1080.mkv").unwrap(),
            movie("Film 1920x1080", None)
        );
        assert_eq!(
            video("Films/Seasons.Of.Love.2019.mkv").unwrap(),
            movie("Seasons Of Love", Some(2019))
        );
    }

    #[test]
    fn bonus_et_extraits_ignores() {
        assert!(video("Films/Sintel (2010)/Extras/Making of.mkv").is_none());
        assert!(video("Films/Sintel (2010)/sintel-sample.mkv").is_none());
        assert!(video("Films/Sintel.2010.Trailer.mp4").is_none());
        assert!(video("Films/Sintel (2010)/Sintel.mkv").is_some());
    }

    fn track(artist: Option<&str>, album: Option<&str>, title: &str, n: Option<u32>) -> Recognized {
        Recognized::Track {
            artist: artist.map(Into::into),
            album: album.map(Into::into),
            title: title.into(),
            track: n,
            disc: None,
            year: None,
            duration_s: None,
        }
    }

    #[test]
    fn musique_depuis_les_tags() {
        let tags = AudioTags {
            title: Some("Morceau".into()),
            artist: Some("Artiste Démo".into()),
            album_artist: None,
            album: Some("Album Démo".into()),
            track_number: Some(3),
            disc_number: None,
            year: Some(2020),
            duration_s: Some(200),
        };
        assert_eq!(
            recognize("n'importe/quoi.mp3", Some(&tags), DirContext::default()).unwrap(),
            Recognized::Track {
                artist: Some("Artiste Démo".into()),
                album: Some("Album Démo".into()),
                title: "Morceau".into(),
                track: Some(3),
                disc: None,
                year: Some(2020),
                duration_s: Some(200),
            }
        );
    }

    #[test]
    fn dossier_numerote_est_un_album() {
        let r = audio_all(&[
            "Musique/Artiste Démo/Album Démo/01 - Premier.flac",
            "Musique/Artiste Démo/Album Démo/02 - Deuxième.flac",
            "Musique/Artiste Démo/Album Démo/cover.jpg",
        ]);
        assert_eq!(
            r[0],
            track(Some("Artiste Démo"), Some("Album Démo"), "Premier", Some(1))
        );
        assert_eq!(
            r[1],
            track(
                Some("Artiste Démo"),
                Some("Album Démo"),
                "Deuxième",
                Some(2)
            )
        );
    }

    #[test]
    fn formes_de_numerotation() {
        let names = [
            ("01 - Titre", 1, None, "Titre"),
            ("1. Titre", 1, None, "Titre"),
            ("01_Titre", 1, None, "Titre"),
            ("07 Titre", 7, None, "Titre"),
            ("3) Titre", 3, None, "Titre"),
            ("Track 05", 5, None, ""),
            ("Piste 12 - Titre", 12, None, "Titre"),
            ("1-03 Titre", 3, Some(1), "Titre"),
            ("2.05 - Titre", 5, Some(2), "Titre"),
            ("204 Titre", 4, Some(2), "Titre"),
        ];
        for (stem, n, disc, title) in names {
            let p = parse_numbered(stem).unwrap_or_else(|| panic!("{stem}"));
            assert_eq!(
                (p.track, p.disc, p.title.as_str()),
                (n, disc, title),
                "{stem}"
            );
        }
        let p = parse_numbered("Artiste - 04 - Titre").unwrap();
        assert_eq!(
            (p.track, p.artist.as_deref(), p.title.as_str()),
            (4, Some("Artiste"), "Titre")
        );
        assert!(parse_numbered("Titre sans numéro").is_none());
        assert!(
            parse_numbered("1999 Party").is_none(),
            "une année n'est pas une piste"
        );
    }

    #[test]
    fn dossier_d_album_nettoye() {
        let r = audio_all(&[
            "DJ Matafan La Rioule 2023 FLAC [24bit.48kHz]/01 - Apéro.flac",
            "DJ Matafan La Rioule 2023 FLAC [24bit.48kHz]/02 - Volant.flac",
        ]);
        assert_eq!(
            r[0],
            Recognized::Track {
                artist: None,
                album: Some("DJ Matafan La Rioule".into()),
                title: "Apéro".into(),
                track: Some(1),
                disc: None,
                year: Some(2023),
                duration_s: None,
            }
        );
        let cases = [
            (
                "Artiste - Album (2020) [FLAC]",
                (Some("Artiste"), "Album", Some(2020)),
            ),
            ("Album [320kbps]", (None, "Album", None)),
            ("2019 - Album", (None, "Album", Some(2019))),
            (
                "Album (Deluxe Edition) [2018] [WEB FLAC 16-44]",
                (None, "Album (Deluxe Edition)", Some(2018)),
            ),
            ("Album_Démo_MP3", (None, "Album Démo", None)),
            ("1999", (None, "1999", None)),
            ("Charlotte's Web", (None, "Charlotte's Web", None)),
            ("Album 2020 WEB FLAC", (None, "Album", Some(2020))),
            (
                "Live at the Venue CD FLAC",
                (None, "Live at the Venue", None),
            ),
            ("Greatest Hits CD", (None, "Greatest Hits CD", None)),
        ];
        for (dir, (a, al, y)) in cases {
            let (ra, ral, ry) = clean_album_dir(dir);
            assert_eq!((ra.as_deref(), ral.as_str(), ry), (a, al, y), "{dir}");
        }
    }

    #[test]
    fn album_en_plusieurs_disques() {
        let r = audio_all(&[
            "Artiste/Grand Album/CD1/01 - Un.mp3",
            "Artiste/Grand Album/CD1/02 - Deux.mp3",
            "Artiste/Grand Album/CD2/01 - Trois.mp3",
            "Artiste/Grand Album/CD2/02 - Quatre.mp3",
        ]);
        let Recognized::Track {
            artist,
            album,
            disc,
            track,
            ..
        } = &r[2]
        else {
            panic!()
        };
        assert_eq!(
            (artist.as_deref(), album.as_deref(), *disc, *track),
            (Some("Artiste"), Some("Grand Album"), Some(2), Some(1))
        );
    }

    #[test]
    fn morceaux_non_numerotes_restent_seuls() {
        let r = audio_all(&[
            "Musique/En vrac/Chanson du matin.mp3",
            "Musique/En vrac/Artiste Démo - Chanson du soir.mp3",
            "Émission du 23 mai 2026.flac",
        ]);
        assert_eq!(r[0], track(None, None, "Chanson du matin", None));
        assert_eq!(
            r[1],
            track(Some("Artiste Démo"), None, "Chanson du soir", None)
        );
        assert_eq!(r[2], track(None, None, "Émission du 23 mai 2026", None));
    }

    #[test]
    fn un_seul_intrus_numerote_ne_fait_pas_un_album() {
        let r = audio_all(&[
            "Vrac/99 Luftballons.mp3",
            "Vrac/Autre chanson.mp3",
            "Vrac/Encore une.mp3",
        ]);
        assert!(r
            .iter()
            .all(|t| matches!(t, Recognized::Track { album: None, .. })));
        assert!(
            matches!(&r[0], Recognized::Track { title, track: None, .. } if title == "99 Luftballons")
        );
    }

    #[test]
    fn racine_numerotee_n_est_pas_un_album() {
        let r = audio_all(&["01 - Un.mp3", "02 - Deux.mp3"]);
        assert!(matches!(
            &r[0],
            Recognized::Track {
                album: None,
                track: Some(1),
                ..
            }
        ));
    }

    fn tagged(artist: &str, album_artist: Option<&str>, album: &str) -> AudioTags {
        AudioTags {
            artist: Some(artist.into()),
            album_artist: album_artist.map(Into::into),
            album: Some(album.into()),
            ..Default::default()
        }
    }

    #[test]
    fn artiste_principal() {
        assert_eq!(primary_artist("Orelsan feat. Stromae"), "Orelsan");
        assert_eq!(primary_artist("Orelsan ft. Damso"), "Orelsan");
        assert_eq!(primary_artist("Orelsan (Feat. Damso)"), "Orelsan");
        assert_eq!(primary_artist("Simon & Garfunkel"), "Simon & Garfunkel");
        assert_eq!(primary_artist("Ftmusic"), "Ftmusic");
    }

    #[test]
    fn dossier_de_disque_regroupe_avec_l_album() {
        assert_eq!(album_group_dir("Artiste/Album/CD2/01.mp3"), "Artiste/Album");
        assert_eq!(album_group_dir("Artiste/Album/01.mp3"), "Artiste/Album");
        assert_eq!(album_group_dir("CD1/01.mp3"), "CD1");
    }

    #[test]
    fn groupes_d_album_par_tags() {
        let feat = [
            ("Vrac/a.mp3", tagged("Orelsan", None, "Civilisation")),
            (
                "Vrac/b.mp3",
                tagged("Orelsan feat. Damso", None, "Civilisation"),
            ),
            ("Vrac/c.mp3", tagged("orelsan", None, "CIVILISATION")),
            ("Vrac/d.mp3", tagged("Artiste", None, "Autre Album")),
        ];
        let g = album_groups(feat.iter().map(|(p, t)| (*p, t)));
        assert_eq!(g.len(), 2, "deux albums dans le même dossier");
        assert_eq!(g[&("Vrac".into(), album_key("Civilisation"))], "Orelsan");

        let compil = [
            ("Compil/1.mp3", tagged("Un", None, "Hits 2020")),
            ("Compil/2.mp3", tagged("Deux", None, "Hits 2020")),
        ];
        let g = album_groups(compil.iter().map(|(p, t)| (*p, t)));
        assert_eq!(
            g[&("Compil".into(), album_key("Hits 2020"))],
            VARIOUS_ARTISTS
        );

        let with_album_artist = [
            ("Bo/CD1/1.mp3", tagged("Un", Some("Divers"), "BO")),
            ("Bo/CD2/1.mp3", tagged("Deux", Some("Divers"), "BO")),
            ("Bo/CD2/2.mp3", tagged("Trois", None, "BO")),
        ];
        let g = album_groups(with_album_artist.iter().map(|(p, t)| (*p, t)));
        assert_eq!(g.len(), 1, "les disques sont un seul album");
        assert_eq!(g[&("Bo".into(), album_key("BO"))], "Divers");

        // même nom d'album dans deux dossiers : deux albums
        let two = [
            ("A/1.mp3", tagged("X", None, "Greatest Hits")),
            ("B/1.mp3", tagged("Y", None, "Greatest Hits")),
        ];
        assert_eq!(album_groups(two.iter().map(|(p, t)| (*p, t))).len(), 2);
    }

    #[test]
    fn album_tague_prend_l_artiste_de_l_album() {
        let t = tagged("Orelsan feat. Damso", Some("Orelsan"), "Civilisation");
        let r = recognize("x/b.mp3", Some(&t), DirContext::default()).unwrap();
        assert!(matches!(r, Recognized::Track { artist: Some(ref a), .. } if a == "Orelsan"));
        let t = tagged("Orelsan feat. Damso", None, "Civilisation");
        let r = recognize("x/b.mp3", Some(&t), DirContext::default()).unwrap();
        assert!(matches!(r, Recognized::Track { artist: Some(ref a), .. } if a == "Orelsan"));
    }

    #[test]
    fn pas_un_media() {
        assert!(video("Film.srt").is_none());
        assert!(video("cover.jpg").is_none());
        assert!(video("._Film.mkv").is_none());
        assert_eq!(file_kind("FILM.MKV"), FileKind::Video);
    }
}
