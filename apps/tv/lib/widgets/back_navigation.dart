import 'package:flutter/gestures.dart' show kBackMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../library/library_screen.dart';
import '../remote/remote_keys.dart';
import 'quit_corner_button.dart' show askToQuit;

/// « Retour » partout sur la TV, sans le téléphone : Échap, Retour
/// arrière (hors d'un champ texte), la touche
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

  /// Sur le premier écran (« Qui regarde ? », appairage), il n'y a rien
  /// derrière : Retour propose de quitter l'application.
  Future<void> _back() async {
    final nav = navigator.currentState;
    if (nav == null) return;
    if (nav.canPop()) {
      await nav.maybePop();
      return;
    }
    await askToQuit(nav.context);
  }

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
        // Sans répétition : garder Échap enfoncé ne remonte pas tout, et
        // n'ouvre et ne ferme pas la fenêtre « Quitter » en boucle.
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.escape, includeRepeats: false):
              _BackIntent(),
          SingleActivator(LogicalKeyboardKey.goBack, includeRepeats: false):
              _BackIntent(),
          SingleActivator(LogicalKeyboardKey.browserBack,
              includeRepeats: false): _BackIntent(),
          SingleActivator(LogicalKeyboardKey.backspace, includeRepeats: false):
              _BackspaceIntent(),
          SingleActivator(LogicalKeyboardKey.browserHome): _HomeIntent(),
        },
        child: Actions(
          actions: {
            _BackIntent: CallbackAction<_BackIntent>(onInvoke: (_) {
              _back();
              return null;
            }),
            _BackspaceIntent: _BackspaceAction(navigator),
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

class _BackspaceIntent extends Intent {
  const _BackspaceIntent();
}

/// Retour arrière : comme Échap, y compris pour les écrans qui ont leur
/// propre retour. Dans un champ texte, la touche efface (action inactive :
/// elle continue vers le champ).
class _BackspaceAction extends Action<_BackspaceIntent> {
  _BackspaceAction(this.navigator);

  final GlobalKey<NavigatorState> navigator;

  @override
  bool isEnabled(_BackspaceIntent intent) => focusedEditable() == null;

  @override
  void invoke(_BackspaceIntent intent) =>
      RemoteKeyHandler(navigator).press('back');
}

class _HomeIntent extends Intent {
  const _HomeIntent();
}
