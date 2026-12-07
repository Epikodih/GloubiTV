import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import 'pill_button.dart';
import 'round_button.dart';

/// Page plein écran d'un réglage : bouton retour, titre, sous-titre,
/// actions à droite, contenu qui défile. Retour / Échap ferment la page.
class TvPage extends StatelessWidget {
  const TvPage({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    required this.child,
    this.onBack,
    this.maxWidth = 1300,
    this.scroll = true,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final Widget child;

  /// Par défaut : `Navigator.pop`.
  final VoidCallback? onBack;
  final double maxWidth;

  /// Faux : [child] gère son propre défilement.
  final bool scroll;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scaler = MediaQuery.textScalerOf(context);
    void back() =>
        onBack != null ? onBack!() : Navigator.of(context).maybePop();

    final header = Row(
      children: [
        RoundButton(
            icon: Icons.arrow_back_rounded, semantic: l10n.back, onTap: back),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: AppText.headline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
              if (subtitle != null)
                Text(subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.label.copyWith(color: AppColors.textMuted)),
            ],
          ),
        ),
        for (final a in actions) ...[
          const SizedBox(width: AppSpacing.sm),
          a,
        ],
      ],
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): back,
        const SingleActivator(LogicalKeyboardKey.goBack): back,
      },
      child: Scaffold(
        body: BrandBackground(
          child: TvSafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg, vertical: AppSpacing.md),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: scaler.scale(maxWidth)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      header,
                      const SizedBox(height: AppSpacing.md),
                      Expanded(
                        child: scroll
                            ? SingleChildScrollView(
                                padding: const EdgeInsets.all(AppSpacing.xs),
                                child: child)
                            : child,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bloc arrondi sur fond légèrement plus clair.
class TvPanel extends StatelessWidget {
  const TvPanel({super.key, required this.child, this.borderColor});

  final Widget child;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: AppColors.surface.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border:
              Border.all(color: borderColor ?? AppColors.surfaceHigh, width: 2),
        ),
        child: child,
      );
}

/// Petite étiquette colorée (statut, type, version).
class TvChip extends StatelessWidget {
  const TvChip({super.key, required this.text, this.color, this.icon});

  final String text;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.textMuted;
    final scaler = MediaQuery.textScalerOf(context);
    return Container(
      padding:
          const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c, width: 2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: scaler.scale(22), color: c),
            const SizedBox(width: 6),
          ],
          Text(text,
              style: AppText.label.copyWith(
                  color: c, fontSize: AppText.label.fontSize! * 0.85)),
        ],
      ),
    );
  }
}

/// Demande une confirmation (« Annuler » a le focus). Vrai si confirmé.
Future<bool> confirm(BuildContext context,
    {required String text,
    required String confirmText,
    IconData icon = Icons.check_rounded}) async {
  final l10n = AppLocalizations.of(context)!;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => Dialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(text, style: AppText.body, textAlign: TextAlign.center),
              const SizedBox(height: AppSpacing.lg),
              Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.sm,
                alignment: WrapAlignment.center,
                children: [
                  FocusableCard(
                    autofocus: true,
                    borderRadius: 999,
                    onTap: () => Navigator.of(context).pop(false),
                    semanticLabel: l10n.cancel,
                    padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.lg, vertical: AppSpacing.sm),
                    child: Text(l10n.cancel,
                        style:
                            AppText.body.copyWith(fontWeight: FontWeight.w600)),
                  ),
                  PillButton(
                    key: const ValueKey('confirm-yes'),
                    icon: icon,
                    text: confirmText,
                    onTap: () => Navigator.of(context).pop(true),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
  return ok == true;
}
