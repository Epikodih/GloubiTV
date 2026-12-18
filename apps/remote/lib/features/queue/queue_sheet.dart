import 'dart:math';

import 'package:design_system/design_system.dart';
import 'package:epikodi_client/epikodi_client.dart' show ApiException;
import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme.dart';
import '../browse/library_api.dart';
import '../browse/media_thumb.dart';
import '../playback/playback_controller.dart';

/// File d'attente (elle vit dans le cœur) : lire un élément, le retirer,
/// tout vider. Se relit quand l'état du lecteur change (suivant…).
Future<void> showQueueSheet(BuildContext context) {
  final api = PlaybackScope.apiOf(context);
  final playback = PlaybackScope.read(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    builder: (_) => PlaybackScope(
      controller: playback,
      api: api,
      child: const FractionallySizedBox(heightFactor: 0.8, child: QueueView()),
    ),
  );
}

class QueueView extends StatefulWidget {
  const QueueView({super.key});

  @override
  State<QueueView> createState() => _QueueViewState();
}

class _QueueViewState extends State<QueueView> {
  Map<String, dynamic>? _queue;
  String? _error;
  Object? _playingId;
  bool? _shuffle;
  final _random = Random();

  LibraryApi get _api => PlaybackScope.apiOf(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Le média en cours a changé (suivant, autre appareil), ou l'aléatoire :
    // on relit (le cœur donne la file dans l'ordre où elle sera lue).
    final playback = PlaybackScope.of(context);
    final playing = playback.state?['now_playing'];
    final id = playing is Map ? playing['queue_item_id'] : null;
    if (_queue == null || id != _playingId || playback.shuffle != _shuffle) {
      _playingId = id;
      _shuffle = playback.shuffle;
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final q = await _api.queue();
      if (mounted) setState(() => _queue = q);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _run(Future<Object?> Function() action) async {
    try {
      await action();
      await _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  /// Lance la file : dans l'ordre depuis le premier élément, ou en
  /// aléatoire depuis un élément tiré au sort (le reste est mélangé).
  Future<void> _start(List<Map<String, dynamic>> items,
      {required bool shuffle}) async {
    final playback = PlaybackScope.read(context);
    final ordered = [...items]..sort((a, b) =>
        ((a['position'] as num?) ?? 0).compareTo((b['position'] as num?) ?? 0));
    final first =
        shuffle ? ordered[_random.nextInt(ordered.length)] : ordered.first;
    await _run(() async {
      await playback.setShuffle(shuffle);
      return _api.playQueueItem(first['id']);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final q = _queue;
    final items = [
      for (final i in q?['items'] as List? ?? const [])
        if (i is Map<String, dynamic>) i,
    ];
    final current = q?['current_item_id'];
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.md, AppSpacing.md, AppSpacing.sm, 0),
            child: Row(children: [
              Expanded(
                  child: Text(l10n.queueTitle,
                      style: RemoteText.headline,
                      semanticsLabel: l10n.queueTitle)),
              if (items.isNotEmpty)
                TextButton.icon(
                  key: const ValueKey('queue-clear'),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: () => _run(_api.clearQueue),
                  icon: const Icon(Icons.clear_all_rounded),
                  label: Text(l10n.queueClear),
                ),
            ]),
          ),
          if (items.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.xs),
              child: Row(children: [
                Expanded(
                  child: _QueueAction(
                    key: const ValueKey('queue-play'),
                    icon: Icons.play_arrow_rounded,
                    label: l10n.queuePlayInOrder,
                    primary: true,
                    onTap: () => _start(items, shuffle: false),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: _QueueAction(
                    key: const ValueKey('queue-shuffle'),
                    icon: Icons.shuffle_rounded,
                    label: l10n.playShuffle,
                    primary: false,
                    onTap: () => _start(items, shuffle: true),
                  ),
                ),
              ]),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Text(_error!, style: RemoteText.muted),
            ),
          Expanded(
            child: q == null && _error == null
                ? const Center(child: CircularProgressIndicator())
                : items.isEmpty
                    ? Center(
                        child: Text(l10n.queueEmpty, style: RemoteText.muted))
                    : _list(l10n, items, current),
          ),
        ],
      ),
    );
  }
}

extension on _QueueViewState {
  /// Comme le lecteur de l'iPhone : le morceau en cours en haut, puis ce
  /// qui suit ; l'historique (déjà lu) est au-dessus, on remonte pour le
  /// voir.
  Widget _list(AppLocalizations l10n, List<Map<String, dynamic>> items,
      Object? current) {
    final at = items.indexWhere((i) => i['id'] == current);
    final history =
        at < 0 ? const <Map<String, dynamic>>[] : items.sublist(0, at);
    final upcoming = at < 0 ? items : items.sublist(at + 1);
    Widget tile(Map<String, dynamic> item, {bool past = false}) => _QueueTile(
          item: item,
          current: item['id'] == current,
          past: past,
          onPlay: () => _run(() => _api.playQueueItem(item['id'])),
          onRemove: () => _run(() => _api.removeFromQueue(item['id'])),
        );
    const center = ValueKey('queue-now');
    return CustomScrollView(
      key: const ValueKey('queue-list'),
      center: center,
      slivers: [
        // Au-dessus du centre, la liste se construit vers le haut : le plus
        // récent juste au-dessus du morceau en cours.
        if (history.isNotEmpty) ...[
          SliverList.list(children: [
            for (final item in history.reversed) tile(item, past: true),
            _SectionLabel(l10n.queueHistory,
                key: const ValueKey('queue-history'),
                icon: Icons.history_rounded),
          ]),
        ],
        SliverList.list(key: center, children: [
          if (at >= 0) tile(items[at]),
          if (upcoming.isNotEmpty)
            _SectionLabel(l10n.queueUpNext,
                key: const ValueKey('queue-up-next'),
                icon: Icons.queue_music_rounded),
          for (final item in upcoming) tile(item),
        ]),
        // De la place sous la fin : le morceau en cours peut rester en haut.
        const SliverFillRemaining(hasScrollBody: false, child: SizedBox()),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text, {super.key, required this.icon});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.xs),
          child: Row(children: [
            Icon(icon, size: 18, color: AppColors.textMuted),
            const SizedBox(width: 6),
            Text(text,
                style: RemoteText.muted.copyWith(fontWeight: FontWeight.w700)),
          ]),
        ),
      );
}

