import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import '../api/api.dart';
import '../extensions/extension_widgets.dart';
import '../extensions/extensions_screen.dart';
import '../extensions/source_browser.dart';
import '../player/queue_screen.dart';
import '../player/server_player.dart';
import '../theme/theme_controller.dart';
import '../theme/theme_screen.dart';
import '../l10n/app_localizations.dart';
import '../profile/profile_screen.dart';
import '../settings/sources_screen.dart';
import '../widgets/profile_menu.dart';
import '../widgets/quit_corner_button.dart' show askToQuit;
import 'library_section.dart';
import 'home_extras.dart';
import 'library_sidebar.dart';
import 'media_browse.dart';
import 'media_details.dart';
import 'play_choice.dart';
import 'media_views.dart';
import 'session_lists.dart';
import 'search_filters.dart';
import 'search_view.dart';

/// Médiathèque, après le choix du profil.
///
/// - En haut : le logo, la barre de recherche, et à droite l'icône du
///   profil, qui ouvre un menu déroulant (« Profil », « Changer de profil »
///   ou retour à l'appairage). Le focus dans la barre de recherche affiche
///   les résultats et les filtres en dessous.
/// - À gauche : le menu (accueil, « À regarder », favoris, puis films,
///   séries, musique, podcasts), réduit aux icônes ; il se déplie quand le
///   focus y entre. OK sur une entrée l'affiche à droite.
/// - À droite : l'entrée choisie. L'accueil range les médias en rangées par
///   type ; les autres entrées sont des grilles. Favoris, « À regarder » et
///   recherche mélangent les types : chaque affiche porte l'icône du sien.
///
/// Tout passe par GET /api/media (le serveur filtre déjà selon l'âge du
/// profil). OK sur une affiche ouvre sa fiche ; « Lecture » y demande la
/// lecture au cœur (`POST /api/player/play`), qui ouvre le lecteur par-dessus
/// (voir `player/server_player.dart`) ; Retour revient sur la fiche.
/// Une série, une saison, un artiste, un album ou un podcast s'ouvre en page
/// ([MediaBrowseScreen]) : saisons et épisodes, albums et morceaux.
class LibraryScreen extends StatefulWidget {
  /// Nom de la route de la médiathèque : la touche Accueil y revient.
  static const routeName = 'library';

  const LibraryScreen({
    super.key,
    required this.api,
    required this.profile,
    required this.onChangeProfile,
    required this.onBackToPairing,
  });

  final Api api;

  /// Compte actif (réponse de POST /api/session/profile).
  final Map<String, dynamic> profile;

  /// Retour à l'écran « Qui regarde ? » (depuis le menu du profil).
  final VoidCallback onChangeProfile;

  /// Retour à l'écran d'appairage (depuis le menu du profil).
  final VoidCallback onBackToPairing;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  LibrarySection _section = LibrarySection.home;

  /// Change à chaque modification du profil : les listes se rechargent
  /// (l'âge ou la restriction ont pu changer, le serveur re-filtre).
  int _generation = 0;

  /// Change quand le lecteur se ferme : « Continuer » se met à jour, la
  /// liste affichée reste en place en attendant.
  int _played = 0;
  Listenable? _playerClosed;

  /// Accueil : médias à continuer, chargés avec les rangées.
  List<Map<String, dynamic>> _continue = const [];

  /// Le focus est dans le menu de gauche : il est déplié.
  bool _menuOpen = false;

