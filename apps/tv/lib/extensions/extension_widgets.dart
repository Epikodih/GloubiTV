import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../l10n/app_localizations.dart';

/// Icônes que peut demander une extension (`icon` d'une carte). Une icône
/// inconnue devient la pièce de puzzle des extensions.
IconData extensionIcon(Object? name) => switch (name) {
      'timer' => Icons.timer_rounded,
      'bedtime' => Icons.bedtime_rounded,
      'weather' => Icons.wb_sunny_rounded,
      'music' => Icons.music_note_rounded,
      'movie' => Icons.movie_rounded,
      'info' => Icons.info_rounded,
      'star' => Icons.star_rounded,
      _ => Icons.extension_rounded,
    };

/// Carte d'un widget d'extension sur l'accueil (`render_widget`) :
/// `{icon, title, primary, secondary, progress, accessible_label,
///   actions: [{id, label}]}`. Les boutons appellent [onAction].
///
/// Le texte vient d'une extension : il est affiché tel quel, jamais
/// interprété (pas de HTML, pas de lien).
class ExtensionWidgetCard extends StatelessWidget {
  const ExtensionWidgetCard({
    super.key,
    required this.name,
    required this.content,
    required this.onAction,
  });

  /// Nom de l'extension (si la carte n'a pas de titre).
  final String name;
  final Map<String, dynamic>? content;
  final void Function(String action) onAction;

  static String _text(Object? v, [int max = 120]) {
    final s = v is String ? v : '';
    return s.length > max ? '${s.substring(0, max)}…' : s;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scaler = MediaQuery.textScalerOf(context);
    final c = content;
    final title = _text(c?['title']).isEmpty ? name : _text(c?['title']);
    final primary = c == null ? l10n.widgetUnavailable : _text(c['primary']);
    final secondary = _text(c?['secondary']);
    final progress = (c?['progress'] as num?)?.toDouble().clamp(0.0, 1.0);
    final actions = [
      for (final a in (c?['actions'] as List? ?? const []).take(6))
        if (a is Map && a['id'] is String && a['label'] is String)
          (id: a['id'] as String, label: _text(a['label'], 24)),
    ];
    final label = _text(c?['accessible_label'], 300);

    // Largeur fixe : toutes les cartes de widgets s'alignent.
    return Container(
      width: scaler.scale(620),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.surfaceHigh, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            label: label.isEmpty ? '$title, $primary' : label,
            excludeSemantics: true,
            child: Row(
              children: [
                Container(
                  width: scaler.scale(64),
                  height: scaler.scale(64),
                  decoration: BoxDecoration(
                    gradient: AppBrand.gradient,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Icon(extensionIcon(c?['icon']),
                      size: scaler.scale(38), color: AppColors.onPrimary),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.label),
                      Text(primary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.title),
                      if (secondary.isNotEmpty)
                        Text(secondary,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.label),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (progress != null) ...[
            const SizedBox(height: AppSpacing.sm),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 8,
                color: AppColors.primary,
                backgroundColor: AppColors.surfaceHigh,
              ),
            ),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final a in actions)
                  FocusableCard(
                    key: ValueKey('widget-action-${a.id}'),
                    borderRadius: 999,
                    semanticLabel: a.label,
                    onTap: () => onAction(a.id),
                    padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md, vertical: AppSpacing.xs),
                    child: Text(a.label,
                        style: AppText.label.copyWith(
                            color: AppColors.text,
                            fontWeight: FontWeight.w600)),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Affiche une notification venue du cœur (`notification`) en haut à
/// droite : titre (nom de l'extension), texte, boutons d'action.
///
/// Elle disparaît seule (plus tard si elle a des boutons) et elle est lue
/// par le lecteur d'écran. Le focus n'est pas volé : la télécommande
/// atteint les boutons avec les flèches.
void showExtensionNotification(
  BuildContext context,
  Map<String, dynamic> data, {
  required void Function(String extensionId, String action) onAction,
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  final level = data['level'];
  final actions = [
    for (final a in (data['actions'] as List? ?? const []).take(4))
      if (a is Map && a['id'] is String && a['label'] is String)
        (id: a['id'] as String, label: '${a['label']}'),
  ];
  final extensionId = data['extension_id'] as String?;
  final title = '${data['title'] ?? ''}';
  final text = '${data['text'] ?? ''}';
  late OverlayEntry entry;
  Timer? timer;
  void close() {
    timer?.cancel();
    if (entry.mounted) entry.remove();
  }

  final duration =
      Duration(seconds: actions.isEmpty ? (level == 'error' ? 10 : 6) : 20);
  timer = Timer(duration, close);
  final view = View.of(context);
  SemanticsService.sendAnnouncement(view, '$title. $text', TextDirection.ltr);

  entry = OverlayEntry(
    builder: (context) {
      final scaler = MediaQuery.textScalerOf(context);
      final color = switch (level) {
        'error' => AppColors.error,
        'warning' => AppColors.accent,
        _ => AppColors.primary,
      };
      return Positioned(
        top: AppSpacing.xl,
        right: AppSpacing.xl,
        child: Material(
          type: MaterialType.transparency,
          child: Container(
            key: const ValueKey('extension-notification'),
            constraints: BoxConstraints(maxWidth: scaler.scale(640)),
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: color, width: 3),
              boxShadow: const [
                BoxShadow(
                    color: Colors.black54,
                    blurRadius: 32,
                    offset: Offset(0, 12)),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (level == 'error')
                      // Gloubi inquiet : une extension a planté ou bloqué.
                      ExcludeSemantics(
                        child: Gloubi(
                            animation: GloubiAnimation.worried,
                            size: scaler.scale(56)),
                      )
                    else
                      Icon(Icons.extension_rounded,
                          color: color, size: scaler.scale(32)),
                    const SizedBox(width: AppSpacing.sm),
                    Flexible(
                      child: Text(title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.label.copyWith(color: color)),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(text, maxLines: 4, style: AppText.body),
                if (actions.isNotEmpty && extensionId != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.sm,
                    children: [
                      for (final a in actions)
                        FocusableCard(
                          borderRadius: 999,
                          semanticLabel: a.label,
                          onTap: () {
                            close();
                            onAction(extensionId, a.id);
                          },
                          padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.md,
                              vertical: AppSpacing.xs),
                          child: Text(a.label,
                              style: AppText.label.copyWith(
                                  color: AppColors.text,
                                  fontWeight: FontWeight.w600)),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
  overlay.insert(entry);
}
