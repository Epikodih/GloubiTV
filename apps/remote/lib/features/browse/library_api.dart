import 'package:epikodi_client/epikodi_client.dart';

/// Un média tel que le cœur l'envoie (`media/list.json`, `media/get_response.json`).
typedef Media = Map<String, dynamic>;

/// Où ajouter un média dans la file (`POST /api/queue`, `mode`).
enum QueueWhere {
  /// Juste après le média en cours (« Lire ensuite »).
  next('next'),

  /// À la fin (« Ajouter à la file »).
  end('append');

  const QueueWhere(this.mode);
  final String mode;
}

/// Routes de la médiathèque, de la file et du lecteur utilisées par le
/// téléphone. Tout vient du cœur : rien n'est gardé ni codé en dur ici.
///
/// Parcourir la médiathèque ne change rien sur la TV : seules les routes de
/// lecture ([play], [enqueue], [command]) agissent sur ce qu'elle affiche.
class LibraryApi {
  LibraryApi(this._client);

  final EpikodiClient _client;

  ApiClient get _http => _client.http;

  /// Adresse du cœur sans « / » final (pour les affiches).
  String get baseUrl =>
      _http.baseUrl.toString().replaceFirst(RegExp(r'/+$'), '');

  /// En-têtes des images : les affiches exigent le jeton.
  Map<String, String> get imageHeaders => {
        if (_client.token != null) 'Authorization': 'Bearer ${_client.token}',
      };

  /// URL complète d'une affiche (`null` sans affiche).
  String? posterUrl(Media m) {
    final p = m['poster_url'];
    return p is String && p.isNotEmpty ? '$baseUrl$p' : null;
  }

  /// `GET /api/media` : niveau du haut d'une catégorie ([kind]), contenu
  /// d'un média ([parentId] : saisons d'une série, épisodes d'une saison,
  /// albums et morceaux d'un artiste…) ou recherche ([query]).
  Future<List<Media>> list({
    String? kind,
    Object? parentId,
    String? query,
    String? sort,
    bool topLevel = false,
    String? userList,
    int limit = 500,
  }) async {
    final q = query?.trim() ?? '';
    final json = await _http.get('/api/media', query: {
      if (kind != null) 'kind': kind,
      if (parentId != null) 'parent_id': parentId,
      // Niveau du haut seulement : les artistes, pas leurs morceaux.
      if (topLevel) 'top_level': 'true',
      // Liste du profil : `favorites` ou `watchlist`.
      if (userList != null) 'list': userList,
      if (q.isNotEmpty) 'q': q,
      if (sort != null) 'sort': sort,
      'limit': limit,
    });
    return [
      for (final m in json['items'] as List? ?? const [])
        if (m is Map<String, dynamic>) m,
    ];
  }

  /// `GET /api/home` : `continue_watching` (`{media, progress}`) et
  /// `recently_added`.
  Future<Map<String, dynamic>> home() => _http.get('/api/home');

  /// `GET /api/media/{id}` : fiche (résumé, fil d'Ariane, reprise…).
  Future<Media> detail(Object id) => _http.get('/api/media/$id');

  /// `GET /api/media/{id}/extra` : ce qu'ajoutent les extensions
  /// `metadata` (notes, récompenses, résumé…). Vide si rien ou en erreur :
  /// la fiche s'affiche sans.
  Future<List<Map<String, dynamic>>> extra(Object id) async {
    try {
      final json = await _http.get('/api/media/$id/extra');
      return [
        for (final e in json['extra'] as List? ?? const [])
          if (e is Map<String, dynamic> && e['error'] == null) e,
      ];
    } on Exception {
      return const [];
    }
  }

