import 'package:design_system/design_system.dart';
import 'package:epikodi_client/epikodi_client.dart' show ApiException;
import 'package:flutter/material.dart';

import '../api/api.dart';
import '../l10n/app_localizations.dart';
import '../library/search_view.dart' show EscapeLeavesField;
import '../library/media_details.dart' show formatDuration;
import '../library/media_card.dart' show LibraryMessage;
import '../widgets/pill_button.dart';
import '../widgets/tv_page.dart';

/// « Sources en ligne » : le catalogue des extensions `source` (Internet
/// Archive…), parcouru comme la médiathèque : dossiers, affiches, fiche,
/// « Lecture ». Réservé aux profils sans restriction (le cœur renvoie une
/// liste vide sinon) : ce catalogue n'est pas classifié.
class SourceBrowser extends StatefulWidget {
  const SourceBrowser({super.key, required this.api});

  final Api api;

  @override
  State<SourceBrowser> createState() => _SourceBrowserState();
}

class _SourceBrowserState extends State<SourceBrowser> {
  late Future<List<Map<String, dynamic>>> _sources =
      widget.api.fetchExtensionSources();
  String? _source;

  /// Dossiers ouverts (fil d'Ariane) : `(path, title)`.
  final _trail = <(String, String)>[('/', '')];
  final _search = TextEditingController();
  String _query = '';
  int _page = 1;
  Future<Map<String, dynamic>>? _listing;
  final _items = <Map<String, dynamic>>[];
  bool _hasMore = false;

  /// Première carte : reçoit le focus quand on change de dossier (sinon il
  /// retomberait dans le menu de gauche).
  final _first = FocusNode(debugLabel: 'online-first');

  @override
  void dispose() {
    _first.dispose();
    _search.dispose();
    super.dispose();
  }

  void _open(String source) {
    setState(() {
      _source = source;
      _trail
        ..clear()
        ..add(('/', ''));
      _query = '';
      _search.clear();
      _reload();
    });
  }

