import 'dart:async';
import 'dart:math';

import 'package:design_system/design_system.dart';
import 'package:epikodi_client/epikodi_client.dart' show ApiException;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import '../api/api.dart';
import '../l10n/app_localizations.dart';
import '../library/media_card.dart';
import '../library/media_details.dart';
import '../widgets/pill_button.dart';
import '../widgets/tv_page.dart';
import 'server_player.dart';

/// Accès à la file pour le lecteur et la barre de musique, qui sont hors de
/// la médiathèque : donné par elle tant qu'un profil est ouvert (la file
/// demande un profil), `null` sinon.
Api? queueApi;

const queueRouteName = 'queue';

Route<void> queueRoute(Api api) => MaterialPageRoute<void>(
      settings: const RouteSettings(name: queueRouteName),
      builder: (_) => QueueScreen(api: api),
    );

/// File d'attente (elle vit dans le cœur, la même que sur le téléphone) :
/// le média en cours en haut, la suite en dessous, l'historique au-dessus
/// (↑ pour le voir). OK lit une ligne, → atteint « Retirer », ← les actions.
/// Se relit quand la file ou le média en cours change.
class QueueScreen extends StatefulWidget {
  const QueueScreen({super.key, required this.api});

  final Api api;

  @override
  State<QueueScreen> createState() => _QueueScreenState();
}

/// Focus d'une ligne : la ligne elle-même, ou son bouton « Retirer ».
typedef _Spot = ({Object? id, bool remove});

class _QueueScreenState extends State<QueueScreen> {
  List<Map<String, dynamic>>? _items;
  Object? _current;
  String? _error;

  StreamSubscription<Map<String, dynamic>>? _events;
  (Object?, Object?)? _playing;

  final _scroll = ScrollController();
  final _nodes = <_Spot, FocusNode>{};
  final _random = Random();

