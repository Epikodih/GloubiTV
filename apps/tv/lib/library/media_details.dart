import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:epikodi_client/epikodi_client.dart' show ApiException;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;

import '../api/api.dart';
import '../l10n/app_localizations.dart';
import '../player/server_player.dart';
import '../player/time_format.dart';
import 'play_choice.dart';
import '../widgets/done_flash.dart';
import '../widgets/focus_hint.dart';
import 'extra_format.dart';
import 'library_section.dart';
import 'media_card.dart';
import 'session_lists.dart';

/// Ouvre la fiche d'un média par-dessus la médiathèque.
///
/// Elle s'affiche tout de suite avec ce que la liste connaît déjà ([item]),
/// puis complète avec `GET /api/media/{id}` (résumé, favoris, « À regarder »).
/// Renvoie vrai si les favoris ou « À regarder » ont changé (la liste
/// affichée doit alors être rechargée).
/// [guestLists] : pour un invité, ses listes sont gardées par la TV le temps
/// de la session (rien n'est envoyé au serveur).
Future<bool> showMediaDetails(
  BuildContext context, {
  required Api api,
  required Map<String, dynamic> item,
  SessionLists? guestLists,
  MediaPlayCallback? onPlay,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final reduced = MediaQuery.disableAnimationsOf(context);
  final changed = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: l10n.close,
    // Assombrit l'écran derrière, sans le cacher.
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration:
        reduced ? Duration.zero : const Duration(milliseconds: 260),
    pageBuilder: (_, __, ___) => MediaDetailsDialog(
      api: api,
      item: item,
      guestLists: guestLists,
      onPlay: onPlay,
    ),
    transitionBuilder: (_, animation, __, child) {
      final curved =
          CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween(begin: 0.96, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
  return changed ?? false;
}

/// Demande la lecture de [media] au cœur, qui ouvre ensuite le lecteur.
/// [resume] : reprendre où on s'était arrêté (sinon depuis le début).
/// Lève [ApiException] si le cœur refuse (rien à lire, média masqué…).
typedef MediaPlayCallback = Future<PlayChoice?>
    Function(Map<String, dynamic> media, {required bool resume});

/// Contenu de la fiche : affiche, titre, infos (année, type, durée,
/// classification, genres), résumé, puis les actions : Lecture, Favoris,
/// « À regarder ».
class MediaDetailsDialog extends StatefulWidget {
  const MediaDetailsDialog({
    super.key,
    required this.api,
    required this.item,
    this.guestLists,
    this.onPlay,
  });

  final Api api;
  final Map<String, dynamic> item;

  /// Invité : listes de la session, gardées par la TV.
  final SessionLists? guestLists;

  /// Demande la lecture au cœur. Absent : « Lecture » affiche seulement que
  /// la lecture arrive bientôt.
  final MediaPlayCallback? onPlay;

  @override
  State<MediaDetailsDialog> createState() => _MediaDetailsDialogState();
}

class _MediaDetailsDialogState extends State<MediaDetailsDialog>
    with DoneFlash {
  late Map<String, dynamic> _media = {
    ...widget.item,
    if (widget.guestLists case final g?) ...{
      'in_favorites': g.contains('favorite', widget.item['id']),
      'in_watchlist': g.contains('watchlist', widget.item['id']),
    },
  };

  /// Fiche complète reçue (sinon : on ne connaît pas encore les listes).
  bool _loaded = false;

  /// « Lire la suite » : le résumé complet s'affiche en bas de la fiche,
  /// sur toute la largeur (sous les infos des extensions), et prend le
  /// focus pour qu'on le voie.
  bool _fullOverview = false;
  final _fullOverviewFocus = FocusNode(debugLabel: 'details-overview-full');

  void _toggleOverview() {
    setState(() => _fullOverview = !_fullOverview);
    if (_fullOverview) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fullOverviewFocus.requestFocus();
      });
    }
  }

  bool _changed = false;

  /// Un ajout / retrait en cours (boutons désactivés pendant l'envoi).
  bool _busy = false;
  String? _message;

  /// Fermeture du lecteur ouvert depuis la fiche : la position de reprise
  /// a changé, on relit la fiche.
  Listenable? _playerClosed;

  /// Informations des extensions `metadata` (notes, récompenses…).
  List<Map<String, dynamic>> _extra = const [];

  @override
  void initState() {
    super.initState();
    _load();
    _loadExtra();
  }

  Future<void> _loadExtra() async {
    try {
      final extra = await widget.api.fetchMediaExtra(widget.item['id']);
      if (mounted) setState(() => _extra = extra);
    } catch (_) {
      // Sans extension ou hors ligne : la fiche reste complète sans elles.
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final closed = PlaybackHost.closedOf(context);
    if (closed == _playerClosed) return;
    _playerClosed?.removeListener(_load);
    _playerClosed = closed?..addListener(_load);
  }

  @override
  void dispose() {
    _fullOverviewFocus.dispose();
    _playerClosed?.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final detail = await widget.api.fetchMediaDetail(widget.item['id']);
      if (!mounted) return;
      setState(() {
        _media = {
          ..._media,
          ...detail,
          // Invité : le serveur ne connaît pas ses listes, la TV si.
          if (widget.guestLists != null) ...{
            'in_favorites': _media['in_favorites'],
            'in_watchlist': _media['in_watchlist'],
          },
        };
        _loaded = true;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _message = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(
          () => _message = AppLocalizations.of(context)!.mediaDetailsLoadError);
    }
  }

  bool get _inFavorites => _media['in_favorites'] == true;
  bool get _inWatchlist => _media['in_watchlist'] == true;

  Future<void> _toggle(String list, String field) async {
    if (_busy) return;
    final add = _media[field] != true;
    final guest = widget.guestLists;
    if (guest != null) {
      // Invité : gardé par la TV pour la session, rien n'est envoyé.
      guest.set(list, widget.item, add);
      _changed = true;
      setState(() {
        _message = null;
        _media = {..._media, field: add};
      });
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
      _media = {..._media, field: add}; // tout de suite à l'écran
    });
    try {
      await widget.api.setInList(widget.item['id'], list, add);
      _changed = true;
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _media = {..._media, field: !add}; // on remet comme avant
        _message = e is ApiException
            ? e.message
            : AppLocalizations.of(context)!.listUpdateError;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Position où reprendre, donnée par le cœur (`progress.resume_at_s`).
  /// Rien (0 s, média fini, jamais lu) : « Lecture » part du début.
  Duration? get _resumeAt {
    final progress = _media['progress'];
    final at = progress is Map ? progress['resume_at_s'] : null;
    return at is num && at > 0 ? Duration(seconds: at.round()) : null;
  }

  /// « Lecture » / « Reprendre » : le cœur lit le média (une série reprend
  /// au premier épisode non vu, un album à sa première piste) et ouvre le
  /// lecteur par-dessus la fiche. [resume] faux : « Recommencer », depuis
  /// le début. Un refus s'affiche dans la fiche.
  Future<void> _play({bool resume = true}) async {
    final onPlay = widget.onPlay;
    if (onPlay == null) {
      setState(() => _message = AppLocalizations.of(context)!.playSoon);
      return;
    }
    if (_busy || _media['status'] == 'missing') return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final done = await onPlay(_media, resume: resume);
      // Mis dans la file plutôt que lu : le dire (la lecture, elle, se voit).
      if (mounted && done != null && done != PlayChoice.now) {
        setState(() => _message = done.message(AppLocalizations.of(context)!));
        flashDone(done == PlayChoice.next ? 'next' : 'queue');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _message = e is ApiException
          ? e.message
          : AppLocalizations.of(context)!.playRequestError);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// « Lire ensuite » ([next]) ou « Ajouter à la file » : le média part
  /// dans la file du cœur, la lecture en cours continue.
  Future<void> _enqueue({required bool next}) async {
    final l10n = AppLocalizations.of(context)!;
    if (_busy || _media['status'] == 'missing') return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await widget.api.enqueue(widget.item['id'], next: next);
      if (mounted) {
        setState(() => _message = next ? l10n.addedNext : l10n.addedToQueue);
        flashDone(next ? 'next' : 'queue');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() =>
          _message = e is ApiException ? e.message : l10n.queueUpdateError);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _close() => Navigator.of(context).pop(_changed);

  /// Taille de l'affiche dans la fiche : son format (2:3 pour un film ou une
  /// série, carré pour la musique et les podcasts), réduit si l'écran est
  /// bas. C'est elle qui donne la hauteur de la fiche : pas de vide sous une
  /// pochette carrée.
  Size _posterSize(
      BuildContext context, MediaFamily? family, double maxHeight) {
    final square = family == MediaFamily.music || family == MediaFamily.podcast;
    final base = posterSize(context, family) * (square ? 1.8 : 1.6);
    final factor = base.height > maxHeight ? maxHeight / base.height : 1.0;
    return base * factor;
  }

  /// Hauteur du texte à côté de l'affiche avec un résumé sur trois lignes
  /// (mesurée avec les polices du thème, comme [ExtraInfo.heightOf]).
  double _detailsHeight(BuildContext context, String title, String? overview,
      {required bool genres, required double width}) {
    final scaler = MediaQuery.textScalerOf(context);
    final base = Theme.of(context).textTheme.bodyMedium ??
        DefaultTextStyle.of(context).style;
    double measure(String text, TextStyle style, int lines) {
      final p = TextPainter(
        text: TextSpan(text: text, style: base.merge(style)),
        textScaler: scaler,
        textDirection: TextDirection.ltr,
        maxLines: lines,
      )..layout(maxWidth: math.max(width, 1));
      final h = p.height;
      p.dispose();
      return h;
    }

    final label = measure('Ag', AppText.label, 1);
    var h = measure(title, AppText.headline, 2) + scaler.scale(8); // + croix
    h += AppSpacing.sm + math.max(label + 4, scaler.scale(26)); // infos
    if (genres) h += AppSpacing.sm + label + AppSpacing.xs; // genres
    h += AppSpacing.md +
        measure(overview?.isNotEmpty == true ? overview! : 'Ag',
            AppText.label.copyWith(height: 1.4), 3);
    h += 4 + label + 8 + scaler.scale(4); // « Lire la suite »
    h += AppSpacing.sm + actionHeight(context); // boutons
    return h + AppSpacing.sm;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final size = MediaQuery.sizeOf(context);
    final scaler = MediaQuery.textScalerOf(context);
    final m = _media;
    final family = MediaFamily.of(m['kind']);
    final missing = m['status'] == 'missing';
    // Pas de résumé à nous : celui d'une extension (OMDb…), s'il y en a un.
    final own = m['overview'] as String?;
    final overview = own?.isNotEmpty == true
        ? own
        : _extra
            .map((e) => e['overview'])
            .whereType<String>()
            .where((o) => o.trim().isNotEmpty)
            .firstOrNull;
    final genres = [for (final g in (m['genres'] as List? ?? const [])) '$g'];
    final resumeAt = missing ? null : _resumeAt;

    // Marges autour de la fiche, puis à l'intérieur (+ bordure).
    const outer = AppSpacing.lg;
    const inner = AppSpacing.lg;
    final width = (size.width - 2 * outer).clamp(0.0, scaler.scale(1440));
    // Infos des extensions `metadata` (notes, récompenses…) : bandeau sous
    // l'affiche, sur toute la largeur, jamais coupé ; l'affiche rapetisse
    // pour lui laisser la place.
    final extras = [
      for (final e in _extra)
        if (e['error'] == null && ExtraInfo.hasContent(e)) e,
    ];
    // Hauteur réelle du bandeau (polices du thème comprises) : l'affiche
    // rapetisse d'autant. Écran bas : les notes seules, puis rien, pour
    // que titre et boutons gardent leur place.
    // Barre de musique en bas (MediaQuery.padding) : la fiche s'arrête
    // au-dessus d'elle.
    final bar = MediaQuery.paddingOf(context).bottom;
    final room = size.height - bar - 2 * outer - 2 * inner - 4;
    // Le texte à côté de l'affiche doit montrer titre, infos, genres, trois
    // lignes de résumé + « Lire la suite », et les boutons ; sinon le
    // résumé est caché sous le pli.
    final textWidth = width -
        2 * inner -
        4 -
        _posterSize(context, family, room).width -
        AppSpacing.xl;
    final textRow = _detailsHeight(context, '${m['title']}', overview,
        genres: genres.isNotEmpty, width: textWidth);
    final smallRow = scaler.scale(200);
    double extrasOf() => extras.fold(
        0.0,
        (h, e) =>
            h + AppSpacing.md + 2 * _extraPad + ExtraInfo.heightOf(context, e));
    // Le texte n'est jamais serré : s'il manque de la place, la fiche
    // défile (le bandeau se prend au focus, la télécommande y descend).
    final minRow = math.min(math.max(smallRow, textRow), room);
    final extrasHeight = extrasOf();
    final poster =
        _posterSize(context, family, math.max(room - extrasHeight, minRow));
    // L'affiche peut être plus basse que le texte : la rangée prend la
    // hauteur du texte (dans la place qui reste).
    final rowHeight = math.min(math.max(poster.height, minRow), room);

    final facts = <Widget>[
      if (family != null) _Fact(icon: family.icon, text: family.label(l10n)),
      if (m['year'] != null)
        _Fact(icon: Icons.calendar_today_rounded, text: '${m['year']}'),
      if (m['duration_s'] is int)
        _Fact(
            icon: Icons.schedule_rounded,
            text:
                formatDuration(l10n, m['duration_s'] as int, kind: m['kind'])),
      _AgeBadge(rating: m['age_rating'] as int?),
    ];

    // Titre + croix de fermeture, infos, genres, résumé : défile si besoin.
    final details = SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text('${m['title']}',
                    style: AppText.headline,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis),
              ),
              const SizedBox(width: AppSpacing.sm),
              FocusableCard(
                key: const ValueKey('details-close'),
                borderRadius: 999,
                onTap: _close,
                semanticLabel: l10n.close,
                padding: const EdgeInsets.all(AppSpacing.xs),
                child: Icon(Icons.close_rounded,
                    size: scaler.scale(32), color: AppColors.textMuted),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: facts,
          ),
          if (genres.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [for (final g in genres) _GenreChip(text: g)],
            ),
          ],
          if (missing) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(children: [
              Icon(Icons.warning_amber_rounded,
                  color: AppColors.error, size: scaler.scale(28)),
              const SizedBox(width: AppSpacing.xs),
              Flexible(
                child: Text(l10n.fileMissing,
                    style: AppText.label.copyWith(color: AppColors.error)),
              ),
            ]),
          ],
          const SizedBox(height: AppSpacing.md),
          if (!_loaded && _message == null)
            const SizedBox(
              height: 32,
              width: 32,
              child: CircularProgressIndicator(strokeWidth: 3),
            )
          else if (overview?.isNotEmpty == true)
            // Trois lignes, puis « Lire la suite » (au focus, OK).
            ExpandableText(
              overview!,
              textKey: const ValueKey('details-overview'),
              style: AppText.label.copyWith(color: AppColors.text, height: 1.4),
              moreLabel: l10n.readMore,
              lessLabel: l10n.readLess,
              open: _fullOverview,
              onToggle: _toggleOverview,
            )
          else
            Text(
              l10n.noOverview,
              key: const ValueKey('details-overview'),
              style: AppText.label
                  .copyWith(color: AppColors.textMuted, height: 1.4),
            ),
        ],
      ),
    );

    // Barre d'actions, toujours visible en bas (hors de la partie qui
    // défile) : Lecture (ou Reprendre + Recommencer), « + » (À regarder),
    // cœur (favoris), puis le message en dessous. Les boutons passent à la
    // ligne si le texte est agrandi. Le bouton principal garde sa clé : il
    // garde le focus quand la fiche complète arrive avec la reprise.
    final buttons = Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        DetailsButton(
          key: const ValueKey('details-play'),
          icon: Icons.play_arrow_rounded,
          text: resumeAt == null
              ? l10n.play
              : l10n.resumeAt(formatPlaybackTime(resumeAt)),
          // Lu « Reprendre à 5 min » plutôt que « 5 deux-points 12 ».
          semanticLabel: resumeAt == null
              ? null
              : l10n.resumeAt(
                  formatDuration(l10n, resumeAt.inSeconds, kind: m['kind'])),
          primary: true,
          autofocus: true,
          enabled: !missing,
          onTap: _play,
        ),
        if (resumeAt != null)
          DetailsIconButton(
            key: const ValueKey('details-restart'),
            icon: Icons.replay_rounded,
            label: l10n.restart,
            selected: false,
            enabled: true,
            onTap: () => _play(resume: false),
          ),
        DetailsIconButton(
          key: const ValueKey('details-next'),
          icon: Icons.playlist_play_rounded,
          label: l10n.playNext,
          selected: false,
          enabled: !_busy && !missing,
          doneLabel: doneAction == 'next' ? l10n.addedNext : null,
          onTap: () => _enqueue(next: true),
        ),
        DetailsIconButton(
          key: const ValueKey('details-queue'),
          icon: Icons.playlist_add_rounded,
          label: l10n.addToQueue,
          selected: false,
          enabled: !_busy && !missing,
          doneLabel: doneAction == 'queue' ? l10n.addedToQueue : null,
          onTap: () => _enqueue(next: false),
        ),
        DetailsIconButton(
          key: const ValueKey('details-watchlist'),
          icon: _inWatchlist ? Icons.check_rounded : Icons.add_rounded,
          label: _inWatchlist ? l10n.inWatchlist : l10n.addWatchlist,
          selected: _inWatchlist,
          enabled: !_busy,
          onTap: () => _toggle('watchlist', 'in_watchlist'),
        ),
        DetailsIconButton(
          key: const ValueKey('details-favorite'),
          icon: _inFavorites
              ? Icons.favorite_rounded
              : Icons.favorite_border_rounded,
          label: _inFavorites ? l10n.inFavorites : l10n.addFavorite,
          selected: _inFavorites,
          selectedColor: const Color(0xFFFF5C7A),
          enabled: !_busy,
          onTap: () => _toggle('favorite', 'in_favorites'),
        ),
      ],
    );
    final actions = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        buttons,
        if (_message != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(_message!,
              key: const ValueKey('details-message'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppText.label.copyWith(color: AppColors.textMuted)),
        ],
      ],
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close(); // Retour : ferme en gardant le résultat
      },
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: EdgeInsets.only(bottom: bar),
          child: Center(
            child: Container(
              key: const ValueKey('media-details'),
              width: width,
              padding: const EdgeInsets.all(inner),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(AppRadius.lg),
                border: Border.all(color: AppColors.surfaceHigh, width: 2),
                boxShadow: const [
                  BoxShadow(color: Colors.black54, blurRadius: 48),
                ],
              ),
              child: FocusScope(
                // La hauteur de la fiche = celle de l'affiche (+ le bandeau).
                // Résumé complet ouvert : la fiche défile.
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height: rowHeight,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            MediaPoster(
                              key: const ValueKey('details-poster'),
                              item: m,
                              baseUrl: widget.api.baseUrl,
                              size: poster,
                            ),
                            const SizedBox(width: AppSpacing.xl),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: details),
                                  const SizedBox(height: AppSpacing.sm),
                                  actions,
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      for (final e in extras) ...[
                        const SizedBox(height: AppSpacing.md),
                        // Atteignable à la télécommande : la fiche défile
                        // jusqu'à lui quand il dépasse.
                        FocusableCard(
                          key: ValueKey(
                              'details-extra-focus-${e['extension_id']}'),
                          focusScale: 1.0,
                          // Le contour de focus ne colle pas aux pastilles.
                          padding: const EdgeInsets.all(_extraPad),
                          child: ExtraInfo(extra: e),
                        ),
                      ],
                      if (_fullOverview && overview?.isNotEmpty == true) ...[
                        const SizedBox(height: AppSpacing.md),
                        FocusableCard(
                          key: const ValueKey('details-overview-full'),
                          focusNode: _fullOverviewFocus,
                          focusScale: 1.0,
                          semanticLabel: overview,
                          padding: const EdgeInsets.all(AppSpacing.sm),
                          child: Text(overview!,
                              style: AppText.label.copyWith(
                                  color: AppColors.text, height: 1.4)),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Marge entre le bandeau d'une extension et son contour de focus.
const _extraPad = AppSpacing.sm;

/// Hauteur commune des boutons de la fiche (Lecture, « + », cœur) :
/// cohérence visuelle, les ronds ont le diamètre de la pilule.
double actionHeight(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(64);

/// « 1 h 40 min », « 14 min ». À la seconde (« 3:35 », « 1:02:15 ») pour le
/// son ([kind] : morceau, album, podcast) et pour moins d'une minute.
String formatDuration(AppLocalizations l10n, int seconds, {Object? kind}) {
  final audio = switch (kind) {
    'track' || 'album' || 'podcast' || 'podcast_episode' => true,
    _ => false,
  };
  if (audio || seconds < 60) {
    return formatPlaybackTime(Duration(seconds: seconds));
  }
  final minutes = (seconds / 60).round();
  if (minutes < 60) return l10n.durationMinutes(minutes);
  return l10n.durationHours(minutes ~/ 60, minutes % 60);
}

class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon,
            size: MediaQuery.textScalerOf(context).scale(26),
            color: AppColors.textMuted),
        const SizedBox(width: AppSpacing.xs),
        Text(text, style: AppText.label),
      ],
    );
  }
}

