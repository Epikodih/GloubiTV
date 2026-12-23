// Pointeur de la souris masqué quand elle ne bouge plus.
import 'package:epikodi_tv/widgets/idle_cursor.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

void main() {
  testWidgets('souris immobile : masquée, un mouvement la rend',
      (tester) async {
    addTearDown(() => cursorHidden.value = false);
    var taps = 0;
    await pumpTv(
      tester,
      Scaffold(
        body: Center(
            child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                    onTap: () => taps++, child: const Text('OK')))),
      ),
      wrap: (child) => IdleCursor(child: child),
    );
    final center = tester.getCenter(find.text('OK'));
    final mouse =
        await tester.createGesture(kind: PointerDeviceKind.mouse, pointer: 1);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    MouseCursor? cursor() =>
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);

    await mouse.moveTo(center);
    await tester.pump();
    expect(cursor(), SystemMouseCursors.click);

    await tester.pump(IdleCursor.delay);
    await tester.pump();
    expect(cursor(), SystemMouseCursors.none);

    // Faux mouvement sur place (Windows) : reste masquée.
    await mouse.moveTo(center);
    await tester.pump();
    expect(cursor(), SystemMouseCursors.none);

    await mouse.moveTo(center + const Offset(2, 0));
    await tester.pump();
    expect(cursor(), SystemMouseCursors.click);

    // L'app reste cliquable dessous.
    await tester.tap(find.text('OK'));
    expect(taps, 1);
    await unmount(tester);
  });
}