  /// Seule la dernière lecture demandée compte.
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _events ??= PlaybackHost.eventsOf(context)?.listen(_onEvent);
  }

  @override
  void dispose() {
    _events?.cancel();
    _scroll.dispose();
    for (final n in _nodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  void _onEvent(Map<String, dynamic> event) {
    if (event['type'] == 'queue.changed') {
      _load();
    } else if (event['type'] == 'player.state') {
      final data = event['data'];
      if (data is! Map) return;
      final now = data['now_playing'];
      final playing =
          (now is Map ? now['queue_item_id'] : null, data['shuffle']);
      final known = _playing;
      _playing = playing;
      if (known != null && known != playing) _load();
    }
  }

  FocusNode _node(Object? id, {bool remove = false}) => _nodes.putIfAbsent(
      (id: id, remove: remove),
      () => FocusNode(debugLabel: remove ? 'queue.remove' : 'queue.item'));

  _Spot? get _focused {
    for (final e in _nodes.entries) {
      if (e.value.hasFocus) return e.key;
    }
    return null;
  }

  Future<void> _load() async {
    final request = ++_request;
    try {
      final q = await widget.api.fetchQueue();
      if (!mounted || request != _request) return;
      _show(q);
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() => _error = _message(e));
    }
  }

  String _message(Object e) => e is ApiException
      ? e.message
      : AppLocalizations.of(context)!.queueUpdateError;

  /// Affiche la file reçue et garde le focus à sa place : sur le média en
  /// cours s'il y était, sur la ligne suivante si la sienne a disparu.
  void _show(Map<String, dynamic> q) {
    final before = _items;
    final items = [
      for (final i in q['items'] as List? ?? const [])
        if (i is Map<String, dynamic>) i,
    ];
    final current = q['current_item_id'];
    final ids = [for (final i in items) i['id']];
    final focus = _focused;

    _Spot? target;
    if (before == null) {
      if (ids.isNotEmpty) {
        target =
            (id: ids.contains(current) ? current : ids.first, remove: false);
      }
    } else if (focus != null) {
      if (focus.id == _current &&
          current != _current &&
          ids.contains(current)) {
        target = (id: current, remove: false);
      } else if (ids.contains(focus.id)) {
        target = focus;
      } else if (ids.isNotEmpty) {
        final at = before.indexWhere((i) => i['id'] == focus.id);
        target = (id: ids[at.clamp(0, ids.length - 1)], remove: focus.remove);
      }
    }
    // La ligne choisie peut changer de place : son focus lui est rendu.
    final toTop = target != null && target.id == current && target != focus;
    setState(() {
      _items = items;
      _current = current;
      _error = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (target != null) {
        _node(target.id, remove: target.remove).requestFocus();
      } else if (focus != null) {
        FocusScope.of(context).nextFocus(); // file vide : bouton Retour
      }
      if (toTop) {
        // Après le défilement qui suit le focus : média en cours en haut.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
        });
        WidgetsBinding.instance.scheduleFrame();
      }
      // Lignes disparues : leur focus ne sert plus.
      _nodes.removeWhere((spot, node) {
        if (ids.contains(spot.id)) return false;
        node.dispose();
        return true;
      });
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
      await _load();
    } catch (e) {
      if (mounted) showErrorToast(context, _message(e), scale: tvToastScale);
    }
  }

  /// Relance la file : dans l'ordre depuis le début, ou mélangée depuis un
  /// élément tiré au sort.
  void _start({required bool shuffle}) {
    final items = [...?_items]..sort((a, b) =>
        ((a['position'] as num?) ?? 0).compareTo((b['position'] as num?) ?? 0));
    if (items.isEmpty) return;
    final first = shuffle ? items[_random.nextInt(items.length)] : items.first;
    _run(() async {
      await widget.api.setShuffle(shuffle);
      await widget.api.playQueueItem(first['id']);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final items = _items;
    final at = items?.indexWhere((i) => i['id'] == _current) ?? -1;
    final Widget body;
    if (items == null) {
      body = Center(
          child: _error == null
              ? const CircularProgressIndicator()
              : Text(_error!, style: AppText.body));
    } else if (items.isEmpty) {
      body = Center(
          child: Text(l10n.queueEmpty,
              style: AppText.body.copyWith(color: AppColors.textMuted)));
    } else {
      body = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // À gauche, pas au-dessus : ← les atteint de n'importe quelle
          // ligne, sans remonter tout l'historique.
          SizedBox(
            width: MediaQuery.textScalerOf(context).scale(400),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PillButton(
                      key: const ValueKey('queue-play'),
                      icon: Icons.play_arrow_rounded,
                      text: l10n.queuePlayInOrder,
                      focusScale: 1,
                      onTap: () => _start(shuffle: false)),
                  const SizedBox(height: AppSpacing.sm),
                  PillButton(
                      key: const ValueKey('queue-shuffle'),
                      icon: Icons.shuffle_rounded,
                      text: l10n.playShuffle,
                      focusScale: 1,
                      onTap: () => _start(shuffle: true)),
                  const SizedBox(height: AppSpacing.sm),
                  PillButton(
                      key: const ValueKey('queue-clear'),
                      icon: Icons.clear_all_rounded,
                      text: l10n.queueClear,
                      focusScale: 1,
                      onTap: () => _run(widget.api.clearQueue)),
                ],
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.lg),
          Expanded(child: _list(l10n, items, at)),
        ],
      );
    }
    return TvPage(
      title: l10n.queueTitle,
      subtitle: items == null || items.isEmpty
          ? null
          : [
              l10n.queueUpNextCount(items.length - at - 1),
              if (at > 0) l10n.queueHistoryCount(at),
            ].join(' · '),
      maxWidth: 1600,
      scroll: false,
      child: body,
    );
  }

  Widget _list(
      AppLocalizations l10n, List<Map<String, dynamic>> items, int at) {
    final history =
        at < 0 ? const <Map<String, dynamic>>[] : items.sublist(0, at);
    final upcoming = items.sublist(at + 1);
    Widget row(Map<String, dynamic> item, {bool past = false}) {
      final id = item['id'];
      return _QueueRow(
        key: ValueKey('queue-row-$id'),
        item: item,
        baseUrl: widget.api.baseUrl,
        current: id == _current,
        past: past,
        focusNode: _node(id),
        removeNode: _node(id, remove: true),
        onPlay: () => _run(() => widget.api.playQueueItem(id)),
        onRemove: () => _run(() => widget.api.removeFromQueue(id)),
      );
    }

    const center = ValueKey('queue-now');
    return CustomScrollView(
      key: const ValueKey('queue-list'),
      controller: _scroll,
      center: center,
      // Lignes voisines déjà construites : les flèches les trouvent.
      scrollCacheExtent: const ScrollCacheExtent.pixels(800),
      slivers: [
        // Au-dessus du centre, la liste se construit vers le haut : le plus
        // récent juste au-dessus du média en cours.
        if (history.isNotEmpty)
          SliverList.builder(
            itemCount: history.length + 1,
            itemBuilder: (_, i) => i == history.length
                ? _SectionLabel(l10n.queueHistory, Icons.history_rounded)
                : row(history[history.length - 1 - i], past: true),
          ),
        SliverList.list(key: center, children: [
          if (at >= 0) row(items[at]),
          if (upcoming.isNotEmpty)
            _SectionLabel(l10n.queueUpNext, Icons.queue_music_rounded),
        ]),
        SliverList.builder(
          itemCount: upcoming.length,
          itemBuilder: (_, i) => row(upcoming[i]),
        ),
        // De la place sous la fin : le média en cours peut rester en haut.
        const SliverFillRemaining(hasScrollBody: false, child: SizedBox()),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text, this.icon);

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.sm, AppSpacing.sm, AppSpacing.sm, AppSpacing.xs),
          child: Row(children: [
            Icon(icon,
                size: MediaQuery.textScalerOf(context).scale(28),
                color: AppColors.textMuted),
            const SizedBox(width: AppSpacing.xs),
            Text(text,
                style: AppText.label.copyWith(
                    color: AppColors.textMuted, fontWeight: FontWeight.w700)),
          ]),
        ),
      );
}

