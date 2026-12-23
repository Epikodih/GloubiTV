import 'package:epikodi_client/epikodi_client.dart';

/// Routes de comptes / session / médiathèque, utilisées par la TV uniquement.
///
/// Ce fichier vit dans l'app TV. Il ne refait aucun HTTP : tout passe par
/// l'[ApiClient] du package partagé `epikodi_client`, qui gère le JSON,
/// le token Bearer, le timeout et lève des [ApiException] typées
/// (status, code, message).
///
///     final client = EpikodiClient(baseUrl: '...');   // shared
///     final api = Api(client.http);                    // TV
///
/// Le token de la TV (reçu à /api/tv/connect) est celui de l'[ApiClient] :
/// il est envoyé automatiquement à chaque requête.
///
/// Routes :
/// - POST  /api/session/profile -> choisir un compte (PIN) ou l'invité
/// - POST  /api/profiles        -> créer un compte (devient actif)
/// - PATCH /api/profiles/{id}   -> modifier un compte (PIN si restriction d'âge)
/// - GET   /api/media           -> médias du compte actif (catégorie,
///                                  favoris, « À regarder », recherche)
/// - POST  /api/player/play     -> lancer un média sur la TV
class Api {
  const Api(this._client);

  final ApiClient _client;

  /// Adresse du serveur sans « / » final : sert à construire l'URL des
  /// affiches (`'$baseUrl$poster_url'`).
  String get baseUrl =>
      _client.baseUrl.toString().replaceFirst(RegExp(r'/+$'), '');

  // ---------------------------------------------------------------- comptes

  /// Choisit un compte existant (avec son [pin] si besoin) ou l'invité.
  /// Renvoie le compte actif. Lève [ApiException] (ex. mauvais PIN).
  Future<Map<String, dynamic>> selectProfile({
    Object? profileId,
    String? pin,
    bool guest = false,
  }) async {
    final json = await _client.post(
      '/api/session/profile',
      body: guest
          ? {'type': 'guest'}
          : {
              'type': 'account',
              'profile_id': profileId,
              if (pin != null) 'pin': pin,
            },
    );
    return _activeProfile(json);
  }

  /// Crée un compte. Le serveur le rend actif tout de suite.
  Future<Map<String, dynamic>> createProfile({
    required String name,
    required String icon,
    required String language,
    required int age,
    required bool isRestricted,
    String? pin,
    String? adultPin,
  }) async {
    final json = await _client.post('/api/profiles', body: {
      'name': name,
      'icon': icon,
      'language': language,
      'age': age,
      'is_restricted': isRestricted,
      // Obligatoire pour un compte non restreint (create_request.json).
      if (pin != null) 'pin': pin,
      // PIN d'un adulte existant : demandé pour un compte non restreint dès
      // qu'un adulte existe (un enfant ne se crée pas de compte adulte).
      if (adultPin != null) 'adult_pin': adultPin,
    });
    return _activeProfile(json);
  }

  /// Modifie un compte et renvoie le compte à jour.
  /// [icon] : `avatar_0X` (couleur prédéfinie) ou `file:<chemin>` (photo).
  /// [pin] : requis quand on touche à la restriction d'âge. Le serveur doit
  /// le vérifier et répondre avec le code `pin_invalid` s'il est faux
  /// (lève alors une [ApiException]).
  Future<Map<String, dynamic>> updateProfile(
    Object id, {
    required String name,
    required String icon,
    required int age,
    required bool isRestricted,
    required String language,
    String? pin,
  }) async {
    final json = await _client.patch('/api/profiles/$id', body: {
      'name': name,
      'icon': icon,
      'age': age,
      'is_restricted': isRestricted,
      'language': language,
      if (pin != null) 'pin': pin,
    });
    return _activeProfile(json);
  }

