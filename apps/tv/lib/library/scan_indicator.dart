import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

/// Dernier état du scan reçu du cœur (`library.scan_progress` pendant le
/// scan, `library.updated` à la fin). `null` : aucun scan vu.
final scanStatus = ValueNotifier<Map<String, dynamic>?>(null);

/// Scan en cours, dans l'écran des sources : icône qui tourne, étape,
/// progression. À la fin d'un scan suivi ici, le bilan reste quelques
/// secondes (ajoutés, mis à jour, disparus, erreurs). Un scan fini avant
/// l'ouverture de l'écran (ou au lancement de l'app) ne s'affiche pas.
class ScanIndicator extends StatefulWidget {
  const ScanIndicator(
      {super.key, this.summaryDuration = const Duration(seconds: 6)});

  final Duration summaryDuration;

  @override
  State<ScanIndicator> createState() => _ScanIndicatorState();
}

class _ScanIndicatorState extends State<ScanIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin;
  Timer? _hide;
  bool _showSummary = false;
  Object? _finishedAt;

  @override
  void initState() {
    super.initState();
    _spin =
        AnimationController(vsync: this, duration: const Duration(seconds: 1));
    // Bilan d'un scan déjà fini : pas affiché (vu avant, ou au lancement).
    _finishedAt = scanStatus.value?['finished_at'];
    if (scanStatus.value?['running'] == true) _spin.repeat();
    scanStatus.addListener(_onStatus);
  }

  @override
  void dispose() {
    scanStatus.removeListener(_onStatus);
    _hide?.cancel();
    _spin.dispose();
    super.dispose();
  }

  void _onStatus() {
    final s = scanStatus.value;
    final running = s?['running'] == true;
    if (running) {
      _hide?.cancel();
      if (!_spin.isAnimating) _spin.repeat();
      setState(() => _showSummary = false);
      return;
    }
    _spin.stop();
    // Fin d'un scan pas encore montré : bilan quelques secondes.
    final finished = s?['finished_at'];
    if (s != null && finished != null && finished != _finishedAt) {
      _finishedAt = finished;
      _hide?.cancel();
      _hide = Timer(widget.summaryDuration, () {
        if (mounted) setState(() => _showSummary = false);
      });
      setState(() => _showSummary = true);
    } else {
      setState(() {});
    }
  }

  int _n(Map<String, dynamic> s, String key) => (s[key] as num?)?.toInt() ?? 0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final s = scanStatus.value;
    final running = s?['running'] == true;
    final reduce = MediaQuery.disableAnimationsOf(context);
    Widget? card;
    if (s != null && running) {
      final total = _n(s, 'total');
      final processed = _n(s, 'processed');
      final source = s['current_source'] as String?;
      final text = switch (s['phase']) {
        'listing' => l10n.scanListing(_n(s, 'found')),
        'enriching' => l10n.scanEnriching,
        _ => source == null
            ? l10n.scanProcessing(processed, total)
            : l10n.scanProcessingSource(source, processed, total),
      };
      final progress = s['phase'] == 'processing' && total > 0
          ? (processed / total).clamp(0.0, 1.0)
          : null;
      card = _Card(
        key: const ValueKey('scan-running'),
        icon: reduce
            ? const Icon(Icons.sync_rounded, color: AppColors.text)
            : RotationTransition(
                turns: _spin,
                child: const Icon(Icons.sync_rounded, color: AppColors.text)),
        title: l10n.scanRunning,
        text: text,
        progress: progress,
        showBar: true,
      );
    } else if (s != null && _showSummary) {
      final parts = [
        if (_n(s, 'added') > 0) l10n.scanAdded(_n(s, 'added')),
        if (_n(s, 'updated') + _n(s, 'moved') > 0)
          l10n.scanUpdated(_n(s, 'updated') + _n(s, 'moved')),
        if (_n(s, 'missing') > 0) l10n.scanMissing(_n(s, 'missing')),
      ];
      final errors = _n(s, 'error_count');
      card = _Card(
        key: const ValueKey('scan-done'),
        icon: Icon(
            errors > 0
                ? Icons.error_outline_rounded
                : Icons.check_circle_rounded,
            color: errors > 0 ? AppColors.textMuted : AppBrand.violet),
        title: s['cancelled'] == true ? l10n.scanCancelled : l10n.scanDone,
        text: [
          parts.isEmpty ? l10n.scanNothingNew : parts.join(', '),
          if (errors > 0) l10n.scanErrors(errors),
        ].join(' · '),
        progress: null,
        showBar: false,
      );
    }
    return AnimatedSwitcher(
      duration: reduce ? Duration.zero : AppDurations.normal,
      transitionBuilder: (child, a) => FadeTransition(
        opacity: a,
        child: SlideTransition(
          position:
              Tween(begin: const Offset(0, -0.3), end: Offset.zero).animate(a),
          child: child,
        ),
      ),
      child: card ?? const SizedBox.shrink(),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    super.key,
    required this.icon,
    required this.title,
    required this.text,
    required this.progress,
    required this.showBar,
  });

  final Widget icon;
  final String title;
  final String text;
  final double? progress;
  final bool showBar;

  @override
  Widget build(BuildContext context) {
    // Material : pas de soulignement jaune (texte hors d'un Scaffold).
    return Material(
      color: AppColors.surface.withValues(alpha: 0.96),
      elevation: 10,
      shadowColor: Colors.black,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        liveRegion: true,
        label: '$title. $text',
        excludeSemantics: true,
        child: SizedBox(
          width: double.infinity,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Row(children: [
                  SizedBox(width: 36, height: 36, child: Center(child: icon)),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(title,
                            style: AppText.label
                                .copyWith(fontWeight: FontWeight.w700)),
                        Text(text,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.label
                                .copyWith(color: AppColors.textMuted)),
                      ],
                    ),
                  ),
                ]),
              ),
              if (showBar)
                LinearProgressIndicator(
                  value: progress,
                  minHeight: 4,
                  backgroundColor: AppColors.surfaceHigh,
                  color: AppBrand.violet,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
