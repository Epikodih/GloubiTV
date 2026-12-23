// Touches de la télécommande -> focus de la TV (comme le clavier).
import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:epikodi_tv/accounts/create_account_screen.dart';
import 'package:epikodi_tv/api/api.dart';
import 'package:epikodi_tv/library/library_screen.dart';
import 'package:epikodi_tv/locale.dart';
import 'package:epikodi_tv/player/server_player.dart';
import 'package:epikodi_tv/remote/remote_keys.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

void main() {
  late GlobalKey<NavigatorState> nav;
  late RemoteKeyHandler remote;
  late List<String> tapped;

  /// Trois cartes en ligne, puis une quatrième en dessous.
  Future<void> pump(WidgetTester tester) async {
    nav = GlobalKey<NavigatorState>();
    remote = RemoteKeyHandler(nav);
    tapped = [];
    Widget card(String name, {bool autofocus = false}) => FocusableCard(
          autofocus: autofocus,
          onTap: () => tapped.add(name),
          semanticLabel: name,
          child: SizedBox(width: 100, height: 60, child: Text(name)),
        );
    await tester.pumpWidget(MaterialApp(
      navigatorKey: nav,
      home: Scaffold(
        body: Column(children: [
          Row(children: [card('A', autofocus: true), card('B'), card('C')]),
          const SizedBox(height: 40),
          card('D'),
        ]),
      ),
    ));
    await tester.pump();
  }

  String focused() {
    final ctx = FocusManager.instance.primaryFocus!.context!;
    return (ctx.findAncestorWidgetOfExactType<FocusableCard>()!.semanticLabel)!;
  }

  Future<void> press(WidgetTester tester, String key) async {
    remote.press(key);
    await tester.pumpAndSettle();
  }

  testWidgets('flèches : le focus se déplace', (tester) async {
    await pump(tester);
    expect(focused(), 'A');
    await press(tester, 'right');
    expect(focused(), 'B');
    await press(tester, 'right');
    expect(focused(), 'C');
    await press(tester, 'left');
    expect(focused(), 'B');
    await press(tester, 'down');
    expect(focused(), 'D');
    await press(tester, 'up');
    expect(focused(), isNot('D'));
  });

  testWidgets('rien dans cette direction : ordre de tabulation',
      (tester) async {
    await pump(tester);
    await press(tester, 'right');
    await press(tester, 'right'); // C, dernier de la ligne
    await press(tester, 'right'); // rien à droite -> suivant (D)
    expect(focused(), 'D');
  });

  testWidgets('OK active l\'élément qui a le focus', (tester) async {
    await pump(tester);
    await press(tester, 'right');
    await press(tester, 'ok');
    expect(tapped, ['B']);
  });

  testWidgets('événement du serveur {"key": ...}', (tester) async {
    await pump(tester);
    remote.handle({'key': 'right'});
    await tester.pumpAndSettle();
    expect(focused(), 'B');
    remote.handle({'shortcut': 'profile'}); // ignoré pour l'instant
    remote.handle({'key': 42});
    await tester.pumpAndSettle();
    expect(focused(), 'B');
  });

  testWidgets('Retour : écran précédent ; Accueil : premier écran',
      (tester) async {
    await pump(tester);
    nav.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('page 2'))));
    await tester.pumpAndSettle();
    nav.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('page 3'))));
    await tester.pumpAndSettle();

    await press(tester, 'back');
    expect(find.text('page 2'), findsOneWidget);

    await press(tester, 'home');
    expect(find.text('A'), findsOneWidget);
    expect(find.text('page 2'), findsNothing);
  });

  testWidgets('Accueil : retour au media center, pas aux comptes',
      (tester) async {
    await pump(tester); // premier écran (comme « Qui regarde ? »)
    nav.currentState!.push(MaterialPageRoute<void>(
        settings: const RouteSettings(name: LibraryScreen.routeName),
        builder: (_) => const Scaffold(body: Text('médiathèque'))));
    await tester.pumpAndSettle();
    nav.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('paramètres'))));
    await tester.pumpAndSettle();
    showDialog<void>(
        context: nav.currentContext!,
        builder: (_) => const AlertDialog(content: Text('fiche')));
    await tester.pumpAndSettle();

    await press(tester, 'home');
    expect(find.text('médiathèque'), findsOneWidget);
    expect(find.text('paramètres'), findsNothing);
    expect(find.text('fiche'), findsNothing);
    expect(find.text('A'), findsNothing, reason: 'pas la page des comptes');
  });

  group('création de compte (champ texte)', () {
    late FixtureBackend backend;
    late List<TextFieldInfo?> announced;
    late TextFieldWatcher watcher;

    Future<void> pumpCreate(WidgetTester tester) async {
      backend = FixtureBackend();
      announced = [];
      watcher = TextFieldWatcher(announced.add);
      addTearDown(watcher.dispose);
      nav = GlobalKey<NavigatorState>();
      remote = RemoteKeyHandler(nav, onTextFieldOk: watcher.resend);
      await pumpTv(
          tester, CreateAccountScreen(api: Api(fixtureClient(backend).http)));
      await tester.pump();
    }

    Future<void> press(WidgetTester tester, String key) async {
      remote.press(key);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('le champ « Nom » a le focus et est annoncé au téléphone',
        (tester) async {
      await pumpCreate(tester);
      expect(focusedEditable(), isNotNull);
      final field = announced.whereType<TextFieldInfo>().last;
      expect(field.label, fr.name);
      expect(field.value, '');
      expect(field.maxLength, 20);
      expect(field.number, isFalse);
      expect(field.toJson()['active'], isTrue);
    });

    testWidgets('les flèches sortent du champ texte et y reviennent',
        (tester) async {
      await pumpCreate(tester);
      await press(tester, 'down');
      expect(focusedEditable(), isNull, reason: 'sorti du champ');
      expect(announced.last, isNull, reason: 'le téléphone ferme son clavier');

      // Tous les éléments de la page sont atteignables aux flèches
      // (exploration depuis le champ Nom, dans les 4 directions). Par nom :
      // certains boutons sont reconstruits (nouveau FocusNode) en route.
      String name(FocusNode n) =>
          n.context
              ?.findAncestorWidgetOfExactType<FocusableCard>()
              ?.semanticLabel ??
          (n.context?.findAncestorWidgetOfExactType<TextField>() != null
              ? 'champ'
              : describeIdentity(n));
      Iterable<FocusNode> nodes() =>
          FocusManager.instance.primaryFocus!.nearestScope!.traversalDescendants
              .where((n) => n.canRequestFocus && !n.skipTraversal);

      /// Place le focus sur [node] et oublie l'historique des flèches (sinon
      /// la flèche opposée à la précédente « revient en arrière »).
      Future<void> focusOn(WidgetTester tester, FocusNode node) async {
        node.requestFocus();
        await tester.pump();
        FocusTraversalGroup.maybeOf(node.context!)
            ?.invalidateScopeData(node.nearestScope!);
      }

      final all = nodes().map(name).toSet();
      final reached = <String>{};
      final todo = [name(FocusManager.instance.primaryFocus!)];
      while (todo.isNotEmpty) {
        final from = todo.removeLast();
        if (!reached.add(from)) continue;
        for (final dir in ['up', 'down', 'left', 'right']) {
          await focusOn(tester, nodes().firstWhere((n) => name(n) == from));
          await press(tester, dir);
          todo.add(name(FocusManager.instance.primaryFocus!));
        }
      }
      expect(all.difference(reached), isEmpty,
          reason: 'éléments impossibles à atteindre aux flèches');
      expect(reached.length, greaterThan(5));

      // Depuis « Créer le compte », on remonte jusqu'au champ Nom.
      await focusOn(
          tester, nodes().firstWhere((n) => name(n) == fr.createAccountButton));
      for (var i = 0; i < 20 && focusedEditable() == null; i++) {
        await press(tester, 'up');
      }
      expect(focusedEditable(), isNotNull, reason: 'retour au champ Nom');
    });

    testWidgets('texte tapé sur le téléphone : écrit dans le champ',
        (tester) async {
      await pumpCreate(tester);
      remote.handle({'text': 'Léa', 'done': false});
      await tester.pump();
      expect(find.text('Léa'), findsOneWidget);
      expect(focusedEditable(), isNotNull, reason: 'pas encore validé');

      // Longueur max du champ respectée.
      remote.typeText('x' * 40);
      await tester.pump();
      expect(focusedEditable()!.widget.controller.text.length, 20);
    });

    testWidgets('texte validé : le focus passe à la suite', (tester) async {
      await pumpCreate(tester);
      remote.handle({'text': 'Tom', 'done': true});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Tom'), findsOneWidget);
      expect(focusedEditable(), isNull);
      // L'élément juste en dessous du champ, pas le haut de la page.
      final card = FocusManager.instance.primaryFocus!.context!
          .findAncestorWidgetOfExactType<FocusableCard>();
      expect(card?.semanticLabel, fr.decreaseAge);
    });

    testWidgets('valider deux fois de suite ne ramène jamais en haut',
        (tester) async {
      await pumpCreate(tester);
      remote.typeText('Tom', done: true);
      await tester.pump();
      await press(tester, 'up'); // retour sur le champ
      expect(focusedEditable(), isNotNull);
      remote.typeText('Tomy', done: true);
      await tester.pump();
      final card = FocusManager.instance.primaryFocus!.context!
          .findAncestorWidgetOfExactType<FocusableCard>();
      expect(card?.semanticLabel, fr.decreaseAge);
      expect(find.text('Tomy'), findsOneWidget);
    });

    testWidgets('OK sur le champ : clavier redemandé au téléphone',
        (tester) async {
      await pumpCreate(tester);
      final before = announced.length;
      await press(tester, 'ok');
      expect(announced.length, before + 1);
      expect(announced.last!.label, fr.name);
    });
  });

  group('RemoteKeyListener (WebSocket du cœur)', () {
    testWidgets('événement input : la touche déplace le focus', (tester) async {
      final link = FakeLink();
      nav = GlobalKey<NavigatorState>();
      tapped = [];
      Widget card(String name, {bool autofocus = false}) => FocusableCard(
            autofocus: autofocus,
            onTap: () => tapped.add(name),
            semanticLabel: name,
            child: SizedBox(width: 100, height: 60, child: Text(name)),
          );
      await tester.pumpWidget(MaterialApp(
        navigatorKey: nav,
        builder: (context, child) => RemoteKeyListener(
          baseUrl: 'http://tv.test',
          navigator: nav,
          createLink: () => link,
          child: child!,
        ),
        home: Scaffold(
          body: Row(children: [card('A', autofocus: true), card('B')]),
        ),
      ));
      await tester.pump();
      expect(focused(), 'A');

      link.emit({
        'type': 'input',
        'data': {'key': 'right'}
      });
      await tester.pumpAndSettle();
      expect(focused(), 'B');

      link.emit({
        'type': 'input',
        'data': {'key': 'ok'}
      });
      await tester.pumpAndSettle();
      expect(tapped, ['B']);

      // Autres événements du cœur (lecteur, file…) : ignorés.
      link.emit({
        'type': 'player.state',
        'data': {'key': 'left'}
      });
      await tester.pumpAndSettle();
      expect(focused(), 'B');

      await tester.pumpWidget(const SizedBox());
      expect(link.closed, isTrue, reason: 'connexion fermée avec l\'app');
    });

    testWidgets('clavier : Z Q S D déplacent le focus, pas dans un champ',
        (tester) async {
      final link = FakeLink();
      nav = GlobalKey<NavigatorState>();
      final field = TextEditingController();
      addTearDown(field.dispose);
      Widget card(String name, {bool autofocus = false}) => FocusableCard(
            autofocus: autofocus,
            onTap: () {},
            semanticLabel: name,
            child: SizedBox(width: 100, height: 60, child: Text(name)),
          );
      await tester.pumpWidget(MaterialApp(
        navigatorKey: nav,
        builder: (context, child) => RemoteKeyListener(
          baseUrl: 'http://tv.test',
          navigator: nav,
          createLink: () => link,
          child: child!,
        ),
        home: Scaffold(
          body: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [card('A', autofocus: true), card('B')]),
            const SizedBox(height: 40),
            card('C'),
            SizedBox(
                width: 200,
                child:
                    TextField(key: const ValueKey('champ'), controller: field)),
          ]),
        ),
      ));
      await tester.pump();
      expect(focused(), 'A');
      await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
      await tester.pumpAndSettle();
      expect(focused(), 'B');
      await tester.sendKeyEvent(LogicalKeyboardKey.keyQ);
      await tester.pumpAndSettle();
      expect(focused(), 'A');
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.pumpAndSettle();
      expect(focused(), 'C');
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.pumpAndSettle();
      expect(focused(), isNot('C'));

      // Dans un champ texte, les lettres s'écrivent.
      await tester.tap(find.byKey(const ValueKey('champ')));
      await tester.pump();
      await tester.enterText(find.byKey(const ValueKey('champ')), 'zqsd');
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.pumpAndSettle();
      expect(focusedEditable(), isNotNull, reason: 'le focus reste au champ');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('remote.text et remote.shortcut : texte tapé et langue',
        (tester) async {
      final before = appLocale.value;
      addTearDown(() => appLocale.value = before);
      final link = FakeLink();
      final backend = FixtureBackend();
      nav = GlobalKey<NavigatorState>();
      await pumpTv(
          tester,
          RemoteKeyListener(
            baseUrl: 'http://tv.test',
            navigator: nav,
            createLink: () => link,
            child: CreateAccountScreen(api: Api(fixtureClient(backend).http)),
          ));
      await tester.pump();
      expect(focusedEditable(), isNotNull, reason: 'champ Nom');

      link.emit({
        'type': 'remote.text',
        'data': {'text': 'Léa', 'done': false}
      });
      await tester.pump();
      expect(find.text('Léa'), findsOneWidget);

      link.emit({
        'type': 'remote.shortcut',
        'data': {'shortcut': 'language', 'language': 'en'}
      });
      await tester.pump();
      expect(appLocale.value, const Locale('en'));
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('langue changée sur la TV : annoncée au téléphone par le cœur',
      (tester) async {
    final before = appLocale.value;
    addTearDown(() => appLocale.value = before);
    final link = FakeLink();
    final backend = FixtureBackend();
    await tester.pumpWidget(MaterialApp(
      home: RemoteKeyListener(
        baseUrl: 'http://tv.test',
        navigator: GlobalKey<NavigatorState>(),
        createLink: () => link,
        createClient: () => fixtureClient(backend),
        child: const SizedBox(),
      ),
    ));
    appLocale.value = const Locale('fr');
    await tester.pump();
    backend.requests.clear();

    // Bouton FR / EN de la TV (ou compte choisi) : le cœur relaie.
    appLocale.value = const Locale('en');
    await tester.pump();
    expect(backend.calls('POST', '/api/remote/shortcut').single.json,
        {'shortcut': 'language', 'language': 'en'});

    // Langue venue du téléphone : appliquée, mais pas renvoyée.
    link.emit({
      'type': 'remote.shortcut',
      'data': {'shortcut': 'language', 'language': 'fr'}
    });
    await tester.pump();
    expect(appLocale.value, const Locale('fr'));
    expect(backend.calls('POST', '/api/remote/shortcut'), hasLength(1));

    // La TV rechange ensuite : annoncée de nouveau.
    appLocale.value = const Locale('en');
    await tester.pump();
    expect(backend.calls('POST', '/api/remote/shortcut'), hasLength(2));
    await tester.pumpWidget(const SizedBox());
  });

  test('raccourci langue : la TV passe en anglais puis en français', () {
    final before = appLocale.value;
    addTearDown(() => appLocale.value = before);
    final handler = RemoteKeyHandler(GlobalKey<NavigatorState>());

    handler.handle({'shortcut': 'language', 'language': 'en'});
    expect(appLocale.value, const Locale('en'));
    handler.handle({'shortcut': 'language', 'language': 'fr'});
    expect(appLocale.value, const Locale('fr'));

    // Langue inconnue ou absente : rien ne change.
    handler.handle({'shortcut': 'language', 'language': 'de'});
    handler.handle({'shortcut': 'language'});
    expect(appLocale.value, const Locale('fr'));
  });
}

/// Faux WebSocket du cœur : le test pousse lui-même les événements.
class FakeLink implements PlayerLink {
  final _events = StreamController<Map<String, dynamic>>.broadcast();
  bool closed = false;

  void emit(Map<String, dynamic> event) => _events.add(event);

  @override
  Stream<Map<String, dynamic>> get events => _events.stream;

  @override
  Future<void> report(Map<String, dynamic> state) async {}

  @override
  Future<void> send(Map<String, dynamic> command) async {}

  @override
  void close() {
    closed = true;
    _events.close();
  }
}
