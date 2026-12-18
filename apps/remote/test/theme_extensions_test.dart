// Thème partagé avec la TV (synchro par le profil) et gestion des
// extensions depuis le menu du profil.
import 'package:design_system/design_system.dart';
import 'package:epikodi_remote/settings/extensions_screen.dart' show openLink;
import 'package:epikodi_remote/theme_sync.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

const adult = {
  'kind': 'account',
  'id': 1,
  'name': 'Noé',
  'icon': 'avatar_01',
  'language': 'fr',
  'age': 30,
  'is_restricted': false,
};

const guest = {
  'kind': 'guest',
  'id': null,
  'name': 'Invité',
  'icon': null,
  'language': 'fr',
  'age': 0,
  'is_restricted': true,
};

Map<String, dynamic> session(Object? profile) => {
      ...readFixture('session/current.json') as Map<String, dynamic>,
      'profile': profile,
    };

/// Faux cœur : deux thèmes, le profil sur [current].
void serveThemes(FixtureBackend backend, {required String Function() current}) {
  final themes = {
    'default': {
      'id': 'default',
      'name': 'Nuit',
      'colors': {'primary': '#3D7BFF', 'background': '#0B0D12'},
    },
    'alternative': {
      'id': 'alternative',
      'name': 'Aurore',
      'colors': {'primary': '#FF6600', 'background': '#1A0F08'},
      'shape': {'radius': 20},
    },
  };
  backend
    ..on(
        'GET',
        '/api/me/preferences',
        (_) => (
              200,
              {
                'preferences': {'theme': current()}
              }
            ))
    ..on(
        'GET',
        '/api/themes',
        (_) => (
              200,
              {
                'themes': [
                  for (final t in themes.values)
                    {'id': t['id'], 'name': t['name'], 'description': ''},
                ]
              }
            ))
    ..on(
        'GET', '/api/themes/{id}', (r) => (200, themes[r.path.split('/').last]))
    ..on('PATCH', '/api/me/preferences', (_) => (200, {'ok': true}));
}

Future<void> openMenuItem(WidgetTester tester, String action) async {
  await tester.tap(find.byKey(const ValueKey('profile-menu')));
  await settle(tester);
  await tester.tap(find.byKey(ValueKey('menu-$action')));
  await tester.pumpAndSettle(const Duration(milliseconds: 50));
  await settle(tester);
}

Color screenBackground(WidgetTester tester) =>
    tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor!;

