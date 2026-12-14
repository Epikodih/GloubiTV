import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import '../../config.dart';
import '../../l10n/app_localizations.dart';
import '../../theme.dart';
import '../browse/media_thumb.dart';
import '../queue/queue_sheet.dart';
import 'mini_player.dart';
import 'playback_controller.dart';

/// Lecteur plein écran du téléphone, sur un seul écran : affiche (qui
/// rétrécit pour tout faire tenir), barre de progression déplaçable, temps
/// écoulé / restant, précédent / suivant, volume, et en icônes aléatoire,
/// répétition, pistes audio et sous-titres ; accès à la file. Le refermer (« Réduire ») ne coupe pas la lecture :
/// elle tourne dans le cœur, cet écran n'en est qu'une vue.
class PlayerScreen extends StatelessWidget {
  const PlayerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        leading: IconButton(
          key: const ValueKey('player-close'),
          tooltip: l10n.playerMinimize,
          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32),
          onPressed: () => Navigator.of(context).pop(),
        ),
        // Seul le bouton en haut à gauche réduit le lecteur (pas de
        // glissement vers le bas : on le fermait sans le vouloir).
        title: Text(l10n.nowPlaying, style: RemoteText.title),
        centerTitle: true,
        actions: [
          // Musique : réduire (ou agrandir) le lecteur sur l'écran de la TV,
          // pour continuer à naviguer dessus pendant l'écoute.
          PlaybackTicker(
            builder: (context, playback, _) =>
                playback.hasMedia && playback.isAudio
                    ? IconButton(
                        key: const ValueKey('player-tv-toggle'),
                        tooltip: l10n.playerTvToggle,
                        icon: const Icon(Icons.picture_in_picture_alt_rounded),
                        onPressed: () =>
                            PlaybackScope.apiOf(context).togglePlayerOnTv(),
                      )
                    : const SizedBox.shrink(),
          ),
          IconButton(
            key: const ValueKey('player-queue'),
            tooltip: l10n.queueTitle,
            icon: const Icon(Icons.queue_music_rounded),
            onPressed: () => showQueueSheet(context),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: maxContentWidth),
            child: PlaybackTicker(
              builder: (context, playback, position) => playback.hasMedia
                  ? _Player(playback: playback, position: position)
                  : Center(
                      child: Text(l10n.nothingPlaying,
                          key: const ValueKey('nothing-playing'),
                          style: RemoteText.title),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Player extends StatelessWidget {
  const _Player({required this.playback, required this.position});

  final PlaybackController playback;
  final double position;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final api = PlaybackScope.apiOf(context);
    final square = playback.isAudio;
    final error = playback.error;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final switchDuration =
        reduce ? Duration.zero : const Duration(milliseconds: 350);
    // Clé du média : l'affiche et le titre changent en fondu quand on passe
    // au suivant.
    final mediaKey = ValueKey('${playback.media['id']}-${playback.title}');

    // Tout tient sur un écran, sans défilement : l'affiche prend la place
    // qui reste (elle rétrécit sur un petit téléphone), le reste garde sa
    // taille.
    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md, vertical: AppSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!playback.connected)
            _Banner(
                icon: Icons.sync_problem_rounded,
                text: l10n.playerReconnecting),
          if (error != null)
            _Banner(icon: Icons.error_outline_rounded, text: error),
          Expanded(
            child: LayoutBuilder(builder: (context, box) {
              final byWidth = box.maxWidth * (square ? 0.8 : 0.55);
              // Vidéo : affiche 2:3, la hauteur limite la largeur.
              final byHeight = square ? box.maxHeight : box.maxHeight / 1.5;
              final size = byWidth < byHeight ? byWidth : byHeight;
              return Center(
                child: AnimatedSwitcher(
                  duration: switchDuration,
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: ScaleTransition(
                        scale: Tween(begin: 0.92, end: 1.0).animate(a),
                        child: child),
                  ),
                  child: size < 40
                      ? const SizedBox.shrink()
                      : KeyedSubtree(
                          key: mediaKey,
                          child: MediaThumb(
                            url: api.posterUrl(playback.media),
                            headers: api.imageHeaders,
                            kind: playback.kind,
                            size: size,
                            square: square,
                          ),
                        ),
                ),
              );
            }),
          ),
          const SizedBox(height: AppSpacing.sm),
          AnimatedSwitcher(
            duration: switchDuration,
            transitionBuilder: (child, a) => FadeTransition(
              opacity: a,
              child: SlideTransition(
                position: Tween(begin: const Offset(0, 0.15), end: Offset.zero)
                    .animate(a),
                child: child,
              ),
            ),
            child: Column(
              key: mediaKey,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(playback.title,
                    key: const ValueKey('player-title'),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RemoteText.headline.copyWith(fontSize: 22)),
                if (playback.subtitle != null)
                  Text(playback.subtitle!,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: RemoteText.muted),
              ],
            ),
          ),
          _SeekBar(playback: playback, position: position),
          _Transport(playback: playback),
          const SizedBox(height: AppSpacing.xs),
          _VolumeRow(playback: playback),
          const SizedBox(height: AppSpacing.xs),
          // Options en icônes (libellé au survol / lu par le lecteur
          // d'écran) : aléatoire, répétition, piste audio, sous-titres.
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _OptionButton(
                key: const ValueKey('player-shuffle'),
                icon: Icons.shuffle_rounded,
                label: playback.shuffle ? l10n.shuffleOn : l10n.shuffleOff,
                selected: playback.shuffle,
                onTap: () => playback.setShuffle(!playback.shuffle),
              ),
              _OptionButton(
                key: const ValueKey('player-repeat'),
                icon: playback.repeat == 'one'
                    ? Icons.repeat_one_rounded
                    : Icons.repeat_rounded,
                label: switch (playback.repeat) {
                  'one' => l10n.repeatOne,
                  'all' => l10n.repeatAll,
                  _ => l10n.repeatOff,
                },
                selected: playback.repeat != 'off',
                onTap: () => playback.setRepeat(switch (playback.repeat) {
                  'off' => 'all',
                  'all' => 'one',
                  _ => 'off',
                }),
              ),
              // Même avec une seule piste : on voit sa langue.
              if (playback.audioTracks.isNotEmpty)
                _OptionButton(
                  key: const ValueKey('player-audio'),
                  icon: Icons.record_voice_over_rounded,
                  label: l10n.audioTrack,
                  selected: false,
                  onTap: () => _pickTrack(context, subtitles: false),
                ),
              if (playback.subtitleTracks.isNotEmpty)
                _OptionButton(
                  key: const ValueKey('player-subtitles'),
                  icon: playback.subtitleTrack == null
                      ? Icons.subtitles_off_outlined
                      : Icons.subtitles_rounded,
                  label: playback.subtitleTrack == null
                      ? l10n.subtitlesOff
                      : l10n.subtitles,
                  selected: playback.subtitleTrack != null,
                  onTap: () => _pickTrack(context, subtitles: true),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _pickTrack(BuildContext context, {required bool subtitles}) {
    final l10n = AppLocalizations.of(context)!;
    final tracks = subtitles ? playback.subtitleTracks : playback.audioTracks;
    final current = subtitles ? playback.subtitleTrack : playback.audioTrack;
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(subtitles ? l10n.subtitles : l10n.audioTrack,
                  style: RemoteText.title),
            ),
            if (subtitles)
              _TrackTile(
                label: l10n.subtitlesOff,
                selected: current == null,
                onTap: () {
                  playback.setSubtitleTrack(null);
                  Navigator.of(ctx).pop();
                },
              ),
            for (final (i, t) in tracks.indexed)
              _TrackTile(
                label: t.label(l10n.trackNumber(i + 1)),
                selected: current == t.id,
                onTap: () {
                  subtitles
                      ? playback.setSubtitleTrack(t.id)
                      : playback.setAudioTrack(t.id);
                  Navigator.of(ctx).pop();
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// Barre de progression déplaçable : la position suit le doigt, la
/// commande `seek` part au lâcher. Le lecteur d'écran lit le temps.
class _SeekBar extends StatefulWidget {
  const _SeekBar({required this.playback, required this.position});

  final PlaybackController playback;
  final double position;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final duration = widget.playback.duration;
    final max = duration > 0 ? duration : 1.0;
    final value = (_dragging ?? widget.position).clamp(0.0, max);
    return Column(
      children: [
        Slider(
          key: const ValueKey('player-seek'),
          value: value,
          max: max,
          semanticFormatterCallback: (v) => l10n.positionSemantics(
              spokenTime(l10n, v), spokenTime(l10n, duration)),
          onChanged: duration > 0 ? (v) => setState(() => _dragging = v) : null,
          onChangeEnd: (v) {
            setState(() => _dragging = null);
            widget.playback.seek(v);
          },
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: ExcludeSemantics(
            child: Row(
              children: [
                Text(formatTime(value),
                    key: const ValueKey('player-elapsed'),
                    style: RemoteText.muted),
                const Spacer(),
                Text('-${formatTime(duration - value)}',
                    key: const ValueKey('player-remaining'),
                    style: RemoteText.muted),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Transport extends StatelessWidget {
  const _Transport({required this.playback});

  final PlaybackController playback;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final playing = playback.isPlaying;
    Widget button(String key, IconData icon, String label, VoidCallback onTap,
            {double size = 32}) =>
        IconButton(
          key: ValueKey(key),
          tooltip: label,
          iconSize: size,
          constraints: const BoxConstraints(minWidth: 56, minHeight: 56),
          onPressed: onTap,
          icon: Icon(icon, color: AppColors.text),
        );
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        button('player-previous', Icons.skip_previous_rounded, l10n.previous,
            playback.previous),
        button('player-back10', Icons.replay_10_rounded, l10n.seekBack(10),
            () => playback.seekBy(-10)),
        Container(
          decoration: const BoxDecoration(
            gradient: AppBrand.gradient,
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: AppBrand.glow, blurRadius: 16)],
          ),
          child: IconButton(
            key: const ValueKey('player-toggle'),
            tooltip: playing ? l10n.pause : l10n.play,
            iconSize: 44,
            constraints: const BoxConstraints(minWidth: 72, minHeight: 72),
            onPressed: playback.toggle,
            icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                color: AppColors.onPrimary),
          ),
        ),
        button('player-forward30', Icons.forward_30_rounded,
            l10n.seekForward(30), () => playback.seekBy(30)),
        button(
            'player-next', Icons.skip_next_rounded, l10n.next, playback.next),
      ],
    );
  }
}

class _VolumeRow extends StatefulWidget {
  const _VolumeRow({required this.playback});

  final PlaybackController playback;

  @override
  State<_VolumeRow> createState() => _VolumeRowState();
}

class _VolumeRowState extends State<_VolumeRow> {
  double? _dragging;

  // Le son change pendant qu'on glisse : au plus un envoi toutes les
  // 120 ms, puis la valeur finale au relâchement.
  static const _every = Duration(milliseconds: 120);
  DateTime? _lastSent;
  int? _lastLevel;

  void _send(int level, {bool force = false}) {
    final now = DateTime.now();
    if (level == _lastLevel && !force) return;
    if (!force && _lastSent != null && now.difference(_lastSent!) < _every) {
      return;
    }
    _lastSent = now;
    _lastLevel = level;
    widget.playback.setVolume(level);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final p = widget.playback;
    final muted = p.muted;
    final value = (_dragging ?? p.volume.toDouble()).clamp(0.0, 100.0);
    final shown = muted ? 0.0 : value;
    // Carte arrondie : bouton muet, barre épaisse au dégradé de la marque,
    // pourcentage à droite.
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 4, AppSpacing.sm, 4),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.surfaceHigh),
      ),
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('player-mute'),
            tooltip: muted ? l10n.unmute : l10n.mute,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: () => p.setMuted(!muted),
            icon: Icon(
                muted || value == 0
                    ? Icons.volume_off_rounded
                    : value < 50
                        ? Icons.volume_down_rounded
                        : Icons.volume_up_rounded,
                color: muted ? AppColors.textMuted : AppColors.text),
          ),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 10,
                trackShape: const _GradientTrackShape(),
                thumbColor: Colors.white,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 11),
                overlayColor: AppBrand.violet.withValues(alpha: 0.2),
                tickMarkShape: SliderTickMarkShape.noTickMark,
                showValueIndicator: ShowValueIndicator.never,
              ),
              child: Slider(
                key: const ValueKey('player-volume'),
                value: shown,
                max: 100,
                divisions: 20,
                semanticFormatterCallback: (v) =>
                    l10n.volumeSemantics(v.round()),
                onChanged: (v) {
                  setState(() => _dragging = v);
                  _send(v.round());
                },
                onChangeEnd: (v) {
                  setState(() => _dragging = null);
                  if (v.round() != _lastLevel) _send(v.round(), force: true);
                  _lastSent = null;
                  _lastLevel = null;
                },
              ),
            ),
          ),
          SizedBox(
            width: 40,
            child: ExcludeSemantics(
              child: Text(
                '${shown.round()}',
                key: const ValueKey('player-volume-value'),
                textAlign: TextAlign.end,
                style: RemoteText.title.copyWith(
                  fontSize: 16,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Bouton à bascule avec texte : l'état est écrit (« Aléatoire activé »),
/// pas seulement porté par la couleur.
/// Option du lecteur en icône : remplie du dégradé quand elle est active.
/// Le libellé (état écrit) sert d'infobulle et de nom au lecteur d'écran.
class _OptionButton extends StatelessWidget {
  const _OptionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : AppDurations.fast;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: AnimatedContainer(
          duration: duration,
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: selected ? AppBrand.gradient : null,
            color: selected ? null : AppColors.surface,
            border: Border.all(
                color: selected ? Colors.transparent : AppColors.surfaceHigh),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Icon(icon,
                  color: selected ? Colors.white : AppColors.textMuted),
            ),
          ),
        ),
      ),
    );
  }
}

class _TrackTile extends StatelessWidget {
  const _TrackTile({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      minTileHeight: 56,
      selected: selected,
      leading: Icon(selected
          ? Icons.radio_button_checked_rounded
          : Icons.radio_button_off_rounded),
      title: Text(label, style: RemoteText.body),
      onTap: onTap,
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Row(children: [
        Icon(icon, color: AppColors.text),
        const SizedBox(width: AppSpacing.sm),
        Expanded(child: Text(text, style: RemoteText.body)),
      ]),
    );
  }
}

/// Piste de la barre de volume : fond sombre, partie remplie au dégradé
/// bleu → violet de la marque, bouts arrondis.
class _GradientTrackShape extends SliderTrackShape with BaseSliderTrackShape {
  const _GradientTrackShape();

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
  }) {
    final rect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final radius = Radius.circular(rect.height / 2);
    final canvas = context.canvas;
    canvas.drawRRect(RRect.fromRectAndRadius(rect, radius),
        Paint()..color = AppColors.surfaceHigh);
    final filled =
        Rect.fromLTRB(rect.left, rect.top, thumbCenter.dx, rect.bottom);
    if (filled.width <= 0) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(filled, radius),
      Paint()..shader = AppBrand.gradient.createShader(rect),
    );
  }
}
