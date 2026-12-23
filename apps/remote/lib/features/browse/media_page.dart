import 'dart:ui' show ImageFilter;

import 'package:design_system/design_system.dart';
import 'package:epikodi_client/epikodi_client.dart' show ApiException;
import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme.dart';
import '../../widgets/buttons.dart';
import '../playback/mini_player.dart';
import '../playback/playback_controller.dart';
import 'extra_panel.dart';
import 'library_api.dart';
import 'media_card.dart';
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

/// Réponse à « des éléments attendent dans la file ».
enum _PlayChoice { now, next, last }

/// « Lire » [id] : si des éléments ajoutés exprès (« Lire ensuite »,
/// « Ajouter à la file ») attendent, on demande d'abord : lire maintenant en
/// vidant la file, lire ensuite, ajouter à la fin, ou annuler. Sinon on lit.
/// [keepShuffle] : garde le mode aléatoire en cours (morceaux).
Future<void> playOrAsk(BuildContext context, Object id,
    {bool resume = true,
    bool shuffle = false,
    bool keepShuffle = false}) async {
  final l10n = AppLocalizations.of(context)!;
  final api = PlaybackScope.apiOf(context);
  var waiting = 0;
  try {
    final q = await api.queue();
    final items = q['items'] as List? ?? const [];
    final at =
        items.indexWhere((i) => i is Map && i['id'] == q['current_item_id']);
    // La suite d'un album ou d'une saison, entrée toute seule, ne compte
    // pas : le cœur la remplace.
    waiting =
        items.skip(at + 1).where((i) => i is Map && i['manual'] == true).length;
  } on ApiException {
    waiting = 0; // file illisible : on lit comme avant
  }
  if (!context.mounted) return;
  if (waiting <= 0) {
    return runPlayAction(
        context,
        () =>
            api.play(id, resume: resume, shuffle: keepShuffle ? null : shuffle),
        done: l10n.playingOnTv);
  }
  final choice = await showModalBottomSheet<_PlayChoice>(
    context: context,
    // Hauteur du contenu (le défaut, 9/16 de l'écran, est trop court).
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
          child: Column(
            key: const ValueKey('play-choice'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.playChoiceTitle, style: RemoteText.title),
              const SizedBox(height: 4),
              Text(l10n.playChoiceBody(waiting), style: RemoteText.muted),
              const SizedBox(height: AppSpacing.md),
              BrandButton(
                key: const ValueKey('play-choice-now'),
                label: l10n.playChoiceNow,
                icon: Icons.play_arrow_rounded,
                onPressed: () => Navigator.of(sheet).pop(_PlayChoice.now),
              ),
              const SizedBox(height: AppSpacing.xs),
              for (final (key, where, icon, label) in [
                (
                  'play-choice-next',
                  _PlayChoice.next,
                  Icons.playlist_play_rounded,
                  l10n.playChoiceNext
                ),
                (
                  'play-choice-last',
                  _PlayChoice.last,
                  Icons.playlist_add_rounded,
                  l10n.playChoiceLast
                ),
              ])
                ListTile(
                  key: ValueKey(key),
                  leading: Icon(icon, color: AppColors.primary),
                  title: Text(label, style: RemoteText.body),
                  onTap: () => Navigator.of(sheet).pop(where),
                ),
              TextButton(
                key: const ValueKey('play-choice-cancel'),
                onPressed: () => Navigator.of(sheet).pop(),
                child: Text(l10n.playChoiceCancel),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  if (!context.mounted || choice == null) return; // Annuler
  return switch (choice) {
    _PlayChoice.now => runPlayAction(
        context,
        () => api.play(id,
            resume: resume,
            shuffle: keepShuffle ? null : shuffle,
            replaceQueue: true),
        done: l10n.playingOnTv),
    _PlayChoice.next => runPlayAction(
        context, () => api.enqueue(id, QueueWhere.next),
        done: l10n.addedNext),
    _PlayChoice.last => runPlayAction(
        context, () => api.enqueue(id, QueueWhere.end),
        done: l10n.addedToQueue),
  };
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

  /// Ce qu'ajoutent les extensions `metadata` (OMDb…).
  List<Map<String, dynamic>> _extra = const [];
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
      // Sans attendre : notes et résumé des extensions arrivent après.
      api.extra(_id!).then((extra) {
        if (mounted) {
          setState(() {
            _extra = extra.where(extraHasContent).toList();
          });
        }
      });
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
    // Pas de résumé à nous : celui d'une extension (OMDb…), s'il y en a un.
    final own = _media['overview'] as String?;
    final overview = own?.isNotEmpty == true
        ? own
        : _extra
            .map((e) => e['overview'])
            .whereType<String>()
            .where((o) => o.trim().isNotEmpty)
            .firstOrNull;
    final ancestors = [
      for (final a in (_media['ancestors'] as List? ?? const []).reversed)
        if (a is Map && a['title'] != null) '${a['title']}',
    ];
    final square = isSquareKind(_kind);
    final url = api.posterUrl(_media);
    final age = _media['age_rating'];

    return Scaffold(
      backgroundColor: AppColors.background,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        // Pas de titre : il est écrit en grand sous l'affiche.
        leading: const _HeroBack(),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          key: const ValueKey('media-page'),
          padding: const EdgeInsets.only(bottom: AppSpacing.lg),
          children: [
            // En-tête : l'affiche floutée en fond, fondue dans le thème,
            // l'affiche nette par-dessus et le titre.
            Stack(
              children: [
                Positioned.fill(
                  child: ExcludeSemantics(
                    child: url == null
                        ? DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  AppColors.primary.withValues(alpha: 0.45),
                                  AppColors.accent.withValues(alpha: 0.25),
                                ],
                              ),
                            ),
                          )
                        : ImageFiltered(
                            imageFilter:
                                ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                            child: Image.network(url,
                                headers: api.imageHeaders,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    const SizedBox.shrink()),
                          ),
                  ),
                ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          AppColors.background.withValues(alpha: 0.35),
                          AppColors.background.withValues(alpha: 0.75),
                          AppColors.background,
                        ],
                        stops: const [0, 0.6, 1],
                      ),
                    ),
                  ),
                ),
                SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(AppSpacing.md,
                        kToolbarHeight, AppSpacing.md, AppSpacing.md),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        SizedBox(
                          width: square ? 140 : 120,
                          height: square ? 140 : 180,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(AppRadius.md),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.5),
                                  blurRadius: 18,
                                  offset: const Offset(0, 8),
                                ),
                              ],
                            ),
                            child: PosterArt(item: _media, iconSize: 48),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (ancestors.isNotEmpty)
                                Text(ancestors.join(' · '),
                                    key: const ValueKey('media-ancestors'),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: RemoteText.muted.copyWith(
                                        color: AppColors.primary,
                                        fontWeight: FontWeight.w700)),
                              Text(title,
                                  maxLines: 4,
                                  overflow: TextOverflow.ellipsis,
                                  style: RemoteText.headline),
                              const SizedBox(height: AppSpacing.xs),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  _FactChip(mediaFacts(l10n, _media)),
                                  if (age is num)
                                    _FactChip(
                                        age == 0
                                            ? l10n.allAges
                                            : l10n.ageRating(age.toInt()),
                                        outlined: true),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            _PlayActions(media: _media, resumeAt: _resumeAt),
            if (overview != null && overview.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md, AppSpacing.md, AppSpacing.md, 0),
                child: Text(overview,
                    key: const ValueKey('media-overview'),
                    style: RemoteText.body.copyWith(
                        color: AppColors.text.withValues(alpha: 0.9))),
              ),
            for (final e in _extra)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md, AppSpacing.md, AppSpacing.md, 0),
                child: ExtraPanel(extra: e),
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
    );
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
      for (final k in kinds)
        if (isPosterKind(k))
          // Saisons, albums : en affiches qui glissent.
          MediaRow(
            title: _sectionTitle(l10n, k),
            items: children.where((c) => c['kind'] == k).toList(),
          )
        else ...[
          SectionTitle(_sectionTitle(l10n, k)),
          for (final c in children.where((c) => c['kind'] == k))
            MediaTile(
              item: c,
              onPlay: isContainer(k)
                  ? null
                  : () => playOrAsk(context, c['id'] as Object,
                      keepShuffle: k == 'track'),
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
        playOrAsk(context, id, resume: resume, keepShuffle: kind == 'track');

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
        _RoundAction(
          key: const ValueKey('action-restart'),
          label: l10n.restart,
          icon: Icons.replay_rounded,
          onPressed: () => play(resume: false),
        ),
      if (container)
        _RoundAction(
          key: const ValueKey('action-shuffle'),
          label: l10n.playShuffle,
          icon: Icons.shuffle_rounded,
          onPressed: missing
              ? null
              : () => playOrAsk(context, id, resume: false, shuffle: true),
        ),
      _RoundAction(
        key: const ValueKey('action-next'),
        label: l10n.playNext,
        icon: Icons.playlist_play_rounded,
        onPressed: missing
            ? null
            : () => runPlayAction(
                context, () => api.enqueue(id, QueueWhere.next),
                done: l10n.addedNext),
      ),
      _RoundAction(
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
                Icon(Icons.warning_amber_rounded, color: AppColors.error),
                const SizedBox(width: AppSpacing.xs),
                Expanded(child: Text(l10n.fileMissing, style: RemoteText.body)),
              ]),
            ),
          buttons.first,
          const SizedBox(height: AppSpacing.sm),
          // Les autres actions, en ronds sur une ligne.
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final b in buttons.skip(1)) Expanded(child: b),
            ],
          ),
        ],
      ),
    );
  }
}

