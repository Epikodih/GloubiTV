import 'package:design_system/design_system.dart';
import 'package:epikodi_client/epikodi_client.dart' show ApiException;
import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme.dart';
import '../../widgets/buttons.dart';
import '../playback/playback_controller.dart';
import 'media_tile.dart' show SectionTitle;
import 'media_page.dart' show runPlayAction;

/// Catégorie « En ligne » : les sources des extensions (Internet Archive…),
/// comme sur la TV. Dossiers et films en affiches ; un film ouvre sa fiche
/// (affiche, résumé, licence) avec « Lire sur la TV ».
class OnlineView extends StatefulWidget {
  const OnlineView({super.key});

  @override
  State<OnlineView> createState() => _OnlineViewState();
}

class _OnlineViewState extends State<OnlineView> {
  Future<List<Map<String, dynamic>>>? _sources;
  String? _source;

  /// Dossiers ouverts : `(path, title)`.
  final _trail = <(String, String)>[('/', '')];
  final _items = <Map<String, dynamic>>[];
  Future<void>? _listing;
  int _page = 1;
  bool _hasMore = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sources ??= _loadSources();
  }

  Future<List<Map<String, dynamic>>> _loadSources() async {
    final list = await PlaybackScope.apiOf(context).onlineSources();
    if (list.isNotEmpty && mounted) _open('${list.first['id']}');
    return list;
  }

  void _open(String source) {
    _source = source;
    _trail
      ..clear()
      ..add(('/', ''));
    _load();
  }

  void _load({bool more = false}) {
    final source = _source;
    if (source == null) return;
    final api = PlaybackScope.apiOf(context);
    _page = more ? _page + 1 : 1;
    if (!more) _items.clear();
    final f =
        api.browseOnline(source, path: _trail.last.$1, page: _page).then((r) {
      if (!mounted) return;
      setState(() {
        _items.addAll((r['items'] as List? ?? const [])
            .whereType<Map<String, dynamic>>());
        _hasMore = r['has_more'] == true;
      });
    });
    setState(() {
      _listing = f;
    });
  }

  void _enter(Map<String, dynamic> folder) {
    _trail.add(('${folder['path']}', '${folder['title']}'));
    _load();
  }

  void _up() {
    if (_trail.length <= 1) return;
    _trail.removeLast();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _sources,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return _Message(
            text: _errorText(l10n, snap.error),
            onRetry: () => setState(() {
              _sources = _loadSources();
            }),
          );
        }
        final sources = snap.data ?? const [];
        if (sources.isEmpty) {
          return _Message(
              key: const ValueKey('online-no-sources'),
              text: l10n.onlineNoSources);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (sources.length > 1)
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md, AppSpacing.xs, AppSpacing.md, 0),
                  children: [
                    for (final s in sources)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          key: ValueKey('online-source-${s['id']}'),
                          label: Text('${s['name']}'),
                          selected: s['id'] == _source,
                          selectedColor: AppColors.primary,
                          labelStyle: TextStyle(
                              color: s['id'] == _source
                                  ? AppColors.onPrimary
                                  : AppColors.text),
                          onSelected: (_) => _open('${s['id']}'),
                        ),
                      ),
                  ],
                ),
              ),
            if (_trail.length > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.xs, AppSpacing.xs, AppSpacing.md, 0),
                child: Row(children: [
                  IconButton(
                    key: const ValueKey('online-up'),
                    tooltip: l10n.onlineUp,
                    onPressed: _up,
                    icon: Icon(Icons.arrow_back_rounded,
                        color: AppColors.primary),
                  ),
                  Expanded(
                    child: Text(_trail.skip(1).map((t) => t.$2).join(' › '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: RemoteText.title),
                  ),
                ]),
              )
            else
              SectionTitle(
                  '${sources.firstWhere((s) => s['id'] == _source, orElse: () => sources.first)['name']}'),
            Expanded(child: _grid(l10n)),
          ],
        );
      },
    );
  }

  Widget _grid(AppLocalizations l10n) => FutureBuilder<void>(
        future: _listing,
        builder: (context, snap) {
          final loading = snap.connectionState != ConnectionState.done;
          if (snap.hasError && _items.isEmpty) {
            return _Message(
                text: _errorText(l10n, snap.error), onRetry: () => _load());
          }
          if (loading && _items.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }
          if (_items.isEmpty) return _Message(text: l10n.onlineEmpty);
          return LayoutBuilder(builder: (context, c) {
            const spacing = 12.0;
            final columns = c.maxWidth >= 600 ? 5 : (c.maxWidth >= 380 ? 3 : 2);
            final w =
                (c.maxWidth - 2 * AppSpacing.md - (columns - 1) * spacing) /
                    columns;
            return CustomScrollView(
              key: const ValueKey('online-grid'),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md, AppSpacing.xs, AppSpacing.md, 0),
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      crossAxisSpacing: spacing,
                      mainAxisSpacing: spacing + 4,
                      mainAxisExtent: w * 1.5 + 50,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, i) {
                        final it = _items[i];
                        final folder = it['kind'] == 'folder';
                        return _OnlineCard(
                          key: ValueKey('online-item-${it['id']}'),
                          source: _source!,
                          item: it,
                          width: w,
                          onTap: () => folder
                              ? _enter(it)
                              : showOnlineItem(context, _source!, it),
                        );
                      },
                      childCount: _items.length,
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: _hasMore
                        ? GhostButton(
                            key: const ValueKey('online-more'),
                            label: l10n.onlineLoadMore,
                            icon: Icons.expand_more_rounded,
                            onPressed: loading ? null : () => _load(more: true),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
              ],
            );
          });
        },
      );
}

