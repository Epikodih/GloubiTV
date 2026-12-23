import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:design_system/design_system.dart';
import 'package:epikodi_client/epikodi_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import 'media_kit_engine.dart';
import 'playback_engine.dart';
import 'playback_state.dart';
import 'player_screen.dart';
import 'player_timeline.dart';
import 'queue_screen.dart';
import 'time_format.dart';
import '../library/scan_indicator.dart';
import '../remote/remote_keys.dart';
import 'subtitle_style.dart';
import 'track_preferences.dart';

/// Lecture pilotée par le cœur (voir docs/adr/0002-lecture-pilotee-par-le-coeur.md).
///
/// La TV ne choisit jamais seule ce qu'elle lit :
/// 1. la médiathèque ou la télécommande demandent `POST /api/player/play` ;
/// 2. le cœur envoie l'événement WebSocket `player.command` ; `load` ouvre
///    le lecteur sur `now_playing.uri` à partir de `start_s`, les autres
///    actions pilotent le lecteur ouvert ;
/// 3. la TV publie l'état réel avec `POST /api/player/state` ([PlayerReporter]).

/// Canal entre l'app TV et le cœur pour la lecture.
abstract class PlayerLink {
  /// Événements temps réel du cœur : `{"type": ..., "data": ...}`.
  Stream<Map<String, dynamic>> get events;

  /// Publie l'état réel du lecteur (`POST /api/player/state`).
  Future<void> report(Map<String, dynamic> state);

  /// Commande au cœur, comme la télécommande (`POST /api/player/command` :
  /// volume, suivant…) : le cœur l'applique et la renvoie à la TV et aux
  /// téléphones, qui restent ainsi à jour.
  Future<void> send(Map<String, dynamic> command);

  void close();
}

/// [PlayerLink] réel : WebSocket `GET /api/ws` (la TV est locale, sans
/// jeton) et route HTTP locale. Se reconnecte tout seul si le cœur redémarre.
class ServerPlayerLink implements PlayerLink {
  ServerPlayerLink({
    required this.baseUrl,
    this.retryDelay = const Duration(seconds: 2),
  }) : _client = EpikodiClient(baseUrl: baseUrl);

  final String baseUrl;

  /// Pause avant de se reconnecter quand la connexion tombe.
  final Duration retryDelay;

  final EpikodiClient _client;
  final _events = StreamController<Map<String, dynamic>>.broadcast();
  WebSocket? _socket;
  bool _started = false;
  bool _closed = false;

  @override
  Stream<Map<String, dynamic>> get events {
    if (!_started) {
      _started = true;
      _run();
    }
    return _events.stream;
  }

  Uri get _wsUri {
    final base = Uri.parse(baseUrl);
    return base.replace(
        scheme: base.scheme == 'https' ? 'wss' : 'ws', path: '/api/ws');
  }

  Future<void> _run() async {
    while (!_closed) {
      try {
        final socket = await WebSocket.connect(_wsUri.toString());
        if (_closed) {
          await socket.close();
          return;
        }
        _socket = socket;
        await for (final message in socket) {
          if (message is! String) continue;
          final json = _decode(message);
          if (json is Map<String, dynamic>) _events.add(json);
        }
      } catch (_) {
        // cœur arrêté ou réseau coupé : on réessaie ci-dessous
      }
      _socket = null;
      if (!_closed) await Future<void>.delayed(retryDelay);
    }
  }

