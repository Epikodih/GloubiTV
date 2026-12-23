// Extensions (menu du profil) : liste, permissions acceptées à
// l'installation, réglages, désinstallation ; widgets de l'accueil ;
// disposition de l'accueil choisie par le thème.
import 'package:epikodi_tv/api/api.dart';
import 'package:epikodi_tv/extensions/extension_widgets.dart';
import 'package:epikodi_tv/extensions/extensions_screen.dart';
import 'package:epikodi_tv/library/media_views.dart';
import 'package:epikodi_tv/theme/theme_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

Map<String, dynamic> get omdb => {
      'id': 'tv.gloubi.omdb',
      'name': 'OMDb',
      'version': '1.0.0',
      'type': 'metadata',
      'enabled': true,
      'status': 'crashed',
      'last_error': 'bloquée (trop de calculs)',
      'author': 'Équipe GloubiTV',
      'description': 'Notes et récompenses',
      'domains': ['omdbapi.com'],
      'permissions': [
        {'id': 'network', 'description': 'Accès à internet', 'granted': true},
      ],
      'settings': {'api_key': '••••••••', 'show_box_office': true},
      'settings_schema': [
        {
          'key': 'api_key',
          'label': "Clé d'API",
          'type': 'secret',
          'help_url': 'https://www.omdbapi.com/apikey.aspx'
        },
        {
          'key': 'show_box_office',
          'label': 'Afficher les recettes',
          'type': 'bool',
          'default': true
        },
      ],
      'update_available': null,
    };

Map<String, dynamic> get archiveEntry => {
      'id': 'tv.gloubi.archive',
      'name': 'Internet Archive',
      'version': '1.0.0',
      'author': 'Équipe GloubiTV',
      'description': 'Films du domaine public',
      'type': 'source',
      'path': '/srv/catalog/archive',
      'installed_version': null,
      'domains': ['archive.org'],
      'permissions': [
        {'id': 'network', 'description': 'Accès à internet', 'granted': false},
        {'id': 'storage', 'description': 'Données propres', 'granted': false},
      ],
    };

void main() {
  late FixtureBackend backend;
  setUp(() {
    backend = FixtureBackend()
      ..on(
          'GET',
          '/api/extensions',
          (_) => (
                200,
                {
                  'extensions': [omdb]
                }
              ))
      ..on(
          'GET',
          '/api/extensions/catalog',
          (_) => (
                200,
                {
                  'extensions': [archiveEntry]
                }
              ))
      ..on('POST', '/api/extensions', (_) => (201, omdb))
      ..on('PATCH', '/api/extensions/{id}', (_) => (200, omdb))
      ..on('DELETE', '/api/extensions/{id}', (_) => (204, null));
  });

  Finder key(String k) => find.byKey(ValueKey(k));

  Future<void> open(WidgetTester tester) async {
    await pumpTv(
        tester, ExtensionsScreen(api: Api(fixtureClient(backend).http)));
    await settle(tester);
  }

  testWidgets('installées et catalogue : statut, erreur, permissions',
      (tester) async {
    await open(tester);
    expect(find.text('OMDb'), findsOneWidget);
    expect(find.text(fr.statusCrashed), findsOneWidget);
    expect(
        find.text(fr.lastError('bloquée (trop de calculs)')), findsOneWidget);
    expect(find.text('Internet Archive'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('installer : permissions et domaines affichés, puis acceptées',
      (tester) async {
    await open(tester);
    await tester.tap(key('ext-install-tv.gloubi.archive'));
    await settle(tester);
    expect(key('permission-dialog'), findsOneWidget);
    expect(find.text(fr.networkDomains('archive.org')), findsOneWidget);

    // Refuser : rien n'est installé.
    await tester.tap(find.text(fr.refuse));
    await settle(tester);
    expect(backend.last('POST', '/api/extensions'), isNull);

    await tester.tap(key('ext-install-tv.gloubi.archive'));
    await settle(tester);
    await tester.tap(key('permissions-accept'));
    await settle(tester);
    expect(backend.last('POST', '/api/extensions')!.json, {
      'path': '/srv/catalog/archive',
      'accept_permissions': ['network', 'storage'],
    });
    expect(key('extensions-message'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('réglages : secret masqué renvoyé tel quel, case à cocher',
      (tester) async {
    await open(tester);
    await tester.tap(key('ext-settings-tv.gloubi.omdb'));
    await settle(tester);
    // Où obtenir la clé : QR code à scanner et adresse écrite.
    expect(key('setting-help-api_key'), findsOneWidget);
    expect(find.text('https://www.omdbapi.com/apikey.aspx'), findsOneWidget);
    expect(find.text(fr.settingHelpScan), findsOneWidget);
    expect(key('setting-help-show_box_office'), findsNothing);
    await tester.tap(key('setting-show_box_office'));
    await settle(tester);
    await tester.tap(key('settings-save'));
    await settle(tester);
    expect(backend.last('PATCH', '/api/extensions/tv.gloubi.omdb')!.json, {
      'settings': {'api_key': '••••••••', 'show_box_office': false},
    });
    await unmount(tester);
  });

  testWidgets('désactiver puis désinstaller (avec confirmation)',
      (tester) async {
    await open(tester);
    await tester.tap(key('ext-toggle-tv.gloubi.omdb'));
    await settle(tester);
    expect(backend.last('PATCH', '/api/extensions/tv.gloubi.omdb')!.json,
        {'enabled': false});

    await tester.tap(key('ext-uninstall-tv.gloubi.omdb'));
    await settle(tester);
    await tester.tap(key('confirm-yes'));
    await settle(tester);
    expect(backend.last('DELETE', '/api/extensions/tv.gloubi.omdb'), isNotNull);
    await unmount(tester);
  });

  testWidgets('carte de widget : textes, progression, boutons', (tester) async {
    final pressed = <String>[];
    await pumpTv(
      tester,
      Scaffold(
        body: ExtensionWidgetCard(
          name: 'Minuteur',
          content: const {
            'icon': 'timer',
            'title': 'Minuteur de veille',
            'primary': '12:00',
            'secondary': 'Pause à la fin du décompte',
            'progress': 0.4,
            'actions': [
              {'id': 'extend', 'label': '+15 min'},
              {'id': 'cancel', 'label': 'Annuler'},
            ],
          },
          onAction: pressed.add,
        ),
      ),
    );
    expect(find.text('12:00'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.tap(key('widget-action-extend'));
    expect(pressed, ['extend']);
  });

  test('disposition de l\'accueil lue dans theme.json', () {
    final l = HomeLayout.fromJson({
      'layout': 'hero',
      'widgets': 'bottom',
      'rows': ['series', 'movie'],
      'poster_scale': 1.1,
      'show_mascot': true,
    });
    expect(l.hero, isTrue);
    expect(l.widgets, WidgetPlacement.bottom);
    expect(l.rows, ['series', 'movie']);
    expect(l.posterScale, 1.1);
    expect(const HomeLayout().widgets, WidgetPlacement.top);
  });

  testWidgets('rangées de l\'accueil dans l\'ordre du thème', (tester) async {
    await pumpTv(
      tester,
      Scaffold(
        body: MediaRows(
          baseUrl: testBaseUrl,
          order: const ['series', 'movie'],
          items: const [
            {'id': 1, 'kind': 'movie', 'title': 'Film'},
            {'id': 2, 'kind': 'series', 'title': 'Série'},
          ],
        ),
      ),
    );
    final series = tester.getTopLeft(find.text(fr.sectionSeries)).dy;
    final movies = tester.getTopLeft(find.text(fr.sectionMovies)).dy;
    expect(series, lessThan(movies));
  });
}
