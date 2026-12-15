# Contrat des messages : TV, téléphone et cœur

Liste de **tous** les messages échangés, avec leur sens et un exemple. La TV
et le téléphone ne se parlent jamais : chacun parle au cœur, qui est la seule
source de vérité et pousse les mêmes événements à tous les appareils.

- Le détail des routes (droits, erreurs) est dans `docs/dev/protocol.md`.
- Les exemples complets sont les fichiers de `fixtures/` : ils sont vérifiés
  côté Rust (`crates/api/tests/contract.rs`) et côté Dart
  (`packages/client/test/contract_test.dart`). En cas de doute, c'est la
  fixture qui fait foi.

## Transports

| Transport | Qui | Pour quoi |
|---|---|---|
| mDNS / Zeroconf `_mediacenter._tcp.local.` | cœur → réseau local | le téléphone trouve le media center (TXT : `version`, `api=/api`) |
| HTTP `http://<ip>:7878/api/...` | TV et téléphone → cœur | **commandes** (une requête = une action, réponse immédiate, erreurs typées) |
| WebSocket `GET /api/ws` | cœur → TV et téléphones | **événements temps réel** `{"type", "data"}` ; le client peut aussi envoyer `ping`, `input`, `command` |
| SSE `GET /api/tv/events` | cœur → TV | état d'appairage de la TV (`tv/status`) |
| HTTP images `GET /api/media/{id}/poster` | TV et téléphone → cœur | affiches (cache local du cœur) |

Authentification : le téléphone envoie `Authorization: Bearer <jeton>` (ou
`?token=` sur `/api/ws`). La TV tourne sur la même machine que le cœur et est
reconnue à la boucle locale, sans jeton.

Erreur, pour toutes les commandes :

```json
{"error": {"code": "pairing_code_invalid", "message": "Code d'appairage incorrect.", "details": {"attempts_left": 4}}}
```

Les apps se basent sur `code`, jamais sur `message`.

Légende des sens : **TV → C** (app TV vers le cœur), **Tél → C** (téléphone
vers le cœur), **C → TV**, **C → Tél**, **C → tous**.

## 1. Connexion et appairage

| Message | Sens | Champs | Exemple / fixture |
|---|---|---|---|
| `GET /api/health` | TV, Tél → C | — → `status`, `version` ; `503 starting` tant que la base n'est pas prête | `health/ok.json` |
| `POST /api/tv/connect` | TV → C | `model`, `platform`, `app_version` → `tv_session_id`, `lan_ip`, `pairing` (`code`, `expires_in_s`, `attempts_left`, `qr.payload`) | `tv/connect_request.json`, `tv/connect_response.json` |
| `POST /api/tv/pairing/refresh` | TV → C | `tv_session_id` → nouveau `pairing` | `tv/refresh_*.json` |
| `GET /api/tv/events` (SSE `status`) | C → TV | `phase` (`pairing` / `paired` / `ready`), `pairing`, `device`, `active_profile`, `profiles` | `tv/status.json` |
| `POST /api/tv/unpair` | TV → C | `tv_session_id` → `204` | `tv/unpair_request.json` |
| `POST /api/remote/pair` | Tél → C | `code`, `device` (`name`, `install_id`, `platform`) → `token`, `expires_at`, `device` (`id`, `name`) | `pairing/request.json`, `pairing/response.json` |
| `pairing.completed` (WS) | C → tous | `id`, `name` du téléphone | `{"type": "pairing.completed", "data": {"id": 1, "name": "Pixel 7"}}` |
| `GET /api/devices` | TV, Tél → C | → `devices` : `id`, `name`, `platform`, `paired_at`, `expires_at`, `last_seen_at`, `current` | `{"devices": [{"id": 1, "name": "Pixel 7", "platform": "android", "paired_at": "2026-11-07T18:31:12Z", "expires_at": "2026-12-07T18:31:12Z", "last_seen_at": null, "current": false}]}` |
| `DELETE /api/devices/{id}` | TV, Tél → C | → `204` (révocation) | |
| `DELETE /api/session` | Tél → C | → `204` : le téléphone se désappaire | |
| `device.revoked` (WS) | C → tous | `device_id` ; le WebSocket du téléphone révoqué reçoit `{"type": "error", "data": {"code": "unauthorized"}}` puis se ferme | `{"type": "device.revoked", "data": {"device_id": 1}}` |

