import 'package:design_system/design_system.dart';
import 'package:epikodi_client/epikodi_client.dart' show ApiException;
import 'package:flutter/material.dart';

import '../api/api.dart';
import '../l10n/app_localizations.dart';
import '../widgets/done_flash.dart';
import '../widgets/focus_hint.dart';
import 'library_section.dart';
import 'media_card.dart';
import 'media_details.dart';
import 'play_choice.dart';
import 'media_views.dart';
import 'session_lists.dart';

/// Médias qui en contiennent d'autres : OK les ouvre en page ([MediaBrowseScreen]).
bool isContainerKind(Object? kind) => switch (kind) {
      'series' || 'season' || 'artist' || 'album' || 'podcast' => true,
      _ => false,
    };

/// Page d'un média qui en contient d'autres, plein écran :
///
/// - en haut : affiche, titre, infos, résumé, et les façons de le lire :
///   « Lecture » (une série reprend au premier épisode non vu, un album à
///   son premier morceau), « Lecture aléatoire », « Lire ensuite »,
///   « Ajouter à la file », « À regarder » et favoris ;
/// - en dessous, son contenu :
///   - série : une pastille par saison (gauche / droite), et les épisodes de
///     la saison choisie ;
///   - artiste : ses albums (OK ouvre l'album), puis ses morceaux seuls ;
///   - saison, album, podcast : les épisodes ou morceaux.
///
/// OK sur un épisode ou un morceau le lit ; la flèche droite atteint ses
/// boutons « Lire ensuite » et « Ajouter à la file ». Retour revient à la médiathèque.
/// Renvoie vrai si les favoris ou « À regarder » ont changé.
class MediaBrowseScreen extends StatefulWidget {
  const MediaBrowseScreen({
    super.key,
    required this.api,
    required this.item,
    this.guestLists,
  });

  final Api api;

  /// Ce que la liste connaît déjà : affiché tout de suite.
  final Map<String, dynamic> item;

  /// Invité : favoris et « À regarder » gardés par la TV.
  final SessionLists? guestLists;

  @override
  State<MediaBrowseScreen> createState() => _MediaBrowseScreenState();
}

class _MediaBrowseScreenState extends State<MediaBrowseScreen> with DoneFlash {
  late Map<String, dynamic> _media = {
    ...widget.item,
    if (widget.guestLists case final g?) ...{
      'in_favorites': g.contains('favorite', widget.item['id']),
      'in_watchlist': g.contains('watchlist', widget.item['id']),
    },
  };

  /// Contenu direct (saisons, albums et morceaux, épisodes…).
  late Future<List<Map<String, dynamic>>> _children =
      widget.api.fetchMedia(parentId: widget.item['id']);

  /// Série : la saison choisie et ses épisodes.
  Object? _seasonId;
  Future<List<Map<String, dynamic>>>? _episodes;

  bool _busy = false;
  bool _changed = false;
  String? _message;

  Api get _api => widget.api;
  Object get _id => widget.item['id'];

  @override
  void initState() {
    super.initState();
    _loadDetail();
  }

  Future<void> _loadDetail() async {
    try {
      final d = await _api.fetchMediaDetail(_id);
      if (!mounted) return;
      setState(() => _media = {
            ..._media,
            ...d,
            if (widget.guestLists != null) ...{
              'in_favorites': _media['in_favorites'],
              'in_watchlist': _media['in_watchlist'],
            },
          });
    } catch (_) {
      // La page garde ce que la liste connaissait.
    }
  }

  void _reloadChildren() => setState(() {
        _children = _api.fetchMedia(parentId: _id);
      });

  void _chooseSeason(Map<String, dynamic> season) {
    if (season['id'] == _seasonId) return;
    setState(() {
      _seasonId = season['id'];
      _episodes = _api.fetchMedia(parentId: season['id']);
    });
  }