class _QueueRow extends StatelessWidget {
  const _QueueRow({
    super.key,
    required this.item,
    required this.baseUrl,
    required this.current,
    required this.past,
    required this.focusNode,
    required this.removeNode,
    required this.onPlay,
    required this.onRemove,
  });

  final Map<String, dynamic> item;
  final String baseUrl;
  final bool current;

  /// Déjà lu (historique) : en retrait.
  final bool past;
  final FocusNode focusNode;
  final FocusNode removeNode;
  final VoidCallback onPlay;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scaler = MediaQuery.textScalerOf(context);
    final media = (item['media'] as Map?)?.cast<String, dynamic>() ?? const {};
    final title = '${media['title'] ?? ''}';
    final d = media['duration_s'];
    final duration = d is num && d > 0
        ? formatDuration(l10n, d.toInt(), kind: media['kind'])
        : null;
    final thumb = scaler.scale(64);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Row(children: [
        Expanded(
          child: FocusableCard(
            key: ValueKey('queue-item-${item['id']}'),
            focusNode: focusNode,
            focusScale: 1,
            onTap: onPlay,
            semanticLabel: [
              l10n.playTitle(title),
              if (current) l10n.queueCurrent,
              if (duration != null) duration,
            ].join(', '),
            padding: const EdgeInsets.all(AppSpacing.xs),
            // Sur le contenu seulement : le contour du focus reste net.
            child: Opacity(
                opacity: past ? 0.6 : 1,
                child: Row(children: [
                  MediaPoster(
                      item: media, baseUrl: baseUrl, size: Size(thumb, thumb)),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.body
                                .copyWith(fontWeight: FontWeight.w600)),
                        // « En cours » écrit, pas seulement en couleur.
                        if (current)
                          Row(children: [
                            Icon(Icons.equalizer_rounded,
                                size: scaler.scale(24),
                                color: AppColors.primary),
                            const SizedBox(width: AppSpacing.xs),
                            Flexible(
                              child: Text(l10n.queueCurrent,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.label
                                      .copyWith(color: AppColors.primary)),
                            ),
                          ]),
                      ],
                    ),
                  ),
                  if (duration != null) ...[
                    const SizedBox(width: AppSpacing.sm),
                    Text(duration,
                        style:
                            AppText.label.copyWith(color: AppColors.textMuted)),
                  ],
                  const SizedBox(width: AppSpacing.sm),
                ])),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        FocusableCard(
          key: ValueKey('queue-remove-${item['id']}'),
          focusNode: removeNode,
          focusScale: 1,
          borderRadius: 999,
          onTap: onRemove,
          semanticLabel: l10n.queueRemove(title),
          padding: const EdgeInsets.all(AppSpacing.xs),
          child: Icon(Icons.remove_circle_outline_rounded,
              size: scaler.scale(36), color: AppColors.text),
        ),
      ]),
    );
  }
}