  final _searchText = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'search-field');
  final _searchSubmit = _Pulse();

  /// Barre de recherche + bouton des filtres : le menu s'aligne dessous.
  final _searchArea = GlobalKey();
  SearchFilters _filters = SearchFilters.none;

  /// Genres proposés dans les filtres : ceux du catalogue du profil,
  /// chargés à la première ouverture du menu des filtres.
  Future<List<String>>? _genres;

  // Copie locale du profil : mise à jour après une modification.
  late Map<String, dynamic> _profile = widget.profile;

  /// Prévient les widgets de l'accueil qu'une extension a changé.
  final _widgetRefresh = _Pulse();
  StreamSubscription<Map<String, dynamic>>? _events;

  @override
  void initState() {
    super.initState();
    _searchFocus.addListener(_searchFocused);
    queueApi = widget.api;
    _loadTheme();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _events ??= PlaybackHost.eventsOf(context)?.listen(_onServerEvent);
    final closed = PlaybackHost.closedOf(context);
    if (closed == _playerClosed) return;
    _playerClosed?.removeListener(_onPlayerClosed);
    _playerClosed = closed?..addListener(_onPlayerClosed);
  }

  void _onPlayerClosed() {
    if (mounted) setState(() => _played++);
  }

  /// Accueil : tout le catalogue, et les médias à continuer (sans eux si le
  /// cœur ne répond pas).
  Future<List<Map<String, dynamic>>> _loadHome() async {
    final started = _isGuest
        ? Future.value(const <Map<String, dynamic>>[])
        : widget.api
            .fetchContinue()
            .catchError((_) => const <Map<String, dynamic>>[]);
    final items = await widget.api.fetchMedia();
    _continue = await started;
    return items;
  }

  /// Thème choisi par le profil (préférences), appliqué à chaud.
  Future<void> _loadTheme() async {
    try {
      final prefs = await widget.api.fetchPreferences();
      final id = prefs['theme'];
      if (id is String && id != appTheme.loaded) await appTheme.load(id);
    } catch (_) {
      // Préférences injoignables : le thème actuel reste.
    }
  }

  /// Événements du cœur utiles ici : notifications et widgets des
  /// extensions, préférences changées depuis la télécommande.
  void _onServerEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    final data = event['data'];
    switch (event['type']) {
      case 'notification' when data is Map<String, dynamic>:
        showExtensionNotification(context, data, onAction: (id, action) {
          widget.api
              .extensionAction(id, action)
              .then((_) => _widgetRefresh.fire(), onError: (_) {});
        });
      case 'extension.widget' || 'extension.status':
        _widgetRefresh.fire();
      case 'preferences.changed'
          when data is Map && data['profile_id'] == _profile['id']:
        _loadTheme();
    }
  }

  Future<List<String>> _loadGenres() => _genres ??= () async {
        try {
          final items = await widget.api.fetchMedia();
          final set = <String>{
            for (final m in items)
              for (final g in (m['genres'] as List? ?? const [])) '$g',
          };
          return set.toList()
            ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
        } catch (_) {
          _genres = null; // on réessaiera à la prochaine ouverture
          return const <String>[]; // pas de filtre de genre
        }
      }();

  /// Un filtre choisi affiche les résultats de la recherche.
  void _filtersChanged(SearchFilters f) {
    setState(() {
      _filters = f;
      _section = LibrarySection.search;
    });
  }

  @override
  void dispose() {
    if (identical(queueApi, widget.api)) queueApi = null;
    _events?.cancel();
    _playerClosed?.removeListener(_onPlayerClosed);
    _widgetRefresh.dispose();
    _searchFocus.dispose();
    _searchSubmit.dispose();
    _searchText.dispose();
    super.dispose();
  }

  /// Aller dans la barre de recherche affiche la recherche en dessous.
  void _searchFocused() {
    if (_searchFocus.hasFocus && _section != LibrarySection.search) {
      setState(() => _section = LibrarySection.search);
    }
  }

  void _select(LibrarySection section) {
    if (section == _section) return;
    setState(() {
      _section = section;
      _searchText.clear();
      _filters = SearchFilters.none;
    });
  }

  Future<void> _openProfile() async {
    final updated = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (_) => ProfileScreen(api: widget.api, profile: _profile),
      ),
    );
    if (updated == null || !mounted) return;
    setState(() {
      _profile = {..._profile, ...updated};
      _generation++;
    });
  }

  /// « Paramètres » : dossiers scannés par le media center. Au retour, si
  /// les dossiers ont changé, la médiathèque se recharge.
  Future<void> _openSettings() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => SourcesScreen(api: widget.api)),
    );
    if (changed == true && mounted) {
      setState(() {
        _generation++;
        _genres = null;
      });
    }
  }

  Future<void> _openTheme() => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => ThemeScreen(api: widget.api)),
      );

  /// Extensions : au retour, l'accueil recharge ses widgets et la
  /// médiathèque ses listes (une source a pu apparaître).
  Future<void> _openExtensions() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ExtensionsScreen(api: widget.api)),
    );
    if (mounted) setState(() => _generation++);
  }

  /// Gestion des extensions et sources en ligne : comptes sans restriction
  /// (le catalogue des sources n'est pas classifié).
  bool get _isAdult =>
      _profile['kind'] == 'account' && _profile['is_restricted'] != true;

  /// Invité : ses favoris et « À regarder » ne vivent que le temps de la
  /// session, dans la TV (le serveur ne les garde pas).
  bool get _isGuest => _profile['kind'] == 'guest';
  final _guestLists = SessionLists();

  /// Les réglages du media center sont réservés aux comptes non restreints.
  /// Paramètres (dossiers) : comptes sans restriction et invité (sinon,
  /// sans compte, personne ne pourrait ajouter de dossier). Pas les
  /// comptes restreints (enfants).
  bool get _canChangeSettings =>
      _profile['kind'] == 'guest' ||
      (_profile['kind'] == 'account' && _profile['is_restricted'] != true);

  /// OK sur une affiche : fiche du média. Si les favoris ou « À regarder »
  /// ont changé, la liste affichée est rechargée.
  Future<void> _openMedia(Map<String, dynamic> item) async {
    if (isContainerKind(item['kind'])) {
      final changed = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => MediaBrowseScreen(
            api: widget.api,
            item: item,
            guestLists: _isGuest ? _guestLists : null,
          ),
        ),
      );
      if (changed == true && mounted && _section.list != null) {
        setState(() => _generation++);
      }
      return;
    }
    final changed = await showMediaDetails(
      context,
      api: widget.api,
      item: item,
      guestLists: _isGuest ? _guestLists : null,
      onPlay: (media, {required resume}) =>
          playOrAsk(context, widget.api, media, resume: resume),
    );
    if (changed && mounted && _section.list != null) {
      setState(() => _generation++);
    }
  }

  Widget _content(AppLocalizations l10n) {
    final api = widget.api;
    final section = _section;
    final key = ValueKey((section, _generation));
    if (section == LibrarySection.search) {
      return SearchView(
          key: key,
          api: api,
          controller: _searchText,
          filters: _filters,
          submitted: _searchSubmit,
          onOpen: _openMedia);
    }
    if (section == LibrarySection.online) {
      return SourceBrowser(key: key, api: api);
    }
    final home = section == LibrarySection.home;
    final layout = appTheme.home;
    final widgets = HomeWidgets(api: api, refresh: _widgetRefresh);
    return MediaLoader(
      key: key,
      request: home || section == LibrarySection.continueWatching
          ? (key, _played)
          : key,
      load: () => switch (section) {
        LibrarySection.home => _loadHome(),
        LibrarySection.continueWatching => api.fetchContinue(),
        _ when _isGuest && section.list != null => Future.value(_guestLists
            .items(section.list == 'favorites' ? 'favorite' : 'watchlist')),
        _ => api.fetchMedia(kind: section.kind, list: section.list),
      },
      emptyIcon: home ? Icons.video_library_outlined : section.icon,
      emptyText: section.emptyText(l10n),
      builder: (context, items) => home
          // À l'arrivée, le focus est sur la première affiche.
          ? _homeRows(items, layout, widgets)
          : MediaGrid(
              items: items,
              baseUrl: api.baseUrl,
              showKind: section.mixesKinds,
              onOpen: _openMedia,
            ),
    );
  }

  /// Accueil selon la disposition du thème : affiche à la une (`hero`),
  /// widgets en haut ou en bas, ordre des rangées.
  Widget _homeRows(
      List<Map<String, dynamic>> items, HomeLayout layout, Widget widgets) {
    // À la une : le premier média avec une affiche, sinon le premier.
    Map<String, dynamic>? hero;
    if (layout.hero && items.isNotEmpty) {
      hero = items.firstWhere((m) => m['poster_url'] != null,
          orElse: () => items.first);
    }
    return MediaRows(
      items: items,
      continueItems: _continue,
      baseUrl: widget.api.baseUrl,
      autofocusFirst: hero == null,
      onOpen: _openMedia,
      order: layout.rows,
      leading: [
        if (hero != null)
          HeroBanner(
            item: hero,
            baseUrl: widget.api.baseUrl,
            autofocus: true,
            onOpen: () => _openMedia(hero!),
          ),
        if (layout.widgets == WidgetPlacement.top) widgets,
      ],
      trailing: [
        if (layout.widgets == WidgetPlacement.bottom) widgets,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final name = '${_profile['name'] ?? l10n.guestName}';
    final scaler = MediaQuery.textScalerOf(context);
    final collapsed = LibrarySidebar.collapsedWidth(context);
    // Menu déplié : la liste glisse vers la droite pour rester visible
    // (et atteignable avec la flèche droite).
    final shift =
        _menuOpen ? LibrarySidebar.expandedWidth(context) - collapsed : 0.0;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final searchHeight = scaler.scale(62);
    // Petit écran (ou grand texte) : logo plus petit, bouton des filtres
    // réduit à son icône, pour laisser la place à la barre de recherche.
    final narrow = MediaQuery.sizeOf(context).width < scaler.scale(1400);

    // Retour (Échap, téléphone, souris) s'arrête à l'accueil : une autre
    // rubrique y revient, l'accueil propose de quitter l'application. Quitter
    // le profil, qui coupe la lecture, passe par le menu du profil.
    return PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (popped) return;
          _section == LibrarySection.home
              ? askToQuit(context)
              : _select(LibrarySection.home);
        },
        child: Scaffold(
          body: BrandBackground(
            // La barre de musique flotte au-dessus des cartes, qui passent
            // dessous (pas de bande vide qui les coupe).
            child: TvSafeArea(
              extendBehindBottomBar: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.md,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        GloubiLogo(size: narrow ? 40 : 56),
                        SizedBox(width: narrow ? AppSpacing.sm : AppSpacing.lg),
                        Expanded(
                          child: Center(
                            child: ConstrainedBox(
                              constraints:
                                  BoxConstraints(maxWidth: scaler.scale(960)),
                              child: Row(
                                key: _searchArea,
                                children: [
                                  Expanded(
                                    child: SizedBox(
                                      height: searchHeight,
                                      child: SearchField(
                                        controller: _searchText,
                                        focusNode: _searchFocus,
                                        onSubmit: _searchSubmit.fire,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  SearchFilterButton(
                                    filters: _filters,
                                    loadGenres: _loadGenres,
                                    onChanged: _filtersChanged,
                                    height: searchHeight,
                                    alignTo: _searchArea,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        SizedBox(width: narrow ? AppSpacing.sm : AppSpacing.lg),
                        ProfileMenuButton(
                          name: name,
                          onProfile: _openProfile,
                          onSwitchProfile: widget.onChangeProfile,
                          onPairing: widget.onBackToPairing,
                          onQueue: () => Navigator.of(context)
                              .push(queueRoute(widget.api)),
                          onSettings: _canChangeSettings ? _openSettings : null,
                          onTheme: _openTheme,
                          onExtensions: _isAdult ? _openExtensions : null,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, box) => Stack(
                          children: [
                            Positioned.fill(
                              left: collapsed + AppSpacing.md,
                              child: ClipRect(
                                child: TweenAnimationBuilder<double>(
                                  tween: Tween(end: shift),
                                  duration: reduce
                                      ? Duration.zero
                                      : LibrarySidebar.openDuration,
                                  curve: LibrarySidebar.openCurve,
                                  builder: (context, dx, child) =>
                                      Transform.translate(
                                          offset: Offset(dx, 0), child: child),
                                  child: _content(l10n),
                                ),
                              ),
                            ),
                            // Hauteur du menu = ses entrées (défile si l'écran
                            // est trop petit).
                            Positioned(
                              left: 0,
                              top: 0,
                              child: ConstrainedBox(
                                constraints:
                                    BoxConstraints(maxHeight: box.maxHeight),
                                child: LibrarySidebar(
                                  selected: _section,
                                  onSelect: _select,
                                  showOnline: _isAdult,
                                  showContinue: !_isGuest,
                                  onOpenChanged: (open) =>
                                      setState(() => _menuOpen = open),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ));
  }
}

/// Signal sans valeur : « recharger ».
class _Pulse extends ChangeNotifier {
  void fire() => notifyListeners();
}
