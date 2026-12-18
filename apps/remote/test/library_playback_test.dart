// Médiathèque et lecture sur le téléphone, avec le WebSocket du cœur simulé
// (FakeRemoteEvents) et le faux serveur à fixtures : aucun cœur ni réseau.
import 'package:clock/clock.dart';
import 'package:epikodi_remote/features/browse/library_api.dart';
import 'package:epikodi_remote/features/browse/media_card.dart';
import 'package:epikodi_remote/features/browse/media_page.dart' show MediaPage;
import 'package:epikodi_remote/features/browse/media_tile.dart'
    show SectionTitle;
import 'package:epikodi_remote/features/playback/playback_controller.dart';
import 'package:epikodi_remote/features/playback/player_screen.dart';
import 'package:epikodi_client/epikodi_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

/// `player.state` de la fixture, avec quelques champs changés.
Map<String, dynamic> playerState({
  String status = 'playing',
  double position = 312.5,
  String? title,
  String kind = 'movie',
}) {
  final s = Map<String, dynamic>.of(
      readFixture('player/state.json') as Map<String, dynamic>);
  s['status'] = status;
  s['position_s'] = position;
  final now = Map<String, dynamic>.of(s['now_playing'] as Map<String, dynamic>);
  final media = Map<String, dynamic>.of(now['media'] as Map<String, dynamic>);
  media['kind'] = kind;
  if (title != null) {
    now['title'] = title;
    media['title'] = title;
  }
  now['media'] = media;
  s['now_playing'] = now;
  return s;
}

Map<String, dynamic> media(int id, String kind, String title,
        {int? parent, int? number, String status = 'available'}) =>
    {
      'id': id,
      'parent_id': parent,
      'kind': kind,
      'title': title,
      'year': 2020,
      'poster_url': null,
      'duration_s': kind == 'episode' ? 1440 : null,
      'sort_number': number,
      'age_rating': 0,
      'genres': <String>[],
      'match_status': 'auto',
      'status': status,
    };

/// Une série (10) → saison 1 (11) → deux épisodes (12, 13) ; un artiste (20)
/// → un album (21) et un morceau seul (23) ; l'album → un morceau (22).
void serveLibrary(FixtureBackend backend) {
  final children = <String, List<Map<String, dynamic>>>{
    '10': [media(11, 'season', 'Saison 1', parent: 10, number: 1)],
    '11': [
      media(12, 'episode', 'Le début', parent: 11, number: 1),
      media(13, 'episode', 'La suite', parent: 11, number: 2),
    ],
    '20': [
      media(21, 'album', 'Premier album', parent: 20),
      media(23, 'track', 'Morceau seul', parent: 20),
    ],
    '21': [media(22, 'track', 'Ouverture', parent: 21, number: 1)],
  };
  final top = {
    'series': [media(10, 'series', 'Ma série')],
    'artist,album,track': [
      media(20, 'artist', 'Artiste Démo'),
      media(30, 'track', 'Single sans album'),
    ],
  };
  final all = [
    for (final l in [...children.values, ...top.values]) ...l,
  ];
  backend.on('GET', '/api/media', (r) {
    final parent = r.query['parent_id'];
    final kind = r.query['kind'];
    // Comme le cœur : avec plusieurs types et sans top_level, tout le
    // contenu (albums et morceaux des artistes compris) remonte.
    final flat = [
      for (final m in all)
        if (kind != null && kind.split(',').contains(m['kind'])) m,
    ];
    final items = r.query['list'] == 'favorites'
        ? [
            all.firstWhere((m) => m['id'] == 21),
            all.firstWhere((m) => m['id'] == 10)
          ]
        : parent != null
            ? children[parent] ?? const []
            : kind == 'artist,album,track' && r.query['top_level'] != 'true'
                ? flat
                : top[kind] ?? const [];
    return (
      200,
      {'items': items, 'total': items.length, 'limit': 500, 'offset': 0}
    );
  });
  backend.on('GET', '/api/media/{id}', (r) {
    final id = int.parse(r.path.split('/').last);
    final m = all.firstWhere((m) => m['id'] == id,
        orElse: () => media(id, 'movie', 'Film $id'));
    final ancestors = <Map<String, dynamic>>[];
    var p = m['parent_id'];
    while (p != null) {
      final a = all.firstWhere((x) => x['id'] == p);
      ancestors.add(a);
      p = a['parent_id'];
    }
    return (
      200,
      {
        ...m,
        'overview': null,
        'in_favorites': false,
        'in_watchlist': false,
        'ancestors': ancestors,
        'children_count': children['$id']?.length ?? 0,
        'progress': null,
        'is_watched': false,
      }
    );
  });
  backend.on(
      'GET',
      '/api/home',
      (_) => (
            200,
            {
              'continue_watching': [
                {
                  'media': media(12, 'episode', 'Le début', parent: 11),
                  'progress': {'position_s': 60, 'is_watched': false},
                }
              ],
              'recently_added': [media(10, 'series', 'Ma série')],
            }
          ));
}

