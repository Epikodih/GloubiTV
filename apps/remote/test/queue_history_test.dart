// File d'attente comme sur l'iPhone (morceau en cours en haut, historique
// au-dessus) et « Lire » quand des éléments attendent.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'extra_test.dart' show serveMovie;
import 'library_playback_test.dart'
    show openLibrary, openTab, serveLibrary, tapMedia;
import 'support/harness.dart';

Map<String, dynamic> item(int id, String title) => {
      'id': id,
      'position': id,
      'manual': id > 4,
      'media': {'id': 100 + id, 'kind': 'track', 'title': title},
    };

/// File de 6 morceaux, le 4e en cours : 3 dans l'historique, 2 à suivre.
Map<String, dynamic> queue({Object? current = 4}) => {
      'items': [for (var i = 1; i <= 6; i++) item(i, 'Morceau $i')],
      'current_item_id': current,
      'shuffle': false,
      'repeat': 'off',
    };

void main() {
  testWidgets('file : en cours en haut, historique au-dessus, à suivre dessous',
      (tester) async {
    final world = TestWorld(saved: savedPairing());
    world.backend.on('GET', '/api/queue', (_) => (200, queue()));
    await pumpRemote(tester, world);
    await tester.tap(find.byKey(const ValueKey('queue-bar')));
    await settle(tester);

    final list = tester.getRect(find.byKey(const ValueKey('queue-list')));
    final now = tester.getRect(find.byKey(const ValueKey('queue-4')));
    expect(now.top, closeTo(list.top, 1),
        reason: 'le morceau en cours en haut');
    expect(find.text(fr.queueUpNext), findsOneWidget);
    expect(find.byKey(const ValueKey('queue-5')), findsOneWidget);
    // L'historique est au-dessus, hors de vue : on remonte pour le voir.
    expect(find.text(fr.queueHistory), findsNothing);
    await tester.drag(
        find.byKey(const ValueKey('queue-list')), const Offset(0, 600));
    await settle(tester);
    expect(find.text(fr.queueHistory), findsOneWidget);
    final h3 = tester.getRect(find.byKey(const ValueKey('queue-3')));
    final h1 = tester.getRect(find.byKey(const ValueKey('queue-1')));
    expect(h1.top, lessThan(h3.top), reason: 'dans l\'ordre de lecture');
    expect(
        h3.bottom,
        lessThanOrEqualTo(
            tester.getRect(find.byKey(const ValueKey('queue-4'))).top + 1));
    // Déjà lus : en retrait.
    expect(
        find.ancestor(
            of: find.byKey(const ValueKey('queue-3')),
            matching: find.byType(Opacity)),
        findsOneWidget);
    await unmount(tester);
  });

  group('« Lire » avec une file', () {
    Future<TestWorld> openFilmWithQueue(WidgetTester tester,
        {Map<String, dynamic>? q}) async {
      final world = TestWorld(saved: savedPairing());
      serveMovie(world.backend);
      world.backend.on('GET', '/api/queue', (_) => (200, q ?? queue()));
      await pumpRemote(tester, world);
      await openLibrary(tester);
      await openTab(tester, 'movies');
      await tapMedia(tester, 40);
      await tester.tap(find.byKey(const ValueKey('action-play')));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      return world;
    }

    testWidgets('« Lire maintenant » vide la suite de la file', (tester) async {
      final world = await openFilmWithQueue(tester);
      expect(find.text(fr.playChoiceBody(2)), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('play-choice-now')));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(world.backend.last('POST', '/api/player/play')!.json,
          containsPair('replace_queue', true));
      expect(world.backend.last('POST', '/api/player/play')!.json,
          containsPair('media_id', 40));
      await unmount(tester);
    });

    testWidgets('« Lire ensuite » et « à la fin » : dans la file',
        (tester) async {
      final world = await openFilmWithQueue(tester);
      await tester.tap(find.byKey(const ValueKey('play-choice-next')));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(world.backend.last('POST', '/api/queue')!.json, {
        'media_ids': [40],
        'mode': 'next'
      });

      await tester.tap(find.byKey(const ValueKey('action-play')));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      await tester.tap(find.byKey(const ValueKey('play-choice-last')));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(world.backend.last('POST', '/api/queue')!.json, {
        'media_ids': [40],
        'mode': 'append'
      });
      expect(world.backend.calls('POST', '/api/player/play'), isEmpty);
      await unmount(tester);
    });

    testWidgets('Annuler : rien n\'est envoyé', (tester) async {
      final world = await openFilmWithQueue(tester);
      await tester.tap(find.byKey(const ValueKey('play-choice-cancel')));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(find.byKey(const ValueKey('play-choice')), findsNothing);
      expect(world.backend.calls('POST', '/api/player/play'), isEmpty);
      expect(world.backend.calls('POST', '/api/queue'), isEmpty);
      await unmount(tester);
    });

    testWidgets('suite d\'album entrée toute seule : lu sans demander',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      serveLibrary(world.backend);
      var manual = true;
      world.backend.on('GET', '/api/queue', (_) {
        final q = queue();
        for (final i in q['items'] as List) {
          (i as Map)['manual'] = manual;
        }
        return (200, q);
      });
      await pumpRemote(tester, world);
      await openLibrary(tester);
      await openTab(tester, 'series');
      await tapMedia(tester, 10);
      await tapMedia(tester, 11);
      Future<void> play() async {
        await tester.tap(find.byKey(const ValueKey('action-play')).last);
        await tester.pumpAndSettle(const Duration(milliseconds: 50));
      }

      await play();
      expect(find.byKey(const ValueKey('play-choice')), findsOneWidget,
          reason: 'ajoutés exprès');
      await tester.tap(find.byKey(const ValueKey('play-choice-cancel')));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      manual = false;
      await play();
      expect(find.byKey(const ValueKey('play-choice')), findsNothing);
      expect(world.backend.last('POST', '/api/player/play')!.json,
          containsPair('media_id', 11));
      await unmount(tester);
    });

    testWidgets('rien n\'attend après le morceau en cours : lu directement',
        (tester) async {
      final world = await openFilmWithQueue(tester, q: queue(current: 6));
      expect(find.byKey(const ValueKey('play-choice')), findsNothing);
      final body = world.backend.last('POST', '/api/player/play')!.json;
      expect(body, containsPair('media_id', 40));
      expect((body as Map).containsKey('replace_queue'), isFalse);
      await unmount(tester);
    });
  });
}