  /// Lance une action sur le cœur et écrit son résultat (ou son refus :
  /// contrôle parental, fichier disparu…) sous les boutons.
  /// [flash] : bouton à cocher un instant si l'action réussit.
  Future<void> _run(Future<void> Function() action,
      {String? done, String? flash}) async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
      if (mounted) setState(() => _message = done);
      if (flash != null) flashDone(flash);
    } catch (e) {
      if (!mounted) return;
      setState(() => _message = e is ApiException
          ? (e.code == 'nothing_to_play' ? l10n.nothingToPlay : e.message)
          : l10n.playRequestError);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggle(String list, String field) async {
    final add = _media[field] != true;
    final guest = widget.guestLists;
    setState(() => _media = {..._media, field: add});
    _changed = true;
    if (guest != null) {
      guest.set(list, widget.item, add);
      return;
    }
    try {
      await _api.setInList(_id, list, add);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _media = {..._media, field: !add};
        _message = e is ApiException
            ? e.message
            : AppLocalizations.of(context)!.listUpdateError;
      });
    }
  }

  void _close() => Navigator.of(context).pop(_changed);

  /// OK sur un album ou une saison d'un artiste : sa page.
  Future<void> _open(Map<String, dynamic> item) async {
    if (isContainerKind(item['kind'])) {
      await Navigator.of(context).push(MaterialPageRoute<bool>(
        builder: (_) => MediaBrowseScreen(
            api: _api, item: item, guestLists: widget.guestLists),
      ));
    } else {
      await showMediaDetails(context,
          api: _api,
          item: item,
          guestLists: widget.guestLists,
          onPlay: (m, {required resume}) =>
              playOrAsk(context, _api, m, resume: resume));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scaler = MediaQuery.textScalerOf(context);
    final m = _media;
    final family = MediaFamily.of(m['kind']);
    final missing = m['status'] == 'missing';
    final overview = m['overview'] as String?;
    final ancestors = [
      for (final a in (m['ancestors'] as List? ?? const []).reversed)
        if (a is Map && a['title'] != null) '${a['title']}',
    ];
    final poster = posterSize(context, family) * 1.2;

    final actions = Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        // Retour à l'écran d'avant, aussi à la souris (Échap, Retour de la
        // télécommande et le bouton « précédent » de la souris marchent
        // partout).
        DetailsIconButton(
          key: const ValueKey('browse-back'),
          icon: Icons.arrow_back_rounded,
          label: l10n.back,
          selected: false,
          enabled: true,
          onTap: () => Navigator.of(context).maybePop(),
        ),
        DetailsButton(
          key: const ValueKey('browse-play'),
          icon: Icons.play_arrow_rounded,
          text: l10n.play,
          primary: true,
          autofocus: true,
          enabled: !missing && !_busy,
          onTap: () => _play(_media),
        ),
        DetailsButton(
          key: const ValueKey('browse-shuffle'),
          icon: Icons.shuffle_rounded,
          text: l10n.playShuffle,
          enabled: !missing && !_busy,
          onTap: () => _play(_media, shuffle: true),
        ),
        DetailsIconButton(
          key: const ValueKey('browse-next'),
          icon: Icons.playlist_play_rounded,
          label: l10n.playNext,
          selected: false,
          enabled: !missing && !_busy,
          onTap: () => _run(() => _api.enqueue(_id, next: true),
              done: l10n.addedNext, flash: 'next'),
          doneLabel: doneAction == 'next' ? l10n.addedNext : null,
        ),
        DetailsIconButton(
          key: const ValueKey('browse-queue'),
          icon: Icons.playlist_add_rounded,
          label: l10n.addToQueue,
          selected: false,
          enabled: !missing && !_busy,
          onTap: () => _run(() => _api.enqueue(_id),
              done: l10n.addedToQueue, flash: 'queue'),
          doneLabel: doneAction == 'queue' ? l10n.addedToQueue : null,
        ),
        DetailsIconButton(
          key: const ValueKey('browse-watchlist'),
          icon: m['in_watchlist'] == true
              ? Icons.check_rounded
              : Icons.add_rounded,
          label:
              m['in_watchlist'] == true ? l10n.inWatchlist : l10n.addWatchlist,
          selected: m['in_watchlist'] == true,
          enabled: true,
          onTap: () => _toggle('watchlist', 'in_watchlist'),
        ),
        DetailsIconButton(
          key: const ValueKey('browse-favorite'),
          icon: m['in_favorites'] == true
              ? Icons.favorite_rounded
              : Icons.favorite_border_rounded,
          label:
              m['in_favorites'] == true ? l10n.inFavorites : l10n.addFavorite,
          selected: m['in_favorites'] == true,
          selectedColor: const Color(0xFFFF5C7A),
          enabled: true,
          onTap: () => _toggle('favorite', 'in_favorites'),
        ),
      ],
    );

    final header = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MediaPoster(item: m, baseUrl: _api.baseUrl, size: poster),
        const SizedBox(width: AppSpacing.xl),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (ancestors.isNotEmpty)
                Text(ancestors.join(' · '),
                    key: const ValueKey('browse-ancestors'),
                    style: AppText.label.copyWith(color: AppColors.textMuted)),
              Text('${m['title']}',
                  style: AppText.headline,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis),
              const SizedBox(height: AppSpacing.xs),
              Row(children: [
                if (family != null) ...[
                  Icon(family.icon,
                      size: scaler.scale(26), color: AppColors.textMuted),
                  const SizedBox(width: AppSpacing.xs),
                ],
                Flexible(
                  child: Text(
                    [
                      kindName(l10n, m['kind']),
                      if (m['year'] != null) '${m['year']}',
                      if (missing) l10n.unavailable,
                    ].join(' · '),
                    style: AppText.label,
                  ),
                ),
              ]),
              if (overview != null && overview.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(overview,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.label.copyWith(height: 1.4)),
              ],
              const SizedBox(height: AppSpacing.md),
              actions,
              if (_message != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(_message!,
                    key: const ValueKey('browse-message'),
                    style: AppText.label.copyWith(color: AppColors.textMuted)),
              ],
            ],
          ),
        ),
      ],
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        body: BrandBackground(
          child: TvSafeArea(
            child: SingleChildScrollView(
              key: const ValueKey('media-browse'),
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  header,
                  const SizedBox(height: AppSpacing.lg),
                  FutureBuilder<List<Map<String, dynamic>>>(
                    future: _children,
                    builder: (context, snap) => _content(l10n, snap),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(
      AppLocalizations l10n, AsyncSnapshot<List<Map<String, dynamic>>> snap) {
    if (snap.connectionState != ConnectionState.done) {
      return const Center(child: CircularProgressIndicator());
    }
    if (snap.hasError) {
      final e = snap.error;
      return LibraryMessage(
        worried: true,
        text: e is ApiException ? e.message : l10n.libraryLoadError,
        actionText: l10n.retry,
        onAction: _reloadChildren,
      );
    }
    final children = snap.data ?? const [];
    if (children.isEmpty) {
      return Text(l10n.emptyContainer, style: AppText.title);
    }
    final seasons = [
      for (final c in children)
        if (c['kind'] == 'season') c,
    ];
    if (seasons.isNotEmpty) {
      if (_seasonId == null) {
        // Première saison choisie d'office (sans setState : on construit).
        _seasonId = seasons.first['id'];
        _episodes = _api.fetchMedia(parentId: _seasonId);
      }
      return _seasonsView(l10n, seasons);
    }
    final containers = [
      for (final c in children)
        if (isContainerKind(c['kind'])) c,
    ];
    final leaves = [
      for (final c in children)
        if (!isContainerKind(c['kind'])) c,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (containers.isNotEmpty) ...[
          _SectionTitle(_plural(l10n, containers.first['kind'])),
          MediaGrid(
            items: containers,
            baseUrl: _api.baseUrl,
            scrollable: false,
            onOpen: _open,
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        if (leaves.isNotEmpty) ...[
          _SectionTitle(_plural(l10n, leaves.first['kind']),
              detail: _totalDuration(l10n, leaves)),
          _LeafList(items: leaves, onPlay: _playLeaf, onQueue: _queueLeaf),
        ],
      ],
    );
  }

  Widget _seasonsView(
      AppLocalizations l10n, List<Map<String, dynamic>> seasons) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(l10n.sectionSeasons),
        // Une pastille par saison : le focus suffit à la choisir.
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final s in seasons)
              _SeasonPill(
                key: ValueKey('season-${s['id']}'),
                label: _seasonLabel(l10n, s),
                selected: s['id'] == _seasonId,
                onSelect: () => _chooseSeason(s),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        FutureBuilder<List<Map<String, dynamic>>>(
          key: ValueKey('episodes-$_seasonId'),
          future: _episodes,
          builder: (context, snap) {
            final loading = snap.connectionState != ConnectionState.done;
            final eps = loading
                ? const <Map<String, dynamic>>[]
                : snap.data ?? const <Map<String, dynamic>>[];
            final title = _SectionTitle(l10n.sectionEpisodes,
                detail: _totalDuration(l10n, eps));
            Widget below(Widget content) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [title, content]);
            if (loading) {
              return below(const Padding(
                padding: EdgeInsets.all(AppSpacing.md),
                child: CircularProgressIndicator(),
              ));
            }
            if (snap.hasError || eps.isEmpty) {
              return below(Text(
                  snap.hasError ? l10n.libraryLoadError : l10n.emptyContainer,
                  style: AppText.label));
            }
            return below(
                _LeafList(items: eps, onPlay: _playLeaf, onQueue: _queueLeaf));
          },
        ),
      ],
    );
  }

  /// « 45:12 au total » : durée de l'album, de la saison… Rien si une durée
  /// manque (le total serait faux).
  String? _totalDuration(
      AppLocalizations l10n, List<Map<String, dynamic>> items) {
    var total = 0;
    for (final item in items) {
      final d = item['duration_s'];
      if (d is! num || d <= 0) return null;
      total += d.toInt();
    }
    if (total == 0) return null;
    return l10n
        .totalDuration(formatDuration(l10n, total, kind: items.first['kind']));
  }

  String _seasonLabel(AppLocalizations l10n, Map<String, dynamic> s) {
    final n = s['sort_number'];
    return n is num && n == 0
        ? l10n.specials
        : n is num
            ? l10n.seasonNumber(n.toInt())
            : '${s['title']}';
  }

  /// Un morceau de cette page appartient à son album : le lancer vide la file.
  void _playLeaf(Map<String, dynamic> item) => _play({
        ...item,
        'ancestors': [_media],
      });

  Future<void> _play(Map<String, dynamic> media, {bool shuffle = false}) async {
    final l10n = AppLocalizations.of(context)!;
    PlayChoice? done;
    await _run(() async =>
        done = await playOrAsk(context, _api, media, shuffle: shuffle));
    if (mounted && done != null) {
      setState(() => _message = done!.message(l10n));
    }
  }

  /// Ajoute une ligne à la file, [next] juste après le média en cours. Vrai
  /// si c'est fait : son bouton le montre.
  /// Un refus passe en popup : le message de la page est tout en haut, hors
  /// de vue quand la liste a défilé.
  Future<bool> _queueLeaf(Map<String, dynamic> item,
      {required bool next}) async {
    try {
      await _api.enqueue(item['id'], next: next);
      return true;
    } catch (e) {
      if (!mounted) return false;
      showErrorToast(
          context,
          e is ApiException
              ? e.message
              : AppLocalizations.of(context)!.queueUpdateError,
          scale: tvToastScale);
      return false;
    }
  }

  String _plural(AppLocalizations l10n, Object? kind) => switch (kind) {
        'season' => l10n.sectionSeasons,
        'album' => l10n.sectionAlbums,
        'track' => l10n.sectionTracks,
        _ => l10n.sectionEpisodes,
      };
}