String _errorText(AppLocalizations l10n, Object? e) =>
    e is ApiException ? e.message : l10n.libraryLoadError;

/// Image venue de la source, relayée par le cœur ; sinon une icône sur le
/// dégradé du thème.
class _Thumb extends StatelessWidget {
  const _Thumb({
    required this.source,
    required this.url,
    required this.icon,
    this.iconSize = 40,
  });

  final String source;
  final Object? url;
  final IconData icon;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(AppColors.surfaceHigh, AppColors.primary, 0.35)!,
            Color.lerp(AppColors.surface, AppColors.accent, 0.25)!,
          ],
        ),
      ),
      child: Center(
        child: Icon(icon,
            size: iconSize, color: AppColors.text.withValues(alpha: 0.75)),
      ),
    );
    final api = PlaybackScope.apiOf(context);
    final u = api.onlineImageUrl(source, url);
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: SizedBox.expand(
          child: u != null
              ? Image.network(u,
                  key: ValueKey('online-thumb-$url'),
                  headers: api.imageHeaders,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => placeholder)
              : placeholder,
        ),
      ),
    );
  }
}

/// Un dossier ou un film d'une source en ligne.
class _OnlineCard extends StatelessWidget {
  const _OnlineCard({
    super.key,
    required this.source,
    required this.item,
    required this.width,
    required this.onTap,
  });

  final String source;
  final Map<String, dynamic> item;
  final double width;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final folder = item['kind'] == 'folder';
    final title = '${item['title'] ?? ''}';
    final year = item['year'];
    return Semantics(
      button: true,
      label: '${item['accessible_label'] ?? title}',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: width,
              height: width * 1.5,
              child: Stack(fit: StackFit.expand, children: [
                _Thumb(
                    source: source,
                    url: item['thumbnail'],
                    icon: folder ? Icons.folder_rounded : Icons.movie_rounded,
                    iconSize: width * 0.3),
                if (folder)
                  Positioned(
                    left: 8,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                          shape: BoxShape.circle, gradient: AppBrand.gradient),
                      child: Icon(Icons.folder_open_rounded,
                          size: 18, color: AppColors.onPrimary),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 6),
            Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: RemoteText.body.copyWith(
                    fontSize: 14 * AppText.typography.scale,
                    height: 1.2,
                    fontWeight: FontWeight.w600)),
            Text(year == null ? '' : '$year',
                maxLines: 1,
                style: RemoteText.muted
                    .copyWith(fontSize: 12 * AppText.typography.scale)),
          ],
        ),
      ),
    );
  }
}

