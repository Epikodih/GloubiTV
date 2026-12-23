import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme.dart';
import '../playback/playback_controller.dart';
import 'library_api.dart';
import 'media_thumb.dart';
import 'media_tile.dart';

/// Médias montrés en affiche (grilles, rangées) ; les autres (morceaux,
/// épisodes) sont des lignes à lire d'un geste.
bool isPosterKind(String? kind) => switch (kind) {
      'track' || 'episode' || 'podcast_episode' => false,
      _ => true,
    };

/// Affiche d'un média, aux couleurs du thème. Sans image : un dégradé du
/// thème avec l'icône du type, jamais un carré gris. Décorative : le titre
/// est toujours écrit à côté.
class PosterArt extends StatelessWidget {
  const PosterArt({
    super.key,
    required this.item,
    this.radius,
    this.iconSize = 40,
  });

  final Media item;
  final double? radius;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final api = PlaybackScope.apiOf(context);
    final kind = item['kind'] as String?;
    final url = api.posterUrl(item);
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
        child: Icon(kindIcon(kind),
            size: iconSize, color: AppColors.text.withValues(alpha: 0.75)),
      ),
    );
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius ?? AppRadius.md),
        child: SizedBox.expand(
          child: url == null
              ? placeholder
              : Image.network(
                  url,
                  headers: api.imageHeaders,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => placeholder,
                ),
        ),
      ),
    );
  }
}

/// Un média en affiche (grilles et rangées) : l'affiche, son titre et une
/// ligne d'infos. Un appui ouvre sa page ; un appui long, pour ce qui se
/// lit, propose « Lire ensuite » et « Ajouter à la file ».
class MediaCard extends StatelessWidget {
  const MediaCard({super.key, required this.item, required this.width});

  final Media item;
  final double width;

  /// Hauteur totale d'une carte de [width] (affiche et deux lignes).
  static double heightFor(double width, {required bool square}) =>
      width * (square ? 1 : 1.5) + 50;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final kind = item['kind'] as String?;
    final square = isSquareKind(kind);
    final missing = item['status'] == 'missing';
    final title = '${item['title'] ?? ''}';
    final facts0 = _cardFacts(l10n, item);
    // « Saison 1 » sous « Saison 1 » : rien de plus à dire.
    final facts = facts0 == title ? '' : facts0;
    return Semantics(
      button: true,
      label: [title, if (facts.isNotEmpty) facts].join(', '),
      excludeSemantics: true,
      child: Opacity(
        opacity: missing ? 0.5 : 1,
        child: SizedBox(
          width: width,
          child: InkWell(
            key: ValueKey('media-${item['id']}'),
            borderRadius: BorderRadius.circular(AppRadius.md),
            onTap: () => openMediaPage(context, item),
            onLongPress: isContainer(kind) || missing
                ? null
                : () => showMediaOptions(context, item),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: width,
                  height: width * (square ? 1 : 1.5),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.35),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: PosterArt(
                        item: item, iconSize: width * (square ? 0.36 : 0.3)),
                  ),
                ),
                const SizedBox(height: 6),
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RemoteText.body.copyWith(
                        fontSize: 14 * AppText.typography.scale,
                        height: 1.2,
                        fontWeight: FontWeight.w600)),
                // Toujours une ligne (même vide) : les cartes d'une rangée
                // gardent la même hauteur.
                Text(facts,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RemoteText.muted.copyWith(
                        fontSize: 12 * AppText.typography.scale, height: 1.3)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Infos courtes sous une affiche : « Film · 2010 », « Saison 2 »…
String _cardFacts(AppLocalizations l10n, Media m) {
  final kind = m['kind'] as String?;
  final n = m['sort_number'];
  if (n is num && kind == 'season') return l10n.seasonNumber(n.toInt());
  return [
    kindLabel(l10n, kind),
    if (m['year'] != null) '${m['year']}',
    if (m['status'] == 'missing') l10n.unavailable,
  ].where((p) => p.isNotEmpty).join(' · ');
}

/// « Reprendre » : l'affiche du média en cours, avec sa progression. Un
/// appui ouvre sa page (qui propose « Reprendre à … »).
class ResumeCard extends StatelessWidget {
  const ResumeCard({
    super.key,
    required this.item,
    required this.progress,
    required this.width,
  });

  final Media item;

  /// Entre 0 et 1, `null` si inconnue.
  final double? progress;
  final double width;

  static double heightFor(double width) => width * 1.5 + 50;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final title = '${item['title'] ?? ''}';
    final facts = mediaFacts(l10n, item);
    final p = progress;
    return Semantics(
      button: true,
      label: [title, if (facts.isNotEmpty) facts].join(', '),
      excludeSemantics: true,
      child: SizedBox(
        width: width,
        child: InkWell(
          key: ValueKey('media-${item['id']}'),
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: () => openMediaPage(context, item),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: width,
                height: width * 1.5,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    PosterArt(item: item, iconSize: width * 0.3),
                    // Voile et bouton lecture : on voit que ça reprend.
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.6),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Center(
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: AppBrand.gradient,
                        ),
                        child: Icon(Icons.play_arrow_rounded,
                            color: AppColors.onPrimary, size: 28),
                      ),
                    ),
                    if (p != null)
                      Positioned(
                        left: 8,
                        right: 8,
                        bottom: 8,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: p.clamp(0.0, 1.0),
                            minHeight: 5,
                            color: AppColors.primary,
                            backgroundColor:
                                Colors.white.withValues(alpha: 0.25),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: RemoteText.body.copyWith(
                      fontSize: 14 * AppText.typography.scale,
                      height: 1.2,
                      fontWeight: FontWeight.w600)),
              if (facts.isNotEmpty)
                Text(facts,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RemoteText.muted.copyWith(
                        fontSize: 12 * AppText.typography.scale, height: 1.3)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Rangée horizontale d'affiches sous un titre (accueil, saisons, albums).
class MediaRow extends StatelessWidget {
  const MediaRow({
    super.key,
    required this.title,
    required this.items,
    this.cardWidth = 118,
  });

  final String title;
  final List<Media> items;
  final double cardWidth;

  @override
  Widget build(BuildContext context) {
    final square = items.every((m) => isSquareKind(m['kind'] as String?));
    final height = MediaCard.heightFor(cardWidth, square: square);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(title),
        SizedBox(
          height: height + 8,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            // Affiches et pochettes mêlées : alignées par le bas, les
            // titres restent sur une même ligne.
            itemBuilder: (context, i) => Align(
              alignment: Alignment.bottomLeft,
              child: MediaCard(item: items[i], width: cardWidth),
            ),
          ),
        ),
      ],
    );
  }
}

/// Grille d'affiches (2:3 pour films et séries, carrées pour la musique),
/// en sliver : elle se construit au fil du défilement.
class MediaGrid extends StatelessWidget {
  const MediaGrid({super.key, required this.items, required this.width});

  final List<Media> items;

  /// Largeur disponible.
  final double width;

  @override
  Widget build(BuildContext context) {
    const spacing = 12.0;
    final columns = width >= 600 ? 5 : (width >= 380 ? 3 : 2);
    final cardWidth =
        (width - 2 * AppSpacing.md - (columns - 1) * spacing) / columns;
    final square = items.every((m) => isSquareKind(m['kind'] as String?));
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.sm),
      sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: spacing,
          mainAxisSpacing: spacing + 4,
          mainAxisExtent: MediaCard.heightFor(cardWidth, square: square),
        ),
        delegate: SliverChildBuilderDelegate(
          (context, i) => MediaCard(item: items[i], width: cardWidth),
          childCount: items.length,
        ),
      ),
    );
  }
}
