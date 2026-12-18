import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme.dart';
import '../playback/mini_player.dart';
import '../playback/playback_controller.dart';
import 'library_api.dart';
import 'media_page.dart';
import 'media_thumb.dart';

/// Médias qui contiennent d'autres médias (on les ouvre pour parcourir).
bool isContainer(String? kind) => switch (kind) {
      'series' || 'season' || 'artist' || 'album' || 'podcast' => true,
      _ => false,
    };

/// Ligne secondaire d'un média : « Film · 2010 · 1 h 40 », « Épisode 3 ·
/// 24 min », « Indisponible ». Toujours écrite : rien n'est porté par la
/// seule icône ou la seule couleur.
String mediaFacts(AppLocalizations l10n, Media m) {
  final kind = m['kind'] as String?;
  final n = m['sort_number'];
  final parts = <String>[
    if (n is num && kind == 'season')
      l10n.seasonNumber(n.toInt())
    else if (n is num && (kind == 'episode' || kind == 'podcast_episode'))
      l10n.episodeNumber(n.toInt())
    else if (n is num && kind == 'track')
      l10n.trackNumber(n.toInt())
    else
      kindLabel(l10n, kind),
    if (m['year'] != null && kind != 'track' && kind != 'episode')
      '${m['year']}',
    if (m['duration_s'] is num && (m['duration_s'] as num) > 0)
      durationText(l10n, (m['duration_s'] as num).toInt()),
    if (m['status'] == 'missing') l10n.unavailable,
  ];
  return parts.where((p) => p.isNotEmpty).join(' · ');
}

/// « 1 h 40 », « 24 min », « 3:45 » pour un morceau.
String durationText(AppLocalizations l10n, int seconds) {
  if (seconds < 600) return formatTime(seconds.toDouble());
  final minutes = (seconds / 60).round();
  return minutes < 60
      ? l10n.durationMinutes(minutes)
      : l10n.durationHours(minutes ~/ 60, minutes % 60);
}

/// Un média dans une liste : affiche, titre, infos. Un appui ouvre sa page
/// (sur le téléphone seulement : la TV ne bouge pas). Pour un épisode ou un
/// morceau, un bouton « Lire » le lance directement sur la TV, et le
/// bouton ⋮ propose « Lire ensuite » et « Ajouter à la file » sans ouvrir
/// sa page.
class MediaTile extends StatelessWidget {
  const MediaTile({super.key, required this.item, this.onPlay});

  final Media item;

  /// Lecture directe (épisodes, morceaux). Absent : pas de bouton.
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final api = PlaybackScope.apiOf(context);
    final title = '${item['title'] ?? ''}';
    final kind = item['kind'] as String?;
    final missing = item['status'] == 'missing';
    final facts = mediaFacts(l10n, item);
    // Carte arrondie, légèrement détachée du fond.
    return Opacity(
      opacity: missing ? 0.55 : 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
        child: ListTile(
          key: ValueKey('media-${item['id']}'),
          minTileHeight: 72,
          tileColor: AppColors.surface.withValues(alpha: 0.85),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
            side: BorderSide(color: AppColors.surfaceHigh),
          ),
          contentPadding: const EdgeInsets.only(left: 8, right: 4),
          leading: MediaThumb(
            url: api.posterUrl(item),
            headers: api.imageHeaders,
            kind: kind,
            size: 52,
            square: true,
          ),
          title: Text(title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: RemoteText.body.copyWith(fontWeight: FontWeight.w600)),
          subtitle: facts.isEmpty
              ? null
              : Text(facts, style: RemoteText.muted.copyWith(fontSize: 14)),
          onTap: () => openMediaPage(context, item),
          trailing: isContainer(kind)
              ? ExcludeSemantics(
                  child: Icon(Icons.chevron_right_rounded,
                      color: AppColors.textMuted))
              : Row(mainAxisSize: MainAxisSize.min, children: [
                  if (onPlay != null)
                    IconButton(
                      key: ValueKey('play-${item['id']}'),
                      tooltip: l10n.playTitleOnTv(title),
                      constraints:
                          const BoxConstraints(minWidth: 48, minHeight: 48),
                      onPressed: missing ? null : onPlay,
                      icon: Icon(Icons.play_circle_fill_rounded,
                          color: AppColors.primary, size: 34),
                    ),
                  if (!missing)
                    IconButton(
                      key: ValueKey('more-${item['id']}'),
                      tooltip: l10n.moreOptionsFor(title),
                      constraints:
                          const BoxConstraints(minWidth: 40, minHeight: 48),
                      onPressed: () => showMediaOptions(context, item),
                      icon: Icon(Icons.more_vert_rounded,
                          color: AppColors.textMuted),
                    ),
                ]),
        ),
      ),
    );
  }
}

/// Options d'un morceau (ou épisode, film) depuis une liste : « Lire
/// ensuite » et « Ajouter à la file », sans ouvrir sa page.
Future<void> showMediaOptions(BuildContext context, Media item) {
  final l10n = AppLocalizations.of(context)!;
  final api = PlaybackScope.apiOf(context);
  final id = item['id'] as Object;
  Future<void> run(BuildContext sheet, QueueWhere where, String done) {
    Navigator.of(sheet).pop();
    return runPlayAction(context, () => api.enqueue(id, where), done: done);
  }

  // Le message de l'action précédente ne doit pas cacher le menu.
  ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.surface,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
            child: Text('${item['title'] ?? ''}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: RemoteText.title),
          ),
          ListTile(
            key: const ValueKey('menu-next'),
            leading: const Icon(Icons.playlist_play_rounded),
            title: Text(l10n.playNext, style: RemoteText.body),
            onTap: () => run(sheet, QueueWhere.next, l10n.addedNext),
          ),
          ListTile(
            key: const ValueKey('menu-queue'),
            leading: const Icon(Icons.playlist_add_rounded),
            title: Text(l10n.addToQueue, style: RemoteText.body),
            onTap: () => run(sheet, QueueWhere.end, l10n.addedToQueue),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
      ),
    ),
  );
}

/// Ouvre la page d'un média dans l'onglet en cours.
Future<void> openMediaPage(BuildContext context, Media item) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => MediaPage(item: item),
    ));

/// Titre de section (« Saisons », « Morceaux »…).
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.xs),
        child: Semantics(
          header: true,
          child: Text(text, style: RemoteText.title),
        ),
      );
}
