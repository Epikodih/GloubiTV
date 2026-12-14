import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Un onglet de [FloatingTabBar].
class FloatingTab {
  const FloatingTab({
    required this.key,
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });

  final Key key;
  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// Petite barre d'onglets flottante, centrée, qui ne prend pas toute la
/// largeur. La pastille de l'onglet choisi glisse d'un onglet à l'autre ;
/// chaque onglet occupe toute la hauteur de la barre (zone de clic large)
/// et s'enfonce légèrement sous le doigt.
class FloatingTabBar extends StatelessWidget {
  const FloatingTabBar({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelected,
  });

  final List<FloatingTab> tabs;
  final int selected;
  final ValueChanged<int> onSelected;

  static const tabWidth = 124.0;
  static const height = 64.0;
  static const _inset = 6.0;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Material(
      color: AppColors.surface,
      elevation: 10,
      shadowColor: Colors.black,
      shape: const StadiumBorder(
        side: BorderSide(color: AppColors.surfaceHigh, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(_inset),
        child: SizedBox(
          width: tabWidth * tabs.length,
          height: height - 2 * _inset,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Pastille de l'onglet choisi.
              AnimatedPositioned(
                duration:
                    reduce ? Duration.zero : const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                left: tabWidth * selected,
                top: 0,
                bottom: 0,
                width: tabWidth,
                // Dégradé bleu → violet de la marque, comme les boutons de
                // la télécommande.
                child: const DecoratedBox(
                  key: ValueKey('tab-indicator'),
                  decoration: ShapeDecoration(
                    gradient: AppBrand.gradient,
                    shape: StadiumBorder(),
                    shadows: [
                      BoxShadow(
                          color: AppBrand.glow,
                          blurRadius: 14,
                          offset: Offset(0, 4)),
                    ],
                  ),
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < tabs.length; i++)
                    _TabButton(
                      tab: tabs[i],
                      selected: i == selected,
                      reduce: reduce,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        onSelected(i);
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabButton extends StatefulWidget {
  const _TabButton({
    required this.tab,
    required this.selected,
    required this.reduce,
    required this.onTap,
  });

  final FloatingTab tab;
  final bool selected;
  final bool reduce;
  final VoidCallback onTap;

  @override
  State<_TabButton> createState() => _TabButtonState();
}

class _TabButtonState extends State<_TabButton> {
  bool _pressed = false;

  void _press(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final color = selected ? AppColors.onPrimary : AppColors.textMuted;
    final duration = widget.reduce ? Duration.zero : AppDurations.fast;
    return SizedBox(
      width: FloatingTabBar.tabWidth,
      child: Semantics(
        button: true,
        selected: selected,
        label: widget.tab.label,
        excludeSemantics: true,
        child: InkWell(
          key: widget.tab.key,
          onTap: widget.onTap,
          onHighlightChanged: _press,
          customBorder: const StadiumBorder(),
          splashColor: AppColors.text.withValues(alpha: 0.12),
          highlightColor: Colors.transparent,
          child: AnimatedScale(
            scale: _pressed ? 0.92 : 1,
            duration: duration,
            curve: Curves.easeOut,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(selected ? widget.tab.selectedIcon : widget.tab.icon,
                    size: 22, color: color),
                const SizedBox(width: 6),
                Flexible(
                  child: AnimatedDefaultTextStyle(
                    duration: duration,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: color,
                    ),
                    child: Text(widget.tab.label,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
