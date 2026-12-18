import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'connected/connected_screen.dart';
import 'deps.dart';
import 'l10n/app_localizations.dart';
import 'locale.dart';
import 'pairing/pairing_screen.dart';
import 'storage/remote_store.dart';
import 'theme.dart';
import 'theme_sync.dart';

class GloubiRemoteApp extends StatefulWidget {
  const GloubiRemoteApp({
    super.key,
    required this.deps,
    this.locale,
    this.initialPairing,
  });

  final RemoteDeps deps;

  /// `null` : langue du téléphone (français par défaut).
  final Locale? locale;

  /// Pour les tests : démarre directement sur la télécommande, déjà
  /// appairée. Dans l'app, toujours `null` : on s'appaire à chaque lancement.
  final SavedPairing? initialPairing;

  @override
  State<GloubiRemoteApp> createState() => _GloubiRemoteAppState();
}

class _GloubiRemoteAppState extends State<GloubiRemoteApp> {
  @override
  void initState() {
    super.initState();
    themeSync.addListener(_themeChanged);
  }

  @override
  void dispose() {
    themeSync.removeListener(_themeChanged);
    super.dispose();
  }

  /// Nouveau thème (choisi sur la TV ou ici) : toute l'interface est
  /// reconstruite sur place (les couleurs du design system se lisent à
  /// chaque `build`), sans quitter l'écran en cours.
  void _themeChanged() {
    if (!mounted) return;
    // Pendant une construction ou un démontage (retour à l'appairage) : au
    // prochain frame, sur l'arbre tel qu'il sera.
    if (SchedulerBinding.instance.schedulerPhase != SchedulerPhase.idle) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _rebuildAll());
      SchedulerBinding.instance.ensureVisualUpdate();
      return;
    }
    _rebuildAll();
  }

  void _rebuildAll() {
    if (!mounted) return;
    setState(() {});
    void rebuild(Element e) {
      if (!e.mounted) return;
      e.markNeedsBuild();
      e.visitChildren(rebuild);
    }

    (context as Element).visitChildren(rebuild);
  }

  @override
  Widget build(BuildContext context) {
    // Le bouton FR / EN change [remoteLocale] : toute l'app suit.
    return ValueListenableBuilder<Locale?>(
      valueListenable: remoteLocale,
      builder: (context, chosen, _) => _app(chosen ?? widget.locale),
    );
  }

  Widget _app(Locale? locale) {
    final deps = widget.deps;
    final initialPairing = widget.initialPairing;
    return MaterialApp(
      title: 'GloubiTV Remote',
      debugShowCheckedModeBanner: false,
      theme: remoteTheme(),
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      localeResolutionCallback: (device, supported) => supported.firstWhere(
        (l) => l.languageCode == device?.languageCode,
        orElse: () => const Locale('fr'),
      ),
      // Au-dessus du Navigator : tous les écrans y ont accès.
      builder: (context, child) => RemoteDepsScope(
        deps: deps,
        child: PhoneFrame(child: child ?? const SizedBox.shrink()),
      ),
      home: initialPairing == null
          ? const StartScreen()
          : ConnectedScreen(pairing: initialPairing),
    );
  }
}

/// Au lancement : toujours un nouvel appairage. La TV a pu redémarrer
/// depuis (nouvelle session, nouveau code) : un ancien token ne veut plus
/// rien dire. On l'efface et on repart de la connexion au serveur.
/// L'adresse du serveur, elle, est gardée.
class StartScreen extends StatefulWidget {
  const StartScreen({super.key});

  @override
  State<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends State<StartScreen> {
  bool _cleared = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_cleared) return;
    _cleared = true;
    RemoteDeps.of(context).store.clear().catchError((_) {});
  }

  @override
  Widget build(BuildContext context) => const PairingScreen();
}

/// Écran large (télécommande web ouverte sur un ordinateur, tablette en
/// paysage) : l'app garde une largeur de téléphone, centrée, au lieu de
/// s'étirer. Sur un téléphone, rien ne change.
class PhoneFrame extends StatelessWidget {
  const PhoneFrame({super.key, required this.child});

  /// Au-delà : cadre centré.
  static const wideFrom = 700.0;
  static const width = 480.0;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    if (size.width < wideFrom) return child;
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: SizedBox(
          key: const ValueKey('phone-frame'),
          width: width,
          child: MediaQuery(
            data:
                MediaQuery.of(context).copyWith(size: Size(width, size.height)),
            child: ClipRect(child: child),
          ),
        ),
      ),
    );
  }
}
