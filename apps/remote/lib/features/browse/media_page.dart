import 'package:design_system/design_system.dart';
import 'package:epikodi_client/epikodi_client.dart' show ApiException;
import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme.dart';
import '../../widgets/buttons.dart';
import '../playback/mini_player.dart';
import '../playback/playback_controller.dart';
import 'library_api.dart';
import 'media_thumb.dart';
import 'media_tile.dart';

/// Lance une action de lecture ou de file, puis dit ce qui s'est passé
/// (« Lecture lancée sur la TV », ou le refus du cœur : contrôle parental,
/// fichier disparu…). Un nouvel état du lecteur est donné tout de suite au
/// mini-lecteur.
Future<void> runPlayAction(
  BuildContext context,
  Future<Map<String, dynamic>> Function() action, {
  required String done,
  Future<void> Function()? then,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final playback = PlaybackScope.read(context);
  final l10n = AppLocalizations.of(context)!;
  String text;
  try {
    final res = await action();
    if (res.containsKey('status')) playback.apply(res);
    await then?.call();
    text = done;
  } on ApiException catch (e) {
    text = e.code == 'nothing_to_play' ? l10n.nothingToPlay : e.message;
  }
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// Page d'un média sur le téléphone : affiche, infos, résumé, façons de le
/// lire, puis son contenu (saisons et épisodes d'une série, albums et
/// morceaux d'un artiste, morceaux d'un album…).
///
/// La parcourir ne change rien sur la TV : seuls les boutons de lecture et
/// de file agissent sur elle.
class MediaPage extends StatefulWidget {
  const MediaPage({super.key, required this.item});

  /// Ce que la liste connaît déjà : affiché tout de suite.
  final Media item;

  @override
  State<MediaPage> createState() => _MediaPageState();
}

class _MediaPageState extends State<MediaPage> {
  late Media _media = widget.item;
  List<Media>? _children;
  String? _error;
  bool _started = false;

  Object? get _id => widget.item['id'];
  String? get _kind => _media['kind'] as String?;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  Future<void> _load() async {
    final api = PlaybackScope.apiOf(context);
    setState(() => _error = null);
    try {
      final detail = await api.detail(_id!);
      if (!mounted) return;
      setState(() => _media = {..._media, ...detail});
      if (isContainer(_kind)) {
        final children = await api.list(parentId: _id);
        if (mounted) setState(() => _children = children);
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  double? get _resumeAt {
    final p = _media['progress'];
    final at = p is Map ? p['resume_at_s'] : null;
    return at is num && at > 0 ? at.toDouble() : null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final api = PlaybackScope.apiOf(context);
    final title = '${_media['title'] ?? ''}';
    final overview = _media['overview'] as String?;
    final ancestors = [
      for (final a in (_media['ancestors'] as List? ?? const []).reversed)
        if (a is Map && a['title'] != null) '${a['title']}',
    ];
    final square = isSquareKind(_kind);

    return BrandBackground(
// Fond de la marque (halos bleu et violet), comme la télécommande.
        child: Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text(title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: RemoteText.title),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          key: const ValueKey('media-page'),
          padding: const EdgeInsets.only(bottom: AppSpacing.lg),
          children: [
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MediaThumb(
                    url: api.posterUrl(_media),
                    headers: api.imageHeaders,
                    kind: _kind,
                    size: square ? 130 : 110,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (ancestors.isNotEmpty)
                          Text(ancestors.join(' · '),
                              key: const ValueKey('media-ancestors'),
                              style: RemoteText.muted),
                        Text(title, style: RemoteText.headline),
                        const SizedBox(height: AppSpacing.xs),
                        Text(mediaFacts(l10n, _media), style: RemoteText.muted),
                        if (_media['age_rating'] is num)
                          Text(
                              (_media['age_rating'] as num) == 0
                                  ? l10n.allAges
                                  : l10n.ageRating(
                                      (_media['age_rating'] as num).toInt()),
                              style: RemoteText.muted),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            _PlayActions(media: _media, resumeAt: _resumeAt),
            if (overview != null && overview.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Text(overview, style: RemoteText.body),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(children: [
                  Text(_error!, style: RemoteText.muted),
                  GhostButton(
                      label: l10n.retry,
                      icon: Icons.refresh_rounded,
                      onPressed: _load),
                ]),
              ),
            if (isContainer(_kind)) ..._childSections(l10n),
          ],
        ),
      ),
    ));
  }

  /// Le contenu, rangé par type (les albums d'un artiste, puis ses morceaux
  /// seuls).
  List<Widget> _childSections(AppLocalizations l10n) {
    final children = _children;
    if (children == null) {
      return _error == null
          ? const [
              Padding(
                padding: EdgeInsets.all(AppSpacing.lg),
                child: Center(child: CircularProgressIndicator()),
              ),
            ]
          : const [];
    }
    if (children.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Text(l10n.emptyContainer, style: RemoteText.muted),
        ),
      ];
    }
    final kinds = <String>[];
    for (final c in children) {
      final k = '${c['kind']}';
      if (!kinds.contains(k)) kinds.add(k);
    }
    return [
      for (final k in kinds) ...[
        SectionTitle(_sectionTitle(l10n, k)),
        for (final c in children.where((c) => c['kind'] == k))
          MediaTile(
            item: c,
            onPlay: isContainer(k)
                ? null
                : () => runPlayAction(
                      context,
                      () => PlaybackScope.apiOf(context).play(c['id']),
                      done: l10n.playingOnTv,
                    ),
          ),
      ],
    ];
  }

  String _sectionTitle(AppLocalizations l10n, String kind) => switch (kind) {
        'season' => l10n.sectionSeasons,
        'episode' || 'podcast_episode' => l10n.sectionEpisodes,
        'album' => l10n.sectionAlbums,
        'track' => l10n.sectionTracks,
        _ => kindLabel(l10n, kind),
      };
}

/// Les façons de lire un média :
///  - film, épisode, morceau : « Reprendre à 5:12 » (ou « Lire sur la TV »),
///    « Recommencer », « Lire ensuite », « Ajouter à la file » ;
///  - série, saison, artiste, album, podcast : « Lire » (une série reprend
///    au premier épisode non vu), « Lecture aléatoire », « Lire ensuite »,
///    « Ajouter à la file ».
class _PlayActions extends StatelessWidget {
  const _PlayActions({required this.media, required this.resumeAt});

  final Media media;
  final double? resumeAt;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final api = PlaybackScope.apiOf(context);
    final id = media['id'];
    final kind = media['kind'] as String?;
    final container = isContainer(kind);
    final missing = media['status'] == 'missing';
    final resume = container || missing ? null : resumeAt;

    Future<void> play({bool resume = true}) =>
        runPlayAction(context, () => api.play(id, resume: resume),
            done: l10n.playingOnTv);

    final buttons = <Widget>[
      BrandButton(
        key: const ValueKey('action-play'),
        label: resume != null
            ? l10n.resumeAt(formatTime(resume))
            : container
                ? l10n.play
                : l10n.playOnTv,
        icon: Icons.play_arrow_rounded,
        onPressed: missing ? null : play,
      ),
      if (resume != null)
        GhostButton(
          key: const ValueKey('action-restart'),
          label: l10n.restart,
          icon: Icons.replay_rounded,
          onPressed: () => play(resume: false),
        ),
      if (container)
        GhostButton(
          key: const ValueKey('action-shuffle'),
          label: l10n.playShuffle,
          icon: Icons.shuffle_rounded,
          onPressed: missing
              ? null
              : () => runPlayAction(
                    context,
                    () => api.play(id, resume: false, shuffle: true),
                    done: l10n.playingOnTv,
                  ),
        ),
      GhostButton(
        key: const ValueKey('action-next'),
        label: l10n.playNext,
        icon: Icons.playlist_play_rounded,
        onPressed: missing
            ? null
            : () => runPlayAction(
                context, () => api.enqueue(id, QueueWhere.next),
                done: l10n.addedNext),
      ),
      GhostButton(
        key: const ValueKey('action-queue'),
        label: l10n.addToQueue,
        icon: Icons.playlist_add_rounded,
        onPressed: missing
            ? null
            : () => runPlayAction(
                context, () => api.enqueue(id, QueueWhere.end),
                done: l10n.addedToQueue),
      ),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (missing)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Row(children: [
                const Icon(Icons.warning_amber_rounded, color: AppColors.error),
                const SizedBox(width: AppSpacing.xs),
                Expanded(child: Text(l10n.fileMissing, style: RemoteText.body)),
              ]),
            ),
          for (final (i, b) in buttons.indexed) ...[
            if (i > 0) const SizedBox(height: AppSpacing.xs),
            b,
          ],
        ],
      ),
    );
  }
}