  void _reload({bool more = false, bool focusFirst = false}) {
    final id = _source;
    if (id == null) return;
    _page = more ? _page + 1 : 1;
    if (!more) _items.clear();
    final page = _page;
    _listing = (_query.isEmpty
            ? widget.api.browseSource(id, path: _trail.last.$1, page: page)
            : widget.api.searchSource(id, _query, page: page))
        .then((r) {
      if (!mounted) return r;
      setState(() {
        _items.addAll((r['items'] as List? ?? const [])
            .whereType<Map<String, dynamic>>());
        _hasMore = r['has_more'] == true;
      });
      if (focusFirst) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _first.context != null) _first.requestFocus();
        });
      }
      return r;
    });
  }

  void _enter(Map<String, dynamic> folder) {
    setState(() {
      _trail.add(('${folder['path']}', '${folder['title']}'));
      _reload(focusFirst: true);
    });
  }

  void _up() {
    if (_trail.length <= 1) return;
    setState(() {
      _trail.removeLast();
      _reload(focusFirst: true);
    });
  }

  void _doSearch() {
    setState(() {
      _query = _search.text.trim();
      _reload(focusFirst: true);
    });
  }

  Future<void> _details(Map<String, dynamic> item) async {
    final id = _source!;
    await showDialog<void>(
      context: context,
      builder: (_) => _ItemDialog(api: widget.api, source: id, item: item),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _sources,
      builder: (context, snap) {
        if (!snap.hasData && !snap.hasError) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          final e = snap.error;
          return LibraryMessage(
            worried: true,
            text: e is ApiException ? e.message : l10n.libraryLoadError,
            actionText: l10n.retry,
            onAction: () => setState(() {
              _sources = widget.api.fetchExtensionSources();
            }),
          );
        }
        final sources = snap.data!;
        if (sources.isEmpty) {
          return LibraryMessage(
              icon: Icons.cloud_off_rounded, text: l10n.noOnlineSources);
        }
        if (_source == null || !sources.any((s) => s['id'] == _source)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _source == null) _open('${sources.first['id']}');
          });
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final s in sources)
                  FocusableCard(
                    key: ValueKey('online-source-${s['id']}'),
                    borderRadius: 999,
                    semanticLabel: '${s['name']}',
                    onTap: () => _open('${s['id']}'),
                    padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md, vertical: AppSpacing.xs),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.cloud_rounded,
                          color: s['id'] == _source
                              ? AppColors.primary
                              : AppColors.textMuted),
                      const SizedBox(width: AppSpacing.xs),
                      Text('${s['name']}',
                          style: AppText.label.copyWith(
                              color: s['id'] == _source
                                  ? AppColors.text
                                  : AppColors.textMuted,
                              fontWeight: FontWeight.w600)),
                    ]),
                  ),
                SizedBox(
                  width: MediaQuery.textScalerOf(context).scale(420),
                  child: EscapeLeavesField(
                      child: TextField(
                    key: const ValueKey('online-search'),
                    controller: _search,
                    style: AppText.label.copyWith(color: AppColors.text),
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _doSearch(),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: l10n.searchInSource,
                      hintStyle: AppText.label,
                      prefixIcon: Icon(Icons.search_rounded,
                          color: AppColors.textMuted),
                      filled: true,
                      fillColor: AppColors.surface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide:
                            BorderSide(color: AppColors.focus, width: 3),
                      ),
                    ),
                  )),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            if (_trail.length > 1 || _query.isNotEmpty)
              Row(children: [
                PillButton(
                  key: const ValueKey('online-up'),
                  icon: Icons.arrow_upward_rounded,
                  text: l10n.back,
                  onTap: _query.isNotEmpty
                      ? () => setState(() {
                            _query = '';
                            _search.clear();
                            _reload();
                          })
                      : _up,
                ),
                const SizedBox(width: AppSpacing.md),
                Flexible(
                  child: Text(
                      _query.isNotEmpty
                          ? l10n.resultsFor(_query)
                          : _trail.skip(1).map((t) => t.$2).join(' › '),
                      style: AppText.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ),
              ]),
            Expanded(
              child: FutureBuilder<Map<String, dynamic>>(
                future: _listing,
                builder: (context, snap) {
                  final loading = snap.connectionState != ConnectionState.done;
                  if (snap.hasError && _items.isEmpty) {
                    final e = snap.error;
                    return LibraryMessage(
                      worried: true,
                      text:
                          e is ApiException ? e.message : l10n.libraryLoadError,
                      actionText: l10n.retry,
                      onAction: () => setState(_reload),
                    );
                  }
                  if (loading && _items.isEmpty) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (_items.isEmpty) {
                    return LibraryMessage(
                        icon: Icons.search_off_rounded, text: l10n.noResults);
                  }
                  return SingleChildScrollView(
                    padding: const EdgeInsets.all(AppSpacing.sm).copyWith(
                        bottom:
                            AppSpacing.sm + TvSafeArea.bottomBarInset(context)),
                    child: Wrap(
                      spacing: AppSpacing.md,
                      runSpacing: AppSpacing.md,
                      children: [
                        for (final (i, it) in _items.indexed)
                          _SourceCard(
                            key: ValueKey('online-item-${it['id']}'),
                            focusNode: i == 0 ? _first : null,
                            item: it,
                            autofocus: i == 0 && _page == 1,
                            onTap: () => it['kind'] == 'folder'
                                ? _enter(it)
                                : _details(it),
                          ),
                        if (_hasMore)
                          PillButton(
                            key: const ValueKey('online-more'),
                            icon: Icons.expand_more_rounded,
                            text: l10n.loadMore,
                            onTap: () => setState(() => _reload(more: true)),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SourceCard extends StatelessWidget {
  const _SourceCard({
    super.key,
    required this.item,
    required this.onTap,
    this.autofocus = false,
    this.focusNode,
  });

  final Map<String, dynamic> item;
  final VoidCallback onTap;
  final bool autofocus;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final folder = item['kind'] == 'folder';
    final w = scaler.scale(folder ? 300 : 220);
    final h = scaler.scale(folder ? 170 : 300);
    final thumb = item['thumbnail'];
    final title = '${item['title']}';
    final year = item['year'];
    final textStyle =
        AppText.label.copyWith(color: AppColors.text, height: 1.25);
    final line = scaler.scale((AppText.label.fontSize ?? 28) * 1.25);
    // + 2 px : arrondis du moteur de texte sur des hauteurs fractionnaires.
    final textBox = (folder ? line : line * 3) + 2;
    // Hauteur de ligne imposée : quelle que soit la police du thème, les
    // lignes font exactement `line` et la zone de texte ne déborde pas.
    final strut = StrutStyle(
        fontSize: AppText.label.fontSize ?? 28,
        height: 1.25,
        forceStrutHeight: true);
    return FocusableCard(
      autofocus: autofocus,
      focusNode: focusNode,
      onTap: onTap,
      semanticLabel: '${item['accessible_label'] ?? title}',
      padding: const EdgeInsets.all(AppSpacing.xs),
      child: SizedBox(
        width: w,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.md),
              child: SizedBox(
                width: w,
                height: h,
                child: Stack(fit: StackFit.expand, children: [
                  Container(color: AppColors.surfaceHigh),
                  if (thumb is String && thumb.startsWith('https://'))
                    Image.network(thumb,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox()),
                  if (folder)
                    Container(
                      alignment: Alignment.bottomLeft,
                      padding: const EdgeInsets.all(AppSpacing.xs),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Colors.black87],
                        ),
                      ),
                      child: Icon(Icons.folder_rounded,
                          color: Colors.white, size: scaler.scale(36)),
                    ),
                ]),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            // Hauteur fixe (2 lignes de titre + l'année) : toutes les
            // cartes d'une grille ont la même taille.
            SizedBox(
              height: textBox,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      maxLines: folder ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                      strutStyle: strut,
                      style: textStyle),
                  if (year != null && !folder)
                    Text('$year',
                        maxLines: 1, strutStyle: strut, style: AppText.label),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Fiche d'un élément d'une source : résumé, durée, licence, « Lecture ».
class _ItemDialog extends StatefulWidget {
  const _ItemDialog(
      {required this.api, required this.source, required this.item});

  final Api api;
  final String source;
  final Map<String, dynamic> item;

  @override
  State<_ItemDialog> createState() => _ItemDialogState();
}

class _ItemDialogState extends State<_ItemDialog> {
  late final Future<Map<String, dynamic>> _future =
      widget.api.sourceItem(widget.source, '${widget.item['id']}');
  String? _error;

  Future<void> _play() async {
    try {
      await widget.api.playSourceItem(widget.source, '${widget.item['id']}');
      if (mounted) Navigator.of(context).pop();
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scaler = MediaQuery.textScalerOf(context);
    return Dialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: scaler.scale(1100)),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: FutureBuilder<Map<String, dynamic>>(
            future: _future,
            builder: (context, snap) {
              final it = {...widget.item, ...?snap.data};
              final overview = '${it['overview'] ?? ''}';
              final duration = it['duration_s'];
              final license = it['license'];
              final offline = it['offline'] == true;
              final thumb = it['thumbnail'];
              final info = Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${it['title']}', style: AppText.headline, maxLines: 2),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      children: [
                        if (it['year'] != null) TvChip(text: '${it['year']}'),
                        if (duration is num)
                          TvChip(
                              text: formatDuration(l10n, duration.toInt(),
                                  kind: it['kind']),
                              icon: Icons.schedule_rounded),
                        if (license is String && license.isNotEmpty)
                          TvChip(text: license, icon: Icons.copyright_rounded),
                        if (offline)
                          TvChip(
                              text: l10n.offlineCopy,
                              color: AppColors.accent,
                              icon: Icons.cloud_off_rounded),
                      ]),
                  const SizedBox(height: AppSpacing.md),
                  if (!snap.hasData && !snap.hasError)
                    const LinearProgressIndicator(),
                  if (overview.isNotEmpty)
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: scaler.scale(320)),
                      child: SingleChildScrollView(
                          child: Text(overview, style: AppText.body)),
                    ),
                  if (_error != null || snap.hasError) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                        _error ??
                            (snap.error is ApiException
                                ? (snap.error as ApiException).message
                                : l10n.libraryLoadError),
                        style: AppText.label.copyWith(color: AppColors.error)),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  Wrap(spacing: AppSpacing.md, children: [
                    FocusableCard(
                      autofocus: true,
                      key: const ValueKey('online-play'),
                      borderRadius: 999,
                      semanticLabel: l10n.play,
                      onTap: _play,
                      padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.lg, vertical: AppSpacing.sm),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.play_arrow_rounded,
                            color: AppColors.text, size: scaler.scale(32)),
                        const SizedBox(width: AppSpacing.xs),
                        Text(l10n.play,
                            style: AppText.body
                                .copyWith(fontWeight: FontWeight.w600)),
                      ]),
                    ),
                    PillButton(
                        text: l10n.close,
                        onTap: () => Navigator.of(context).pop()),
                  ]),
                ],
              );
              // L'affiche vue dans la liste, en grand à gauche.
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    child: SizedBox(
                      width: scaler.scale(260),
                      height: scaler.scale(390),
                      child: Stack(fit: StackFit.expand, children: [
                        Container(color: AppColors.surfaceHigh),
                        Icon(Icons.movie_rounded,
                            color: AppColors.textMuted, size: scaler.scale(64)),
                        if (thumb is String && thumb.startsWith('https://'))
                          Image.network(thumb,
                              fit: BoxFit.cover,
                              excludeFromSemantics: true,
                              errorBuilder: (_, __, ___) => const SizedBox()),
                      ]),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.lg),
                  Flexible(child: info),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
