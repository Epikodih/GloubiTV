import 'package:flutter/widgets.dart';

import 'tokens.dart';

/// Ajoute les marges de sécurité (overscan) autour du contenu.
class TvSafeArea extends StatelessWidget {
  const TvSafeArea({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
        // En bas, plus la marge que l'app réserve (ex. barre de musique
        // flottante, via MediaQuery.padding) : rien ne passe dessous.
        padding: EdgeInsets.fromLTRB(
          AppSpacing.overscanH,
          AppSpacing.overscanV,
          AppSpacing.overscanH,
          AppSpacing.overscanV + MediaQuery.paddingOf(context).bottom,
        ),
        child: child,
      );
}
