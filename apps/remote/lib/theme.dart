import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

/// Tailles de texte pour un téléphone tenu à la main. Les couleurs, la
/// police, le dégradé et la mascotte viennent du thème du profil, le même
/// que sur la TV (voir `theme_sync.dart`).
abstract final class RemoteText {
  static double _s(double size) => size * AppText.typography.scale;
  static FontWeight get _heading => AppText.typography.headingWeight;

  static TextStyle get display => TextStyle(
        fontFamily: AppText.fontFamily,
        fontSize: _s(40),
        fontWeight: _heading,
        color: AppColors.text,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
  static TextStyle get headline => TextStyle(
      fontFamily: AppText.fontFamily,
      fontSize: _s(26),
      fontWeight: _heading,
      color: AppColors.text);
  static TextStyle get title => TextStyle(
      fontFamily: AppText.fontFamily,
      fontSize: _s(19),
      fontWeight: FontWeight.w600,
      color: AppColors.text);
  static TextStyle get body => TextStyle(
      fontFamily: AppText.fontFamily,
      fontSize: _s(16),
      height: 1.4,
      color: AppColors.text);
  static TextStyle get muted => TextStyle(
      fontFamily: AppText.fontFamily,
      fontSize: _s(15),
      height: 1.4,
      color: AppColors.textMuted);
}

/// Thème sombre de la TV, avec les tailles du téléphone.
ThemeData remoteTheme() {
  final base = AppTheme.dark();
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(AppRadius.md),
    borderSide: BorderSide(color: AppColors.surfaceHigh, width: 2),
  );
  return base.copyWith(
    textTheme: base.textTheme.copyWith(
      displayLarge: RemoteText.display,
      headlineMedium: RemoteText.headline,
      titleLarge: RemoteText.title,
      titleMedium: RemoteText.title,
      bodyLarge: RemoteText.body,
      bodyMedium: RemoteText.body,
      labelLarge: RemoteText.title.copyWith(fontSize: 16),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surface,
      hintStyle: RemoteText.body.copyWith(color: AppColors.textMuted),
      contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md, vertical: AppSpacing.sm + 2),
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
          borderSide: BorderSide(color: AppColors.primary, width: 2)),
      errorBorder: border.copyWith(
          borderSide: BorderSide(color: AppColors.error, width: 2)),
      focusedErrorBorder: border.copyWith(
          borderSide: BorderSide(color: AppColors.error, width: 2)),
      errorStyle: RemoteText.muted.copyWith(color: AppColors.error),
      errorMaxLines: 3,
    ),
    dialogTheme: DialogThemeData(backgroundColor: AppColors.surface),
    progressIndicatorTheme:
        ProgressIndicatorThemeData(color: AppColors.primary),
  );
}
