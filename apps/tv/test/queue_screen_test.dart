// File d'attente sur la TV : en cours en haut, historique au-dessus, retrait,
// et ses accès (touche L, barre de musique, lecteur).
import 'package:design_system/design_system.dart';
import 'package:epikodi_tv/api/api.dart';
import 'package:epikodi_tv/player/player_screen.dart';
import 'package:epikodi_tv/player/queue_screen.dart';
import 'package:epikodi_tv/player/server_player.dart';
import 'package:epikodi_tv/widgets/pill_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_engine.dart';
import 'support/fake_player_link.dart';
import 'support/harness.dart';

void main() {
  late FixtureBackend backend;
  late FakePlayerLink link;
  late List<FakeEngine> engines;

  /// File servie : identifiants dans l'ordre, et l'élément en cours.
  late List<int> ids;
  int? current;

  setUp(() {
    backend = FixtureBackend();
    link = FakePlayerLink();
    engines = [];
    ids = [for (var i = 1; i <= 30; i++) i];
    current = 11;
    backend.on(
        'GET',
        '/api/queue',
        (_) => (
              200,
              {
                'items': [
                  for (final (i, id) in ids.indexed)
                    {
                      'id': id,
                      'position': i,
                      'media': {
                        'id': id + 100,
                        'kind': 'track',
                        'title': 'Morceau $id',
                        'poster_url': null,
                        'duration_s': 200,
                      },
                    },
                ],
                'current_item_id': current,
                'shuffle': false,
                'repeat': 'off',
              }
            ));
    backend.on('DELETE', '/api/queue/{id}', (r) {
      ids.remove(int.parse(r.path.split('/').last));
      return (204, null);
    });
    backend.on('DELETE', '/api/queue', (_) {
      ids.clear();
      current = null;
      return (204, null);
    });
    queueApi = Api(fixtureClient(backend).http);
    addTearDown(() => queueApi = null);
  });

  Future<void> pumpHost(WidgetTester tester) async {
    final navigator = GlobalKey<NavigatorState>();
    await pumpTv(
      tester,
      Scaffold(
          body: FocusableCard(
              autofocus: true, onTap: () {}, child: const Text('Accueil'))),
      navigatorKey: navigator,
      wrap: (child) => PlaybackHost(
        navigator: navigator,
        linkFactory: () => link,
        engineFactory: () {
          engines.add(FakeEngine());
          return engines.last;
        },
        child: child,
      ),
    );
    await settle(tester);
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> play(WidgetTester tester, String uri) async {
    link.command({
      'action': 'load',
      'now_playing': {'title': 'X', 'uri': uri},
      'start_s': 0,
    });
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
  }

  Finder item(int id) => find.byKey(ValueKey('queue-item-$id'));

  /// Ligne (ou bouton « Retirer ») qui a le focus.
  Object? focusedKey() {
    final key = FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<FocusableCard>()
        ?.key;
    return key is ValueKey ? key.value : null;
  }

  testWidgets('L ouvre et ferme ; en cours en haut, historique au-dessus',
      (tester) async {
    await pumpHost(tester);
    await press(tester, LogicalKeyboardKey.keyL);
    expect(find.byType(QueueScreen), findsOneWidget);
    expect(focusedKey(), 'queue-item-11');
    expect(find.text(fr.queueCurrent), findsOneWidget);
    expect(
        find.text('${fr.queueUpNextCount(19)} · ${fr.queueHistoryCount(10)}'),
        findsOneWidget);
    final list = tester.getRect(find.byKey(const ValueKey('queue-list')));
    expect(tester.getRect(item(11)).top, closeTo(list.top, 1));

    // ↑ : l'historique, du plus récent au plus ancien, jusqu'au titre.
    for (var id = 10; id >= 1; id--) {
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(focusedKey(), 'queue-item-$id');
    }
    expect(find.text(fr.queueHistory), findsOneWidget);
    // ← : les actions, de n'importe quelle ligne.
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<PillButton>()
            ?.text,
        isIn([fr.queuePlayInOrder, fr.playShuffle, fr.queueClear]));

    await press(tester, LogicalKeyboardKey.keyL);
    expect(find.byType(QueueScreen), findsNothing);
    await unmount(tester);
  });

  testWidgets('↓ parcourt toute la suite ; Entrée lit la ligne',
      (tester) async {
    await pumpHost(tester);
    await press(tester, LogicalKeyboardKey.keyL);
    for (var id = 12; id <= 30; id++) {
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedKey(), 'queue-item-$id');
    }
    await press(tester, LogicalKeyboardKey.enter);
    expect(
        backend.last('POST', '/api/player/play')!.json, {'queue_item_id': 30});
    await unmount(tester);
  });

  testWidgets('retirer : la ligne part, le focus reste sur la suivante',
      (tester) async {
    ids = [1, 2, 3];
    current = 1;
    await pumpHost(tester);
    await press(tester, LogicalKeyboardKey.keyL);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedKey(), 'queue-remove-2');
    await press(tester, LogicalKeyboardKey.enter);
    expect(backend.calls('DELETE', '/api/queue/2'), hasLength(1));
    expect(item(2), findsNothing);
    expect(focusedKey(), 'queue-remove-3');
    await press(tester, LogicalKeyboardKey.enter);
    expect(focusedKey(), 'queue-remove-1');

    await tester.tap(find.byKey(const ValueKey('queue-clear')));
    await settle(tester);
    expect(find.text(fr.queueEmpty), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('« Lire dans l\'ordre » : sans mélange, depuis le début',
      (tester) async {
    await pumpHost(tester);
    await press(tester, LogicalKeyboardKey.keyL);
    await tester.tap(find.byKey(const ValueKey('queue-play')));
    await settle(tester);
    expect(backend.last('POST', '/api/player/command')!.json,
        {'action': 'shuffle', 'enabled': false});
    expect(
        backend.last('POST', '/api/player/play')!.json, {'queue_item_id': 1});
    await unmount(tester);
  });

  testWidgets('morceau suivant : la file se relit et le focus suit',
      (tester) async {
    await pumpHost(tester);
    await press(tester, LogicalKeyboardKey.keyL);
    current = 12;
    link.event({
      'type': 'queue.changed',
      'data': {'current_item_id': 12, 'length': 30},
    });
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(focusedKey(), 'queue-item-12');
    final list = tester.getRect(find.byKey(const ValueKey('queue-list')));
    expect(tester.getRect(item(12)).top, closeTo(list.top, 1));
    await unmount(tester);
  });

  testWidgets('musique : depuis le lecteur, elle passe dans la barre',
      (tester) async {
    await pumpHost(tester);
    await play(tester, '/musique/a.mp3');
    await tester.tap(find.byKey(const ValueKey('player-queue')));
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(QueueScreen), findsOneWidget);
    expect(find.byType(PlayerScreen), findsNothing);
    expect(find.byKey(const ValueKey('mini-player-bar')), findsOneWidget);
    expect(engines.last.disposed, isFalse);
    expect(focusedKey(), 'queue-item-11');
    // Le bouton de la barre la ferme, puis la rouvre.
    for (final open in [findsNothing, findsOneWidget]) {
      await tester.tap(find.byKey(const ValueKey('mini-bar-queue')));
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(QueueScreen), open);
    }
    await unmount(tester);
  });

  testWidgets('film : en pause pendant la file, reprend au retour',
      (tester) async {
    await pumpHost(tester);
    await play(tester, '/films/a.mkv');
    final e = engines.last
      ..emit((s) =>
          s.copyWith(playing: true, duration: const Duration(minutes: 90)));
    await tester.pump(const Duration(seconds: 10)); // contrôles masqués
    await press(tester, LogicalKeyboardKey.keyL);
    expect(find.byType(QueueScreen), findsOneWidget);
    expect(e.state.value.playing, isFalse);
    await tester.pump(const Duration(seconds: 10));
    expect(focusedKey(), 'queue-item-11', reason: 'le lecteur ne reprend rien');
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.byType(QueueScreen), findsNothing);
    expect(find.byType(PlayerScreen), findsOneWidget);
    expect(e.state.value.playing, isTrue);
    await unmount(tester);
  });

  testWidgets('sans profil ouvert : L ne fait rien', (tester) async {
    queueApi = null;
    await pumpHost(tester);
    await press(tester, LogicalKeyboardKey.keyL);
    expect(find.byType(QueueScreen), findsNothing);
    await unmount(tester);
  });
}
