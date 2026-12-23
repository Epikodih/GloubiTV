import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';

/// Position de lecture. Se choisit comme un bouton (↑ depuis les boutons) ;
/// ← / → n'avancent et ne reculent que lorsqu'elle a le focus.
class PlayerTimeline extends StatefulWidget {
  const PlayerTimeline({
    super.key,
    required this.position,
    required this.duration,
    required this.progress,
    required this.onStep,
    this.onUp,
    this.focusNode,
    this.compact = false,
  });

  final String position;
  final String duration;
  final double progress;

  /// -1 : reculer, 1 : avancer.
  final ValueChanged<int> onStep;

  /// ↑ : rien au-dessus de la timeline. Absent : la touche remonte.
  final VoidCallback? onUp;

  final FocusNode? focusNode;

  /// Version fine, pour la barre de musique.
  final bool compact;

  @override
  State<PlayerTimeline> createState() => _PlayerTimelineState();
}

class _PlayerTimelineState extends State<PlayerTimeline> {
  bool _focused = false;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft) {
      widget.onStep(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      widget.onStep(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp && widget.onUp != null) {
      // Pas si la touche est restée enfoncée depuis les boutons.
      if (event is KeyDownEvent) widget.onUp!();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored; // ↓ : le focus va aux boutons
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final compact = widget.compact;
    final style = compact
        ? AppText.label.copyWith(fontSize: AppText.label.fontSize! * 0.7)
        : AppText.body;
    return Semantics(
      label: l10n.playerPositionLabel,
      value: l10n.playerPosition(widget.position, widget.duration),
      focusable: true,
      focused: _focused,
      child: ExcludeSemantics(
        child: Row(
          children: [
            Text(widget.position, style: style),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Focus(
                key: const ValueKey('player-timeline'),
                focusNode: widget.focusNode,
                debugLabel: 'player.timeline',
                onKeyEvent: _onKey,
                onFocusChange: (f) => setState(() => _focused = f),
                // Contour toujours réservé : rien ne bouge au focus.
                child: Container(
                  padding: EdgeInsets.all(compact ? 2 : 4),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: _focused ? AppColors.focus : Colors.transparent,
                      width: compact ? 3 : AppFocus.borderWidth,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    child: LinearProgressIndicator(
                      value: widget.progress,
                      minHeight: compact ? 8 : 12,
                      color: AppColors.primary,
                      backgroundColor: AppColors.surfaceHigh,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(widget.duration, style: style),
          ],
        ),
      ),
    );
  }
}
