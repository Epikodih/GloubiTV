// Lecture pilotée par le cœur : commandes player.command reçues par la TV
// et états publiés (POST /api/player/state), avec un faux moteur.
import 'package:design_system/design_system.dart';
import 'package:epikodi_tv/library/scan_indicator.dart';
import 'package:epikodi_tv/player/playback_state.dart';
import 'package:epikodi_tv/player/player_screen.dart';
import 'package:epikodi_tv/player/server_player.dart';
import 'package:epikodi_tv/player/subtitle_style.dart';
import 'package:epikodi_tv/remote/remote_keys.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_engine.dart';
import 'support/fake_player_link.dart';
import 'support/harness.dart';

/// Commande `load` du contrat (fixtures/events/player_command_load.json).
Map<String, dynamic> get loadCommand => Map<String, dynamic>.of(
    readFixture('events/player_command_load.json')['data']);

Map<String, dynamic> load(String uri, String title, {num start = 0}) => {
      'action': 'load',
      'now_playing': {
        'media': null,
        'title': title,
        'uri': uri,
        'queue_item_id': null,
      },
      'start_s': start,
    };

void main() {
  late FakePlayerLink link;
  late List<FakeEngine> engines;

  setUp(() {
    link = FakePlayerLink();
    engines = [];
  });

  /// Moteur du dernier lecteur ouvert.
  FakeEngine engine() => engines.last;

  late GlobalKey<NavigatorState> navigator;

  Future<void> pumpHost(WidgetTester tester,
      {Widget home = const Scaffold(body: Text('Accueil'))}) async {
    navigator = GlobalKey<NavigatorState>();
    await pumpTv(
      tester,
      home,
      navigatorKey: navigator,
      wrap: (child) => PlaybackHost(
        navigator: navigator,
        linkFactory: () => link,
        engineFactory: () {
          final e = FakeEngine();
          engines.add(e);
          return e;
        },
        child: child,
      ),
    );
    await settle(tester);
  }

  /// Envoie une commande, puis laisse le lecteur s'ouvrir : la commande est
  /// traitée après une image, la page apparaît à l'image suivante.
  Future<void> send(WidgetTester tester, Map<String, dynamic> command) async {
    link.command(command);
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
  }

  group('load', () {
    testWidgets('ouvre le lecteur sur le fichier, à la position de reprise',
        (tester) async {
      await pumpHost(tester);
      await send(tester, loadCommand);

      expect(find.byType(PlayerScreen), findsOneWidget);
      final opened = engine().opened!;
      expect(opened.uri, '/home/demo/media-demo/Films/Sintel (2010).mkv');
      expect(opened.title, 'Sintel');
      expect(opened.start, const Duration(milliseconds: 312500));
      expect(opened.headers, isEmpty);
      await unmount(tester);
    });

    testWidgets('un second load remplace le lecteur sans publier « stopped »',
        (tester) async {
      await pumpHost(tester);
      await send(tester, load('/films/a.mkv', 'A'));
      final first = engine();
      await send(tester, load('/films/b.mkv', 'B'));

      expect(find.byType(PlayerScreen), findsOneWidget);
      expect(first.disposed, isTrue);
      expect(engine().opened?.title, 'B');
      expect(link.statuses, isNot(contains('stopped')));
      await unmount(tester);
    });

    testWidgets('load sans uri : rien ne s\'ouvre', (tester) async {
      await pumpHost(tester);
      await send(tester, {
        'action': 'load',
        'now_playing': {'title': 'X', 'uri': ''},
        'start_s': 0,
      });
      expect(find.byType(PlayerScreen), findsNothing);
      expect(engines, isEmpty);
      await unmount(tester);
    });

    testWidgets("le style des sous-titres est gardé d'une lecture à l'autre",
        (tester) async {
      await pumpHost(tester);
      await send(tester, load('/films/a.mkv', 'A'));
      tester
              .widget<PlayerScreen>(find.byType(PlayerScreen))
              .onSubtitleStyleChanged!(
          const SubtitleStyle(size: SubtitleSize.extraLarge));
      await send(tester, load('/films/b.mkv', 'B'));
      expect(
          tester.widget<PlayerScreen>(find.byType(PlayerScreen)).subtitleStyle,
          const SubtitleStyle(size: SubtitleSize.extraLarge));
      await unmount(tester);
    });
  });

  group('commandes', () {
    testWidgets('lecture, pause, position, volume, décalage', (tester) async {
      await pumpHost(tester);
      await send(tester, load('/films/a.mkv', 'A'));
      engine().calls.clear();

      await send(tester, {'action': 'pause'});
      await send(tester, {'action': 'play'});
      await send(tester, {'action': 'toggle'});
      await send(tester, {'action': 'seek', 'position_s': 60});
      await send(tester, {'action': 'seek_relative', 'delta_s': -10.5});
      await send(tester, {'action': 'volume', 'level': 40, 'muted': true});
      await send(tester, {'action': 'subtitle_delay', 'delay_ms': -250});

      expect(engine().calls, [
        'pause',
        'play',
        'pause',
        'seek ${const Duration(seconds: 60)}',
        'seek ${const Duration(milliseconds: 49500)}',
        'volume 40 muet',
        'sub-delay -250',
      ]);
      await unmount(tester);
    });

    testWidgets('volume du cœur : appliqué à chaque lecteur et affiché',
        (tester) async {
      await pumpHost(tester);
      final osd = find.byKey(const ValueKey('volume-osd'));
      Future<void> state(int volume, {bool muted = false}) async {
        link.event({
          'type': 'player.state',
          'data': {'status': 'idle', 'volume': volume, 'muted': muted},
        });
        await tester.pump();
        await tester.pump();
      }

      // État reçu à la connexion : retenu, pas affiché.
      await state(60);
      expect(osd, findsNothing);

      // Nouveau média : le lecteur part au volume du cœur, pas à 100 %.
      await send(tester, load('/films/a.mkv', 'A'));
      expect(engine().calls, contains('volume 60'));
      engine().calls.clear();

      // Volume changé depuis le téléphone : appliqué et affiché.
      await send(tester, {'action': 'volume', 'level': 35, 'muted': false});
      expect(engine().calls, ['volume 35']);
      await state(35); // l'état qui suit ne rejoue rien
      expect(engine().calls, ['volume 35']);
      expect(
          find.descendant(of: osd, matching: find.text('35')), findsOneWidget);
      expect(find.bySemanticsLabel('Volume 35 %'), findsOneWidget);
      // Pas de soulignement jaune (texte hors d'un Material).
      final digits =
          tester.renderObject<RenderParagraph>(find.text('35')).text.style;
      expect(digits?.decoration, isNot(TextDecoration.underline));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(osd, findsNothing, reason: 'disparaît tout seul');

      // Son coupé (état du cœur) : appliqué et affiché.
      await state(35, muted: true);
      expect(engine().calls.last, 'volume 35 muet');
      expect(find.bySemanticsLabel('Son coupé'), findsOneWidget);

      // Média suivant : garde le son coupé.
      await send(tester, load('/films/b.mkv', 'B'));
      expect(engine().calls, contains('volume 35 muet'));
      await unmount(tester);
    });

    testWidgets('pistes audio et sous-titres choisies par identifiant',
        (tester) async {
      await pumpHost(tester);
      await send(tester, load('/films/a.mkv', 'A'));
      engine().emit((s) => s.copyWith(
            audioTracks: const [MediaTrack(id: '1'), MediaTrack(id: '2')],
            subtitleTracks: const [MediaTrack(id: '3')],
          ));
      engine().calls.clear();

      await send(tester, {'action': 'audio_track', 'id': 2});
      await send(tester, {'action': 'subtitle_track', 'id': 3});
      await send(tester, {'action': 'subtitle_track', 'id': null});
      await send(tester, {'action': 'audio_track', 'id': 9}); // inconnue

      expect(engine().calls, ['audio 2', 'subtitle 3', 'subtitle null']);
      await unmount(tester);
    });

    testWidgets('pistes choisies : reprises au média suivant', (tester) async {
      const fr1 = MediaTrack(id: '1', language: 'fre');
      const en1 = MediaTrack(id: '2', language: 'eng');
      const subFr = MediaTrack(id: '3', language: 'fre', title: 'Forcés');
      await pumpHost(tester);
      await send(tester, load('/series/e1.mkv', 'E1'));
      engine().emit((s) => s.copyWith(
            audioTracks: const [fr1, en1],
            subtitleTracks: const [subFr],
          ));
      // Choix depuis le téléphone : anglais, sous-titres coupés.
      await send(tester, {'action': 'audio_track', 'id': 2});
      await send(tester, {'action': 'subtitle_track', 'id': null});

      // Épisode suivant : autres numéros de pistes, même choix appliqué
      // dès que le fichier annonce ses pistes (sous-titres actifs par
      // défaut dans ce fichier).
      await send(tester, load('/series/e2.mkv', 'E2'));
      const en2 = MediaTrack(id: '7', language: 'ENG');
      const sub2 = MediaTrack(id: '9', language: 'fre');
      engine().emit((s) => s.copyWith(
            audioTracks: const [MediaTrack(id: '6', language: 'fre'), en2],
            audioTrack: const MediaTrack(id: '6', language: 'fre'),
            subtitleTracks: const [sub2],
            subtitleTrack: sub2,
          ));
      await tester.pump();
      expect(engine().calls, containsAllInOrder(['audio 7', 'subtitle null']));

      // Puis sous-titres français choisis : retrouvés sur le suivant.
      await send(tester, {'action': 'subtitle_track', 'id': 9});
      await send(tester, load('/series/e3.mkv', 'E3'));
      engine().emit((s) => s.copyWith(subtitleTracks: const [
            MediaTrack(id: '4', language: 'eng'),
            MediaTrack(id: '5', language: 'fre'),
          ]));
      await tester.pump();
      expect(engine().calls, contains('subtitle 5'));
      await unmount(tester);
    });

    testWidgets('musique : réduite en barre du bas, le son continue',
        (tester) async {
      await pumpHost(tester);
      await send(tester, load('/musique/a.mp3', 'Ouverture'));
      final first = engine();
      expect(find.byKey(const ValueKey('player-minimize')), findsOneWidget);

      // Retour : la page se ferme, la musique joue dans la barre.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(PlayerScreen), findsNothing);
      expect(first.disposed, isFalse, reason: 'le son continue');
      expect(find.byKey(const ValueKey('mini-player-bar')), findsOneWidget);
      expect(find.text('Ouverture'), findsOneWidget);
      expect(find.text('Accueil'), findsOneWidget);
      expect(link.statuses, isNot(contains('stopped')));
      // Barre flottante : l'écran garde son fond derrière, et reçoit sa
      // hauteur en marge du bas (son contenu s'arrête au-dessus).
      expect(MediaQuery.paddingOf(tester.element(find.text('Accueil'))).bottom,
          MiniPlayerBar.reservedHeight);
      expect(tester.getRect(find.byType(Scaffold).first).bottom, 1080);
      final bar = tester.getRect(find.byKey(const ValueKey('mini-player-bar')));
      expect(
          1080 - bar.top,
          lessThanOrEqualTo(
              MiniPlayerBar.reservedHeight + AppSpacing.overscanV));

      // Depuis le téléphone : agrandir, puis réduire à nouveau.
      link.event({
        'type': 'remote.shortcut',
        'data': {'shortcut': 'player_toggle'},
      });
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(PlayerScreen), findsOneWidget);
      expect(first.disposed, isFalse);
      link.event({
        'type': 'remote.shortcut',
        'data': {'shortcut': 'player_toggle'},
      });
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(PlayerScreen), findsNothing);
      expect(find.byKey(const ValueKey('mini-player-bar')), findsOneWidget);

      // Morceau suivant : il reste dans la barre, sans page.
      await send(tester, load('/musique/b.mp3', 'Final'));
      expect(first.disposed, isTrue);
      expect(engine().opened!.uri, '/musique/b.mp3');
      expect(find.byType(PlayerScreen), findsNothing);
      expect(find.text('Final'), findsOneWidget);

      // Lecture / pause depuis la barre.
      engine().calls.clear();
      await tester.tap(find.byKey(const ValueKey('mini-bar-toggle')));
      await tester.pump();
      expect(engine().calls, isNotEmpty);

      // Agrandir : le lecteur revient, sans relancer le morceau.
      final second = engine();
      second.opened = null;
      await tester.tap(find.byKey(const ValueKey('mini-bar-expand')));
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(PlayerScreen), findsOneWidget);
      expect(second.opened, isNull, reason: 'pas rouvert');
      expect(find.byKey(const ValueKey('mini-player-bar')), findsNothing);

      // Réduire à nouveau puis Fermer : arrêt.
      await tester.tap(find.byKey(const ValueKey('player-minimize')));
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.byKey(const ValueKey('mini-bar-close')));
      await settle(tester);
      expect(second.disposed, isTrue);
      expect(find.byKey(const ValueKey('mini-player-bar')), findsNothing);
      await unmount(tester);
    });

    testWidgets('retour aux comptes : la musique de la barre s\'arrête',
        (tester) async {
      await pumpHost(tester);
      await send(tester, load('/musique/a.mp3', 'Ouverture'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const ValueKey('mini-player-bar')), findsOneWidget);

      // Ce que fait « Qui regarde ? » en reprenant la main.
      PlaybackHost.stopOf(tester.element(find.text('Accueil')));
      await settle(tester);
      expect(find.byKey(const ValueKey('mini-player-bar')), findsNothing);
      expect(engine().disposed, isTrue);
      expect(link.statuses.last, 'stopped');
      await unmount(tester);
    });

    group('barre de musique au clavier', () {
      String? focused() => FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<FocusableCard>()
          ?.semanticLabel;

      Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await settle(tester);
      }

      /// Deux boutons l'un sous l'autre, et une musique dans la barre.
      Future<void> pumpBar(WidgetTester tester) async {
        await pumpHost(tester,
            home: Scaffold(
              body: Column(children: [
                for (final t in ['haut', 'bas'])
                  FocusableCard(
                      autofocus: t == 'haut',
                      semanticLabel: t,
                      onTap: () {},
                      child: Text(t)),
              ]),
            ));
        await send(tester, load('/musique/a.mp3', 'Ouverture'));
        await press(tester, LogicalKeyboardKey.escape);
        await tester.pump(const Duration(seconds: 1));
        expect(find.byKey(const ValueKey('mini-player-bar')), findsOneWidget);
        expect(focused(), 'haut');
      }

      testWidgets('↓ en bas de la page y va, ↑ ou Échap en revient',
          (tester) async {
        await pumpBar(tester);
        await press(tester, LogicalKeyboardKey.arrowDown);
        expect(focused(), 'bas', reason: 'd\'abord la page');
        for (final back in [
          LogicalKeyboardKey.arrowUp,
          LogicalKeyboardKey.escape,
        ]) {
          await press(tester, LogicalKeyboardKey.arrowDown);
          expect(focused(), anyOf(fr.playerPause, fr.playerPlay));
          await press(tester, LogicalKeyboardKey.arrowRight);
          expect(focused(), fr.playerNext);
          await press(tester, back);
          expect(focused(), 'bas');
        }
        await press(tester, LogicalKeyboardKey.arrowUp);
        expect(focused(), 'haut');
        await unmount(tester);
      });

      testWidgets('précédent / suivant dans la barre', (tester) async {
        await pumpBar(tester);
        link.sent.clear();
        await press(tester, LogicalKeyboardKey.keyB);
        await press(tester, LogicalKeyboardKey.arrowRight);
        await press(tester, LogicalKeyboardKey.enter);
        // Morceau suivant : même barre, le focus reste sur le bouton.
        await send(tester, load('/musique/b.mp3', 'Suite'));
        expect(find.text('Suite'), findsOneWidget);
        expect(focused(), fr.playerNext);
        await press(tester, LogicalKeyboardKey.arrowLeft);
        await press(tester, LogicalKeyboardKey.arrowLeft);
        await press(tester, LogicalKeyboardKey.enter);
        expect(link.sent, [
          {'action': 'next'},
          {'action': 'previous'},
        ]);
        await unmount(tester);
      });

      testWidgets(
          'lecteur en grand : fermer à gauche, lecture au milieu, le reste à '
          'droite', (tester) async {
        await pumpHost(tester);
        await send(tester, load('/musique/a.mp3', 'Ouverture'));
        double x(String key) =>
            tester.getCenter(find.byKey(ValueKey('player-$key'))).dx;
        final play = tester
            .getCenter(find.byWidget(FocusManager
                .instance.primaryFocus!.context!
                .findAncestorWidgetOfExactType<FocusableCard>()!))
            .dx;
        expect(play, closeTo(960, 1), reason: 'lecture bien au centre');
        final order = [x('close'), x('previous'), play, x('next')];
        order.addAll([x('tracks'), x('minimize')]);
        expect(order, [...order]..sort());

        // « Suivant » : le lecteur du média suivant garde le focus dessus.
        link.sent.clear();
        await press(tester, LogicalKeyboardKey.arrowRight);
        await press(tester, LogicalKeyboardKey.arrowRight);
        expect(focused(), fr.playerNext);
        await press(tester, LogicalKeyboardKey.enter);
        expect(link.sent, [
          {'action': 'next'},
        ]);
        await send(tester, load('/musique/b.mp3', 'Suite'));
        expect(focused(), fr.playerNext);
        // Enchaînement normal : sur lecture / pause, comme avant.
        await send(tester, load('/musique/c.mp3', 'Fin'));
        expect(focused(), anyOf(fr.playerPause, fr.playerPlay));
        await unmount(tester);
      });

      testWidgets('timeline de la barre : ↓ y va, ← / → avancent de 5 s',
          (tester) async {
        await pumpBar(tester);
        String? node() => FocusManager.instance.primaryFocus?.debugLabel;
        await press(tester, LogicalKeyboardKey.keyB);
        await press(tester, LogicalKeyboardKey.arrowDown);
        expect(node(), 'mini-bar.timeline');
        engine().calls.clear();
        await press(tester, LogicalKeyboardKey.arrowRight);
        await press(tester, LogicalKeyboardKey.arrowRight);
        await press(tester, LogicalKeyboardKey.arrowLeft);
        expect(engine().calls, [
          'seek ${const Duration(seconds: 5)}',
          'seek ${const Duration(seconds: 10)}',
          'seek ${const Duration(seconds: 5)}',
        ]);
        expect(find.byType(PlayerScreen), findsNothing);
        expect(node(), 'mini-bar.timeline');
        // ↑ : boutons, puis page. ← depuis « précédent » y va aussi.
        await press(tester, LogicalKeyboardKey.arrowUp);
        expect(node(), 'mini-bar.toggle');
        await press(tester, LogicalKeyboardKey.arrowLeft);
        expect(focused(), fr.playerPrevious);
        await press(tester, LogicalKeyboardKey.arrowLeft);
        expect(node(), 'mini-bar.timeline');
        await press(tester, LogicalKeyboardKey.arrowUp);
        await press(tester, LogicalKeyboardKey.arrowUp);
        expect(focused(), 'haut');
        // Entière : loin des coins arrondis de la barre.
        final bar =
            tester.getRect(find.byKey(const ValueKey('mini-player-bar')));
        final line =
            tester.getRect(find.byKey(const ValueKey('player-timeline')));
        expect(line.left - bar.left, greaterThan(64));
        expect(line.bottom, lessThanOrEqualTo(bar.bottom - AppSpacing.xs));
        await unmount(tester);
      });

      testWidgets('↓ du téléphone y va aussi', (tester) async {
        await pumpBar(tester);
        final remote = RemoteKeyHandler(navigator);
        for (var i = 0; i < 2; i++) {
          remote.press('down');
          await settle(tester);
        }
        expect(focused(), anyOf(fr.playerPause, fr.playerPlay));
        remote.press('up');
        await settle(tester);
        expect(focused(), 'bas');
        await unmount(tester);
      });

      testWidgets('B : y va de partout, B en revient', (tester) async {
        await pumpBar(tester);
        await press(tester, LogicalKeyboardKey.keyB);
        expect(focused(), anyOf(fr.playerPause, fr.playerPlay));
        await press(tester, LogicalKeyboardKey.keyB);
        expect(focused(), 'haut');
        await unmount(tester);
      });

      testWidgets('fermer la barre rend le focus à la page', (tester) async {
        await pumpBar(tester);
        await press(tester, LogicalKeyboardKey.keyB);
        await press(tester, LogicalKeyboardKey.arrowRight);
        await press(tester, LogicalKeyboardKey.arrowRight);
        await press(tester, LogicalKeyboardKey.arrowRight);
        expect(focused(), fr.playerClose);
        await press(tester, LogicalKeyboardKey.enter);
        expect(find.byKey(const ValueKey('mini-player-bar')), findsNothing);
        expect(focused(), 'haut');
        await unmount(tester);
      });

      testWidgets('↓ dans une fenêtre ouverte : ne va pas dans la barre',
          (tester) async {
        await pumpBar(tester);
        showDialog<void>(
          context: navigator.currentContext!,
          builder: (_) => Dialog(
              child: FocusableCard(
                  autofocus: true,
                  semanticLabel: 'fenêtre',
                  onTap: () {},
                  child: const Text('x'))),
        );
        await settle(tester);
        await press(tester, LogicalKeyboardKey.arrowDown);
        expect(focused(), 'fenêtre');
        await unmount(tester);
      });
    });

    testWidgets('vidéo : pas de bouton Réduire, Retour ferme', (tester) async {
      await pumpHost(tester);
      await send(tester, load('/films/a.mkv', 'A'));
      expect(find.byKey(const ValueKey('player-minimize')), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(engine().disposed, isTrue);
      expect(find.byKey(const ValueKey('mini-player-bar')), findsNothing);
      await unmount(tester);
    });

    testWidgets('clavier : + / -, M, N, P passent par le cœur, pas les flèches',
        (tester) async {
      await pumpHost(tester);
      await send(tester, load('/films/a.mkv', 'Film'));
      expect(find.byType(PlayerScreen), findsOneWidget);

      for (final key in [
        LogicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.equal,
        LogicalKeyboardKey.numpadSubtract,
        LogicalKeyboardKey.keyM,
        LogicalKeyboardKey.keyN,
        LogicalKeyboardKey.keyP,
      ]) {
        await tester.sendKeyEvent(key);
      }
      await tester.pump();
      expect([
        for (final c in link.sent) c['action']
      ], [
        'volume_up',
        'volume_down',
        'mute',
        'next',
        'previous',
      ]);

      // Son coupé (renvoyé par le cœur) : M le remet.
      link.command({'action': 'volume', 'level': 40, 'muted': true});
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
      expect(link.sent.last['action'], 'unmute');
      await tester.pump(const Duration(seconds: 3));
      await unmount(tester);
    });

    testWidgets(
        'clavier : musique dans la barre, Espace et + / - partout, ↑ / ↓ naviguent',
        (tester) async {
      await pumpHost(tester);
      await send(tester, load('/musique/a.mp3', 'Ouverture'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const ValueKey('mini-player-bar')), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(engine().calls.last, 'pause');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.minus);
      await tester.pump();
      expect([for (final c in link.sent) c['action']], ['volume_down'],
          reason: '↑ reste la navigation hors du lecteur');
      await unmount(tester);
    });

    testWidgets('timeline : pas de 10 s pour un film, 5 s pour une musique',
        (tester) async {
      await pumpHost(tester);
      for (final (uri, step) in [
        ('/films/a.mkv', const Duration(seconds: 10)),
        ('/musique/a.mp3', const Duration(seconds: 5)),
      ]) {
        await send(tester, load(uri, 'Média'));
        engine().calls.clear();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(engine().calls, ['seek $step'], reason: uri);
      }
      await unmount(tester);
    });

    testWidgets('clavier : sans lecture, les touches ne font rien',
        (tester) async {
      await pumpHost(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.sendKeyEvent(LogicalKeyboardKey.equal);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
      await tester.pump();
      expect(link.sent, isEmpty);
      await unmount(tester);
    });

    testWidgets('scan : progression retenue (affichée dans les sources)',
        (tester) async {
      await pumpHost(tester);
      link.event(readFixture('events/library_scan_progress.json')
          as Map<String, dynamic>);
      await settle(tester);
      expect(scanStatus.value!['processed'], 180);
      // Rien ne s'affiche hors de l'écran des sources.
      expect(find.byKey(const ValueKey('scan-running')), findsNothing);
      link.event({
        'type': 'library.updated',
        'data': {'running': false, 'finished_at': 'x'},
      });
      await settle(tester);
      expect(scanStatus.value!['running'], isFalse);
      await unmount(tester);
    });

    testWidgets('stop ferme le lecteur', (tester) async {
      await pumpHost(tester);
      await send(tester, load('/films/a.mkv', 'A'));
      await send(tester, {'action': 'stop'});
      expect(find.byType(PlayerScreen), findsNothing);
      expect(engine().disposed, isTrue);
      expect(find.text('Accueil'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('sans lecteur ouvert, les commandes sont ignorées',
        (tester) async {
      await pumpHost(tester);
      await send(tester, {'action': 'pause'});
      link.event({
        'type': 'player.state',
        'data': {'status': 'stopped'}
      });
      await tester.pump();
      expect(find.byType(PlayerScreen), findsNothing);
      expect(link.reports, isEmpty);
      await unmount(tester);
    });
  });

  group('état publié au cœur', () {
    testWidgets('changements de statut, chacun une seule fois', (tester) async {
      await pumpHost(tester);
      await send(tester, load('/films/a.mkv', 'A'));
      await send(tester, {'action': 'pause'});
      engine().emit((s) => s.copyWith(completed: true));
      engine().emit((s) => s.copyWith(position: const Duration(minutes: 10)));
      await tester.pump();

      expect(link.statuses, ['playing', 'paused', 'ended']);
      await unmount(tester);
    });

    testWidgets('position publiée toutes les 5 s pendant la lecture',
        (tester) async {
      await pumpHost(tester);
      await send(tester, load('/films/a.mkv', 'A'));
      link.reports.clear();
      engine().emit((s) => s.copyWith(position: const Duration(seconds: 1)));
      await tester.pump();
      expect(link.reports, isEmpty, reason: 'la lecture avance : rien');
      await tester.pump(const Duration(seconds: 5));

      expect(link.reports.single['status'], 'playing');
      expect(link.reports.single['position_s'], 1.0);

      await send(tester, {'action': 'pause'});
      link.reports.clear();
      await tester.pump(const Duration(seconds: 10));
      expect(link.reports, isEmpty, reason: 'en pause : rien à publier');
      await unmount(tester);
    });

    testWidgets('saut de position (reprise, avance) : publié aussitôt',
        (tester) async {
      await pumpHost(tester);
      await send(tester, load('/films/a.mkv', 'A'));
      link.reports.clear();
      // Reprise à 41:30 : le téléphone doit le savoir sans attendre 5 s.
      engine().emit((s) =>
          s.copyWith(position: const Duration(minutes: 41, seconds: 30)));
      await tester.pump();
      expect(link.reports.single['status'], 'playing');
      expect(link.reports.single['position_s'], 2490.0);

      // En pause, un recul aussi.
      await send(tester, {'action': 'pause'});
      link.reports.clear();
      engine().emit((s) => s.copyWith(position: const Duration(minutes: 40)));
      await tester.pump();
      expect(link.reports.single['position_s'], 2400.0);
      await unmount(tester);
    });

    testWidgets(
        'Retour ferme le lecteur et publie « stopped » avec la position',
        (tester) async {
      await pumpHost(tester);
      await send(tester, load('/films/a.mkv', 'A'));
      engine().emit((s) => s.copyWith(position: const Duration(seconds: 90)));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.byType(PlayerScreen), findsNothing);
      expect(engine().disposed, isTrue);
      expect(link.reports.last['status'], 'stopped');
      expect(link.reports.last['position_s'], 90.0);
      await unmount(tester);
    });

    testWidgets('le canal est fermé avec l\'app', (tester) async {
      await pumpHost(tester);
      await unmount(tester);
      expect(link.closed, isTrue);
    });
  });

  group('playerReportOf', () {
    test('même forme que fixtures/player/state_request.json', () {
      final fixture =
          readFixture('player/state_request.json') as Map<String, dynamic>;
      final report = playerReportOf(const PlaybackState(
        playing: true,
        position: Duration(milliseconds: 312500),
        duration: Duration(seconds: 888),
        audioTracks: [MediaTrack(id: '1', title: 'English', language: 'en')],
        subtitleTracks: [
          MediaTrack(id: '1', title: 'Français', language: 'fr')
        ],
        audioTrack: MediaTrack(id: '1'),
      ));
      expect(report.keys.toSet(), fixture.keys.toSet());
      expect(report['status'], 'playing');
      expect(report['position_s'], 312.5);
      expect(report['duration_s'], 888.0);
      expect(report['audio_track'], 1);
      expect(report['subtitle_track'], isNull);
      expect((report['audio_tracks'] as List).single,
          {...(fixture['audio_tracks'] as List).single, 'codec': null});
    });

    test('audiodescription signalée, pistes virtuelles ignorées', () {
      final report = playerReportOf(const PlaybackState(audioTracks: [
        MediaTrack(id: 'auto'),
        MediaTrack(
            id: '2', title: 'Audiodescription', isAudioDescription: true),
      ]));
      final tracks = report['audio_tracks'] as List;
      expect(tracks.single['id'], 2);
      expect(tracks.single['audio_description'], isTrue);
      expect(report['status'], 'loading');
      expect(report['duration_s'], isNull);
    });

    test('statuts : erreur, fin, lecture, pause, chargement', () {
      const loaded = PlaybackState(duration: Duration(seconds: 1));
      expect(playerStatusOf(loaded.copyWith(error: 'x')), 'error');
      expect(playerStatusOf(loaded.copyWith(completed: true)), 'ended');
      expect(playerStatusOf(loaded.copyWith(playing: true)), 'playing');
      expect(playerStatusOf(loaded), 'paused');
      expect(playerStatusOf(const PlaybackState()), 'loading');
    });
  });
}
