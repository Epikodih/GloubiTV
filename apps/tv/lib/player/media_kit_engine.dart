import 'dart:async';
import 'dart:io' show File, Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'playback_engine.dart';
import 'playback_state.dart';
import 'subtitle_style.dart';

/// Implémentation de [PlaybackEngine] avec media_kit (libmpv).
///
/// Les flux (streams) du `Player` sont regroupés dans un seul
/// [PlaybackState] : l'écran n'a qu'une valeur à écouter.
class MediaKitEngine extends PlaybackEngine {
  MediaKitEngine() : _player = Player() {
    _video = VideoController(
      _player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: !softwareVideo,
      ),
    );
    final s = _player.stream;
    _subscriptions = [
      s.playing.listen((v) => _update((st) => st.copyWith(playing: v))),
      s.buffering.listen((v) => _update((st) => st.copyWith(buffering: v))),
      s.completed.listen((v) => _update((st) => st.copyWith(completed: v))),
      // Pendant l'ouverture d'une reprise, mpv annonce 0:00 : on garde la
      // position de reprise, pour ne pas la publier (ni l'enregistrer).
      s.position.listen((v) => _update((st) => st.copyWith(
          position: resumedPosition(_resumeTo, v, (r) => _resumeTo = r)))),
      s.duration.listen((v) => _update((st) => st.copyWith(duration: v))),
      s.tracks.listen(_onTracks),
      s.track.listen(_onSelectedTrack),
      s.error.listen(_onError),
    ];
  }

  /// L'app tourne-t-elle sous WSL (Linux dans Windows, affichage WSLg) ?
  static final bool _wsl = () {
    if (!Platform.isLinux) return false;
    try {
      return File('/proc/version')
          .readAsStringSync()
          .toLowerCase()
          .contains('microsoft');
    } catch (_) {
      return false;
    }
  }();

  /// Rendu vidéo sans carte graphique : sous WSL, l'OpenGL de WSLg fait
  /// planter libmpv à l'ouverture de la vidéo. Forçable avec la variable
  /// `GLOUBITV_SOFTWARE_VIDEO=1` (ou `0` pour l'interdire).
  static final bool softwareVideo = () {
    final forced = Platform.environment['GLOUBITV_SOFTWARE_VIDEO'];
    if (forced != null) return forced == '1';
    return _wsl;
  }();

  /// Sous WSL, la sortie son par défaut (PipeWire) bloque libmpv après une
  /// pause : on passe par le serveur PulseAudio de WSLg.
  late final Future<void> _audioReady = () async {
    final native = _player.platform;
    if (!_wsl || native is! NativePlayer) return;
    // Seulement l'initialisation de mpv : attendre aussi celle de la vidéo
    // bloquerait la toute première ouverture.
    await native.waitForPlayerInitialization;
    await native.setProperty('ao', 'pulse', waitForInitialization: false);
  }();

  final Player _player;
  late final VideoController _video;
  late final List<StreamSubscription<Object?>> _subscriptions;
  final _state = ValueNotifier(const PlaybackState());
  bool _disposed = false;

  // Pistes media_kit d'origine, retrouvées par identifiant pour les sélectionner.
  Map<String, AudioTrack> _audioById = const {};
  Map<String, SubtitleTrack> _subtitleById = const {};

  @override
  ValueListenable<PlaybackState> get state => _state;

  void _update(PlaybackState Function(PlaybackState) change) {
    if (!_disposed) _state.value = change(_state.value);
  }

  // Codecs que ce lecteur ne sait pas décoder (vus pendant cette lecture).
  final _badCodecs = <String>{};

  /// Décodeur audio introuvable (ex. TrueHD) : ce n'est pas la fin de la
  /// lecture. On passe à une piste qui se décode, avec un message passager.
  void _onError(String error) {
    final codec = undecodableCodec(error)?.toLowerCase();
    final st = _state.value;
    final current = st.audioTrack;
    final isAudio = codec != null &&
        (current?.codec?.toLowerCase() == codec ||
            st.audioTracks.any((t) => t.codec?.toLowerCase() == codec));
    if (!isAudio) {
      _update((s) => s.copyWith(error: error));
      return;
    }
    _badCodecs.add(codec);
    final failed = current?.codec?.toLowerCase() == codec
        ? current
        : st.audioTracks.firstWhere((t) => t.codec?.toLowerCase() == codec);
    final next = fallbackAudioTrack(st.audioTracks, failed, _badCodecs);
    _update((s) => s.copyWith(notice: PlaybackNotice.audioUnsupported(codec)));
    if (next != null) setAudioTrack(next);
  }

  void _onTracks(Tracks tracks) {
    _audioById = {for (final t in realTracks(tracks.audio)) t.id: t};
    _subtitleById = {for (final t in realTracks(tracks.subtitle)) t.id: t};
    _update((st) => st.copyWith(
          audioTracks: _audioById.values.map(toMediaTrack).toList(),
          subtitleTracks: _subtitleById.values.map(toMediaTrack).toList(),
        ));
    _syncSelected();
  }

  void _onSelectedTrack(Track track) {
    final audio = _audioById[track.audio.id];
    final subtitle = _subtitleById[track.subtitle.id];
    _update((st) => st.copyWith(
          audioTrack: audio == null ? null : toMediaTrack(audio),
          subtitleTrack: subtitle == null ? null : toMediaTrack(subtitle),
        ));
    // « auto » : mpv a choisi lui-même (piste par défaut du fichier), sans
    // dire laquelle. On la lui demande, sinon l'app affiche « aucune ».
    if (track.audio.id == 'auto' || track.subtitle.id == 'auto') {
      _syncSelected();
    }
  }

  /// Pistes réellement actives d'après mpv (`current-tracks/...`), juste
  /// après le chargement puis un peu plus tard (mpv choisit en démarrant).
  void _syncSelected() {
    _readSelected();
    Timer(const Duration(milliseconds: 600), _readSelected);
  }

  Future<void> _readSelected() async {
    final native = _player.platform;
    if (_disposed || native is! NativePlayer) return;
    try {
      final aid = await native.getProperty('current-tracks/audio/id',
          waitForInitialization: false);
      final sid = await native.getProperty('current-tracks/sub/id',
          waitForInitialization: false);
      if (_disposed) return;
      final audio = selectedTrack(aid, _audioById);
      final subtitle = selectedTrack(sid, _subtitleById);
      _update((st) => st.copyWith(
            audioTrack: audio == null ? st.audioTrack : toMediaTrack(audio),
            // Pas de piste de sous-titres active : vraiment désactivés.
            subtitleTrack: subtitle == null ? null : toMediaTrack(subtitle),
          ));
    } catch (_) {
      // Propriété absente (vieux mpv) : on garde ce que media_kit a dit.
    }
  }

  @override
  Future<void> open(PlaybackSource source) async {
    // Nouveau média : on repart d'un état vierge (pas d'ancienne erreur).
    _resumeTo = null;
    _update((_) => const PlaybackState());
    await _audioReady;
    final media = Media(source.uri, httpHeaders: source.headers);
    if (source.start <= Duration.zero) {
      await _player.open(media);
      return;
    }
    _resumeTo = source.start;
    _update((st) => st.copyWith(position: source.start));
    // Reprise : on attend que mpv connaisse la durée avant d'aller à la
    // position, sinon la demande est ignorée. Fichier illisible : on lit
    // depuis le début (l'erreur s'affiche par le flux d'erreurs).
    await _player.open(media, play: false);
    try {
      await _player.stream.duration
          .firstWhere((d) => d > Duration.zero)
          .timeout(startTimeout);
      await seek(source.start);
    } on TimeoutException {
      // durée inconnue : pas de reprise
      _resumeTo = null;
    }
    // Filet : si mpv ne confirme jamais la position, on la libère.
    Timer(const Duration(seconds: 3), () => _resumeTo = null);
    await _player.play();
  }

  /// Reprise en cours d'ouverture : la position affichée et publiée.
  Duration? _resumeTo;

  /// Attente maximale de la durée du fichier avant une reprise.
  static const startTimeout = Duration(seconds: 10);

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) {
    final max = _state.value.duration;
    final target = position < Duration.zero
        ? Duration.zero
        : (max > Duration.zero && position > max ? max : position);
    return _player.seek(target);
  }

  @override
  Future<void> setAudioTrack(MediaTrack track) async {
    final t = _audioById[track.id];
    if (t == null) return;
    // mpv recharge le décodeur audio et peut se mettre en pause : la lecture
    // reprend d'elle-même si elle avançait avant le changement.
    final wasPlaying = _player.state.playing;
    await _player.setAudioTrack(t);
    if (wasPlaying) {
      await _player.play();
      // Certains fichiers repassent en pause un instant après : on vérifie.
      await Future<void>.delayed(const Duration(milliseconds: 400));
      if (!_disposed && !_player.state.playing) await _player.play();
    }
  }

  @override
  Future<void> setSubtitleTrack(MediaTrack? track) async {
    final t = track == null ? SubtitleTrack.no() : _subtitleById[track.id];
    if (t != null) await _player.setSubtitleTrack(t);
  }

  @override
  Future<void> setVolume(int level, {bool muted = false}) =>
      _player.setVolume(muted ? 0 : level.clamp(0, 100).toDouble());

  @override
  Future<void> setSubtitleDelay(Duration delay) async {
    // Propriété mpv `sub-delay`, en secondes (pas d'API media_kit dédiée).
    final native = _player.platform;
    if (native is NativePlayer) {
      await native.setProperty(
          'sub-delay', (delay.inMilliseconds / 1000).toString());
    }
  }

  @override
  Widget buildVideo(
    BuildContext context, {
    SubtitleStyle subtitleStyle = const SubtitleStyle(),
  }) =>
      Video(
        controller: _video,
        controls: NoVideoControls,
        fill: Colors.black,
        subtitleViewConfiguration: SubtitleViewConfiguration(
          style: subtitleStyle.toTextStyle(),
          // La taille de texte globale de l'app s'applique aussi aux sous-titres.
          textScaler: MediaQuery.textScalerOf(context),
          padding: const EdgeInsets.fromLTRB(48, 0, 48, 64),
        ),
      );

  @override
  Future<void> dispose() async {
    _disposed = true;
    for (final s in _subscriptions) {
      await s.cancel();
    }
    _state.dispose();
    await _player.dispose();
  }
}

