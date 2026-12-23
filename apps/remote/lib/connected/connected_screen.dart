import 'dart:async';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:design_system/design_system.dart';
import 'package:epikodi_client/epikodi_client.dart';
import 'package:flutter/material.dart';

import '../config.dart';
import '../deps.dart';
import '../features/browse/library_api.dart';
import '../features/browse/library_screen.dart';
import '../features/playback/mini_player.dart';
import '../features/playback/playback_controller.dart';
import '../features/shell/floating_tab_bar.dart';
import '../locale.dart';
import '../l10n/app_localizations.dart';
import '../pairing/pairing_screen.dart';
import '../remote/dpad.dart';
import '../remote/info_screen.dart';
import '../remote/language_button.dart';
import '../remote/profile_menu.dart';
import '../remote/pin_pad.dart';
import '../remote/remote_events.dart';
import '../remote/text_input_sheet.dart';
import '../remote/tv_commands.dart';
import '../settings/extensions_screen.dart';
import '../settings/settings_api.dart';
import '../settings/theme_screen.dart';
import '../storage/remote_store.dart';
import '../theme.dart';
import '../theme_sync.dart';
import '../widgets/buttons.dart';
import '../widgets/remote_page.dart';

enum _Status { loading, ok, unreachable }

/// La télécommande, une fois le téléphone appairé.
///
/// Vérifie d'abord le token (`GET /api/session`), puis affiche :
///  - en haut, le bouton du profil actif et son menu déroulant, comme sur la
///    TV (Profil, Changer de profil, Appairage), plus Infos : des raccourcis à la place
///    des flèches ;
///  - au centre, la croix directionnelle et OK ;
///  - en bas, Retour et Accueil.
///
/// Token refusé (`unauthorized`) : on oublie la TV et on revient à
/// l'appairage. TV injoignable : Gloubi s'inquiète, Réessayer ou changer.
class ConnectedScreen extends StatefulWidget {
  const ConnectedScreen({
    super.key,
    required this.pairing,
    this.client,
    this.justPaired = false,
  });

  final SavedPairing pairing;

  /// Client déjà configuré (juste après l'appairage). Sinon, l'écran en crée
  /// un avec le token gardé.
  final EpikodiClient? client;

  /// Vrai juste après l'appairage : la télécommande s'affiche tout de suite.
  final bool justPaired;

  @override
  State<ConnectedScreen> createState() => _ConnectedScreenState();
}