/// « Film », « Série », « Album »…
String kindName(AppLocalizations l10n, Object? kind) => switch (kind) {
      'movie' => l10n.kindMovie,
      'series' => l10n.kindSeries,
      'season' => l10n.kindSeason,
      'episode' => l10n.kindEpisode,
      'artist' => l10n.kindArtist,
      'album' => l10n.kindAlbum,
      'track' => l10n.kindTrack,
      'podcast' => l10n.kindPodcast,
      'podcast_episode' => l10n.kindEpisode,
      _ => '',
    };

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {this.detail});

  final String text;

  /// À la suite du titre, en discret (durée totale).
  final String? detail;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Flexible(
              child: Semantics(
                  header: true, child: Text(text, style: AppText.title)),
            ),
            if (detail != null) ...[
              const SizedBox(width: AppSpacing.md),
              Text(detail!,
                  key: const ValueKey('section-total'),
                  style: AppText.label.copyWith(color: AppColors.textMuted)),
            ],
          ],
        ),
      );
}

/// Pastille d'une saison. Le focus la choisit (les épisodes suivent) ; la
/// saison choisie est cochée, pas seulement colorée.
class _SeasonPill extends StatelessWidget {
  const _SeasonPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelect,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scaler = MediaQuery.textScalerOf(context);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (f) {
        if (f) onSelect();
      },
      child: FocusableCard(
        borderRadius: 999,
        onTap: onSelect,
        semanticLabel: selected ? l10n.seasonSelected(label) : label,
        child: Container(
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md, vertical: AppSpacing.xs),
          decoration: BoxDecoration(
            color: selected ? AppColors.primary : AppColors.surfaceHigh,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (selected) ...[
              Icon(Icons.check_rounded,
                  size: scaler.scale(24), color: AppColors.onPrimary),
              const SizedBox(width: AppSpacing.xs),
            ],
            Text(label,
                style: AppText.label.copyWith(
                    fontWeight: FontWeight.w700,
                    color: selected ? AppColors.onPrimary : AppColors.text)),
          ]),
        ),
      ),
    );
  }
}