void main() {
  group('thème (le même que la TV)', () {
    test('lit theme.json : couleurs, arrondis, valeurs absentes gardées', () {
      final t = ThemeSpec.fromJson({
        'id': 'x',
        'name': 'X',
        'colors': {'primary': '#FF6600', 'text': 'pas une couleur'},
        'typography': {'scale': 1.1, 'heading_weight': 800},
        'shape': {'radius': 20},
      });
      expect(t.palette.primary, const Color(0xFFFF6600));
      expect(t.palette.text, AppPalette.night.text, reason: 'illisible');
      expect(t.palette.background, AppPalette.night.background);
      expect(t.radius, 20);
      expect(t.scale, 1.1);
      expect(t.headingWeight, FontWeight.w800);
    });

    testWidgets('le thème du profil est appliqué, et suit la TV',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      var current = 'alternative';
      serveThemes(world.backend, current: () => current);
      await pumpRemote(tester, world);

      expect(AppColors.primary, const Color(0xFFFF6600));
      expect(AppRadius.base, 20);
      // L'écran déjà affiché a été reconstruit avec les nouvelles couleurs.
      expect(screenBackground(tester), const Color(0xFF1A0F08));

      // Thème changé sur la TV : le cœur prévient, le téléphone suit.
      current = 'default';
      world.events.emit({'type': 'preferences.changed', 'profile_id': 2});
      await settle(tester);
      expect(AppColors.primary, const Color(0xFF3D7BFF));
      expect(screenBackground(tester), const Color(0xFF0B0D12));
      await unmount(tester);
    });

    testWidgets('invité ou aucun profil : thème de base, sans le demander',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      serveThemes(world.backend, current: () => 'alternative');
      world.backend.on('GET', '/api/session', (_) => (200, session(guest)));
      await pumpRemote(tester, world);
      expect(world.backend.calls('GET', '/api/me/preferences'), isEmpty);
      expect(AppColors.palette, AppPalette.night);

      // Un compte choisi sur la TV : son thème arrive.
      world.events.emit({'type': 'profile.changed', 'profile': adult});
      await settle(tester);
      expect(AppColors.primary, const Color(0xFFFF6600));

      // Retour à « Qui regarde ? » : thème de base.
      world.events.emit({'type': 'profile.changed', 'profile': null});
      await settle(tester);
      expect(AppColors.palette, AppPalette.night);
      await unmount(tester);
    });

    testWidgets('menu Thème : choisir un thème l\'enregistre pour le profil',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      serveThemes(world.backend, current: () => 'default');
      await pumpRemote(tester, world);
      await openMenuItem(tester, 'theme');

      expect(find.byKey(const ValueKey('theme-default')), findsOneWidget);
      expect(find.text('Aurore'), findsOneWidget);
      expect(find.text(fr.themeCurrent), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('theme-alternative')));
      await settle(tester);
      expect(world.backend.last('PATCH', '/api/me/preferences')!.json,
          {'theme': 'alternative'});
      expect(find.text(fr.themeApplied('Aurore')), findsOneWidget);
      await unmount(tester);
    });
  });

  group('extensions', () {
    Map<String, dynamic> installed({bool enabled = true}) => {
          'id': 'demo.meteo',
          'name': 'Météo',
          'version': '1.0.0',
          'type': 'widget',
          'enabled': enabled,
          'status': 'ok',
          'last_error': null,
          'permissions': [
            {'id': 'network', 'description': 'Internet', 'granted': true}
          ],
          'settings': {'ville': 'Paris'},
          'settings_schema': [
            {'key': 'ville', 'label': 'Ville', 'type': 'text'},
            {
              'key': 'api_key',
              'label': 'Clé',
              'type': 'secret',
              'help_url': 'https://exemple.org/cle'
            },
          ],
        };
    final catalog = {
      'id': 'demo.archive',
      'name': 'Archive',
      'version': '0.2.0',
      'author': 'Démo',
      'description': 'Films libres',
      'type': 'source',
      'permissions': [
        {'id': 'network', 'description': 'Accès à internet', 'granted': false}
      ],
      'domains': ['archive.org'],
      'path': 'catalog/archive',
      'installed_version': null,
    };

    void serveExtensions(FixtureBackend backend) {
      backend
        ..on('GET', '/api/session', (_) => (200, session(adult)))
        ..on(
            'GET',
            '/api/extensions',
            (_) => (
                  200,
                  {
                    'extensions': [installed()]
                  }
                ))
        ..on(
            'GET',
            '/api/extensions/catalog',
            (_) => (
                  200,
                  {
                    'extensions': [catalog]
                  }
                ))
        ..on('PATCH', '/api/extensions/{id}',
            (_) => (200, installed(enabled: false)))
        ..on('POST', '/api/extensions', (_) => (201, installed()));
    }

    testWidgets('réservées aux adultes dans le menu', (tester) async {
      final world = TestWorld(saved: savedPairing());
      await pumpRemote(tester, world); // Léa, 10 ans
      await tester.tap(find.byKey(const ValueKey('profile-menu')));
      await settle(tester);
      expect(find.byKey(const ValueKey('menu-theme')), findsOneWidget);
      expect(find.byKey(const ValueKey('menu-extensions')), findsNothing);
      await unmount(tester);
    });

    testWidgets('désactiver, régler et installer (avec les permissions)',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      serveExtensions(world.backend);
      await pumpRemote(tester, world);
      await openMenuItem(tester, 'extensions');

      expect(find.text('Météo'), findsOneWidget);
      expect(find.text('Archive'), findsOneWidget);

      // Désactiver.
      await tester.tap(find.byKey(const ValueKey('ext-toggle-demo.meteo')));
      await settle(tester);
      expect(world.backend.last('PATCH', '/api/extensions/demo.meteo')!.json,
          {'enabled': false});
      expect(find.text(fr.extensionDisabled('Météo')), findsOneWidget);

      // Réglages : formulaire généré, seule la valeur changée est envoyée.
      await tester.tap(find.byKey(const ValueKey('ext-settings-demo.meteo')));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      // « Obtenir une clé » ouvre la page indiquée par l'extension.
      final opened = <Uri>[];
      final original = openLink;
      openLink = (u) async {
        opened.add(u);
        return true;
      };
      addTearDown(() => openLink = original);
      expect(find.byKey(const ValueKey('setting-help-ville')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('setting-help-api_key')));
      expect(opened, [Uri.parse('https://exemple.org/cle')]);
      await tester.enterText(
          find.byKey(const ValueKey('setting-ville')), 'Lyon');
      await tester.tap(find.byKey(const ValueKey('settings-save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      await settle(tester);
      expect(world.backend.last('PATCH', '/api/extensions/demo.meteo')!.json, {
        'settings': {'ville': 'Lyon'}
      });

      // Installer : les permissions d'abord ; refuser n'installe rien.
      await tester.tap(find.byKey(const ValueKey('install-demo.archive')));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(find.text(fr.networkDomains('archive.org')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('permissions-refuse')));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(world.backend.calls('POST', '/api/extensions'), isEmpty);

      await tester.tap(find.byKey(const ValueKey('install-demo.archive')));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      await tester.tap(find.byKey(const ValueKey('permissions-accept')));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      await settle(tester);
      expect(world.backend.last('POST', '/api/extensions')!.json, {
        'path': 'catalog/archive',
        'accept_permissions': ['network'],
      });
      await unmount(tester);
    });

    testWidgets('refus du cœur (compte restreint) : message affiché',
        (tester) async {
      final world = TestWorld(saved: savedPairing());
      serveExtensions(world.backend);
      world.backend.fail('GET', '/api/extensions/catalog',
          status: 403, code: 'admin_required', message: 'Réservé aux adultes.');
      await pumpRemote(tester, world);
      await openMenuItem(tester, 'extensions');
      expect(find.text('Réservé aux adultes.'), findsOneWidget);
      await unmount(tester);
    });
  });
}
