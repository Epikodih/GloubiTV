import 'package:clock/clock.dart';
import 'package:epikodi_client/epikodi_client.dart' show ApiException;
import 'package:flutter/widgets.dart';

import '../browse/library_api.dart';

/// Piste audio ou de sous-titres (`audio_tracks`, `subtitle_tracks`).
class Track {
  const Track({required this.id, this.lang, this.title});

  factory Track.fromJson(Map<String, dynamic> j) => Track(
        id: (j['id'] as num).toInt(),
        lang: j['lang'] as String?,
        title: j['title'] as String?,
      );

  final int id;
  final String? lang;
  final String? title;

  /// « Français », sinon « fr », sinon « Piste 2 » (fourni par l'appelant).
  String label(String fallback) =>
      (title?.isNotEmpty == true ? title : lang?.toUpperCase()) ?? fallback;
}

/// Lecture en cours, vue par le téléphone : la dernière `player.state` du
/// cœur, plus l'heure à laquelle elle est arrivée.
///
/// Un seul objet pour toute l'app (créé par l'écran connecté et donné à
/// tous les écrans par [PlaybackScope]) : ouvrir une fiche, la recherche ou
/// le lecteur plein écran ne recrée jamais l'état et n'interrompt rien.
///
/// Entre deux messages, la position avance toute seule ([positionAt]) à
/// partir de la dernière reçue ; elle se recale à chaque `player.state`.
/// Si le WebSocket se coupe, l'état est gardé et [connected] passe à faux
/// (« Reconnexion… ») ; le cœur renvoie l'état à la reconnexion.
class PlaybackController extends ChangeNotifier {
  PlaybackController(this._api);

  final LibraryApi _api;

  Map<String, dynamic>? _state;
  DateTime _receivedAt = clock.now();
  bool _connected = true;
  String? _error;

  int _queueLength = 0;

  /// Nombre d'éléments dans la file d'attente (même si rien ne joue).
  int get queueLength => _queueLength;

  /// `queue.changed` : la file a changé (ajout, retrait, lecture).
  void setQueueLength(int length) {
    if (length == _queueLength) return;
    _queueLength = length;
    notifyListeners();
  }

  /// Relit la file (connexion, profil changé). Sans profil : file vide.
  Future<void> refreshQueue() async {
    try {
      final q = await _api.queue();
      setQueueLength((q['items'] as List? ?? const []).length);
    } catch (_) {
      setQueueLength(0);
    }
  }

  /// Dernier état reçu (`null` : rien reçu encore).
  Map<String, dynamic>? get state => _state;

  bool get connected => _connected;

  /// Dernier refus du cœur pour une commande envoyée d'ici (affiché une fois).
  String? get error => _error;

  String get status => _state?['status'] as String? ?? 'stopped';
  bool get isPlaying => status == 'playing';

  /// Un média est chargé (le mini-lecteur s'affiche).
  bool get hasMedia {
    final now = _state?['now_playing'];
    return now is Map && status != 'stopped';
  }

  Map<String, dynamic> get _nowPlaying =>
      (_state?['now_playing'] as Map?)?.cast<String, dynamic>() ?? const {};

  /// Le média en cours (`now_playing.media`, vide pour un lien envoyé).
  Map<String, dynamic> get media =>
      (_nowPlaying['media'] as Map?)?.cast<String, dynamic>() ?? const {};

  String get title => '${_nowPlaying['title'] ?? media['title'] ?? ''}';

  String? get kind => media['kind'] as String?;

  /// Musique ou podcast : aléatoire et répétition sont proposés.
  bool get isAudio =>
      kind == 'track' || kind == 'podcast_episode' || kind == 'album';

  double get duration =>
      (_state?['duration_s'] as num?)?.toDouble() ??
      (media['duration_s'] as num?)?.toDouble() ??
      0;

  int get volume => (_state?['volume'] as num?)?.toInt() ?? 0;
  bool get muted => _state?['muted'] == true;
  bool get shuffle => _state?['shuffle'] == true;

  /// `off`, `one` ou `all`.
  String get repeat => _state?['repeat'] as String? ?? 'off';

  List<Track> _tracks(String key) => [
        for (final t in _state?[key] as List? ?? const [])
          if (t is Map<String, dynamic> && t['id'] is num) Track.fromJson(t),
      ];

  List<Track> get audioTracks => _tracks('audio_tracks');
  List<Track> get subtitleTracks => _tracks('subtitle_tracks');
  int? get audioTrack => (_state?['audio_track'] as num?)?.toInt();
  int? get subtitleTrack => (_state?['subtitle_track'] as num?)?.toInt();