  /// Nouveau code PIN du compte actif (`PATCH /api/profiles/{id}` avec
  /// `new_pin`), après un PIN effacé par `epikodi-core reset-pin` : le
  /// compte, déjà ouvert, n'a pas d'ancien PIN à donner.
  Future<Map<String, dynamic>> setNewPin(Object id, String newPin) async {
    final json =
        await _client.patch('/api/profiles/$id', body: {'new_pin': newPin});
    return _activeProfile(json);
  }

  /// Supprime un compte (`DELETE /api/profiles/{id}`). Lève [ApiException]
  /// (`profile_not_found`, `pin_invalid`…).
  /// [pin] : PIN d'un adulte, demandé dès qu'un adulte existe
  /// (profiles/delete_request.json).
  Future<void> deleteProfile(Object id, {String? pin}) async {
    await _client.delete('/api/profiles/$id',
        body: pin == null ? null : {'pin': pin});
  }

  /// Retour à « Qui regarde ? » : plus de profil actif
  /// (`DELETE /api/session/profile`). Une erreur est ignorée : au pire,
  /// l'ancien profil reste actif jusqu'au prochain choix.
  Future<void> clearProfile() async {
    try {
      await _client.delete('/api/session/profile');
    } on ApiException {
      // serveur injoignable : sans conséquence ici
    }
  }

  // ------------------------------------------------------------ médiathèque

  /// Médias du compte actif (le serveur filtre déjà selon l'âge).
  /// Le serveur répond { "items": [ ... ], "total", "limit", "offset" }
  /// (voir fixtures/media/list.json et ses règles dans fixtures/README.md).
  ///
  /// Filtres facultatifs, qui se combinent :
  /// - [kind] : `movie`, `series`, `artist`, `podcast`… ;
  /// - [list] : `favorites` ou `watchlist` (listes du profil) ;
  /// - [query] : recherche dans tout le media center (titre) ;
  /// - [genre] : un genre exact (`genres` du média) ;
  /// - [maxAge] : classification maximale (`age_rating` ≤ [maxAge]) ;
  /// - [parentId] : le contenu d'un média (saisons d'une série, épisodes
  ///   d'une saison, albums et morceaux seuls d'un artiste, morceaux d'un
  ///   album), dans l'ordre (`sort_number`).
  Future<List<Map<String, dynamic>>> fetchMedia({
    Object? parentId,
    String? kind,
    String? list,
    String? query,
    String? genre,
    int? maxAge,
  }) async {
    final q = query?.trim() ?? '';
    final json = await _client.get('/api/media', query: {
      if (parentId != null) ...{'parent_id': parentId, 'limit': 500},
      if (kind != null) 'kind': kind,
      if (list != null) 'list': list,
      if (q.isNotEmpty) 'q': q,
      if (genre != null) 'genre': genre,
      if (maxAge != null) 'max_age': maxAge,
    });
    final items = json['items'] as List? ?? const [];
    return items.whereType<Map<String, dynamic>>().toList();
  }

  /// Médias commencés et pas finis, du plus récent au plus ancien
  /// (`GET /api/media/continue`, vide pour un invité). Chacun garde sa
  /// `progress` ; ceux à peine lancés (rien à reprendre) sont écartés.
  ///
  /// Un épisode reçoit aussi `card_title` (« S1 E2 · Ma série ») et, sans
  /// image à lui, l'affiche de sa série : son titre seul ne dit pas d'où il
  /// vient.
  Future<List<Map<String, dynamic>>> fetchContinue() async {
    final json =
        await _client.get('/api/media/continue', query: {'limit': 100});
    final started = [
      for (final c in json['items'] as List? ?? const [])
        if (c
            case {
              'media': final Map<String, dynamic> media,
              'progress': {'resume_at_s': final num at} && final Map progress,
            } when at > 0)
          {...media, 'progress': progress},
    ];
    return Future.wait(started.map(_withParentTitle));
  }