/// Action secondaire : un rond aux couleurs du thème et son nom dessous.
class _RoundAction extends StatelessWidget {
  const _RoundAction({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: Opacity(
        opacity: enabled ? 1 : 0.4,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
            child: Column(
              children: [
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.surface,
                    border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.6),
                        width: 1.5),
                  ),
                  child: Icon(icon, color: AppColors.primary, size: 26),
                ),
                const SizedBox(height: 6),
                Text(label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: RemoteText.muted.copyWith(
                        fontSize: 12 * AppText.typography.scale,
                        height: 1.2,
                        color: AppColors.text)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Info courte en pastille sous le titre (« Film · 2010 », « 12+ »).
class _FactChip extends StatelessWidget {
  const _FactChip(this.text, {this.outlined = false});

  final String text;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: outlined ? null : AppColors.surfaceHigh.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: outlined ? Border.all(color: AppColors.textMuted) : null,
      ),
      child: Text(text,
          style: RemoteText.muted.copyWith(
              fontSize: 13 * AppText.typography.scale,
              color: AppColors.text,
              fontWeight: FontWeight.w600)),
    );
  }
}

/// Retour lisible sur l'affiche floutée : flèche dans un rond sombre.
class _HeroBack extends StatelessWidget {
  const _HeroBack();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(6),
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.background.withValues(alpha: 0.55),
          ),
          child: const BackButton(),
        ),
      );
}
