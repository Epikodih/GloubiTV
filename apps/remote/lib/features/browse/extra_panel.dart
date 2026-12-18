import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme.dart';
import 'extra_format.dart';

/// Vrai si une extension a renvoyé quelque chose à montrer.
bool extraHasContent(Map<String, dynamic> e) =>
    (e['ratings'] as List? ?? const []).isNotEmpty ||
    (e['awards'] as Map?)?['display'] is String ||
    (e['box_office'] as Map?)?['display'] is String ||
    e['certification'] is Map;

/// Ce qu'ajoute une extension `metadata` (OMDb…) sur la fiche d'un film :
/// les notes (pastille de la source, note, jauge), puis récompenses,
/// box-office et classification. Comme sur la TV.
class ExtraPanel extends StatelessWidget {
  const ExtraPanel({super.key, required this.extra});

  final Map<String, dynamic> extra;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final ratings = [
      for (final r in (extra['ratings'] as List? ?? const []))
        if (r is Map) r,
    ];
    // Dans la langue de l'app (les nombres viennent de l'extension).
    final fmt = ExtraFormat(context);
    final awards = fmt.awards(extra['awards'] as Map?);
    final box = fmt.boxOffice(extra['box_office'] as Map?);
    final cert = extra['certification'] as Map?;
    final provider = '${extra['provider'] ?? extra['extension_id'] ?? ''}';
    final label = extra['accessible_label'];
    return Semantics(
      container: true,
      label: label is String && label.isNotEmpty ? label : null,
      child: ExcludeSemantics(
        excluding: label is String && label.isNotEmpty,
        child: Column(
          key: ValueKey('extra-${extra['extension_id']}'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Icon(Icons.extension_rounded,
                  size: 16, color: AppColors.textMuted),
              const SizedBox(width: 6),
              Text(l10n.extraFrom(provider), style: RemoteText.muted),
            ]),
            const SizedBox(height: 8),
            if (ratings.isNotEmpty)
              Row(children: [
                for (var i = 0; i < ratings.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(child: _RatingTile(rating: ratings[i])),
                ],
              ]),
            if (awards is String)
              _Fact(
                icon: Icons.emoji_events_rounded,
                color: const Color(0xFFF5C518),
                caption: l10n.extraAwards,
                value: awards,
              ),
            if (box is String)
              _Fact(
                icon: Icons.payments_rounded,
                color: const Color(0xFF4CC38A),
                caption: l10n.extraBoxOffice,
                value: box,
              ),
            if (cert != null)
              _Fact(
                icon: Icons.verified_user_rounded,
                color: AppColors.accent,
                caption: l10n.extraCertification,
                value: [cert['code'], cert['system']]
                    .whereType<String>()
                    .join(' · '),
              ),
          ],
        ),
      ),
    );
  }
}

class _RatingTile extends StatelessWidget {
  const _RatingTile({required this.rating});

  final Map rating;

  @override
  Widget build(BuildContext context) {
    final (main, suffix) = ExtraFormat(context).rating(rating);
    final display = '$main$suffix';
    final score = rating['score_100'];
    final level =
        score is num ? (score / 100).clamp(0.0, 1.0).toDouble() : null;
    final gauge = level == null
        ? AppColors.primary
        : level >= 0.75
            ? const Color(0xFF4CC38A)
            : level >= 0.5
                ? const Color(0xFFF5B83D)
                : const Color(0xFFFF6B6B);
    final (Color bg, Color fg, String text) = switch (rating['source']) {
      'imdb' => (const Color(0xFFF5C518), Colors.black, 'IMDb'),
      'rotten_tomatoes' => (const Color(0xFFFA320A), Colors.white, 'RT'),
      'metacritic' => (const Color(0xFF1B1B1B), const Color(0xFFFFCC34), 'M'),
      _ => (AppColors.accent, AppColors.onPrimary, '★'),
    };
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.surfaceHigh),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(text,
                style: TextStyle(
                    color: fg,
                    fontWeight: FontWeight.w900,
                    fontSize: 12,
                    height: 1.2)),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(display,
                maxLines: 1,
                style: RemoteText.title.copyWith(fontWeight: FontWeight.w800)),
          ),
          if (level != null) ...[
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: level,
                minHeight: 5,
                color: gauge,
                backgroundColor: AppColors.surfaceHigh,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({
    required this.icon,
    required this.color,
    required this.caption,
    required this.value,
  });

  final IconData icon;
  final Color color;
  final String caption;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.18),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(caption,
                    style: RemoteText.muted
                        .copyWith(fontSize: 12 * AppText.typography.scale)),
                Text(value,
                    style:
                        RemoteText.body.copyWith(fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ]),
      );
}