/// Piste dont l'identifiant mpv est [mpvId] (`""` ou inconnu : aucune).
@visibleForTesting
T? selectedTrack<T>(String mpvId, Map<String, T> byId) => byId[mpvId.trim()];

/// Retire les pistes virtuelles de mpv (`auto` : choix automatique,
/// `no` : désactivée) pour ne garder que celles du fichier.
@visibleForTesting
List<T> realTracks<T extends Object>(List<T> tracks) => tracks.where((t) {
      final id = switch (t) {
        AudioTrack(:final id) => id,
        SubtitleTrack(:final id) => id,
        _ => '',
      };
      return id != 'auto' && id != 'no';
    }).toList();

/// Convertit une piste media_kit en [MediaTrack] (indépendante du moteur).
@visibleForTesting
MediaTrack toMediaTrack(Object track) {
  final (id, title, language) = switch (track) {
    AudioTrack t => (t.id, t.title, t.language),
    SubtitleTrack t => (t.id, t.title, t.language),
    _ => throw ArgumentError.value(track, 'track', 'piste inconnue'),
  };
  return MediaTrack(
    id: id,
    title: title,
    language: language,
    codec: switch (track) {
      AudioTrack t => t.codec,
      SubtitleTrack t => t.codec,
      _ => null,
    },
    // L'audiodescription ne concerne que les pistes audio.
    isAudioDescription:
        track is AudioTrack && MediaTrack.looksLikeAudioDescription(title),
  );
}

/// Position à publier pendant une reprise ([resumeTo]) : celle de reprise,
/// tant que mpv n'y est pas arrivé (il annonce d'abord 0:00). Arrivé
/// (moins de 2 s d'écart), [release] libère la reprise.
Duration resumedPosition(
    Duration? resumeTo, Duration actual, void Function(Duration?) release) {
  if (resumeTo == null) return actual;
  if ((actual - resumeTo).abs() < const Duration(seconds: 2)) {
    release(null);
    return actual;
  }
  return resumeTo;
}
