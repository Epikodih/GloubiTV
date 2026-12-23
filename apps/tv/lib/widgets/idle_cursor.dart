import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Pointeur de la souris masqué. Le lecteur le masque tout de suite avec ses
/// contrôles ; [IdleCursor] le rend dès que la souris bouge.
final cursorHidden = ValueNotifier<bool>(false);

/// La souris a vraiment bougé. Windows renvoie aussi un « mouvement » sur
/// place quand l'image change : il ne doit rien réafficher.
bool mouseMoved(PointerHoverEvent e) => e.delta != Offset.zero;

/// Masque le pointeur de la souris quand elle ne bouge plus, dans toute l'app.
class IdleCursor extends StatefulWidget {
  const IdleCursor({super.key, required this.child});

  final Widget child;

  /// Sans bouger pendant ce temps : pointeur masqué.
  static const delay = Duration(seconds: 3);

  @override
  State<IdleCursor> createState() => _IdleCursorState();
}

class _IdleCursorState extends State<IdleCursor> {
  Timer? _timer;

  void _moved() {
    cursorHidden.value = false;
    _timer?.cancel();
    _timer = Timer(IdleCursor.delay, () => cursorHidden.value = true);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerHover: (e) {
          if (mouseMoved(e)) _moved();
        },
        onPointerDown: (_) => _moved(),
        child: Stack(
          fit: StackFit.expand,
          children: [
            widget.child,
            // Au-dessus de tout, sans rien bloquer : son pointeur l'emporte
            // sur celui des boutons.
            ValueListenableBuilder<bool>(
              valueListenable: cursorHidden,
              builder: (context, hidden, _) => MouseRegion(
                opaque: false,
                hitTestBehavior: HitTestBehavior.translucent,
                cursor: hidden ? SystemMouseCursors.none : MouseCursor.defer,
              ),
            ),
          ],
        ),
      );
}
