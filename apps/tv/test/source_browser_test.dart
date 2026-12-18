// Sources en ligne (extensions « source ») : fiche d'un élément.
import 'package:epikodi_tv/api/api.dart';
import 'package:epikodi_tv/extensions/source_browser.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

/// Fiche telle que l'extension Internet Archive la renvoie.
const sheet = {
  'id': 'sex_madness',
  'kind': 'movie',
  'title': 'Sex Madness',
  'year': 1938,
  'overview': 'Un film d\'exploitation typique des années 1930.',
  'duration_s': 3117,
  'license': 'Domaine public',
  'provider': 'Internet Archive',
  'thumbnail': 'https://archive.org/services/img/sex_madness',
  'playable': true,
  'offline': false,
};

void main() {
  testWidgets('ouvrir un film : affiche, année, durée, licence, résumé',
      (tester) async {
    final backend = FixtureBackend()
      ..on(
          'GET',
          '/api/extensions/sources',
          (_) => (
                200,
                {
                  'sources': [
                    {'id': 'tv.gloubi.archive', 'name': 'Internet Archive'}
                  ]
                }
              ))
      ..on(
          'GET',
          '/api/extensions/{id}/browse',
          (_) => (
                200,
                {
                  'page': 1,
                  'has_more': false,
                  'items': [
                    {
                      'id': 'sex_madness',
                      'kind': 'movie',
                      'title': 'Sex Madness',
                      'year': null,
                      'thumbnail': sheet['thumbnail'],
                    }
                  ]
                }
              ))
      ..on('GET', '/api/extensions/{id}/item', (_) => (200, sheet));
    await pumpTv(tester,
        Scaffold(body: SourceBrowser(api: Api(fixtureClient(backend).http))));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('online-item-sex_madness')));
    await settle(tester);

    expect(find.text(sheet['overview']! as String), findsOneWidget);
    expect(find.text('1938'), findsOneWidget);
    expect(find.text('Domaine public'), findsOneWidget);
    // L'affiche vue dans la liste est aussi sur la fiche.
    expect(
        find.descendant(
            of: find.byType(Dialog),
            matching: find.byWidgetPredicate((w) =>
                w is Image &&
                w.image is NetworkImage &&
                (w.image as NetworkImage).url == sheet['thumbnail'])),
        findsOneWidget);
    await unmount(tester);
  });
}