class _ConnectedScreenState extends State<ConnectedScreen>
    with WidgetsBindingObserver {
  EpikodiClient? _client;
  late TvCommands _commands;
  late _Status _status = widget.justPaired ? _Status.ok : _Status.loading;
  SessionProfile? _profile;
  bool _refreshing = false;
  bool _leaving = false;

  /// Événements du serveur (champ texte de la TV -> clavier du téléphone).
  RemoteEventsSource? _events;

  /// Médiathèque, file et lecteur du cœur.
  late LibraryApi _api;

  /// État de lecture : un seul pour toute l'app (mini-lecteur, lecteur
  /// plein écran, pages), jamais recréé en changeant d'écran.
  late PlaybackController _playback;

  /// Onglet affiché : 0 = télécommande, 1 = médiathèque.
  int _tab = 0;

  /// La médiathèque n'est construite qu'à sa première ouverture.
  bool _libraryOpened = false;

  /// Pages de la médiathèque : passer à la télécommande et revenir garde
  /// la page ouverte.
  final _libraryNav = GlobalKey<NavigatorState>();

  /// Champ texte qui a le focus sur la TV (`null` : aucun).
  final _textRequest = ValueNotifier<TextInputRequest?>(null);
  bool _keyboardOpen = false;

  /// Au lancement, Gloubi sort du sol avant de dire bonjour.
  final DateTime _arrivalUntil =
      clock.now().add(GloubiAnimation.arrival.duration);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_client != null) return;
    final deps = RemoteDeps.of(context);
    final p = widget.pairing;
    final client = widget.client ??
        (deps.createClient(PairTarget(host: p.host, port: p.port).baseUrl)
          ..token = p.token);
    _client = client;
    _api = LibraryApi(client);
    _playback = PlaybackController(_api)..refreshQueue();
    _commands = deps.commands(client)
      // La TV a désappairé ce téléphone (« Appairage » sur la TV) : la
      // prochaine touche est refusée, on revient à la connexion.
      ..onUnauthorized = () {
        if (mounted) _forget(sessionExpired: true);
      };
    _events = deps.events(client, _onServerEvent)..start();
    _load();
  }

  /// Un champ texte prend le focus sur la TV : le clavier du téléphone
  /// s'ouvre. Il se ferme quand la TV quitte le champ.
  void _onServerEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    // Jeton révoqué : la TV a désappairé ce téléphone.
    if (event['type'] == 'unauthorized') {
      _forget(sessionExpired: true);
      return;
    }
    // Lecture en cours, poussée par le cœur (à l'ouverture du WebSocket,
    // puis à chaque changement) : le mini-lecteur suit.
    if (event['type'] == 'player.state') {
      _playback.apply(event);
      return;
    }
    // File modifiée (même sans lecture) : son accès suit.
    if (event['type'] == 'queue.changed') {
      final n = event['length'];
      if (n is num) _playback.setQueueLength(n.toInt());
      return;
    }
    // WebSocket coupé ou revenu : « Reconnexion… » sans perdre l'état.
    if (event['type'] == 'connection') {
      _playback.connected = event['connected'] == true;
      return;
    }
    // Profil choisi (ou oublié) sur la TV : le téléphone suit.
    if (event['type'] == 'profile.changed') {
      final p = event['profile'];
      setState(() {
        _profile =
            p is Map<String, dynamic> ? SessionProfile.fromJson(p) : null;
        // Profil oublié : retour à la télécommande (onglets cachés).
        if (_profile == null) _tab = 0;
      });
      _playback.refreshQueue(); // file propre au profil
      _syncTheme(); // thème du nouveau profil, comme sur la TV
      return;
    }
    // Thème changé (sur la TV ou ici) : le téléphone prend le même.
    if (event['type'] == 'preferences.changed') {
      _syncTheme();
      return;
    }
    // Langue changée sur la TV (relayée par le cœur) : le téléphone suit.
    // Celle qu'il vient d'envoyer lui revient aussi : rien ne change alors.
    if (event['type'] == 'remote.shortcut' && event['shortcut'] == 'language') {
      final code = event['language'];
      if (code is String &&
          AppLocalizations.supportedLocales
              .any((l) => l.languageCode == code)) {
        remoteLocale.value = Locale(code);
      }
      return;
    }
    if (event['type'] != 'text_input') return;
    final request = TextInputRequest.fromEvent(event);
    _textRequest.value = request;
    // Code PIN : le pavé remplace les flèches (voir build), pas de clavier.
    if (request != null &&
        !request.pin &&
        !_keyboardOpen &&
        _status == _Status.ok) {
      _openKeyboard();
    }
  }

  Future<void> _openKeyboard() async {
    _keyboardOpen = true;
    await showTextInputSheet(
      context,
      request: _textRequest,
      onChanged: (value) => _commands.text(value),
      onDone: (value) => _commands.text(value, done: true),
    );
    _keyboardOpen = false;
  }

  /// Thème du profil actif (le même que la TV) ; sans compte : « Nuit ».
  void _syncTheme() {
    final p = _profile;
    themeSync.sync(_client!.http, hasAccount: p != null && !p.isGuest);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Retour à l'appairage : plus de profil, thème de base.
    themeSync.reset();
    _events?.close();
    _textRequest.dispose();
    if (_client != null) _playback.dispose();
    _client?.close();
    super.dispose();
  }

  /// Retour dans l'app : le profil a pu changer sur la TV.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _status != _Status.loading) {
      _load();
    }
  }

  String get _address =>
      PairTarget(host: widget.pairing.host, port: widget.pairing.port).label;

  Future<void> _load() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      final session = await _client!.remote.session();
      await _waitForArrival();
      if (!mounted) return;
      setState(() {
        _profile = session.profile;
        _status = _Status.ok;
      });
      _syncTheme();
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'unauthorized') {
        await _forget(sessionExpired: true);
        return;
      }
      await _waitForArrival();
      if (mounted) setState(() => _status = _Status.unreachable);
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  /// Laisse Gloubi finir son arrivée avant le « coucou » (lancement de l'app).
  Future<void> _waitForArrival() async {
    if (widget.justPaired || _status != _Status.loading) return;
    if (MediaQuery.disableAnimationsOf(context)) return;
    final left = _arrivalUntil.difference(clock.now());
    if (left > Duration.zero) await Future<void>.delayed(left);
  }

  /// Oublie la TV et revient à la connexion.
  Future<void> _forget({bool sessionExpired = false}) async {
    if (_leaving) return;
    _leaving = true;
    await RemoteDeps.of(context).store.clear();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => PairingScreen(sessionExpired: sessionExpired),
    ));
  }

  Future<void> _confirmPairing() async {
    final l10n = AppLocalizations.of(context)!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.pairingConfirmTitle, style: RemoteText.title),
        content: Text(l10n.pairingConfirmBody, style: RemoteText.muted),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            key: const ValueKey('confirm-pairing'),
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            child: Text(l10n.confirm),
          ),
        ],
      ),
    );
    if (ok != true) return;
    // La TV revient aussi à son écran d'appairage. Si elle ne répond pas,
    // on se désappaire quand même côté téléphone.
    await _commands
        .unpair()
        .timeout(const Duration(seconds: 3), onTimeout: () {});
    await _forget();
  }

  void _onMenu(ProfileMenuAction action) {
    switch (action) {
      case ProfileMenuAction.profile:
        _commands.shortcut(TvShortcut.profile);
      // Le compte se choisit sur la TV (« Qui regarde ? ») : téléphone et TV
      // ne peuvent pas se désynchroniser.
      case ProfileMenuAction.switchProfile:
        _commands.shortcut(TvShortcut.switchProfile);
      case ProfileMenuAction.theme:
        Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => ThemeScreen(api: SettingsApi(_client!.http)),
        ));
      case ProfileMenuAction.extensions:
        Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => ExtensionsScreen(api: SettingsApi(_client!.http)),
        ));
      case ProfileMenuAction.pairing:
        _confirmPairing();
      case ProfileMenuAction.info:
        Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => InfoScreen(
            pairing: widget.pairing,
            profile: _profile,
            commands: _commands,
          ),
        ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return switch (_status) {
      _Status.loading => RemotePage(children: [
          // Lancement de l'app : Gloubi arrive pendant la vérification.
          const Gloubi.entrance(key: ValueKey('entrance'), size: 170),
          const SizedBox(height: AppSpacing.md),
          Text(l10n.checking, style: RemoteText.title),
          const SizedBox(height: AppSpacing.md),
          CircularProgressIndicator(semanticsLabel: l10n.checking),
        ]),
      _Status.unreachable => RemotePage(
          actions: [
            BrandButton(
              label: l10n.retry,
              icon: Icons.refresh_rounded,
              loading: _refreshing,
              onPressed: _load,
            ),
            GhostButton(
              label: l10n.changeTv,
              icon: Icons.swap_horiz_rounded,
              onPressed: _confirmPairing,
            ),
          ],
          children: [
            // Pas de connexion : Gloubi s'inquiète (en boucle).
            const Gloubi(
                key: ValueKey('worried'),
                animation: GloubiAnimation.worried,
                size: 170),
            const SizedBox(height: AppSpacing.md),
            PageTitle(
              title: l10n.tvUnreachableTitle,
              body: l10n.tvUnreachableBody(_address),
            ),
          ],
        ),
      _Status.ok => _shell(l10n),
    };
  }

  /// Télécommande et médiathèque en onglets, le mini-lecteur au-dessus des
  /// onglets : il reste visible quel que soit l'écran ouvert, et la lecture
  /// continue pendant qu'on se balade.
  Widget _shell(AppLocalizations l10n) {
    // Pas encore de profil choisi sur la TV (« Qui regarde ? ») : la
    // télécommande seule, sans les onglets (la médiathèque en demande un).
    final signedIn = _profile != null;
    final tabIndex = signedIn ? _tab : 0;
    final profileKey = _profile == null
        ? 'none'
        : _profile!.isGuest
            ? 'guest'
            : 'account-${_profile!.id}';
    Widget tab(int index, GlobalKey<NavigatorState> key, WidgetBuilder home) =>
        NavigatorPopHandler<Object?>(
          enabled: tabIndex == index,
          onPopWithResult: (_) => key.currentState?.maybePop(),
          child: Navigator(
            key: key,
            onGenerateRoute: (_) => MaterialPageRoute<void>(builder: home),
          ),
        );
    return PlaybackScope(
      controller: _playback,
      api: _api,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: IndexedStack(
          index: tabIndex,
          children: [
            _remote(l10n),
            if (_libraryOpened)
              // Autre profil sur la TV : la médiathèque repart de zéro (le
              // cœur filtre selon le profil).
              KeyedSubtree(
                key: ValueKey(profileKey),
                child: tab(1, _libraryNav,
                    (_) => LibraryScreen(hasProfile: _profile != null)),
              )
            else
              const SizedBox.shrink(),
          ],
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const MiniPlayer(),
              // Petite barre flottante, centrée : la pastille glisse d'un
              // onglet à l'autre. Cachée sans profil choisi sur la TV.
              AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : AppDurations.normal,
                transitionBuilder: (child, animation) => SizeTransition(
                  sizeFactor: CurvedAnimation(
                      parent: animation, curve: Curves.easeOutCubic),
                  alignment: Alignment.topCenter,
                  child: FadeTransition(opacity: animation, child: child),
                ),
                child: !signedIn
                    ? const SizedBox(key: ValueKey('no-tabs'))
                    : Padding(
                        padding: const EdgeInsets.fromLTRB(
                            AppSpacing.sm, AppSpacing.xs, AppSpacing.sm, 10),
                        child: FloatingTabBar(
                          key: const ValueKey('main-tabs'),
                          selected: tabIndex,
                          onSelected: (i) => setState(() {
                            if (i == _tab && i == 1) {
                              // Toucher l'onglet ouvert revient à son début.
                              _libraryNav.currentState
                                  ?.popUntil((r) => r.isFirst);
                            }
                            _tab = i;
                            if (i == 1) _libraryOpened = true;
                          }),
                          tabs: [
                            FloatingTab(
                              key: const ValueKey('tab-remote'),
                              icon: Icons.gamepad_outlined,
                              selectedIcon: Icons.gamepad_rounded,
                              label: l10n.tabRemote,
                            ),
                            FloatingTab(
                              key: const ValueKey('tab-library'),
                              icon: Icons.video_library_outlined,
                              selectedIcon: Icons.video_library_rounded,
                              label: l10n.tabLibrary,
                            ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? _profileName(AppLocalizations l10n) {
    final p = _profile;
    if (p == null) return null;
    return p.isGuest ? l10n.guestProfile : p.name;
  }

  Widget _remote(AppLocalizations l10n) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: BrandBackground(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: maxContentWidth),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                child: Column(
                  children: [
                    const SizedBox(height: AppSpacing.md),
                    // Logo au centre : Gloubi fait coucou une fois connecté.
                    // scaleDown : rétrécit sur les petits écrans.
                    const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: GloubiLogo(
                        size: 44,
                        mascot: Gloubi.hello(key: ValueKey('hello'), size: 44),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    // Profil (avatar + flèche du menu) et langue, au centre.
                    SizedBox(
                      height: 56,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ProfileMenuButton(
                            name: _profileName(l10n),
                            account: _profile != null && !_profile!.isGuest,
                            adult: _profile != null &&
                                !_profile!.isGuest &&
                                !_profile!.isRestricted,
                            onSelected: _onMenu,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          LanguageToggle(onLanguage: _commands.language),
                        ],
                      ),
                    ),
                    Expanded(
                      child: LayoutBuilder(builder: (context, c) {
                        // Pavé aussi grand que possible, barre du bas comprise.
                        final pad = math.min(math.min(c.maxWidth, 340.0),
                            math.max(200.0, c.maxHeight - NavKeys.height - 64));
                        return SingleChildScrollView(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minHeight: c.maxHeight),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                // Code PIN demandé sur la TV : pavé
                                // numérique à la place des flèches.
                                ValueListenableBuilder<TextInputRequest?>(
                                  valueListenable: _textRequest,
                                  builder: (context, request, _) => request !=
                                              null &&
                                          request.pin
                                      ? PinPad(
                                          request: request,
                                          size: pad,
                                          onDigits: (digits, done) => _commands
                                              .text(digits, done: done),
                                        )
                                      : DPad(size: pad, onKey: _commands.key),
                                ),
                                const SizedBox(height: AppSpacing.lg),
                                SizedBox(
                                  width: pad,
                                  child: NavKeys(onKey: _commands.key),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
