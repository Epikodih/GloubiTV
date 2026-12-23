// Catégorie « En ligne » de la médiathèque : sources des extensions
// (Internet Archive…), dossiers, fiche d'un film, lecture sur la TV.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'library_playback_test.dart' show openLibrary, openTab, playerState;
import 'support/harness.dart';

const thumb = 'https://archive.org/services/img/sex_madness';

void serveOnline(FixtureBackend backend) {
  backend
    ..on(
        'GET',
        '/api/extensions/sources',
        (_) => (
              200,
              {
                'sources': [
                  {
                    'id': 'tv.gloubi.archive',
                    'name': 'Internet Archive',
                    'description': ''
                  }
                ]
              }
            ))
    ..on('GET', '/api/extensions/{id}/browse', (r) {
      final items = r.query['path'] == '/'
          ? [
              {
                'id': 'feature_films',
                'kind': 'folder',
                'path': '/feature_films',
                'title': 'Longs métrages',
              }
            ]
          : [
              {
                'id': 'sex_madness',
                'kind': 'movie',
                'title': 'Sex Madness',
                'year': 1938,
                'thumbnail': thumb,
              }
            ];
      return (200, {'page': 1, 'has_more': false, 'items': items});
    })
    ..on(
        'GET',
        '/api/extensions/{id}/item',
        (_) => (
              200,
              {
                'id': 'sex_madness',
                'title': 'Sex Madness',
                'year': 1938,
                'overview': 'Un film des années 1930.',
                'duration_s': 3117,
                'license': 'Domaine public',
                'provider': 'Internet Archive',
                'thumbnail': thumb,
                'playable': true,
              }
            ))
    ..on('POST', '/api/extensions/{id}/play', (_) => (200, playerState()));
}

void main() {
  testWidgets('dossier → film → fiche → lu sur la TV', (tester) async {
    final world = TestWorld(saved: savedPairing());
    serveOnline(world.backend);
    await pumpRemote(tester, world);
    await openLibrary(tester);
    await openTab(tester, 'online');

    expect(find.text('Internet Archive'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('online-item-feature_films')));
    await settle(tester);
    expect(world.backend.last('GET', '/api/extensions/{id}/browse')!.query,
        containsPair('path', '/feature_films'));
    expect(find.text('Longs métrages'), findsOneWidget, reason: 'fil');

    await tester.tap(find.byKey(const ValueKey('online-item-sex_madness')));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    await settle(tester);
    expect(find.text('Un film des années 1930.'), findsOneWidget);
    expect(find.text('Domaine public'), findsOneWidget);
    expect(find.text(fr.durationMinutes(52)), findsOneWidget);
    // L'affiche passe par le cœur (archive.org refuse la page web : CORS).
    final poster = tester
        .widget<Image>(find.byKey(const ValueKey('online-thumb-$thumb')).last);
    final url = (poster.image as NetworkImage).url;
    expect(Uri.parse(url).path, '/api/extensions/tv.gloubi.archive/image');
    expect(Uri.parse(url).queryParameters['url'], thumb);
    expect((poster.image as NetworkImage).headers?['Authorization'],
        startsWith('Bearer '));

    await tester.tap(find.byKey(const ValueKey('online-play')));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    await settle(tester);
    expect(world.backend.last('POST', '/api/extensions/{id}/play')!.json,
        {'item_id': 'sex_madness'});
    expect(find.text(fr.playingOnTv), findsOneWidget);
    expect(find.byKey(const ValueKey('mini-player')), findsOneWidget);

    // Retour au dossier du dessus.
    await tester.tap(find.byKey(const ValueKey('online-up')));
    await settle(tester);
    expect(find.byKey(const ValueKey('online-item-feature_films')),
        findsOneWidget);
    await unmount(tester);
  });

  testWidgets('aucune source (ou profil restreint) : on dit quoi faire',
      (tester) async {
    final world = TestWorld(saved: savedPairing());
    world.backend
        .on('GET', '/api/extensions/sources', (_) => (200, {'sources': []}));
    await pumpRemote(tester, world);
    await openLibrary(tester);
    await openTab(tester, 'online');
    expect(find.text(fr.onlineNoSources), findsOneWidget);
    await unmount(tester);
  });
}
