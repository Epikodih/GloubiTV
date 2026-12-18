import 'package:flutter/widgets.dart';

import 'tokens.dart';

/// Ajoute les marges de sécurité (overscan) autour du contenu.
class TvSafeArea extends StatelessWidget {
  const TvSafeArea({
    super.key,
    required this.child,
    this.extendBehindBottomBar = false,
  });

  final Widget child;

  /// Vrai : le contenu descend jusqu'en bas de l'écran, sous la barre
  /// flottante (musique réduite) ; ses listes qui défilent ajoutent
  /// [bottomBarInset] en bas pour que leur fin remonte au-dessus de la
  /// barre. Faux : le contenu s'arrête au-dessus de la barre.
  final bool extendBehindBottomBar;

  /// Place prise par la barre flottante en bas (0 sans barre).
  static double bottomBarInset(BuildContext context) =>
      MediaQuery.paddingOf(context).bottom;

  @override
  Widget build(BuildContext context) => Padding(
        // En bas, plus la marge que l'app réserve (ex. barre de musique
        // flottante, via MediaQuery.padding) : rien ne passe dessous.
        padding: EdgeInsets.fromLTRB(
          AppSpacing.overscanH,
          AppSpacing.overscanV,
          AppSpacing.overscanH,
          AppSpacing.overscanV +
              (extendBehindBottomBar ? 0 : bottomBarInset(context)),
        ),
        child: child,
      );
}
