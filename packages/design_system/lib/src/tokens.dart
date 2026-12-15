import 'package:flutter/painting.dart';

/// Couleurs du thème actif.
///
/// Les valeurs changent quand l'utilisateur choisit un autre thème
/// ([ThemeSpec.apply]) : elles se lisent donc à chaque `build`, jamais dans
/// une constante. Le cœur vérifie les contrastes de chaque thème (WCAG 2.2
/// AA : 4,5:1 pour le texte courant, 3:1 pour le focus et les libellés de
/// boutons, toujours en grand texte sur TV) avant de le proposer.
class AppPalette {
  const AppPalette({
    required this.background,
    required this.surface,
    required this.surfaceHigh,
    required this.primary,
    required this.onPrimary,
    required this.accent,
    required this.text,
    required this.textMuted,
    required this.error,
    required this.focus,
  });

  final Color background;
  final Color surface;
  final Color surfaceHigh;
  final Color primary;
  final Color onPrimary;

  /// Deuxième couleur de marque (dégradés, halos).
  final Color accent;
  final Color text;
  final Color textMuted;
  final Color error;

  /// Contour de focus, très visible.
  final Color focus;

  /// Thème « Nuit » (celui d'origine), utilisé tant qu'aucun autre n'est
  /// chargé.
  static const night = AppPalette(
    background: Color(0xFF0E1116),
    surface: Color(0xFF181C23),
    surfaceHigh: Color(0xFF232833),
    primary: Color(0xFF4F8CFF),
    onPrimary: Color(0xFFFFFFFF),
    accent: Color(0xFF8B6CFF),
    text: Color(0xFFF2F4F8),
    textMuted: Color(0xFFB4BCCA),
    error: Color(0xFFFF7A7A),
    focus: Color(0xFFFFFFFF),
  );
}

/// Typographie du thème actif.
class AppTypography {
  const AppTypography({
    this.fontFamily,
    this.scale = 1.0,
    this.headingWeight = FontWeight.w700,
    this.displayLetterSpacing = 8,
  });

  /// `null` : police du système.
  final String? fontFamily;

  /// Multiplie toutes les tailles (en plus du réglage d'accessibilité).
  final double scale;
  final FontWeight headingWeight;
  final double displayLetterSpacing;

  static const system = AppTypography();
}

/// Couleurs du thème actif (voir [AppPalette]).
abstract final class AppColors {
  static AppPalette palette = AppPalette.night;

  static Color get background => palette.background;
  static Color get surface => palette.surface;
  static Color get surfaceHigh => palette.surfaceHigh;
  static Color get primary => palette.primary;
  static Color get onPrimary => palette.onPrimary;
  static Color get accent => palette.accent;
  static Color get text => palette.text;
  static Color get textMuted => palette.textMuted;
  static Color get error => palette.error;
  static Color get focus => palette.focus;
}

abstract final class AppSpacing {
  static const xs = 8.0;
  static const sm = 16.0;
  static const md = 24.0;
  static const lg = 32.0;
  static const xl = 48.0;

  /// Marges de sécurité TV (~5 % de l'écran).
  static const overscanH = 48.0;
  static const overscanV = 27.0;
}

/// Coins arrondis : proportionnels au rayon du thème actif.
abstract final class AppRadius {
  /// Rayon de base (`shape.radius` du thème), 12 pour « Nuit ».
  static double base = 12;

  static double get sm => base * 2 / 3;
  static double get md => base;
  static double get lg => base * 5 / 3;
}

abstract final class AppDurations {
  static const fast = Duration(milliseconds: 150);
  static const normal = Duration(milliseconds: 300);
}

/// Taille de focus : contour épais, visible à 3 mètres.
abstract final class AppFocus {
  /// `shape.focus_width` du thème actif.
  static double borderWidth = 4.0;
  static const scale = 1.06;
}

/// Tailles « 10 pieds » : lisibles à 3 mètres d'un téléviseur.
/// Elles sont multipliées par l'échelle du thème, puis par
/// UiSettings.textScale (réglable pour tout le projet).
abstract final class AppText {
  static AppTypography typography = AppTypography.system;

  static String? get fontFamily => typography.fontFamily;
  static double _s(double size) => size * typography.scale;

  static TextStyle get display => TextStyle(
      fontFamily: fontFamily,
      fontSize: _s(96),
      fontWeight: typography.headingWeight,
      letterSpacing: typography.displayLetterSpacing,
      color: AppColors.text);
  static TextStyle get headline => TextStyle(
      fontFamily: fontFamily,
      fontSize: _s(56),
      fontWeight: typography.headingWeight,
      color: AppColors.text);
  static TextStyle get title => TextStyle(
      fontFamily: fontFamily,
      fontSize: _s(40),
      fontWeight: FontWeight.w600,
      color: AppColors.text);
  static TextStyle get body => TextStyle(
      fontFamily: fontFamily, fontSize: _s(32), color: AppColors.text);
  static TextStyle get label => TextStyle(
      fontFamily: fontFamily,
      fontSize: _s(28),
      fontWeight: FontWeight.w500,
      color: AppColors.textMuted);
}
