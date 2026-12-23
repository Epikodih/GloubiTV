import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Widget host(String text, {double width = 300}) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: width,
            child: ExpandableText(
              text,
              textKey: const ValueKey('txt'),
              style: const TextStyle(fontSize: 16),
              moreLabel: 'Lire la suite',
              lessLabel: 'Réduire',
            ),
          ),
        ),
      ),
    );

void main() {
  final long = 'Une phrase assez longue pour remplir une ligne. ' * 12;

  testWidgets('long : 3 lignes, « Lire la suite » ouvre puis referme',
      (tester) async {
    await tester.pumpWidget(host(long));
    Text text() => tester.widget<Text>(find.byKey(const ValueKey('txt')));
    expect(text().maxLines, 3);
    final closed = tester.getSize(find.byKey(const ValueKey('txt'))).height;

    await tester.tap(find.text('Lire la suite'));
    await tester.pump();
    expect(text().maxLines, isNull);
    expect(tester.getSize(find.byKey(const ValueKey('txt'))).height,
        greaterThan(closed * 2));
    expect(find.text('Réduire'), findsOneWidget);

    await tester.ensureVisible(find.text('Réduire'));
    await tester.tap(find.text('Réduire'));
    await tester.pump();
    expect(text().maxLines, 3);
  });

  testWidgets('télécommande : le bouton se prend au focus, OK ouvre',
      (tester) async {
    await tester.pumpWidget(host(long));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.text('Réduire'), findsOneWidget);
  });

  testWidgets('court : pas de bouton', (tester) async {
    await tester.pumpWidget(host('Deux phrases. Courtes.'));
    expect(find.text('Lire la suite'), findsNothing);
    expect(find.text('Deux phrases. Courtes.'), findsOneWidget);
  });

  testWidgets('fermé : coupé à la fin d\'une phrase, pas au milieu',
      (tester) async {
    final text =
        List.generate(30, (i) => 'Phrase numéro $i est ici.').join(' ');
    await tester.pumpWidget(host(text));
    final shown = tester.widget<Text>(find.byKey(const ValueKey('txt'))).data!;
    expect(shown, endsWith('.'));
    expect(text.startsWith(shown), isTrue);
    expect(shown.length, lessThan(text.length));
    await tester.tap(find.text('Lire la suite'));
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const ValueKey('txt'))).data, text);
  });

  testWidgets(
      'texte complet ailleurs : le bouton prévient, le texte reste '
      'sur trois lignes', (tester) async {
    var open = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => SizedBox(
            width: 300,
            child: ExpandableText(
              long,
              textKey: const ValueKey('txt'),
              style: const TextStyle(fontSize: 16),
              moreLabel: 'Lire la suite',
              lessLabel: 'Réduire',
              open: open,
              onToggle: () => setState(() => open = !open),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Lire la suite'));
    await tester.pump();
    expect(open, isTrue);
    expect(find.text('Réduire'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('txt'))).maxLines, 3);
  });
}