  /// `POST /api/player/play` : lit [mediaId] sur la TV (une série reprend au
  /// premier épisode non vu, un album à son premier morceau). [resume] faux :
  /// depuis le début. Renvoie l'état du lecteur.
  /// [shuffle] : `false` (« Lire ») dans l'ordre, le mode aléatoire est
  /// coupé ; `true` (« Lecture aléatoire ») mélangé, depuis un élément tiré
  /// au sort.
  /// [shuffle] `null` : le mode en cours est gardé.
  /// [replaceQueue] : la suite de la file est retirée d'abord (l'historique
  /// reste) — « Lire maintenant (vide la file) ».
  Future<Map<String, dynamic>> play(Object mediaId,
          {bool resume = true,
          bool? shuffle = false,
          bool replaceQueue = false}) =>
      _http.post('/api/player/play', body: {
        'media_id': mediaId,
        'resume': resume,
        if (shuffle != null) 'shuffle': shuffle,
        if (replaceQueue) 'replace_queue': true,
      });

  /// `POST /api/player/play` avec un élément de la file.
  Future<Map<String, dynamic>> playQueueItem(Object itemId) =>
      _http.post('/api/player/play', body: {'queue_item_id': itemId});

  /// `POST /api/queue` : ajoute [mediaId] (toutes ses feuilles) à la file.
  Future<Map<String, dynamic>> enqueue(Object mediaId, QueueWhere where) =>
      _http.post('/api/queue', body: {
        'media_ids': [mediaId],
        'mode': where.mode,
      });

  /// `GET /api/queue`
  Future<Map<String, dynamic>> queue() => _http.get('/api/queue');

  /// `DELETE /api/queue/{id}`
  Future<void> removeFromQueue(Object itemId) =>
      _http.delete('/api/queue/$itemId');

  /// `DELETE /api/queue`
  Future<void> clearQueue() => _http.delete('/api/queue');

  /// Musique : réduit le lecteur de la TV en barre flottante, ou l'agrandit
  /// (`POST /api/remote/shortcut` `{"shortcut": "player_toggle"}`).
  Future<void> togglePlayerOnTv() =>
      _http.post('/api/remote/shortcut', body: {'shortcut': 'player_toggle'});

  /// Sources en ligne (extensions « source ») : `[{id, name, description}]`.
  /// Vide pour un profil restreint.
  Future<List<Map<String, dynamic>>> onlineSources() async {
    final json = await _http.get('/api/extensions/sources');
    return [
      for (final s in json['sources'] as List? ?? const [])
        if (s is Map<String, dynamic>) s,
    ];
  }

  /// Vignette d'une source en ligne, relayée par le cœur : la page web de
  /// la télécommande ne peut pas charger les images d'archive.org (CORS).
  /// `null` si l'adresse n'est pas en https.
  String? onlineImageUrl(String source, Object? url) =>
      url is String && url.startsWith('https://')
          ? '$baseUrl/api/extensions/${Uri.encodeComponent(source)}/image'
              '?url=${Uri.encodeQueryComponent(url)}'
          : null;

  /// Contenu d'un dossier d'une source : `{items, has_more, page}`.
  Future<Map<String, dynamic>> browseOnline(String source,
          {String path = '/', int page = 1}) =>
      _http.get('/api/extensions/${Uri.encodeComponent(source)}/browse',
          query: {'path': path, 'page': page});

  /// Fiche d'un élément (résumé, durée, licence…).
  Future<Map<String, dynamic>> onlineItem(String source, String itemId) =>
      _http.get('/api/extensions/${Uri.encodeComponent(source)}/item',
          query: {'item_id': itemId});

  /// Lit un élément en ligne sur la TV. Renvoie l'état du lecteur.
  Future<Map<String, dynamic>> playOnline(String source, String itemId) =>
      _http.post('/api/extensions/${Uri.encodeComponent(source)}/play',
          body: {'item_id': itemId});

  /// `POST /api/player/command` : `{"action": ..., ...}`. Renvoie l'état.
  Future<Map<String, dynamic>> command(String action,
          [Map<String, Object?> args = const {}]) =>
      _http.post('/api/player/command', body: {'action': action, ...args});
}
