import 'package:design_system/design_system.dart';
import 'package:epikodi_client/epikodi_client.dart' show ApiException;
import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme.dart';
import '../widgets/buttons.dart';

/// Page de réglage ouverte depuis le menu du profil (Thème, Extensions) :
/// fond du thème, flèche retour, titre et phrase d'explication, puis le
/// contenu qui défile.
class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.title,
    required this.hint,
    required this.child,
  });

  final String title;
  final String hint;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: BrandBackground(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.xs, AppSpacing.xs, AppSpacing.md, 0),
                child: Row(
                  children: [
                    const BackButton(),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(title, style: RemoteText.headline),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.sm),
                child: Text(hint, style: RemoteText.muted),
              ),
              Expanded(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

/// Charge des données, puis les affiche ; erreur avec « Réessayer ».
class LoadingView<T> extends StatelessWidget {
  const LoadingView({
    super.key,
    required this.future,
    required this.errorText,
    required this.onRetry,
    required this.builder,
  });

  final Future<T> future;
  final String errorText;
  final VoidCallback onRetry;
  final Widget Function(BuildContext context, T data) builder;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return FutureBuilder<T>(
      future: future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          final e = snap.error;
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(e is ApiException ? e.message : errorText,
                      key: const ValueKey('settings-error'),
                      textAlign: TextAlign.center,
                      style: RemoteText.title),
                  const SizedBox(height: AppSpacing.md),
                  GhostButton(
                      label: l10n.retry,
                      icon: Icons.refresh_rounded,
                      onPressed: onRetry),
                ],
              ),
            ),
          );
        }
        return builder(context, snap.data as T);
      },
    );
  }
}

/// Message en bas de l'écran (résultat d'une action).
void showResult(BuildContext context, String text, {bool error = false}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(SnackBar(
    content: Text(text),
    backgroundColor: error ? AppColors.error : null,
  ));
}

/// Titre de section dans une page de réglage.
class SettingsSection extends StatelessWidget {
  const SettingsSection(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.xs),
        child: Semantics(
          header: true,
          child: Text(text.toUpperCase(),
              style: RemoteText.muted.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                  color: AppColors.primary)),
        ),
      );
}
