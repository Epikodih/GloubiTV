// Retour sans le téléphone : clavier, télécommande et souris.
import 'package:epikodi_tv/library/library_screen.dart';
import 'package:epikodi_tv/widgets/back_navigation.dart';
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
    // Au premier écran : rien ne se passe.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Accueil'), findsOneWidget);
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