  Future<Map<String, dynamic>> _withParentTitle(
      Map<String, dynamic> media) async {
    if (media['parent_id'] == null) return media;
    try {
      final detail = await fetchMediaDetail(media['id']);
      final parents = (detail['ancestors'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();
      if (parents.isEmpty) return media;
      final root = parents.first;
      final season = parents
          .where((p) => p['kind'] == 'season')
          .map((p) => p['sort_number'])
          .firstOrNull;
      final n = media['sort_number'];
      final number = [
        if (season is num) 'S$season',
        if (n is num) 'E$n',
      ].join(' ');
      return {
        ...media,
        'card_title': [
          if (number.isNotEmpty) number,
          '${root['title']}',
        ].join(' · '),
        'poster_url': media['poster_url'] ?? root['poster_url'],
      };
    } catch (_) {
      return media; // son titre seul
    }
  }

  /// Fiche d'un média : champs de la liste, plus `overview`,
  /// `in_favorites` et `in_watchlist` (voir fixtures/media/get_response.json).
  Future<Map<String, dynamic>> fetchMediaDetail(Object id) =>
      _client.get('/api/media/$id');

  /// Ajoute ([add]) ou retire un média d'une liste du profil :
  /// [list] vaut `favorite` ou `watchlist`.
  /// PUT / DELETE /api/media/{id}/{list}, réponse 204.
  Future<void> setInList(Object id, String list, bool add) async {
    assert(list == 'favorite' || list == 'watchlist');
    final path = '/api/media/$id/$list';
    if (add) {
      await _client.put(path);
    } else {
      await _client.delete(path);
    }
  }

  // ------------------------------------------------- dossiers (paramètres)

  /// Dossiers que le media center scanne (voir fixtures/sources/list.json).
  Future<List<Map<String, dynamic>>> fetchSources() async {
    final json = await _client.get('/api/sources');
    final list = json['sources'] as List? ?? const [];
    return list.whereType<Map<String, dynamic>>().toList();
  }

  /// Ajoute un dossier ([uri] : `file:///…` ou `smb://…`). Le serveur lance
  /// un premier scan et renvoie le dossier créé.
  Future<Map<String, dynamic>> addSource(String uri, {String? name}) =>
      _client.post('/api/sources', body: {
        if (name != null) 'name': name,
        'uri': uri,
      });

  /// Retire un dossier (ses médias quittent la médiathèque).
  Future<void> removeSource(Object id) => _client.delete('/api/sources/$id');

  /// Relance le scan (en arrière-plan côté serveur) : seulement les dossiers
  /// [uris], ou **tous** les dossiers si [uris] est null ou vide (pas de corps).
  /// POST /api/sources/scan ; renvoie les dossiers dont le scan démarre.
  /// [reset] : scan depuis zéro, la médiathèque est vidée puis tous les
  /// dossiers sont rescannés (progression, favoris et playlists perdus).
  Future<List<Map<String, dynamic>>> scanSources(
      {List<String>? uris, bool reset = false}) async {
    final json = await _client.post('/api/sources/scan',
        body: reset
            ? {'reset': true}
            : (uris == null || uris.isEmpty)
                ? null
                : {'uris': uris});
    final list = json['scanning'] as List? ?? const [];
    return list.whereType<Map<String, dynamic>>().toList();
  }

  // ---------------------------------------------------------------- lecture

  /// Demande au cœur de lire [mediaId] sur la TV (toutes ses feuilles : une
  /// série reprend au premier épisode non vu). [resume] reprend là où le
  /// profil s'était arrêté.
  ///
  /// Le cœur répond avec l'état du lecteur, puis envoie à la TV l'événement
  /// `player.command` (`load`) qui ouvre le lecteur : la TV ne choisit jamais
  /// seule ce qu'elle lit. Rien à lire : [ApiException] `nothing_to_play`.
  ///
  /// « Lire » lit dans l'ordre (`shuffle: false`, le mode aléatoire est
  /// coupé) ; [playShuffled] mélange.
  /// [keepShuffle] : garde le mode aléatoire en cours, au lieu de le couper.
  /// [replaceQueue] vide la suite de la file ; [currentNext] fait revenir le
  /// média en cours juste après.
  Future<void> play(Object mediaId,
          {bool resume = true,
          bool keepShuffle = false,
          bool replaceQueue = false,
          bool currentNext = false}) =>
      _client.post('/api/player/play', body: {
        'media_id': mediaId,
        'resume': resume,
        if (!keepShuffle) 'shuffle': false,
        if (replaceQueue) 'replace_queue': true,
        if (currentNext) 'current_next': true,
      });

  /// Ce que la TV lit (`now_playing` de `GET /api/player`), sinon `null`.
  Future<Map<String, dynamic>?> nowPlaying() async {
    final now = (await _client.get('/api/player'))['now_playing'];
    return now is Map<String, dynamic> ? now : null;
  }

  /// Ajoute [mediaId] (toutes ses feuilles : une série entière, un album)
  /// à la file du cœur : [next] juste après le média en cours (« Lire
  /// ensuite »), sinon à la fin (« Ajouter à la file »). POST /api/queue.
  Future<void> enqueue(Object mediaId, {bool next = false}) =>
      _client.post('/api/queue', body: {
        'media_ids': [mediaId],
        'mode': next ? 'next' : 'append',
      });

  /// File d'attente (`GET /api/queue`) : `items` dans l'ordre de lecture et
  /// `current_item_id` ; ce qui précède est l'historique.
  Future<Map<String, dynamic>> fetchQueue() => _client.get('/api/queue');

  Future<void> playQueueItem(Object? itemId) =>
      _client.post('/api/player/play', body: {'queue_item_id': itemId});

  Future<void> removeFromQueue(Object? itemId) =>
      _client.delete('/api/queue/$itemId');

  Future<void> clearQueue() => _client.delete('/api/queue');

  Future<void> setShuffle(bool enabled) => _client.post('/api/player/command',
      body: {'action': 'shuffle', 'enabled': enabled});

  /// Lecture aléatoire : le cœur active le mélange et part d'un élément
  /// tiré au sort (`shuffle: true`).
  Future<void> playShuffled(Object mediaId, {bool replaceQueue = false}) =>
      _client.post('/api/player/play', body: {
        'media_id': mediaId,
        'resume': false,
        'shuffle': true,
        if (replaceQueue) 'replace_queue': true,
      });

  // ------------------------------------------------- préférences, thèmes

  /// Préférences du profil actif (`GET /api/me/preferences`), dont `theme`.
  Future<Map<String, dynamic>> fetchPreferences() async {
    final json = await _client.get('/api/me/preferences');
    final p = json['preferences'];
    return p is Map<String, dynamic> ? p : const {};
  }

  /// Change le thème du profil actif (le cœur vérifie qu'il existe).
  Future<void> setTheme(String id) =>
      _client.patch('/api/me/preferences', body: {'theme': id});

  // --------------------------------------------------------------- accueil

  /// Widgets des extensions pour l'accueil (`widgets` de `GET /api/home`) :
  /// `[{extension_id, name, content}]`, `content` étant la carte à afficher.
  Future<List<Map<String, dynamic>>> fetchWidgets() async {
    final json = await _client.get('/api/home');
    final list = json['widgets'] as List? ?? const [];
    return list.whereType<Map<String, dynamic>>().toList();
  }

  /// Informations ajoutées par les extensions `metadata` sur une fiche
  /// (notes, récompenses…). Liste vide si aucune extension ne répond.
  Future<List<Map<String, dynamic>>> fetchMediaExtra(Object id) async {
    final json = await _client.get('/api/media/$id/extra');
    final list = json['extra'] as List? ?? const [];
    return list.whereType<Map<String, dynamic>>().toList();
  }

  // ------------------------------------------------------------ extensions

  /// Extensions installées (voir `ExtensionView` dans le protocole).
  Future<List<Map<String, dynamic>>> fetchExtensions() async {
    final json = await _client.get('/api/extensions');
    final list = json['extensions'] as List? ?? const [];
    return list.whereType<Map<String, dynamic>>().toList();
  }

  /// Paquets du catalogue local (`installed_version` si déjà installé).
  Future<List<Map<String, dynamic>>> fetchCatalog() async {
    final json = await _client.get('/api/extensions/catalog');
    final list = json['extensions'] as List? ?? const [];
    return list.whereType<Map<String, dynamic>>().toList();
  }

  /// Ce que demande un paquet ([path] : dossier, `.zip` ou `.mcx` sur la
  /// machine du media center), avant d'accepter ses permissions.
  Future<Map<String, dynamic>> inspectExtension(String path) =>
      _client.post('/api/extensions/inspect', body: {'path': path});

  /// Installe et démarre tout de suite, avec les permissions acceptées.
  Future<Map<String, dynamic>> installExtension(
          String path, List<String> permissions) =>
      _client.post('/api/extensions',
          body: {'path': path, 'accept_permissions': permissions});

  /// Met à jour à chaud depuis le paquet [path].
  Future<Map<String, dynamic>> updateExtension(
          String id, String path, List<String> permissions) =>
      _client.post('/api/extensions/${Uri.encodeComponent(id)}/update',
          body: {'path': path, 'accept_permissions': permissions});

  /// Active / désactive, ou change les réglages.
  Future<Map<String, dynamic>> patchExtension(String id,
          {bool? enabled, Map<String, dynamic>? settings}) =>
      _client.patch('/api/extensions/${Uri.encodeComponent(id)}', body: {
        if (enabled != null) 'enabled': enabled,
        if (settings != null) 'settings': settings,
      });

  /// Désinstalle (et efface les données de l'extension).
  Future<void> uninstallExtension(String id) =>
      _client.delete('/api/extensions/${Uri.encodeComponent(id)}');

  /// Bouton d'un widget ou d'une notification. Renvoie la carte à jour.
  Future<Map<String, dynamic>> extensionAction(String id, String action) =>
      _client.post('/api/extensions/${Uri.encodeComponent(id)}/action',
          body: {'action': action});

  /// Extensions « source » actives (vide pour un profil restreint).
  Future<List<Map<String, dynamic>>> fetchExtensionSources() async {
    final json = await _client.get('/api/extensions/sources');
    final list = json['sources'] as List? ?? const [];
    return list.whereType<Map<String, dynamic>>().toList();
  }

  /// Contenu d'un dossier d'une source : `{items, has_more, page}`.
  Future<Map<String, dynamic>> browseSource(String id,
          {String path = '/', int page = 1}) =>
      _client.get('/api/extensions/${Uri.encodeComponent(id)}/browse',
          query: {'path': path, 'page': page});

  /// Recherche dans une source.
  Future<Map<String, dynamic>> searchSource(String id, String q,
          {int page = 1}) =>
      _client.get('/api/extensions/${Uri.encodeComponent(id)}/search',
          query: {'q': q, 'page': page});

  /// Fiche d'un élément d'une source.
  Future<Map<String, dynamic>> sourceItem(String id, String itemId) =>
      _client.get('/api/extensions/${Uri.encodeComponent(id)}/item',
          query: {'item_id': itemId});

  /// Lit un élément d'une source sur la TV (le cœur ouvre le lecteur).
  Future<void> playSourceItem(String id, String itemId) =>
      _client.post('/api/extensions/${Uri.encodeComponent(id)}/play',
          body: {'item_id': itemId});

  // ----------------------------------------------------------------- interne

  /// Réponse { "profile": {...}, "token": "..." } ou le compte directement.
  /// Si le serveur renvoie un nouveau token, on le garde pour la suite.
  Map<String, dynamic> _activeProfile(Map<String, dynamic> json) {
    final token = json['token'];
    if (token is String) _client.token = token;
    final profile = json['profile'];
    return profile is Map<String, dynamic> ? profile : json;
  }
}
