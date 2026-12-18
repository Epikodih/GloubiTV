// Fiche d'un film sur le téléphone : ce qu'ajoutent les extensions
// `metadata` (OMDb) — notes, récompenses, box-office, résumé.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'library_playback_test.dart' show media, openLibrary, openTab, tapMedia;
import 'support/harness.dart';

const plot = 'The lives of two mob hitmen, a boxer, a gangster and his wife '
    'intertwine in four tales of violence and redemption.';

Map<String, dynamic> omdb() => {
      'extension_id': 'tv.gloubi.omdb',
      'provider': 'OMDb',
      'overview': plot,
      'accessible_label': 'Notes : IMDb 8,8 sur 10.',
      'ratings': [
        {
          'source': 'imdb',
          'label': 'IMDb',
          'display': '8,8/10',
          'score_100': 88
        },
        {
          'source': 'rotten_tomatoes',
          'label': 'Rotten Tomatoes',
          'display': '92 %',
          'score_100': 92
        },
        {
          'source': 'metacritic',
          'label': 'Metacritic',
          'display': '95/100',
          'score_100': 95
        },
      ],
      'awards': {'display': '1 Oscar · 69 prix · 73 nominations'},
      'box_office': {'display': '107,9 M\$ (États-Unis)'},
      'certification': {'system': 'US', 'code': 'R', 'min_age': 16},
    };

void serveMovie(FixtureBackend backend,
    {String? overview, List<Map<String, dynamic>>? extra}) {
  final film = media(40, 'movie', 'Pulp Fiction');
  backend
    ..on('GET', '/api/media', (r) {
      final items = r.query['kind'] == 'movie' ? [film] : const [];
      return (
        200,
        {'items': items, 'total': items.length, 'limit': 500, 'offset': 0}
      );
    })
    ..on(
        'GET',
        '/api/media/{id}',
        (_) => (
              200,
              {
                ...film,
                'overview': overview,
                'in_favorites': false,
                'in_watchlist': false,
                'ancestors': const [],
                'progress': null,
                'is_watched': false,
              }
            ));
  if (extra != null) {
    backend.on('GET', '/api/media/{id}/extra',
        (_) => (200, {'media_id': 40, 'extra': extra}));
  }
}

Future<void> openFilm(WidgetTester tester, TestWorld world) async {
  await pumpRemote(tester, world);
  await openLibrary(tester);
  await openTab(tester, 'movies');
  await tapMedia(tester, 40);
}

void main() {
  testWidgets('notes, récompenses, box-office et résumé d\'OMDb',
      (tester) async {
    final world = TestWorld(saved: savedPairing());
    serveMovie(world.backend, extra: [omdb()]);
    await openFilm(tester, world);

    expect(find.byKey(const ValueKey('extra-tv.gloubi.omdb')), findsOneWidget);
    expect(find.text(fr.extraFrom('OMDb')), findsOneWidget);
    for (final t in ['8,8/10', '92 %', '95/100', 'IMDb', 'RT', 'M']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.text('1 Oscar · 69 prix · 73 nominations'), findsOneWidget);
    expect(find.text('107,9 M\$ (États-Unis)'), findsOneWidget);
    expect(find.text('R · US'), findsOneWidget);
    // Le film n'a pas de résumé : celui d'OMDb.
    expect(find.text(plot), findsOneWidget);
    // Lu d'un trait par le lecteur d'écran.
    expect(find.bySemanticsLabel('Notes : IMDb 8,8 sur 10.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });

  testWidgets('le résumé du film passe avant celui d\'OMDb', (tester) async {
    final world = TestWorld(saved: savedPairing());
    serveMovie(world.backend, overview: 'Notre résumé.', extra: [omdb()]);
    await openFilm(tester, world);
    expect(find.text('Notre résumé.'), findsOneWidget);
    expect(find.text(plot), findsNothing);
    await unmount(tester);
  });

  testWidgets('extension absente ou en erreur : fiche normale', (tester) async {
    final world = TestWorld(saved: savedPairing());
    serveMovie(world.backend, extra: [
      {'extension_id': 'tv.gloubi.omdb', 'error': 'Clé d\'API manquante'}
    ]);
    await openFilm(tester, world);
    expect(find.byKey(const ValueKey('extra-tv.gloubi.omdb')), findsNothing);
    expect(find.byKey(const ValueKey('action-play')), findsOneWidget);

    world.backend.fail('GET', '/api/media/{id}/extra',
        status: 500, code: 'internal', message: 'boum');
    await tester.tap(find.byType(BackButton));
    await settle(tester);
    await tapMedia(tester, 40);
    expect(find.byKey(const ValueKey('action-play')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });
}
