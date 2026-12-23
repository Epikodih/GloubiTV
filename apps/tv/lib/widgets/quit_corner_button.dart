import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import '../window.dart';
import 'tv_page.dart' show confirm;

/// « Quitter l'application ? », puis la ferme. Échap ou « Annuler » : rien.
Future<void> askToQuit(BuildContext context) async {
  final l10n = AppLocalizations.of(context)!;
  final quit = await confirm(context,
      text: l10n.quitConfirm,
      confirmText: l10n.quitApp,
      icon: Icons.power_settings_new_rounded);
  if (quit) await quitApp();
}

/// Icône « Quitter » affichée. Le lecteur la masque avec ses contrôles, pour
/// ne rien laisser sur l'image du film.
final quitCornerVisible = ValueNotifier<bool>(true);

final _quitFocus = FocusNode(debugLabel: 'quit-corner');
FocusNode? _cameFrom;

/// Donne le focus à l'icône « Quitter » (↓ tout en bas du menu de gauche) ;
/// ↑, → ou Retour le rendent à ce qui l'avait. Faux si elle est absente.
bool focusQuitCorner() {
  if (_quitFocus.context == null) return false;
  _cameFrom = FocusManager.instance.primaryFocus;
  _quitFocus.requestFocus();
  return true;
}

/// Pose l'icône « Quitter » en bas à gauche de toutes les pages de l'app.
///
/// Elle tient dans la marge de sécurité de l'écran ([AppSpacing.overscanH]),
/// que les pages laissent vide : elle ne recouvre aucun contenu. À la souris,
/// ou au clavier par le bas du menu de gauche ([focusQuitCorner]).
class QuitCornerOverlay extends StatelessWidget {
  const QuitCornerOverlay({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
        children: [
          Positioned.fill(child: child),
          Positioned(
            left: 6,
            bottom: 6,
            child: ValueListenableBuilder<bool>(
              valueListenable: quitCornerVisible,
              builder: (context, visible, _) =>
                  visible ? const _QuitButton() : const SizedBox.shrink(),
            ),
          ),
        ],
      );
}

/// Icône estompée, bien visible seulement avec la souris ou le focus dessus.
class _QuitButton extends StatefulWidget {
  const _QuitButton();

  @override
  State<_QuitButton> createState() => _QuitButtonState();
}

class _QuitButtonState extends State<_QuitButton> {
  static const _size = 36.0;

  bool _hovered = false;
  bool _focused = false;

  static final _backKeys = {
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.escape,
    LogicalKeyboardKey.backspace,
    LogicalKeyboardKey.goBack,
    LogicalKeyboardKey.browserBack,
  };

  static final _selectKeys = {
    LogicalKeyboardKey.select,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.gameButtonA,
  };

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (_selectKeys.contains(event.logicalKey)) {
      quitApp();
      return KeyEventResult.handled;
    }
    if (_backKeys.contains(event.logicalKey)) {
      _cameFrom?.requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored; // ↓ : la barre de musique, s'il y en a une
  }

  @override
  Widget build(BuildContext context) {
    final label = AppLocalizations.of(context)!.quitApp;
    final active = _hovered || _focused;
    return Focus(
      focusNode: _quitFocus,
      onKeyEvent: _onKey,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: Semantics(
        button: true,
        focused: _focused,
        label: label,
        excludeSemantics: true,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            key: const ValueKey('quit-corner'),
            behavior: HitTestBehavior.opaque,
            onTap: () => quitApp(),
            child: Opacity(
              opacity: active ? 1 : 0.45,
              // Au-dessus du navigateur : sans Material, Flutter
              // soulignerait le texte en jaune.
              child: Material(
                color: active ? AppColors.surfaceHigh : AppColors.surface,
                shape: StadiumBorder(
                    side: _focused
                        ? BorderSide(color: AppColors.focus, width: 3)
                        : BorderSide.none),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox.square(
                    dimension: _size,
                    child: Icon(Icons.power_settings_new_rounded,
                        size: _size * 0.55, color: AppColors.text),
                  ),
                  // Au clavier : l'icône seule, dans un coin, se verrait mal.
                  if (_focused)
                    Padding(
                      padding: const EdgeInsets.only(right: AppSpacing.sm),
                      child: Text(label, style: AppText.label),
                    ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