/// Fiche d'un film en ligne : affiche, année, durée, licence, résumé et
/// « Lire sur la TV ».
Future<void> showOnlineItem(
    BuildContext context, String source, Map<String, dynamic> item) {
  final api = PlaybackScope.apiOf(context);
  final future = api.onlineItem(source, '${item['id']}');
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    showDragHandle: true,
    builder: (sheet) {
      final l10n = AppLocalizations.of(sheet)!;
      return FractionallySizedBox(
        heightFactor: 0.85,
        child: FutureBuilder<Map<String, dynamic>>(
          future: future,
          builder: (sheet, snap) {
            final it = {...item, ...?snap.data};
            final overview = '${it['overview'] ?? ''}';
            final duration = it['duration_s'];
            final license = it['license'];
            return ListView(
              key: const ValueKey('online-sheet'),
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md, 0, AppSpacing.md, AppSpacing.lg),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    SizedBox(
                      width: 120,
                      height: 180,
                      child: _Thumb(
                          source: source,
                          url: it['thumbnail'],
                          icon: Icons.movie_rounded),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${it['provider'] ?? ''}',
                              style: RemoteText.muted.copyWith(
                                  color: AppColors.primary,
                                  fontWeight: FontWeight.w700)),
                          Text('${it['title'] ?? ''}',
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                              style: RemoteText.headline),
                          const SizedBox(height: 6),
                          Wrap(spacing: 6, runSpacing: 6, children: [
                            if (it['year'] != null) _Chip('${it['year']}'),
                            if (duration is num && duration > 0)
                              _Chip(l10n
                                  .durationMinutes((duration / 60).round())),
                            if (license is String && license.isNotEmpty)
                              _Chip(license),
                            if (it['offline'] == true)
                              _Chip(l10n.onlineOfflineCopy),
                          ]),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                BrandButton(
                  key: const ValueKey('online-play'),
                  label: l10n.playOnTv,
                  icon: Icons.play_arrow_rounded,
                  onPressed: it['playable'] == false
                      ? null
                      : () {
                          Navigator.of(sheet).pop();
                          runPlayAction(
                            context,
                            () => api.playOnline(source, '${item['id']}'),
                            done: l10n.playingOnTv,
                          );
                        },
                ),
                const SizedBox(height: AppSpacing.md),
                if (snap.connectionState != ConnectionState.done)
                  const LinearProgressIndicator(),
                if (snap.hasError)
                  Text(_errorText(l10n, snap.error),
                      style: RemoteText.body.copyWith(color: AppColors.error)),
                if (overview.isNotEmpty)
                  Text(overview,
                      key: const ValueKey('online-overview'),
                      style: RemoteText.body),
              ],
            );
          },
        ),
      );
    },
  );
}

class _Chip extends StatelessWidget {
  const _Chip(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: AppColors.surfaceHigh,
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        child: Text(text,
            style: RemoteText.muted.copyWith(
                fontSize: 13 * AppText.typography.scale,
                color: AppColors.text,
                fontWeight: FontWeight.w600)),
      );
}

class _Message extends StatelessWidget {
  const _Message({super.key, required this.text, this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_rounded, size: 48, color: AppColors.primary),
            const SizedBox(height: AppSpacing.sm),
            Text(text, textAlign: TextAlign.center, style: RemoteText.title),
            if (onRetry != null) ...[
              const SizedBox(height: AppSpacing.md),
              GhostButton(
                  label: l10n.retry,
                  icon: Icons.refresh_rounded,
                  onPressed: onRetry),
            ],
          ],
        ),
      ),
    );
  }
}
