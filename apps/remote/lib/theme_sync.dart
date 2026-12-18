import 'package:design_system/design_system.dart';
import 'package:epikodi_client/epikodi_client.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Un thème tel que le cœur le décrit (`GET /api/themes/{id}`), traduit pour
/// le design system : couleurs, police, arrondis. Les tailles restent celles
/// du téléphone (seule l'échelle du thème s'applique).
class ThemeSpec {
  const ThemeSpec({
    required this.id,
    required this.name,
    required this.palette,
    required this.fontFamily,
    required this.fonts,
    required this.scale,
    required this.headingWeight,
    required this.radius,
  });

  final String id;
  final String name;
  final AppPalette palette;

  /// Famille de police du thème (`null` : police du système).
  final String? fontFamily;

  /// Polices à télécharger : famille → chemin dans le thème.
  final Map<String, String> fonts;
  final double scale;
  final FontWeight headingWeight;
  final double radius;

  static Color _color(Object? hex, Color fallback) {
    if (hex is! String) return fallback;
    final h = hex.replaceFirst('#', '');
    final v = int.tryParse(h, radix: 16);
    if (v == null) return fallback;
    return switch (h.length) {
      6 => Color(0xFF000000 | v),
      8 => Color(v),
      _ => fallback,
    };
  }

  /// Lit `theme.json` ; une valeur absente ou illisible garde celle du thème
  /// « Nuit ».
  factory ThemeSpec.fromJson(Map<String, dynamic> t) {
    final c = (t['colors'] as Map?)?.cast<String, dynamic>() ?? const {};
    const n = AppPalette.night;
    final ty = (t['typography'] as Map?)?.cast<String, dynamic>() ?? const {};
    final weight = (ty['heading_weight'] as num?)?.toInt() ?? 700;
    final shape = (t['shape'] as Map?)?.cast<String, dynamic>() ?? const {};
    return ThemeSpec(
      id: '${t['id'] ?? 'default'}',
      name: '${t['name'] ?? t['id'] ?? ''}',
      palette: AppPalette(
        background: _color(c['background'], n.background),
        surface: _color(c['surface'], n.surface),
        surfaceHigh: _color(c['surface_high'], n.surfaceHigh),
        primary: _color(c['primary'], n.primary),
        onPrimary: _color(c['on_primary'], n.onPrimary),
        accent: _color(c['accent'], n.accent),
        text: _color(c['text'], n.text),
        textMuted: _color(c['text_muted'], n.textMuted),
        error: _color(c['error'], n.error),
        focus: _color(c['focus'], n.focus),
      ),
      fontFamily: ty['font_family'] as String?,
      fonts: {
        for (final f in (ty['fonts'] as List? ?? const []))
          if (f is Map && f['family'] is String && f['file'] is String)
            f['family'] as String: f['file'] as String,
      },
      scale: (ty['scale'] as num?)?.toDouble() ?? 1.0,
      headingWeight: FontWeight.values
          .firstWhere((w) => w.value == weight, orElse: () => FontWeight.w700),
      radius: (shape['radius'] as num?)?.toDouble() ?? 12,
    );
  }
}

/// Thème du téléphone : **le même que la TV**, celui du profil actif.
///
/// Le cœur garde le thème dans les préférences du profil. Le téléphone le
/// relit quand le profil change (`profile.changed`), quand ses préférences
/// changent (`preferences.changed`, choix fait sur la TV ou ici) et à la
/// reconnexion. Sans profil (ou invité, ou cœur injoignable) : « Nuit ».
///
/// Appliquer un thème change les couleurs du design system puis prévient
/// l'app, qui reconstruit toute l'interface sur place (voir `app.dart`).
class ThemeSync extends ChangeNotifier {
  /// Thème appliqué (`default` au départ).
  String get id => _id;
  String _id = 'default';

  /// Nom affiché du thème appliqué.
  String get name => _name;
  String _name = 'Nuit';

  /// Polices déjà chargées (thème/famille → nom enregistré).
  final _fonts = <String, String>{};

  /// Dernière demande : une réponse plus ancienne est ignorée.
  int _generation = 0;

  /// Charge `loadFont` en test (pas de moteur de polices).
  @visibleForTesting
  Future<void> Function(String family, Uint8List bytes) loadFont =
      (family, bytes) async {
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
  };

  /// Relit le thème du profil actif et l'applique. [hasAccount] faux
  /// (invité, aucun profil) : thème de base.
  Future<void> sync(ApiClient http, {required bool hasAccount}) async {
    final generation = ++_generation;
    if (!hasAccount) {
      if (generation == _generation) reset();
      return;
    }
    try {
      final prefs = await http.get('/api/me/preferences');
      final p = prefs['preferences'];
      final themeId =
          p is Map && p['theme'] is String ? p['theme'] as String : 'default';
      final json =
          await http.get('/api/themes/${Uri.encodeComponent(themeId)}');
      final spec = ThemeSpec.fromJson({'id': themeId, ...json});
      final family = await _font(http, spec);
      if (generation != _generation) return; // une demande plus récente
      apply(spec, family: family);
    } catch (e) {
      // Cœur ancien (sans thèmes) ou injoignable : on garde le thème actuel.
      debugPrint('thème : $e');
    }
  }

  /// Télécharge la police du thème une fois ; `null` : police du système.
  Future<String?> _font(ApiClient http, ThemeSpec spec) async {
    final family = spec.fontFamily;
    final file = family == null ? null : spec.fonts[family];
    if (family == null || file == null) return null;
    final key = '${spec.id}/$family';
    final known = _fonts[key];
    if (known != null) return known;
    try {
      final bytes = await http
          .getBytes('/api/themes/${Uri.encodeComponent(spec.id)}/files/$file');
      final name = 'theme-${spec.id}-$family';
      await loadFont(name, Uint8List.fromList(bytes));
      return _fonts[key] = name;
    } catch (e) {
      debugPrint('police $family : $e');
      return null;
    }
  }

  /// Applique [spec] (police déjà chargée sous le nom [family]).
  void apply(ThemeSpec spec, {String? family}) {
    _id = spec.id;
    _name = spec.name;
    AppColors.palette = spec.palette;
    AppText.typography = AppTypography(
      fontFamily: family,
      scale: spec.scale,
      headingWeight: spec.headingWeight,
    );
    AppRadius.base = spec.radius;
    notifyListeners();
  }

  /// Thème de base « Nuit », sans réseau.
  void reset() {
    _generation++;
    final changed = _id != 'default' || AppColors.palette != AppPalette.night;
    _id = 'default';
    _name = 'Nuit';
    AppColors.palette = AppPalette.night;
    AppText.typography = AppTypography.system;
    AppRadius.base = 12;
    if (changed) notifyListeners();
  }
}

/// Thème de toute l'app (comme `remoteLocale`).
final themeSync = ThemeSync();
