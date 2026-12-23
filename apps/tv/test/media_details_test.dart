import 'dart:math' as math;

// Fiche d'un média (popup) : infos, Lecture, favoris et « À regarder ».
import 'package:design_system/design_system.dart';
import 'package:epikodi_tv/api/api.dart';
import 'package:epikodi_tv/library/library_screen.dart';
import 'package:epikodi_tv/library/media_details.dart';
import 'package:epikodi_tv/remote/remote_keys.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

Map<String, dynamic> get marc => Map<String, dynamic>.of(
    readFixture('session/select_response.json')['profile']);

Map<String, dynamic> get detailFixture => Map<String, dynamic>.of(
    readFixture('media/get_response.json') as Map<String, dynamic>);

WidgetTester? tester0;

void main() {
  late FixtureBackend backend;
  setUp(() => backend = FixtureBackend());

  Finder dialog() => find.byKey(const ValueKey('media-details'));
  Finder inDialog(Finder f) => find.descendant(of: dialog(), matching: f);
  Finder action(String name) => find.byKey(ValueKey('details-$name'));

  String? focusedLabel() => FocusManager.instance.primaryFocus?.context
      ?.findAncestorWidgetOfExactType<FocusableCard>()
      ?.semanticLabel;

  String? actionLabel(WidgetTester tester, String name) => tester
      .widget<FocusableCard>(find.descendant(
          of: action(name), matching: find.byType(FocusableCard)))
      .semanticLabel;

  Future<void> pumpLibrary(WidgetTester tester,
      {Map<String, dynamic>? profile,
      Size size = const Size(1920, 1080),
      double barInset = 0,
      bool reducedMotion = true}) async {
    await pumpTv(
      tester,
      LibraryScreen(
        api: Api(fixtureClient(backend).http),
        profile: profile ?? marc,
        onChangeProfile: () {},
        onBackToPairing: () {},
      ),
      size: size,
      reducedMotion: reducedMotion,
      // Barre de musique réduite : sa place en bas (MediaQuery.padding).
      wrap: barInset == 0
          ? null
          : (child) => Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(padding: EdgeInsets.only(bottom: barInset)),
                  child: child,
                ),
              ),
    );
    await settle(tester);
  }

  /// Ouvre la fiche de Sintel (id 2), comme la fixture get_response.
  Future<void> openSintel(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('media-2')));
    await settle(tester);
    await tester.pumpAndSettle();
  }

  group('Api', () {
    late Api api;
    setUp(() => api = Api(fixtureClient(backend).http));

    test('fetchMediaDetail : GET /api/media/{id}', () async {
      final d = await api.fetchMediaDetail(2);
      expect(backend.last('GET', '/api/media/2'), isNotNull);
      expect(d['overview'], isA<String>());
      expect(d['in_favorites'], isFalse);
      expect(d['in_watchlist'], isTrue);
    });

    test('la fiche a tous les champs d\'un élément de la liste', () {
      final item = (readFixture('media/list.json')['items'] as List).first
          as Map<String, dynamic>;
      expect(detailFixture.keys, containsAll(item.keys));
      expect(detailFixture.keys,
          containsAll(['overview', 'in_favorites', 'in_watchlist']));
    });

    test('setInList : PUT pour ajouter, DELETE pour retirer', () async {
      await api.setInList(2, 'favorite', true);
      expect(backend.last('PUT', '/api/media/2/favorite'), isNotNull);
      await api.setInList(2, 'watchlist', false);
      expect(backend.last('DELETE', '/api/media/2/watchlist'), isNotNull);
      expect(backend.routeFor('PUT', '/api/media/2/favorite')!.errorCodes,
          contains('guest_forbidden'));
    });
  });

  test('durée : minutes, puis heures et minutes', () {
    expect(formatDuration(fr, 596), '10 min');
    expect(formatDuration(fr, 6000), '1 h 40 min');
    // Son, ou moins d'une minute : à la seconde (jamais « 0 min »).
    expect(formatDuration(fr, 12), '0:12');
    expect(formatDuration(fr, 215, kind: 'track'), '3:35');
    expect(formatDuration(fr, 3735, kind: 'album'), '1:02:15');
    expect(formatDuration(en, 3600), '1 h 0 min');
  });

  group('popup', () {
    testWidgets('OK sur une affiche : fiche avec les infos du média',
        (tester) async {
      await pumpLibrary(tester);
      expect(dialog(), findsNothing);
      await openSintel(tester);

      expect(dialog(), findsOneWidget);
      expect(backend.last('GET', '/api/media/2'), isNotNull);
      expect(inDialog(find.text('Sintel')), findsOneWidget);
      expect(inDialog(find.text('2010')), findsOneWidget);
      expect(inDialog(find.text(fr.kindMovie)), findsOneWidget);
      expect(inDialog(find.text('15 min')), findsOneWidget, reason: '888 s');
      expect(inDialog(find.text(fr.ageRating(10))), findsOneWidget);
      expect(inDialog(find.text('Animation')), findsOneWidget);
      expect(inDialog(find.text('Fantastique')), findsOneWidget);
      expect(inDialog(find.text(detailFixture['overview'] as String)),
          findsOneWidget);

      // Lecture a le focus ; les listes reflètent la fiche du serveur.
      // Sintel a une position enregistrée : « Reprendre » (#24).
      expect(focusedLabel(), fr.resumeAt('5 min'));
      expect(actionLabel(tester, 'favorite'), fr.addFavorite);
      expect(actionLabel(tester, 'watchlist'), fr.inWatchlist);
    });

    testWidgets('télécommande : OK ouvre la fiche, Retour la ferme',
        (tester) async {
      await pumpLibrary(tester);
      final r = RemoteKeyHandler(GlobalKey<NavigatorState>());
      r.press('ok'); // première affiche : Big Buck Bunny
      await settle(tester);
      await tester.pumpAndSettle();
      expect(dialog(), findsOneWidget);
      expect(backend.last('GET', '/api/media/1'), isNotNull);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(dialog(), findsNothing);
      expect(focusedLabel(), 'Big Buck Bunny', reason: 'focus rendu');
    });

    testWidgets('Favoris : PUT puis DELETE, le bouton suit', (tester) async {
      await pumpLibrary(tester);
      await openSintel(tester);
      await tester.tap(action('favorite'));
      await settle(tester);
      expect(backend.last('PUT', '/api/media/2/favorite'), isNotNull);
      expect(actionLabel(tester, 'favorite'), fr.inFavorites);

      await tester.tap(action('favorite'));
      await settle(tester);
      expect(backend.last('DELETE', '/api/media/2/favorite'), isNotNull);
      expect(actionLabel(tester, 'favorite'), fr.addFavorite);
    });

    testWidgets('icônes : « + » pour À regarder, cœur pour les favoris',
        (tester) async {
      backend.on('GET', '/api/media/{id}',
          (_) => (200, {...detailFixture, 'in_watchlist': false}));
      await pumpLibrary(tester);
      await openSintel(tester);
      Finder icon(String name, IconData i) =>
          find.descendant(of: action(name), matching: find.byIcon(i));
      expect(icon('watchlist', Icons.add_rounded), findsOneWidget);
      expect(icon('favorite', Icons.favorite_border_rounded), findsOneWidget);

      await tester.tap(action('watchlist'));
      await settle(tester);
      await tester.tap(action('favorite'));
      await settle(tester);
      expect(icon('watchlist', Icons.check_rounded), findsOneWidget);
      expect(icon('favorite', Icons.favorite_rounded), findsOneWidget);
    });

    testWidgets('« À regarder » : retirer envoie DELETE', (tester) async {
      await pumpLibrary(tester);
      await openSintel(tester);
      await tester.tap(action('watchlist'));
      await settle(tester);
      expect(backend.last('DELETE', '/api/media/2/watchlist'), isNotNull);
      expect(actionLabel(tester, 'watchlist'), fr.addWatchlist);
    });

    testWidgets('erreur du serveur : bouton remis comme avant, message',
        (tester) async {
      backend.fail('PUT', '/api/media/{id}/favorite',
          status: 403, code: 'guest_forbidden', message: 'Pas de favoris.');
      await pumpLibrary(tester);
      await openSintel(tester);
      await tester.tap(action('favorite'));
      await settle(tester);
      expect(actionLabel(tester, 'favorite'), fr.addFavorite);
      expect(inDialog(find.text('Pas de favoris.')), findsOneWidget);
    });

    testWidgets('Lecture sans lecteur branché : message', (tester) async {
      await pumpTv(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showMediaDetails(context,
                api: Api(fixtureClient(backend).http), item: detailFixture),
            child: const Text('ouvrir'),
          ),
        ),
      );
      await tester.tap(find.text('ouvrir'));
      await settle(tester);
      await tester.pumpAndSettle();
      await tester.tap(action('play'));
      await tester.pump();
      expect(inDialog(find.text(fr.playSoon)), findsOneWidget);
    });

    testWidgets('fichier disparu : avertissement, Lecture désactivée',
        (tester) async {
      backend.on('GET', '/api/media/{id}',
          (_) => (200, {...detailFixture, 'id': 5, 'status': 'missing'}));
      await pumpLibrary(tester);
      await tester.tap(find.byKey(const ValueKey('media-5')));
      await settle(tester);
      await tester.pumpAndSettle();
      expect(inDialog(find.text(fr.fileMissing)), findsOneWidget);
      await tester.tap(action('play'));
      await tester.pump();
      expect(inDialog(find.text(fr.playSoon)), findsNothing);
    });

    testWidgets('sans résumé ni classification', (tester) async {
      backend.on(
          'GET',
          '/api/media/{id}',
          (_) =>
              (200, {...detailFixture, 'overview': null, 'age_rating': null}));
      await pumpLibrary(tester);
      await openSintel(tester);
      expect(inDialog(find.text(fr.noOverview)), findsOneWidget);
      expect(inDialog(find.text(fr.notRated)), findsOneWidget);
    });

    testWidgets('fiche introuvable : message, Lecture reste possible',
        (tester) async {
      backend.fail('GET', '/api/media/{id}',
          status: 404, code: 'media_not_found', message: 'Introuvable.');
      await pumpLibrary(tester);
      await openSintel(tester);
      expect(inDialog(find.text('Introuvable.')), findsOneWidget);
      expect(inDialog(find.text('Sintel')), findsOneWidget,
          reason: 'infos de la liste');
    });

    testWidgets('invité : « + » et cœur gardés par la TV pour la session',
        (tester) async {
      final guest = {'kind': 'guest', 'id': null, 'name': null};
      await pumpLibrary(tester, profile: guest);
      await openSintel(tester);
      expect(action('watchlist'), findsOneWidget);
      expect(action('favorite'), findsOneWidget);

      await tester.tap(action('favorite'));
      await settle(tester);
      expect(actionLabel(tester, 'favorite'), fr.inFavorites);
      expect(backend.calls('PUT', '/api/media/{id}/favorite'), isEmpty,
          reason: 'rien envoyé au serveur');

      await tester.tap(action('close'));
      await settle(tester);
      await tester.pumpAndSettle();

      // Page Favoris : le média, sans requête au serveur.
      final before = backend.calls('GET', '/api/media').length;
      await tester.tap(find.byKey(const ValueKey('nav-favorites')));
      await settle(tester);
      expect(backend.calls('GET', '/api/media').length, before);
      expect(find.byKey(const ValueKey('media-2')), findsOneWidget);

      // La fiche se souvient du favori (même si le serveur dit non).
      await openSintel(tester);
      expect(actionLabel(tester, 'favorite'), fr.inFavorites);
      expect(actionLabel(tester, 'watchlist'), fr.addWatchlist,
          reason: 'fixture dit in_watchlist, mais invité : liste de la TV');
    });

    testWidgets('invité : nouvelle session (autre profil) = listes vides',
        (tester) async {
      final guest = {'kind': 'guest', 'id': null, 'name': null};
      await pumpLibrary(tester, profile: guest);
      await openSintel(tester);
      await tester.tap(action('watchlist'));
      await settle(tester);
      await tester.tap(action('close'));
      await tester.pumpAndSettle();

      await pumpTv(tester, const SizedBox()); // on quitte la médiathèque
      await pumpLibrary(tester, profile: guest);
      await tester.tap(find.byKey(const ValueKey('nav-watchlist')));
      await settle(tester);
      expect(find.text(fr.emptyWatchlist), findsOneWidget);
    });

    testWidgets('hauteur de la fiche = celle de l\'affiche (carrée en musique)',
        (tester) async {
      Future<(Size, Size)> sizes(int id) async {
        await tester.tap(find.byKey(ValueKey('media-$id')));
        await settle(tester);
        await tester.pumpAndSettle();
        final poster =
            tester.getSize(find.byKey(const ValueKey('details-poster')));
        final card = tester.getSize(dialog());
        await tester.tap(action('close'));
        await tester.pumpAndSettle();
        return (poster, card);
      }

      backend.on('GET', '/api/media/{id}', (r) {
        final id = int.parse(r.path.split('/').last);
        final item = (readFixture('media/list.json')['items'] as List)
            .cast<Map<String, dynamic>>()
            .firstWhere((m) => m['id'] == id);
        return (
          200,
          {
            ...item,
            if (id == 7) 'kind': 'track',
            'overview': 'Résumé.',
            'in_favorites': false,
            'in_watchlist': false
          }
        );
      });
      // Un morceau (pas un artiste, qui s'ouvre en page) : pochette carrée.
      backend.on('GET', '/api/media', (_) {
        final list = Map<String, dynamic>.of(
            readFixture('media/list.json') as Map<String, dynamic>);
        list['items'] = [
          for (final m in (list['items'] as List).cast<Map<String, dynamic>>())
            m['id'] == 7 ? {...m, 'kind': 'track'} : m,
        ];
        return (200, list);
      });
      await pumpLibrary(tester);
      final (moviePoster, movieCard) = await sizes(1);
      await tester.tap(find.byKey(const ValueKey('nav-music')));
      await settle(tester);
      final (musicPoster, musicCard) = await sizes(7);

      expect(moviePoster.height / moviePoster.width, closeTo(1.5, 0.01));
      expect(musicPoster.height, closeTo(musicPoster.width, 0.01),
          reason: 'pochette carrée');
      // Aucun vide sous l'affiche : la fiche = affiche + marges intérieures.
      // Pochette carrée, plus basse que le texte (trois lignes de résumé,
      // boutons) : la fiche prend la hauteur du texte, pas moins.
      const chrome = 2 * 32.0 + 4; // padding + bordure
      expect(movieCard.height, closeTo(moviePoster.height + chrome, 1));
      expect(musicCard.height,
          greaterThanOrEqualTo(musicPoster.height + chrome - 1));
      expect(musicCard.height, lessThanOrEqualTo(movieCard.height));
    });

    testWidgets(
        'Reprendre, Recommencer, « + » et cœur : même hauteur, '
        'sur une ligne', (tester) async {
      await pumpLibrary(tester);
      await openSintel(tester);
      final play = tester.getRect(action('play'));
      final restart = tester.getRect(action('restart'));
      expect(restart.height, closeTo(play.height, 0.5));
      expect(restart.width, closeTo(restart.height, 0.5), reason: 'rond');
      expect(restart.center.dy, closeTo(play.center.dy, 0.5));
      final plus = tester.getRect(action('watchlist'));
      final heart = tester.getRect(action('favorite'));
      expect(plus.height, closeTo(play.height, 0.5));
      expect(heart.height, closeTo(play.height, 0.5));
      expect(plus.width, closeTo(plus.height, 0.5), reason: 'rond');
      expect(plus.center.dy, closeTo(play.center.dy, 0.5));
      expect(heart.center.dy, closeTo(play.center.dy, 0.5));
    });

    testWidgets('petite fenêtre : boutons toujours visibles dans la fiche',
        (tester) async {
      backend.on(
          'GET',
          '/api/media/{id}',
          (_) => (
                200,
                {
                  ...detailFixture,
                  'overview': 'Très long résumé. ' * 60,
                }
              ));
      await pumpLibrary(tester, size: const Size(960, 540));
      await tester.tap(find.byKey(const ValueKey('media-1')));
      await settle(tester);
      await tester.pumpAndSettle();
      final card = tester.getRect(dialog());
      for (final a in ['play', 'restart', 'watchlist', 'favorite']) {
        final r = tester.getRect(action(a));
        expect(card.contains(r.topLeft) && card.contains(r.bottomRight), isTrue,
            reason: a);
        expect(r.bottom, lessThanOrEqualTo(540));
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('retiré des favoris depuis Favoris : la liste se recharge',
        (tester) async {
      await pumpLibrary(tester);
      await tester.tap(find.byKey(const ValueKey('nav-favorites')));
      await settle(tester);
      final before = backend.calls('GET', '/api/media').length;

      await openSintel(tester);
      await tester.tap(action('favorite'));
      await settle(tester);
      await tester.tap(action('close'));
      await settle(tester);
      await tester.pumpAndSettle();
      expect(dialog(), findsNothing);
      expect(backend.calls('GET', '/api/media').length, before + 1);
      expect(backend.last('GET', '/api/media')!.query, {'list': 'favorites'});
    });

    testWidgets('fermer sans rien changer : pas de rechargement',
        (tester) async {
      await pumpLibrary(tester);
      final before = backend.calls('GET', '/api/media').length;
      await openSintel(tester);
      await tester.tap(action('close'));
      await tester.pumpAndSettle();
      expect(dialog(), findsNothing);
      expect(backend.calls('GET', '/api/media').length, before);
    });

    /// Ce que renvoie OMDb pour Pulp Fiction (fiche non identifiée).
    Map<String, dynamic> pulpExtra() => {
          'extension_id': 'tv.gloubi.omdb',
          'provider': 'OMDb',
          'overview': 'The lives of two mob hitmen, a boxer, a gangster and '
              'his wife intertwine in four tales of violence and redemption.',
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

    for (final size in const [
      Size(1815, 1052),
      Size(1920, 1080),
      Size(1280, 720),
      Size(960, 540),
    ]) {
      testWidgets(
          'notes OMDb, récompenses sur deux lignes : rien ne déborde '
          '(${size.width.round()}×${size.height.round()})', (tester) async {
        backend.on(
            'GET',
            '/api/media/{id}/extra',
            (_) => (
                  200,
                  {
                    'media_id': 2,
                    'extra': [pulpExtra()]
                  }
                ));
        final logs = <String>[];
        final old = FlutterError.onError;
        FlutterError.onError = (d) {
          logs.add(d.toString());
          old?.call(d);
        };
        addTearDown(() => FlutterError.onError = old);
        await pumpLibrary(tester, size: size);
        await tester.tap(find.byKey(const ValueKey('media-1')));
        await settle(tester);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('details-extra-tv.gloubi.omdb')),
            findsOneWidget);
        expect(tester.takeException(), isNull, reason: logs.join('\n'));
        final card = tester.getRect(dialog());
        expect(card.bottom, lessThanOrEqualTo(size.height));
        // Tout sur une seule ligne de pastilles (qui défile si besoin) :
        // rien n'est retiré, même sur un petit écran.
        expect(find.text('92 %'), findsOneWidget);
        expect(find.text(fr.extraAwards), findsOneWidget);
        expect(find.text(fr.extraBoxOffice), findsOneWidget);
        // Titre et boutons toujours dans la fiche.
        final play = tester.getRect(action('play'));
        expect(card.contains(play.bottomRight), isTrue);
      });
    }

    testWidgets('pas de résumé : celui d\'OMDb, sinon « aucun résumé »',
        (tester) async {
      backend
        ..on('GET', '/api/media/{id}',
            (_) => (200, {...detailFixture, 'overview': null}))
        ..on(
            'GET',
            '/api/media/{id}/extra',
            (_) => (
                  200,
                  {
                    'media_id': 2,
                    'extra': [pulpExtra()]
                  }
                ));
      await pumpLibrary(tester);
      await openSintel(tester);
      expect(inDialog(find.text(pulpExtra()['overview'] as String)),
          findsOneWidget);
      expect(inDialog(find.text(fr.noOverview)), findsNothing);
    });

    testWidgets(
        'long résumé : trois lignes, « Lire la suite » à la télécommande',
        (tester) async {
      backend.on(
          'GET',
          '/api/media/{id}',
          (_) => (
                200,
                {...detailFixture, 'overview': 'Une longue histoire. ' * 80}
              ));
      await pumpLibrary(tester);
      await openSintel(tester);
      Text overview() => tester.widget<Text>(
          inDialog(find.byKey(const ValueKey('details-overview'))));
      expect(overview().maxLines, 3);
      expect(inDialog(find.text(fr.readMore)), findsOneWidget);
      // Le bouton est dans la partie visible (pas sous le pli).
      final more = tester.getRect(inDialog(find.text(fr.readMore)));
      final playTop = tester.getRect(action('play')).top;
      expect(more.bottom, lessThanOrEqualTo(playTop));
      expect(
          tester
              .getRect(inDialog(find.byKey(const ValueKey('details-overview'))))
              .top,
          greaterThan(tester.getRect(dialog()).top));
      await tester.tap(inDialog(find.text(fr.readMore)));
      await settle(tester);
      await tester.pumpAndSettle();
      // Le résumé complet s'ouvre en bas de la fiche, sur toute la largeur,
      // et prend le focus (la fiche défile jusqu'à lui).
      final full =
          inDialog(find.byKey(const ValueKey('details-overview-full')));
      expect(full, findsOneWidget);
      expect(overview().maxLines, 3);
      final card = tester.getRect(dialog());
      final fullRect = tester.getRect(full);
      expect(fullRect.width, greaterThan(card.width * 0.85));
      expect(fullRect.top, greaterThan(tester.getRect(action('play')).top));
      expect(
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<FocusableCard>()
              ?.key,
          const ValueKey('details-overview-full'));
      expect(fullRect.top, lessThan(1080));
      expect(inDialog(find.text(fr.readLess)), findsOneWidget);

      // « Réduire » : le résumé complet disparaît.
      await tester.ensureVisible(inDialog(find.text(fr.readLess)));
      await tester.tap(inDialog(find.text(fr.readLess)));
      await settle(tester);
      expect(full, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'avec le bandeau OMDb : trois lignes de résumé et « Lire la suite » '
        'visibles au-dessus des boutons', (tester) async {
      backend
        ..on(
            'GET',
            '/api/media/{id}',
            (_) => (
                  200,
                  {...detailFixture, 'overview': 'Une longue histoire. ' * 80}
                ))
        ..on(
            'GET',
            '/api/media/{id}/extra',
            (_) => (
                  200,
                  {
                    'media_id': 2,
                    'extra': [pulpExtra()]
                  }
                ));
      await pumpLibrary(tester, size: const Size(1815, 1052));
      await tester.tap(find.byKey(const ValueKey('media-1')));
      await settle(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('details-extra-tv.gloubi.omdb')),
          findsOneWidget);
      final overview = tester
          .getRect(inDialog(find.byKey(const ValueKey('details-overview'))));
      final more = tester.getRect(inDialog(find.text(fr.readMore)));
      final play = tester.getRect(action('play'));
      // Trois lignes entières (pas une seule), le bouton juste dessous,
      // puis les boutons de lecture : rien de caché sous le pli.
      expect(overview.height, greaterThan(2.5 * 28));
      expect(more.top, greaterThanOrEqualTo(overview.bottom - 1));
      expect(more.bottom, lessThanOrEqualTo(play.top));
      final shown = tester
          .widget<Text>(
              inDialog(find.byKey(const ValueKey('details-overview'))))
          .data!;
      expect(shown, endsWith('.'), reason: 'coupé en fin de phrase');
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'écran à 125 % avec la barre et beaucoup d\'infos OMDb : le résumé '
        'n\'est pas écrasé, les notes restent, le reste se rejoint au focus',
        (tester) async {
      const bar = 92.0;
      backend
        ..on(
            'GET',
            '/api/media/{id}',
            (_) => (
                  200,
                  {...detailFixture, 'overview': 'Une longue histoire. ' * 80}
                ))
        ..on(
            'GET',
            '/api/media/{id}/extra',
            (_) => (
                  200,
                  {
                    'media_id': 2,
                    'extra': [pulpExtra()]
                  }
                ));
      await pumpLibrary(tester, size: const Size(1490, 845), barInset: bar);
      await tester.tap(find.byKey(const ValueKey('media-1')));
      await settle(tester);
      await tester.pumpAndSettle();
      final card = tester.getRect(dialog());
      expect(card.bottom, lessThanOrEqualTo(845 - bar));
      final overview = tester
          .getRect(inDialog(find.byKey(const ValueKey('details-overview'))));
      final more = tester.getRect(inDialog(find.text(fr.readMore)));
      final play = tester.getRect(action('play'));
      expect(overview.height, greaterThan(2.5 * 28), reason: 'trois lignes');
      expect(overview.top, greaterThan(card.top));
      expect(more.bottom, lessThanOrEqualTo(play.top));
      expect(play.bottom, lessThanOrEqualTo(card.bottom));
      // Les notes sont là (version courte) ; on y descend à la télécommande.
      expect(find.text('92 %'), findsOneWidget);
      final focus =
          find.byKey(const ValueKey('details-extra-focus-tv.gloubi.omdb'));
      expect(focus, findsOneWidget);
      Focus.of(tester.element(
              find.descendant(of: focus, matching: find.byType(ExtraInfo))))
          .requestFocus();
      await tester.pumpAndSettle();
      expect(
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<FocusableCard>()
              ?.key,
          const ValueKey('details-extra-focus-tv.gloubi.omdb'));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('92 %')).bottom,
          lessThanOrEqualTo(card.bottom));
      expect(tester.takeException(), isNull);
    });

    group('bandeau OMDb sur une ligne', () {
      void serve(Map<String, dynamic> extra) => backend.on(
          'GET',
          '/api/media/{id}/extra',
          (_) => (
                200,
                {
                  'media_id': 2,
                  'extra': [extra]
                }
              ));
      // Animations actives : la grille apparaît, puis la fiche s'ouvre.
      Future<void> openAnimated(WidgetTester tester) async {
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.tap(find.byKey(const ValueKey('media-1')));
      }

      double top(String text) => tester0!.getRect(find.text(text).first).top;

      testWidgets('trop long : il défile en boucle, sur une seule ligne',
          (tester) async {
        tester0 = tester;
        serve(pulpExtra());
        await pumpLibrary(tester,
            size: const Size(1280, 720), reducedMotion: false);
        await openAnimated(tester);
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        final strip = find.byKey(const ValueKey('extra-strip-scroll'));
        expect(strip, findsOneWidget);
        // Une ligne : notes et récompenses à la même hauteur.
        expect(top(fr.extraAwards), lessThan(top('92 %')));
        expect((top(fr.extraAwards) - top('IMDb')).abs(), lessThan(40));
        final scroll =
            find.descendant(of: strip, matching: find.byType(Scrollable));
        double offset() =>
            tester.state<ScrollableState>(scroll).position.pixels;
        final before = offset();
        await tester.pump(const Duration(seconds: 2));
        expect(offset(), greaterThan(before), reason: 'il avance tout seul');
        // Une copie suit, pour boucler sans trou.
        expect(find.text('92 %'), findsNWidgets(2));
        // Fermer la fiche arrête le défilement (pas de minuterie qui reste).
        await tester.tap(action('close'));
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(strip, findsNothing);
      });

      testWidgets('animations désactivées : rien ne bouge, retour à la ligne',
          (tester) async {
        tester0 = tester;
        serve(pulpExtra());
        await pumpLibrary(tester, size: const Size(1280, 720));
        await tester.tap(find.byKey(const ValueKey('media-1')));
        await settle(tester);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('extra-strip-wrap')), findsOneWidget);
        expect(find.byKey(const ValueKey('extra-strip-scroll')), findsNothing);
        expect(find.text(fr.extraAwards), findsOneWidget);
      });

      testWidgets('tout tient : les pastilles se partagent la largeur',
          (tester) async {
        tester0 = tester;
        serve({
          ...pulpExtra(),
          'awards': null,
          'box_office': null,
          'certification': null
        });
        await pumpLibrary(tester, reducedMotion: false);
        await openAnimated(tester);
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.byKey(const ValueKey('extra-strip-scroll')), findsNothing);
        final row = tester.getRect(
            find.byKey(const ValueKey('details-extra-tv.gloubi.omdb')));
        // Les pastilles s'étirent : la dernière finit au bord du bandeau.
        final right = find
            .descendant(
                of: find.byKey(const ValueKey('details-extra-tv.gloubi.omdb')),
                matching: find.byType(Expanded))
            .evaluate()
            .map((e) => tester.getRect(find.byWidget(e.widget)).right)
            .reduce(math.max);
        expect(right, closeTo(row.right, 1));
        expect(find.text('92 %'), findsOneWidget);
      });
    });

    testWidgets('barre de musique affichée : la fiche reste au-dessus',
        (tester) async {
      const bar = 92.0;
      // Fiche ouverte dans une app où la barre réserve sa place.
      await pumpLibrary(tester, size: const Size(1280, 720), barInset: bar);
      await tester.tap(find.byKey(const ValueKey('media-1')));
      await settle(tester);
      await tester.pumpAndSettle();
      expect(tester.getRect(dialog()).bottom, lessThanOrEqualTo(720 - bar));
      expect(tester.takeException(), isNull);
    });

    testWidgets('fenêtre minimale : pas de débordement', (tester) async {
      await pumpLibrary(tester, size: const Size(960, 540));
      await tester.tap(find.byKey(const ValueKey('media-1')));
      await settle(tester);
      await tester.pumpAndSettle();
      expect(dialog(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