  /// Un message illisible est ignoré (sans couper la connexion).
  static Object? _decode(String text) {
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> report(Map<String, dynamic> state) async {
    try {
      await _client.http.post('/api/player/state', body: state);
    } on ApiException {
      // Cœur injoignable : l'état suivant le remettra à jour.
    }
  }

  @override
  Future<void> send(Map<String, dynamic> command) async {
    try {
      await _client.http.post('/api/player/command', body: command);
    } on ApiException {
      // Cœur injoignable ou rien en lecture : la touche est sans effet.
    }
  }

  @override
  void close() {
    _closed = true;
    _socket?.close();
    _events.close();
    _client.close();
  }
}

/// Statut du lecteur tel que le cœur l'attend (`PlayerStatus`).
String playerStatusOf(PlaybackState s) {
  if (s.error != null) return 'error';
  if (s.completed) return 'ended';
  if (s.playing) return 'playing';
  if (s.duration == Duration.zero) return 'loading';
  return 'paused';
}

/// Rapport `POST /api/player/state` (voir fixtures/player/state_request.json).
///
/// Les identifiants de piste du moteur (`1`, `2` pour mpv) sont ceux que le
/// cœur renvoie dans `audio_track` / `subtitle_track`.
Map<String, dynamic> playerReportOf(PlaybackState s, {String? status}) {
  Map<String, dynamic>? track(MediaTrack t) {
    final id = int.tryParse(t.id);
    if (id == null) return null;
    return {
      'id': id,
      'lang': t.language,
      'title': t.title,
      'codec': null,
      'audio_description': t.isAudioDescription,
    };
  }

  int? selected(MediaTrack? t) => t == null ? null : int.tryParse(t.id);

  return {
    'status': status ?? playerStatusOf(s),
    'position_s': s.position.inMilliseconds / 1000,
    'duration_s':
        s.duration > Duration.zero ? s.duration.inMilliseconds / 1000 : null,
    'audio_tracks': s.audioTracks.map(track).whereType<Object>().toList(),
    'subtitle_tracks': s.subtitleTracks.map(track).whereType<Object>().toList(),
    'audio_track': selected(s.audioTrack),
    'subtitle_track': selected(s.subtitleTrack),
  };
}

/// Publie l'état d'un moteur au cœur :
/// - à chaque changement de statut ou de piste (une seule fois chacun : un
///   `ended` n'est jamais envoyé deux fois, le cœur sauterait un média) ;
/// - toutes les [interval] pendant la lecture, pour la position ;
/// - dès que la position saute (reprise, avance ou recul) : le téléphone
///   compte à partir de la dernière position reçue.
class PlayerReporter {
  PlayerReporter(
    this.engine,
    this.send, {
    this.interval = const Duration(seconds: 5),
  });

  final PlaybackEngine engine;
  final Future<void> Function(Map<String, dynamic> state) send;
  final Duration interval;

  Timer? _timer;
  String? _lastKey;
  bool _attached = false;

  /// Dernière position envoyée, et quand : pour repérer un saut.
  Duration _sentPosition = Duration.zero;
  DateTime _sentAt = DateTime.now();
  bool _sentPlaying = false;

  /// Écart toléré avec la position attendue avant d'envoyer un saut.
  static const jumpTolerance = Duration(milliseconds: 1500);

  void _send(Map<String, dynamic> report) {
    final s = engine.state.value;
    _sentPosition = s.position;
    _sentAt = DateTime.now();
    _sentPlaying = s.playing;
    send(report);
  }

  bool _jumped(PlaybackState s) {
    final expected = _sentPlaying
        ? _sentPosition + DateTime.now().difference(_sentAt)
        : _sentPosition;
    return (s.position - expected).abs() > jumpTolerance;
  }

  void start() {
    _attached = true;
    engine.state.addListener(_onState);
    _timer = Timer.periodic(interval, (_) => _tick());
  }

  void _onState() {
    if (!_attached) return;
    final report = playerReportOf(engine.state.value);
    // La position change sans cesse : elle part avec le minuteur.
    final key = jsonEncode({...report}..remove('position_s'));
    if (key == _lastKey) {
      // Même état, mais la position a sauté : on l'envoie tout de suite.
      // Jamais un `ended` (ou une erreur) en double.
      final st = report['status'];
      if ((st == 'playing' || st == 'paused') && _jumped(engine.state.value)) {
        _send(report);
      }
      return;
    }
    _lastKey = key;
    _send(report);
  }

  void _tick() {
    if (!_attached) return;
    final s = engine.state.value;
    if (playerStatusOf(s) == 'playing') _send(playerReportOf(s));
  }

  /// Arrête de publier, sans rien envoyer (le cœur est déjà passé à autre
  /// chose : nouveau média ou arrêt qu'il a lui-même demandé).
  void detach() {
    if (!_attached) return;
    _attached = false;
    _timer?.cancel();
    engine.state.removeListener(_onState);
  }

  /// Le lecteur se ferme depuis la TV (Retour) : dernier état `stopped`,
  /// avec la position, pour que le cœur enregistre la reprise. Se termine
  /// quand le cœur a reçu cet état.
  Future<void> stop(PlaybackState last) async {
    if (!_attached) return;
    detach();
    await send(playerReportOf(last, status: 'stopped'));
  }
}

/// Ouvre et pilote le lecteur selon les commandes du cœur, quel que soit
/// l'écran affiché. Placé au-dessus du navigateur de l'app (dans
/// `MaterialApp.builder`), comme l'écoute de la télécommande.
class PlaybackHost extends StatefulWidget {
  const PlaybackHost({
    super.key,
    required this.navigator,
    required this.linkFactory,
    this.engineFactory = MediaKitEngine.new,
    required this.child,
  });

