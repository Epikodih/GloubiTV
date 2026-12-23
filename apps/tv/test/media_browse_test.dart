// Page d'une série, d'un artiste ou d'un album : saisons et épisodes, albums
// et morceaux, et les façons de lire (faux serveur à fixtures, sans cœur).
import 'package:design_system/design_system.dart';
import 'package:epikodi_tv/api/api.dart';
import 'package:epikodi_tv/library/media_browse.dart';
import 'package:epikodi_tv/library/media_details.dart';
import 'package:epikodi_tv/widgets/done_flash.dart';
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

  group('long album', () {
    final album = media(30, 'album', 'Long album');
    void serveTracks({int? unknown}) => backend.on(
        'GET',
        '/api/media',
        (r) => (
              200,
              {
                'items': [
                  for (var i = 1; i <= 40; i++)
                    {
                      ...media(100 + i, 'track', 'Morceau $i',
                          parent: 30, number: i),
                      if (i == unknown) 'duration_s': null,
                    },
                ],
                'total': 40,
              }
            ));
    String track(int i) =>
        [fr.playTitle('Morceau $i'), '${fr.trackNumber(i)} · 3:35'].join(', ');

    testWidgets('défilement rapide puis demi-tour : un appui, une ligne',
        (tester) async {
      serveTracks();
      await pumpBrowse(tester, album);
      Future<void> press(LogicalKeyboardKey key, [int times = 1]) async {
        for (var i = 0; i < times; i++) {
          await tester.sendKeyEvent(key);
          await tester.pump(const Duration(milliseconds: 16));
        }
      }

      const down = LogicalKeyboardKey.arrowDown;
      const up = LogicalKeyboardKey.arrowUp;
      await press(down, 20);
      expect(focusedLabel(), track(20));
      await press(up);
      expect(focusedLabel(), track(19));
      await press(up, 9);
      expect(focusedLabel(), track(10));
      await press(down);
      expect(focusedLabel(), track(11));
      await press(up);
      expect(focusedLabel(), track(10));
      // À droite : « Lire ensuite », puis « Ajouter à la file ».
      await press(LogicalKeyboardKey.arrowRight);
      expect(focusedLabel(), fr.playTitleNext('Morceau 10'));
      await press(LogicalKeyboardKey.arrowRight);
      expect(focusedLabel(), fr.addTitleToQueue('Morceau 10'));
      await press(down);
      expect(focusedLabel(), fr.addTitleToQueue('Morceau 11'));
      await press(LogicalKeyboardKey.arrowLeft, 2);
      expect(focusedLabel(), track(11));
      await unmount(tester);
    });

    testWidgets('« Lire ensuite » d\'une ligne : juste après, avec la coche',
        (tester) async {
      serveTracks();
      await pumpBrowse(tester, album);
      await tapKey(tester, 'next-105');
      expect(backend.last('POST', '/api/queue')!.body, {
        'media_ids': [105],
        'mode': 'next',
      });
      expect(
          find.descendant(
              of: find.byKey(const ValueKey('next-105')),
              matching: find.byIcon(Icons.check_circle_rounded)),
          findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('ajouté à la file : coche et bulle, puis retour à la normale',
        (tester) async {
      serveTracks();
      await pumpBrowse(tester, album);
      final button = find.byKey(const ValueKey('queue-105'));
      final check = find.descendant(
          of: button, matching: find.byIcon(Icons.check_circle_rounded));
      await tester.ensureVisible(button);
      Focus.of(tester.element(find
              .descendant(of: button, matching: find.byType(DoneIcon))
              .first))
          .requestFocus();
      await tester.pump();
      expect(check, findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(backend.calls('POST', '/api/queue'), hasLength(1));
      expect(check, findsOneWidget);
      expect(find.text(fr.addedToQueue), findsOneWidget, reason: 'la bulle');
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget,
          reason: 'cette ligne seulement');
      await tester.pump(DoneFlash.flashTime);
      await tester.pump();
      expect(check, findsNothing);
      expect(find.text(fr.addToQueue), findsOneWidget);

      // Refus : une popup, pas de coche.
      backend.fail('POST', '/api/queue',
          status: 403, code: 'forbidden', message: 'Refusé.');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(check, findsNothing);
      expect(find.text('Refusé.'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('durée totale, sauf si une durée manque', (tester) async {
      serveTracks();
      await pumpBrowse(tester, album);
      // 40 × 3:35
      expect(find.text(fr.totalDuration('2:23:20')), findsOneWidget);
      await unmount(tester);
      serveTracks(unknown: 3);
      await pumpBrowse(tester, album);
      expect(find.byKey(const ValueKey('section-total')), findsNothing);
      await unmount(tester);
    });
  });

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
      // premier épisode → (droite) « Lire ensuite », « Ajouter à la file ».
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
      expect(focusedLabel(), fr.playTitleNext(first.$1));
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
      expect(find.text('${fr.trackNumber(1)} · 3:35'), findsOneWidget);
      expect(find.text(fr.totalDuration('3:35')), findsOneWidget);
      // Fil d'Ariane : l'artiste au-dessus de l'album.
      expect(find.byKey(const ValueKey('browse-ancestors')), findsOneWidget);

      await tapKey(tester, 'leaf-22');
      expect(backend.last('POST', '/api/player/play')!.json,
          {'media_id': 22, 'resume': true});
      await unmount(tester);
    });
  });

  group('une file attend : « Lecture » demande', () {
    /// [waiting] médias après celui en cours (Sintel, id 2).
    void serveQueue(int waiting, {bool manual = true}) => backend.on(
        'GET',
        '/api/queue',
        (_) => (
              200,
              {
                'items': [
                  for (var i = 0; i <= waiting; i++)
                    {
                      'id': 4 + i,
                      'position': i,
                      'manual': manual && i > 0,
                      'media': media(2 + i, 'movie', 'Film $i'),
                    },
                ],
                'current_item_id': 4,
                'shuffle': false,
                'repeat': 'off',
              }
            ));
    Finder dialog() => find.byKey(const ValueKey('play-choice'));
    Map<String, dynamic>? lastPlay() =>
        backend.last('POST', '/api/player/play')?.json;

    testWidgets('morceau d\'un album : « Lire maintenant » vide la file',
        (tester) async {
      serveQueue(2);
      await pumpBrowse(tester, media(21, 'album', 'Premier album', parent: 20));
      await tapKey(tester, 'leaf-22');
      expect(dialog(), findsOneWidget);
      expect(lastPlay(), isNull, reason: 'rien avant la réponse');
      expect(find.text(fr.playChoiceAlbumClears), findsOneWidget);
      // « Lire maintenant » a le focus : Entrée suffit.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(dialog(), findsNothing);
      expect(lastPlay(), {
        'media_id': 22,
        'resume': true,
        'replace_queue': true,
      });

      await tapKey(tester, 'browse-shuffle');
      await tapKey(tester, 'play-choice-now');
      expect(lastPlay(), {
        'media_id': 21,
        'resume': false,
        'shuffle': true,
        'replace_queue': true,
      });
      await unmount(tester);
    });

    testWidgets('épisode : le média en cours passe juste après',
        (tester) async {
      serveQueue(1);
      await pumpBrowse(tester, series);
      await tapKey(tester, 'leaf-12');
      expect(find.text(fr.playChoiceCurrentAfter('Sintel')), findsOneWidget);
      await tapKey(tester, 'play-choice-now');
      expect(lastPlay(), {
        'media_id': 12,
        'resume': true,
        'shuffle': false,
        'current_next': true,
      });
      await unmount(tester);
    });

    testWidgets('lire ensuite, à la fin, ou annuler', (tester) async {
      serveQueue(1);
      await pumpBrowse(tester, series);
      for (final (key, mode, done) in [
        ('play-choice-next', 'next', fr.addedNext),
        ('play-choice-last', 'append', fr.addedToQueue),
      ]) {
        await tapKey(tester, 'leaf-12');
        await tapKey(tester, key);
        expect(backend.last('POST', '/api/queue')!.json, {
          'media_ids': [12],
          'mode': mode,
        });
        expect(find.text(done), findsOneWidget);
      }
      await tapKey(tester, 'leaf-12');
      await tapKey(tester, 'play-choice-cancel');
      await tester.pumpAndSettle();
      expect(dialog(), findsNothing);
      expect(backend.calls('POST', '/api/queue'), hasLength(2));
      expect(lastPlay(), isNull);
      await unmount(tester);
    });

    testWidgets('une suite d\'album entrée toute seule : lu sans demander',
        (tester) async {
      serveQueue(3, manual: false);
      await pumpBrowse(tester, media(21, 'album', 'Premier album', parent: 20));
      await tapKey(tester, 'leaf-22');
      expect(dialog(), findsNothing);
      expect(lastPlay(), {'media_id': 22, 'resume': true});
      await unmount(tester);
    });

    testWidgets('rien n\'attend : lecture directe', (tester) async {
      serveQueue(0);
      await pumpBrowse(tester, series);
      await tapKey(tester, 'leaf-12');
      expect(dialog(), findsNothing);
      expect(lastPlay(), {'media_id': 12, 'resume': true, 'shuffle': false});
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
