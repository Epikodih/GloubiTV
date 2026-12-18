import 'package:epikodi_client/epikodi_client.dart';

/// Routes du thème et des extensions utilisées par le téléphone : les mêmes
/// que la TV, donc les deux restent toujours d'accord.
class SettingsApi {
  SettingsApi(this._http);

  final ApiClient _http;

  /// Thèmes installés : `[{id, name, description}]`.
  Future<List<Map<String, dynamic>>> themes() async {
    final json = await _http.get('/api/themes');
    return _list(json['themes']);
  }

  /// Définition complète d'un thème (couleurs pour l'aperçu).
  Future<Map<String, dynamic>> theme(String id) =>
      _http.get('/api/themes/${Uri.encodeComponent(id)}');

  /// Thème du profil actif (`default` s'il n'en a pas choisi).
  Future<String> currentTheme() async {
    final json = await _http.get('/api/me/preferences');
    final p = json['preferences'];
    return p is Map && p['theme'] is String ? p['theme'] as String : 'default';
  }

  /// Choisit le thème du profil : le cœur prévient la TV et les téléphones
  /// (`preferences.changed`), qui l'appliquent tous.
  Future<void> setTheme(String id) =>
      _http.patch('/api/me/preferences', body: {'theme': id});

  /// Extensions installées.
  Future<List<Map<String, dynamic>>> extensions() async {
    final json = await _http.get('/api/extensions');
    return _list(json['extensions']);
  }

  /// Paquets du catalogue local (réservé aux adultes).
  Future<List<Map<String, dynamic>>> catalog() async {
    final json = await _http.get('/api/extensions/catalog');
    return _list(json['extensions']);
  }

  Future<void> install(String path, List<String> permissions) =>
      _http.post('/api/extensions',
          body: {'path': path, 'accept_permissions': permissions});

  Future<void> update(String id, String path, List<String> permissions) =>
      _http.post('/api/extensions/${Uri.encodeComponent(id)}/update',
          body: {'path': path, 'accept_permissions': permissions});

  Future<void> patch(String id,
          {bool? enabled, Map<String, dynamic>? settings}) =>
      _http.patch('/api/extensions/${Uri.encodeComponent(id)}', body: {
        if (enabled != null) 'enabled': enabled,
        if (settings != null) 'settings': settings,
      });

  Future<void> uninstall(String id) =>
      _http.delete('/api/extensions/${Uri.encodeComponent(id)}');

  static List<Map<String, dynamic>> _list(Object? v) =>
      (v as List? ?? const []).whereType<Map<String, dynamic>>().toList();
}
