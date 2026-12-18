import 'package:design_system/design_system.dart';
import 'package:epikodi_client/epikodi_client.dart' show ApiException;
import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme.dart';
import '../theme_sync.dart';
import 'settings_api.dart';
import 'settings_page.dart';

typedef _Themes = ({String current, List<ThemeSpec> themes});

/// Choix du thème du profil, comme sur la TV. Le choix est enregistré par le
/// cœur dans les préférences du profil : la TV et tous les téléphones
/// appairés passent au même thème, tout de suite.
class ThemeScreen extends StatefulWidget {
  const ThemeScreen({super.key, required this.api});

  final SettingsApi api;

  @override
  State<ThemeScreen> createState() => _ThemeScreenState();
}

class _ThemeScreenState extends State<ThemeScreen> {
  late Future<_Themes> _future = _load();
  String? _choosing;

  Future<_Themes> _load() async {
    final current = await widget.api.currentTheme();
    final list = await widget.api.themes();
    // Chaque thème complet, pour l'aperçu de ses couleurs.
    final themes = await Future.wait([
      for (final t in list)
        widget.api
            .theme('${t['id']}')
            .then((json) => ThemeSpec.fromJson({...t, ...json}))
            .catchError((_) => ThemeSpec.fromJson(t)),
    ]);
    return (current: current, themes: themes);
  }

  Future<void> _choose(ThemeSpec t) async {
    final l10n = AppLocalizations.of(context)!;
    if (_choosing != null) return;
    setState(() => _choosing = t.id);
    try {
      await widget.api.setTheme(t.id);
      // Le cœur prévient aussi le téléphone (`preferences.changed`) : le
      // thème s'applique tout de suite, ici comme sur la TV.
      if (mounted) showResult(context, l10n.themeApplied(t.name));
    } on ApiException catch (e) {
      if (mounted) showResult(context, e.message, error: true);
    } catch (_) {
      if (mounted) showResult(context, l10n.themeChangeError, error: true);
    } finally {
      if (mounted) {
        setState(() {
          _choosing = null;
          _future = _load();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return SettingsPage(
      title: l10n.themeTitle,
      hint: l10n.themeHint,
      child: LoadingView<_Themes>(
        future: _future,
        errorText: l10n.themeLoadError,
        onRetry: () => setState(() {
          _future = _load();
        }),
        builder: (context, data) => ListView(
          key: const ValueKey('theme-list'),
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.lg),
          children: [
            for (final t in data.themes)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: _ThemeCard(
                  theme: t,
                  selected: t.id == data.current,
                  busy: _choosing == t.id,
                  onTap: t.id == data.current ? null : () => _choose(t),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Aperçu d'un thème avec ses propres couleurs : fond, carte, bouton
/// principal et accent, comme une petite capture de l'app.
class _ThemeCard extends StatelessWidget {
  const _ThemeCard({
    required this.theme,
    required this.selected,
    required this.busy,
    required this.onTap,
  });

  final ThemeSpec theme;
  final bool selected;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final p = theme.palette;
    final radius = BorderRadius.circular(AppRadius.lg);
    return Semantics(
      button: onTap != null,
      selected: selected,
      label: selected
          ? '${theme.name}, ${l10n.themeCurrent}'
          : l10n.themeChoose(theme.name),
      excludeSemantics: true,
      child: Material(
        key: ValueKey('theme-${theme.id}'),
        color: p.background,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
              color: selected ? AppColors.primary : AppColors.surfaceHigh,
              width: selected ? 3 : 2),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              children: [
                // Mini écran : une carte du thème, son bouton et son accent.
                Container(
                  width: 92,
                  height: 72,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(theme.radius * 0.8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                          height: 8,
                          width: 54,
                          decoration: BoxDecoration(
                              color: p.text,
                              borderRadius: BorderRadius.circular(4))),
                      const SizedBox(height: 5),
                      Container(
                          height: 6,
                          width: 38,
                          decoration: BoxDecoration(
                              color: p.textMuted,
                              borderRadius: BorderRadius.circular(3))),
                      const Spacer(),
                      Row(
                        children: [
                          Container(
                            height: 16,
                            width: 40,
                            decoration: BoxDecoration(
                              gradient:
                                  LinearGradient(colors: [p.primary, p.accent]),
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          const Spacer(),
                          CircleAvatar(radius: 7, backgroundColor: p.accent),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(theme.name,
                          style: RemoteText.title.copyWith(color: p.text)),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          for (final c in [
                            p.primary,
                            p.accent,
                            p.surfaceHigh,
                            p.text,
                          ])
                            Container(
                              width: 18,
                              height: 18,
                              margin: const EdgeInsets.only(right: 6),
                              decoration: BoxDecoration(
                                color: c,
                                shape: BoxShape.circle,
                                border: Border.all(
                                    color: p.text.withValues(alpha: 0.3)),
                              ),
                            ),
                        ],
                      ),
                      if (selected) ...[
                        const SizedBox(height: 6),
                        Text(l10n.themeCurrent,
                            style: RemoteText.muted.copyWith(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: p.primary)),
                      ],
                    ],
                  ),
                ),
                if (busy)
                  const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 3))
                else if (selected)
                  Icon(Icons.check_circle_rounded, color: p.primary, size: 28),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