/// Classification : « Tous publics », « 12+ » ou « Non classé ».
class _AgeBadge extends StatelessWidget {
  const _AgeBadge({required this.rating});

  final int? rating;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final r = rating;
    final text = r == null
        ? l10n.notRated
        : r == 0
            ? l10n.allAges
            : l10n.ageRating(r);
    final color = r == null
        ? AppColors.textMuted
        : r >= 16
            ? AppColors.error
            : r >= 10
                ? const Color(0xFFFFC857)
                : const Color(0xFF6BD68A);
    return Container(
      key: const ValueKey('details-age'),
      padding:
          const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: color, width: 2),
      ),
      child: Text(text,
          style: AppText.label
              .copyWith(color: color, fontWeight: FontWeight.w700)),
    );
  }
}

class _GenreChip extends StatelessWidget {
  const _GenreChip({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm, vertical: AppSpacing.xs / 2),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(text, style: AppText.label.copyWith(color: AppColors.text)),
    );
  }
}

/// Bouton d'action de la fiche, avec texte. [primary] : plein (Lecture).
class DetailsButton extends StatelessWidget {
  const DetailsButton({
    super.key,
    required this.icon,
    required this.text,
    required this.onTap,
    this.semanticLabel,
    this.primary = false,
    this.enabled = true,
    this.autofocus = false,
  });

