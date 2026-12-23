import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';

/// Icône d'un type de média (`kind`), aussi utilisée sans affiche.
IconData kindIcon(String? kind) => switch (kind) {
      'movie' => Icons.movie_rounded,
      'series' || 'season' || 'episode' => Icons.tv_rounded,
      'artist' => Icons.person_rounded,
      'album' => Icons.album_rounded,
      'track' => Icons.music_note_rounded,
      'podcast' || 'podcast_episode' => Icons.podcasts_rounded,
      _ => Icons.video_library_rounded,
    };

/// Nom d'un type de média (« Film », « Album »…), écrit et lu : le type
/// n'est jamais porté par la seule icône.
String kindLabel(AppLocalizations l10n, String? kind) => switch (kind) {
      'movie' => l10n.kindMovie,
      'series' => l10n.kindSeries,
      'season' => l10n.kindSeason,
      'episode' => l10n.kindEpisode,
      'artist' => l10n.kindArtist,
      'album' => l10n.kindAlbum,
      'track' => l10n.kindTrack,
      'podcast' => l10n.kindPodcast,
      'podcast_episode' => l10n.kindPodcastEpisode,
      _ => '',
    };

/// Les pochettes de musique et de podcast sont carrées, les affiches de
/// films et de séries en 2:3.
bool isSquareKind(String? kind) => switch (kind) {
      'artist' || 'album' || 'track' || 'podcast' || 'podcast_episode' => true,
      _ => false,
    };

/// Affiche d'un média (image du cœur, avec le jeton), sinon l'icône de son
/// type. Décorative : le titre est toujours écrit à côté.
class MediaThumb extends StatelessWidget {
  const MediaThumb({
    super.key,
    required this.url,
    required this.headers,
    required this.kind,
    required this.size,
    this.square,
  });

  final String? url;
  final Map<String, String> headers;
  final String? kind;

  /// Largeur ; la hauteur suit le format du type.
  final double size;

  /// Force le format carré (sinon : selon [kind]).
  final bool? square;

  @override
  Widget build(BuildContext context) {
    final sq = square ?? isSquareKind(kind);
    final w = size;
    final h = sq ? size : size * 1.5;
    // Sans affiche : un dégradé du thème avec l'icône du type.
    final placeholder = Container(
      width: w,
      height: h,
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
      alignment: Alignment.center,
      child: Icon(kindIcon(kind),
          size: w * 0.45, color: AppColors.text.withValues(alpha: 0.75)),
    );
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: url == null
            ? placeholder
            : Image.network(
                url!,
                headers: headers,
                width: w,
                height: h,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => placeholder,
              ),
      ),
    );
  }
}
