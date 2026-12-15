// Page d'une série, d'un artiste ou d'un album : saisons et épisodes, albums
// et morceaux, et les façons de lire (faux serveur à fixtures, sans cœur).
import 'package:design_system/design_system.dart';
import 'package:epikodi_tv/api/api.dart';
import 'package:epikodi_tv/library/media_browse.dart';
import 'package:epikodi_tv/library/media_details.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

Map<String, dynamic> media(int id, String kind, String title,
        {int? parent, int? number, String status = 'available'}) =>
    {
      'id': id,
      'parent_id': parent,
      'kind': kind,
      'title': title,
      'year': 2020,
      'poster_url': null,
      'duration_s': kind == 'episode' ? 1440 : (kind == 'track' ? 215 : null),
      'sort_number': number,
      'age_rating': 0,
      'genres': <String>[],
      'match_status': 'auto',
      'status': status,
    };

final series = media(10, 'series', 'Ma série');
final artist = media(20, 'artist', 'Artiste Démo');

/// Série 10 → saisons 11 et 14 → épisodes ; artiste 20 → album 21 (morceau
/// 22) et morceau seul 23.
void serveLibrary(FixtureBackend backend) {
  final children = <String, List<Map<String, dynamic>>>{
    '10': [
      media(11, 'season', 'Saison 1', parent: 10, number: 1),
      media(14, 'season', 'Saison 2', parent: 10, number: 2),
    ],
    '11': [
      media(12, 'episode', 'Le début', parent: 11, number: 1),
      media(13, 'episode', 'La suite', parent: 11, number: 2),
    ],
    '14': [media(15, 'episode', 'Le retour', parent: 14, number: 1)],
    '20': [
      media(21, 'album', 'Premier album', parent: 20),
      media(23, 'track', 'Morceau seul', parent: 20),
    ],
    '21': [media(22, 'track', 'Ouverture', parent: 21, number: 1)],
  };
  final all = [
    series,
    artist,
    for (final l in children.values) ...l,
  ];
  backend.on('GET', '/api/media', (r) {
    final items = children[r.query['parent_id']] ?? const [];
    return (200, {'items': items, 'total': items.length});
  });
  backend.on('GET', '/api/media/{id}', (r) {
    final id = int.parse(r.path.split('/').last);
    final m = all.firstWhere((m) => m['id'] == id);
    return (
      200,
      {
        ...m,
        'overview': 'Résumé.',
        'in_favorites': false,
        'in_watchlist': false,
        'ancestors': [
          if (m['parent_id'] != null)
            all.firstWhere((a) => a['id'] == m['parent_id']),
        ],
      }
    );
  });
}

