import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:epikodi_client/epikodi_client.dart' show ApiException;
import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme.dart';
import '../../widgets/buttons.dart';
import '../playback/playback_controller.dart';
import 'library_api.dart';
import 'media_card.dart';
import 'media_page.dart' show playOrAsk;
import 'media_tile.dart';
import 'online_view.dart';

/// Catégories de la médiathèque, dans l'ordre des onglets.
enum LibraryTab {
  home,
  movies,
  series,
  music,
  podcasts,

  /// Sources en ligne des extensions (Internet Archive…).
  online,
  favorites,
  watchlist;

  /// Paramètre `kind` du niveau du haut. La musique : les artistes, et les
  /// albums et morceaux seuls qui n'en ont pas.
  String? get kinds => switch (this) {
        home => null,
        movies => 'movie',
        series => 'series',
        music => 'artist,album,track',
        podcasts => 'podcast',
        online || favorites || watchlist => null,
      };

  /// Liste du profil (`list`), pour Favoris et Ma liste.
  String? get userList => switch (this) {
        favorites => 'favorites',
        watchlist => 'watchlist',
        _ => null,
      };

  /// Plusieurs types mêlés : une section par type.
  bool get grouped => this == music || userList != null;

  String label(AppLocalizations l10n) => switch (this) {
        home => l10n.tabHome,
        movies => l10n.tabMovies,
        series => l10n.tabSeries,
        music => l10n.tabMusic,
        podcasts => l10n.tabPodcasts,
        online => l10n.tabOnline,
        favorites => l10n.tabFavorites,
        watchlist => l10n.tabWatchlist,
      };
}

/// Médiathèque du téléphone : recherche, puis Accueil (reprendre, derniers
/// ajouts), Films, Séries, Musique, Podcasts. Toucher un média ouvre sa
/// page ici, sans rien changer sur la TV.
///
/// Le cœur filtre selon le profil actif : sans profil choisi sur la TV, on
/// invite à en choisir un.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.hasProfile});

  final bool hasProfile;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final _search = TextEditingController();

  /// Focus de la recherche : jamais rendu au retour d'une page (la
  /// recherche ne prend le focus que quand on la touche).
  final _searchFocus = FocusNode(canRequestFocus: false);
  Timer? _debounce;
  String _query = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _searchFocus.dispose();
    _search.dispose();
    super.dispose();
  }

  void _onSearch(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _query = text.trim());
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (!widget.hasProfile) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Text(l10n.libraryNeedsProfile,
                key: const ValueKey('library-needs-profile'),
                textAlign: TextAlign.center,
                style: RemoteText.title),
          ),
        ),
      );
    }
    return DefaultTabController(
      length: LibraryTab.values.length,
      child: BrandBackground(
// Fond de la marque (halos bleu et violet), comme la télécommande.
          child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          toolbarHeight: 72,
          title: TextField(
            key: const ValueKey('library-search'),
            controller: _search,
            focusNode: _searchFocus,
            // Le toucher (et lui seul) donne le focus au champ.
            onTap: () {
              _searchFocus.canRequestFocus = true;
              _searchFocus.requestFocus();
            },
            onTapOutside: (_) {},
            textInputAction: TextInputAction.search,
            onChanged: _onSearch,
            onSubmitted: (t) {
              // Recherche validée : le clavier se ferme, les résultats
              // répondent tout de suite au doigt.
              KeyboardShield.release(_searchFocus);
              setState(() => _query = t.trim());
            },
            style: RemoteText.body,
            decoration: InputDecoration(
              filled: true,
              fillColor: AppColors.surface,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              // Champ sobre : fin contour, rien qui brille.
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.lg),
                borderSide: BorderSide(color: AppColors.surfaceHigh),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.lg),
                borderSide: BorderSide(color: AppColors.surfaceHigh),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.lg),
                borderSide: BorderSide(color: AppColors.primary, width: 2),
              ),
              hintText: l10n.searchHint,
              hintStyle: RemoteText.muted,
              labelText: l10n.searchLabel,
              floatingLabelBehavior: FloatingLabelBehavior.never,
              prefixIcon: Icon(Icons.search_rounded, color: AppColors.primary),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: l10n.searchClear,
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        _search.clear();
                        setState(() => _query = '');
                      },
                    ),
            ),
          ),
          bottom: _query.isNotEmpty
              ? null
              : _KeyboardShieldBar(
                  focus: _searchFocus, child: const _CategoryBar()),
        ),
        body: KeyboardShield(
          focus: _searchFocus,
          child: _query.isNotEmpty
              ? MediaListView(
                  key: ValueKey('search-$_query'),
                  load: (api) => api.list(query: _query, limit: 100),
                  emptyText: l10n.noResults,
                  grouped: true,
                )
              : TabBarView(
                  children: [
                    for (final t in LibraryTab.values)
                      t == LibraryTab.home
                          ? const _HomeView()
                          : t == LibraryTab.online
                              ? const OnlineView()
                              : t == LibraryTab.music
                                  ? const _MusicView()
                                  : MediaListView(
                                      // Musique : le niveau du haut seulement
                                      // (artistes, albums et morceaux sans artiste),
                                      // le reste s'ouvre en page, comme sur la TV.
                                      load: (api) => api.list(
                                          kind: t.kinds,
                                          topLevel: t == LibraryTab.music,
                                          userList: t.userList),
                                      emptyText: l10n.emptyCategory,
                                      grouped: t.grouped,
                                    ),
                  ],
                ),
        ),
      )),
    );
  }
}