QR code : `http://<ip>:7878/remote/?sid=<session>&code=<code>`, l'adresse de la télécommande web servie par le cœur (l'app Android lit le même QR ; l'ancien `mediacenter://pair?host=…` est encore accepté).
Code : 6 chiffres, aléatoire sûr, usage unique, 5 minutes, 5 essais
(`pairing_code_invalid`, `pairing_code_expired`, `pairing_too_many_attempts`).
Jeton : 30 jours, gardé par le téléphone dans le Keystore Android / le
Keychain iOS ; inconnu, révoqué ou expiré → `401 unauthorized` et retour à
l'appairage.

## 2. Comptes et session

| Message | Sens | Champs | Fixture |
|---|---|---|---|
| `GET /api/profiles` | TV, Tél → C | → `guest`, `can_create`, `profiles` | `profiles/list.json` |
| `POST /api/profiles` | TV, Tél → C | `name`, `icon`, `language`, `age`, `is_restricted`, `pin`?, `adult_pin`? | `profiles/create_*.json` |
| `PATCH` / `DELETE /api/profiles/{id}` | TV, Tél → C | voir `protocol.md` | `profiles/update_*.json`, `profiles/delete_request.json` |
| `GET /api/session` | TV, Tél → C | → `device`, `profile` | `session/current.json` |
| `POST /api/session/profile` | TV, Tél → C | `{"type": "guest"}` ou `{"type": "account", "profile_id", "pin"?}` | `session/select_*.json` |
| `profile.changed` (WS) | C → tous | `profile` (ou `null`) | `{"type": "profile.changed", "data": {"profile": null}}` |
| `preferences.changed` (WS) | C → tous | `profile_id` | |

## 3. Télécommande

| Message | Sens | Champs | Exemple / fixture |
|---|---|---|---|
| `POST /api/remote/input` (ou WS `{"type": "input", "key"}`) | Tél → C | `key` : `up`, `down`, `left`, `right`, `ok`, `back`, `home`, `menu`, `info`, `play_pause` | `remote/input_request.json` |
| `input` (WS) | C → TV | `key` ; la TV la traite comme une touche du clavier | `{"type": "input", "data": {"key": "up"}}` |
| `POST /api/remote/text` | Tél → C | `value`, `done` | `remote/text_request.json` |
| `remote.text` (WS) | C → TV | `text`, `done` | |
| `POST /api/remote/shortcut` | Tél → C | `shortcut` (`profile`, `switch_profile`, `language`), `language`? | `remote/shortcut_request.json` |
| `remote.shortcut` (WS) | C → TV | idem | |
| `POST /api/tv/text-input` | TV → C | champ qui a le focus : `active`, `id`, `label`, `value`, `obscure`, `keyboard` | `tv/text_input_request.json` |
| `text_input` (WS) | C → Tél | idem ; le téléphone ouvre son clavier | |
| `POST /api/player/command` (ou WS `{"type": "command", "command"}`) | TV, Tél → C | `action` : `play`, `pause`, `toggle`, `stop`, `next`, `previous`, `seek` (`position_s`), `seek_relative` (`delta_s`), `volume` (`level`), `volume_up`, `volume_down`, `mute`, `unmute`, `audio_track` (`id`), `subtitle_track` (`id` ou `null`), `subtitle_delay` (`delay_ms`), `shuffle` (`enabled`), `repeat` (`mode`) → `player/state.json` | `player/command_request.json` |

## 4. Médiathèque

| Message | Sens | Champs | Fixture |
|---|---|---|---|
| `GET /api/home` | TV, Tél → C | reprise, derniers ajouts, favoris, rubriques | |
| `GET /api/media` | TV, Tél → C | `kind`, `parent_id`, `list`, `q`, `genre`, `year`, `max_age`, `sort`, `limit`, `offset` → `items`, `total` | `media/list.json` |
| `GET /api/media/genres`, `/years` | TV, Tél → C | valeurs des filtres avec leur nombre | |
| `GET /api/media/{id}` | TV, Tél → C | fiche, fil d'Ariane, progression, favori | `media/get_response.json` |
| `PUT` / `DELETE /api/media/{id}/favorite`, `/watchlist` | TV, Tél → C | `204` | |
| `GET /api/library/scan`, `DELETE /api/library/scan` | TV → C | scan en cours / bilan ; annulation | `library/scan_status.json` |
| `library.scan_progress` (WS) | C → tous | même objet que `GET /api/library/scan`, chaque seconde | `events/library_scan_progress.json` |
| `library.updated` (WS) | C → tous | bilan final : les listes se rechargent | |
| `source.status` (WS) | C → tous | `source_id`, `status` | |

