import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

/// Bulle de texte affichée sous (ou au-dessus d') un bouton icône quand il a
/// le focus : avec la télécommande, on sait ce que fait le bouton sans avoir
/// à deviner le logo (« Ajouter à la file », « Favoris »…).
///
/// Dessinée dans l'overlay : jamais coupée par une liste qui défile, et elle
/// ne décale rien autour. Le lecteur d'écran lit déjà le libellé du bouton :
/// la bulle n'est pas annoncée une seconde fois.
class FocusHint extends StatefulWidget {
  const FocusHint({
    super.key,
    required this.label,
    required this.child,
    this.above = false,
  });

  final String label;
  final Widget child;

  /// Bulle au-dessus du bouton (boutons en bas de l'écran).
  final bool above;

  @override
  State<FocusHint> createState() => _FocusHintState();
}

class _FocusHintState extends State<FocusHint> {
  final _link = LayerLink();
  final _portal = OverlayPortalController();

  void _focusChanged(bool focused) {
    if (focused) {
      _portal.show();
    } else {
      _portal.hide();
    }
  }

  @override
  Widget build(BuildContext context) {
    final gap = widget.above ? -AppSpacing.sm : AppSpacing.sm;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: _focusChanged,
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: (context) => Align(
          alignment: Alignment.topLeft,
          child: CompositedTransformFollower(
            link: _link,
            showWhenUnlinked: false,
            targetAnchor:
                widget.above ? Alignment.topCenter : Alignment.bottomCenter,
            followerAnchor:
                widget.above ? Alignment.bottomCenter : Alignment.topCenter,
            offset: Offset(0, gap),
            // Dans l'overlay, hors de la page : sans Material, Flutter
            // soulignerait le texte en jaune.
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: Material(
                  type: MaterialType.transparency,
                  child: _Bubble(widget.label),
                ),
              ),
            ),
          ),
        ),
        child: CompositedTransformTarget(link: _link, child: widget.child),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: reduce ? Duration.zero : AppDurations.fast,
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.scale(scale: 0.9 + 0.1 * t, child: child),
      ),
      child: Container(
        key: const ValueKey('focus-hint'),
        constraints: const BoxConstraints(maxWidth: 360),
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md, vertical: AppSpacing.xs),
        decoration: BoxDecoration(
          color: AppColors.surfaceHigh,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.text.withValues(alpha: 0.25)),
          boxShadow: const [
            BoxShadow(
                color: Colors.black54, blurRadius: 16, offset: Offset(0, 4)),
          ],
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: AppText.body
              .copyWith(color: AppColors.text, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