  final IconData icon;
  final String text;

  /// Lu par le lecteur d'écran à la place de [text] si présent.
  final String? semanticLabel;
  final VoidCallback onTap;
  final bool primary;
  final bool enabled;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final fill = primary ? AppColors.primary : AppColors.surfaceHigh;
    // Même hauteur que les boutons ronds (bordure de focus comprise).
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: SizedBox(
        height: actionHeight(context),
        child: FocusableCard(
          autofocus: autofocus,
          borderRadius: 999,
          onTap: enabled ? onTap : null,
          semanticLabel: semanticLabel ?? text,
          // Pas d'`alignment` : le bouton prend la largeur de son texte, pas
          // toute la ligne (il est dans un Wrap).
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon,
                    size: scaler.scale(32),
                    color: primary ? AppColors.onPrimary : AppColors.text),
                const SizedBox(width: AppSpacing.xs),
                // Fenêtre étroite : le texte est coupé, pas le bouton.
                Flexible(
                  child: Text(text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.label.copyWith(
                          color: primary ? AppColors.onPrimary : AppColors.text,
                          fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Bouton rond avec une seule icône (« + » pour « À regarder », cœur pour
/// les favoris). Le libellé est lu par le lecteur d'écran et affiché en
/// bulle quand le bouton a le focus.
class DetailsIconButton extends StatefulWidget {
  const DetailsIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
    this.selectedColor,
    this.doneLabel,
  });

  /// Vient de réussir (« Ajouté à la file ») : coche animée, et ce texte
  /// dans la bulle.
  final String? doneLabel;

  final IconData icon;
  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  /// `null` : couleur principale du thème.
  final Color? selectedColor;

  @override
  State<DetailsIconButton> createState() => _DetailsIconButtonState();
}

class _DetailsIconButtonState extends State<DetailsIconButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final size = actionHeight(context);
    final label = widget.doneLabel ?? widget.label;
    final color = widget.selected
        ? (widget.selectedColor ?? AppColors.primary)
        : AppColors.text;
    return Opacity(
      opacity: widget.enabled ? 1 : 0.5,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (f) => setState(() => _focused = f),
        child: FocusHint(
          label: label,
          child: SizedBox(
            width: size,
            height: size,
            child: FocusableCard(
              borderRadius: 999,
              onTap: widget.enabled ? widget.onTap : null,
              semanticLabel: label,
              child: AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : AppDurations.fast,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.selected
                      ? (widget.selectedColor ?? AppColors.primary)
                          .withValues(alpha: 0.2)
                      : AppColors.surfaceHigh,
                  border: Border.all(
                    color: widget.selected || _focused
                        ? color
                        : AppColors.textMuted.withValues(alpha: 0.4),
                    width: 2,
                  ),
                ),
                alignment: Alignment.center,
                child: DoneIcon(widget.icon,
                    done: widget.doneLabel != null,
                    size: size * 0.5,
                    color: color),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bandeau d'informations d'une extension `metadata` sur la fiche : une
/// tuile par note (badge de la source, note, jauge), puis récompenses,
/// box-office et classification d'origine. Tout tient sur deux rangées.
class ExtraInfo extends StatelessWidget {
  const ExtraInfo({super.key, required this.extra});

  final Map<String, dynamic> extra;

  /// Vrai si l'extension a renvoyé au moins une information à montrer.
  static bool hasContent(Map<String, dynamic> e) =>
      (e['ratings'] as List? ?? const []).isNotEmpty ||
      (e['awards'] as Map?)?['display'] is String ||
      (e['box_office'] as Map?)?['display'] is String ||
      e['certification'] is Map;

  /// Hauteur d'une pastille du bandeau (note ou info), mesurée avec les
  /// polices du thème et la taille de texte choisie.
  static double tileHeight(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final m = _Measure(context);
    final small = _small;
    final score = m.lineOf(TextSpan(children: [
      TextSpan(
          text: '8,8',
          style: AppText.title.copyWith(fontWeight: FontWeight.w800)),
      TextSpan(text: '/10', style: AppText.label),
    ]));
    final rating = 2 * AppSpacing.sm +
        math.max(scaler.scale(56), m.line(small) + score + 6 + scaler.scale(6));
    final fact = 2 * (AppSpacing.xs + 4) +
        math.max(
            scaler.scale(26) + 16,
            m.line(small) +
                m.line(AppText.label.copyWith(fontWeight: FontWeight.w600)));
    return math.max(rating, fact) + 2; // arrondis
  }

  /// Hauteur que prendra le bandeau de [e] : l'intitulé, puis une seule
  /// ligne de pastilles (qui défile si elle est trop longue).
  static double heightOf(BuildContext context, Map<String, dynamic> e) {
    final scaler = MediaQuery.textScalerOf(context);
    final m = _Measure(context);
    return math.max(scaler.scale(20), m.line(_small)) +
        AppSpacing.xs +
        tileHeight(context);
  }

  static TextStyle get _small =>
      AppText.label.copyWith(fontSize: AppText.label.fontSize! * 0.8);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scaler = MediaQuery.textScalerOf(context);
    final ratings = [
      for (final r in (extra['ratings'] as List? ?? const []))
        if (r is Map) r,
    ];
    final fmt = ExtraFormat(context);
    final awards = fmt.awards(extra['awards'] as Map?);
    final box = fmt.boxOffice(extra['box_office'] as Map?);
    final cert = extra['certification'] as Map?;
    final provider = '${extra['provider'] ?? extra['extension_id'] ?? ''}';
    final label = extra['accessible_label'];
    if (!hasContent(extra)) return const SizedBox.shrink();

    // Notes, puis récompenses, box-office, classification : une ligne.
    List<Widget> tiles({required bool expand}) => [
          for (final r in ratings) _RatingTile(rating: r, expand: expand),
          if (awards is String)
            _ExtraFact(
              icon: Icons.emoji_events_rounded,
              color: const Color(0xFFF5C518),
              caption: l10n.extraAwards,
              value: awards,
              expand: expand,
            ),
          if (box is String)
            _ExtraFact(
              icon: Icons.payments_rounded,
              color: const Color(0xFF4CC38A),
              caption: l10n.extraBoxOffice,
              value: box,
              expand: expand,
            ),
          if (cert != null)
            _ExtraFact(
              icon: Icons.verified_user_rounded,
              color: AppColors.accent,
              caption: l10n.extraCertification,
              value: [cert['code'], cert['system']]
                  .whereType<String>()
                  .join(' · '),
              expand: expand,
            ),
        ];

    return Semantics(
      container: true,
      label: label is String ? label : null,
      child: ExcludeSemantics(
        excluding: label is String,
        child: Column(
          key: ValueKey('details-extra-${extra['extension_id']}'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(children: [
              Icon(Icons.extension_rounded,
                  size: scaler.scale(20), color: AppColors.textMuted),
              const SizedBox(width: AppSpacing.xs),
              Text(l10n.extraFrom(provider),
                  style: _small.copyWith(color: AppColors.textMuted)),
            ]),
            const SizedBox(height: AppSpacing.xs),
            ExtraStrip(
              height: tileHeight(context),
              natural: tiles(expand: false),
              expanded: tiles(expand: true),
            ),
          ],
        ),
      ),
    );
  }
}

/// Mesure de texte avec le style du thème (comme un Text dans la fiche).
class _Measure {
  _Measure(BuildContext context)
      : scaler = MediaQuery.textScalerOf(context),
        base = Theme.of(context).textTheme.bodyMedium ??
            DefaultTextStyle.of(context).style;

  final TextScaler scaler;
  final TextStyle base;

  double lineOf(InlineSpan span) {
    final p = TextPainter(
      text: TextSpan(style: base, children: [span]),
      textScaler: scaler,
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final h = p.height;
    p.dispose();
    return h;
  }

  double line(TextStyle style) => lineOf(TextSpan(text: 'Ag', style: style));
}

/// Une ligne de pastilles : si elles tiennent, elles se partagent la
/// largeur ; sinon elles défilent lentement en boucle (bandeau). Animations
/// désactivées : rien ne bouge, elles passent à la ligne.
class ExtraStrip extends StatefulWidget {
  const ExtraStrip({
    super.key,
    required this.height,
    required this.natural,
    required this.expanded,
  });

  final double height;

  /// Pastilles à leur largeur naturelle (bandeau), puis étirables.
  final List<Widget> natural;
  final List<Widget> expanded;

  /// Vitesse du défilement, en pixels par seconde.
  static const speed = 40.0;

  @override
  State<ExtraStrip> createState() => _ExtraStripState();
}

class _ExtraStripState extends State<ExtraStrip>
    with SingleTickerProviderStateMixin {
  final _content = GlobalKey();
  final _scroll = ScrollController();
  late final Ticker _ticker = createTicker(_tick);

  /// Largeur naturelle mesurée (null : pas encore) et place disponible.
  double? _width;
  double _room = 0;

  static const _gap = AppSpacing.sm;
  static const _loopGap = AppSpacing.xl;

  bool get _fits => _width != null && _width! <= _room;

  void _tick(Duration elapsed) {
    final w = _width;
    if (w == null || !_scroll.hasClients) return;
    final offset =
        (elapsed.inMicroseconds / 1e6 * ExtraStrip.speed) % (w + _loopGap);
    _scroll.jumpTo(offset);
  }

  void _measure(double room) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box = _content.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) return;
      final w = box.size.width;
      if (w != _width || room != _room) {
        setState(() {
          _width = w;
          _room = room;
        });
      }
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Widget _row(List<Widget> tiles, {bool expand = false}) => Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < tiles.length; i++) ...[
            if (i > 0) const SizedBox(width: _gap),
            expand ? Expanded(child: tiles[i]) : tiles[i],
          ],
        ],
      );

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(builder: (context, c) {
      if (_width == null || c.maxWidth != _room) _measure(c.maxWidth);
      final measured = _width != null && c.maxWidth == _room;
      final scrolling = measured && !_fits && !still;
      if (scrolling && !_ticker.isActive) {
        _ticker.start();
      } else if (!scrolling && _ticker.isActive) {
        _ticker.stop();
      }
      if (measured && _fits) {
        return SizedBox(
            height: widget.height, child: _row(widget.expanded, expand: true));
      }
      if (measured && still) {
        return Wrap(
          key: const ValueKey('extra-strip-wrap'),
          spacing: _gap,
          runSpacing: _gap,
          children: [
            for (final t in widget.natural)
              SizedBox(height: widget.height, child: t),
          ],
        );
      }
      // Bandeau : le contenu, puis une copie pour boucler sans à-coup.
      return SizedBox(
        key: const ValueKey('extra-strip-scroll'),
        height: widget.height,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          controller: _scroll,
          physics: const NeverScrollableScrollPhysics(),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              KeyedSubtree(key: _content, child: _row(widget.natural)),
              if (scrolling) ...[
                const SizedBox(width: _loopGap),
                ExcludeSemantics(child: _row(widget.natural)),
              ],
            ],
          ),
        ),
      );
    });
  }
}

