import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import '../widgets/quit_corner_button.dart' show focusQuitCorner;
import 'library_section.dart';

/// Menu de gauche de la médiathèque : accueil, listes du profil
/// (« À regarder », favoris), puis les catégories. La recherche est dans
/// l'en-tête.
///
/// - Réduit (icônes seules) tant que le focus est ailleurs ; il s'élargit et
///   montre les libellés quand le focus y entre ([onOpenChanged]).
/// - En entrant, le focus va sur l'entrée affichée. Ensuite, passer sur une
///   entrée l'affiche tout de suite à droite, sans valider.
/// - ↓ sur la dernière entrée : l'icône « Quitter », juste en dessous.
/// - Sa hauteur suit ses entrées (pas de vide en bas).
/// Les paramètres du media center sont dans le menu du profil (en haut à
/// droite), pas ici.
/// L'entrée affichée est marquée par une barre (et un texte en gras une fois
/// déplié), pas seulement par la couleur.
class LibrarySidebar extends StatefulWidget {
  const LibrarySidebar({
    super.key,
    required this.selected,
    required this.onSelect,
    required this.onOpenChanged,
    this.showOnline = false,
    this.showContinue = true,
  });

  /// Affiche « Continuer » (pas pour un invité : rien n'est retenu).
  final bool showContinue;

  /// Affiche « Sources en ligne » (comptes sans restriction).
  final bool showOnline;

  /// Entrées du menu, dans l'ordre (sans la recherche).
  static final sections = [
    for (final s in LibrarySection.values)
      if (s != LibrarySection.search) s,
  ];

  /// Largeur réduite (icônes seules) et dépliée.
  static double collapsedWidth(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(32) + 72;

  /// Dépliée : assez large pour « Sources en ligne », à la taille de
  /// texte du thème.
  static double expandedWidth(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(310 * AppText.typography.scale);

  /// Durée et courbe de l'ouverture (aussi pour la liste qui glisse).
  static const openDuration = Duration(milliseconds: 280);
  static const openCurve = Curves.easeOutCubic;

  final LibrarySection selected;
  final ValueChanged<LibrarySection> onSelect;
  final ValueChanged<bool> onOpenChanged;

  @override
  State<LibrarySidebar> createState() => _LibrarySidebarState();
}

class _LibrarySidebarState extends State<LibrarySidebar> {
  final _nodes = {
    for (final s in LibrarySidebar.sections)
      s: FocusNode(debugLabel: 'nav-${s.name}'),
  };
  bool _open = false;

  @override
  void dispose() {
    for (final n in _nodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  void _setOpen(bool open) {
    if (open == _open) return;
    setState(() => _open = open);
    widget.onOpenChanged(open);
  }

  /// Une entrée vient de prendre le focus.
  void _itemFocused(LibrarySection section) {
    if (!_open) {
      // On entre dans le menu : sur l'entrée affichée, pas sur la plus
      // proche (qui changerait la liste sans le vouloir).
      _setOpen(true);
      // La recherche n'a pas d'entrée : on reste où l'on arrive.
      if (section != widget.selected) _nodes[widget.selected]?.requestFocus();
      return;
    }
    widget.onSelect(section);
  }

  /// Touche gardée enfoncée : s'arrête sur la dernière entrée.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final last = widget.showOnline
        ? LibrarySidebar.sections.last
        : LibrarySidebar.sections.lastWhere((s) => s != LibrarySection.online);
    return event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.arrowDown &&
            _nodes[last]!.hasFocus &&
            focusQuitCorner()
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final duration = reduce ? Duration.zero : LibrarySidebar.openDuration;

    final children = <Widget>[];
    for (final section in LibrarySidebar.sections) {
      if (section == LibrarySection.online && !widget.showOnline) continue;
      if (section == LibrarySection.continueWatching && !widget.showContinue) {
        continue;
      }
      if (section == LibrarySection.movies ||
          section == LibrarySection.online) {
        children.add(Padding(
          padding: EdgeInsets.symmetric(
              vertical: AppSpacing.xs, horizontal: AppSpacing.sm),
          child: Divider(color: AppColors.surfaceHigh, thickness: 2),
        ));
      }
      children.add(Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (has) {
          if (has) _itemFocused(section);
        },
        child: _SidebarItem(
          key: ValueKey('nav-${section.name}'),
          focusNode: _nodes[section]!,
          icon: section.icon,
          label: section.label(l10n),
          selected: section == widget.selected,
          expanded: _open,
          duration: duration,
          onTap: () => widget.onSelect(section),
        ),
      ));
    }

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      onFocusChange: (inside) {
        if (!inside) _setOpen(false);
      },
      child: Semantics(
        container: true,
        label: l10n.libraryNavigation,
        child: AnimatedContainer(
          duration: duration,
          curve: LibrarySidebar.openCurve,
          width: _open
              ? LibrarySidebar.expandedWidth(context)
              : LibrarySidebar.collapsedWidth(context),
          decoration: BoxDecoration(
            color: _open
                ? AppColors.surface
                : AppColors.surface.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(AppRadius.lg),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: _open ? 0.55 : 0),
                blurRadius: 32,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    super.key,
    required this.focusNode,
    required this.icon,
    required this.label,
    required this.selected,
    required this.expanded,
    required this.duration,
    required this.onTap,
  });

  final FocusNode focusNode;
  final IconData icon;
  final String label;
  final bool selected;
  final bool expanded;
  final Duration duration;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final color = selected ? AppColors.text : AppColors.textMuted;
    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs, vertical: AppSpacing.xs / 2),
      child: FocusableCard(
        focusNode: focusNode,
        onTap: onTap,
        borderRadius: AppRadius.md,
        semanticLabel: label,
        child: Semantics(
          selected: selected,
          child: AnimatedContainer(
            duration: duration,
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xs, vertical: AppSpacing.xs + 2),
            decoration: BoxDecoration(
              color: selected
                  ? AppColors.primary.withValues(alpha: 0.25)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Row(
              children: [
                // Barre de l'entrée affichée.
                AnimatedContainer(
                  duration: duration,
                  width: 5,
                  height: scaler.scale(30),
                  decoration: BoxDecoration(
                    color: selected ? AppColors.primary : Colors.transparent,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Icon(icon, size: scaler.scale(32), color: color),
                const SizedBox(width: AppSpacing.sm),
                // Toujours là, mais invisible quand le menu est réduit : il
                // apparaît en fondu pendant que le menu s'élargit.
                Expanded(
                  child: AnimatedOpacity(
                    duration: duration,
                    curve: expanded ? const Interval(0.35, 1) : Curves.linear,
                    opacity: expanded ? 1 : 0,
                    child: ExcludeSemantics(
                      child: Text(
                        label,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.clip,
                        style: AppText.label.copyWith(
                          color: color,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