/// Clavier ouvert (ou recherche active) : un appui ailleurs ferme juste le
/// clavier, sans toucher ce qui est dessous (pas de page ouverte, pas de
/// lecture lancée par erreur). Le champ ne reprend pas le focus ensuite,
/// même au retour d'une page.
class KeyboardShield extends StatelessWidget {
  const KeyboardShield({super.key, required this.focus, required this.child});

  final FocusNode focus;
  final Widget child;

  static void release(FocusNode focus) {
    focus.unfocus();
    focus.canRequestFocus = false;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: focus,
        builder: (context, child) => Stack(children: [
          child!,
          if (focus.hasFocus)
            Positioned.fill(
              child: GestureDetector(
                key: const ValueKey('keyboard-shield'),
                behavior: HitTestBehavior.opaque,
                onTapDown: (_) => release(focus),
                onVerticalDragStart: (_) => release(focus),
                onHorizontalDragStart: (_) => release(focus),
              ),
            ),
        ]),
        child: child,
      );
}

/// [KeyboardShield] pour la barre des catégories (sous l'AppBar).
class _KeyboardShieldBar extends StatelessWidget
    implements PreferredSizeWidget {
  const _KeyboardShieldBar({required this.focus, required this.child});

  final FocusNode focus;
  final _CategoryBar child;

  @override
  Size get preferredSize => child.preferredSize;

  @override
  Widget build(BuildContext context) =>
      KeyboardShield(focus: focus, child: child);
}

/// Catégories en pastilles aux couleurs du thème : celle choisie est
/// remplie du dégradé du thème, les autres posées sur la surface. Suit le
/// DefaultTabController (la TabBarView glisse avec).
class _CategoryBar extends StatelessWidget implements PreferredSizeWidget {
  const _CategoryBar();