Future<void> openLibrary(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('tab-library')));
  await settle(tester);
}

Future<void> openTab(WidgetTester tester, String tab) async {
  // Barre des catégories : on la fait glisser jusqu'à l'onglet.
  await tester.dragUntilVisible(
    find.byKey(ValueKey('tab-$tab')),
    find
        .descendant(
            of: find.byKey(const ValueKey('library-categories')),
            matching: find.byType(Scrollable))
        .first,
    const Offset(-150, 0),
  );
  await tester.ensureVisible(find.byKey(ValueKey('tab-$tab')));
  await tester.pumpAndSettle(const Duration(milliseconds: 50));
  await tester.tap(find.byKey(ValueKey('tab-$tab')));
  await tester.pumpAndSettle(const Duration(milliseconds: 50));
  await settle(tester);
}

Future<void> tapMedia(WidgetTester tester, int id) async {
  await tester.tap(find.byKey(ValueKey('media-$id')));
  await tester.pumpAndSettle(const Duration(milliseconds: 50));
  await settle(tester);
}

void main() {
  group('état de lecture (logique)', () {
    test('la position avance entre deux messages, et se recale', () {
      final api = LibraryApi(EpikodiClient(baseUrl: 'http://tv.test'));
      final playback = PlaybackController(api);
      final t0 = DateTime.utc(2026, 12, 5, 20);
      withClock(Clock.fixed(t0), () => playback.apply(playerState()));

      expect(playback.positionAt(t0), 312.5);
      expect(playback.positionAt(t0.add(const Duration(seconds: 3))), 315.5);
      // Jamais au-delà de la durée (888 s).
      expect(playback.positionAt(t0.add(const Duration(hours: 1))), 888);

      // Nouveau message du cœur : on repart de sa position.
      withClock(Clock.fixed(t0.add(const Duration(seconds: 3))),
          () => playback.apply(playerState(position: 100)));
      expect(playback.positionAt(t0.add(const Duration(seconds: 4))), 101);
      playback.dispose();
    });

    test('en pause, la position ne bouge pas', () {
      final api = LibraryApi(EpikodiClient(baseUrl: 'http://tv.test'));
      final playback = PlaybackController(api);
      final t0 = DateTime.utc(2026, 12, 5, 20);
      withClock(
          Clock.fixed(t0), () => playback.apply(playerState(status: 'paused')));
      expect(playback.positionAt(t0.add(const Duration(seconds: 10))), 312.5);
      playback.dispose();
    });

    test('coupure : position figée, état gardé ; reconnexion : recalé', () {
      final api = LibraryApi(EpikodiClient(baseUrl: 'http://tv.test'));
      final playback = PlaybackController(api);
      final t0 = DateTime.utc(2026, 12, 5, 20);
      withClock(Clock.fixed(t0), () => playback.apply(playerState()));
      withClock(Clock.fixed(t0.add(const Duration(seconds: 2))),
          () => playback.connected = false);

      expect(playback.connected, isFalse);
      expect(playback.hasMedia, isTrue, reason: 'état gardé');
      expect(playback.positionAt(t0.add(const Duration(seconds: 30))), 314.5);

      // Le cœur renvoie l'état à la reconnexion.
      withClock(Clock.fixed(t0.add(const Duration(seconds: 30))),
          () => playback.apply(playerState(position: 340)));
      expect(playback.connected, isTrue);
      expect(playback.positionAt(t0.add(const Duration(seconds: 31))), 341);
      playback.dispose();
    });
  });

  group('mini-lecteur', () {
    testWidgets('caché sans lecture, affiché dès player.state', (tester) async {
      final world = TestWorld(saved: savedPairing());
      await pumpRemote(tester, world);
      expect(find.byKey(const ValueKey('mini-player')), findsNothing);

      world.events.emit({'type': 'player.state', ...playerState()});
      await settle(tester);
      expect(find.byKey(const ValueKey('mini-player')), findsOneWidget);
      expect(find.text('Sintel'), findsOneWidget);
      expect(
          find.bySemanticsLabel(RegExp('^En cours : Sintel')), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('lecture / pause envoie toggle au cœur', (tester) async {
      final world = TestWorld(saved: savedPairing());
      await pumpRemote(tester, world);
      world.events.emit({'type': 'player.state', ...playerState()});
      await settle(tester);

      await tester.tap(find.byKey(const ValueKey('mini-player-toggle')));
      await settle(tester);
      expect(world.backend.last('POST', '/api/player/command')!.json,
          {'action': 'toggle'});
      await unmount(tester);
    });

    testWidgets('WebSocket coupé : « Reconnexion… », puis resynchronisé',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      await pumpRemote(tester, world);
      world.events.emit({'type': 'player.state', ...playerState()});
      await settle(tester);

      world.events.emit({'type': 'connection', 'connected': false});
      await settle(tester);
      expect(find.text(fr.playerReconnecting), findsOneWidget);
      expect(find.text('Sintel'), findsOneWidget, reason: 'état gardé');

      world.events.emit({'type': 'connection', 'connected': true});
      world.events.emit({
        'type': 'player.state',
        ...playerState(title: 'Big Buck Bunny', position: 10),
      });
      await settle(tester);
      expect(find.text(fr.playerReconnecting), findsNothing);
      expect(find.text('Big Buck Bunny'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('lecteur plein écran : pause, seek, réduire sans couper',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      await pumpRemote(tester, world);
      world.events.emit({'type': 'player.state', ...playerState()});
      await settle(tester);

      await tester.tap(find.byKey(const ValueKey('mini-player-open')));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(find.byKey(const ValueKey('player-title')), findsOneWidget);
      expect(find.text('5:12'), findsOneWidget, reason: 'temps écoulé');
      // Aléatoire et répétition cliquables aussi pour une vidéo.
      expect(find.byKey(const ValueKey('player-shuffle')), findsOneWidget);
      expect(find.byKey(const ValueKey('player-repeat')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('player-toggle')));
      await settle(tester);
      expect(world.backend.last('POST', '/api/player/command')!.json,
          {'action': 'toggle'});

      await tester.tap(find.byKey(const ValueKey('player-forward30')));
      await settle(tester);
      expect(world.backend.last('POST', '/api/player/command')!.json,
          {'action': 'seek_relative', 'delta_s': 30});

      // Pistes de sous-titres de la fixture : choix possible.
      await tester.tap(find.byKey(const ValueKey('player-subtitles')));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      await tester.tap(find.text('Français'));
      await settle(tester);
      expect(world.backend.last('POST', '/api/player/command')!.json,
          {'action': 'subtitle_track', 'id': 1});
      await tester.pumpAndSettle(const Duration(milliseconds: 50));

      final sent = world.backend.calls('POST', '/api/player/command').length;
      await tester.tap(find.byKey(const ValueKey('player-close')));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(find.byKey(const ValueKey('mini-player')), findsOneWidget);
      expect(world.backend.calls('POST', '/api/player/command').length, sent,
          reason: 'réduire le lecteur ne coupe pas la lecture');
      await unmount(tester);
    });

    testWidgets('rien ne joue mais la file attend : accès à la file',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      // File vide à la connexion : pas de barre.
      world.backend.on('GET', '/api/queue',
          (_) => (200, {'current_item_id': null, 'items': []}));
      await pumpRemote(tester, world);
      expect(find.byKey(const ValueKey('queue-bar')), findsNothing);
      // Un élément ajouté depuis la TV, sans le lancer.
      world.events.emit({
        'type': 'queue.changed',
        'current_item_id': null,
        'length': 2,
      });
      await settle(tester);
      expect(find.byKey(const ValueKey('mini-player')), findsNothing);
      expect(find.text(fr.queueWaiting(2)), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('queue-bar')));
      await settle(tester);
      expect(world.backend.calls('GET', '/api/queue'), isNotEmpty);
      expect(find.text(fr.queueTitle), findsWidgets);
      await unmount(tester);
    });

    testWidgets('file : lire dans l\'ordre ou en aléatoire', (tester) async {
      final world = TestWorld(saved: savedPairing());
      // File de la fixture (un élément, n° 4), rien ne joue.
      await pumpRemote(tester, world);
      await tester.tap(find.byKey(const ValueKey('queue-bar')));
      await settle(tester);
      expect(find.text(fr.queuePlayInOrder), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('queue-play')));
      await settle(tester);
      expect(world.backend.last('POST', '/api/player/command')!.json,
          {'action': 'shuffle', 'enabled': false});
      expect(world.backend.last('POST', '/api/player/play')!.json,
          {'queue_item_id': 4});

      await tester.tap(find.byKey(const ValueKey('queue-shuffle')));
      await settle(tester);
      expect(world.backend.last('POST', '/api/player/command')!.json,
          {'action': 'shuffle', 'enabled': true});
      expect(world.backend.calls('POST', '/api/player/play'), hasLength(2));
      await unmount(tester);
    });

    testWidgets('musique : glisser la barre pour agrandir, bouton pour réduire',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      await pumpRemote(tester, world);
      world.events.emit({
        'type': 'player.state',
        ...playerState(kind: 'track', title: 'Ouverture'),
      });
      await settle(tester);
      // Glisser la barre vers le haut : le lecteur monte.
      await tester.fling(find.byKey(const ValueKey('mini-player-open')),
          const Offset(0, -200), 1000);
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(find.byType(PlayerScreen), findsOneWidget);

      // Réduire / agrandir le lecteur sur la TV.
      await tester.tap(find.byKey(const ValueKey('player-tv-toggle')));
      await settle(tester);
      expect(world.backend.last('POST', '/api/remote/shortcut')!.json,
          {'shortcut': 'player_toggle'});

      // Glisser vers le bas ne ferme pas le lecteur.
      await tester.fling(
          find.descendant(
              of: find.byType(PlayerScreen),
              matching: find.text(fr.nowPlaying)),
          const Offset(0, 400),
          1500);
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(find.byType(PlayerScreen), findsOneWidget);

      // Le bouton en haut à gauche réduit : la musique reste dans la barre.
      await tester.tap(find.byKey(const ValueKey('player-close')));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(find.byType(PlayerScreen), findsNothing);
      expect(find.byKey(const ValueKey('mini-player')), findsOneWidget);
      expect(world.backend.calls('POST', '/api/player/command'), isEmpty,
          reason: 'réduire ne coupe pas la lecture');
      await unmount(tester);
    });

    testWidgets('lecteur sur un seul écran : rien à faire défiler',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      await pumpRemote(tester, world, size: const Size(360, 640));
      world.events.emit({'type': 'player.state', ...playerState()});
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('mini-player-open')));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull, reason: 'rien ne déborde');
      final screen = tester.getRect(find.byType(PlayerScreen));
      for (final key in [
        'player-title',
        'player-toggle',
        'player-volume',
        'player-shuffle',
        'player-repeat',
        'player-subtitles',
      ]) {
        final r = tester.getRect(find.byKey(ValueKey(key)));
        expect(r.bottom, lessThanOrEqualTo(screen.bottom), reason: key);
      }

      // Média suivant : l'affiche et le titre changent en fondu.
      world.events.emit(
          {'type': 'player.state', ...playerState(title: 'Épisode suivant')});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(FadeTransition), findsWidgets);
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(
          find.descendant(
              of: find.byType(PlayerScreen),
              matching: find.text('Épisode suivant')),
          findsOneWidget);
      await unmount(tester);
    });

    testWidgets('fin de file : Suivant prévient, la lecture continue',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      await pumpRemote(tester, world);
      world.events.emit({'type': 'player.state', ...playerState()});
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('mini-player-open')));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));

      world.backend.fail('POST', '/api/player/command',
          status: 409,
          code: 'end_of_queue',
          message: 'Rien après dans la file.');
      await tester.tap(find.byKey(const ValueKey('player-next')));
      await settle(tester);
      expect(find.text('Rien après dans la file.'), findsOneWidget);
      expect(find.byKey(const ValueKey('player-title')), findsOneWidget,
          reason: 'le lecteur reste ouvert');
      await unmount(tester);
    });

    testWidgets('file : relue quand l\'aléatoire change (ordre de lecture)',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      await pumpRemote(tester, world);
      world.events.emit({'type': 'player.state', ...playerState()});
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('mini-player-open')));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      await tester.tap(find.byKey(const ValueKey('player-queue')));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      final before = world.backend.calls('GET', '/api/queue').length;
      expect(before, greaterThan(0));

      world.events
          .emit({'type': 'player.state', ...playerState(), 'shuffle': true});
      await settle(tester);
      expect(world.backend.calls('GET', '/api/queue').length, before + 1);
      await unmount(tester);
    });

    testWidgets('barre de volume : réglage, valeur affichée, muet',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      await pumpRemote(tester, world);
      world.events.emit({'type': 'player.state', ...playerState()});
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('mini-player-open')));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));

      final slider = find.byKey(const ValueKey('player-volume'));
      await tester.ensureVisible(slider);
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      // Tout à gauche de la barre : 0.
      final r = tester.getRect(slider);
      await tester.tapAt(Offset(r.left + 2, r.center.dy));
      await settle(tester);
      expect(world.backend.last('POST', '/api/player/command')!.json,
          {'action': 'volume', 'level': 0});
      // Pourcentage écrit à côté de la barre (état renvoyé par le cœur).
      expect(find.byKey(const ValueKey('player-volume-value')), findsOneWidget);

      // En glissant : le son change avant même de relâcher.
      final before = world.backend.calls('POST', '/api/player/command').length;
      final drag = await tester.startGesture(r.center);
      await tester.pump();
      // Deux pas, comme un vrai doigt.
      await drag.moveBy(Offset(r.width / 8, 0));
      await tester.pump();
      await drag.moveBy(Offset(r.width / 8, 0));
      await tester.pump();
      final during = world.backend
          .calls('POST', '/api/player/command')
          .skip(before)
          .map((c) => c.json)
          .toList();
      expect(during, isNotEmpty, reason: 'envoyé pendant le glissement');
      expect(during.every((c) => c['action'] == 'volume'), isTrue);
      await drag.up();
      await settle(tester);

      await tester.tap(find.byKey(const ValueKey('player-mute')));
      await settle(tester);
      expect(world.backend.last('POST', '/api/player/command')!.json['action'],
          anyOf('mute', 'unmute'));
      await unmount(tester);
    });

    testWidgets('musique : aléatoire et répétition, état écrit',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      // Le cœur répond avec l'état du morceau en cours.
      world.backend.on('POST', '/api/player/command',
          (_) => (200, playerState(kind: 'track', title: 'Ouverture')));
      await pumpRemote(tester, world);
      world.events.emit({
        'type': 'player.state',
        ...playerState(kind: 'track', title: 'Ouverture'),
      });
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('mini-player-open')));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));

      expect(find.byTooltip(fr.shuffleOff), findsOneWidget,
          reason: 'état écrit');
      await tester.tap(find.byKey(const ValueKey('player-shuffle')));
      await settle(tester);
      expect(world.backend.last('POST', '/api/player/command')!.json,
          {'action': 'shuffle', 'enabled': true});

      await tester.tap(find.byKey(const ValueKey('player-repeat')));
      await settle(tester);
      expect(world.backend.last('POST', '/api/player/command')!.json,
          {'action': 'repeat', 'mode': 'all'});
      await unmount(tester);
    });
  });

  group('médiathèque', () {
    testWidgets(
        'catégories en pastilles sobres : choisie pleine, dans ses bords',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      serveLibrary(world.backend);
      await pumpRemote(tester, world);
      await openLibrary(tester);
      // Choix annoncé au lecteur d'écran (Semantics selected).
      bool selected(String tab) => tester
          .widget<Semantics>(find
              .ancestor(
                  of: find.byKey(ValueKey('tab-$tab')),
                  matching: find.byType(Semantics))
              .first)
          .properties
          .selected!;
      expect(selected('home'), isTrue);
      await openTab(tester, 'movies');
      expect(selected('movies'), isTrue);
      // La pastille pleine ne dépasse pas de sa place.
      final chip = tester.getRect(find.byKey(const ValueKey('tab-movies')));
      final fill = tester.getRect(find
          .descendant(
              of: find.byKey(const ValueKey('tab-movies')),
              matching: find.byType(AnimatedContainer))
          .first);
      expect(
          chip.contains(fill.topLeft) &&
              chip.contains(fill.bottomRight - const Offset(0.1, 0.1)),
          isTrue);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });

    testWidgets('onglets cachés tant qu\'aucun profil n\'est choisi sur la TV',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      world.backend.on('GET', '/api/session', (_) {
        final s = Map<String, dynamic>.of(
            readFixture('session/current.json') as Map<String, dynamic>);
        s['profile'] = null;
        return (200, s);
      });
      await pumpRemote(tester, world);
      // « Qui regarde ? » sur la TV : la télécommande seule.
      expect(find.byKey(const ValueKey('key-ok')), findsOneWidget);
      expect(find.byKey(const ValueKey('main-tabs')), findsNothing);

      // Compte choisi sur la TV : les onglets apparaissent.
      final account = (readFixture('session/current.json')
          as Map<String, dynamic>)['profile'];
      world.events.emit({'type': 'profile.changed', 'profile': account});
      await settle(tester);
      expect(find.byKey(const ValueKey('main-tabs')), findsOneWidget);
      await openLibrary(tester);
      expect(find.byKey(const ValueKey('tab-home')), findsOneWidget);

      // Retour à « Qui regarde ? » : onglets cachés, télécommande affichée.
      world.events.emit({'type': 'profile.changed', 'profile': null});
      await settle(tester);
      expect(find.byKey(const ValueKey('main-tabs')), findsNothing);
      expect(find.byKey(const ValueKey('key-ok')), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('barre flottante : étroite, la pastille glisse vers l\'onglet',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      serveLibrary(world.backend);
      await pumpRemote(tester, world);
      final bar = tester.getRect(find.byKey(const ValueKey('main-tabs')));
      final screen = tester.getRect(find.byType(Scaffold).first);
      expect(bar.width, lessThan(screen.width * 0.8),
          reason: 'pas toute la largeur');
      expect((bar.center.dx - screen.center.dx).abs(), lessThan(1),
          reason: 'centrée');

      final pill = find.byKey(const ValueKey('tab-indicator'));
      final remote = tester.getRect(find.byKey(const ValueKey('tab-remote')));
      expect(tester.getRect(pill).center.dx, closeTo(remote.center.dx, 1));

      // Clic tout en bas de l'onglet (pas sur le texte) : il réagit.
      final tab = tester.getRect(find.byKey(const ValueKey('tab-library')));
      expect(tab.height, greaterThan(40),
          reason: 'toute la hauteur de la barre');
      await tester.tapAt(Offset(tab.center.dx, tab.bottom - 3));
      await settle(tester);
      expect(find.byKey(const ValueKey('tab-home')), findsOneWidget);
      final library = tester.getRect(find.byKey(const ValueKey('tab-library')));
      expect(tester.getRect(pill).center.dx, closeTo(library.center.dx, 1));
      await unmount(tester);
    });

    testWidgets('accueil : reprendre et derniers ajouts', (tester) async {
      final world = TestWorld(saved: savedPairing());
      serveLibrary(world.backend);
      await pumpRemote(tester, world);
      await openLibrary(tester);
      expect(find.text(fr.homeResume), findsOneWidget);
      expect(find.text(fr.homeRecent), findsOneWidget);
      expect(find.text('Le début'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('catégorie en erreur : « Réessayer » recharge, sans erreur',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      serveLibrary(world.backend);
      world.backend.fail('GET', '/api/media',
          status: 503, code: 'unavailable', message: 'Serveur occupé.');
      await pumpRemote(tester, world);
      await openLibrary(tester);
      await openTab(tester, 'series');
      expect(find.text('Serveur occupé.'), findsOneWidget);

      serveLibrary(world.backend);
      await tester.tap(find.text(fr.retry));
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Ma série'), findsWidgets);
      await unmount(tester);
    });

    testWidgets('changer de catégorie, animations comprises : aucune erreur',
        (tester) async {
      // Une pastille passait d'un dégradé à une couleur unie : impossible à
      // animer, écran d'erreur rouge le temps de l'animation.
      final world = TestWorld(saved: savedPairing());
      serveLibrary(world.backend);
      await pumpRemote(tester, world, reducedMotion: false);
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.byKey(const ValueKey('tab-library')));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      for (final t in ['movies', 'series', 'music', 'home']) {
        await tester.tap(find.byKey(ValueKey('tab-$t')));
        // Chaque image de l'animation, une par une.
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(tester.takeException(), isNull, reason: 'onglet $t, image $i');
        }
      }
      await unmount(tester);
    });

    testWidgets(
        'médiathèque en affiches : accueil en rangées, séries en grille',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      serveLibrary(world.backend);
      await pumpRemote(tester, world);
      await openLibrary(tester);
      // Reprendre : l'affiche avec sa progression (60 s sur 24 min).
      final resume = tester.widget<ResumeCard>(find.byType(ResumeCard));
      expect(resume.progress, closeTo(60 / 1440, 1e-6));
      // Derniers ajouts : une rangée d'affiches.
      expect(find.byType(MediaRow), findsOneWidget);

      await openTab(tester, 'series');
      expect(find.byType(MediaGrid), findsOneWidget);
      expect(
          find.descendant(
              of: find.byType(MediaGrid), matching: find.text('Ma série')),
          findsOneWidget);

      // Page de la série : ses saisons en affiches, le bouton Lire.
      await tapMedia(tester, 10);
      expect(find.widgetWithText(MediaCard, 'Saison 1'), findsOneWidget);
      expect(find.byKey(const ValueKey('action-play')), findsOneWidget);
      expect(find.byKey(const ValueKey('action-shuffle')), findsOneWidget);
      // Saison : les épisodes restent des lignes, à lire d'un geste.
      await tapMedia(tester, 11);
      expect(find.byKey(const ValueKey('play-13')), findsOneWidget);
      await unmount(tester);
    });

    testWidgets(
        'série → saison → épisodes pendant la lecture, sans rien interrompre',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      serveLibrary(world.backend);
      await pumpRemote(tester, world);
      world.events.emit({'type': 'player.state', ...playerState()});
      await settle(tester);

      await openLibrary(tester);
      await openTab(tester, 'series');
      await tapMedia(tester, 10);
      expect(find.text(fr.sectionSeasons), findsOneWidget);
      await tapMedia(tester, 11);
      expect(find.text(fr.sectionEpisodes), findsOneWidget);
      expect(find.text('Le début'), findsOneWidget);
      expect(find.text('${fr.episodeNumber(2)} · 24 min'), findsOneWidget);
      // Fil d'Ariane : la série au-dessus de la saison.
      expect(find.byKey(const ValueKey('media-ancestors')), findsOneWidget);

      // Le mini-lecteur est resté, et rien n'a été envoyé au lecteur.
      expect(find.byKey(const ValueKey('mini-player')), findsOneWidget);
      expect(world.backend.calls('POST', '/api/player/play'), isEmpty);
      expect(world.backend.calls('POST', '/api/player/command'), isEmpty);
      await unmount(tester);
    });

    testWidgets('choisir un épisode : lu sur la TV', (tester) async {
      final world = TestWorld(saved: savedPairing());
      serveLibrary(world.backend);
      await pumpRemote(tester, world);
      await openLibrary(tester);
      await openTab(tester, 'series');
      await tapMedia(tester, 10);
      await tapMedia(tester, 11);

      await tester.tap(find.byKey(const ValueKey('play-13')));
      await settle(tester);
      expect(world.backend.last('POST', '/api/player/play')!.json,
          {'media_id': 13, 'resume': true, 'shuffle': false});
      expect(find.text(fr.playingOnTv), findsOneWidget);
      // La réponse du cœur affiche tout de suite le mini-lecteur.
      expect(find.byKey(const ValueKey('mini-player')), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('musique : artiste → albums et morceaux seuls → album',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      serveLibrary(world.backend);
      await pumpRemote(tester, world);
      await openLibrary(tester);
      await openTab(tester, 'music');
      // Niveau du haut : artistes et morceaux sans album, rangés à part.
      expect(
          find.widgetWithText(SectionTitle, fr.sectionArtists), findsOneWidget);
      expect(find.text('Single sans album'), findsOneWidget);
      // Pas le contenu des artistes mélangé au niveau du haut.
      expect(find.text('Ouverture'), findsNothing);
      expect(find.text('Premier album'), findsNothing);
      expect(
          world.backend.last('GET', '/api/media')!.query['top_level'], 'true');

      await tapMedia(tester, 20);
      expect(find.text(fr.sectionAlbums), findsOneWidget);
      expect(find.text(fr.sectionTracks), findsOneWidget);
      expect(find.text('Morceau seul'), findsOneWidget);

      await tapMedia(tester, 21);
      expect(find.text('Ouverture'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('Favoris : la liste du profil, rangée par type',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      serveLibrary(world.backend);
      await pumpRemote(tester, world);
      await openLibrary(tester);
      await openTab(tester, 'favorites');
      expect(
          world.backend.last('GET', '/api/media')!.query['list'], 'favorites');
      expect(find.text('Premier album'), findsOneWidget);
      expect(find.text('Ma série'), findsOneWidget);
      expect(find.text(fr.sectionAlbums), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('musique : rangement par artiste, album ou morceau',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      serveLibrary(world.backend);
      world.backend.on('GET', '/api/media', (r) {
        final items = switch (r.query['kind']) {
          'album' => [media(21, 'album', 'Premier album', parent: 20)],
          'track' => [
              media(22, 'track', 'Ouverture', parent: 21),
              media(30, 'track', 'Single sans album'),
            ],
          _ => [media(20, 'artist', 'Artiste Démo')],
        };
        return (
          200,
          {'items': items, 'total': items.length, 'limit': 500, 'offset': 0}
        );
      });
      await pumpRemote(tester, world);
      await openLibrary(tester);
      await openTab(tester, 'music');
      expect(find.text('Artiste Démo'), findsOneWidget);
      expect(find.text('Premier album'), findsNothing);

      // Albums : directement, sans passer par l'artiste.
      await tester.tap(find.byKey(const ValueKey('music-view-albums')));
      await settle(tester);
      expect(world.backend.last('GET', '/api/media')!.query,
          containsPair('kind', 'album'));
      expect(world.backend.last('GET', '/api/media')!.query,
          containsPair('sort', 'title'));
      expect(find.text('Premier album'), findsOneWidget);
      expect(find.text('Artiste Démo'), findsNothing);

      // Morceaux : tous, avec Lire et ⋮.
      await tester.tap(find.byKey(const ValueKey('music-view-tracks')));
      await settle(tester);
      expect(find.text('Ouverture'), findsOneWidget);
      expect(find.text('Single sans album'), findsOneWidget);
      expect(find.byKey(const ValueKey('play-22')), findsOneWidget);
      expect(find.byKey(const ValueKey('more-22')), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('morceau : ⋮ propose Lire ensuite et Ajouter à la file',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      serveLibrary(world.backend);
      await pumpRemote(tester, world);
      await openLibrary(tester);
      await openTab(tester, 'music');
      await tapMedia(tester, 20);
      await tapMedia(tester, 21);
      // Pas de ⋮ sur un conteneur.
      expect(find.byKey(const ValueKey('more-21')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('more-22')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('menu-next')));
      await settle(tester);
      expect(world.backend.last('POST', '/api/queue')!.json, {
        'media_ids': [22],
        'mode': 'next',
      });
      expect(find.text(fr.addedNext), findsOneWidget);
      // Toujours sur l'album : la page du morceau ne s'est pas ouverte.
      expect(find.byKey(const ValueKey('more-22')), findsOneWidget);
      expect(find.byKey(const ValueKey('menu-next')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('more-22')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('menu-queue')));
      await settle(tester);
      expect(world.backend.last('POST', '/api/queue')!.json, {
        'media_ids': [22],
        'mode': 'append',
      });
      expect(find.text(fr.addedToQueue), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('album : Lire, aléatoire, Lire ensuite, Ajouter à la file',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      serveLibrary(world.backend);
      await pumpRemote(tester, world);
      await openLibrary(tester);
      await openTab(tester, 'music');
      await tapMedia(tester, 20);
      await tapMedia(tester, 21);

      await tester.tap(find.byKey(const ValueKey('action-play')));
      await settle(tester);
      expect(world.backend.last('POST', '/api/player/play')!.json,
          {'media_id': 21, 'resume': true, 'shuffle': false});

      await tester.tap(find.byKey(const ValueKey('action-shuffle')));
      await settle(tester);
      // Un seul appel : le cœur active le mélange et tire le premier.
      expect(world.backend.last('POST', '/api/player/play')!.json,
          {'media_id': 21, 'resume': false, 'shuffle': true});

      await tester.ensureVisible(find.byKey(const ValueKey('action-next')));
      await tester.tap(find.byKey(const ValueKey('action-next')));
      await settle(tester);
      expect(world.backend.last('POST', '/api/queue')!.json, {
        'media_ids': [21],
        'mode': 'next',
      });
      expect(find.text(fr.addedNext), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('action-queue')));
      await tester.tap(find.byKey(const ValueKey('action-queue')));
      await settle(tester);
      expect(world.backend.last('POST', '/api/queue')!.json, {
        'media_ids': [21],
        'mode': 'append',
      });
      await unmount(tester);
    });

    testWidgets('lecture refusée par le cœur : message clair', (tester) async {
      final world = TestWorld(saved: savedPairing());
      serveLibrary(world.backend);
      world.backend.fail('POST', '/api/player/play',
          status: 404,
          code: 'media_not_found',
          message: 'Ce média n\'est pas disponible pour ce profil.');
      await pumpRemote(tester, world);
      await openLibrary(tester);
      await openTab(tester, 'series');
      await tapMedia(tester, 10);
      await tapMedia(tester, 11);

      await tester.tap(find.byKey(const ValueKey('play-12')));
      await settle(tester);
      expect(find.text('Ce média n\'est pas disponible pour ce profil.'),
          findsOneWidget);
      expect(find.byKey(const ValueKey('mini-player')), findsNothing);
      await unmount(tester);
    });

    testWidgets('recherche : tous les types, sans changer la TV',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      serveLibrary(world.backend);
      world.backend.on(
          'GET',
          '/api/media',
          (r) => (
                200,
                {
                  'items': r.query['q'] == 'début'
                      ? [
                          media(12, 'episode', 'Le début',
                              parent: 11, number: 1)
                        ]
                      : <Object>[],
                }
              ));
      await pumpRemote(tester, world);
      await openLibrary(tester);
      await tester.enterText(
          find.byKey(const ValueKey('library-search')), 'début');
      await tester.pump(const Duration(milliseconds: 400));
      await settle(tester);
      expect(find.text('Le début'), findsOneWidget);
      expect(world.commands.sent, isEmpty);
      await unmount(tester);
    });

    testWidgets(
        'recherche : toucher ailleurs ferme seulement le clavier, '
        'pas de focus au retour d\'une page', (tester) async {
      final world = TestWorld(saved: savedPairing());
      serveLibrary(world.backend);
      await pumpRemote(tester, world);
      await openLibrary(tester);
      await openTab(tester, 'series');
      final field = find.byKey(const ValueKey('library-search'));
      bool focused() => tester
          .widget<EditableText>(
              find.descendant(of: field, matching: find.byType(EditableText)))
          .focusNode
          .hasFocus;

      await tester.tap(field);
      await settle(tester);
      expect(focused(), isTrue);

      // Clavier ouvert : toucher la série ferme le clavier, sans l'ouvrir.
      await tester.tap(find.byKey(const ValueKey('media-10')));
      await settle(tester);
      expect(focused(), isFalse);
      expect(find.byType(MediaPage), findsNothing);

      // Clavier fermé : le toucher ouvre la page.
      await tapMedia(tester, 10);
      expect(find.byType(MediaPage), findsOneWidget);
      await tester.binding.handlePopRoute(); // touche Retour d'Android
      await settle(tester);
      expect(find.byType(MediaPage), findsNothing);
      expect(focused(), isFalse, reason: 'pas de focus rendu à la recherche');
    });
  });
}
