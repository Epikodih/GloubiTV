import 'package:flutter/gestures.dart' show kBackMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../library/library_screen.dart';

/// « Retour » partout sur la TV, sans le téléphone : Échap, la touche
/// Retour d'une télécommande (goBack / browserBack) et le bouton « précédent »
/// de la souris reviennent à l'écran d'avant. Accueil du navigateur
/// (browserHome) remonte jusqu'à la médiathèque.
///
/// C'est un dernier recours : une fenêtre, un panneau ou un écran qui gère
/// déjà Retour (plus près du focus) passe avant.
class BackNavigation extends StatelessWidget {
  const BackNavigation(
      {super.key, required this.navigator, required this.child});

  final GlobalKey<NavigatorState> navigator;
  final Widget child;

  void _back() => navigator.currentState?.maybePop();

  /// Accueil = la médiathèque du profil (pas « Qui regarde ? », qui
  /// oublierait le profil) ; sans médiathèque ouverte, le premier écran.
  void _home() => navigator.currentState?.popUntil(
      (r) => r.settings.name == LibraryScreen.routeName || r.isFirst);

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (e) {
        if (e.buttons & kBackMouseButton != 0) _back();
      },
      child: Shortcuts(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.escape): _BackIntent(),
          SingleActivator(LogicalKeyboardKey.goBack): _BackIntent(),
          SingleActivator(LogicalKeyboardKey.browserBack): _BackIntent(),
          SingleActivator(LogicalKeyboardKey.browserHome): _HomeIntent(),
        },
        child: Actions(
          actions: {
            _BackIntent: CallbackAction<_BackIntent>(onInvoke: (_) {
              _back();
              return null;
            }),
            _HomeIntent: CallbackAction<_HomeIntent>(onInvoke: (_) {
              _home();
              return null;
            }),
          },
          child: child,
        ),
      ),
    );
  }
}

// Intention propre : DismissIntent est capté (et ignoré) par chaque page.
// maybePop ferme de toute façon d'abord ce qui est au-dessus (fenêtre).
class _BackIntent extends Intent {
  const _BackIntent();
}

class _HomeIntent extends Intent {
  const _HomeIntent();
}
