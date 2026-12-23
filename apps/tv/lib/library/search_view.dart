import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../l10n/app_localizations.dart';
import '../remote/remote_keys.dart';
import 'search_filters.dart';
import 'media_views.dart';

/// Barre de recherche de l'en-tête de la médiathèque.
///
/// Elle se remplit depuis le clavier du téléphone (comme les autres champs
/// de la TV). Les résultats et les filtres s'affichent sous l'en-tête
/// ([SearchView]).
class SearchField extends StatelessWidget {
  const SearchField({
    super.key,
    required this.controller,
    required this.focusNode,
    this.onSubmit,
  });

  final TextEditingController controller;
  final FocusNode focusNode;

  /// Entrée, ou texte validé sur le téléphone.
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scaler = MediaQuery.textScalerOf(context);
    return EscapeLeavesField(
        child: TextField(
      key: const ValueKey('search-field'),
      controller: controller,
      focusNode: focusNode,
      maxLength: 60,
      textInputAction: TextInputAction.search,
      onEditingComplete: onSubmit,
      style: AppText.label.copyWith(color: AppColors.text),
      decoration: InputDecoration(
        hintText: l10n.searchHint,
        counterText: '',
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md, vertical: AppSpacing.sm),
        hintStyle: AppText.label,
        prefixIcon: Padding(
          padding:
              const EdgeInsets.only(left: AppSpacing.md, right: AppSpacing.xs),
          child: Icon(Icons.search_rounded,
              size: scaler.scale(32), color: AppColors.textMuted),
        ),
        filled: true,
        fillColor: AppColors.surface.withValues(alpha: 0.8),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: BorderSide(color: AppColors.text, width: 3),
        ),
      ),
    ));
  }
}

/// Barre de recherche : Échap (ou Retour) en sort, le texte et les résultats
/// restent. Sans cela, Échap quitterait la page (retour aux comptes).
class EscapeLeavesField extends StatelessWidget {
  const EscapeLeavesField({super.key, required this.child});

  final Widget child;

  static void _leave() {
    final field = focusedEditable()?.widget.focusNode;
    if (field != null) leaveTextField(field);
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
        bindings: const {
          SingleActivator(LogicalKeyboardKey.escape, includeRepeats: false):
              _leave,
          SingleActivator(LogicalKeyboardKey.goBack, includeRepeats: false):
              _leave,
          SingleActivator(LogicalKeyboardKey.browserBack,
              includeRepeats: false): _leave,
        },
        child: child,
      );
}

/// Résultats de la recherche de l'en-tête ([controller]), avec les
/// [filters] choisis dans le menu déroulant « Filtres ».
///
/// La recherche part toute seule, un court instant après la dernière
/// lettre. Les résultats portent l'icône de leur type.
class SearchView extends StatefulWidget {
  const SearchView({
    super.key,
    required this.api,
    required this.controller,
    this.filters = SearchFilters.none,
    this.onOpen,
    this.submitted,
    this.debounce = const Duration(milliseconds: 400),
  });

  final Api api;

  /// Texte de la barre de recherche.
  final TextEditingController controller;

  final SearchFilters filters;

  /// OK sur un résultat : ouvre sa fiche.
  final MediaOpener? onOpen;

  /// Entrée dans la barre : cherche tout de suite, puis le focus va sur le
  /// premier résultat (sans résultat : sur les filtres, à côté).
  final Listenable? submitted;

  /// Attente après la dernière lettre avant de chercher.
  final Duration debounce;

  @override
  State<SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends State<SearchView> {
  Timer? _timer;

  late String _query = widget.controller.text.trim();

  /// Dernière liste demandée.
  Future<MediaList>? _results;

  /// Autour des résultats, pour trouver le premier.
  final _area = FocusNode(
      debugLabel: 'search-results',
      canRequestFocus: false,
      skipTraversal: true);

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_typed);
    widget.submitted?.addListener(_submit);
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.controller.removeListener(_typed);
    widget.submitted?.removeListener(_submit);
    _area.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final field = focusedEditable()?.widget.focusNode;
    if (field == null) return;
    _search();
    final query = _query;
    await WidgetsBinding.instance.endOfFrame; // la demande est partie
    try {
      await _results;
    } catch (_) {
      // l'erreur s'affiche à la place des résultats, avec « Réessayer »
    }
    if (!mounted) return;
    await WidgetsBinding.instance.endOfFrame; // les affiches sont en place
    // Texte changé ou barre quittée entre-temps : on ne vole pas le focus.
    if (!mounted || !field.hasFocus) return;
    if (widget.controller.text.trim() != query) return;
    final cards = _area.traversalDescendants.toList()
      ..sort((a, b) {
        final rows = a.rect.top.compareTo(b.rect.top);
        return rows != 0 ? rows : a.rect.left.compareTo(b.rect.left);
      });
    if (cards.isNotEmpty) {
      cards.first.requestFocus();
    } else if (!field.focusInDirection(TraversalDirection.right)) {
      leaveTextField(field);
    }
  }

  void _typed() {
    if (widget.controller.text.trim() == _query) return; // curseur, sélection
    _timer?.cancel();
    _timer = Timer(widget.debounce, _search);
  }

  void _search() {
    _timer?.cancel();
    final value = widget.controller.text.trim();
    if (!mounted || value == _query) return;
    setState(() => _query = value);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final f = widget.filters;
    return MediaLoader(
      request: (_query, f),
      load: () => _results = widget.api.fetchMedia(
        query: _query,
        kind: f.family?.kinds,
        genre: f.genre,
        maxAge: f.maxAge,
      ),
      emptyIcon: Icons.search_off_rounded,
      emptyText: l10n.noResults,
      builder: (context, items) => Focus(
        focusNode: _area,
        child: MediaGrid(
          items: items,
          baseUrl: widget.api.baseUrl,
          showKind: true,
          onOpen: widget.onOpen,
        ),
      ),
    );
  }
}