/// Épisodes ou morceaux, une ligne chacun : OK lit, flèche droite puis OK
/// l'ajoute à la file. Tout est construit d'un coup : les flèches trouvent
/// toujours la ligne suivante.
///
/// Pas de FocusTraversalGroup par ligne : chaque groupe retient ses propres
/// déplacements, et un demi-tour « reviendrait » d'abord sur la ligne où l'on
/// est déjà (il fallait appuyer deux fois).
class _LeafList extends StatelessWidget {
  const _LeafList({
    required this.items,
    required this.onPlay,
    required this.onQueue,
  });

  final List<Map<String, dynamic>> items;
  final void Function(Map<String, dynamic>) onPlay;
  final Future<bool> Function(Map<String, dynamic>, {required bool next})
      onQueue;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final item in items)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: Row(children: [
              Expanded(
                child: _LeafRow(
                  item: item,
                  onPlay: () => onPlay(item),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              _QueueButton(
                item: item,
                next: true,
                onQueue: () => onQueue(item, next: true),
              ),
              const SizedBox(width: AppSpacing.xs),
              _QueueButton(
                item: item,
                next: false,
                onQueue: () => onQueue(item, next: false),
              ),
            ]),
          ),
      ],
    );
  }
}

/// « Lire ensuite » ([next]) ou « Ajouter à la file » d'une ligne. Une fois
/// fait : une coche saute à la place de l'icône et la bulle le dit.
class _QueueButton extends StatefulWidget {
  const _QueueButton(
      {required this.item, required this.next, required this.onQueue});