La navigation est propre à chaque appareil : ouvrir une fiche sur le
téléphone ne change rien sur la TV.

## 5. Lecture et file d'attente

| Message | Sens | Champs | Fixture |
|---|---|---|---|
| `POST /api/player/play` | TV, Tél → C | un seul de `media_id`, `queue_item_id`, `playlist_id` ; `resume` | `player/play_request.json` |
| `player.command` (WS) | C → TV | `action: load` (`now_playing`, `start_s`), puis `play`, `pause`, `seek`, `volume`… | `events/player_command_load.json` |
| `POST /api/player/state` | TV → C | état réel du lecteur | `player/state_request.json` |
| `player.state` (WS) | C → tous | `status`, `now_playing`, `position_s`, `duration_s`, `volume`, pistes audio / sous-titres | `player/state.json` |
| `GET /api/queue` | TV, Tél → C | → `items` (`id` propre à la file, `position`, `media`), `current_item_id` | `queue/list.json` |
| `POST /api/queue` | TV, Tél → C | `media_ids`, `mode` (`append`, `next`, `replace`) | `queue/add_request.json` |
| `PATCH /api/queue/{id}` | TV, Tél → C | `position` | |
| `DELETE /api/queue/{id}`, `DELETE /api/queue` | TV, Tél → C | `204` | |
| `queue.changed` (WS) | C → tous | `current_item_id`, `length` ; les clients relisent `GET /api/queue` | |

### `player.state` en détail

Poussé par le cœur à l'ouverture du WebSocket, puis à chaque changement
(lecture, pause, suivant, seek, volume, pistes) ; c'est aussi la réponse de
`POST /api/player/play` et `POST /api/player/command`.

| Champ | Type | Sens |
|---|---|---|
| `status` | `stopped`, `loading`, `playing`, `paused`, `ended`, `error` | état du lecteur |
| `now_playing.media` | média (`id`, `kind`, `title`, `poster_url`, `duration_s`…) | ce qui est lu ; `kind` donne le type (`movie`, `episode`, `track`, `podcast_episode`) |
| `now_playing.title`, `now_playing.queue_item_id` | texte, entier | titre affiché, élément de la file |
| `position_s`, `duration_s` | secondes | position au moment de `updated_at` |
| `updated_at` | ISO 8601 | horodatage de l'état |
| `volume`, `muted` | 0–100, booléen | |
| `shuffle`, `repeat` | booléen, `off` / `one` / `all` | |
| `audio_tracks`, `subtitle_tracks` | `[{id, lang, title, codec, audio_description}]` | pistes proposées |
| `audio_track`, `subtitle_track` | id ou `null` | pistes choisies |

```json
{"type": "player.state", "data": {"status": "playing", "now_playing": {"media": {"id": 2, "kind": "movie", "title": "Sintel", "duration_s": 888}, "title": "Sintel", "queue_item_id": 4}, "position_s": 312.5, "duration_s": 888.0, "volume": 80, "muted": false, "shuffle": false, "repeat": "off", "audio_tracks": [{"id": 1, "lang": "en", "title": "English"}], "subtitle_tracks": [{"id": 1, "lang": "fr", "title": "Français"}], "audio_track": 1, "subtitle_track": null, "updated_at": "2026-11-07T18:31:12Z"}}
```

Le téléphone interpole la position entre deux messages à partir de l'heure
de réception (pas de `updated_at` : l'horloge du téléphone peut différer de
celle du cœur) et se recale à chaque `player.state`.

## 6. Envoyer vers la télé

| Message | Sens | Champs |
|---|---|---|
| `POST /api/player/cast` | Tél → C | `url`, `kind` (`video` / `audio`), `title`? |
| `POST /api/player/cast/upload?name=` | Tél → C | corps brut (500 Mo max) |

## 7. Extensions

| Message | Sens | Champs |
|---|---|---|
| `GET /api/extensions`, `POST`, `PATCH`, `DELETE` | TV → C | voir `protocol.md` |
| `extension.status` (WS) | C → tous | `extension_id`, `status`, `message` |

## Correspondance avec le cahier des charges

Le cahier des charges nomme certains messages autrement. Le protocole du cœur
garde ses noms (déjà vérifiés par les tests de contrat des deux côtés) :

