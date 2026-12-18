import 'package:flutter/material.dart';

import 'focusable_card.dart';
import 'tokens.dart';

/// Texte long (un résumé) limité à [maxLines] lignes, avec « Lire la
/// suite » pour l'afficher en entier, puis « Réduire ». Le bouton n'apparaît
/// que si le texte dépasse vraiment. Il se prend au focus (télécommande)
/// comme au doigt.
class ExpandableText extends StatefulWidget {
  const ExpandableText(
    this.text, {
    super.key,
    required this.style,
    required this.moreLabel,
    required this.lessLabel,
    this.maxLines = 3,
    this.linkColor,
    this.textKey,
    this.onToggle,
    this.open,
  });

  final String text;
  final TextStyle style;

  /// « Lire la suite », « Réduire ».
  final String moreLabel;
  final String lessLabel;
  final int maxLines;

  /// Couleur du bouton (par défaut la couleur principale du thème).
  final Color? linkColor;

  /// Clé du texte lui-même (pour les tests).
  final Key? textKey;

  /// Donnés tous les deux : le texte complet s'affiche ailleurs (en bas
  /// d'une fiche…) ; ici il reste sur [maxLines] lignes, le bouton dit
  /// « Lire la suite » ou « Réduire » selon [open] et appelle [onToggle].
  final VoidCallback? onToggle;
  final bool? open;

  @override
  State<ExpandableText> createState() => _ExpandableTextState();
}

class _ExpandableTextState extends State<ExpandableText> {
  bool _open = false;

  @override
  void didUpdateWidget(ExpandableText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _open = false;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      // Comme le Text affiché : même style par défaut, même taille de texte.
      final style = DefaultTextStyle.of(context).style.merge(widget.style);
      bool fits(String text) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textScaler: MediaQuery.textScalerOf(context),
          textDirection: Directionality.of(context),
          maxLines: widget.maxLines,
        )..layout(maxWidth: c.maxWidth);
        final ok = !painter.didExceedMaxLines;
        painter.dispose();
        return ok;
      }

      final external = widget.onToggle != null;
      final open = external ? (widget.open ?? false) : _open;
      final inline = !external && _open; // texte complet ici
      final long = !fits(widget.text);
      // Fermé : on s'arrête à la fin de la dernière phrase entière qui
      // tient (sinon, coupé avec « … »).
      final shown = long && !inline ? _wholeSentences(widget.text, fits) : null;
      final link = widget.linkColor ?? AppColors.primary;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            shown ?? widget.text,
            key: widget.textKey,
            style: widget.style,
            maxLines: inline ? null : widget.maxLines,
            overflow: inline ? TextOverflow.visible : TextOverflow.ellipsis,
          ),
          if (long)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: FocusableCard(
                key: const ValueKey('read-more'),
                borderRadius: 999,
                focusScale: 1.05,
                semanticLabel: open ? widget.lessLabel : widget.moreLabel,
                onTap: external
                    ? widget.onToggle
                    : () => setState(() => _open = !_open),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(open ? widget.lessLabel : widget.moreLabel,
                      style: widget.style
                          .copyWith(color: link, fontWeight: FontWeight.w700)),
                  Icon(
                      open
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      color: link),
                ]),
              ),
            ),
        ],
      );
    });
  }
}

/// Phrases entières du début de [text] qui tiennent ([fits]), ou `null`
/// si même la première est trop longue.
String? _wholeSentences(String text, bool Function(String) fits) {
  final ends = [
    for (final m in RegExp(r'[.!?…](?=\s|$)').allMatches(text)) m.end,
  ];
  String? best;
  for (final end in ends) {
    final candidate = text.substring(0, end).trimRight();
    if (!fits(candidate)) break;
    best = candidate;
  }
  return best;
}