  final bool next;

  final Map<String, dynamic> item;
  final Future<bool> Function() onQueue;

  @override
  State<_QueueButton> createState() => _QueueButtonState();
}

class _QueueButtonState extends State<_QueueButton> with DoneFlash {
  bool _busy = false;

  Future<void> _add() async {
    if (_busy) return;
    _busy = true;
    final ok = await widget.onQueue();
    _busy = false;
    if (ok) flashDone(true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final item = widget.item;
    final missing = item['status'] == 'missing';
    final done = doneAction != null;
    final title = '${item['title']}';
    final (id, icon, label, doneLabel, semantics) = widget.next
        ? (
            'next',
            Icons.playlist_play_rounded,
            l10n.playNext,
            l10n.addedNext,
            l10n.playTitleNext(title)
          )
        : (
            'queue',
            Icons.playlist_add_rounded,
            l10n.addToQueue,
            l10n.addedToQueue,
            l10n.addTitleToQueue(title)
          );
    return Opacity(
      opacity: missing ? 0.4 : 1,
      child: FocusHint(
        label: done ? doneLabel : label,
        child: FocusableCard(
          key: ValueKey('$id-${item['id']}'),
          borderRadius: 999,
          onTap: missing ? null : _add,
          semanticLabel: done ? doneLabel : semantics,
          padding: const EdgeInsets.all(AppSpacing.xs),
          child: DoneIcon(icon,
              done: done,
              size: MediaQuery.textScalerOf(context).scale(36),
              color: AppColors.text),
        ),
      ),
    );
  }
}

class _LeafRow extends StatelessWidget {
  const _LeafRow({required this.item, required this.onPlay});

  final Map<String, dynamic> item;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scaler = MediaQuery.textScalerOf(context);
    final title = '${item['title']}';
    final n = item['sort_number'];
    final missing = item['status'] == 'missing';
    final number = n is num
        ? (item['kind'] == 'track'
            ? l10n.trackNumber(n.toInt())
            : l10n.episodeNumber(n.toInt()))
        : null;
    final d = item['duration_s'];
    final facts = [
      if (number != null) number,
      if (d is num && d > 0)
        formatDuration(l10n, d.toInt(), kind: item['kind']),
      if (missing) l10n.unavailable,
    ].join(' · ');
    // Ligne pleine largeur : pas de zoom au focus (6 % de 1700 px la ferait
    // déborder à gauche et sur le bouton « Ajouter à la file ») ; le contour
    // blanc suffit à montrer le focus. FocusableCard ne zoome pas quand les
    // animations sont coupées.
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: true),
      child: Opacity(
        opacity: missing ? 0.5 : 1,
        child: FocusableCard(
          key: ValueKey('leaf-${item['id']}'),
          onTap: missing ? null : onPlay,
          semanticLabel: [l10n.playTitle(title), facts]
              .where((s) => s.isNotEmpty)
              .join(', '),
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md, vertical: AppSpacing.sm),
          child: Row(children: [
            Icon(missing ? Icons.block_rounded : Icons.play_arrow_rounded,
                size: scaler.scale(32), color: AppColors.textMuted),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(facts,
                style: AppText.label.copyWith(color: AppColors.textMuted)),
          ]),
        ),
      ),
    );
  }
}