  final GlobalKey<NavigatorState> navigator;

  /// Crée le canal vers le cœur ; il est fermé avec l'hôte.
  final PlayerLink Function() linkFactory;

  /// Crée un moteur neuf à chaque `load` (faux moteur dans les tests).
  final PlaybackEngine Function() engineFactory;

  final Widget child;

  /// Prévient à chaque fermeture du lecteur, une fois la position envoyée
  /// au cœur : un écran peut alors relire la reprise (fiche média). Absent
  /// hors d'un [PlaybackHost].
  static Listenable? closedOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PlaybackScope>()?.closed;

  /// Arrête la lecture en cours (lecteur ouvert ou musique dans la barre),
  /// ex. en revenant à « Qui regarde ? » : elle appartenait au profil.
  static void stopOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_PlaybackScope>()?.stop();

  /// Tous les événements du cœur (`{"type", "data"}`) reçus par le canal
  /// du lecteur : notifications et widgets des extensions, préférences…
  /// Absent hors d'un [PlaybackHost].
  static Stream<Map<String, dynamic>>? eventsOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_PlaybackScope>()?.events;

  @override
  State<PlaybackHost> createState() => _PlaybackHostState();
}

/// Donne accès à [PlaybackHost.closedOf] sous l'hôte.
class _PlaybackScope extends InheritedWidget {
  const _PlaybackScope(
      {required this.closed,
      required this.stop,
      required this.events,
      required super.child});

  final Listenable closed;
  final VoidCallback stop;
  final Stream<Map<String, dynamic>> events;

  @override
  bool updateShouldNotify(_PlaybackScope old) => closed != old.closed;
}

/// Signal sans valeur : « le lecteur vient de se fermer ».
class _Pulse extends ChangeNotifier {
  void fire() => notifyListeners();
}

/// Lecteur ouvert : son moteur, sa page et ce qui publie son état.
class _Session {
  _Session(this.engine, this.reporter, this.source, {required this.isAudio});

  final PlaybackEngine engine;
  final PlayerReporter reporter;
  final PlaybackSource source;

  /// Musique : le lecteur peut se réduire en barre du bas.
  final bool isAudio;

  /// Page du lecteur affichée (absente quand la musique joue dans la barre).
  Route<void>? route;

  /// Réduit en barre du bas : le son continue sans page.
  bool minimized = false;
}

/// Extensions audio : lues comme de la musique (lecteur réductible).
const _audioExtensions = {
  'mp3',
  'flac',
  'm4a',
  'aac',
  'ogg',
  'opus',
  'wav',
  'wma',
  'alac',
  'aiff'
};

bool _isAudio(Map<String, dynamic> nowPlaying, String uri) {
  final media = nowPlaying['media'];
  if (media is Map && media['kind'] == 'track') return true;
  final dot = uri.lastIndexOf('.');
  return dot > 0 &&
      _audioExtensions.contains(uri.substring(dot + 1).toLowerCase());
}

class _PlaybackHostState extends State<PlaybackHost> {
  late final PlayerLink _link = widget.linkFactory();
  StreamSubscription<Map<String, dynamic>>? _subscription;
  _Session? _session;
  final _closed = _Pulse();

  /// Barre de musique : hors du navigateur, elle a sa propre zone de focus.
  final _barScope = FocusScopeNode(debugLabel: 'mini-bar');
  final _barToggle = FocusNode(debugLabel: 'mini-bar.toggle');
  final _barTimeline = FocusNode(debugLabel: 'mini-bar.timeline');

  // Apparence des sous-titres gardée d'une lecture à l'autre (session).
  SubtitleStyle _subtitleStyle = const SubtitleStyle();

  // Volume du cœur (`player.state`, commande `volume`) : appliqué à chaque
  // lecteur ouvert, sinon un nouveau média repartirait à 100 %.
  int? _volume;
  bool _muted = false;

  /// Volume affiché brièvement à l'écran après un changement.
  final _volumeOsd = ValueNotifier<({int level, bool muted})?>(null);
  Timer? _osdTimer;

  @override
  void initState() {
    super.initState();
    _subscription = _link.events.listen(_onEvent);
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _session?.reporter.detach();
    _link.close();
    _closed.dispose();
    _osdTimer?.cancel();
    _volumeOsd.dispose();
    _barToggle.dispose();
    _barTimeline.dispose();
    _barScope.dispose();
    super.dispose();
  }