class _QueueTile extends StatelessWidget {
  const _QueueTile({
    required this.item,
    required this.current,
    this.past = false,
    required this.onPlay,
    required this.onRemove,
  });

  final Map<String, dynamic> item;
  final bool current;

  /// Déjà lu (historique) : en retrait.
  final bool past;
  final VoidCallback onPlay;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final api = PlaybackScope.apiOf(context);
    final media = (item['media'] as Map?)?.cast<String, dynamic>() ?? const {};
    final title = '${media['title'] ?? ''}';
    final tile = ListTile(
      key: ValueKey('queue-${item['id']}'),
      minTileHeight: 64,
      selected: current,
      leading: MediaThumb(
        url: api.posterUrl(media),
        headers: api.imageHeaders,
        kind: media['kind'] as String?,
        size: 40,
        square: true,
      ),
      title: Text(title,
          maxLines: 1, overflow: TextOverflow.ellipsis, style: RemoteText.body),
      // « En cours » écrit, pas seulement en couleur.
      subtitle: current
          ? Row(children: [
              const Icon(Icons.equalizer_rounded, size: 16),
              const SizedBox(width: 4),
              Text(l10n.queueCurrent),
            ])
          : null,
      onTap: onPlay,
      trailing: IconButton(
        tooltip: l10n.queueRemove(title),
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        onPressed: onRemove,
        icon: const Icon(Icons.remove_circle_outline_rounded),
      ),
    );
    return past ? Opacity(opacity: 0.6, child: tile) : tile;
  }
}

/// Bouton de la file : « Lire dans l'ordre » (dégradé) ou « Lecture
/// aléatoire » (contour).
class _QueueAction extends StatelessWidget {
  const _QueueAction({
    super.key,
    required this.icon,
    required this.label,
    required this.primary,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool primary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = primary ? Colors.white : AppColors.text;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(
            gradient: primary ? AppBrand.gradient : null,
            color: primary ? null : AppColors.surfaceHigh,
            borderRadius: BorderRadius.circular(999),
          ),
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: 48,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: color),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: RemoteText.body.copyWith(
                            color: color, fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