void main() {
  late FixtureBackend backend;
  setUp(() {
    backend = FixtureBackend();
    serveLibrary(backend);
  });

  Future<void> pumpBrowse(
      WidgetTester tester, Map<String, dynamic> item) async {
    await pumpTv(tester,
        MediaBrowseScreen(api: Api(fixtureClient(backend).http), item: item));
    await settle(tester);
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(ValueKey(key)));
    await tester.tap(find.byKey(ValueKey(key)));
    await settle(tester);
    await tester.pumpAndSettle();
  }

  String? focusedLabel() => FocusManager.instance.primaryFocus?.context
      ?.findAncestorWidgetOfExactType<FocusableCard>()
      ?.semanticLabel;

  group('série', () {
    testWidgets('saisons en pastilles, épisodes de la première saison',
        (tester) async {
      await pumpBrowse(tester, series);
      expect(find.text(fr.sectionSeasons), findsOneWidget);
      expect(find.text(fr.seasonNumber(1)), findsOneWidget);
      expect(find.text(fr.seasonNumber(2)), findsOneWidget);
      expect(find.text('Le début'), findsOneWidget);
      expect(find.text('La suite'), findsOneWidget);
      expect(find.text('Le retour'), findsNothing);
      // La saison choisie est dite, pas seulement colorée.
      expect(semanticsLabel(fr.seasonSelected(fr.seasonNumber(1))),
          findsOneWidget);
      // Le focus part sur « Lecture ».
      expect(focusedLabel(), fr.play);
      await unmount(tester);
    });

    testWidgets('choisir la saison 2 affiche ses épisodes', (tester) async {
      await pumpBrowse(tester, series);
      await tapKey(tester, 'season-14');
      expect(find.text('Le retour'), findsOneWidget);
      expect(find.text('Le début'), findsNothing);
      await unmount(tester);
    });

    testWidgets('OK sur un épisode : lu sur la TV', (tester) async {
      await pumpBrowse(tester, series);
      await tapKey(tester, 'leaf-13');
      expect(backend.last('POST', '/api/player/play')!.json,
          {'media_id': 13, 'resume': true, 'shuffle': false});
      expect(find.text(fr.playStarted), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('aux flèches : saisons, puis épisodes, puis la file',
        (tester) async {
      await pumpBrowse(tester, series);
      // Lecture → (bas) une saison, choisie par le focus → (bas) son
      // premier épisode → (droite) son bouton « Ajouter à la file ».
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await settle(tester);
      await tester.pumpAndSettle();
      final season = focusedLabel()!;
      expect(season, endsWith(fr.seasonSelected('')));
      final first = season.startsWith(fr.seasonNumber(2))
          ? ('Le retour', 15)
          : ('Le début', 12);
      expect(find.text(first.$1), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(focusedLabel(), startsWith(fr.playTitle(first.$1)));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(focusedLabel(), fr.addTitleToQueue(first.$1));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(backend.last('POST', '/api/queue')!.json, {
        'media_ids': [first.$2],
        'mode': 'append',
      });
      await unmount(tester);
    });

    testWidgets('épisode qui a le focus : ne déborde pas de sa ligne',
        (tester) async {
      // Animations actives : c'est là que les cartes zooment au focus.
      await pumpTv(
          tester,
          MediaBrowseScreen(
              api: Api(fixtureClient(backend).http), item: series),
          reducedMotion: false);
      await settle(tester);
      await tester.pumpAndSettle();
      // Même chemin qu'aux flèches : saison, puis premier épisode.
      final leaves = find.byWidgetPredicate((w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('leaf-'));
      // Contour réellement dessiné (dans le zoom de la carte).
      Rect visible(Widget w) => tester.getRect(find
          .descendant(
              of: find.byWidget(w), matching: find.byType(AnimatedContainer))
          .first);
      // Le focus sur une saison affiche ses épisodes.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      final before = [for (final e in leaves.evaluate()) visible(e.widget)];
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(focusedLabel(), startsWith(fr.playTitle('')));
      final after = [for (final e in leaves.evaluate()) visible(e.widget)];
      expect(after, hasLength(before.length));
      for (var k = 0; k < after.length; k++) {
        expect(after[k].left, greaterThanOrEqualTo(before[k].left - 0.5));
        expect(after[k].right, lessThanOrEqualTo(before[k].right + 0.5),
            reason: 'ne passe pas sous « Ajouter à la file »');
      }
      await unmount(tester);
    });

    testWidgets('bouton Retour (souris) : revient à l\'écran d\'avant',
        (tester) async {
      final nav = GlobalKey<NavigatorState>();
      await pumpTv(tester, const Scaffold(body: Text('Accueil')),
          navigatorKey: nav);
      nav.currentState!.push(MaterialPageRoute<bool>(
          builder: (_) => MediaBrowseScreen(
              api: Api(fixtureClient(backend).http), item: series)));
      await settle(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('browse-back')));
      await tester.pumpAndSettle();
      expect(find.byType(MediaBrowseScreen), findsNothing);
      expect(find.text('Accueil'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('bulle de texte sur le bouton icône qui a le focus',
        (tester) async {
      await pumpBrowse(tester, series);
      final hint = find.byKey(const ValueKey('focus-hint'));
      expect(hint, findsNothing, reason: 'Lire a un texte : pas de bulle');

      void focus(String key) => Focus.of(tester.element(find.descendant(
              of: find.byKey(ValueKey(key)), matching: find.byType(Icon))))
          .requestFocus();

      focus('browse-queue');
      await tester.pumpAndSettle();
      expect(find.descendant(of: hint, matching: find.text(fr.addToQueue)),
          findsOneWidget);
      final style = tester
          .renderObject<RenderParagraph>(
              find.descendant(of: hint, matching: find.text(fr.addToQueue)))
          .text
          .style;
      expect(style?.decoration, isNot(TextDecoration.underline),
          reason: 'pas de soulignement jaune');

      focus('browse-next');
      await tester.pumpAndSettle();
      expect(hint, findsOneWidget, reason: 'une seule bulle à la fois');
      expect(find.descendant(of: hint, matching: find.text(fr.playNext)),
          findsOneWidget);

      focus('browse-play');
      await tester.pumpAndSettle();
      expect(hint, findsNothing);
      await unmount(tester);
    });

    testWidgets('façons de lire : lecture, aléatoire, ensuite, file',
        (tester) async {
      await pumpBrowse(tester, series);

      await tapKey(tester, 'browse-play');
      expect(backend.last('POST', '/api/player/play')!.json,
          {'media_id': 10, 'resume': true, 'shuffle': false});

      await tapKey(tester, 'browse-shuffle');
      expect(backend.last('POST', '/api/player/play')!.json,
          {'media_id': 10, 'resume': false, 'shuffle': true});

      await tapKey(tester, 'browse-next');
      expect(backend.last('POST', '/api/queue')!.json, {
        'media_ids': [10],
        'mode': 'next',
      });
      expect(find.text(fr.addedNext), findsOneWidget);

      await tapKey(tester, 'browse-queue');
      expect(backend.last('POST', '/api/queue')!.json, {
        'media_ids': [10],
        'mode': 'append',
      });
      expect(find.text(fr.addedToQueue), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('lecture refusée : message du cœur', (tester) async {
      backend.fail('POST', '/api/player/play',
          status: 404, code: 'media_not_found', message: 'Média masqué.');
      await pumpBrowse(tester, series);
      await tapKey(tester, 'leaf-12');
      expect(find.text('Média masqué.'), findsOneWidget);
      await unmount(tester);
    });
  });

  group('musique', () {
    testWidgets('artiste : albums, puis morceaux seuls', (tester) async {
      await pumpBrowse(tester, artist);
      expect(find.text(fr.sectionAlbums), findsOneWidget);
      expect(find.byKey(const ValueKey('media-21')), findsOneWidget);
      expect(find.text(fr.sectionTracks), findsOneWidget);
      expect(find.text('Morceau seul'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('OK sur un album : sa page et ses morceaux', (tester) async {
      await pumpBrowse(tester, artist);
      await tapKey(tester, 'media-21');
      expect(find.text('Ouverture'), findsOneWidget);
      expect(find.text('${fr.trackNumber(1)} · 4 min'), findsOneWidget);
      // Fil d'Ariane : l'artiste au-dessus de l'album.
      expect(find.byKey(const ValueKey('browse-ancestors')), findsOneWidget);

      await tapKey(tester, 'leaf-22');
      expect(backend.last('POST', '/api/player/play')!.json,
          {'media_id': 22, 'resume': true, 'shuffle': false});
      await unmount(tester);
    });
  });

  group('fiche d\'un film ou d\'un épisode', () {
    testWidgets('Lire ensuite et Ajouter à la file', (tester) async {
      final api = Api(fixtureClient(backend).http);
      await pumpTv(
          tester,
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showMediaDetails(context,
                  api: api, item: media(12, 'episode', 'Le début')),
              child: const Text('ouvrir'),
            ),
          ));
      await tester.tap(find.text('ouvrir'));
      await settle(tester);
      await tester.pumpAndSettle();

      await tapKey(tester, 'details-next');
      expect(backend.last('POST', '/api/queue')!.json, {
        'media_ids': [12],
        'mode': 'next',
      });
      expect(find.text(fr.addedNext), findsOneWidget);

      await tapKey(tester, 'details-queue');
      expect(backend.last('POST', '/api/queue')!.json, {
        'media_ids': [12],
        'mode': 'append',
      });
      await unmount(tester);
    });
  });
}