  void _onEvent(Map<String, dynamic> event) {
    if (event['type'] == 'player.state') {
      final data = event['data'];
      if (data is Map<String, dynamic>) {
        final level = data['volume'];
        if (level is num) _setVolume(level.toInt(), data['muted'] == true);
      }
      return;
    }
    // Scan de la médiathèque : progression puis bilan, affichés partout.
    if (event['type'] == 'library.scan_progress' ||
        event['type'] == 'library.updated') {
      final data = event['data'];
      if (data is Map<String, dynamic>) scanStatus.value = data;
      return;
    }
    // Téléphone : « Réduire / agrandir le lecteur de la TV » (musique).
    if (event['type'] == 'remote.shortcut') {
      final data = event['data'];
      if (data is Map && data['shortcut'] == 'player_toggle') _togglePlayer();
      return;
    }
    if (event['type'] != 'player.command') return;
    final command = event['data'];
    if (command is Map<String, dynamic>) _handle(command);
  }

  static Duration? _seconds(Object? value) => value is num
      ? Duration(microseconds: (value * Duration.microsecondsPerSecond).round())
      : null;

  /// Volume reçu du cœur : appliqué au lecteur ouvert et affiché s'il a
  /// changé (le premier, reçu à la connexion, n'est pas affiché).
  void _setVolume(int level, bool muted) {
    final known = _volume;
    if (known == level && _muted == muted) return;
    _volume = level;
    _muted = muted;
    _session?.engine.setVolume(level, muted: muted);
    if (known == null) return;
    _volumeOsd.value = (level: level, muted: muted);
    _osdTimer?.cancel();
    _osdTimer =
        Timer(const Duration(seconds: 2), () => _volumeOsd.value = null);
  }

  Future<void> _handle(Map<String, dynamic> c) async {
    if (c['action'] == 'load') return _load(c);
    final engine = _session?.engine;
    if (engine == null) return; // rien d'ouvert : commande sans objet
    switch (c['action']) {
      case 'play':
        await engine.play();
      case 'pause':
        await engine.pause();
      case 'toggle':
        await engine.togglePlay();
      case 'stop':
        _close();
      case 'seek':
        final to = _seconds(c['position_s']);
        if (to != null) await engine.seek(to);
      case 'seek_relative':
        final delta = _seconds(c['delta_s']);
        if (delta != null) {
          await engine.seek(engine.state.value.position + delta);
        }
      case 'volume':
        final level = c['level'];
        if (level is int) _setVolume(level, c['muted'] == true);
      // Choix du téléphone : retenus pour les médias suivants.
      case 'audio_track':
        final track = _track(engine.state.value.audioTracks, c['id']);
        if (track != null) {
          trackPreferences.chooseAudio(track);
          await engine.setAudioTrack(track);
        }
      case 'subtitle_track':
        if (c['id'] == null) {
          trackPreferences.chooseSubtitle(null);
          await engine.setSubtitleTrack(null);
        } else {
          final track = _track(engine.state.value.subtitleTracks, c['id']);
          if (track != null) {
            trackPreferences.chooseSubtitle(track);
            await engine.setSubtitleTrack(track);
          }
        }
      case 'subtitle_delay':
        final ms = c['delay_ms'];
        if (ms is int) {
          await engine.setSubtitleDelay(Duration(milliseconds: ms));
        }
    }
  }

  static MediaTrack? _track(List<MediaTrack> tracks, Object? id) {
    for (final t in tracks) {
      if (t.id == '$id') return t;
    }
    return null;
  }

  /// `load` : ouvre le lecteur. Un lecteur déjà ouvert (média suivant, autre
  /// média lancé depuis la télécommande) est remplacé, pas empilé.
  void _load(Map<String, dynamic> c) {
    final nowPlaying = c['now_playing'];
    final nav = widget.navigator.currentState;
    if (nowPlaying is! Map<String, dynamic> || nav == null) return;
    final uri = nowPlaying['uri'];
    if (uri is! String || uri.isEmpty) return;

    final source = PlaybackSource(
      uri: uri,
      title: '${nowPlaying['title'] ?? ''}',
      start: _seconds(c['start_s']) ?? Duration.zero,
    );
    final engine = widget.engineFactory();
    final volume = _volume;
    if (volume != null) engine.setVolume(volume, muted: _muted);
    final reporter = PlayerReporter(engine, _link.report);
    // Pistes choisies sur le média précédent : reprises sur celui-ci.
    trackPreferences.applyWhenReady(engine);
    final session =
        _Session(engine, reporter, source, isAudio: _isAudio(nowPlaying, uri));

    final previous = _session;
    previous?.reporter.detach(); // le cœur est déjà passé au nouveau média
    _session = session;
    reporter.start();

    if (previous != null && previous.minimized) {
      // La musique jouait dans la barre : elle s'arrête ici.
      previous.engine.dispose();
      if (!session.isAudio) _leaveBar();
      if (session.isAudio) {
        // Morceau suivant : il reste dans la barre, sans page.
        session.minimized = true;
        engine.open(source);
        setState(() {});
        return;
      }
      setState(() {});
    }

    final route = _routeFor(session, open: true, focusSkip: _skipped);
    _skipped = null;
    final shown = previous?.route;
    if (previous != null && shown != null && shown.isActive) {
      // Ferme d'abord ce qui est ouvert au-dessus (panneau des pistes).
      nav.popUntil((r) => r == shown || r.isFirst);
      if (shown.isCurrent) {
        nav.pushReplacement(route);
        return;
      }
    }
    nav.push(route);
  }

