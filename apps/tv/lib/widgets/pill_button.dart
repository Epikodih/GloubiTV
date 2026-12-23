import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

/// Bouton pilule avec du texte (et une icône optionnelle).
class PillButton extends StatelessWidget {
  const PillButton(
      {super.key,
      required this.text,
      required this.onTap,
      this.icon,
      this.autofocus = false,
      this.focusScale});

  final String text;
  final VoidCallback onTap;
  final IconData? icon;
  final bool autofocus;

  /// Zoom au focus (voir [FocusableCard.focusScale]).
  final double? focusScale;

  @override
  Widget build(BuildContext context) {
    final iconSize = MediaQuery.textScalerOf(context).scale(28);
    return FocusableCard(
      autofocus: autofocus,
      focusScale: focusScale,
      borderRadius: 999,
      onTap: onTap,
      semanticLabel: text,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[
            Icon(icon, size: iconSize, color: AppColors.text),
            const SizedBox(width: AppSpacing.xs),
          ],
          // Flexible : dans une colonne étroite, le libellé se coupe au lieu
          // de déborder.
          Flexible(
            child: Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}
