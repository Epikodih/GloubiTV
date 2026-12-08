import 'package:design_system/design_system.dart';
import 'package:epikodi_client/epikodi_client.dart' show ApiException;
import 'package:flutter/material.dart';

import '../api/api.dart';
import '../l10n/app_localizations.dart';
import '../widgets/tv_page.dart';
import 'theme_controller.dart';

/// Choix du thème du profil actif. OK sur un thème l'applique tout de
/// suite, sans redémarrer, et l'enregistre dans les préférences du profil
/// (`PATCH /api/me/preferences`).
class ThemeScreen extends StatefulWidget {
  const ThemeScreen({super.key, required this.api, this.theme});

  final Api api;

  /// Par défaut : [appTheme].
  final ThemeController? theme;

  @override
  State<ThemeScreen> createState() => _ThemeScreenState();
}

class _ThemeScreenState extends State<ThemeScreen> {
  ThemeController get _theme => widget.theme ?? appTheme;
  late final Future<List<Map<String, dynamic>>> _future = _load();
  String? _error;

  Future<List<Map<String, dynamic>>> _load() async {
    final list = await _theme.available();
    return [
      for (final t in list)
        {
          ...t,
          'full': await _theme
              .describe('${t['id']}')
              .catchError((_) => <String, dynamic>{})
        },
    ];
  }

  Future<void> _choose(String id) async {
    final l10n = AppLocalizations.of(context)!;
    setState(() => _error = null);
    try {
      await widget.api.setTheme(id);
      if (!await _theme.load(id)) {
        setState(() => _error = l10n.themeLoadError);
      }
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ListenableBuilder(
      listenable: _theme,
      builder: (context, _) => TvPage(
        title: l10n.themeTitle,
        subtitle: l10n.themeSubtitle,
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _future,
          builder: (context, snap) {
            if (!snap.hasData && !snap.hasError) {
              return const Padding(
                padding: EdgeInsets.all(AppSpacing.xl),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snap.hasError) {
              return Text(l10n.themeLoadError,
                  style: AppText.body.copyWith(color: AppColors.error));
            }
            final themes = snap.data!;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_error != null) ...[
                  Text(_error!,
                      style: AppText.body.copyWith(color: AppColors.error)),
                  const SizedBox(height: AppSpacing.md),
                ],
                Wrap(
                  spacing: AppSpacing.lg,
                  runSpacing: AppSpacing.lg,
                  children: [
                    for (final t in themes)
                      _ThemeCard(
                        key: ValueKey('theme-${t['id']}'),
                        theme: t,
                        selected: t['id'] == _theme.id,
                        autofocus: t['id'] == _theme.id,
                        onTap: () => _choose('${t['id']}'),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(l10n.themeHint, style: AppText.label),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Aperçu d'un thème avec ses propres couleurs (pas celles du thème actif).
class _ThemeCard extends StatelessWidget {
  const _ThemeCard({
    super.key,
    required this.theme,
    required this.selected,
    required this.onTap,
    this.autofocus = false,
  });

  final Map<String, dynamic> theme;
  final bool selected;
  final bool autofocus;
  final VoidCallback onTap;

  static Color _c(Map colors, String key, Color fallback) {
    final v = colors[key];
    if (v is! String) return fallback;
    final n = int.tryParse(v.replaceFirst('#', ''), radix: 16);
    return n == null ? fallback : Color(0xFF000000 | n);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scaler = MediaQuery.textScalerOf(context);
    final full = (theme['full'] as Map?) ?? const {};
    final colors = (full['colors'] as Map?) ?? const {};
    final bg = _c(colors, 'background', AppColors.background);
    final surface = _c(colors, 'surface', AppColors.surface);
    final primary = _c(colors, 'primary', AppColors.primary);
    final accent = _c(colors, 'accent', AppColors.accent);
    final text = _c(colors, 'text', AppColors.text);
    final muted = _c(colors, 'text_muted', AppColors.textMuted);
    final onPrimary = _c(colors, 'on_primary', AppColors.onPrimary);
    final home = (full['home'] as Map?) ?? const {};
    final shape = (full['shape'] as Map?) ?? const {};
    final radius = (shape['radius'] as num?)?.toDouble() ?? 12;
    final width = scaler.scale(560);

    return FocusableCard(
      autofocus: autofocus,
      onTap: onTap,
      semanticLabel:
          '${theme['name']}${selected ? ', ${l10n.themeCurrent}' : ''}',
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Mini-écran d'accueil aux couleurs du thème.
            Container(
              height: scaler.scale(220),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(radius),
              ),
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [primary, accent]),
                        borderRadius: BorderRadius.circular(radius / 2),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Container(
                      width: 140,
                      height: 14,
                      decoration: BoxDecoration(
                          color: text, borderRadius: BorderRadius.circular(7)),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 4),
                      decoration: BoxDecoration(
                          color: primary,
                          borderRadius: BorderRadius.circular(999)),
                      child: Text('▶',
                          style: TextStyle(color: onPrimary, fontSize: 14)),
                    ),
                  ]),
                  const SizedBox(height: AppSpacing.xs),
                  if (home['layout'] == 'hero')
                    Container(
                      height: 56,
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 8),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                            colors: [primary.withValues(alpha: 0.7), surface]),
                        borderRadius: BorderRadius.circular(radius / 2),
                      ),
                      // Gloubi sur l'accueil (`show_mascot`).
                      child: home['show_mascot'] == true
                          ? const Image(image: gloubiImage, height: 48)
                          : null,
                    ),
                  const SizedBox(height: AppSpacing.xs),
                  Expanded(
                    child: Row(
                      children: [
                        for (var i = 0; i < 5; i++)
                          Expanded(
                            child: Container(
                              margin: const EdgeInsets.only(right: 6),
                              decoration: BoxDecoration(
                                color: surface,
                                borderRadius: BorderRadius.circular(radius / 2),
                                border: i == 0
                                    ? Border.all(
                                        color: _c(colors, 'focus', text),
                                        width: 3)
                                    : null,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                      width: 200,
                      height: 10,
                      decoration: BoxDecoration(
                          color: muted,
                          borderRadius: BorderRadius.circular(5))),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            // La place de la coche est réservée sur toutes les cartes : titres
            // et descriptions sont au même niveau.
            Row(
              children: [
                Expanded(
                  child: Text('${theme['name']}',
                      style: AppText.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ),
                Visibility.maintain(
                  visible: selected,
                  child: Icon(Icons.check_circle_rounded,
                      color: AppColors.primary, size: scaler.scale(40)),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            // Hauteur fixe : les cartes de thèmes ont toutes la même taille.
            SizedBox(
              height: scaler.scale((AppText.label.fontSize ?? 28) * 1.3 * 3),
              child: Text('${theme['description']}',
                  style: AppText.label.copyWith(height: 1.3),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
    );
  }
}
