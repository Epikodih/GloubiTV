import 'dart:async';

import 'package:clock/clock.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme.dart';
import '../browse/media_thumb.dart';
import 'playback_controller.dart';
import '../queue/queue_sheet.dart';
import 'player_screen.dart';

/// « 5:12 », « 1:02:03 ».
String formatTime(double seconds) {
  final s = seconds.isFinite && seconds > 0 ? seconds.floor() : 0;
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = (s % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$sec' : '$m:$sec';
}

/// « 5 min 12 s » pour le lecteur d'écran.
String spokenTime(AppLocalizations l10n, double seconds) {
  final s = seconds.isFinite && seconds > 0 ? seconds.floor() : 0;
  return l10n.spokenTime(s ~/ 60, s % 60);
}

/// Reconstruit [builder] régulièrement pendant la lecture, pour que la
/// position avance entre deux messages du cœur. Rien ne tourne en pause.
class PlaybackTicker extends StatefulWidget {
  const PlaybackTicker({super.key, required this.builder});

  final Widget Function(
          BuildContext context, PlaybackController playback, double position)
      builder;

  @override
  State<PlaybackTicker> createState() => _PlaybackTickerState();
}

class _PlaybackTickerState extends State<PlaybackTicker> {
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _sync(bool playing) {
    if (playing && _timer == null) {
      _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
        if (mounted) setState(() {});
      });
    } else if (!playing) {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final playback = PlaybackScope.of(context);
    _sync(playback.isPlaying && playback.connected);
    return widget.builder(context, playback, playback.positionAt(clock.now()));
  }
}

/// Mini-lecteur, toujours en bas de l'app dès qu'un média est en cours :
/// affiche, titre, série ou artiste, lecture / pause, progression. Un appui
/// ouvre le lecteur plein écran ; le fermer ne coupe rien.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final api = PlaybackScope.apiOf(context);
    return PlaybackTicker(builder: (context, playback, position) {
      if (!playback.hasMedia) {
        // Rien ne joue mais la file attend : on garde un accès à la file.
        return playback.queueLength > 0
            ? _QueueBar(count: playback.queueLength)
            : const SizedBox.shrink();
      }
      final duration = playback.duration;
      final subtitle =
          playback.connected ? playback.subtitle : l10n.playerReconnecting;
      final progress =
          duration > 0 ? (position / duration).clamp(0.0, 1.0) : 0.0;
      final playing = playback.isPlaying;
      // Carte arrondie qui flotte au-dessus des onglets.
      return GestureDetector(
        // Glisser vers le haut : ouvre le lecteur en grand.
        onVerticalDragEnd: (d) {
          if ((d.primaryVelocity ?? 0) < -250) openPlayerScreen(context);
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Material(
            key: const ValueKey('mini-player'),
            color: AppColors.surfaceHigh,
            elevation: 6,
            shadowColor: Colors.black,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Progression : décorative ici, la position est lue dans le
                // libellé du mini-lecteur.
                ExcludeSemantics(
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 3,
                    backgroundColor: AppColors.surfaceHigh,
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        button: true,
                        label: l10n.miniPlayerSemantics(
                          playback.title,
                          spokenTime(l10n, position),
                          spokenTime(l10n, duration),
                        ),
                        excludeSemantics: true,
                        child: InkWell(
                          key: const ValueKey('mini-player-open'),
                          onTap: () => openPlayerScreen(context),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.sm, vertical: 8),
                            child: Row(
                              children: [
                                MediaThumb(
                                  url: api.posterUrl(playback.media),
                                  headers: api.imageHeaders,
                                  kind: playback.kind,
                                  size: 48,
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(playback.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: RemoteText.title
                                              .copyWith(fontSize: 16)),
                                      if (subtitle != null)
                                        Row(children: [
                                          if (!playback.connected) ...[
                                            const Icon(
                                                Icons.sync_problem_rounded,
                                                size: 16,
                                                color: AppColors.textMuted),
                                            const SizedBox(width: 4),
                                          ],
                                          Flexible(
                                            child: Text(subtitle,
                                                key: const ValueKey(
                                                    'mini-player-subtitle'),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: RemoteText.muted
                                                    .copyWith(fontSize: 14)),
                                          ),
                                        ]),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('mini-player-toggle'),
                      tooltip: playing ? l10n.pause : l10n.play,
                      iconSize: 32,
                      constraints:
                          const BoxConstraints(minWidth: 56, minHeight: 56),
                      onPressed: playback.toggle,
                      icon: Icon(
                          playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: AppColors.text),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    });
  }
}

/// Accès à la file quand rien ne joue : « File d'attente · 3 », un appui
/// l'ouvre (on y lance un élément).
class _QueueBar extends StatelessWidget {
  const _QueueBar({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Material(
        key: const ValueKey('queue-bar'),
        color: AppColors.surfaceHigh,
        elevation: 6,
        shadowColor: Colors.black,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showQueueSheet(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm, vertical: 10),
            child: Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: AppBrand.gradient,
                  borderRadius: BorderRadius.circular(12),
                ),
                child:
                    const Icon(Icons.queue_music_rounded, color: Colors.white),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(l10n.queueWaiting(count),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RemoteText.title.copyWith(fontSize: 16)),
              ),
              const Icon(Icons.keyboard_arrow_up_rounded,
                  color: AppColors.textMuted),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Ouvre le lecteur plein écran par-dessus toute l'app.
Future<void> openPlayerScreen(BuildContext context) {
  final playback = PlaybackScope.read(context);
  final api = PlaybackScope.apiOf(context);
  final reduce = MediaQuery.disableAnimationsOf(context);
  return Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
    // Transparent : quand on le fait glisser vers le bas, l'app (et la
    // barre du bas) réapparaît dessous, comme sur Spotify.
    opaque: false,
    transitionDuration:
        reduce ? Duration.zero : const Duration(milliseconds: 320),
    reverseTransitionDuration:
        reduce ? Duration.zero : const Duration(milliseconds: 260),
    // Le lecteur s'ouvre au-dessus du Navigator de l'écran connecté : on lui
    // redonne le même état (le même objet, pas une copie).
    pageBuilder: (_, __, ___) => PlaybackScope(
      controller: playback,
      api: api,
      child: const PlayerScreen(),
    ),
    // Monte depuis le mini-lecteur, redescend en s'y réduisant.
    transitionsBuilder: (_, animation, __, child) => SlideTransition(
      position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(
          CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic)),
      child: child,
    ),
  ));
}
