import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'config.dart';
import 'l10n/app_localizations.dart';
import 'locale.dart';
import 'pairing/pairing_screen.dart';
import 'player/server_player.dart';
import 'remote/remote_keys.dart';
import 'widgets/back_navigation.dart';
import 'widgets/idle_cursor.dart';
import 'widgets/quit_corner_button.dart';
import 'theme/theme_controller.dart';
import 'window.dart';

class GloubiTvApp extends StatefulWidget {
  const GloubiTvApp({super.key});

  @override
  State<GloubiTvApp> createState() => _GloubiTvAppState();
}

class _GloubiTvAppState extends State<GloubiTvApp> {
  // Réglages d'affichage globaux (texte, QR, animations), lus dans config.dart.
  /// Pour « Retour » et « Accueil » de la télécommande.
  final _navigator = GlobalKey<NavigatorState>();

  final _settings = UiSettings(
    textScale: defaultTextScale,
    qrScale: defaultQrScale,
    reducedMotion: defaultReducedMotion,
  );

  @override
  void initState() {
    super.initState();
    // Écoute le clavier directement, quel que soit l'élément qui a le focus.
    HardwareKeyboard.instance.addHandler(_onKey);
    appTheme.addListener(_themeChanged);
    // Thème de base (« Nuit », sa police) dès l'écran d'appairage ; celui
    // du profil le remplace une fois le profil choisi.
    appTheme.load('default');
  }

  /// Nouveau thème : toute l'interface est reconstruite sur place (les
  /// couleurs du design system se lisent à chaque `build`), sans quitter
  /// l'écran en cours ni perdre le focus.
  void _themeChanged() {
    if (!mounted) return;
    setState(() {});
    void rebuild(Element e) {
      e.markNeedsBuild();
      e.visitChildren(rebuild);
    }

    (context as Element).visitChildren(rebuild);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    appTheme.removeListener(_themeChanged);
    _settings.dispose();
    super.dispose();
  }

  /// Raccourcis fenêtre :
  ///   F11     bascule plein écran / fenêtre
  ///   Échap   quitte le plein écran (si escapeLeavesFullScreen)
  ///   Ctrl+Q  ferme l'application
  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.f11) {
      toggleFullScreen();
      return true;
    }
    if (HardwareKeyboard.instance.isControlPressed &&
        key == LogicalKeyboardKey.keyQ) {
      quitApp();
      return true;
    }
    if (escapeLeavesFullScreen && key == LogicalKeyboardKey.escape) {
      leaveFullScreen(); // pas consommé : Échap reste utilisable comme « Retour »
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Locale>(
        valueListenable: appLocale,
        builder: (context, locale, _) => MaterialApp(
          navigatorKey: _navigator,
          title: 'GloubiTV',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark(),
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => IdleCursor(
              child: AppUiScope(
            settings: _settings,
            // Les flèches de la télécommande déplacent le focus de la TV.
            child: RemoteKeyListener(
              baseUrl: serverUrl,
              navigator: _navigator,
              // Le cœur ouvre et pilote le lecteur (player.command).
              child: PlaybackHost(
                navigator: _navigator,
                linkFactory: () => ServerPlayerLink(baseUrl: serverUrl),
                // Retour / Accueil au clavier et à la souris : la TV se
                // parcourt entièrement sans le téléphone.
                child: BackNavigation(
                  navigator: _navigator,
                  child: QuitCornerOverlay(
                    child: child ?? const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          )),
          home: const PairingScreen(),
        ),
      );
}
