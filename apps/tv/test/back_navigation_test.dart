// Retour sans le téléphone : clavier, télécommande et souris.
import 'package:design_system/design_system.dart';
import 'package:epikodi_tv/library/library_screen.dart';
import 'package:epikodi_tv/widgets/back_navigation.dart';
import 'package:epikodi_tv/widgets/quit_corner_button.dart';
import 'package:epikodi_tv/window.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

void main() {
  late GlobalKey<NavigatorState> navigator;

  Future<void> pumpApp(WidgetTester tester) async {
    navigator = GlobalKey<NavigatorState>();
    await pumpTv(
      tester,
      const Scaffold(body: Text('Accueil')),
      navigatorKey: navigator,
      wrap: (child) => BackNavigation(navigator: navigator, child: child),
    );
  }

  Future<void> open(WidgetTester tester, String name) async {
    navigator.currentState!.push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        body: Center(
          // Un bouton qui a le focus, comme sur les vrais écrans.
          child:
              TextButton(autofocus: true, onPressed: () {}, child: Text(name)),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text(name), findsOneWidget);
  }

  testWidgets('Échap et Retour de la télécommande : écran précédent',
      (tester) async {
    await pumpApp(tester);
    await open(tester, 'Série');
    await open(tester, 'Saison');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Saison'), findsNothing);
    expect(find.text('Série'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.browserBack,
        physicalKey: PhysicalKeyboardKey.browserBack, platform: 'windows');
    await tester.pumpAndSettle();
    expect(find.text('Accueil'), findsOneWidget);
  });

  testWidgets('Retour arrière : écran précédent, mais efface dans un champ',
      (tester) async {
    await pumpApp(tester);
    await open(tester, 'Série');
    final field = TextEditingController(text: 'abc');
    addTearDown(field.dispose);
    navigator.currentState!.push(MaterialPageRoute<void>(
      builder: (_) =>
          Scaffold(body: TextField(autofocus: true, controller: field)),
    ));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget, reason: 'on reste');
    expect(field.text, 'ab');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Série'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pumpAndSettle();
    expect(find.text('Série'), findsNothing);
    expect(find.text('Accueil'), findsOneWidget);
  });

  testWidgets("Retour arrière suit le retour propre à l'écran", (tester) async {
    await pumpApp(tester);
    var own = 0;
    navigator.currentState!.push(MaterialPageRoute<void>(
      builder: (_) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () => own++
        },
        child: Scaffold(
            body: TextButton(
                autofocus: true, onPressed: () {}, child: const Text('Étape'))),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pumpAndSettle();
    expect(own, 1);
    expect(find.text('Étape'), findsOneWidget);
  });

  testWidgets('Échap au premier écran : propose de quitter', (tester) async {
    var quit = 0;
    final previous = quitApp;
    quitApp = () async => quit++;
    addTearDown(() => quitApp = previous);
    await pumpApp(tester);

    // Échap une 2e fois, ou « Annuler » (qui a le focus) : on reste.
    for (final close in [LogicalKeyboardKey.escape, LogicalKeyboardKey.enter]) {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text(fr.quitConfirm), findsOneWidget);
      await tester.sendKeyEvent(close);
      await tester.pumpAndSettle();
      expect(find.text(fr.quitConfirm), findsNothing);
      expect(quit, 0);
    }

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-yes')));
    await tester.pumpAndSettle();
    expect(quit, 1);
  });

  testWidgets('icône « Quitter » : sur toutes les pages, dans la marge',
      (tester) async {
    var quit = 0;
    final previous = quitApp;
    quitApp = () async => quit++;
    addTearDown(() => quitApp = previous);
    navigator = GlobalKey<NavigatorState>();
    await pumpTv(tester, const Scaffold(body: Text('Accueil')),
        navigatorKey: navigator,
        wrap: (child) => QuitCornerOverlay(child: child));
    final icon = find.byKey(const ValueKey('quit-corner'));
    expect(icon, findsOneWidget);
    expect(tester.getRect(icon).right, lessThan(AppSpacing.overscanH));
    await open(tester, 'Série');
    await tester.tap(icon);
    expect(quit, 1);
  });

  testWidgets('bouton « précédent » de la souris', (tester) async {
    await pumpApp(tester);
    await open(tester, 'Série');
    final mouse = await tester.createGesture(
        kind: PointerDeviceKind.mouse, buttons: kBackMouseButton);
    await mouse.down(const Offset(400, 400));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(find.text('Accueil'), findsOneWidget);
  });

  testWidgets('une fenêtre ouverte se ferme d\'abord', (tester) async {
    await pumpApp(tester);
    await open(tester, 'Série');
    showDialog<void>(
      context: navigator.currentContext!,
      builder: (_) => const AlertDialog(content: Text('Fenêtre')),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Fenêtre'), findsNothing);
    expect(find.text('Série'), findsOneWidget);
  });

  testWidgets('Accueil : retour à la médiathèque, pas à « Qui regarde ? »',
      (tester) async {
    await pumpApp(tester);
    navigator.currentState!.push(MaterialPageRoute<void>(
      settings: const RouteSettings(name: LibraryScreen.routeName),
      builder: (_) => const Scaffold(body: Text('Médiathèque')),
    ));
    await tester.pumpAndSettle();
    await open(tester, 'Série');
    await open(tester, 'Saison');
    await tester.sendKeyEvent(LogicalKeyboardKey.browserHome,
        physicalKey: PhysicalKeyboardKey.browserHome, platform: 'windows');
    await tester.pumpAndSettle();
    expect(find.text('Médiathèque'), findsOneWidget);
  });
}
