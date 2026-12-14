import 'package:flutter/foundation.dart';

import 'playback_engine.dart';
import 'playback_state.dart';

/// Pistes choisies à la main (panneau de la TV ou téléphone), reprises au
/// média suivant : sans elles, chaque épisode repartirait sur les pistes
/// par défaut de son fichier (sous-titres réactivés, autre langue...).
///
/// On retient la langue (sinon le titre) de la piste, pas son numéro : il
/// change d'un fichier à l'autre.
class TrackPreferences {
  String? _audioLanguage;
  String? _audioTitle;

  /// `null` : jamais choisi (on laisse le fichier décider).
  bool? _subtitlesOn;
  String? _subtitleLanguage;
  String? _subtitleTitle;

  bool get hasChoice =>
      _audioLanguage != null || _audioTitle != null || _subtitlesOn != null;

  void chooseAudio(MediaTrack track) {
    _audioLanguage = _norm(track.language);
    _audioTitle = _norm(track.title);
  }

  /// [track] `null` : sous-titres désactivés.
  void chooseSubtitle(MediaTrack? track) {
    _subtitlesOn = track != null;
    _subtitleLanguage = _norm(track?.language);
    _subtitleTitle = _norm(track?.title);
  }

  void clear() {
    _audioLanguage = _audioTitle = null;
    _subtitlesOn = null;
    _subtitleLanguage = _subtitleTitle = null;
  }

  /// Applique les choix dès que le fichier de [engine] annonce ses pistes
  /// (une seule fois). Retourne de quoi arrêter d'attendre.
  VoidCallback applyWhenReady(PlaybackEngine engine) {
    var done = false;
    void listener() {
      if (done) return;
      final s = engine.state.value;
      if (s.audioTracks.isEmpty && s.subtitleTracks.isEmpty) return;
      done = true;
      engine.state.removeListener(listener);
      apply(engine, s);
    }

    engine.state.addListener(listener);
    listener();
    return () {
      done = true;
      engine.state.removeListener(listener);
    };
  }

  /// Choisit dans [state] les pistes qui ressemblent le plus aux choix.
  void apply(PlaybackEngine engine, PlaybackState state) {
    if (_audioLanguage != null || _audioTitle != null) {
      final audio = _match(state.audioTracks, _audioLanguage, _audioTitle);
      if (audio != null && audio != state.audioTrack) {
        engine.setAudioTrack(audio);
      }
    }
    switch (_subtitlesOn) {
      case null:
        break;
      case false:
        if (state.subtitleTrack != null) engine.setSubtitleTrack(null);
      case true:
        final sub =
            _match(state.subtitleTracks, _subtitleLanguage, _subtitleTitle);
        if (sub != null && sub != state.subtitleTrack) {
          engine.setSubtitleTrack(sub);
        }
    }
  }

  static String? _norm(String? v) {
    final t = v?.trim().toLowerCase();
    return (t == null || t.isEmpty) ? null : t;
  }

  /// Même langue (et même titre si possible), sinon même titre.
  static MediaTrack? _match(
      List<MediaTrack> tracks, String? language, String? title) {
    if (language != null) {
      final same = tracks.where((t) => _norm(t.language) == language).toList();
      if (same.isNotEmpty) {
        return same.firstWhere((t) => _norm(t.title) == title,
            orElse: () => same.first);
      }
    }
    if (title != null) {
      for (final t in tracks) {
        if (_norm(t.title) == title) return t;
      }
    }
    return null;
  }
}

/// Choix de pistes de la session (gardés tant que l'app tourne).
final trackPreferences = TrackPreferences();
