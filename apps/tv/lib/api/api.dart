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
  Future<List<Map<String, dynamic>>> scanSources({List<String>? uris}) async {
    final json = await _client.post('/api/sources/scan',
        body: (uris == null || uris.isEmpty) ? null : {'uris': uris});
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
  Future<void> play(Object mediaId, {bool resume = true}) =>
      _client.post('/api/player/play',
          body: {'media_id': mediaId, 'resume': resume, 'shuffle': false});

  /// Ajoute [mediaId] (toutes ses feuilles : une série entière, un album)
  /// à la file du cœur : [next] juste après le média en cours (« Lire
  /// ensuite »), sinon à la fin (« Ajouter à la file »). POST /api/queue.
  Future<void> enqueue(Object mediaId, {bool next = false}) =>
      _client.post('/api/queue', body: {
        'media_ids': [mediaId],
        'mode': next ? 'next' : 'append',
      });

  /// Lecture aléatoire : le cœur active le mélange et part d'un élément
  /// tiré au sort (`shuffle: true`).
  Future<void> playShuffled(Object mediaId) => _client.post('/api/player/play',
      body: {'media_id': mediaId, 'resume': false, 'shuffle': true});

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