  /// Position à l'instant [now] : la dernière reçue, plus le temps écoulé
  /// depuis si la lecture avance. Jamais au-delà de la durée.
  double positionAt(DateTime now) {
    final base = (_state?['position_s'] as num?)?.toDouble() ?? 0;
    if (!isPlaying || !_connected) return base;
    final elapsed = now.difference(_receivedAt).inMilliseconds / 1000;
    final p = base + (elapsed < 0 ? 0 : elapsed);
    final d = duration;
    return d > 0 && p > d ? d : p;
  }

  double get position => positionAt(clock.now());

  /// Nouvel état du cœur (`player.state` ou réponse d'une commande).
  void apply(Map<String, dynamic> state) {
    _state = Map<String, dynamic>.of(state)..remove('type');
    _receivedAt = clock.now();
    _connected = true;
    _loadContext();
    notifyListeners();
  }

  Object? _contextFor;
  String? _subtitle;

  /// Série et saison, ou artiste et album, du média en cours
  /// (« Artiste · Album ») : lus dans le fil d'Ariane de sa fiche.
  String? get subtitle => _contextFor == media['id'] ? _subtitle : null;

  Future<void> _loadContext() async {
    final id = media['id'];
    if (id == null || id == _contextFor) return;
    _contextFor = id;
    _subtitle = null;
    try {
      final detail = await _api.detail(id);
      if (_contextFor != id) return;
      final names = [
        for (final a in (detail['ancestors'] as List? ?? const []).reversed)
          if (a is Map && a['title'] != null) '${a['title']}',
      ];
      _subtitle = names.isEmpty ? null : names.join(' · ');
      notifyListeners();
    } catch (_) {
      // Sans fil d'Ariane, le mini-lecteur affiche seulement le titre.
    }
  }

  /// Le WebSocket est tombé ([value] faux) ou revenu.
  set connected(bool value) {
    if (value == _connected) return;
    // On fige la position là où elle en était, pour reprendre de là.
    if (!value && _state != null) {
      _state = {..._state!, 'position_s': position};
      _receivedAt = clock.now();
    }
    _connected = value;
    notifyListeners();
  }

  void clearError() => _error = null;

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Une réponse peut arriver après la fermeture de l'écran connecté.
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  // ------------------------------------------------------------ commandes

  Future<void> toggle() => _send('toggle');
  Future<void> next() => _send('next');
  Future<void> previous() => _send('previous');
  Future<void> stop() => _send('stop');
  Future<void> seek(double seconds) =>
      _send('seek', {'position_s': seconds}, {'position_s': seconds});
  Future<void> seekBy(double delta) => _send(
      'seek_relative',
      {'delta_s': delta},
      {'position_s': (position + delta).clamp(0, duration)});
  Future<void> setVolume(int level) =>
      _send('volume', {'level': level}, {'volume': level});
  Future<void> setMuted(bool value) =>
      _send(value ? 'mute' : 'unmute', const {}, {'muted': value});
  Future<void> setShuffle(bool value) =>
      _send('shuffle', {'enabled': value}, {'shuffle': value});
  Future<void> setRepeat(String mode) =>
      _send('repeat', {'mode': mode}, {'repeat': mode});
  Future<void> setAudioTrack(int id) =>
      _send('audio_track', {'id': id}, {'audio_track': id});
  Future<void> setSubtitleTrack(int? id) =>
      _send('subtitle_track', {'id': id}, {'subtitle_track': id});

  /// Envoie une commande. [optimistic] : changé tout de suite à l'écran,
  /// recalé ensuite par la réponse du cœur (ou son `player.state`).
  Future<void> _send(String action,
      [Map<String, Object?> args = const {},
      Map<String, Object?>? optimistic]) async {
    if (optimistic != null && _state != null) {
      final before = position;
      _state = {..._state!, 'position_s': before, ...optimistic};
      _receivedAt = clock.now();
      notifyListeners();
    }
    try {
      final res = await _api.command(action, args);
      if (res.containsKey('status')) apply(res);
    } on ApiException catch (e) {
      _error = e.message;
      notifyListeners();
    }
  }
}

/// Donne le [PlaybackController] et la [LibraryApi] à tous les écrans.
class PlaybackScope extends InheritedNotifier<PlaybackController> {
  const PlaybackScope({
    super.key,
    required PlaybackController controller,
    required this.api,
    required super.child,
  }) : super(notifier: controller);

  final LibraryApi api;

  /// Le contrôleur, en reconstruisant [context] à chaque changement.
  static PlaybackController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlaybackScope>()!.notifier!;

  /// Le contrôleur, sans abonnement (pour les actions).
  static PlaybackController read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PlaybackScope>()!.notifier!;

  static LibraryApi apiOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PlaybackScope>()!.api;
}
