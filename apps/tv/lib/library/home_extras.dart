import 'package:design_system/design_system.dart';
import 'package:epikodi_client/epikodi_client.dart' show ApiException;
import 'package:flutter/material.dart';

import '../api/api.dart';
import '../extensions/extension_widgets.dart';
import '../l10n/app_localizations.dart';
import '../theme/theme_controller.dart';
import 'library_section.dart';
import 'media_card.dart';

/// Widgets des extensions sur l'accueil (`widgets` de `GET /api/home`).
/// Rechargés quand [refresh] change (événement `extension.widget`) ou
/// après un bouton. Rien n'est affiché s'il n'y en a aucun.
class HomeWidgets extends StatefulWidget {
  const HomeWidgets({super.key, required this.api, required this.refresh});

  final Api api;
  final Listenable refresh;

  @override
  State<HomeWidgets> createState() => _HomeWidgetsState();
}

class _HomeWidgetsState extends State<HomeWidgets> {
  List<Map<String, dynamic>> _widgets = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.refresh.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    widget.refresh.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = await widget.api.fetchWidgets();
      if (mounted) setState(() => _widgets = list);
    } catch (_) {
      // Accueil sans widgets : sans conséquence.
    }
  }

  Future<void> _action(String id, String action) async {
    try {
      await widget.api.extensionAction(id, action);
      if (mounted) setState(() => _error = null);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_widgets.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md, vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Une rangée qui défile ; toutes les cartes ont la hauteur de la
          // plus grande.
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, w) in _widgets.indexed) ...[
                    if (i > 0) const SizedBox(width: AppSpacing.md),
                    ExtensionWidgetCard(
                      key: ValueKey('home-widget-${w['extension_id']}'),
                      name: '${w['name']}',
                      content: w['content'] as Map<String, dynamic>?,
                      onAction: (a) => _action('${w['extension_id']}', a),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (_error != null)
            Text(_error!,
                style: AppText.label.copyWith(color: AppColors.error)),
        ],
      ),
    );
  }
}

/// Affiche à la une (disposition `hero` du thème) : le média le plus
/// récent qui a une affiche, en grand, et la mascotte du thème.
class HeroBanner extends StatelessWidget {
  const HeroBanner({
    super.key,
    required this.item,
    required this.baseUrl,
    required this.onOpen,
    this.autofocus = false,
  });

  final Map<String, dynamic> item;
  final String baseUrl;
  final VoidCallback? onOpen;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scaler = MediaQuery.textScalerOf(context);
    final family = MediaFamily.of(item['kind']);
    final height = scaler.scale(320);
    final poster = posterSize(context, family);
    final ratio = poster.width / poster.height;
    final showMascot = appTheme.home.showMascot;
    final mascot = showMascot ? appTheme.mascotUrl : null;
    final genres = (item['genres'] as List? ?? const []).take(3).join(' · ');

    // Aligné sur les rangées d'affiches ; zoom réduit au focus pour que la
    // carte (toute la largeur) reste entière à l'écran.
    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md, vertical: AppSpacing.sm),
      child: FocusableCard(
        key: const ValueKey('home-hero'),
        autofocus: autofocus,
        focusScale: 1.015,
        onTap: onOpen,
        semanticLabel: l10n.heroLabel('${item['title']}'),
        child: Container(
          height: height,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                AppColors.primary.withValues(alpha: 0.55),
                AppColors.accent.withValues(alpha: 0.25),
                AppColors.surface,
              ],
              stops: const [0, 0.45, 1],
            ),
          ),
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              MediaPoster(
                item: item,
                baseUrl: baseUrl,
                size: Size((height - 2 * AppSpacing.md) * ratio,
                    height - 2 * AppSpacing.md),
              ),
              const SizedBox(width: AppSpacing.lg),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l10n.heroTitle.toUpperCase(),
                        style: AppText.label.copyWith(
                            color: AppColors.text,
                            letterSpacing: 3,
                            fontWeight: FontWeight.w700)),
                    const SizedBox(height: AppSpacing.xs),
                    Text('${item['title']}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.headline),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      [
                        if (item['year'] != null) '${item['year']}',
                        if (genres.isNotEmpty) genres,
                      ].join('  ·  '),
                      style: AppText.label.copyWith(color: AppColors.text),
                    ),
                  ],
                ),
              ),
              // Mascotte : l'image du thème s'il en fournit une, sinon
              // Gloubi animé (arrivée, coucou, puis respiration en boucle ;
              // image fixe si les animations sont réduites).
              if (mascot != null)
                ExcludeSemantics(
                  child: Image.network(
                    mascot,
                    key: const ValueKey('theme-mascot'),
                    height: height * 0.85,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  ),
                )
              else if (showMascot)
                ExcludeSemantics(
                  child: Gloubi.greeting(
                      key: const ValueKey('theme-mascot'),
                      size: height * 0.85),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
