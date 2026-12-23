import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

/// « C'est fait », montré un instant sur le bouton qui vient de servir
/// (« Ajouter à la file »…) : [doneAction] vaut l'action réussie, puis `null`.
mixin DoneFlash<T extends StatefulWidget> on State<T> {
  static const flashTime = Duration(milliseconds: 1800);

  Object? doneAction;
  Timer? _flashTimer;

  void flashDone(Object action) {
    if (!mounted) return;
    setState(() => doneAction = action);
    _flashTimer?.cancel();
    _flashTimer = Timer(flashTime, () {
      if (mounted) setState(() => doneAction = null);
    });
  }

  @override
  void dispose() {
    _flashTimer?.cancel();
    super.dispose();
  }
}

/// Icône d'un bouton, remplacée par une coche qui « saute » quand [done].
class DoneIcon extends StatelessWidget {
  const DoneIcon(this.icon,
      {super.key, required this.done, required this.size, required this.color});

  final IconData icon;
  final bool done;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 350),
        switchInCurve: Curves.easeOutBack,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, animation) =>
            ScaleTransition(scale: animation, child: child),
        child: Icon(done ? Icons.check_circle_rounded : icon,
            key: ValueKey(done),
            size: size,
            color: done ? AppColors.primary : color),
      );
}