  /// Sens du dernier « précédent » / « suivant » choisi dans le lecteur en
  /// grand : le lecteur du média qui arrive remet le focus dessus.
  int? _skipped;

  /// Média précédent (-1) ou suivant (1) : c'est le cœur qui tient la file.
  void _skip(int direction) {
    if (!(_session?.minimized ?? true)) _skipped = direction;
    _link.send({'action': direction < 0 ? 'previous' : 'next'});
  }

  /// Page du lecteur de [session], avec un fondu (changement de média
  /// fluide). [open] : ouvrir la source (faux pour rouvrir en grand une
  /// musique qui joue déjà).
  PageRoute<void> _routeFor(_Session session,
      {required bool open, int? focusSkip}) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final duration = reduce ? Duration.zero : const Duration(milliseconds: 350);
    late final PageRoute<void> route;
    route = PageRouteBuilder<void>(
      transitionDuration: duration,
      reverseTransitionDuration: duration,
      pageBuilder: (_, __, ___) => PlayerScreen(
        engine: session.engine,
        source: session.source,
        open: open,
        subtitleStyle: _subtitleStyle,
        onSubtitleStyleChanged: (s) => _subtitleStyle = s,
        onMinimize: session.isAudio ? () => _minimize(session) : null,
        onQueue: queueApi == null ? null : _toggleQueue,
        onSkip: _skip,
        focusSkip: focusSkip,
        shouldRelease: () => !session.minimized,
        timelineStep: session.isAudio
            ? PlayerScreen.musicTimelineStep
            : PlayerScreen.videoTimelineStep,
        onClosing: (last) {
          session.reporter.stop(last).whenComplete(() {
            if (mounted) _closed.fire();
          });
          if (_session == session) _session = null;
        },
      ),
      transitionsBuilder: (_, animation, __, child) =>
          FadeTransition(opacity: animation, child: child),
    );
    session.route = route;
    return route;
  }

  /// Musique : la page se ferme, le son continue dans la barre du bas.
  void _minimize(_Session session) {
    final route = session.route;
    final nav = widget.navigator.currentState;
    if (route == null || nav == null || session.minimized) return;
    setState(() => session.minimized = true);
    session.route = null;
    if (route.isCurrent) {
      nav.pop();
    } else if (route.isActive) {
      nav.removeRoute(route);
    }
  }

  /// Musique : réduit le lecteur s'il est en grand, l'agrandit sinon.
  void _togglePlayer() {
    final session = _session;
    if (session == null || !session.isAudio) return;
    session.minimized ? _expand() : _minimize(session);
  }

  /// Barre du bas → lecteur en grand, sans relancer le morceau.
  void _expand() {
    final session = _session;
    final nav = widget.navigator.currentState;
    if (session == null || nav == null || !session.minimized) return;
    _leaveBar();
    setState(() => session.minimized = false);
    nav.push(_routeFor(session, open: false));
  }

  /// `stop` : ferme le lecteur (et ce qui est ouvert au-dessus), ou coupe
  /// la musique de la barre du bas.
  void _close() {
    final session = _session;
    if (session == null) return;
    if (session.minimized) {
      _leaveBar();
      _session = null;
      session.reporter.stop(session.engine.state.value).whenComplete(() {
        if (mounted) _closed.fire();
      });
      session.engine.dispose();
      setState(() {});
      return;
    }
    final route = session.route;
    final nav = widget.navigator.currentState;
    if (route == null || nav == null || !route.isActive) return;
    nav.popUntil((r) => r == route || r.isFirst);
    if (route.isCurrent) nav.pop();
  }

  /// La page affichée ([ModalRoute] du haut), fenêtres comprises.
  ModalRoute<dynamic>? get _topRoute {
    Route<dynamic>? top;
    widget.navigator.currentState?.popUntil((r) {
      top = r;
      return true;
    });
    final route = top;
    return route is ModalRoute ? route : null;
  }

