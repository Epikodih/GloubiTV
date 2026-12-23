import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import '../widgets/focus_hint.dart';
import '../widgets/idle_cursor.dart';
import '../widgets/quit_corner_button.dart';
import 'playback_engine.dart';
import 'playback_state.dart';
import 'subtitle_style.dart';
import 'player_timeline.dart';
import 'time_format.dart';
import 'track_panel.dart';

/// Écran de lecture plein écran, piloté à la télécommande.
///
/// Touches (contrôles masqués) :
///   Entrée / OK / Espace   lecture ↔ pause
///   ← / →                  recule / avance de [timelineStep], sans les afficher
///   ↑ / ↓                  affiche les contrôles
///   Retour / Échap         quitte la lecture
///
/// Contrôles affichés : les flèches déplacent le focus entre les boutons,
/// Entrée active le bouton. Ils se masquent après [hideDelay] sans touche,
/// uniquement pendant la lecture (en pause, ils restent visibles).
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    required this.engine,
    required this.source,
    this.hideDelay = const Duration(seconds: 5),
    this.subtitleStyle = const SubtitleStyle(),
    this.onSubtitleStyleChanged,
    this.onClosing,
    this.open = true,
    this.onMinimize,
    this.onQueue,
    this.onSkip,
    this.focusSkip,
    this.shouldRelease,
    this.timelineStep = videoTimelineStep,
  });

  /// Ouvre [source] au démarrage. Faux quand on rouvre en grand une musique
  /// qui jouait déjà dans la barre du bas.
  final bool open;

  /// Musique : « Réduire » (et Retour) ferme l'écran sans couper le son, la
  /// lecture continue dans la barre du bas. Absent : pas de bouton.
  final VoidCallback? onMinimize;

  /// Ouvre la file d'attente (bouton, touche L) ; se termine à sa fermeture.
  final Future<void> Function()? onQueue;

  /// Média précédent (-1) ou suivant (1) de la file.
  final ValueChanged<int>? onSkip;

  /// Ouvert par « précédent » (-1) ou « suivant » (1) : ce bouton garde le
  /// focus, pour passer plusieurs médias de suite.
  final int? focusSkip;

  /// Faux quand l'écran se ferme pour passer en barre du bas : le moteur
  /// n'est alors ni libéré ni arrêté.
  final bool Function()? shouldRelease;

  /// Moteur de lecture. L'écran l'ouvre, puis le libère en se fermant.
  final PlaybackEngine engine;
  final PlaybackSource source;
  final Duration hideDelay;

  /// Apparence des sous-titres au lancement (réglée par le profil).
  final SubtitleStyle subtitleStyle;

  /// Appelé quand l'utilisateur change l'apparence dans le panneau, pour la
  /// garder d'une lecture à l'autre.
  final ValueChanged<SubtitleStyle>? onSubtitleStyleChanged;

  /// Appelé à la fermeture, avec le dernier état, juste avant de libérer le
  /// moteur (le cœur enregistre ainsi la position de reprise).
  final ValueChanged<PlaybackState>? onClosing;

  /// Pas de ← / → sur la timeline : films et séries, musique.
  static const videoTimelineStep = Duration(seconds: 10);
  static const musicTimelineStep = Duration(seconds: 5);
  final Duration timelineStep;

  static const rewindStep = Duration(seconds: 10);
  static const forwardStep = Duration(seconds: 30);

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  // skipTraversal : l'écran reçoit les touches qui remontent des boutons,
  // mais les flèches ne doivent jamais lui donner le focus.
  final _rootFocus = FocusNode(debugLabel: 'player', skipTraversal: true);
  final _playFocus = FocusNode(debugLabel: 'player.play');
  late final _subtitleStyle = ValueNotifier(widget.subtitleStyle);
  Timer? _hideTimer;
  bool _panelOpen = false;
  bool _controlsVisible = true;

  /// ← / → contrôles masqués : fine barre de position, un court instant.
  bool _seekBarVisible = false;
  Timer? _seekBarTimer;

  PlaybackEngine get _engine => widget.engine;

  static final _selectKeys = {
    LogicalKeyboardKey.select,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.gameButtonA,
    LogicalKeyboardKey.space,
  };

  static final _arrowKeys = {
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
  };

  static final _backKeys = {
    LogicalKeyboardKey.escape,
    LogicalKeyboardKey.goBack,
    LogicalKeyboardKey.browserBack,
    LogicalKeyboardKey.backspace,
    LogicalKeyboardKey.gameButtonB,
  };

  @override
  void initState() {
    super.initState();
    _engine.state.addListener(_onEngineState);
    _subtitleStyle.addListener(
        () => widget.onSubtitleStyleChanged?.call(_subtitleStyle.value));
    if (widget.open) _engine.open(widget.source);
    _scheduleHide();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _seekBarTimer?.cancel();
    _noticeTimer?.cancel();
    // Après la fermeture : l'arbre est verrouillé pendant dispose().
    scheduleMicrotask(() => quitCornerVisible.value = true);
    _engine.state.removeListener(_onEngineState);
    _rootFocus.dispose();
    _playFocus.dispose();
    _subtitleStyle.dispose();
    if (widget.shouldRelease?.call() ?? true) {
      widget.onClosing?.call(_engine.state.value);
      _engine.dispose();
    }
    super.dispose();
  }

  // Vrai si la lecture avance (ni pause, ni erreur, ni fin).
  bool _wasRunning = false;

  // Réagit seulement aux changements lecture ↔ arrêt (pas à chaque position) :
  // en pause, en erreur ou à la fin, les contrôles restent visibles.
  // Message passager affiché (piste remplacée…), et quand l'effacer.
  PlaybackNotice? _notice;
  PlaybackNotice? _seenNotice;
  Timer? _noticeTimer;

  void _onEngineState() {
    final s = _engine.state.value;
    if (s.notice != null && !identical(s.notice, _seenNotice)) {
      _seenNotice = s.notice;
      _noticeTimer?.cancel();
      _noticeTimer = Timer(const Duration(seconds: 5), () {
        if (mounted) setState(() => _notice = null);
      });
      setState(() => _notice = s.notice);
    }
    final running = s.playing && s.error == null && !s.completed;
    if (running == _wasRunning) return;
    _wasRunning = running;
    if (running) {
      _scheduleHide();
    } else {
      // Le délai relancé ici ne masque rien : il vérifie que la lecture avance.
      _showControls();
    }
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(widget.hideDelay, () {
      final s = _engine.state.value;
      if (!mounted || _panelOpen || !s.playing || s.error != null) return;
      _hideControls();
    });
  }

  void _hideControls() {
    _hideTimer?.cancel();
    setState(() => _controlsVisible = false);
    quitCornerVisible.value = false;
    cursorHidden.value = true;
    // Le focus revient à l'écran : une flèche réaffiche les contrôles.
    _rootFocus.requestFocus();
  }

  void _showControls() {
    if (!mounted) return;
    if (!_controlsVisible) {
      setState(() => _controlsVisible = true);
      quitCornerVisible.value = true;
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _playFocus.requestFocus());
    }
    _scheduleHide();
  }

  /// Panneau « Audio et sous-titres » : les contrôles restent affichés
  /// pendant qu'il est ouvert, puis le focus revient sur Lecture / Pause.
  Future<void> _openTrackPanel() => _openOver(() =>
      showTrackPanel(context, engine: _engine, subtitleStyle: _subtitleStyle));

  /// Ouvre quelque chose par-dessus : d'ici sa fermeture, le lecteur ne
  /// reprend pas le focus.
  Future<void> _openOver(Future<void> Function() open) async {
    _panelOpen = true;
    _hideTimer?.cancel();
    if (!_controlsVisible) setState(() => _controlsVisible = true);
    quitCornerVisible.value = true;
    await open();
    _panelOpen = false;
    if (!mounted) return;
    _playFocus.requestFocus();
    _scheduleHide();
  }

  void _showSeekBar() {
    if (!_seekBarVisible) setState(() => _seekBarVisible = true);
    _seekBarTimer?.cancel();
    _seekBarTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _seekBarVisible = false);
    });
  }

  Future<void> _seekBy(Duration delta) =>
      _engine.seek(_engine.state.value.position + delta);

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;

    if (_backKeys.contains(key)) {
      // Musique : Retour réduit le lecteur, le son continue.
      final minimize = widget.onMinimize;
      if (minimize != null) {
        minimize();
      } else {
        Navigator.of(context).maybePop();
      }
      return KeyEventResult.handled;
    }

    // Touches multimédia : actives que les contrôles soient visibles ou non.
    if (key == LogicalKeyboardKey.mediaPlayPause) {
      _engine.togglePlay();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaPlay) {
      _engine.play();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaPause) {
      _engine.pause();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaRewind) {
      _seekBy(-PlayerScreen.rewindStep);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaFastForward) {
      _seekBy(PlayerScreen.forwardStep);
      return KeyEventResult.handled;
    }

    // File d'attente, comme partout dans l'app.
    final queue = widget.onQueue;
    if (key == LogicalKeyboardKey.keyL && queue != null) {
      if (event is KeyDownEvent) _openOver(queue);
      return KeyEventResult.handled;
    }

    // Espace : lecture / pause, contrôles affichés ou non.
    if (key == LogicalKeyboardKey.space) {
      if (event is KeyDownEvent) _engine.togglePlay();
      _showControls();
      return KeyEventResult.handled;
    }

    // Contrôles visibles : les boutons gèrent Entrée, les flèches déplacent
    // le focus. On relance seulement le délai de masquage.
    if (_controlsVisible) {
      _scheduleHide();
      return KeyEventResult.ignored;
    }

    // Contrôles masqués : ← / → avancent sans les afficher (comme sur la
    // timeline), ↑ / ↓ les affichent, Entrée bascule lecture / pause.
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight) {
      _seekBy(
          widget.timelineStep * (key == LogicalKeyboardKey.arrowLeft ? -1 : 1));
      _showSeekBar();
      return KeyEventResult.handled;
    }
    if (_selectKeys.contains(key)) {
      _engine.togglePlay();
      _showControls();
      return KeyEventResult.handled;
    }
    if (_arrowKeys.contains(key)) {
      // Touche gardée enfoncée (↑ vient de masquer) : ne réaffiche pas.
      if (event is KeyDownEvent) _showControls();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        // Pas d'autofocus ici : c'est le bouton Lecture/Pause qui l'a au départ.
        // Les touches non traitées par les boutons remontent jusqu'à ce nœud.
        focusNode: _rootFocus,
        onKeyEvent: _onKey,
        // Souris : la bouger (ou cliquer sur la vidéo) affiche les contrôles.
        child: MouseRegion(
          onHover: (e) {
            if (mouseMoved(e)) _showControls();
          },
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _showControls,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // La vidéo n'a pas de sens pour le lecteur d'écran.
                ExcludeSemantics(
                  child: ValueListenableBuilder<SubtitleStyle>(
                    valueListenable: _subtitleStyle,
                    builder: (context, style, _) =>
                        _engine.buildVideo(context, subtitleStyle: style),
                  ),
                ),
                ValueListenableBuilder<PlaybackState>(
                  valueListenable: _engine.state,
                  builder: (context, state, _) => _StatusLayer(state: state),
                ),
                // Message passager, en haut (ne coupe pas la lecture).
                if (_notice != null)
                  Positioned(
                    top: AppSpacing.overscanV + AppSpacing.md,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: _NoticeBanner(
                        key: const ValueKey('player-notice'),
                        text: switch (_notice!) {
                          PlaybackNotice(:final codec) =>
                            AppLocalizations.of(context)!
                                .playerAudioUnsupported(codec.toUpperCase()),
                        },
                      ),
                    ),
                  ),
                if (_seekBarVisible && !_controlsVisible)
                  Positioned(
                    left: AppSpacing.overscanH,
                    right: AppSpacing.overscanH,
                    bottom: AppSpacing.overscanV,
                    child: ValueListenableBuilder<PlaybackState>(
                      valueListenable: _engine.state,
                      builder: (context, state, _) => _SeekBar(state: state),
                    ),
                  ),
                // Masqué : contrôles retirés de l'arbre (focus et lecteur d'écran).
                AnimatedOpacity(
                  opacity: _controlsVisible ? 1 : 0,
                  duration: reduce ? Duration.zero : AppDurations.normal,
                  child: _controlsVisible
                      ? ValueListenableBuilder<PlaybackState>(
                          valueListenable: _engine.state,
                          builder: (context, state, _) => _Controls(
                            title: widget.source.title,
                            state: state,
                            playFocus: _playFocus,
                            onTogglePlay: _engine.togglePlay,
                            onRewind: () => _seekBy(-PlayerScreen.rewindStep),
                            onForward: () => _seekBy(PlayerScreen.forwardStep),
                            onTimelineStep: (direction) {
                              _seekBy(widget.timelineStep * direction);
                              _showControls();
                            },
                            onHide: _hideControls,
                            onTracks: _openTrackPanel,
                            onClose: () => Navigator.of(context).maybePop(),
                            onMinimize: widget.onMinimize,
                            onSkip: widget.onSkip,
                            focusSkip: widget.focusSkip,
                            onQueue: switch (widget.onQueue) {
                              final open? => () => _openOver(open),
                              null => null,
                            },
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Chargement, erreur ou fin de lecture, au centre de l'écran.
class _StatusLayer extends StatelessWidget {
  const _StatusLayer({required this.state});

  final PlaybackState state;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final reduce = MediaQuery.disableAnimationsOf(context);

    final String? text;
    if (state.error != null) {
      text = l10n.playerError(state.error!);
    } else if (state.completed) {
      text = l10n.playerEnded;
    } else if (state.buffering) {
      text = l10n.playerLoading;
    } else {
      text = null;
    }
    if (text == null) return const SizedBox.shrink();

    return Center(
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: AppColors.background.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Animations désactivées : pas de roue qui tourne, le texte suffit.
            if (state.buffering && state.error == null && !reduce) ...[
              CircularProgressIndicator(color: AppColors.text),
              const SizedBox(height: AppSpacing.sm),
            ],
            Semantics(
              liveRegion: true,
              child: Text(
                text,
                style: AppText.title.copyWith(
                    color:
                        state.error != null ? AppColors.error : AppColors.text),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bandeau du bas : titre, barre de progression, boutons.
class _Controls extends StatelessWidget {
  const _Controls({
    required this.title,
    required this.state,
    required this.playFocus,
    required this.onTogglePlay,
    required this.onRewind,
    required this.onForward,
    required this.onTimelineStep,
    required this.onHide,
    required this.onTracks,
    required this.onClose,
    this.onMinimize,
    this.onQueue,
    this.onSkip,
    this.focusSkip,
  });

  final String title;
  final PlaybackState state;
  final FocusNode playFocus;
  final VoidCallback onTogglePlay;
  final VoidCallback onRewind;
  final VoidCallback onForward;

  /// ← (-1) / → (1) sur la timeline.
  final ValueChanged<int> onTimelineStep;

  /// ↑ sur la timeline : masque les contrôles tout de suite.
  final VoidCallback onHide;
  final VoidCallback onTracks;

  /// Quitter le lecteur (à la souris ; Retour fait de même au clavier).
  final VoidCallback onClose;

  /// Musique : réduire en barre du bas (la lecture continue).
  final VoidCallback? onMinimize;
  final VoidCallback? onQueue;
  final ValueChanged<int>? onSkip;
  final int? focusSkip;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final position = formatPlaybackTime(state.position);
    final duration = formatPlaybackTime(state.duration);
    final total = state.duration.inMilliseconds;
    final progress = total > 0
        ? (state.position.inMilliseconds / total).clamp(0.0, 1.0)
        : 0.0;

    return Align(
      alignment: Alignment.bottomCenter,
      child: DecoratedBox(
        // Dégradé sombre : texte blanc lisible quelle que soit l'image.
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x00000000), Color(0xE6000000)],
          ),
        ),
        child: TvSafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg, AppSpacing.xl, AppSpacing.lg, AppSpacing.md),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Semantics(
                  header: true,
                  child: Text(title,
                      style: AppText.headline,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ),
                if (!state.playing && state.error == null && !state.completed)
                  // L'état est écrit en toutes lettres, pas seulement par l'icône.
                  Text(l10n.playerPaused, style: AppText.label),
                const SizedBox(height: AppSpacing.sm),
                PlayerTimeline(
                  position: position,
                  duration: duration,
                  progress: progress,
                  onStep: onTimelineStep,
                  onUp: onHide,
                ),
                const SizedBox(height: AppSpacing.md),
                // Fermer à gauche, la lecture au milieu, le reste à droite.
                Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: _ControlButton(
                          key: const ValueKey('player-close'),
                          icon: Icons.close_rounded,
                          label: l10n.playerClose,
                          onTap: onClose,
                        ),
                      ),
                    ),
                    if (onSkip case final skip?) ...[
                      _ControlButton(
                        key: const ValueKey('player-previous'),
                        icon: Icons.skip_previous_rounded,
                        label: l10n.playerPrevious,
                        onTap: () => skip(-1),
                        autofocus: focusSkip == -1,
                      ),
                      const SizedBox(width: AppSpacing.md),
                    ],
                    _ControlButton(
                      icon: Icons.replay_10,
                      label: l10n.playerRewind,
                      onTap: onRewind,
                    ),
                    const SizedBox(width: AppSpacing.md),
                    _ControlButton(
                      icon: state.playing ? Icons.pause : Icons.play_arrow,
                      label: state.playing ? l10n.playerPause : l10n.playerPlay,
                      onTap: onTogglePlay,
                      focusNode: playFocus,
                      autofocus: onSkip == null || focusSkip == null,
                      large: true,
                    ),
                    const SizedBox(width: AppSpacing.md),
                    _ControlButton(
                      icon: Icons.forward_30,
                      label: l10n.playerForward,
                      onTap: onForward,
                    ),
                    if (onSkip case final skip?) ...[
                      const SizedBox(width: AppSpacing.md),
                      _ControlButton(
                        key: const ValueKey('player-next'),
                        icon: Icons.skip_next_rounded,
                        label: l10n.playerNext,
                        onTap: () => skip(1),
                        autofocus: focusSkip == 1,
                      ),
                    ],
                    Expanded(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          _ControlButton(
                            key: const ValueKey('player-tracks'),
                            icon: Icons.subtitles_outlined,
                            label: l10n.playerTracks,
                            onTap: onTracks,
                          ),
                          if (onQueue != null) ...[
                            const SizedBox(width: AppSpacing.sm),
                            _ControlButton(
                              key: const ValueKey('player-queue'),
                              icon: Icons.queue_music_rounded,
                              label: l10n.queueTitle,
                              onTap: onQueue!,
                            ),
                          ],
                          if (onMinimize != null) ...[
                            const SizedBox(width: AppSpacing.sm),
                            _ControlButton(
                              key: const ValueKey('player-minimize'),
                              icon: Icons.keyboard_arrow_down_rounded,
                              label: l10n.playerMinimize,
                              onTap: onMinimize!,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Où en est la lecture, en une ligne fine : seul repère affiché quand on
/// avance contrôles masqués.
class _SeekBar extends StatelessWidget {
  const _SeekBar({required this.state});

  final PlaybackState state;

  @override
  Widget build(BuildContext context) {
    final total = state.duration.inMilliseconds;
    // Ombre : lisible sur une image claire.
    final style = AppText.label.copyWith(
        color: Colors.white,
        shadows: const [Shadow(color: Colors.black, blurRadius: 8)]);
    return Row(
      key: const ValueKey('player-seek-bar'),
      children: [
        Text(formatPlaybackTime(state.position), style: style),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: LinearProgressIndicator(
            value: total > 0
                ? (state.position.inMilliseconds / total).clamp(0.0, 1.0)
                : 0,
            minHeight: 6,
            borderRadius: BorderRadius.circular(999),
            color: AppColors.primary,
            backgroundColor: Colors.black.withValues(alpha: 0.5),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Text(formatPlaybackTime(state.duration), style: style),
      ],
    );
  }
}

/// Bouton rond du lecteur : grande icône, focus du design system (contour
/// blanc épais), libellé lu par le lecteur d'écran.
class _ControlButton extends StatelessWidget {
  const _ControlButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.focusNode,
    this.autofocus = false,
    this.large = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.textScalerOf(context).scale(large ? 96 : 72);
    return FocusHint(
      label: label,
      above: true,
      child: SizedBox(
        width: size,
        height: size,
        child: FocusableCard(
          focusNode: focusNode,
          autofocus: autofocus,
          onTap: onTap,
          borderRadius: 999,
          semanticLabel: label,
          child: Center(
            child: Icon(icon, size: size * 0.55, color: AppColors.text),
          ),
        ),
      ),
    );
  }
}

class _NoticeBanner extends StatelessWidget {
  const _NoticeBanner({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md, vertical: AppSpacing.sm),
        decoration: BoxDecoration(
          color: AppColors.surface.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.info_outline_rounded, color: AppColors.textMuted),
          const SizedBox(width: AppSpacing.sm),
          Flexible(child: Text(text, style: AppText.label)),
        ]),
      ),
    );
  }
}