| Cahier des charges | Protocole du cœur |
|---|---|
| `_monproduit._tcp` | `_mediacenter._tcp` |
| `pairing.code` | `pairing` dans `tv/connect_response`, `tv/status` |
| `input.key` | `input` (WS) / `POST /api/remote/input` |
| `playback.state` | `player.state` |
| `playback.started` | `player.command` avec `action: load` |
| `library.query` / `library.results` | `GET /api/media` (paramètres → `items`) |
| `library.filters` | `GET /api/media/genres`, `/years` (pas encore de description générique des filtres) |
| `media.details` | `GET /api/media/{id}` |
| `media.extra_info` (notes OMDb) | pas encore fourni par le cœur |
| `ui.show_details` | pas encore fourni par le cœur |
| `queue.add` (`now`, `next`, `end`) | `POST /api/queue` (`replace` + lecture, `next`, `append`) |
| `queue.move` / `queue.remove` / `queue.clear` / `queue.play` | `PATCH` / `DELETE /api/queue/{id}`, `DELETE /api/queue`, `POST /api/player/play` (`queue_item_id`) |
| `queue.updated` | `queue.changed` |
| `version` de la file (conflits) | pas encore fourni par le cœur |
| notification « Reçu de <nom> » | pas encore fourni par le cœur (`player.cast` lit directement) |

Les lignes « pas encore fourni » sont des évolutions du cœur à prévoir avant
les fonctions correspondantes des apps.

## Architecture des modules

Les deux apps partagent `packages/client` (client HTTP typé, modèles,
`ApiException`, faux serveur pour les tests) et `packages/design_system`
(couleurs, textes, focus, Gloubi). Chaque fonction vit dans son dossier, avec
son écran et sa logique ; les dépendances au monde extérieur (HTTP, WebSocket,
stockage, mDNS, caméra) sont injectées pour que les tests tournent sans cœur
ni réseau.

### App TV (`apps/tv/lib`)

| Module | Rôle |
|---|---|
| `pairing/` | connexion au cœur, code + QR + compte à rebours, flux `tv/events` |
| `accounts/` | « Qui regarde ? », création de compte, PIN |
| `library/` | accueil, rubriques, recherche et filtres, fiche d'un film ou d'un épisode (`media_details`), page d'une série, d'un artiste ou d'un album avec saisons, épisodes, albums et morceaux (`media_browse`) |
| `player/` | lecteur plein écran piloté par `player.command`, pistes, état publié |
| `remote/` | touches et textes de la télécommande traités comme le clavier |
| `settings/` | réglages : dossiers et scan (`sources_screen`) |
| `api/` | routes utilisées par la TV, au-dessus de `epikodi_client` |
| `widgets/`, `l10n/` | composants communs, textes FR / EN |

### App téléphone (`apps/remote/lib`)

| Module | Rôle |
|---|---|
| `pairing/` | choix du media center, scan du QR, saisie du code |
| `storage/` | jeton (Keystore / Keychain), adresse du serveur, `install_id` |
| `connected/` | connexion établie, reconnexion, écran « TV injoignable » |
| `remote/` | pavé, clavier, raccourcis, événements `/api/ws` |
| `features/browse/` | médiathèque : onglets, recherche, page d'un média, façons de lire (`library_api` pour les routes) |
| `features/playback/` | état de lecture partagé (`playback_controller`), mini-lecteur, lecteur plein écran |
| `features/queue/` | file d'attente du cœur |
| `widgets/`, `l10n/` | composants communs, textes FR / EN |

### État de lecture partagé (téléphone)

```
ConnectedScreen ── crée une fois ──> PlaybackController (ChangeNotifier)
   │   WebSocket : player.state ──> apply()   connexion coupée ──> connected = false
   └─ PlaybackScope (InheritedNotifier) ── donne le même objet à :
        ├─ onglet Télécommande
        ├─ onglet Médiathèque (Navigator imbriqué : ses pages restent ouvertes)
        ├─ MiniPlayer (au-dessus des onglets, toujours visible)
        └─ PlayerScreen (plein écran, ouvert par-dessus ; le fermer ne coupe rien)
```

La lecture tourne dans le cœur : les écrans ne sont que des vues de
`player.state`. Changer d'onglet, ouvrir une page ou le lecteur ne recrée
jamais l'état et n'envoie aucune commande.