  @override
  Size get preferredSize => const Size.fromHeight(52);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final controller = DefaultTabController.of(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : AppDurations.fast;
    return SizedBox(
      height: preferredSize.height,
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) => ListView.separated(
          key: const ValueKey('library-categories'),
          scrollDirection: Axis.horizontal,
          padding:
              const EdgeInsets.fromLTRB(AppSpacing.md, 6, AppSpacing.md, 10),
          itemCount: LibraryTab.values.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (context, i) {
            final t = LibraryTab.values[i];
            final selected = controller.index == i;
            return Semantics(
              button: true,
              selected: selected,
              child: Material(
                key: ValueKey('tab-${t.name}'),
                color: Colors.transparent,
                shape: const StadiumBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => controller.animateTo(i),
                  child: AnimatedContainer(
                    duration: duration,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      // Toujours un dégradé (uni pour les autres) : un
                      // dégradé et une couleur ne s'animent pas l'un vers
                      // l'autre (erreur pendant le changement d'onglet).
                      gradient: selected
                          ? AppBrand.gradient
                          : LinearGradient(colors: [
                              AppColors.surface.withValues(alpha: 0.8),
                              AppColors.surface.withValues(alpha: 0.8),
                            ]),
                      shape: StadiumBorder(
                        side: BorderSide(
                            color: selected
                                ? Colors.transparent
                                : AppColors.surfaceHigh),
                      ),
                    ),
                    child: Text(
                      t.label(l10n),
                      style: TextStyle(
                        fontFamily: AppText.fontFamily,
                        fontSize: 14,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected ? AppColors.onPrimary : AppColors.text,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Façon de ranger l'onglet Musique.
enum MusicView {
  /// Artistes (puis leurs albums), et albums et morceaux sans artiste.
  artists,

  /// Tous les albums, de A à Z : un appui et on est dans l'album.
  albums,

  /// Tous les morceaux, de A à Z.
  tracks;

  String label(AppLocalizations l10n) => switch (this) {
        artists => l10n.sectionArtists,
        albums => l10n.sectionAlbums,
        tracks => l10n.sectionTracks,
      };
}

/// Dernier rangement choisi pour la musique (retenu tant que l'app tourne).
MusicView lastMusicView = MusicView.artists;

/// Onglet Musique : choix du rangement (Artistes, Albums, Morceaux), puis
/// la liste. Le choix est retenu tant que l'app tourne.
class _MusicView extends StatefulWidget {
  const _MusicView();

  @override
  State<_MusicView> createState() => _MusicViewState();
}

class _MusicViewState extends State<_MusicView> {
  MusicView _view = lastMusicView;

  void _choose(MusicView v) {
    lastMusicView = v;
    setState(() => _view = v);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
          child: Wrap(
            spacing: 8,
            children: [
              for (final v in MusicView.values)
                _SortChip(
                  key: ValueKey('music-view-${v.name}'),
                  label: v.label(l10n),
                  selected: v == _view,
                  onTap: () => _choose(v),
                ),
            ],
          ),
        ),
        Expanded(
          child: MediaListView(
            key: ValueKey('music-${_view.name}'),
            load: (api) => switch (_view) {
              // Le niveau du haut seulement : le reste s'ouvre en page.
              MusicView.artists =>
                api.list(kind: LibraryTab.music.kinds, topLevel: true),
              MusicView.albums => api.list(kind: 'album', sort: 'title'),
              MusicView.tracks => api.list(kind: 'track', sort: 'title'),
            },
            emptyText: l10n.emptyCategory,
            grouped: _view == MusicView.artists,
          ),
        ),
      ],
    );
  }
}

/// Petite pastille de choix (rangement de la musique).
class _SortChip extends StatelessWidget {
  const _SortChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected
              ? AppColors.primary.withValues(alpha: 0.18)
              : Colors.transparent,
          shape: StadiumBorder(
              side: BorderSide(
                  color: selected ? AppColors.primary : AppColors.surfaceHigh)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              child: Text(label,
                  style: TextStyle(
                    fontFamily: AppText.fontFamily,
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? AppColors.primary : AppColors.textMuted,
                  )),
            ),
          ),
        ),
      );
}

/// Charge une liste de médias et l'affiche (chargement, erreur avec
/// « Réessayer », liste vide). [grouped] : une section par type.
class MediaListView extends StatefulWidget {
  const MediaListView({
    super.key,
    required this.load,
    required this.emptyText,
    this.grouped = false,
  });

  final Future<List<Media>> Function(LibraryApi api) load;
  final String emptyText;
  final bool grouped;

  @override
  State<MediaListView> createState() => _MediaListViewState();
}

class _MediaListViewState extends State<MediaListView> {
  Future<List<Media>>? _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??= widget.load(PlaybackScope.apiOf(context));
  }

  Future<void> _reload() async {
    final f = widget.load(PlaybackScope.apiOf(context));
    setState(() {
      _future = f;
    });
    await f.catchError((_) => <Media>[]);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return FutureBuilder<List<Media>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          final e = snap.error;
          return _Message(
            text: e is ApiException ? e.message : l10n.libraryLoadError,
            onRetry: _reload,
          );
        }
        final items = snap.data ?? const [];
        if (items.isEmpty) return _Message(text: widget.emptyText);
        final kinds = <String>[];
        for (final m in items) {
          final k = '${m['kind']}';
          if (!kinds.contains(k)) kinds.add(k);
        }
        // Une section par type (si demandé), sinon un seul bloc.
        final groups = widget.grouped && kinds.length > 1
            ? [
                for (final k in kinds)
                  (
                    title: _plural(l10n, k),
                    items: items.where((m) => m['kind'] == k).toList(),
                  ),
              ]
            : [(title: null, items: items)];
        return RefreshIndicator(
          onRefresh: _reload,
          child: LayoutBuilder(
            builder: (context, c) => CustomScrollView(
              slivers: [
                for (final g in groups) ...[
                  if (g.title != null)
                    SliverToBoxAdapter(child: SectionTitle(g.title!)),
                  ..._block(context, g.items, c.maxWidth),
                ],
                const SliverToBoxAdapter(
                    child: SizedBox(height: AppSpacing.lg)),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Affiches en grille (films, séries, albums…), lignes pour ce qui se
  /// lit d'un geste (morceaux, épisodes).
  List<Widget> _block(BuildContext context, List<Media> items, double width) {
    final posters = items.where((m) => isPosterKind(m['kind'] as String?));
    final rows = items.where((m) => !isPosterKind(m['kind'] as String?));
    return [
      if (posters.isNotEmpty) MediaGrid(items: posters.toList(), width: width),
      if (rows.isNotEmpty)
        SliverList.list(children: [
          for (final m in rows) _tile(context, m),
        ]),
    ];
  }

  Widget _tile(BuildContext context, Media m) => MediaTile(
        item: m,
        // Un morceau seul se lit d'un geste, comme dans un album.
        onPlay: m['kind'] == 'track' || m['kind'] == 'episode'
            ? () => playNow(context, m)
            : null,
      );
}

/// Lit [m] sur la TV (en demandant d'abord si des éléments attendent dans
/// la file).
Future<void> playNow(BuildContext context, Media m) =>
    playOrAsk(context, m['id'] as Object, keepShuffle: m['kind'] == 'track');

String _plural(AppLocalizations l10n, String kind) => switch (kind) {
      'movie' => l10n.tabMovies,
      'series' => l10n.tabSeries,
      'season' => l10n.sectionSeasons,
      'episode' || 'podcast_episode' => l10n.sectionEpisodes,
      'artist' => l10n.sectionArtists,
      'album' => l10n.sectionAlbums,
      'track' => l10n.sectionTracks,
      'podcast' => l10n.tabPodcasts,
      _ => kind,
    };

/// Accueil, comme sur la TV : « Reprendre » (affiches avec progression),
/// les derniers ajouts et les favoris, en rangées qui glissent.
class _HomeView extends StatefulWidget {
  const _HomeView();

  @override
  State<_HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends State<_HomeView> {
  Future<Map<String, dynamic>>? _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??= PlaybackScope.apiOf(context).home();
  }

  Future<void> _reload() async {
    final f = PlaybackScope.apiOf(context).home();
    setState(() {
      _future = f;
    });
    await f.catchError((_) => <String, dynamic>{});
  }

  static List<Media> _media(Object? list) => [
        for (final m in list as List? ?? const [])
          if (m is Map<String, dynamic>) m,
      ];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return FutureBuilder<Map<String, dynamic>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          final e = snap.error;
          return _Message(
            text: e is ApiException ? e.message : l10n.libraryLoadError,
            onRetry: _reload,
          );
        }
        final home = snap.data ?? const {};
        final resume = [
          for (final c in home['continue_watching'] as List? ?? const [])
            if (c is Map && c['media'] is Map<String, dynamic>)
              (
                media: c['media'] as Map<String, dynamic>,
                progress: _progress(c),
              ),
        ];
        final recent = _media(home['recently_added']);
        final favorites = _media(home['favorites']);
        if (resume.isEmpty && recent.isEmpty && favorites.isEmpty) {
          return _Message(text: l10n.noMediaYet);
        }
        const width = 118.0;
        return RefreshIndicator(
          onRefresh: _reload,
          child: ListView(
            padding: const EdgeInsets.only(bottom: AppSpacing.lg),
            children: [
              if (resume.isNotEmpty) ...[
                SectionTitle(l10n.homeResume),
                SizedBox(
                  height: ResumeCard.heightFor(width) + 8,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding:
                        const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                    itemCount: resume.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 12),
                    itemBuilder: (context, i) => ResumeCard(
                      item: resume[i].media,
                      progress: resume[i].progress,
                      width: width,
                    ),
                  ),
                ),
              ],
              if (recent.isNotEmpty)
                MediaRow(title: l10n.homeRecent, items: recent),
              if (favorites.isNotEmpty)
                MediaRow(title: l10n.tabFavorites, items: favorites),
            ],
          ),
        );
      },
    );
  }

  /// Avancement d'une reprise (0 à 1), si la durée est connue.
  static double? _progress(Map c) {
    final p = c['progress'];
    final m = c['media'];
    final at = p is Map ? p['position_s'] : null;
    final total = m is Map ? m['duration_s'] : null;
    if (at is! num || total is! num || total <= 0) return null;
    return at / total;
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, textAlign: TextAlign.center, style: RemoteText.title),
            if (onRetry != null) ...[
              const SizedBox(height: AppSpacing.md),
              GhostButton(
                  label: l10n.retry,
                  icon: Icons.refresh_rounded,
                  onPressed: onRetry),
            ],
          ],
        ),
      ),
    );
  }
}
