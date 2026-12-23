// Tests de l'écran de lecture avec un faux moteur (sans libmpv).
import 'package:epikodi_tv/player/playback_state.dart';
import 'package:epikodi_tv/player/player_screen.dart';
import 'package:epikodi_tv/player/time_format.dart';
import 'package:epikodi_tv/widgets/idle_cursor.dart';
import 'package:epikodi_tv/widgets/quit_corner_button.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_engine.dart';
import 'support/harness.dart';

const _source =
    PlaybackSource(uri: 'http://tv.test/stream', title: 'Big Buck Bunny');
const _hide = Duration(seconds: 5);

String? get _focusedLabel => FocusManager.instance.primaryFocus?.debugLabel;

void main() {
  group('formatPlaybackTime', () {
    test('minutes et secondes, heures si besoin', () {
      expect(formatPlaybackTime(Duration.zero), '0:00');
      expect(
          formatPlaybackTime(const Duration(minutes: 5, seconds: 3)), '5:03');
      expect(
          formatPlaybackTime(const Duration(hours: 1, minutes: 5, seconds: 3)),
          '1:05:03');
      expect(formatPlaybackTime(const Duration(seconds: -4)), '0:00');
    });
  });

  group('PlayerScreen', () {
    late FakeEngine engine;
    setUp(() => engine = FakeEngine());

    Future<void> pumpPlayer(WidgetTester tester) async {
      await pumpTv(tester, PlayerScreen(engine: engine, source: _source));
      await tester.pump();
    }

    testWidgets('ouvre la source, affiche le titre et donne le focus à Pause',
        (tester) async {
      await pumpPlayer(tester);
      expect(engine.opened?.uri, _source.uri);
      expect(find.text('Big Buck Bunny'), findsOneWidget);
      expect(semanticsLabel(fr.playerPause), findsOneWidget);
      expect(_focusedLabel, 'player.play');
      await unmount(tester);
      expect(engine.disposed, isTrue, reason: 'moteur libéré à la fermeture');
    });

    testWidgets(
        'Entrée sur le bouton met en pause, état écrit en toutes lettres',
        (tester) async {
      await pumpPlayer(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(engine.calls, contains('pause'));
      expect(find.text(fr.playerPaused), findsOneWidget);
      expect(semanticsLabel(fr.playerPlay), findsOneWidget);
      await unmount(tester);
    });

    testWidgets(
        'piste audio non prise en charge : message passager, '
        'la lecture continue', (tester) async {
      await pumpPlayer(tester);
      engine.emit((s) => s.copyWith(
          playing: true,
          notice: const PlaybackNotice.audioUnsupported('truehd')));
      await tester.pump();
      expect(find.byKey(const ValueKey('player-notice')), findsOneWidget);
      expect(find.text(fr.playerAudioUnsupported('TRUEHD')), findsOneWidget);
      expect(find.textContaining(fr.playerError('').trim()), findsNothing);
      await tester.pump(const Duration(seconds: 6));
      expect(find.byKey(const ValueKey('player-notice')), findsNothing);
      await unmount(tester);
    });

    testWidgets('les contrôles se masquent pendant la lecture, pas en pause',
        (tester) async {
      await pumpPlayer(tester);
      await tester.pump(_hide);
      await tester.pump();
      expect(find.text('Big Buck Bunny'), findsNothing);

      // En pause : ils réapparaissent et restent.
      await engine.pause();
      await tester.pump();
      await tester.pump(_hide * 2);
      expect(find.text('Big Buck Bunny'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('contrôles masqués : ← / → avancent sans les afficher',
        (tester) async {
      await pumpPlayer(tester);
      await tester.pump(_hide);
      await tester.pump();
      final bar = find.byKey(const ValueKey('player-seek-bar'));
      expect(bar, findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      const step = PlayerScreen.videoTimelineStep;
      expect(engine.calls.where((c) => c.startsWith('seek')),
          ['seek $step', 'seek ${step * 2}', 'seek $step']);
      expect(find.text('Big Buck Bunny'), findsNothing);
      expect(_focusedLabel, isNot('player.play'));
      // Seul repère : une barre fine, qui s'efface.
      expect(bar, findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(bar, findsNothing);

      // ↓ (ou ↑) affiche les contrôles.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(find.text('Big Buck Bunny'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('contrôles masqués : Entrée bascule lecture / pause',
        (tester) async {
      await pumpPlayer(tester);
      await tester.pump(_hide);
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(engine.calls.last, 'pause');
      await unmount(tester);
    });

    testWidgets('les flèches déplacent le focus entre les boutons',
        (tester) async {
      await pumpPlayer(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(_focusedLabel, isNot('player.play'));
      expect(engine.calls.where((c) => c.startsWith('seek')), isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(engine.calls, contains('seek ${PlayerScreen.forwardStep}'));
      await unmount(tester);
    });

    testWidgets('timeline : ← / → avancent seulement quand elle a le focus',
        (tester) async {
      await pumpPlayer(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(_focusedLabel, 'player.timeline');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(engine.calls.where((c) => c.startsWith('seek')), [
        'seek ${PlayerScreen.videoTimelineStep}',
        'seek ${PlayerScreen.videoTimelineStep * 2}',
        'seek ${PlayerScreen.videoTimelineStep}',
      ]);
      expect(_focusedLabel, 'player.timeline', reason: 'le focus reste');

      // ↓ : retour aux boutons.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(_focusedLabel, 'player.play');
      await unmount(tester);
    });

    testWidgets('↑ sur la timeline : masque tout de suite, même en pause',
        (tester) async {
      cursorHidden.value = false;
      addTearDown(() => cursorHidden.value = false);
      await pumpPlayer(tester);
      await engine.pause();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(_focusedLabel, 'player.timeline');

      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(find.text('Big Buck Bunny'), findsNothing);
      expect(cursorHidden.value, isTrue, reason: 'la souris aussi');
      // Touche gardée enfoncée : les contrôles ne clignotent pas.
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(find.text('Big Buck Bunny'), findsNothing);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowUp);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      await tester.pump();
      expect(find.text('Big Buck Bunny'), findsOneWidget);
      expect(_focusedLabel, 'player.play');
      await unmount(tester);
    });

    testWidgets('icône « Quitter » masquée avec les contrôles, rendue ensuite',
        (tester) async {
      await pumpTv(tester, PlayerScreen(engine: engine, source: _source),
          wrap: (child) => QuitCornerOverlay(child: child));
      await tester.pump();
      final quit = find.byKey(const ValueKey('quit-corner'));
      expect(quit, findsOneWidget);
      await tester.pump(_hide);
      await tester.pump();
      expect(quit, findsNothing, reason: 'rien sur l\'image');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(quit, findsOneWidget);
      await tester.pump(_hide);
      await tester.pump();
      await unmount(tester);
      expect(quitCornerVisible.value, isTrue, reason: 'lecteur fermé');
    });

    testWidgets('Espace : lecture / pause, quel que soit le bouton choisi',
        (tester) async {
      await pumpPlayer(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(engine.calls.last, 'pause');
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(engine.calls.last, 'play');
      await unmount(tester);
    });

    testWidgets('Retour ferme le lecteur', (tester) async {
      await pumpTv(tester, const Text('médiathèque'));
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.push(MaterialPageRoute<void>(
          builder: (_) => PlayerScreen(engine: engine, source: _source)));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(PlayerScreen), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(PlayerScreen), findsNothing);
      expect(engine.disposed, isTrue);
      await unmount(tester);
    });

    testWidgets('souris : la bouger réaffiche les contrôles, Quitter ferme',
        (tester) async {
      await pumpTv(tester, const Text('médiathèque'));
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.push(MaterialPageRoute<void>(
          builder: (_) => PlayerScreen(engine: engine, source: _source)));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(_hide);
      await tester.pump();
      expect(find.text('Big Buck Bunny'), findsNothing, reason: 'masqués');

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(10, 10));
      await mouse.moveTo(const Offset(400, 300));
      await tester.pump();
      expect(find.text('Big Buck Bunny'), findsOneWidget);
      expect(find.byKey(const ValueKey('player-close')), findsOneWidget);

      // Contrôles centrés : le titre au milieu de l'écran.
      final screen = tester.getRect(find.byType(PlayerScreen));
      expect(
          (tester.getCenter(find.text('Big Buck Bunny')).dx - screen.center.dx)
              .abs(),
          lessThan(2));

      await tester.tap(find.byKey(const ValueKey('player-close')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(PlayerScreen), findsNothing);
      await mouse.removePointer();
      await unmount(tester);
    });

    testWidgets("erreur : message annoncé et contrôles visibles",
        (tester) async {
      await pumpPlayer(tester);
      engine
          .emit((s) => s.copyWith(playing: false, error: 'fichier illisible'));
      await tester.pump();
      await tester.pump(_hide);
      expect(find.text(fr.playerError('fichier illisible')), findsOneWidget);
      expect(find.text('Big Buck Bunny'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('animations désactivées : chargement sans roue qui tourne',
        (tester) async {
      await pumpPlayer(tester);
      engine.emit((s) => s.copyWith(buffering: true));
      await tester.pump();
      expect(find.text(fr.playerLoading), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await unmount(tester);
    });

    testWidgets('position lue par le lecteur d\'écran', (tester) async {
      await pumpPlayer(tester);
      engine.emit((s) => s.copyWith(position: const Duration(minutes: 2)));
      await tester.pump();
      final node =
          tester.widget<Semantics>(semanticsLabel(fr.playerPositionLabel));
      expect(node.properties.value, fr.playerPosition('2:00', '10:00'));
      await unmount(tester);
    });

    testWidgets('fenêtre minimale : pas de débordement', (tester) async {
      await pumpTv(tester, PlayerScreen(engine: engine, source: _source),
          size: const Size(960, 540));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });
  });
}