  /// Barre → page : le focus revient où il était. Avant de retirer la barre
  /// aussi, sinon plus rien n'aurait le focus.
  void _leaveBar() {
    if (!_barScope.hasFocus) return;
    final page = _topRoute?.subtreeContext;
    if (page != null) FocusScope.of(page).requestFocus();
  }

  /// Ouvre la file d'attente, ou la ferme si elle est affichée. Musique en
  /// grand : elle passe dans la barre, sous la file. Film : en pause le temps
  /// de la regarder. Se termine à la fermeture de la file.
  Future<void> _toggleQueue() async {
    final nav = widget.navigator.currentState;
    final api = queueApi;
    if (nav == null || api == null) return;
    _leaveBar();
    if (_topRoute?.settings.name == queueRouteName) {
      nav.pop();
      return;
    }
    final session = _session;
    if (session != null && session.isAudio && !session.minimized) {
      _minimize(session);
    }
    final pause = session != null &&
        !session.minimized &&
        session.engine.state.value.playing;
    if (pause) unawaited(session.engine.pause());
    await nav.push(queueRoute(api));
    if (pause && mounted && _session == session) await session.engine.play();
  }

  /// Touche L : la file, partout où un profil est ouvert (le lecteur en
  /// grand la prend lui-même). Pas depuis une fenêtre.
  bool _queueKey(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.keyL ||
        queueApi == null ||
        RemoteKeyHandler.fromRemote ||
        focusedEditable() != null) {
      return false;
    }
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed ||
        _topRoute is! PageRoute) {
      return false;
    }
    _toggleQueue();
    return true;
  }

  /// Déplacements entre la page et la barre de musique (clavier et
  /// téléphone) :
  ///   ↓  tout en bas de la page : dans la barre (pas depuis une fenêtre)
  ///   ↑, Échap, Retour : de la barre à la page
  /// Dans la barre : ↓ va à la timeline, où ← / → avancent ; ↑ en
  /// revient aux boutons.
  bool _moveToOrFromBar(KeyEvent event) {
    // Touche gardée enfoncée : s'arrête en bas de la liste.
    if (event is! KeyDownEvent) return false;
    final key = event.logicalKey;
    if (_barScope.hasFocus) {
      if (key == LogicalKeyboardKey.arrowDown) {
        _barTimeline.requestFocus();
        return true;
      }
      if (key == LogicalKeyboardKey.arrowUp && _barTimeline.hasFocus) {
        _barToggle.requestFocus();
        return true;
      }
      if (key != LogicalKeyboardKey.arrowUp &&
          key != LogicalKeyboardKey.escape &&
          key != LogicalKeyboardKey.backspace &&
          key != LogicalKeyboardKey.goBack &&
          key != LogicalKeyboardKey.browserBack) {
        return false;
      }
      _leaveBar();
      return true;
    }
    if (key != LogicalKeyboardKey.arrowDown || _topRoute is! PageRoute) {
      return false;
    }
    final focused = FocusManager.instance.primaryFocus;
    if (focused == null || focused is FocusScopeNode) return false;
    if (!focused.focusInDirection(TraversalDirection.down)) {
      _barToggle.requestFocus();
    }
    return true;
  }

  /// Touches du clavier de l'ordinateur, partout dans l'app pendant une
  /// lecture (lecteur ouvert ou musique dans la barre) :
  ///   Espace        lecture / pause
  ///   + / -         volume (les flèches ne servent qu'à se déplacer)
  ///   M             coupe / remet le son
  ///   N / P         suivant / précédent (touches multimédia aussi)
  ///   B             va à la barre de musique, ou en revient
  ///   L             file d'attente, même sans lecture
  /// Volume et suivant passent par le cœur (comme la télécommande) : le
  /// téléphone reste à jour. Ignorées dans un champ texte, avec Ctrl / Alt,
  /// et pour les touches venues du téléphone.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (_queueKey(event)) return KeyEventResult.handled;
    final session = _session;
    if (session == null) return KeyEventResult.ignored;
    if (session.minimized &&
        focusedEditable() == null &&
        _moveToOrFromBar(event)) {
      return KeyEventResult.handled;
    }
    if (RemoteKeyHandler.fromRemote) return KeyEventResult.ignored;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    if (focusedEditable() != null ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final repeat = event is KeyRepeatEvent;

    KeyEventResult send(String action) {
      _link.send({'action': action});
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.equal ||
        key == LogicalKeyboardKey.add ||
        key == LogicalKeyboardKey.numpadAdd) {
      return send('volume_up');
    }
    if (key == LogicalKeyboardKey.minus ||
        key == LogicalKeyboardKey.numpadSubtract) {
      return send('volume_down');
    }
    if (repeat) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.space) {
      session.engine.togglePlay();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyB && session.minimized) {
      _barScope.hasFocus ? _leaveBar() : _barToggle.requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyM) {
      return send(_muted ? 'unmute' : 'mute');
    }
    if (key == LogicalKeyboardKey.keyN ||
        key == LogicalKeyboardKey.mediaTrackNext) {
      return send('next');
    }
    if (key == LogicalKeyboardKey.keyP ||
        key == LogicalKeyboardKey.mediaTrackPrevious) {
      return send('previous');
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => _PlaybackScope(
        closed: _closed,
        stop: _close,
        events: _link.events,
        // Ne prend jamais le focus : reçoit les touches que les écrans
        // n'ont pas prises.
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: _onKey,
          child: Stack(
            children: [
              // Musique réduite : barre flottante au-dessus des écrans, qui
              // gardent leur fond derrière elle. Ils reçoivent sa hauteur en
              // marge du bas (MediaQuery.padding, lue par TvSafeArea) : leur
              // contenu s'arrête au-dessus, rien n'est caché. Le MediaQuery
              // reste toujours là : l'app garde son état.
              Builder(builder: (context) {
                final mq = MediaQuery.of(context);
                final minimized = _session?.minimized ?? false;
                return MediaQuery(
                  data: mq.copyWith(
                    padding: mq.padding.copyWith(
                        bottom: minimized
                            ? mq.padding.bottom + MiniPlayerBar.reservedHeight
                            : mq.padding.bottom),
                  ),
                  child: widget.child,
                );
              }),
              if (_session case final session? when session.minimized)
                Positioned(
                  left: AppSpacing.overscanH,
                  right: AppSpacing.overscanH,
                  bottom: AppSpacing.overscanV,
                  child: Center(
                    child: FocusScope(
                      node: _barScope,
                      child: MiniPlayerBar(
                        engine: session.engine,
                        title: session.source.title,
                        toggleFocus: _barToggle,
                        timelineFocus: _barTimeline,
                        onExpand: _expand,
                        onSkip: _skip,
                        onQueue: queueApi == null ? null : _toggleQueue,
                        onClose: _close,
                      ),
                    ),
                  ),
                ),
              // Jauge verticale, centrée sur le bord droit de l'écran.
              Positioned(
                top: 0,
                bottom: 0,
                right: AppSpacing.overscanH,
                child: ValueListenableBuilder(
                  valueListenable: _volumeOsd,
                  builder: (context, osd, _) => AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : AppDurations.fast,
                    child: osd == null
                        ? const SizedBox.shrink()
                        : VolumeOsd(level: osd.level, muted: osd.muted),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}

/// Volume affiché sur le bord droit de la TV quand il change (depuis le
/// téléphone ou la TV) : jauge verticale remplie du dégradé de la marque,
/// pourcentage au-dessus, icône en dessous.
class VolumeOsd extends StatelessWidget {
  const VolumeOsd({super.key, required this.level, required this.muted});

  final int level;
  final bool muted;

  static const _height = 320.0;
  static const _width = 22.0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = muted
        ? (l10n?.volumeMuted ?? 'Muted')
        : (l10n?.volumeLevel(level) ?? '$level %');
    final icon = muted || level == 0
        ? Icons.volume_off_rounded
        : level < 50
            ? Icons.volume_down_rounded
            : Icons.volume_up_rounded;
    final fill = muted ? 0.0 : (level / 100).clamp(0.0, 1.0);
    final reduce = MediaQuery.disableAnimationsOf(context);
    // Hors de toute page (au-dessus du navigateur) : sans Material, Flutter
    // soulignerait le texte en jaune.
    return Center(
      child: Material(
        type: MaterialType.transparency,
        child: Semantics(
          liveRegion: true,
          label: text,
          excludeSemantics: true,
          child: Container(
            key: const ValueKey('volume-osd'),
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm, vertical: AppSpacing.md),
            decoration: BoxDecoration(
              color: AppColors.background.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: AppColors.surfaceHigh, width: 2),
              boxShadow: const [
                BoxShadow(color: Colors.black54, blurRadius: 24),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 96,
                  child: Text(
                    muted ? '—' : '$level',
                    textAlign: TextAlign.center,
                    style: AppText.title.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Container(
                  width: _width,
                  height: _height,
                  alignment: Alignment.bottomCenter,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceHigh,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: AnimatedContainer(
                    duration: reduce ? Duration.zero : AppDurations.fast,
                    curve: Curves.easeOut,
                    width: _width,
                    height: _height * fill,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [AppColors.primary, AppBrand.violet],
                      ),
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: [
                        BoxShadow(color: AppBrand.glow, blurRadius: 12),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Icon(icon,
                    size: 40,
                    color: muted ? AppColors.textMuted : AppColors.text),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Musique réduite (comme Spotify) : titre, progression, lecture / pause,
/// agrandir, arrêter. Reste en bas de l'écran pendant qu'on se balade.
class MiniPlayerBar extends StatelessWidget {
  const MiniPlayerBar({
    super.key,
    required this.engine,
    required this.title,
    required this.onExpand,
    this.onSkip,
    this.onQueue,
    required this.onClose,
    this.toggleFocus,
    this.timelineFocus,
  });

  final PlaybackEngine engine;
  final String title;

  /// Focus du bouton lecture / pause : l'entrée de la barre au clavier.
  final FocusNode? toggleFocus;
  final FocusNode? timelineFocus;
  final VoidCallback onExpand;

  /// Média précédent (-1) ou suivant (1) de la file.
  final ValueChanged<int>? onSkip;

  /// Ouvre la file d'attente.
  final VoidCallback? onQueue;
  final VoidCallback onClose;

  /// Titre et timeline, l'un sous l'autre.
  static const _content = 72.0;

  /// Hauteur de la barre (contenu + marges 2 × 8).
  static const height = _content + 2 * AppSpacing.xs;

  /// Place laissée sous le contenu des écrans : la barre et un écart.
  static const reservedHeight = height + AppSpacing.sm;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Material(
      key: const ValueKey('mini-player-bar'),
      color: AppColors.surface.withValues(alpha: 0.96),
      elevation: 12,
      shadowColor: Colors.black,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1100),
        child: ValueListenableBuilder<PlaybackState>(
          valueListenable: engine.state,
          builder: (context, state, _) {
            final total = state.duration.inMilliseconds;
            final progress = total > 0
                ? (state.position.inMilliseconds / total).clamp(0.0, 1.0)
                : 0.0;
            Widget button(
                    String key, IconData icon, String label, VoidCallback onTap,
                    {FocusNode? focusNode}) =>
                Padding(
                  padding: const EdgeInsets.only(left: AppSpacing.sm),
                  child: SizedBox(
                    width: 64,
                    height: 64,
                    child: FocusableCard(
                      key: ValueKey(key),
                      focusNode: focusNode,
                      borderRadius: 999,
                      onTap: onTap,
                      semanticLabel: label,
                      child: Center(
                          child: Icon(icon, size: 36, color: AppColors.text)),
                    ),
                  ),
                );
            return Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md, AppSpacing.xs, AppSpacing.sm, AppSpacing.xs),
              child: Row(
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      gradient: AppBrand.gradient,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    child: const Icon(Icons.music_note_rounded,
                        size: 36, color: Colors.white),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: SizedBox(
                      height: _content,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Semantics(
                              label: l10n.miniBarLabel(title),
                              excludeSemantics: true,
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Text(title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppText.body
                                        .copyWith(fontWeight: FontWeight.w600)),
                              ),
                            ),
                          ),
                          PlayerTimeline(
                            compact: true,
                            focusNode: timelineFocus,
                            position: formatPlaybackTime(state.position),
                            duration: formatPlaybackTime(state.duration),
                            progress: progress,
                            onStep: (direction) => engine.seek(
                                engine.state.value.position +
                                    PlayerScreen.musicTimelineStep * direction),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (onSkip case final skip?)
                    button('mini-bar-previous', Icons.skip_previous_rounded,
                        l10n.playerPrevious, () => skip(-1)),
                  button(
                    'mini-bar-toggle',
                    state.playing
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    state.playing ? l10n.playerPause : l10n.playerPlay,
                    engine.togglePlay,
                    focusNode: toggleFocus,
                  ),
                  if (onSkip case final skip?)
                    button('mini-bar-next', Icons.skip_next_rounded,
                        l10n.playerNext, () => skip(1)),
                  if (onQueue case final open?)
                    button('mini-bar-queue', Icons.queue_music_rounded,
                        l10n.queueTitle, open),
                  button('mini-bar-expand', Icons.keyboard_arrow_up_rounded,
                      l10n.playerExpand, onExpand),
                  button('mini-bar-close', Icons.close_rounded,
                      l10n.playerClose, onClose),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