/// Une note : badge de la source à gauche, note en grand, jauge dessous.
class _RatingTile extends StatelessWidget {
  const _RatingTile({required this.rating, this.expand = true});

  final Map rating;

  /// Faux (bandeau) : largeur fixe.
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final score = rating['score_100'];
    final (main, suffix) = ExtraFormat(context).rating(rating);
    final level =
        score is num ? (score / 100).clamp(0.0, 1.0).toDouble() : null;
    final gauge = level == null
        ? AppColors.primary
        : level >= 0.75
            ? const Color(0xFF4CC38A)
            : level >= 0.5
                ? const Color(0xFFF5B83D)
                : const Color(0xFFFF6B6B);

    return Container(
      width: expand ? null : scaler.scale(280),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          _SourceBadge(
              source: '${rating['source'] ?? ''}',
              label: '${rating['label'] ?? ''}'),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${rating['label'] ?? ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.label.copyWith(
                        fontSize: AppText.label.fontSize! * 0.8,
                        color: AppColors.textMuted)),
                Text.rich(
                  TextSpan(children: [
                    TextSpan(
                        text: main,
                        style: AppText.title.copyWith(
                            color: AppColors.text,
                            fontWeight: FontWeight.w800)),
                    TextSpan(
                        text: suffix,
                        style:
                            AppText.label.copyWith(color: AppColors.textMuted)),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (level != null) ...[
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: level,
                      minHeight: scaler.scale(6),
                      color: gauge,
                      backgroundColor: AppColors.background,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Pastille reconnaissable de la source d'une note (couleurs habituelles,
/// texte dessiné : aucun logo déposé n'est embarqué). Source inconnue :
/// étoile.
class _SourceBadge extends StatelessWidget {
  const _SourceBadge({required this.source, required this.label});

  final String source;
  final String label;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.textScalerOf(context).scale(56);
    final (Color bg, Color fg, String text, bool round) = switch (source) {
      'imdb' => (const Color(0xFFF5C518), Colors.black, 'IMDb', false),
      'rotten_tomatoes' => (const Color(0xFFFA320A), Colors.white, 'RT', true),
      'metacritic' => (
          const Color(0xFF1B1B1B),
          const Color(0xFFFFCC34),
          'M',
          true
        ),
      _ => (AppColors.accent, AppColors.onPrimary, '', true),
    };
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        shape: round ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: round ? null : BorderRadius.circular(size * 0.18),
        border: source == 'metacritic'
            ? Border.all(color: const Color(0xFFFFCC34), width: 3)
            : null,
      ),
      child: text.isEmpty
          ? Icon(Icons.star_rounded, color: fg, size: size * 0.6)
          : FittedBox(
              child: Padding(
                padding: EdgeInsets.all(size * 0.12),
                child: Text(text,
                    style: TextStyle(
                        color: fg,
                        fontWeight: FontWeight.w900,
                        fontSize: size * 0.4,
                        letterSpacing: -0.5,
                        height: 1)),
              ),
            ),
    );
  }
}

/// Récompenses, box-office, classification : icône dans une pastille
/// teintée, intitulé discret, valeur.
class _ExtraFact extends StatelessWidget {
  const _ExtraFact({
    required this.icon,
    required this.color,
    required this.caption,
    required this.value,
    this.expand = true,
  });

  final IconData icon;
  final Color color;
  final String caption;
  final String value;

  /// Faux (bandeau) : la largeur du texte, sur une ligne.
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm, vertical: AppSpacing.xs + 4),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.18),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color, size: scaler.scale(26)),
          ),
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            fit: expand ? FlexFit.tight : FlexFit.loose,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(caption,
                    style: AppText.label.copyWith(
                        fontSize: AppText.label.fontSize! * 0.8,
                        color: AppColors.textMuted)),
                Text(value,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.label.copyWith(
                        color: AppColors.text, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
